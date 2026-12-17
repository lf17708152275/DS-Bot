// US1（发件箱 / 待办派生）对拍单测（D-017 机制，T020）。
//
// 「对拍」= 同一条输入分别喂给 RN v0.4.12 与鸿蒙侧的实现，比对输出。期望值不是
// 手写的猜测，而是在 Node 24 里**真实跑 RN v0.4.12 源码**得到的：
//
//   node gen-us1-parity.mjs   // 输出 us1-parity.json（本表唯一来源）
//     // rows.ts / tail-model.ts / pending.ts 零剥离直跑；
//     // chat-cache.ts 零依赖直跑（roomHeadPart）；
//     // draft-state.ts 剥掉 React Context/hook 头后直跑；
//     // 词典锁定 setLang('zh')（我方 Pending.ets 按「zh 词典有词条用 zh、
//     //   无词条回退英文」落词，对拍锁定 RN t() 的 zh 行为）。
//
// 覆盖：keysOf 行键、roomHeadPart、outboxWindow、sendBaseline、reconcileOutbox
// （15 场景）、OutboxHistory 漏页扫描（6 调用 + 探针）、draft-state 纯函数、
// buildTailCards 卡序、buildChatRows、emptyOf / tailScrollDecision /
// resolveFocusTarget / focusSettled、pendingItemsOf（fromTeam 17 行 /
// fromInbox 24 行）、chatFocusKeyOf / chatTargetOf、徽标 / 时长 / 来源 / 过滤、
// 聊天内聚合（questions / views / computerAsks）。
//
// 对拍修正记录（本表暴露后已修的实现偏差）：
// - InboxItem.count/limit 改可选：RN `count ?? limit ?? 0` 里 count 为 0 是真值
//   （暂停在中继前），只有「没带」才回退 limit（i23「接力 0 次后已暂停」用例）；
// - OutboxHistory.check 的 missed 窗口补 `beforeSeq = window.beforeSeq`
//   （RN `{ ...window, head, part }` 的 spread 语义）；
// - inboxSummary ~14 处 zh 文案与 RN zh 实际渲染对齐。
//
// 已知等价差异（RN 行为记录在案、不进断言）：RN `roomHeadPart(null) → 0`，
// 我方 Parse 层把 null 游标折叠成 undefined；string/array/空对象/坏 part 游标
// 两侧都返回 undefined（JSON.stringify 丢 undefined 不入表，这里按生成器补测）。

import { describe, it, expect } from '@ohos/hypium';
import {
  Approval, Bot, BotBlocked, BrowserHold, BtwCard, ChatFileRef, ChatImageRef,
  ChatItem, ComputerAsk, ComputerLive, ConnectorRequest, Inbox, InboxItem,
  LearningProposal, MailRequest, Question, Room, SecretRequest, ShownView,
  TeamState, WorkState
} from '../../../main/ets/data/Models';
import {
  keysOf, outboxWindow, roomHeadPart, sendBaseline, reconcileOutbox, OutboxHistory,
  Outgoing, OutboxWindow, SendBaseline, HistoryCursor, HistoryPage, MissedPage
} from '../../../main/ets/data/Outbox';
import { clearDrafts, keepDrafts } from '../../../main/ets/data/DraftState';
import {
  buildTailCards, buildChatRows, emptyOf, tailScrollDecision, resolveFocusTarget,
  focusSettled, TailInput, TailBlocked, TailBrowserHandoff, TailComputerHoldInput,
  TailJumpRow, TailCard, MessageRowInput, ChatRow, InlineFocusEntry, FocusRow,
  FocusTarget, FocusRecord, ScrollDecision
} from '../../../main/ets/data/TailModel';
import {
  pendingItemsOf, chatFocusKeyOf, chatTargetOf, questionsForChat, viewsForChat,
  computerAsksForChat, formatInboxBadge, formatInboxElapsed, inboxSourcesOf,
  filterInboxItems, PendingItem, PendingTarget, ChatQuestion, ChatViewEntry,
  ChatComputerAsk
} from '../../../main/ets/data/Pending';

// ---------------------------------------------------------------- 基础 helpers

/** 群游标 `{ part, beforeSeq? }`（Record 形状，喂给 `Object` 参数）。 */
function partCursor(part: number, beforeSeq?: number): Record<string, Object> {
  const cursor: Record<string, Object> = { 'part': part };
  if (beforeSeq !== undefined) {
    cursor['beforeSeq'] = beforeSeq;
  }
  return cursor;
}

/** `undefined` → `'null'`（对齐 JSON 表里的 null 序列化）。 */
function numOr(value: number | undefined): string {
  return value === undefined ? 'null' : `${value}`;
}

/** Set → 排序数组（对齐 RN `[...set].sort()`）。 */
function sortedOf(set: Set<string>): string[] {
  const out: string[] = [];
  set.forEach((value: string) => {
    out.push(value);
  });
  out.sort();
  return out;
}

function setOf(values: string[]): Set<string> {
  const set = new Set<string>();
  for (let i = 0; i < values.length; i += 1) {
    set.add(values[i]);
  }
  return set;
}

function botOf(id: string, name: string): Bot {
  const bot = new Bot();
  bot.id = id;
  bot.name = name;
  return bot;
}

function roomOf(id: string): Room {
  const room = new Room();
  room.id = id;
  return room;
}

// ---------------------------------------------------------------- 序列化（对齐 gen 脚本）

/** gen: `serWin` → `[head, read, part ?? null, singleSession, beforeSeq ?? null]`。 */
function serWindow(w: OutboxWindow): string {
  return `${w.head}|${w.read}|${numOr(w.part)}|${w.singleSession}|${numOr(w.beforeSeq)}`;
}

/** gen: `serBase` → `[head, part ?? null, read, lastSeq, [...known].sort()]`。 */
function serBaseline(b: SendBaseline): string {
  return `${b.head}|${numOr(b.part)}|${b.read}|${b.lastSeq}|${sortedOf(b.known).join(',')}`;
}

/** gen: `serOutList` 的单条（RN `local: 'failed'` → 我方 `failed === true`）。 */
function serOutgoing(e: Outgoing): string {
  const state = e.item.failed === true ? 'failed' : 'sending';
  const localId = e.item.localId === undefined ? '' : e.item.localId;
  const text = e.item.text === undefined ? '' : e.item.text;
  const known = e.attempt === undefined ? '' : sortedOf(e.attempt.known).join(',');
  const lastSeq = e.attempt === undefined ? 'null' : `${e.attempt.lastSeq}`;
  return `${localId}|${state}|${text}|${numOr(e.confirmedAfter)}|${lastSeq}|${known}`;
}

/** gen: `serOutList` → 同引用 `'SAME_REF'`，否则逐条 join `';'`。 */
function serOutList(result: Outgoing[], orig: Outgoing[]): string {
  if (result === orig) {
    return 'SAME_REF';
  }
  const parts: string[] = [];
  for (let i = 0; i < result.length; i += 1) {
    parts.push(serOutgoing(result[i]));
  }
  return parts.join(';');
}

/** gen: `serMiss` → `'UNDEF'` 或 `[texts, head, part, read]`。 */
function serMiss(m: MissedPage | undefined): string {
  if (m === undefined) {
    return 'UNDEF';
  }
  const texts: string[] = [];
  for (let i = 0; i < m.items.length; i += 1) {
    texts.push(m.items[i].text === undefined ? '' : m.items[i].text as string);
  }
  return `${texts.join(',')}|${m.window.head}|${numOr(m.window.part)}|${m.window.read}`;
}

/** gen: tailCards 表 → `[kind, id, focusKey]`。 */
function serCard(c: TailCard): string {
  return `${c.kind}|${c.id}|${c.focusKey}`;
}

/** gen: `serRow` → `[kind, key, rawKey ?? '', focusKey ?? '', stamp ?? '']`。 */
function serRow(r: ChatRow<string>): string {
  return `${r.kind}|${r.key}|${r.rawKey}|${r.focusKey}|${r.stamp}`;
}

/** gen: `serScroll` → `[scroll, [...next].sort()]`。 */
function serScroll(d: ScrollDecision): string {
  return `${d.scroll}|${sortedOf(d.next).join(',')}`;
}

/** gen: `serFocus` → `'UNDEF'` 或 `[rowKey, kind]`。 */
function serFocus(f: FocusTarget | undefined): string {
  return f === undefined ? 'UNDEF' : `${f.rowKey}|${f.kind}`;
}

/** gen: `serItem` → 11 字段（不含 taskId，与 RN serItem 一致）。 */
function serPending(p: PendingItem): string {
  return `${p.key}|${p.kind}|${p.group}|${p.at}|${p.ref}|${p.botId}|${p.roomId}` +
    `|${p.sessionId}|${p.surface}|${p.inboxOnly}|${p.summary}`;
}

/** gen: `serTarget` → `'NULL'` 或 `[kind, id, focus ?? '']`。 */
function serTarget(t: PendingTarget | undefined): string {
  return t === undefined ? 'NULL' : `${t.kind}|${t.id}|${t.focus}`;
}

// ---------------------------------------------------------------- ChatItem 构造

function chatItem(kind: string): ChatItem {
  const item = new ChatItem();
  item.kind = kind;
  return item;
}

/** 本机发送行（RN `local: 'sending'` → `local: true, failed: false`）。 */
function sendingItem(text: string, localId: string): ChatItem {
  const item = chatItem('user');
  item.text = text;
  item.localId = localId;
  item.local = true;
  item.failed = false;
  return item;
}

/** 失败的发送行（RN `local: 'failed'`）。 */
function failedItem(text: string, localId: string): ChatItem {
  const item = sendingItem(text, localId);
  item.failed = true;
  return item;
}

/** 回声：带账本序号的 user 行。 */
function seqEcho(text: string, seq: number): ChatItem {
  const item = chatItem('user');
  item.text = text;
  item.seq = seq;
  return item;
}

/** 群回声：id 里放账本序号。 */
function idEcho(text: string, id: string): ChatItem {
  const item = chatItem('user');
  item.text = text;
  item.id = id;
  return item;
}

/** 回声：只有时间戳（旧数据）。 */
function timeEcho(text: string, time: number): ChatItem {
  const item = chatItem('user');
  item.text = text;
  item.time = time;
  return item;
}

function botReply(text: string, seq: number): ChatItem {
  const item = chatItem('bot');
  item.text = text;
  item.seq = seq;
  return item;
}

/** IM 中转行（`via`，不参与对账）。 */
function viaEcho(text: string): ChatItem {
  const item = chatItem('user');
  item.text = text;
  item.via = 'im';
  return item;
}

/** 乐观图片行：本地图解析进 `photos[].local`（RN `localImages`）。 */
function photoItem(text: string, localId: string): ChatItem {
  const item = sendingItem(text, localId);
  const ref = new ChatImageRef();
  ref.local = 'x';
  item.photos = [ref];
  return item;
}

/** 回声图片行：附件 id 解析进 `photos[].attachmentId`（RN `imageRefs`）。 */
function photoEcho(text: string, seq: number, attachmentIds: string[]): ChatItem {
  const item = seqEcho(text, seq);
  const photos: ChatImageRef[] = [];
  for (let i = 0; i < attachmentIds.length; i += 1) {
    const ref = new ChatImageRef();
    ref.attachmentId = attachmentIds[i];
    photos.push(ref);
  }
  item.photos = photos;
  return item;
}

/** 乐观附件行（待上传文件按 name 对账）。 */
function fileItem(text: string, localId: string, name: string): ChatItem {
  const item = sendingItem(text, localId);
  const ref = new ChatFileRef();
  ref.name = name;
  item.files = [ref];
  return item;
}

/** 回声附件行。 */
function fileEcho(text: string, seq: number, name: string): ChatItem {
  const item = seqEcho(text, seq);
  const ref = new ChatFileRef();
  ref.name = name;
  item.files = [ref];
  return item;
}

/** gen: `mkOut` → `Outgoing`（sessionId 固定 's1'）。 */
function mkOut(item: ChatItem, attempt?: SendBaseline, confirmedAfter?: number): Outgoing {
  const out = new Outgoing();
  out.item = item;
  out.sessionId = 's1';
  out.agentId = '';
  out.attempt = attempt;
  out.confirmedAfter = confirmedAfter;
  return out;
}

// ---------------------------------------------------------------- fixtures

/** keysOf 的 11 行（gen `KEYS_ITEMS`）。 */
function keysItems(): ChatItem[] {
  const items: ChatItem[] = [];
  let item = chatItem('user');
  item.localId = 'l1';
  items.push(item);
  item = chatItem('user');
  item.localId = 'l1';
  items.push(item);
  item = chatItem('view');
  item.id = 'v1';
  items.push(item);
  item = chatItem('view');
  item.callId = 'c1';
  items.push(item);
  items.push(chatItem('view'));
  item = chatItem('text');
  item.seq = 5;
  items.push(item);
  item = chatItem('text');
  item.seq = 5;
  items.push(item);
  item = chatItem('text');
  item.time = 99;
  items.push(item);
  item = chatItem('steps');
  item.turn = 2;
  items.push(item);
  items.push(chatItem('steps'));
  items.push(chatItem('bot'));
  return items;
}

/** buildTailCards 的输入（gen `input`）。 */
function tailInputFixture(): TailInput {
  const input = new TailInput();
  input.sessionId = 's1';
  const blocked = new TailBlocked();
  blocked.bot = botOf('b1', 'Bot1');
  blocked.providerName = 'prov';
  input.blocked = blocked;
  const ask = new ChatComputerAsk();
  ask.id = 'a1';
  ask.botId = 'b1';
  ask.botName = 'Bot1';
  ask.appName = 'Terminal';
  input.computerAsks = [ask];
  const holdInput = new TailComputerHoldInput();
  holdInput.hold.reason = 'r';
  holdInput.hold.note = 'n';
  holdInput.botId = 'b1';
  input.computerHold = holdInput;
  const lp1 = new LearningProposal();
  lp1.id = 'lp1';
  lp1.kind = 'skill';
  lp1.name = 'grep';
  input.learning = [lp1];
  const ap1 = new Approval();
  ap1.id = 'ap1';
  ap1.botId = 'b1';
  input.approvals = [ap1];
  const q1 = new ChatQuestion();
  q1.sessionId = 's1';
  q1.question.id = 'q1';
  q1.question.question = 'Which?';
  const q2 = new ChatQuestion();
  q2.sessionId = 's2';
  q2.question.id = 'q1';
  q2.question.question = 'Which?';
  const q3 = new ChatQuestion();
  q3.sessionId = 's1';
  q3.question.id = 'q1';
  q3.question.question = 'Dup?';
  input.questions = [q1, q2, q3];
  const sec1 = new SecretRequest();
  sec1.id = 'sec1';
  input.secrets = [sec1];
  input.botName = 'Bot1';
  const cn1 = new ConnectorRequest();
  cn1.id = 'cn1';
  input.connectorRequests = [cn1];
  const ml1 = new MailRequest();
  ml1.id = 'ml1';
  input.mailRequests = [ml1];
  const handoff = new TailBrowserHandoff();
  handoff.callId = 'br1';
  input.handoff = handoff;
  input.handoffBotId = '';
  const viewEntry = new ChatViewEntry();
  viewEntry.sessionId = 's1';
  viewEntry.view.id = 'v1';
  viewEntry.view.title = 'T';
  input.views = [viewEntry];
  const jump = new TailJumpRow();
  jump.rowKey = 'r1';
  jump.label = 'L';
  jump.viewId = 'v1';
  jump.sessionId = 's1';
  input.jumpRows = [jump];
  const btw = new BtwCard();
  btw.id = 'btw1';
  input.btw = [btw];
  return input;
}

/** buildChatRows 的消息行（gen `rowsIn`）。 */
function messageRowsFixture(): MessageRowInput<string>[] {
  const r1 = new MessageRowInput<string>('m1');
  r1.rawKey = 'k1';
  r1.stamp = '10:00';
  const r2 = new MessageRowInput<string>('m2');
  r2.key = 'k2';
  const r3 = new MessageRowInput<string>('m3');
  r3.rawKey = 'k3';
  return [r1, r2, r3];
}

/** buildChatRows 的尾部卡（gen `tailCards`）。 */
function tailCardsFixture(): TailCard[] {
  const c1 = new TailCard();
  c1.kind = 'btw';
  c1.id = 'c1';
  c1.focusKey = 'c1';
  const c2 = new TailCard();
  c2.kind = 'btw';
  c2.id = 'c2';
  c2.focusKey = 'c2';
  return [c1, c2];
}

/** resolveFocusTarget 的内联卡（gen `inline`）。 */
function inlineFocusFixture(): InlineFocusEntry[] {
  const e1 = new InlineFocusEntry();
  e1.focusKey = 'view:s1:v1';
  e1.rowKey = 'r1';
  const e2 = new InlineFocusEntry();
  e2.focusKey = 'x:v1';
  e2.rowKey = 'r3';
  e2.viewId = 'v1';
  return [e1, e2];
}

/** resolveFocusTarget 的尾部行（gen `tailRows`）。 */
function focusRowsFixture(): FocusRow[] {
  const t1 = new FocusRow();
  t1.key = 't1';
  t1.focusKey = 'question:s1:q1';
  const t2 = new FocusRow();
  t2.key = 't2';
  t2.focusKey = 'secret:sec1';
  return [t1, t2];
}

function focusRecordOf(focus: string, kind: string): FocusRecord {
  const record = new FocusRecord();
  record.focus = focus;
  record.kind = kind;
  return record;
}

/** gen `team`：老 host（没带 inbox 块）→ fromTeam 拼装。 */
function fromTeamFixture(): TeamState {
  const team = new TeamState();
  const b1 = botOf('b1', 'Alpha');
  b1.sessionId = 'sess1';
  const b2 = botOf('b2', 'Beta');
  const b3 = botOf('b3', 'Gamma');
  b3.sessionId = 'sess3';
  const b3Blocked = new BotBlocked();
  b3Blocked.code = 'rate_limited';
  b3Blocked.at = 123;
  b3Blocked.status = 429;
  b3.blocked = b3Blocked;
  const b4 = botOf('b4', 'Delta');
  team.bots = [b1, b2, b3, b4];

  const q1 = new Question();
  q1.id = 'q1';
  q1.question = 'Pick one';
  team.questions = new Map<string, Question>();
  team.questions.set('sess1', q1);

  const ap1 = new Approval();
  ap1.id = 'ap1';
  ap1.botId = 'b1';
  ap1.sessionId = 'sess1';
  ap1.taskTitle = 'Task';
  ap1.tool = 'shell';
  ap1.reason = 'why';
  ap1.at = 55;
  ap1.answerable = true;
  const ap2 = new Approval();
  ap2.id = 'ap2';
  ap2.botId = 'bX';
  ap2.sessionId = '';
  ap2.at = 1;
  ap2.answerable = true;
  const ap3 = new Approval();
  ap3.id = 'ap3';
  ap3.botId = 'b1';
  ap3.sessionId = 'sess1';
  ap3.answerable = false;
  const work = new WorkState();
  work.approvals = [ap1, ap2, ap3];
  team.work = work;

  const sec1 = new SecretRequest();
  sec1.id = 'sec1';
  sec1.name = 'TOKEN';
  sec1.status = 'pending';
  const sec2 = new SecretRequest();
  sec2.id = 'sec2';
  sec2.name = '';
  sec2.status = 'pending';
  sec2.roomId = 'room9';
  const sec3 = new SecretRequest();
  sec3.id = 'sec3';
  sec3.name = 'X';
  sec3.status = 'granted';
  team.secretRequests = new Map<string, SecretRequest[]>();
  team.secretRequests.set('b1', [sec1, sec2, sec3]);

  const cn1 = new ConnectorRequest();
  cn1.id = 'cn1';
  cn1.name = 'GitHub';
  cn1.connectorId = 'gh';
  cn1.purpose = 'sync';
  cn1.status = 'pending';
  const cn2 = new ConnectorRequest();
  cn2.id = 'cn2';
  cn2.connectorId = 'gh2';
  cn2.status = 'pending';
  team.connectorRequests = new Map<string, ConnectorRequest[]>();
  team.connectorRequests.set('b1', [cn1, cn2]);

  const ml1 = new MailRequest();
  ml1.id = 'ml1';
  ml1.to = 'a@b.c';
  ml1.subject = 'Hello';
  ml1.status = 'pending';
  const ml2 = new MailRequest();
  ml2.id = 'ml2';
  ml2.status = 'pending';
  const ml3 = new MailRequest();
  ml3.id = 'ml3';
  ml3.subject = 'Only subject';
  ml3.status = 'pending';
  team.mailRequests = new Map<string, MailRequest[]>();
  team.mailRequests.set('b2', [ml1, ml2, ml3]);

  const ask1 = new ComputerAsk();
  ask1.id = 'ca1';
  ask1.botId = 'b1';
  ask1.appName = 'Terminal';
  const hold1 = new BrowserHold();
  hold1.id = 'hold1';
  hold1.by = 'bot';
  const hold2 = new BrowserHold();
  hold2.by = 'human';
  const hold4 = new BrowserHold();
  hold4.id = 'hold4';
  hold4.by = 'bot';
  hold4.reason = 'check disk';
  const live = new ComputerLive();
  live.asks.set('ca1', ask1);
  live.holds.set('b1', hold1);
  live.holds.set('b2', hold2);
  live.holds.set('b4', hold4);
  team.computerLive = live;

  const browserHold = new BrowserHold();
  browserHold.callId = 'call9';
  browserHold.note = 'check this';
  team.browserHolds = new Map<string, BrowserHold>();
  team.browserHolds.set('b1', browserHold);

  const view = new ShownView();
  view.id = 'v1';
  view.title = 'Report';
  team.views = new Map<string, ShownView>();
  team.views.set('sess3', view);

  const lp1 = new LearningProposal();
  lp1.id = 'lp1';
  lp1.kind = 'skill';
  lp1.name = 'grep';
  const lp2 = new LearningProposal();
  lp2.id = 'lp2';
  lp2.kind = 'agents';
  lp2.folder = 'proj';
  team.learning = new Map<string, LearningProposal[]>();
  team.learning.set('b1', [lp1, lp2]);

  return team;
}

function inboxRow(id: string, kind: string, group: string, at: number): InboxItem {
  const item = new InboxItem();
  item.id = id;
  item.kind = kind;
  item.group = group;
  item.at = at;
  return item;
}

/** gen `team2`：新 host（带 inbox 块）→ fromInbox 逐项带入。 */
function fromInboxFixture(): TeamState {
  const team = new TeamState();
  team.bots = [botOf('b1', 'Alpha'), botOf('b2', 'Beta')];
  const sec9 = new SecretRequest();
  sec9.id = 'sec9';
  sec9.name = 'PW';
  sec9.status = 'pending';
  sec9.roomId = 'room1';
  team.secretRequests = new Map<string, SecretRequest[]>();
  team.secretRequests.set('b1', [sec9]);

  const items: InboxItem[] = [];
  let item = inboxRow('i1', 'question', 'decide', 10);
  item.ref = 'q1';
  item.botId = 'b1';
  item.sessionId = 'sess1';
  item.text = 'Pick one';
  items.push(item);
  item = inboxRow('i2', 'secret', 'decide', 11);
  item.ref = 'sec9';
  item.botId = 'b1';
  item.text = 'PW';
  items.push(item);
  item = inboxRow('i3', 'view', 'decide', 12);
  item.ref = 'v1';
  item.botId = 'b1';
  item.roomId = 'room1';
  item.text = 'Form';
  items.push(item);
  item = inboxRow('i4', 'approval', 'fix', 13);
  item.botId = 'b2';
  item.text = 'run it';
  item.tool = 'shell';
  item.taskTitle = 'T1';
  items.push(item);
  item = inboxRow('i5', 'mail', 'decide', 14);
  item.botId = 'b2';
  item.text = 'Subj';
  item.to = 'a@b.c';
  items.push(item);
  item = inboxRow('i6', 'computer', 'decide', 15);
  item.botId = 'b2';
  item.text = 'Terminal';
  items.push(item);
  item = inboxRow('i7', 'handoff', 'decide', 16);
  item.botId = 'b2';
  item.surface = 'computer';
  items.push(item);
  item = inboxRow('i8', 'handoff', 'decide', 17);
  item.botId = 'b2';
  item.surface = 'browser';
  item.text = 'look here';
  items.push(item);
  item = inboxRow('i9', 'goal', 'suggest', 18);
  item.botId = 'b1';
  item.text = 'Finish it';
  items.push(item);
  item = inboxRow('i10', 'blocked', 'fix', 19);
  item.botId = 'b1';
  item.text = 'oops';
  items.push(item);
  item = inboxRow('i11', 'blocked', 'fix', 20);
  item.botId = 'b1';
  item.text = 'oops';
  item.status = 503;
  items.push(item);
  item = inboxRow('i12', 'model', 'fix', 21);
  item.botId = 'b2';
  items.push(item);
  item = inboxRow('i13', 'paused', 'fix', 22);
  item.botId = 'b1';
  item.to = 'b2';
  item.text = 'waiting on you';
  items.push(item);
  item = inboxRow('i14', 'room-paused', 'fix', 23);
  item.roomId = 'room1';
  item.count = 4;
  item.limit = 6;
  items.push(item);
  item = inboxRow('i15', 'other', 'decide', 24);
  item.text = 'plain text';
  items.push(item);
  item = inboxRow('i16', 'question', 'bogus', 25);
  item.text = 'dropped';
  items.push(item);
  item = inboxRow('i17', 'connector', 'decide', 26);
  item.botId = 'b2';
  item.text = 'GitHub';
  items.push(item);
  item = inboxRow('i18', 'handoff', 'decide', 27);
  item.botId = 'b2';
  item.surface = 'browser';
  items.push(item);
  item = inboxRow('i19', 'goal', 'suggest', 28);
  item.botId = 'b1';
  items.push(item);
  item = inboxRow('i20', 'paused', 'fix', 29);
  item.botId = 'b1';
  item.to = 'b2';
  items.push(item);
  item = inboxRow('i21', 'paused', 'fix', 30);
  item.botId = 'b1';
  item.to = 'bX';
  item.text = 'note';
  items.push(item);
  item = inboxRow('i22', 'mail', 'decide', 31);
  item.botId = 'b2';
  item.text = 'NoTo';
  items.push(item);
  item = inboxRow('i23', 'room-paused', 'fix', 32);
  item.roomId = 'room1';
  item.count = 0;
  item.limit = 6;
  items.push(item);
  item = inboxRow('i24', 'approval', 'fix', 33);
  item.botId = 'b2';
  item.tool = 'shell';
  items.push(item);
  item = inboxRow('i25', 'handoff', 'decide', 34);
  item.botId = 'b2';
  item.surface = 'computer';
  item.text = 'took over';
  items.push(item);

  const inbox = new Inbox();
  inbox.items = items;
  team.inbox = inbox;
  return team;
}

/** gen `team3`：聊天内聚合（questions / views 的直连 + 群内合并）。 */
function chatAggregateFixture(): TeamState {
  const team = new TeamState();
  team.bots = [botOf('b1', 'Alpha'), botOf('b2', 'Beta')];
  const q1 = new Question();
  q1.id = 'q1';
  q1.question = 'Direct?';
  const q2 = new Question();
  q2.id = 'q2';
  q2.question = 'From inbox?';
  team.questions = new Map<string, Question>();
  team.questions.set('sess1', q1);
  team.questions.set('sess2', q2);
  const v1 = new ShownView();
  v1.id = 'v1';
  v1.title = 'Direct view';
  const v2 = new ShownView();
  v2.id = 'v2';
  v2.title = 'Inbox view';
  team.views = new Map<string, ShownView>();
  team.views.set('sess1', v1);
  team.views.set('sess2', v2);
  const x1 = inboxRow('x1', 'question', 'decide', 1);
  x1.roomId = 'room1';
  x1.sessionId = 'sess2';
  x1.botId = 'b2';
  const x2 = inboxRow('x2', 'view', 'decide', 2);
  x2.roomId = 'room1';
  x2.sessionId = 'sess2';
  const inbox = new Inbox();
  inbox.items = [x1, x2];
  team.inbox = inbox;
  return team;
}

/** gen `team4`：computerAsksForChat 的过滤。 */
function computerAsksFixture(): TeamState {
  const team = new TeamState();
  team.bots = [botOf('b1', 'Alpha'), botOf('b2', 'Beta')];
  const ca1 = new ComputerAsk();
  ca1.id = 'ca1';
  ca1.botId = 'b1';
  ca1.appName = 'Terminal';
  const ca2 = new ComputerAsk();
  ca2.id = 'ca2';
  ca2.botId = 'b2';
  ca2.appName = 'Editor';
  ca2.roomId = 'room1';
  const ca3 = new ComputerAsk();
  ca3.id = 'ca3';
  ca3.botId = 'b1';
  ca3.appName = 'Files';
  const live = new ComputerLive();
  live.asks.set('k1', ca1);
  live.asks.set('k2', ca2);
  live.asks.set('k3', ca3);
  team.computerLive = live;
  return team;
}

/** chatFocusKeyOf 的最小项。 */
function fkItem(kind: string): PendingItem {
  const item = new PendingItem();
  item.kind = kind;
  return item;
}

/** gen `PI`：来源 / 过滤用的最小项。 */
function srcItem(key: string, botId?: string, roomId?: string): PendingItem {
  const item = new PendingItem();
  item.key = key;
  item.kind = 'question';
  item.group = 'decide';
  item.summary = '';
  if (botId !== undefined) {
    item.botId = botId;
  }
  if (roomId !== undefined) {
    item.roomId = roomId;
  }
  return item;
}

/** gen `team4` 的 Bot 入参（asksBot 用 b1）。 */
function targetQuestion(): PendingItem {
  const item = new PendingItem();
  item.key = 'k';
  item.kind = 'question';
  item.group = 'decide';
  item.ref = 'q1';
  item.botId = 'b1';
  item.sessionId = 's1';
  return item;
}

/** 群内密钥（#2925）：只留 Inbox，不路由进聊天。 */
function targetInboxOnlySecret(): PendingItem {
  const item = new PendingItem();
  item.key = 'k';
  item.kind = 'secret';
  item.group = 'decide';
  item.ref = 's1';
  item.botId = 'b1';
  item.roomId = 'room1';
  item.inboxOnly = true;
  return item;
}

function targetRoomView(): PendingItem {
  const item = new PendingItem();
  item.key = 'k';
  item.kind = 'view';
  item.group = 'decide';
  item.ref = 'v1';
  item.roomId = 'room2';
  return item;
}

function targetGoal(): PendingItem {
  const item = new PendingItem();
  item.key = 'k';
  item.kind = 'goal';
  item.group = 'decide';
  return item;
}

/** history 探针的回页。 */
function gapPage(id: string, text: string, nextBeforeSeq: number): HistoryPage {
  const item = chatItem('user');
  item.id = id;
  item.text = text;
  const page = new HistoryPage();
  page.items = [item];
  page.cursor = partCursor(1, nextBeforeSeq);
  return page;
}

// ---------------------------------------------------------------- 期望表（us1-parity.json）

/** `pendingFromTeam`：17 行（serItem 11 字段以 `|` 连接）。 */
const FROM_TEAM_EXPECTED: string[] = [
  'q-q1|question|decide|0|q1|b1||sess1||false|Pick one',
  'a-ap1|approval|decide|55|ap1|b1||sess1||false|Task · shell · why',
  's-sec1|secret|decide|0|sec1|b1||||false|请求密钥 TOKEN',
  's-sec2|secret|decide|0|sec2|b1||||true|需要一个密钥',
  'c-cn1|connector|decide|0|cn1|b1||||false|GitHub · sync',
  'c-cn2|connector|decide|0|cn2|b1||||false|Alpha 需要 gh2',
  'm-ml1|mail|decide|0|ml1|b2||||false|想把“Hello”发给 a@b.c',
  'm-ml2|mail|decide|0|ml2|b2||||false|想发送一封邮件',
  'm-ml3|mail|decide|0|ml3|b2||||false|想发送“Only subject”',
  'ca-ca1|computer|decide|0|ca1|b1||||false|想使用 Terminal',
  'ch-hold1|handoff|decide|0|hold1|b1|||computer|false|把电脑交给了你',
  'ch-hold4|handoff|decide|0|hold4|b4|||computer|false|check disk',
  'h-call9|handoff|decide|0|call9|b1|||browser|false|check this',
  'v-v1|view|decide|0|v1|b3||sess3||false|Report',
  'blocked-b3|blocked|fix|123|b3|b3||sess3||false|模型出错（rate_limited 429）',
  'learning-lp1|learning|suggest|0|lp1|b1||||false|skills/grep/SKILL.md',
  'learning-lp2|learning|suggest|0|lp2|b1||||false|proj/AGENTS.md'
];

/** `pendingFromInbox`：24 行（i16 的 bogus group 被丢弃）。 */
const FROM_INBOX_EXPECTED: string[] = [
  'i1|question|decide|10|q1|b1||sess1||false|Pick one',
  'i2|secret|decide|11|sec9|b1||||true|请求密钥 PW',
  'i3|view|decide|12|v1|b1|room1|||false|Form',
  'i4|approval|fix|13||b2||||false|T1 · shell: run it',
  'i5|mail|decide|14||b2||||false|想把“Subj”发给 a@b.c',
  'i6|computer|decide|15||b2||||false|想使用 Terminal',
  'i7|handoff|decide|16||b2|||computer|false|把电脑交给了你',
  'i8|handoff|decide|17||b2|||browser|false|look here',
  'i9|goal|suggest|18||b1||||false|等你 · Finish it',
  'i10|blocked|fix|19||b1||||false|模型出错（oops）',
  'i11|blocked|fix|20||b1||||false|模型出错（oops 503）',
  'i12|model|fix|21||b2||||false|选好模型才能开始',
  'i13|paused|fix|22||b1||||false|交给 Beta 的活已暂停 · waiting on you',
  'i14|room-paused|fix|23|||room1|||false|接力 4 次后已暂停',
  'i15|other|decide|24||||||false|plain text',
  'i17|connector|decide|26||b2||||false|请求连接 GitHub',
  'i18|handoff|decide|27||b2|||browser|false|把浏览器交给了你',
  'i19|goal|suggest|28||b1||||false|等你处理',
  'i20|paused|fix|29||b1||||false|交给 Beta 的活已暂停',
  'i21|paused|fix|30||b1||||false|派活已暂停 · note',
  'i22|mail|decide|31||b2||||false|想发送“NoTo”',
  'i23|room-paused|fix|32|||room1|||false|接力 0 次后已暂停',
  'i24|approval|fix|33||b2||||false|shell',
  'i25|handoff|decide|34||b2|||computer|false|took over'
];

// ---------------------------------------------------------------- 用例

export default function us1ParityTest(): void {
  describe('US1Parity', () => {
    it('rowsKeysMatchRn', 0, () => {
      expect(keysOf(keysItems()).join(',')).assertEqual(
        'local-l1,local-l1#1,view-v1,view-c1,view-,text-5,text-5#1,text-99,steps-t2,steps-t,bot-');
    });

    it('roomHeadPartMatchesRn', 0, () => {
      // JSON 表内的 3 个向量（bare → part+1；beforeSeq → 停在 head part；zero）。
      expect(roomHeadPart(partCursor(2))).assertEqual(3);
      expect(roomHeadPart(partCursor(2, 10))).assertEqual(2);
      expect(roomHeadPart(partCursor(0))).assertEqual(1);
      // RN 同样返回 undefined；JSON.stringify 丢 undefined 不入表，按生成器补测。
      expect(roomHeadPart('sess') === undefined).assertTrue();
      expect(roomHeadPart(undefined) === undefined).assertTrue();
      const noPart: Record<string, Object> = {};
      expect(roomHeadPart(noPart) === undefined).assertTrue();
      const badPart: Record<string, Object> = { 'part': 'x' };
      expect(roomHeadPart(badPart) === undefined).assertTrue();
      const arrayCursor: number[] = [1, 2];
      expect(roomHeadPart(arrayCursor) === undefined).assertTrue();
    });

    it('outboxWindowMatchesRn', 0, () => {
      expect(serWindow(outboxWindow('s1', 3, 'cursor', false))).assertEqual('s1|3|null|false|null');
      expect(serWindow(outboxWindow(2, 5, partCursor(1, 7), false))).assertEqual('2|5|1|false|7');
      expect(serWindow(outboxWindow('s1', 1, partCursor(1, 7), true))).assertEqual('s1|1|1|true|7');
      expect(serWindow(outboxWindow(0, 1, partCursor(2), false))).assertEqual('0|1|3|false|null');
      expect(serWindow(outboxWindow('s1', 0, undefined, false))).assertEqual('s1|0|null|false|null');
    });

    it('sendBaselineMatchesRn', 0, () => {
      const botWindow = outboxWindow('s1', 2, undefined, true);
      const old = seqEcho('old', 10);
      const reply = botReply('reply', 11);
      const via = viaEcho('via row');
      expect(serBaseline(sendBaseline([old, reply, via], botWindow))).assertEqual(
        's1|null|2|11|["s1",10]');
      expect(serBaseline(sendBaseline([], botWindow))).assertEqual('s1|null|2|-1|');
      const roomWindow = outboxWindow(3, 4, partCursor(1, 40), false);
      expect(serBaseline(sendBaseline([idEcho('x', '42')], roomWindow))).assertEqual(
        '3|1|4|42|[1,"42"]');
    });

    it('reconcileOutboxMatchesRn', 0, () => {
      const w1 = outboxWindow('s1', 2, undefined, true);
      const w2 = outboxWindow('s1', 3, undefined, true);
      const attempt = sendBaseline([seqEcho('old', 10)], w1);

      // 1) 回声退休一条发送（bot 单会话，读戳前进）。
      const r1: Outgoing[] = [mkOut(sendingItem('hi', 'l1'), attempt)];
      expect(serOutList(reconcileOutbox(r1, [seqEcho('hi', 12), seqEcho('old', 10)], w2), r1))
        .assertEqual('');

      // 2) 空回声 → 原引用返回（不克隆、不通知）。
      const r2: Outgoing[] = [mkOut(sendingItem('hi', 'l1'), attempt)];
      expect(reconcileOutbox(r2, [], w2) === r2).assertTrue();

      // 3) 发送时已在页上的行（known）不退休。
      const r3: Outgoing[] = [mkOut(sendingItem('old', 'l1'), attempt)];
      expect(reconcileOutbox(r3, [seqEcho('old', 10)], w2) === r3).assertTrue();

      // 4) 文本不一致 → 不退休。
      const r4: Outgoing[] = [mkOut(sendingItem('hi', 'l1'), attempt)];
      expect(reconcileOutbox(r4, [seqEcho('hi there', 12)], w2) === r4).assertTrue();

      // 5) 图片数量对账：1 vs 2 不退休；1 vs 1 退休。
      const r5a: Outgoing[] = [mkOut(photoItem('pic', 'p1'), attempt)];
      expect(reconcileOutbox(r5a, [photoEcho('pic', 12, ['a', 'b'])], w2) === r5a).assertTrue();
      const r5b: Outgoing[] = [mkOut(photoItem('pic', 'p2'), attempt)];
      expect(serOutList(reconcileOutbox(r5b, [photoEcho('pic', 12, ['a'])], w2), r5b))
        .assertEqual('');

      // 6) 附件按 name 对账：同名退休；不同名不退休。
      const r6a: Outgoing[] = [mkOut(fileItem('doc', 'f1', 'a.pdf'), attempt)];
      expect(serOutList(reconcileOutbox(r6a, [fileEcho('doc', 12, 'a.pdf')], w2), r6a))
        .assertEqual('');
      const r6b: Outgoing[] = [mkOut(fileItem('doc', 'f2', 'a.pdf'), attempt)];
      expect(reconcileOutbox(r6b, [fileEcho('doc', 12, 'b.pdf')], w2) === r6b).assertTrue();

      // 7) 两条同文本 pending、一条回声：退休一条，另一条克隆带 consumed 键。
      const r7: Outgoing[] = [mkOut(sendingItem('dup', 'd1'), attempt),
        mkOut(sendingItem('dup', 'd2'), attempt, 1)];
      expect(serOutList(reconcileOutbox(r7, [seqEcho('dup', 12)], w2), r7))
        .assertEqual('d2|sending|dup|1|10|["s1",10],["s1",12]');

      // 8) failed 发送仍可对账，但 live 优先。
      const r8: Outgoing[] = [mkOut(failedItem('x', 'f9'), attempt),
        mkOut(sendingItem('x', 'l9'), attempt)];
      expect(serOutList(reconcileOutbox(r8, [seqEcho('x', 12)], w2), r8))
        .assertEqual('f9|failed|x|null|10|["s1",10],["s1",12]');

      // 9) via（IM 中转）行不参与对账。
      const r9: Outgoing[] = [mkOut(sendingItem('hi', 'v1'), attempt)];
      const viaEcho12 = seqEcho('hi', 12);
      viaEcho12.via = 'im';
      expect(reconcileOutbox(r9, [viaEcho12], w2) === r9).assertTrue();

      // 10) 读序防旧页退休（单会话、seq 不可比 → 看 read）。
      const wStaleSend = outboxWindow('s1', 5, undefined, true);
      const attemptStale = sendBaseline([timeEcho('old', 100)], wStaleSend);
      const s1x: Outgoing[] = [mkOut(sendingItem('hi', 's1x'), attemptStale)];
      expect(reconcileOutbox(s1x, [timeEcho('hi', 200)], outboxWindow('s1', 4, undefined, true))
        === s1x).assertTrue();
      const s2x: Outgoing[] = [mkOut(sendingItem('hi', 's2x'), attemptStale)];
      expect(serOutList(reconcileOutbox(s2x, [timeEcho('hi', 200)],
        outboxWindow('s1', 6, undefined, true)), s2x)).assertEqual('');

      // 11) 群 part 前进允许退休；part 落后不退休。
      const wRoomSend = outboxWindow(6, 3, partCursor(2, 25), false);
      const attemptRoom = sendBaseline([idEcho('old', '20')], wRoomSend);
      const up: Outgoing[] = [mkOut(sendingItem('hi', 'u1'), attemptRoom)];
      expect(reconcileOutbox(up, [idEcho('hi', '18')],
        outboxWindow(5, 4, partCursor(1, 15), false)) === up).assertTrue();
      const wRoomSend2 = outboxWindow(5, 2, partCursor(1, 15), false);
      const attemptRoom2 = sendBaseline([idEcho('old', '10')], wRoomSend2);
      const up2: Outgoing[] = [mkOut(sendingItem('hi', 'u2'), attemptRoom2)];
      expect(serOutList(reconcileOutbox(up2, [idEcho('hi', '20')],
        outboxWindow(6, 3, partCursor(2, 20), false)), up2)).assertEqual('');

      // 12) archived：confirmedAfter/read/part 门控 + 同 part 按 head+seq。
      const wArchSend = outboxWindow(7, 10, partCursor(1, 15), false);
      const attemptArch = sendBaseline([idEcho('old', '10')], wArchSend);
      const a1x: Outgoing[] = [mkOut(sendingItem('hi', 'a1x'), attemptArch, 12)];
      expect(serOutList(reconcileOutbox(a1x, [idEcho('hi', '20')],
        outboxWindow(7, 20, partCursor(1, 30), false), true), a1x)).assertEqual('');
      const a2x: Outgoing[] = [mkOut(sendingItem('hi', 'a2x'), attemptArch, 12)];
      expect(reconcileOutbox(a2x, [idEcho('hi', '20')],
        outboxWindow(7, 11, partCursor(1, 30), false), true) === a2x).assertTrue();

      // 13) 没有 attempt 的 pending 不参与匹配，消费时原样保留。
      const r13: Outgoing[] = [mkOut(sendingItem('hi', 'n1')),
        mkOut(sendingItem('hi', 'n2'), attempt)];
      expect(serOutList(reconcileOutbox(r13, [seqEcho('hi', 12)], w2), r13))
        .assertEqual('n1|sending|hi|null|null|');
    });

    it('outboxHistoryMatchesRn', 0, async () => {
      const hist = new OutboxHistory();
      const probes: string[] = [];
      const load = async (cursor: HistoryCursor): Promise<HistoryPage | undefined> => {
        probes.push(`${cursor.part}|${cursor.beforeSeq === undefined ? 'null' : cursor.beforeSeq}`);
        const beforeSeq = cursor.beforeSeq;
        if (beforeSeq === 100) {
          return gapPage('100', 'gap A', 80);
        }
        if (beforeSeq === 80) {
          return gapPage('80', 'gap B', 51);
        }
        if (beforeSeq === 51) {
          return gapPage('51', 'gap C', 50);
        }
        if (beforeSeq === 120) {
          return gapPage('120', 'gap D', 110);
        }
        return undefined;
      };
      const attempt = sendBaseline([idEcho('old', '50')],
        outboxWindow(9, 10, partCursor(1, 40), false));
      const mkPending = (): Outgoing[] => [mkOut(sendingItem('hi', 'h1'), attempt, 15)];

      // call 1：tip {1,100} > 基线 {1,51} → 扫描 part1@100 → gap A，续到 {1,80}。
      const w120 = outboxWindow(9, 20, partCursor(1, 100), false);
      const c1 = await hist.check(mkPending(), w120, partCursor(1, 100), load);
      // call 2：同一批，scan 续探 {1,80} → gap B，触底 {1,51} 不再续。
      const c2 = await hist.check(mkPending(), w120, partCursor(1, 100), load);
      // call 3：scan 已清、top=tip → tip 不再更新 → 停。
      const c3 = await hist.check(mkPending(), w120, partCursor(1, 100), load);
      // call 4：页前进到 {1,120}，同批 → floor=top{1,100} < tip → 从 {1,120} 扫 gap D。
      const c4 = await hist.check(mkPending(), outboxWindow(9, 21, partCursor(1, 120), false),
        partCursor(1, 120), load);
      // call 5：read 没过 confirmedAfter → ids 空 → 不扫。
      const c5 = await hist.check(mkPending(), outboxWindow(9, 15, partCursor(1, 120), false),
        partCursor(1, 120), load);
      // call 6：字符串游标（Bot 会话）→ historyCursor 不识别 → 直接返回。
      const c6 = await hist.check(mkPending(), outboxWindow('s1', 21, 'cursor', false),
        'cursor', load);

      expect(probes.join(',')).assertEqual('1|100,1|80,1|120');
      expect(serMiss(c1)).assertEqual('gap A|1|1|20');
      expect(serMiss(c2)).assertEqual('gap B|1|1|20');
      expect(serMiss(c3)).assertEqual('UNDEF');
      expect(serMiss(c4)).assertEqual('gap D|1|1|21');
      expect(serMiss(c5)).assertEqual('UNDEF');
      expect(serMiss(c6)).assertEqual('UNDEF');
    });

    it('draftStateMatchesRn', 0, () => {
      const mkDrafts = (): Map<string, Object> => {
        const drafts = new Map<string, Object>();
        drafts.set('bot:1', 'A');
        drafts.set('bot:1/x', 'B');
        drafts.set('bot:12', 'C');
        drafts.set('room:2', 'D');
        drafts.set('other', 'E');
        return drafts;
      };
      const keysOfDrafts = (drafts: Map<string, Object>): string => {
        const keys: string[] = [];
        drafts.forEach((value: Object, key: string) => {
          keys.push(key);
        });
        keys.sort();
        return keys.join(',');
      };

      const d1 = mkDrafts();
      clearDrafts(d1, 'bot:1');
      expect(keysOfDrafts(d1)).assertEqual('bot:12,other,room:2');
      const d2 = mkDrafts();
      clearDrafts(d2, undefined);
      expect(keysOfDrafts(d2)).assertEqual('bot:1,bot:1/x,bot:12,other,room:2');
      const d3 = mkDrafts();
      clearDrafts(undefined, 'bot:1');
      expect(keysOfDrafts(d3)).assertEqual('bot:1,bot:1/x,bot:12,other,room:2');
      const d4 = mkDrafts();
      keepDrafts(d4, 'bot', ['bot:1']);
      expect(keysOfDrafts(d4)).assertEqual('bot:1,bot:1/x,other,room:2');
      const d5 = mkDrafts();
      keepDrafts(d5, 'bot', []);
      expect(keysOfDrafts(d5)).assertEqual('other,room:2');
      const d6 = mkDrafts();
      keepDrafts(d6, 'mail', ['bot:1']);
      expect(keysOfDrafts(d6)).assertEqual('bot:1,bot:1/x,bot:12,other,room:2');
      const d7 = mkDrafts();
      keepDrafts(d7, 'bot', ['room:2']);
      expect(keysOfDrafts(d7)).assertEqual('other,room:2');
    });

    it('tailCardsMatchRn', 0, () => {
      const cards = buildTailCards(tailInputFixture());
      const parts: string[] = [];
      for (let i = 0; i < cards.length; i += 1) {
        parts.push(serCard(cards[i]));
      }
      expect(parts.join(';')).assertEqual(
        'blocked|blocked|blocked;' +
        'computer-ask|computer-ask:a1|computer-ask:a1;' +
        'computer-hold|handoff:computer|handoff:computer;' +
        'learning|learning:lp1|learning:lp1;' +
        'approval|approval:ap1|approval:ap1;' +
        'question|question:s1:q1|question:s1:q1;' +
        'question|question:s2:q1|question:s2:q1;' +
        'secret|secret:sec1|secret:sec1;' +
        'connector|connector:cn1|connector:cn1;' +
        'mail|mail:ml1|mail:ml1;' +
        'handoff|handoff:browser|handoff:browser;' +
        'view|view:s1:v1|view:s1:v1;' +
        'view-jump|view-jump:s1:v1|view-jump:s1:v1;' +
        'btw|btw:btw1|btw:btw1');
    });

    it('chatRowsMatchRn', 0, () => {
      const rows = messageRowsFixture();
      const cards = tailCardsFixture();
      const withStream = buildChatRows<string>(rows, cards, true, 's1');
      const parts: string[] = [];
      for (let i = 0; i < withStream.length; i += 1) {
        parts.push(serRow(withStream[i]));
      }
      expect(parts.join(';')).assertEqual(
        'tail|tail:c2||c2|;tail|tail:c1||c1|;streaming|stream:s1|||;' +
        'message|msg:k1|k1||10:00;message|msg:k2|k2||;message|msg:k3|k3||');
      const noTail: TailCard[] = [];
      const noTailNoStream = buildChatRows<string>(rows, noTail, false, 's1');
      const parts2: string[] = [];
      for (let i = 0; i < noTailNoStream.length; i += 1) {
        parts2.push(serRow(noTailNoStream[i]));
      }
      expect(parts2.join(';')).assertEqual(
        'message|msg:k1|k1||10:00;message|msg:k2|k2||;message|msg:k3|k3||');
    });

    it('tailHelpersMatchRn', 0, () => {
      // emptyOf：只有 transcript、尾部和流全部为空才显示蒙层。
      expect(emptyOf(true, 0, 0, false)).assertTrue();
      expect(emptyOf(true, 1, 0, false)).assertFalse();
      expect(emptyOf(true, 0, 1, false)).assertFalse();
      expect(emptyOf(true, 0, 0, true)).assertFalse();
      expect(emptyOf(false, 0, 0, false)).assertFalse();

      // tailScrollDecision：只有真正新增的尾部卡才拉到底。
      expect(serScroll(tailScrollDecision(null, ['a', 'b'], 10, false)))
        .assertEqual('false|a,b');
      expect(serScroll(tailScrollDecision(setOf(['a']), ['a', 'b'], 10, false)))
        .assertEqual('true|a,b');
      expect(serScroll(tailScrollDecision(setOf(['a']), ['a', 'b'], 81, false)))
        .assertEqual('false|a,b');
      expect(serScroll(tailScrollDecision(setOf(['a']), ['a', 'b'], 10, true)))
        .assertEqual('false|a,b');
      expect(serScroll(tailScrollDecision(setOf(['a', 'b']), ['a'], 10, false)))
        .assertEqual('false|a');

      // resolveFocusTarget：内联卡优先；旧 key（`question::q1`）按后缀命中。
      const inline = inlineFocusFixture();
      const tailRows = focusRowsFixture();
      expect(serFocus(resolveFocusTarget('view:s1:v1', inline, tailRows)))
        .assertEqual('r1|inline');
      expect(serFocus(resolveFocusTarget('question:s1:q1', inline, tailRows)))
        .assertEqual('t1|tail');
      expect(serFocus(resolveFocusTarget('question::q1', inline, tailRows)))
        .assertEqual('t1|tail');
      expect(serFocus(resolveFocusTarget('view::v1', inline, tailRows)))
        .assertEqual('r1|inline');
      expect(serFocus(resolveFocusTarget('secret::sec1', inline, tailRows)))
        .assertEqual('UNDEF');
      expect(serFocus(resolveFocusTarget('unknown::zz', inline, tailRows)))
        .assertEqual('UNDEF');
      expect(serFocus(resolveFocusTarget('blocked', inline, tailRows)))
        .assertEqual('UNDEF');

      // focusSettled：只有内联落点才把 focus 锁死。
      expect(focusSettled(undefined, 'f', 'inline')).assertFalse();
      expect(focusSettled(focusRecordOf('f', 'inline'), 'f', 'inline')).assertTrue();
      expect(focusSettled(focusRecordOf('f', 'inline'), 'f', 'tail')).assertTrue();
      expect(focusSettled(focusRecordOf('f', 'tail'), 'f', 'inline')).assertFalse();
      expect(focusSettled(focusRecordOf('f', 'tail'), 'f', 'tail')).assertTrue();
      expect(focusSettled(focusRecordOf('g', 'inline'), 'f', 'inline')).assertFalse();
    });

    it('pendingFromTeamMatchesRn', 0, () => {
      const items = pendingItemsOf(fromTeamFixture());
      expect(items.length).assertEqual(FROM_TEAM_EXPECTED.length);
      const parts: string[] = [];
      for (let i = 0; i < items.length; i += 1) {
        parts.push(serPending(items[i]));
      }
      expect(parts.join(';')).assertEqual(FROM_TEAM_EXPECTED.join(';'));
    });

    it('pendingFromInboxMatchesRn', 0, () => {
      const items = pendingItemsOf(fromInboxFixture());
      expect(items.length).assertEqual(FROM_INBOX_EXPECTED.length);
      const parts: string[] = [];
      for (let i = 0; i < items.length; i += 1) {
        parts.push(serPending(items[i]));
      }
      expect(parts.join(';')).assertEqual(FROM_INBOX_EXPECTED.join(';'));
    });

    it('pendingFocusAndTargetMatchRn', 0, () => {
      // chatFocusKeyOf 的 17 个向量（question/view 带 sessionId 命名空间）。
      const items: PendingItem[] = [];
      let item = fkItem('question');
      item.ref = 'q1';
      item.sessionId = 's1';
      items.push(item);
      item = fkItem('question');
      item.ref = 'q1';
      items.push(item);
      items.push(fkItem('question'));
      item = fkItem('view');
      item.ref = 'v1';
      item.sessionId = 's1';
      items.push(item);
      item = fkItem('view');
      item.ref = 'v1';
      items.push(item);
      item = fkItem('approval');
      item.ref = 'a1';
      items.push(item);
      items.push(fkItem('approval'));
      item = fkItem('secret');
      item.ref = 's1x';
      items.push(item);
      item = fkItem('connector');
      item.ref = 'c1';
      items.push(item);
      item = fkItem('mail');
      item.ref = 'm1';
      items.push(item);
      item = fkItem('learning');
      item.ref = 'l1';
      items.push(item);
      item = fkItem('computer');
      item.ref = 'ca1';
      items.push(item);
      items.push(fkItem('blocked'));
      item = fkItem('handoff');
      item.surface = 'computer';
      items.push(item);
      item = fkItem('handoff');
      item.surface = 'browser';
      items.push(item);
      items.push(fkItem('handoff'));
      item = fkItem('unknown');
      item.ref = 'x';
      items.push(item);
      const keys: string[] = [];
      for (let i = 0; i < items.length; i += 1) {
        const key = chatFocusKeyOf(items[i]);
        keys.push(key === undefined ? 'UNDEF' : key);
      }
      expect(keys.join(';')).assertEqual(
        'question:s1:q1;question::q1;UNDEF;view:s1:v1;view::v1;approval:a1;UNDEF;' +
        'secret:s1x;connector:c1;mail:m1;learning:l1;computer-ask:ca1;blocked;' +
        'handoff:computer;handoff:browser;handoff:browser;UNDEF');

      // chatTargetOf：群优先，其次 Bot；群内密钥（inboxOnly）不路由进聊天。
      expect(serTarget(chatTargetOf(targetQuestion())))
        .assertEqual('bot|b1|question:s1:q1');
      expect(serTarget(chatTargetOf(targetInboxOnlySecret()))).assertEqual('NULL');
      expect(serTarget(chatTargetOf(targetRoomView()))).assertEqual('room|room2|view::v1');
      expect(serTarget(chatTargetOf(targetGoal()))).assertEqual('NULL');
    });

    it('pendingHelpersMatchRn', 0, () => {
      // 徽标：超过 99 显示 99+。
      expect(formatInboxBadge(0)).assertEqual('0');
      expect(formatInboxBadge(7)).assertEqual('7');
      expect(formatInboxBadge(99)).assertEqual('99');
      expect(formatInboxBadge(100)).assertEqual('99+');

      // 相对时长。
      expect(formatInboxElapsed(0)).assertEqual('1s');
      expect(formatInboxElapsed(5000)).assertEqual('5s');
      expect(formatInboxElapsed(60000)).assertEqual('1m');
      expect(formatInboxElapsed(3600000)).assertEqual('1h');
      expect(formatInboxElapsed(86400000)).assertEqual('1d');
      expect(formatInboxElapsed(259200000)).assertEqual('3d');

      // 来源（群优先，其次 Bot）与过滤。
      const srcItems: PendingItem[] = [srcItem('a', 'b1'), srcItem('b', 'b2'),
        srcItem('c', 'b1', 'room1'), srcItem('d', undefined, 'room1'), srcItem('e')];
      expect(inboxSourcesOf(srcItems).join(',')).assertEqual('b1,b2,room1');
      const filterAll = filterInboxItems(srcItems, 'all');
      const keysAll: string[] = [];
      for (let i = 0; i < filterAll.length; i += 1) {
        keysAll.push(filterAll[i].key);
      }
      expect(keysAll.join(',')).assertEqual('a,b,c,d,e');
      const filterBot = filterInboxItems(srcItems, 'b1');
      const keysBot: string[] = [];
      for (let i = 0; i < filterBot.length; i += 1) {
        keysBot.push(filterBot[i].key);
      }
      expect(keysBot.join(',')).assertEqual('a,c');
      const filterRoom = filterInboxItems(srcItems, 'room1');
      const keysRoom: string[] = [];
      for (let i = 0; i < filterRoom.length; i += 1) {
        keysRoom.push(filterRoom[i].key);
      }
      expect(keysRoom.join(',')).assertEqual('c,d');
    });

    it('chatAggregationMatchRn', 0, () => {
      const team = chatAggregateFixture();
      const room1 = roomOf('room1');

      // questionsForChat：直连 + （群聊时）inbox 里同群的其它成员问题。
      const qDirect = questionsForChat(team, undefined, 'sess1');
      const qDirectParts: string[] = [];
      for (let i = 0; i < qDirect.length; i += 1) {
        qDirectParts.push(`${qDirect[i].sessionId}|${qDirect[i].question.id}|${qDirect[i].botName}`);
      }
      expect(qDirectParts.join(';')).assertEqual('sess1|q1|');
      const qRoom = questionsForChat(team, room1, 'sess1');
      const qRoomParts: string[] = [];
      for (let i = 0; i < qRoom.length; i += 1) {
        qRoomParts.push(`${qRoom[i].sessionId}|${qRoom[i].question.id}|${qRoom[i].botName}`);
      }
      expect(qRoomParts.join(';')).assertEqual('sess1|q1|;sess2|q2|Beta');

      // viewsForChat。
      const vDirect = viewsForChat(team, undefined, 'sess1');
      const vDirectParts: string[] = [];
      for (let i = 0; i < vDirect.length; i += 1) {
        vDirectParts.push(`${vDirect[i].sessionId}|${vDirect[i].view.id}`);
      }
      expect(vDirectParts.join(';')).assertEqual('sess1|v1');
      const vRoom = viewsForChat(team, room1, 'sess1');
      const vRoomParts: string[] = [];
      for (let i = 0; i < vRoom.length; i += 1) {
        vRoomParts.push(`${vRoom[i].sessionId}|${vRoom[i].view.id}`);
      }
      expect(vRoomParts.join(';')).assertEqual('sess1|v1;sess2|v2');

      // computerAsksForChat：私聊收无 roomId 的，群聊收群内的。
      const asksTeam = computerAsksFixture();
      const b1 = botOf('b1', 'Alpha');
      const asksBot = computerAsksForChat(asksTeam, b1, undefined);
      const asksBotParts: string[] = [];
      for (let i = 0; i < asksBot.length; i += 1) {
        asksBotParts.push(`${asksBot[i].id}|${asksBot[i].botId}|${asksBot[i].botName}` +
          `|${asksBot[i].appName}|${asksBot[i].roomId}`);
      }
      expect(asksBotParts.join(';')).assertEqual('ca1|b1|Alpha|Terminal|;ca3|b1|Alpha|Files|');
      const asksRoom = computerAsksForChat(asksTeam, undefined, room1);
      const asksRoomParts: string[] = [];
      for (let i = 0; i < asksRoom.length; i += 1) {
        asksRoomParts.push(`${asksRoom[i].id}|${asksRoom[i].botId}|${asksRoom[i].botName}` +
          `|${asksRoom[i].appName}|${asksRoom[i].roomId}`);
      }
      expect(asksRoomParts.join(';')).assertEqual('ca2|b2|Beta|Editor|room1');
    });
  });
}
