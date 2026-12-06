// 「需要你」的派生列表（`mobile/src/nav/pending.ts` 的移植）。
//
// 只读派生：不改 `data/` 的解析与合并，也不发任何端点。计数、徽标、「需要你」页
// 三处共用这一份列表 —— 与 RN 的「一个来源」一致。
//
// 语义（ADR-2 T2）：host 发 `inbox` 就用 host 的分组（手机列出的与电脑一致）；
// 老 host 没有 `inbox` 时，回退到 `questions/views/work.approvals/secretRequests/
// connectorRequests/browserHolds/learning` 自行拼。

import {
  Approval,
  Bot,
  BrowserHold,
  ConnectorRequest,
  GROUP_DECIDE,
  GROUP_FIX,
  GROUP_SUGGEST,
  InboxItem,
  LearningProposal,
  Question,
  SecretRequest,
  ShownView,
  TeamState
} from './Models';

/** 一条待办。字段全是基本类型，`undefined` 用空串代替（列表里不需要区分）。 */
export class PendingItem {
  key: string = '';
  kind: string = '';
  group: string = GROUP_DECIDE;
  ref: string = '';
  botId: string = '';
  roomId: string = '';
  sessionId: string = '';
  summary: string = '';
}

/** 点开一条待办要去哪：Bot 会话或群会话，`focus` 是 Dock 里要展开的卡片 key。 */
export class PendingTarget {
  kind: string = 'bot';
  id: string = '';
  focus: string = '';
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
    new InboxSection(GROUP_SUGGEST, '建议')
  ];
}

function isGroup(value: string): boolean {
  return value === GROUP_DECIDE || value === GROUP_FIX || value === GROUP_SUGGEST;
}

function item(
  kind: string, group: string, key: string, summary: string): PendingItem {
  const out = new PendingItem();
  out.kind = kind;
  out.group = group;
  out.key = key;
  out.summary = summary;
  return out;
}

// ---------------------------------------------------------------- 摘要文案

/** `inbox-text.js:inboxSummary` 的中文版。 */
export function inboxSummary(entry: InboxItem, nameOf: (botId: string) => string): string {
  const text = entry.text;
  const kind = entry.kind;
  if (kind === 'approval') {
    const what = text.length > 0 ? entry.tool + '：' + text : entry.tool;
    return entry.taskTitle.length > 0 ? entry.taskTitle + ' · ' + what : what;
  }
  if (kind === 'secret') {
    return '需要密钥 ' + text;
  }
  if (kind === 'connector') {
    return '请求连接 ' + text;
  }
  if (kind === 'mail') {
    return entry.to.length > 0 ? '想发送「' + text + '」给 ' + entry.to : '想发送「' + text + '」';
  }
  if (kind === 'computer') {
    return '想使用 ' + text;
  }
  if (kind === 'handoff') {
    if (text.length > 0) {
      return text;
    }
    return entry.surface === 'computer' ? '把电脑交给你了' : '把浏览器交给你了';
  }
  if (kind === 'goal') {
    return text.length > 0 ? '等你 · ' + text : '等你';
  }
  if (kind === 'blocked') {
    return entry.status !== 0 ? '模型失败（' + text + ' ' + String(entry.status) + '）' : '模型失败（' + text + '）';
  }
  if (kind === 'model') {
    return '选一个模型才能开始';
  }
  if (kind === 'paused') {
    const to = entry.to.length > 0 ? nameOf(entry.to) : '';
    const head = to.length > 0 ? '交接给 ' + to + ' 已暂停' : '交接已暂停';
    return text.length > 0 ? head + ' · ' + text : head;
  }
  if (kind === 'room-paused') {
    const count = entry.count !== 0 ? entry.count : entry.limit;
    return '转述 ' + String(count) + ' 次后暂停';
  }
  return text;
}

// ---------------------------------------------------------------- 派生

/** 全部待办，按电脑端的顺序。`team === undefined`（还没连上）时返回空列表。 */
export function pendingItemsOf(team: TeamState | undefined): PendingItem[] {
  if (team === undefined) {
    return [];
  }
  const inbox = team.inbox;
  // 与 RN 一致：只要本次带了 `inbox` 块就听电脑端的（哪怕列表是空的），
  // 只有「没带」才回退到旧 host 的自行拼装。
  if (inbox !== undefined) {
    return fromInbox(team, inbox.items);
  }
  return fromTeam(team);
}

export function pendingCountOf(team: TeamState | undefined): number {
  return pendingItemsOf(team).length;
}

/** 某一组的待办。 */
export function pendingInGroup(team: TeamState | undefined, group: string): PendingItem[] {
  const all = pendingItemsOf(team);
  const out: PendingItem[] = [];
  for (let i = 0; i < all.length; i += 1) {
    if (all[i].group === group) {
      out.push(all[i]);
    }
  }
  return out;
}

function botNamesOf(team: TeamState): Map<string, string> {
  const names: Map<string, string> = new Map<string, string>();
  for (let i = 0; i < team.bots.length; i += 1) {
    names.set(team.bots[i].id, team.bots[i].name);
  }
  return names;
}

function fromInbox(team: TeamState, items: InboxItem[]): PendingItem[] {
  const names = botNamesOf(team);
  const nameOf = (botId: string): string => {
    const name = names.get(botId);
    return name === undefined ? '' : name;
  };
  const out: PendingItem[] = [];
  for (let i = 0; i < items.length; i += 1) {
    const entry = items[i];
    if (entry.id.length === 0 || !isGroup(entry.group)) {
      continue;
    }
    const row = item(entry.kind, entry.group, entry.id, inboxSummary(entry, nameOf));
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
    out.push(row);
  }
  return out;
}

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
      const row = item('question', GROUP_DECIDE, 'q-' + question.id, question.question);
      row.ref = question.id;
      row.botId = bot.id;
      row.sessionId = sessionId;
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
    const row = item('approval', GROUP_DECIDE, 'a-' + approval.id, parts.join(' · '));
    row.ref = approval.id;
    row.botId = approval.botId;
    row.sessionId = approval.sessionId;
    if (approval.roomId !== undefined) {
      row.roomId = approval.roomId;
    }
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
        const row = item('secret', GROUP_DECIDE, 's-' + request.id,
          request.name.length > 0 ? '需要密钥 ' + request.name : '需要一个密钥');
        row.ref = request.id;
        row.botId = botId;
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
        const row = item('connector', GROUP_DECIDE, 'c-' + request.id,
          request.purpose.length > 0 ? name + ' · ' + request.purpose : bot.name + ' 需要 ' + name);
        row.ref = request.id;
        row.botId = botId;
        out.push(row);
      }
    });
  }

  const holds = team.browserHolds;
  if (holds !== undefined) {
    holds.forEach((hold: BrowserHold, botId: string) => {
      if (hold.callId.length === 0 || !botById.has(botId)) {
        return;
      }
      const summary = hold.note.length > 0 ? hold.note : (hold.reason.length > 0 ? hold.reason : '浏览器交接');
      const row = item('handoff', GROUP_DECIDE, 'h-' + hold.callId, summary);
      row.ref = hold.callId;
      row.botId = botId;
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
      const row = item('view', GROUP_DECIDE, 'v-' + ref, view.title.length > 0 ? view.title : '卡片');
      row.ref = ref;
      row.botId = bot.id;
      row.sessionId = sessionId;
      out.push(row);
    });
  }

  const learning = team.learning;
  if (learning !== undefined) {
    learning.forEach((list: LearningProposal[], botId: string) => {
      if (!botById.has(botId)) {
        return;
      }
      for (let i = 0; i < list.length; i += 1) {
        const proposal = list[i];
        const summary = proposal.kind === 'agents'
          ? proposal.folder + '/AGENTS.md'
          : 'skills/' + proposal.name + '/SKILL.md';
        const row = item('learning', GROUP_SUGGEST, 'learning-' + proposal.id, summary);
        row.ref = proposal.id;
        row.botId = botId;
        out.push(row);
      }
    });
  }

  return out;
}

// ---------------------------------------------------------------- 跳转

/** Dock 里要展开的卡片 key（`pending.ts:dockFocusKeyOf`）。 */
export function dockFocusKeyOf(entry: PendingItem): string {
  const ref = entry.ref;
  if (entry.kind === 'question') {
    return ref.length > 0 ? 'question-' + ref : (entry.sessionId.length > 0 ? 'question-' + entry.sessionId : '');
  }
  if (entry.kind === 'view') {
    return ref.length > 0 ? 'view-' + ref : (entry.sessionId.length > 0 ? 'view-' + entry.sessionId : '');
  }
  if (entry.kind === 'approval') {
    return ref.length > 0 ? 'approval-' + ref : '';
  }
  if (entry.kind === 'secret') {
    return ref.length > 0 ? 'secret-' + ref : '';
  }
  if (entry.kind === 'connector') {
    return ref.length > 0 ? 'connector-' + ref : '';
  }
  if (entry.kind === 'mail') {
    return ref.length > 0 ? 'mail-' + ref : '';
  }
  if (entry.kind === 'learning') {
    return ref.length > 0 ? 'learning-' + ref : '';
  }
  if (entry.kind === 'handoff') {
    return 'handoff';
  }
  return '';
}

/** 这条待办在哪个会话里：群优先，其次 Bot。没有归属返回 `undefined`。 */
export function chatTargetOf(entry: PendingItem): PendingTarget | undefined {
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
  base.focus = dockFocusKeyOf(entry);
  return base;
}

