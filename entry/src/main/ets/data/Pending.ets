// Inbox「等你处理」的派生列表（`mobile/src/nav/pending.ts` v0.4.12 的移植）。
//
// 只读派生：不改 `data/` 的解析与合并，也不发任何端点。计数、徽标、「需要你」页、
// 侧栏标记全部共用这一份列表 —— 与 RN 的「一个来源」一致。
//
// 语义（host 发 `inbox` 就听 host 的，手机列出的与电脑一致；老 host 回退自行拼装）：
// - fromInbox：at/taskId/surface/inboxOnly（群内密钥 #2925）逐项带入；
// - fromTeam：问题→批准→密钥→连接器→邮件→电脑 asks→电脑 holds→浏览器 hold→
//   卡片→blocked→学习提案，顺序与 RN v0.4.12 一致；
// - 文案：与 RN zh 行为 1:1 —— i18n 词典有 zh 的用 zh（「请求密钥 {name}」「想发送
//   一封邮件」「浏览器交接」「需要一个密钥」），没有的按 RN 的 t() 回退显示英文
//   （如 'Wants to use {app}'、'The model failed ({code})'）。此前手译中文是未登记
//   偏差，本轮修正为与 RN zh 实际渲染一致。
//
// 哨兵约定：可选字符串用 `''` 表示 RN 的 `undefined`（status/at 用 0），注释里标明。

import {
  Approval,
  Bot,
  BrowserHold,
  ComputerAsk,
  ConnectorRequest,
  GROUP_DECIDE,
  GROUP_FIX,
  GROUP_SUGGEST,
  InboxItem,
  LearningProposal,
  MailRequest,
  Question,
  Room,
  SecretRequest,
  ShownView,
  TeamState
} from './Models';

/** 一条待办（RN `PendingItem`）。`''`/`false` 代替 RN 的 `undefined`。 */
export class PendingItem {
  key: string = '';
  kind: string = '';
  group: string = GROUP_DECIDE;
  at: number = 0;
  ref: string = '';
  botId: string = '';
  roomId: string = '';
  sessionId: string = '';
  taskId: string = '';
  surface: string = '';
  inboxOnly: boolean = false;
  summary: string = '';
}

/** 点开一条待办要去哪：Bot 会话或群会话；`focus` 是聊天尾部要展开的卡片 key。 */
export class PendingTarget {
  kind: string = 'bot';
  id: string = '';
  focus: string = '';
}

/** Inbox「新回复」的一行（未读 Bot 私聊 / 群，按时间倒序）。 */
export class UnreadReply {
  id: string = '';
  /** `'bot'` | `'room'`。 */
  kind: string = '';
  bot?: Bot;
  room?: Room;
  at: number = 0;
  preview?: string;
}

/** `questionsForChat` 的一行：会话 id + 问题 +（群里多位成员时）提问者名字。 */
export class ChatQuestion {
  sessionId: string = '';
  question: Question = new Question();
  botName: string = '';
}

/** `viewsForChat` 的一行。 */
export class ChatViewEntry {
  sessionId: string = '';
  view: ShownView = new ShownView();
}

/** `computerAsksForChat` 的一行（带 botName）。 */
export class ChatComputerAsk {
  id: string = '';
  botId: string = '';
  botName: string = '';
  appName: string = '';
  roomId: string = '';
}

/** 「需要你」页的分组标题（顺序 = 处理顺序，对齐 `inbox-text.js:INBOX_SECTIONS`）。 */
export class InboxSection {
  group: string = '';
  title: string = '';

  constructor(group: string, title: string) {
    this.group = group;
    this.title = title;
  }
}

export function inboxSections(): InboxSection[] {
  return [
    new InboxSection(GROUP_DECIDE, '等你决定'),
    new InboxSection(GROUP_FIX, '需要修复'),
    new InboxSection(GROUP_SUGGEST, 'Bot 的建议')
  ];
}

function isGroup(value: string): boolean {
  return value === GROUP_DECIDE || value === GROUP_FIX || value === GROUP_SUGGEST;
}

function botNameOf(team: TeamState): (botId: string) => string {
  const names: Map<string, string> = new Map<string, string>();
  for (let i = 0; i < team.bots.length; i += 1) {
    names.set(team.bots[i].id, team.bots[i].name);
  }
  const nameOf = (botId: string): string => {
    const name = names.get(botId);
    return name === undefined ? '' : name;
  };
  return nameOf;
}

// ---------------------------------------------------------------- 密钥（#2925）

/** 按 botId + ref 找回密钥请求本体。 */
export function secretRequestOf(team: TeamState | undefined, botId: string,
  ref: string): SecretRequest | undefined {
  if (team === undefined || botId.length === 0 || ref.length === 0) {
    return undefined;
  }
  const lists = team.secretRequests;
  if (lists === undefined) {
    return undefined;
  }
  const list = lists.get(botId);
  if (list === undefined) {
    return undefined;
  }
  for (let i = 0; i < list.length; i += 1) {
    if (list[i].id === ref) {
      return list[i];
    }
  }
  return undefined;
}

/**
 * 群内发起的密钥请求只留在发起者的 Inbox，不路由进群聊或成员私聊的尾部。
 */
export function isInboxOnlySecret(team: TeamState | undefined, item: PendingItem): boolean {
  if (item.kind !== 'secret') {
    return false;
  }
  if (item.inboxOnly) {
    return true;
  }
  const request = secretRequestOf(team, item.botId, item.ref);
  return request !== undefined && request.roomId !== undefined;
}

// ---------------------------------------------------------------- 摘要文案

/**
 * `shared/inbox-text.js:inboxSummary` 的 1:1 移植。词典策略与 RN zh 行为一致：
 * zh 词典有词条用 zh（对拍锁定 setLang('zh') 的输出，见 T020 对拍表），无词条
 * 处按 RN zh 回退英文（approval/goal 之外的拼接串无占位符，直接落中文）。
 */
export function inboxSummary(entry: InboxItem, nameOf: (botId: string) => string): string {
  const text = entry.text;
  const kind = entry.kind;
  if (kind === 'approval') {
    const what = text.length > 0 ? entry.tool + ': ' + text : entry.tool;
    return entry.taskTitle.length > 0 ? entry.taskTitle + ' · ' + what : what;
  }
  if (kind === 'secret') {
    // zh：'Asks for the secret {name}' → '请求密钥 {name}'。
    return '请求密钥 ' + text;
  }
  if (kind === 'connector') {
    // zh：'Asks to connect {name}' → '请求连接 {name}'。
    return '请求连接 ' + text;
  }
  if (kind === 'mail') {
    // zh：'Wants to send “{subject}” to {to}' → '想把“{subject}”发给 {to}'；
    //     'Wants to send “{subject}”' → '想发送“{subject}”'。
    return entry.to.length > 0
      ? '想把“' + text + '”发给 ' + entry.to
      : '想发送“' + text + '”';
  }
  if (kind === 'computer') {
    // zh：'Wants to use {app}' → '想使用 {app}'。
    return '想使用 ' + text;
  }
  if (kind === 'handoff') {
    if (text.length > 0) {
      return text;
    }
    // zh：'Handed you the computer' → '把电脑交给了你'；
    //     'Handed you its browser' → '把浏览器交给了你'。
    return entry.surface === 'computer' ? '把电脑交给了你' : '把浏览器交给了你';
  }
  if (kind === 'goal') {
    // zh：'Waiting for you · {title}' → '等你 · {title}'；'Waiting for you' → '等你处理'。
    return text.length > 0 ? '等你 · ' + text : '等你处理';
  }
  if (kind === 'blocked') {
    // zh：'The model failed ({code} {status})' → '模型出错（{code} {status}）'。
    // `status` 用 0 哨兵表示「没带」（RN 是 `status !== undefined`；host 不发 status 0）。
    return entry.status !== 0
      ? '模型出错（' + text + ' ' + String(entry.status) + '）'
      : '模型出错（' + text + '）';
  }
  if (kind === 'model') {
    // zh：'Choose a model to start' → '选好模型才能开始'。
    return '选好模型才能开始';
  }
  if (kind === 'paused') {
    // zh：'Hand-off to {name} paused' → '交给 {name} 的活已暂停'；
    //     'Hand-off paused' → '派活已暂停'。
    const name = entry.to.length > 0 ? nameOf(entry.to) : '';
    const head = name.length > 0 ? '交给 ' + name + ' 的活已暂停' : '派活已暂停';
    return text.length > 0 ? head + ' · ' + text : head;
  }
  if (kind === 'room-paused') {
    // zh：'Paused after {count} relays' → '接力 {count} 次后已暂停'。
    // RN 是 `item.count ?? item.limit ?? 0`：count 为 0 是真值（暂停在中继前），
    // 只有「没带」才回退 limit —— count/limit 用可选字段区分（T020 对拍修正）。
    const count = entry.count !== undefined ? entry.count
      : (entry.limit !== undefined ? entry.limit : 0);
    return '接力 ' + String(count) + ' 次后已暂停';
  }
  return text;
}

// ---------------------------------------------------------------- 派生

/** 全部待办，按电脑端的顺序。`team === undefined`（还没连上）时返回空列表。 */
export function pendingItemsOf(team: TeamState | undefined): PendingItem[] {
  if (team === undefined) {
    return [];
  }
  // 与 RN 一致：只要本次带了 `inbox` 块就听电脑端的（哪怕列表是空的），
  // 只有「没带」才回退到旧 host 的自行拼装。
  if (team.inbox !== undefined) {
    return fromInbox(team, team.inbox.items);
  }
  return fromTeam(team);
}

export function pendingCountOf(team: TeamState | undefined): number {
  return pendingItemsOf(team).length;
}

function fromInbox(team: TeamState, items: InboxItem[]): PendingItem[] {
  const nameOf = botNameOf(team);
  const out: PendingItem[] = [];
  for (let i = 0; i < items.length; i += 1) {
    const entry = items[i];
    if (entry.id.length === 0 || !isGroup(entry.group)) {
      continue;
    }
    const row = new PendingItem();
    row.key = entry.id;
    row.kind = entry.kind;
    row.group = entry.group;
    row.at = Number.isFinite(entry.at) ? entry.at : 0;
    row.ref = entry.ref;
    if (entry.botId !== undefined) {
      row.botId = entry.botId;
    }
    if (entry.roomId !== undefined) {
      row.roomId = entry.roomId;
    }
    if (entry.sessionId !== undefined) {
      row.sessionId = entry.sessionId;
    }
    if (entry.taskId !== undefined) {
      row.taskId = entry.taskId;
    }
    row.surface = entry.surface;
    if (entry.kind === 'secret') {
      const request = secretRequestOf(team, row.botId, row.ref);
      if (request !== undefined && request.roomId !== undefined) {
        row.inboxOnly = true;
      }
    }
    row.summary = inboxSummary(entry, nameOf);
    out.push(row);
  }
  return out;
}

/**
 * `ds-bot/src/shared/mark-states.js:isComputerHandoff`（T023 起导出，ChatPage
 * 的 computerHold 判定用）。注意用**这份**而不是 `WorkMarks.ets` 的
 * `Object` 版：本工程解析后的 `BrowserHold` 是哨兵模型（`callId: ''` 表示
 * 未带），`record['callId'] !== undefined` 会对任何解析实例恒真；这里按
 * 哨兵语义判 `callId.length > 0`。
 */
export function isComputerHandoff(hold: BrowserHold): boolean {
  return hold.by === 'bot' || hold.fromBot || hold.callId.length > 0 ||
    (hold.reason.length > 0 && hold.reason !== 'takeover');
}

// 老 host（或没带 inbox 的 demo 模式）：从 team 各字段自行拼。顺序与 RN 一致。
function fromTeam(team: TeamState): PendingItem[] {
  const out: PendingItem[] = [];
  const botById: Map<string, Bot> = new Map<string, Bot>();
  const botBySession: Map<string, Bot> = new Map<string, Bot>();
  for (let i = 0; i < team.bots.length; i += 1) {
    const bot = team.bots[i];
    botById.set(bot.id, bot);
    botBySession.set(bot.sessionId !== undefined && bot.sessionId.length > 0 ? bot.sessionId : bot.id, bot);
  }

  const questions = team.questions;
  if (questions !== undefined) {
    questions.forEach((question: Question, sessionId: string) => {
      const bot = botBySession.get(sessionId);
      if (bot === undefined) {
        return;
      }
      const row = new PendingItem();
      row.kind = 'question';
      row.group = GROUP_DECIDE;
      row.key = 'q-' + question.id;
      row.ref = question.id;
      row.botId = bot.id;
      row.sessionId = sessionId;
      row.summary = question.question;
      out.push(row);
    });
  }

  const approvals: Approval[] = team.work === undefined ? [] : team.work.approvals;
  for (let i = 0; i < approvals.length; i += 1) {
    const approval = approvals[i];
    if (!approval.answerable || !botById.has(approval.botId)) {
      continue;
    }
    const parts: string[] = [];
    if (approval.taskTitle.length > 0) {
      parts.push(approval.taskTitle);
    }
    if (approval.tool.length > 0) {
      parts.push(approval.tool);
    }
    if (approval.reason.length > 0) {
      parts.push(approval.reason);
    }
    const row = new PendingItem();
    row.kind = 'approval';
    row.group = GROUP_DECIDE;
    row.key = 'a-' + approval.id;
    row.at = Number.isFinite(approval.at) ? approval.at : 0;
    row.ref = approval.id;
    row.botId = approval.botId;
    row.sessionId = approval.sessionId;
    if (approval.roomId !== undefined) {
      row.roomId = approval.roomId;
    }
    if (approval.taskId !== undefined) {
      row.taskId = approval.taskId;
    }
    row.summary = parts.join(' · ');
    out.push(row);
  }

  const secrets = team.secretRequests;
  if (secrets !== undefined) {
    secrets.forEach((list: SecretRequest[], botId: string) => {
      if (!botById.has(botId)) {
        return;
      }
      for (let i = 0; i < list.length; i += 1) {
        const request = list[i];
        if (request.status !== 'pending') {
          continue;
        }
        const row = new PendingItem();
        row.kind = 'secret';
        row.group = GROUP_DECIDE;
        row.key = 's-' + request.id;
        row.ref = request.id;
        row.botId = botId;
        if (request.roomId !== undefined) {
          row.inboxOnly = true;
        } else if (request.sessionId !== undefined) {
          row.sessionId = request.sessionId;
        }
        row.summary = request.name.length > 0 ? '请求密钥 ' + request.name : '需要一个密钥';
        out.push(row);
      }
    });
  }

  const connectors = team.connectorRequests;
  if (connectors !== undefined) {
    connectors.forEach((list: ConnectorRequest[], botId: string) => {
      const bot = botById.get(botId);
      if (bot === undefined) {
        return;
      }
      for (let i = 0; i < list.length; i += 1) {
        const request = list[i];
        if (request.status !== 'pending') {
          continue;
        }
        const name = request.name.length > 0 ? request.name : request.connectorId;
        const row = new PendingItem();
        row.kind = 'connector';
        row.group = GROUP_DECIDE;
        row.key = 'c-' + request.id;
        row.ref = request.id;
        row.botId = botId;
        // zh：'{bot} needs {name}' → '{bot} 需要 {name}'。
        row.summary = request.purpose.length > 0 ? name + ' · ' + request.purpose : bot.name + ' 需要 ' + name;
        out.push(row);
      }
    });
  }

  const mails = team.mailRequests;
  if (mails !== undefined) {
    mails.forEach((list: MailRequest[], botId: string) => {
      if (!botById.has(botId)) {
        return;
      }
      for (let i = 0; i < list.length; i += 1) {
        const request = list[i];
        if (request.status !== 'pending') {
          continue;
        }
        const row = new PendingItem();
        row.kind = 'mail';
        row.group = GROUP_DECIDE;
        row.key = 'm-' + request.id;
        row.ref = request.id;
        row.botId = botId;
        if (request.sessionId.length > 0) {
          row.sessionId = request.sessionId;
        }
        // zh：'Wants to send “{subject}” to {to}' → '想把“{subject}”发给 {to}'；
        //     'Wants to send “{subject}”' → '想发送“{subject}”'；
        //     'Wants to send an email' → '想发送一封邮件'。
        row.summary = request.to.length > 0
          ? '想把“' + request.subject + '”发给 ' + request.to
          : (request.subject.length > 0 ? '想发送“' + request.subject + '”' : '想发送一封邮件');
        out.push(row);
      }
    });
  }

  const live = team.computerLive;
  if (live !== undefined) {
    live.asks.forEach((ask: ComputerAsk, askKey: string) => {
      if (!botById.has(ask.botId)) {
        return;
      }
      const row = new PendingItem();
      row.kind = 'computer';
      row.group = GROUP_DECIDE;
      row.key = 'ca-' + ask.id;
      row.ref = ask.id;
      row.botId = ask.botId;
      if (ask.roomId.length > 0) {
        row.roomId = ask.roomId;
      }
      // zh：'Wants to use {app}' → '想使用 {app}'。
      row.summary = '想使用 ' + ask.appName;
      out.push(row);
    });
    live.holds.forEach((hold: BrowserHold, botId: string) => {
      if (!botById.has(botId) || !isComputerHandoff(hold)) {
        return;
      }
      const row = new PendingItem();
      row.kind = 'handoff';
      row.group = GROUP_DECIDE;
      const id = hold.id.length > 0 ? hold.id : botId;
      row.key = 'ch-' + id;
      row.ref = id;
      row.botId = botId;
      row.surface = 'computer';
      // zh：'Handed you the computer' → '把电脑交给了你'。
      row.summary = hold.note.length > 0 ? hold.note
        : (hold.reason.length > 0 ? hold.reason : '把电脑交给了你');
      out.push(row);
    });
  }

  const holds = team.browserHolds;
  if (holds !== undefined) {
    holds.forEach((hold: BrowserHold, botId: string) => {
      if (hold.callId.length === 0 || !botById.has(botId)) {
        return;
      }
      const row = new PendingItem();
      row.kind = 'handoff';
      row.group = GROUP_DECIDE;
      row.key = 'h-' + hold.callId;
      row.ref = hold.callId;
      row.botId = botId;
      row.surface = 'browser';
      row.summary = hold.note.length > 0 ? hold.note
        : (hold.reason.length > 0 ? hold.reason : '浏览器交接');
      out.push(row);
    });
  }

  const views = team.views;
  if (views !== undefined) {
    views.forEach((view: ShownView, sessionId: string) => {
      const bot = botBySession.get(sessionId);
      if (bot === undefined) {
        return;
      }
      const ref = view.id.length > 0 ? view.id : sessionId;
      const row = new PendingItem();
      row.kind = 'view';
      row.group = GROUP_DECIDE;
      row.key = 'v-' + ref;
      row.ref = ref;
      row.botId = bot.id;
      row.sessionId = sessionId;
      row.summary = view.title.length > 0 ? view.title : 'View';
      out.push(row);
    });
  }

  for (let i = 0; i < team.bots.length; i += 1) {
    const bot = team.bots[i];
    if (bot.blocked === undefined) {
      continue;
    }
    const blocked = bot.blocked;
    const row = new PendingItem();
    row.kind = 'blocked';
    row.group = GROUP_FIX;
    row.key = 'blocked-' + bot.id;
    row.at = Number.isFinite(blocked.at) ? blocked.at : 0;
    row.ref = bot.id;
    row.botId = bot.id;
    if (blocked.roomId !== undefined) {
      row.roomId = blocked.roomId;
    }
    if (blocked.sessionId !== undefined && blocked.sessionId.length > 0) {
      row.sessionId = blocked.sessionId;
    } else if (bot.sessionId !== undefined) {
      row.sessionId = bot.sessionId;
    }
    // zh：'The model failed ({code} {status})' → '模型出错（{code} {status}）'。
    row.summary = blocked.status !== 0
      ? '模型出错（' + blocked.code + ' ' + String(blocked.status) + '）'
      : '模型出错（' + blocked.code + '）';
    out.push(row);
  }

  const learning = team.learning;
  if (learning !== undefined) {
    learning.forEach((list: LearningProposal[], botId: string) => {
      if (!botById.has(botId)) {
        return;
      }
      for (let i = 0; i < list.length; i += 1) {
        const proposal = list[i];
        const row = new PendingItem();
        row.kind = 'learning';
        row.group = GROUP_SUGGEST;
        row.key = 'learning-' + proposal.id;
        row.ref = proposal.id;
        row.botId = botId;
        row.summary = proposal.kind === 'agents'
          ? proposal.folder + '/AGENTS.md'
          : 'skills/' + proposal.name + '/SKILL.md';
        out.push(row);
      }
    });
  }

  return out;
}

// ---------------------------------------------------------------- Inbox 辅助

/** 徽标：超过 99 显示 `99+`。 */
export function formatInboxBadge(count: number): string {
  return count > 99 ? '99+' : String(count);
}

/** 窄卡头用的相对时长：`3s` / `45s` / `3m` / `2h` / `3d`。 */
export function formatInboxElapsed(ms: number): string {
  const total = Math.max(1, Math.floor(ms / 1000));
  if (total < 60) {
    return String(total) + 's';
  }
  const minutes = Math.floor(total / 60);
  if (minutes < 60) {
    return String(minutes) + 'm';
  }
  const hours = Math.floor(minutes / 60);
  if (hours < 24) {
    return String(hours) + 'h';
  }
  return String(Math.floor(hours / 24)) + 'd';
}

/** 去重后的来源（群优先，其次 Bot），按首次出现顺序。 */
export function inboxSourcesOf(items: PendingItem[]): string[] {
  const sources: string[] = [];
  for (let i = 0; i < items.length; i += 1) {
    const id = items[i].roomId.length > 0 ? items[i].roomId : items[i].botId;
    if (id.length > 0 && sources.indexOf(id) < 0) {
      sources.push(id);
    }
  }
  return sources;
}

/** 按来源药丸过滤（'all'、botId 或 roomId）。 */
export function filterInboxItems(items: PendingItem[], who: string): PendingItem[] {
  const out: PendingItem[] = [];
  for (let i = 0; i < items.length; i += 1) {
    if (who === 'all' || items[i].botId === who || items[i].roomId === who) {
      out.push(items[i]);
    }
  }
  return out;
}

/** `team/mark-state.ts:hasUnreadBotReply`：最后一条是 Bot 回复且未被读过。 */
export function hasUnreadBotReply(bot: Bot, unreadAtBotReply: boolean): boolean {
  return unreadAtBotReply && bot.lastBotAt !== undefined &&
    (bot.lastAt === undefined || bot.lastAt >= bot.lastBotAt);
}

/**
 * 有未读回复的会话（Bot 私聊 + 群），按时间倒序，供 Inbox「新回复」用。
 * `isUnreadFn` 是既有的已读判定（与侧栏标记同一份）。
 */
export function inboxUnreadRepliesOf(team: TeamState | undefined, hostId: string,
  isUnreadFn: (hostId: string, id: string, lastAt: number | undefined, open: boolean) => boolean): UnreadReply[] {
  if (team === undefined || hostId.length === 0) {
    return [];
  }
  const replies: UnreadReply[] = [];
  for (let i = 0; i < team.bots.length; i += 1) {
    const bot = team.bots[i];
    if (bot.hidden) {
      continue;
    }
    if (!hasUnreadBotReply(bot, isUnreadFn(hostId, bot.id, bot.lastBotAt, false))) {
      continue;
    }
    const reply = new UnreadReply();
    reply.id = bot.id;
    reply.kind = 'bot';
    reply.bot = bot;
    reply.at = bot.lastBotAt !== undefined ? bot.lastBotAt : (bot.lastAt !== undefined ? bot.lastAt : 0);
    reply.preview = bot.preview;
    replies.push(reply);
  }
  const rooms = team.rooms === undefined ? [] : team.rooms;
  for (let i = 0; i < rooms.length; i += 1) {
    const room = rooms[i];
    if (room.hidden) {
      continue;
    }
    if (!isUnreadFn(hostId, room.id, room.lastAt, false)) {
      continue;
    }
    const reply = new UnreadReply();
    reply.id = room.id;
    reply.kind = 'room';
    reply.room = room;
    reply.at = room.lastAt !== undefined ? room.lastAt : 0;
    reply.preview = room.preview;
    replies.push(reply);
  }
  replies.sort((a: UnreadReply, b: UnreadReply): number => b.at - a.at);
  return replies;
}

// ---------------------------------------------------------------- 标记 / 跳转

/** 群里的卡等在群里，不在成员私聊（#1623）；群内密钥只留 Inbox（#2925）。 */
export function botHasPending(team: TeamState | undefined, bot: Bot): boolean {
  const items = pendingItemsOf(team);
  for (let i = 0; i < items.length; i += 1) {
    const item = items[i];
    if (item.botId === bot.id && item.roomId.length === 0 && !isInboxOnlySecret(team, item)) {
      return true;
    }
  }
  return false;
}

export function roomHasPending(team: TeamState | undefined, room: Room): boolean {
  const items = pendingItemsOf(team);
  for (let i = 0; i < items.length; i += 1) {
    if (items[i].roomId === room.id) {
      return true;
    }
  }
  return false;
}

/**
 * 这条待办落在聊天里的哪个 focus key（尾部卡片/内联卡的锚点）。
 * question/view 带 sessionId 命名空间，同一群两个成员的问题不会共享 focus；
 * 没 sessionId 的老 host 退化为 `question::ref`，聊天侧按后缀仍能匹配。
 * 返回 `undefined` = 没有对应锚点（如 paused）。
 */
export function chatFocusKeyOf(item: PendingItem): string | undefined {
  const ref = item.ref;
  if (item.kind === 'question') {
    return item.sessionId.length > 0 ? 'question:' + item.sessionId + ':' + ref
      : (ref.length > 0 ? 'question::' + ref : undefined);
  }
  if (item.kind === 'view') {
    return item.sessionId.length > 0 ? 'view:' + item.sessionId + ':' + ref
      : (ref.length > 0 ? 'view::' + ref : undefined);
  }
  if (item.kind === 'approval') {
    return ref.length > 0 ? 'approval:' + ref : undefined;
  }
  if (item.kind === 'secret') {
    return ref.length > 0 ? 'secret:' + ref : undefined;
  }
  if (item.kind === 'connector') {
    return ref.length > 0 ? 'connector:' + ref : undefined;
  }
  if (item.kind === 'mail') {
    return ref.length > 0 ? 'mail:' + ref : undefined;
  }
  if (item.kind === 'learning') {
    return ref.length > 0 ? 'learning:' + ref : undefined;
  }
  if (item.kind === 'computer') {
    return ref.length > 0 ? 'computer-ask:' + ref : undefined;
  }
  if (item.kind === 'blocked') {
    return 'blocked';
  }
  if (item.kind === 'handoff') {
    return item.surface === 'computer' ? 'handoff:computer' : 'handoff:browser';
  }
  return undefined;
}

/** 旧名保留（pre-PR-4 的调用方兼容）。 */
export function dockFocusKeyOf(item: PendingItem): string | undefined {
  return chatFocusKeyOf(item);
}

/** 这条待办在哪个会话里：群优先，其次 Bot。群内密钥（inboxOnly）不路由进聊天。 */
export function chatTargetOf(entry: PendingItem): PendingTarget | undefined {
  if (entry.inboxOnly) {
    return undefined;
  }
  let base: PendingTarget | undefined = undefined;
  if (entry.roomId.length > 0) {
    base = new PendingTarget();
    base.kind = 'room';
    base.id = entry.roomId;
  } else if (entry.botId.length > 0) {
    base = new PendingTarget();
    base.kind = 'bot';
    base.id = entry.botId;
  }
  if (base === undefined) {
    return undefined;
  }
  const focus = chatFocusKeyOf(entry);
  base.focus = focus === undefined ? '' : focus;
  return base;
}

// ---------------------------------------------------------------- 聊天内聚合

/** 聊天尾部要渲染的问题：直连会话的 + （群聊时）inbox 里同群的其它成员问题。 */
export function questionsForChat(team: TeamState | undefined, room: Room | undefined,
  sessionId: string): ChatQuestion[] {
  const result: ChatQuestion[] = [];
  if (team === undefined) {
    return result;
  }
  const seen: Set<string> = new Set<string>();
  const questions = team.questions;
  if (sessionId.length > 0 && questions !== undefined) {
    const direct = questions.get(sessionId);
    if (direct !== undefined) {
      seen.add(sessionId);
      const entry = new ChatQuestion();
      entry.sessionId = sessionId;
      entry.question = direct;
      result.push(entry);
    }
  }
  if (room !== undefined && team.inbox !== undefined) {
    const nameOf = botNameOf(team);
    const items = team.inbox.items;
    for (let i = 0; i < items.length; i += 1) {
      const item = items[i];
      if (item.roomId !== room.id || item.kind !== 'question' ||
        item.sessionId === undefined || seen.has(item.sessionId)) {
        continue;
      }
      const question = questions === undefined ? undefined : questions.get(item.sessionId);
      if (question === undefined) {
        continue;
      }
      seen.add(item.sessionId);
      const entry = new ChatQuestion();
      entry.sessionId = item.sessionId;
      entry.question = question;
      if (item.botId !== undefined) {
        entry.botName = nameOf(item.botId);
      }
      result.push(entry);
    }
  }
  return result;
}

/** 聊天尾部要渲染的卡片（视图）。 */
export function viewsForChat(team: TeamState | undefined, room: Room | undefined,
  sessionId: string): ChatViewEntry[] {
  const result: ChatViewEntry[] = [];
  if (team === undefined) {
    return result;
  }
  const seen: Set<string> = new Set<string>();
  const views = team.views;
  if (sessionId.length > 0 && views !== undefined) {
    const direct = views.get(sessionId);
    if (direct !== undefined) {
      seen.add(sessionId);
      const entry = new ChatViewEntry();
      entry.sessionId = sessionId;
      entry.view = direct;
      result.push(entry);
    }
  }
  if (room !== undefined && team.inbox !== undefined) {
    const items = team.inbox.items;
    for (let i = 0; i < items.length; i += 1) {
      const item = items[i];
      if (item.roomId !== room.id || item.kind !== 'view' ||
        item.sessionId === undefined || seen.has(item.sessionId)) {
        continue;
      }
      const view = views === undefined ? undefined : views.get(item.sessionId);
      if (view === undefined) {
        continue;
      }
      seen.add(item.sessionId);
      const entry = new ChatViewEntry();
      entry.sessionId = item.sessionId;
      entry.view = view;
      result.push(entry);
    }
  }
  return result;
}

/** 聊天尾部的电脑使用请求：群聊收群内的，私聊收无 roomId 的。 */
export function computerAsksForChat(team: TeamState | undefined, bot: Bot | undefined,
  room: Room | undefined): ChatComputerAsk[] {
  const out: ChatComputerAsk[] = [];
  if (team === undefined || team.computerLive === undefined) {
    return out;
  }
  const nameOf = botNameOf(team);
  team.computerLive.asks.forEach((ask: ComputerAsk, askKey: string) => {
    if (room !== undefined) {
      if (ask.roomId !== room.id) {
        return;
      }
    } else if (bot !== undefined) {
      if (ask.botId !== bot.id || ask.roomId.length > 0) {
        return;
      }
    } else {
      return;
    }
    const row = new ChatComputerAsk();
    row.id = ask.id;
    row.botId = ask.botId;
    row.appName = ask.appName;
    row.roomId = ask.roomId;
    const name = nameOf(ask.botId);
    row.botName = name.length > 0 ? name : (bot !== undefined ? bot.name : '');
    out.push(row);
  });
  return out;
}

// ---------------------------------------------------------------- Inbox 页辅助（T053）

/**
 * 待办标签键（RN `shared/inbox-text.js:inboxTag`）：`TAGS[kind] ?? 'Alert'`。
 * 这里返回 RN 的英文键，翻译交给 `inboxTagText`（与 RN `t()` 同口径）。
 */
const INBOX_TAGS: Record<string, string> = {
  'approval': 'Approval',
  'question': 'Question',
  'view': 'Form',
  'secret': 'Secret',
  'connector': 'Connector',
  'mail': 'Email',
  'computer': 'Computer',
  'handoff': 'Hand-off',
  'goal': 'Goal',
  'blocked': 'Stopped',
  'model': 'No model',
  'paused': 'Paused',
  'room-paused': 'Paused',
  'learning': 'Proposal'
};

export function inboxTag(item: PendingItem): string {
  const tag = INBOX_TAGS[item.kind];
  return tag === undefined ? 'Alert' : tag;
}

/**
 * 标签文案：RN 走 `t(inboxTag(row))`。zh 实际渲染值按 RN i18n 的
 * 「MOBILE_ZH → desktop ZH 回退」顺序逐条跑出来（T054 核对，`setLang('zh')`）：
 * Approval→审批、Question→追问、Form→表单、Secret→密钥、Connector→连接器、
 * Email→邮件、Computer→电脑、Hand-off→交接、Goal→目标、Stopped→已终止、
 * No model→未选模型、Paused→已暂停、Proposal→提议、Alert→提醒。
 * （用 desktop 词典的值，不是 i18n.ts 里被覆盖的移动端同名条目。）
 */
const INBOX_TAG_ZH: Record<string, string> = {
  'Approval': '审批',
  'Question': '追问',
  'Form': '表单',
  'Secret': '密钥',
  'Connector': '连接器',
  'Email': '邮件',
  'Computer': '电脑',
  'Hand-off': '交接',
  'Goal': '目标',
  'Stopped': '已终止',
  'No model': '未选模型',
  'Paused': '已暂停',
  'Proposal': '提议',
  'Alert': '提醒'
};

export function inboxTagText(item: PendingItem): string {
  const tag = INBOX_TAG_ZH[inboxTag(item)];
  return tag === undefined ? inboxTag(item) : tag;
}

/** RN `ui/phrases.ts:roomTitle`：默认名 `You…` 按当前语言改写。 */
export function inboxRoomTitle(room: Room): string {
  if (room.named || (room.name !== 'You' && !room.name.startsWith('You, '))) {
    return room.name;
  }
  return '你' + room.name.substring(3);
}

/**
 * RN `chat/settled.ts:cleanPreview`：把卡答复的上下文前缀剥成一句话预览。
 * `''` 代 RN 的 `undefined`（调用方按空串判空）。
 */
export function cleanInboxPreview(raw: string | undefined): string {
  if (raw === undefined || raw.trim().length === 0) {
    return '';
  }
  let text = raw;
  const longNote = new RegExp('^\\[A long message: \\d+ characters\\.[^\\]\\n]*\\]\\r?\\n');
  text = text.replace(longNote, '').trim();
  const handoff = new RegExp('^\\[Browser handoff\\]\\s*([^\\s—]+)(?:\\s*—\\s*(.+?))?\\s+Answer:\\s*\\S+$', 's').exec(text);
  if (handoff !== null) {
    const title = handoffTitleOf(handoff[1]);
    return handoff[2] !== undefined ? title + ' · ' + handoff[2].trim() : title;
  }
  const qAnswer = new RegExp('^\\[Answer to question card\\]\\s*(.+?)\\s+Answer:\\s*(.+)$', 's').exec(text);
  if (qAnswer !== null) {
    const answer = qAnswer[2].trim();
    return answer === '(skipped)' ? qAnswer[1].trim() : answer;
  }
  const qCard = new RegExp('^\\[Question card\\]\\s*(.+?)(?:\\s+Options:\\s*.+)?$', 's').exec(text);
  if (qCard !== null) {
    return qCard[1].trim();
  }
  return text;
}

/** RN `settled.ts:handoffTitleOf`（zh 文案取自 i18n.ts）。 */
function handoffTitleOf(reason: string): string {
  if (reason === 'sign-in') {
    return '需要登录';
  }
  if (reason === 'verification') {
    return '需要验证';
  }
  if (reason === 'confirmation') {
    return '需要确认';
  }
  return '请接手浏览器';
}

/**
 * RN `NeedsYou.tsx:hasOwnAction`：这条待办在 Inbox 里是否有自己的操作入口。
 * `canCallEndpoint('resume', native)` 在原生恒真（D-054）→ blocked 视为有操作。
 */
export function inboxHasOwnAction(team: TeamState | undefined, item: PendingItem, bot: Bot | undefined): boolean {
  if (team === undefined) {
    return false;
  }
  if (item.kind === 'approval') {
    const work = team.work;
    if (bot === undefined || work === undefined || work.approvals === undefined) {
      return false;
    }
    for (let i = 0; i < work.approvals.length; i += 1) {
      if (work.approvals[i].id === item.ref) {
        return true;
      }
    }
    return false;
  }
  if (item.kind === 'computer') {
    const live = team.computerLive;
    return bot !== undefined && item.ref.length > 0 && live !== undefined && live.asks.get(item.ref) !== undefined;
  }
  if (item.kind === 'question') {
    return item.sessionId.length > 0 && team.questions !== undefined && team.questions.get(item.sessionId) !== undefined;
  }
  if (item.kind === 'view') {
    return item.sessionId.length > 0 && team.views !== undefined && team.views.get(item.sessionId) !== undefined;
  }
  if (item.kind === 'secret') {
    return bot !== undefined && secretRequestOf(team, item.botId, item.ref) !== undefined;
  }
  if (item.kind === 'connector') {
    if (bot === undefined || item.botId.length === 0 || team.connectorRequests === undefined) {
      return false;
    }
    const list = team.connectorRequests.get(item.botId);
    if (list === undefined) {
      return false;
    }
    for (let i = 0; i < list.length; i += 1) {
      if (list[i].id === item.ref) {
        return true;
      }
    }
    return false;
  }
  if (item.kind === 'mail') {
    if (bot === undefined || item.botId.length === 0 || team.mailRequests === undefined) {
      return false;
    }
    const list = team.mailRequests.get(item.botId);
    if (list === undefined) {
      return false;
    }
    for (let i = 0; i < list.length; i += 1) {
      if (list[i].id === item.ref) {
        return true;
      }
    }
    return false;
  }
  if (item.kind === 'handoff') {
    if (bot === undefined || item.botId.length === 0) {
      return false;
    }
    if (item.surface === 'computer') {
      const live = team.computerLive;
      return live !== undefined && isComputerHandoff(live.holds.get(item.botId) ?? new BrowserHold());
    }
    const holds = team.browserHolds;
    if (holds === undefined) {
      return false;
    }
    const hold = holds.get(item.botId);
    return hold !== undefined && hold.callId.length > 0;
  }
  if (item.kind === 'room-paused') {
    return item.roomId.length > 0;
  }
  if (item.kind === 'blocked') {
    return item.botId.length > 0;
  }
  if (item.kind === 'learning') {
    if (item.botId.length === 0 || team.learning === undefined) {
      return false;
    }
    const list = team.learning.get(item.botId);
    if (list === undefined) {
      return false;
    }
    for (let i = 0; i < list.length; i += 1) {
      if (list[i].id === item.ref) {
        return true;
      }
    }
    return false;
  }
  return false;
}