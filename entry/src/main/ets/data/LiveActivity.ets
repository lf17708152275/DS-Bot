// 锁屏实况的状态归约（1:1 移植 RN v0.4.14 `mobile/src/team/live-activity.ts`）。
//
// 上游把「灵动岛 / Live Activity」抽象成纯状态语义，平台差异只在呈现层：
//   - 四态：running / waiting / done / failed；
//   - 同一时刻只保留**一条**实况（优先级：等待 > 运行 > 结算 > 空闲）；
//   - 运行态记录 tracked 目标与本回合 steps（最多 4 条，切发言人不清零 roundSince）；
//   - 完成/失败后 settle 停留 `LIVE_SETTLE_MS = 15000` 自动结束；
//   - 等待态按 kind 分组摘要（前 3 类 + 其他）。
//
// ArkTS 适配（对照原版逐条）：
//   - 上游的字符串联合 → 本文件统一用 `string` + 常量（`LiveKind` / `LiveStage` 的静态成员）；
//   - `{...spread}` 的条件字段 → 显式赋值；
//   - `Record` / `Map` 遍历用 `forEach`，避免 index signature；
//   - 文案直接内联上游 `t()` 在 zh / en 下的**实际渲染值**（本工程无 i18n 模块，D-076 口径）。
//
// 平台封装见 `services/LiveView.ets`，去抖驱动见 `services/BackgroundPolicy.ets`。

import {
  Agent, Bot, BotFailure, BotTask, Room, TeamState, WorkBot, WorkRoom
} from './Models';
import { PendingItem, pendingItemsOf } from './Pending';
import { workPhrase } from './WorkMarks';

/** 完成 / 失败态停留时长（上游 `LIVE_SETTLE_MS`）。 */
export const LIVE_SETTLE_MS: number = 15000;

/** 实况归约去抖（上游 `LIVE_SIGNAL_MS = 800`）：通知与后台共用同一窗口。 */
export const LIVE_DEBOUNCE_MS: number = 800;
/** 实况推送最小间隔（FR-003：不超过约 1 秒一次）。 */
export const LIVE_MIN_INTERVAL_MS: number = 1000;

/**
 * 下一次实况刷新要等多久（通知与实况共用同一节流窗口）。
 * 距上次推送已过 `minIntervalMs` → 走 `debounceMs` 去抖；否则补齐到最小间隔。
 * 这是 `services/BackgroundPolicy.requestLiveRefresh` 的唯一时间判定来源。
 */
export function liveRefreshDelay(elapsedMs: number, minIntervalMs: number = LIVE_MIN_INTERVAL_MS,
  debounceMs: number = LIVE_DEBOUNCE_MS): number {
  const elapsed = elapsedMs > 0 ? elapsedMs : 0;
  return elapsed >= minIntervalMs ? debounceMs : minIntervalMs - elapsed;
}

/** 四态（上游 `LiveActivityKind`）。 */
export class LiveKind {
  static readonly RUNNING: string = 'running';
  static readonly WAITING: string = 'waiting';
  static readonly DONE: string = 'done';
  static readonly FAILED: string = 'failed';
}

/** 阶段（上游 `LiveStage = WorkStage | 'waiting' | 'done' | 'failed'`）。 */
export class LiveStage {
  static readonly THINKING: string = 'thinking';
  static readonly SEARCH: string = 'search';
  static readonly BROWSE: string = 'browse';
  static readonly COMMAND: string = 'command';
  static readonly READ: string = 'read';
  static readonly WRITE: string = 'write';
  static readonly MEMORY: string = 'memory';
  static readonly SEND: string = 'send';
  static readonly WORKING: string = 'working';
  static readonly WAITING: string = 'waiting';
  static readonly DONE: string = 'done';
  static readonly FAILED: string = 'failed';
}

/** 四态强调色（上游 `LIVE_ACCENTS`）。 */
export class LiveAccents {
  static readonly RUNNING: string = '#4D6BFE';
  static readonly WAITING: string = '#E59819';
  static readonly DONE: string = '#22A06B';
  static readonly FAILED: string = '#D94848';
}

/** 等待分组摘要（上游 `waitGroups[]`）。 */
export class LiveWaitGroup {
  kind: string = '';
  count: number = 0;
  label: string = '';
}

/** 正在跟踪的目标（上游 `TrackedLiveTarget`）。 */
export class LiveTarget {
  key: string = '';
  /** `bot` / `room` / `agent`。 */
  targetKind: string = 'bot';
  targetId: string = '';
  name: string = '';
  character: string = 'bot';
  sessionId?: string;
  sinceMs?: number;
  /** 群回合开始时刻（切发言人不清零步进条）。 */
  roundSinceMs?: number;
  lastTurn?: number;
  lastFailureAt?: number;
  stage: string = LiveStage.WORKING;
  /** 本回合最近动作（oldest first，最多 4 条）。 */
  steps: string[] = [];
  /** Bot 自己的头像墨色（hex）。 */
  color?: string;
}

/** 结算态（上游 `LiveSettleState`）：完成/失败后停留 15 秒。 */
export class LiveSettle {
  kind: string = LiveKind.DONE;
  targetKey: string = '';
  targetKind: string = 'bot';
  targetId: string = '';
  title: string = '';
  character: string = 'bot';
  avatarColor?: string;
  detailText: string = '';
  publicText: string = '';
  deepLink: string = '';
  eventId: string = '';
  untilMs: number = 0;
}

/** 实况快照：给下一次归约使用的 tracked + settle。 */
export class LiveSnapshot {
  tracked: LiveTarget[] = [];
  settle?: LiveSettle;
}

/** 通知偏好中与实况相关的三项（上游 `NotifyPrefs` 子集）。 */
export class LivePrefs {
  enabled: boolean = true;
  liveActivity: boolean = true;
  preview: boolean = true;
}

/** 当前打开的会话（用于「前台不弹自己正在看的结算卡」与排序优先）。 */
export class LiveChatTarget {
  kind: string = 'bot';
  id: string = '';
}

/** 归约入参（上游 `ReduceLiveActivityOptions`）。 */
export class LiveOptions {
  hostId: string = '';
  prefs: LivePrefs = new LivePrefs();
  locale: string = 'zh';
  isForeground: boolean = true;
  activeChat?: LiveChatTarget;
  prev?: LiveSnapshot;
  nowMs: number = 0;
  forceRefresh: boolean = false;
}

/** 归约产物（上游 `LiveActivityPayload` 的呈现子集 + 结算延迟）。 */
export class LivePayload {
  enabled: boolean = false;
  active: boolean = false;
  kind: string = '';
  title: string = '';
  text: string = '';
  publicText: string = '';
  chip: string = '';
  badgeCount: number = 0;
  sinceMs?: number;
  accentHex: string = '';
  character: string = 'bot';
  preview: boolean = true;
  deepLink: string = '';
  eventId: string = '';
  stage: string = '';
  stageLabel: string = '';
  steps: string[] = [];
  avatarColor?: string;
  waitGroups: LiveWaitGroup[] = [];
  othersText?: string;
  leadName?: string;
  leadText?: string;
  untilMs?: number;
  /** 当前语言标签（`zh` / `en`），驱动层落库用。 */
  localeTag: string = 'zh';
  /** 强制刷新（预览/重进前台）。 */
  forceRefresh: boolean = false;
  /** 等待态的「项等你处理」后缀（上游 `waitSuffix`）。 */
  waitSuffixText: string = '';
  /** 等待态的「N 个 Bot」（上游 `waitBotsText`）。 */
  waitBotsText: string = '';
}

/** 归约结果。 */
export class LiveResult {
  payload: LivePayload = new LivePayload();
  snapshot: LiveSnapshot = new LiveSnapshot();
  settleDelayMs: number = 0;
}

/** 空快照。 */
export function emptyLiveSnapshot(): LiveSnapshot {
  return new LiveSnapshot();
}

// ---------------------------------------------------------------- 文案（zh / en 实际渲染值）

function isZh(locale: string): boolean {
  return locale !== 'en';
}

function chipFor(kind: string, locale: string): string {
  if (isZh(locale)) {
    if (kind === LiveKind.RUNNING) {
      return '工作中';
    }
    if (kind === LiveKind.WAITING) {
      return '待处理';
    }
    if (kind === LiveKind.DONE) {
      return '已完成';
    }
    return '已失败';
  }
  if (kind === LiveKind.RUNNING) {
    return 'Working';
  }
  if (kind === LiveKind.WAITING) {
    return 'Needs you';
  }
  return kind === LiveKind.DONE ? 'Done' : 'Failed';
}

function staleLabelFor(locale: string): string {
  return isZh(locale) ? '后台已暂停' : 'Paused in background';
}

function stageLabelFor(stage: string, locale: string): string {
  const zh = isZh(locale);
  switch (stage) {
    case LiveStage.THINKING:
      return zh ? '想一想' : 'Thinking about it';
    case LiveStage.SEARCH:
      return zh ? '上网搜索' : 'Searching online';
    case LiveStage.BROWSE:
      return zh ? '阅读网页' : 'Reading a page';
    case LiveStage.COMMAND:
      return zh ? '运行命令' : 'Running shell commands';
    case LiveStage.READ:
      return zh ? '打开文件' : 'Opening a file';
    case LiveStage.WRITE:
      return zh ? '写入修改' : 'Writing changes';
    case LiveStage.MEMORY:
      return zh ? '正在查看记忆' : 'Checking memory';
    case LiveStage.SEND:
      return zh ? '发送消息' : 'Sending a message';
    case LiveStage.WAITING:
      return zh ? '等你处理' : 'Waiting for you';
    case LiveStage.DONE:
      return zh ? '已完成' : 'Completed';
    case LiveStage.FAILED:
      return zh ? '执行失败' : 'Turn failed';
    default:
      return zh ? '在做了' : 'On it';
  }
}

function genericWaitingText(kind: string, locale: string): string {
  const zh = isZh(locale);
  switch (kind) {
    case 'approval':
    case 'computer':
      return zh ? '等待你的批准' : 'Needs your approval';
    case 'question':
      return zh ? '等你回答' : 'Waiting for your answer';
    case 'view':
      return zh ? '等待你处理卡片' : 'Waiting for your response';
    case 'secret':
      return zh ? '等待填写密钥' : 'Waiting for a secret';
    case 'connector':
      return zh ? '需要登录连接器' : 'Needs connector sign-in';
    case 'handoff':
      return zh ? '请接手浏览器' : 'Your turn in the browser';
    case 'mail':
      return zh ? '想发送一封邮件' : 'Wants to send an email';
    case 'blocked':
    case 'model':
      return zh ? '需要修复' : 'Needs a fix';
    case 'paused':
    case 'room-paused':
      return zh ? '已暂停' : 'Paused';
    default:
      return zh ? '等你处理' : 'Waiting for you';
  }
}

function waitKindLabel(kind: string, locale: string): string {
  const zh = isZh(locale);
  switch (kind) {
    case 'approval':
      return zh ? '审批' : 'Approval';
    case 'question':
      return zh ? '追问' : 'Question';
    case 'secret':
      return zh ? '密钥' : 'Secrets';
    case 'connector':
      return zh ? '连接器' : 'Connectors';
    case 'handoff':
      return zh ? '交接' : 'Hand-off';
    case 'view':
      return zh ? '表单' : 'Form';
    case 'blocked':
      return zh ? '卡住' : 'Stuck';
    case 'mail':
      return zh ? '邮件' : 'Email';
    default:
      return zh ? '其他' : 'Other';
  }
}

function completedText(locale: string): string {
  return isZh(locale) ? '已完成' : 'Completed';
}

function failedText(locale: string): string {
  return isZh(locale) ? '执行失败' : 'Turn failed';
}

function needsYouText(locale: string): string {
  return isZh(locale) ? '等你处理' : 'Needs you';
}

function workingOnText(locale: string): string {
  return isZh(locale) ? '正在处理你的请求' : 'Working on your request';
}

function backgroundTaskText(locale: string): string {
  return isZh(locale) ? '正在运行后台任务' : 'Running background task';
}

function groupChatText(locale: string): string {
  return isZh(locale) ? '一个群聊' : 'a group chat';
}

function itemsWaitingText(count: number, locale: string): string {
  return isZh(locale) ? `${count} 项等待你处理` : `${count} items waiting for you`;
}

function botsWorkingText(count: number, locale: string): string {
  return isZh(locale) ? `${count} 个 Bot 正在工作` : `${count} Bots working`;
}

function botAlsoWorkingText(count: number, locale: string): string {
  if (isZh(locale)) {
    return count === 1 ? '还有 1 个 Bot 也在跑' : `还有 ${count} 个 Bot 也在跑`;
  }
  return count === 1 ? '1 Bot also working' : `${count} Bots also working`;
}

function waitingSuffix(locale: string): string {
  return isZh(locale) ? '项等你处理' : 'waiting for you';
}

function waitBotsText(count: number, locale: string): string {
  if (isZh(locale)) {
    return `${count} 个 Bot`;
  }
  return count === 1 ? '1 Bot' : `${count} Bots`;
}

// ---------------------------------------------------------------- 纯工具

/** 清洗一行：去掉长消息前缀、压缩空白、截断加省略号（上游 `cleanLine`）。 */
export function cleanLine(raw: string | undefined, maxLen: number = 120): string {
  if (raw === undefined || raw.length === 0) {
    return '';
  }
  let compact = raw.replace(/^\[A long message:[^\]]*\]\s*/u, '');
  compact = compact.replace(/\s+/gu, ' ').trim();
  if (compact.length <= maxLen) {
    return compact;
  }
  return compact.substring(0, Math.max(1, maxLen - 1)).trimEnd() + '…';
}

/** 有效 epoch 毫秒：正有限数才保留，其余 undefined（上游 `validEpochMs`）。 */
export function validEpochMs(value: number | undefined): number | undefined {
  if (value === undefined || !Number.isFinite(value) || value <= 0) {
    return undefined;
  }
  return Math.trunc(value);
}

/**
 * steps 追加（上游 `entry.tracked.steps = last === stage ? prev : [...prev, stage].slice(-4)`）。
 * 同阶段不重复入栈；最多保留最近 4 条。
 */
export function appendStep(steps: string[], stage: string): string[] {
  if (steps.length > 0 && steps[steps.length - 1] === stage) {
    return steps.slice(0);
  }
  const next = steps.slice(0);
  next.push(stage);
  return next.length > 4 ? next.slice(next.length - 4) : next;
}

/**
 * 本回合的 steps：换回合（since / roundSince 变化）时清空；否则沿用上一回合。
 */
export function stepsForTurn(previous: string[], isNewTurn: boolean): string[] {
  return isNewTurn ? [] : previous.slice(0);
}

/** 群回合开始时刻：新值缺失时沿用上一份（`roundSinceMs` 不清零）。 */
export function nextRoundSince(turnSince: number | undefined, prevRoundSince: number | undefined): number | undefined {
  if (turnSince !== undefined) {
    return turnSince;
  }
  return prevRoundSince;
}

/** 构造 `dsbot://open` 深链（上游 `buildOpenChatUrl` 的等价输出）。 */
export function buildOpenChatUrl(kind: string, id: string, hostId: string): string {
  let url = `dsbot://open?kind=${encodeURIComponent(kind)}`;
  if ((kind === 'bot' || kind === 'room') && id.length > 0) {
    url += `&id=${encodeURIComponent(id)}`;
  }
  if (hostId.length > 0) {
    url += `&host=${encodeURIComponent(hostId)}`;
  }
  return url;
}

/** 群标题：`named` 或非默认名直接用；默认 `You…` 翻成 `你…`（上游 `roomTitle`）。 */
export function roomTitleOf(room: Room | undefined, locale: string): string {
  if (room === undefined) {
    return groupChatText(locale);
  }
  if (room.named === true || (room.name !== 'You' && !room.name.startsWith('You, '))) {
    return room.name;
  }
  return (isZh(locale) ? '你' : 'You') + room.name.substring(3);
}

/** 头像墨色：只接受 6 位 hex（非 hex 时交给呈现层回退，见 D-088）。 */
function botColorOf(bot: Bot | undefined): string | undefined {
  if (bot === undefined || bot.color === undefined) {
    return undefined;
  }
  const color = bot.color;
  return /^#[0-9a-fA-F]{6}$/u.test(color) ? color : undefined;
}

function botCharacterOf(bot: Bot | undefined): string {
  if (bot === undefined || bot.avatar === undefined || bot.avatar.shape === undefined) {
    return 'bot';
  }
  return bot.avatar.shape;
}

/** 工具名/活动词 → 阶段（上游 `workStage`）。 */
export function liveStageOf(doing: WorkBot | WorkRoom | string | undefined): string {
  if (typeof doing === 'string') {
    if (doing === 'thinking') {
      return LiveStage.THINKING;
    }
    if (doing === 'searching') {
      return LiveStage.SEARCH;
    }
    if (doing === 'sending') {
      return LiveStage.SEND;
    }
    return LiveStage.WORKING;
  }
  if (doing === undefined) {
    return LiveStage.THINKING;
  }
  const switching = doing instanceof WorkBot ? doing.switching : false;
  if (switching) {
    return LiveStage.WORKING;
  }
  const tool = doing.tool;
  if (tool.length === 0) {
    return doing.said.length > 0 || doing.note.length > 0 ? LiveStage.WORKING : LiveStage.THINKING;
  }
  if (/web_?search|search_?web/i.test(tool)) {
    return LiveStage.SEARCH;
  }
  if (/grep|glob|list_dir|^ls$|find/i.test(tool)) {
    return LiveStage.SEARCH;
  }
  if (/fetch|browse|browser|web/i.test(tool)) {
    return LiveStage.BROWSE;
  }
  if (/shell|bash|pwsh|powershell|exec|command|terminal/i.test(tool)) {
    return LiveStage.COMMAND;
  }
  if (/^(read|view|cat)\b|read_/i.test(tool)) {
    return LiveStage.READ;
  }
  if (/write|edit|patch|create_file/i.test(tool)) {
    return LiveStage.WRITE;
  }
  if (/recall|memory|remember/i.test(tool)) {
    return LiveStage.MEMORY;
  }
  if (/message_bot|delegate_work|ask_back|answer_work|note_bot|post_to_group|send/i.test(tool)) {
    return LiveStage.SEND;
  }
  return LiveStage.WORKING;
}

// ---------------------------------------------------------------- 等待分组

const WAIT_KIND_ORDER: string[] = ['approval', 'question', 'secret', 'connector', 'handoff', 'view', 'blocked', 'mail'];

function waitKindRank(kind: string): number {
  const rank = WAIT_KIND_ORDER.indexOf(kind);
  return rank < 0 ? WAIT_KIND_ORDER.length : rank;
}

/** 等待项按 kind 分组：前 3 类 + 「其他」（上游 `waitingGroups`）。 */
export function groupWaiting(items: PendingItem[], locale: string): LiveWaitGroup[] {
  const counts = new Map<string, number>();
  let otherCount = 0;
  for (let i = 0; i < items.length; i += 1) {
    const kind = items[i].kind;
    if (WAIT_KIND_ORDER.indexOf(kind) >= 0) {
      const prev = counts.get(kind);
      counts.set(kind, (prev === undefined ? 0 : prev) + 1);
    } else {
      otherCount += 1;
    }
  }
  const kinds: string[] = [];
  counts.forEach((value: number, key: string) => {
    kinds.push(key);
  });
  kinds.sort((a: string, b: string): number => waitKindRank(a) - waitKindRank(b));
  const shown = kinds.slice(0, 3);
  const groups: LiveWaitGroup[] = [];
  for (let i = 0; i < shown.length; i += 1) {
    const g = new LiveWaitGroup();
    g.kind = shown[i];
    const count = counts.get(shown[i]);
    g.count = count === undefined ? 0 : count;
    g.label = waitKindLabel(g.kind, locale);
    groups.push(g);
  }
  let rest = otherCount;
  for (let i = 3; i < kinds.length; i += 1) {
    const count = counts.get(kinds[i]);
    rest += count === undefined ? 0 : count;
  }
  if (rest > 0) {
    const g = new LiveWaitGroup();
    g.kind = 'other';
    g.count = rest;
    g.label = waitKindLabel('other', locale);
    groups.push(g);
  }
  return groups;
}

// ---------------------------------------------------------------- 活跃目标收集

class ActiveEntry {
  tracked: LiveTarget = new LiveTarget();
  /** 0 = 前台私聊/群，1 = activity/agent，2 = 后台任务。 */
  tier: number = 0;
  detail: string = '';
  stage: string = LiveStage.WORKING;
  deepLink: string = '';
}

function sameChatTarget(activeChat: LiveChatTarget | undefined, kind: string, id: string): boolean {
  if (activeChat === undefined || id.length === 0) {
    return false;
  }
  return activeChat.kind === kind && activeChat.id === id;
}

function latestFailureOfBot(bot: Bot | undefined, sessionId: string | undefined): BotFailure | undefined {
  if (bot === undefined) {
    return undefined;
  }
  const part = sessionId !== undefined && sessionId.length > 0
    ? sessionId
    : (bot.sessionId !== undefined && bot.sessionId.length > 0 ? bot.sessionId : bot.id);
  return bot.failures.get(part);
}

/** 收集 decide/fix 的紧急等待（Inbox + 未进 Inbox 的 waiting_approval 任务）。 */
function collectUrgentWaiting(team: TeamState, locale: string): PendingItem[] {
  const raw = pendingItemsOf(team).filter((item: PendingItem): boolean =>
    item.group === 'decide' || item.group === 'fix');
  const seenTaskIds = new Set<string>();
  for (let i = 0; i < raw.length; i += 1) {
    if (raw[i].taskId.length > 0) {
      seenTaskIds.add(raw[i].taskId);
    }
  }
  const combined = raw.slice(0);
  for (let i = 0; i < team.bots.length; i += 1) {
    const bot = team.bots[i];
    for (let j = 0; j < bot.tasks.length; j += 1) {
      const task = bot.tasks[j];
      if (task.status !== 'waiting_approval' || seenTaskIds.has(task.id)) {
        continue;
      }
      const item = new PendingItem();
      item.key = `task-approval:${task.id}`;
      item.kind = 'approval';
      item.group = 'decide';
      const at = validEpochMs(task.updatedAt > 0 ? task.updatedAt : task.startedAt);
      item.at = at === undefined ? 0 : at;
      item.ref = task.id;
      item.botId = bot.id;
      if (task.roomId !== undefined && task.roomId.length > 0) {
        item.roomId = task.roomId;
      }
      item.sessionId = task.sessionId;
      item.taskId = task.id;
      const title = cleanLine(task.title);
      item.summary = title.length > 0 ? title : (isZh(locale) ? '等待你的批准' : 'Needs your approval');
      combined.push(item);
    }
  }
  combined.sort((a: PendingItem, b: PendingItem): number => {
    const ga = a.group === 'decide' ? 0 : 1;
    const gb = b.group === 'decide' ? 0 : 1;
    if (ga !== gb) {
      return ga - gb;
    }
    if (b.at !== a.at) {
      return b.at - a.at;
    }
    if (a.key === b.key) {
      return 0;
    }
    return a.key < b.key ? -1 : 1;
  });
  return combined;
}

function agentByIdOf(team: TeamState, agentId: string): Agent | undefined {
  const agents: Agent[] = team.agents === undefined ? [] : team.agents;
  for (let i = 0; i < agents.length; i += 1) {
    if (agents[i].id === agentId) {
      return agents[i];
    }
  }
  return undefined;
}

function prevTargetOf(prevByKey: Map<string, LiveTarget>, key: string): LiveTarget | undefined {
  return prevByKey.get(key);
}

function collectActiveEntries(team: TeamState, hostId: string, nowMs: number, prevByKey: Map<string, LiveTarget>,
  locale: string): ActiveEntry[] {
  const entries = new Map<string, ActiveEntry>();
  const botsWorkingInRooms = new Set<string>();
  const work = team.work;

  const addEntry = (entry: ActiveEntry): void => {
    const existing = entries.get(entry.tracked.key);
    if (existing === undefined || entry.tier < existing.tier) {
      entries.set(entry.tracked.key, entry);
    }
  };

  // 1. 活跃群聊（work.rooms）
  if (work !== undefined) {
    work.rooms.forEach((list: WorkRoom[], roomId: string) => {
      if (list.length === 0) {
        return;
      }
      for (let i = 0; i < list.length; i += 1) {
        if (list[i].botId.length > 0) {
          botsWorkingInRooms.add(list[i].botId);
        }
      }
      let primary: WorkRoom = list[0];
      for (let i = 0; i < list.length; i += 1) {
        if (list[i].speaking) {
          primary = list[i];
          break;
        }
      }
      const room = roomByIdOf(team, roomId);
      const speakerBot = primary.botId.length > 0 ? botByIdOf(team, primary.botId) : undefined;
      const key = `room:${roomId}`;
      const prev = prevTargetOf(prevByKey, key);
      const sessionId = room !== undefined && room.sessionId !== undefined && room.sessionId.length > 0
        ? room.sessionId : roomId;
      const memberSince = validEpochMs(primary.since);
      let turnSince = validEpochMs(work.turns.get(sessionId));
      if (turnSince === undefined) {
        turnSince = validEpochMs(work.turns.get(roomId));
      }
      let sinceMs = memberSince;
      if (sinceMs === undefined) {
        sinceMs = turnSince;
      }
      if (sinceMs === undefined && prev !== undefined) {
        sinceMs = prev.sinceMs;
      }
      if (sinceMs === undefined) {
        sinceMs = nowMs;
      }
      const phrase = workPhrase(primary);
      const detail = speakerBot !== undefined && speakerBot.name.length > 0
        ? `${speakerBot.name} · ${phrase}` : phrase;
      const entry = new ActiveEntry();
      entry.tier = 0;
      entry.detail = detail;
      entry.stage = liveStageOf(primary);
      entry.deepLink = buildOpenChatUrl('room', roomId, hostId);
      entry.tracked.key = key;
      entry.tracked.targetKind = 'room';
      entry.tracked.targetId = roomId;
      entry.tracked.name = roomTitleOf(room, locale);
      entry.tracked.character = 'room';
      entry.tracked.sessionId = sessionId;
      entry.tracked.sinceMs = sinceMs;
      entry.tracked.roundSinceMs = nextRoundSince(turnSince, prev === undefined ? undefined : prev.roundSinceMs);
      addEntry(entry);
    });

    // 2. 前台 Bot 私聊（work.bots 且 roomId 为空）
    work.bots.forEach((workBot: WorkBot, botId: string) => {
      if (workBot.roomId.length > 0) {
        botsWorkingInRooms.add(botId);
        return;
      }
      const bot = botByIdOf(team, botId);
      const key = `bot:${botId}`;
      const prev = prevTargetOf(prevByKey, key);
      const sessionId = bot !== undefined && bot.sessionId !== undefined && bot.sessionId.length > 0
        ? bot.sessionId : botId;
      let sinceMs = validEpochMs(workBot.since);
      if (sinceMs === undefined) {
        let turnSince = validEpochMs(work.turns.get(sessionId));
        if (turnSince === undefined) {
          turnSince = validEpochMs(work.turns.get(botId));
        }
        sinceMs = turnSince;
      }
      if (sinceMs === undefined && prev !== undefined) {
        sinceMs = prev.sinceMs;
      }
      if (sinceMs === undefined) {
        sinceMs = nowMs;
      }
      const failure = latestFailureOfBot(bot, sessionId);
      const entry = new ActiveEntry();
      entry.tier = 0;
      entry.detail = workPhrase(workBot);
      entry.stage = liveStageOf(workBot);
      entry.deepLink = buildOpenChatUrl('bot', botId, hostId);
      entry.tracked.key = key;
      entry.tracked.targetKind = 'bot';
      entry.tracked.targetId = botId;
      entry.tracked.name = bot !== undefined && bot.name.length > 0 ? bot.name : 'DS Bot';
      entry.tracked.character = botCharacterOf(bot);
      const color = botColorOf(bot);
      if (color !== undefined) {
        entry.tracked.color = color;
      }
      entry.tracked.sessionId = sessionId;
      entry.tracked.sinceMs = sinceMs;
      if (bot !== undefined && bot.latestTurn !== undefined) {
        entry.tracked.lastTurn = bot.latestTurn;
      }
      const failureAt = validEpochMs(failure === undefined ? undefined : failure.at);
      if (failureAt !== undefined) {
        entry.tracked.lastFailureAt = failureAt;
      } else if (prev !== undefined && prev.lastFailureAt !== undefined) {
        entry.tracked.lastFailureAt = prev.lastFailureAt;
      }
      addEntry(entry);
    });
  }

  // 3. activity 兜底（work.bots 尚未填充时）
  const runningStates = RUNNING_WORDS;
  if (team.activity !== undefined) {
    team.activity.forEach((word: string, botId: string) => {
      if (!runningStates.has(word) || word === 'done') {
        return;
      }
      if (botsWorkingInRooms.has(botId) || entries.has(`bot:${botId}`)) {
        return;
      }
      const bot = botByIdOf(team, botId);
      const key = `bot:${botId}`;
      const prev = prevTargetOf(prevByKey, key);
      const sessionId = bot !== undefined && bot.sessionId !== undefined && bot.sessionId.length > 0
        ? bot.sessionId : botId;
      let sinceMs = work !== undefined ? validEpochMs(work.turns.get(sessionId)) : undefined;
      if (sinceMs === undefined && prev !== undefined) {
        sinceMs = prev.sinceMs;
      }
      if (sinceMs === undefined) {
        sinceMs = nowMs;
      }
      const failure = latestFailureOfBot(bot, sessionId);
      const entry = new ActiveEntry();
      entry.tier = 1;
      entry.detail = workPhrase(word);
      entry.stage = liveStageOf(word);
      entry.deepLink = buildOpenChatUrl('bot', botId, hostId);
      entry.tracked.key = key;
      entry.tracked.targetKind = 'bot';
      entry.tracked.targetId = botId;
      entry.tracked.name = bot !== undefined && bot.name.length > 0 ? bot.name : 'DS Bot';
      entry.tracked.character = botCharacterOf(bot);
      const color = botColorOf(bot);
      if (color !== undefined) {
        entry.tracked.color = color;
      }
      entry.tracked.sessionId = sessionId;
      entry.tracked.sinceMs = sinceMs;
      if (bot !== undefined && bot.latestTurn !== undefined) {
        entry.tracked.lastTurn = bot.latestTurn;
      }
      const failureAt = validEpochMs(failure === undefined ? undefined : failure.at);
      if (failureAt !== undefined) {
        entry.tracked.lastFailureAt = failureAt;
      }
      addEntry(entry);
    });
  }

  // 4. DSH Agents（work.agents）
  if (work !== undefined) {
    work.agents.forEach((agentWork: WorkBot, agentId: string) => {
      const agent = agentByIdOf(team, agentId);
      const key = `agent:${agentId}`;
      const prev = prevTargetOf(prevByKey, key);
      let sessionId: string | undefined = undefined;
      if (agent !== undefined && agent.sessions.length > 0) {
        sessionId = agent.sessions[agent.sessions.length - 1];
      }
      let sinceMs = validEpochMs(agentWork.since);
      if (sinceMs === undefined && sessionId !== undefined) {
        sinceMs = validEpochMs(work.turns.get(sessionId));
      }
      if (sinceMs === undefined && prev !== undefined) {
        sinceMs = prev.sinceMs;
      }
      if (sinceMs === undefined) {
        sinceMs = nowMs;
      }
      const entry = new ActiveEntry();
      entry.tier = 1;
      entry.detail = workPhrase(agentWork);
      entry.stage = liveStageOf(agentWork);
      entry.deepLink = buildOpenChatUrl('needs', '', hostId);
      entry.tracked.key = key;
      entry.tracked.targetKind = 'agent';
      entry.tracked.targetId = agentId;
      entry.tracked.name = agent !== undefined && agent.name !== undefined && agent.name.length > 0
        ? agent.name : 'DSH Agent';
      entry.tracked.character = 'agent';
      if (sessionId !== undefined) {
        entry.tracked.sessionId = sessionId;
      }
      entry.tracked.sinceMs = sinceMs;
      addEntry(entry);
    });
  }

  // 5. Bot 上的活跃后台任务
  for (let b = 0; b < team.bots.length; b += 1) {
    const bot = team.bots[b];
    for (let t = 0; t < bot.tasks.length; t += 1) {
      const task: BotTask = bot.tasks[t];
      if (!ACTIVE_TASK_STATUS.has(task.status)) {
        continue;
      }
      const title = cleanLine(task.title);
      const detail = title.length > 0 ? title : backgroundTaskText(locale);
      if (task.roomId !== undefined && task.roomId.length > 0) {
        const roomKey = `room:${task.roomId}`;
        if (entries.has(roomKey)) {
          continue;
        }
        const prev = prevTargetOf(prevByKey, roomKey);
        let sinceMs = validEpochMs(task.startedAt);
        if (sinceMs === undefined && prev !== undefined) {
          sinceMs = prev.sinceMs;
        }
        if (sinceMs === undefined) {
          sinceMs = nowMs;
        }
        const room = roomByIdOf(team, task.roomId);
        const entry = new ActiveEntry();
        entry.tier = 2;
        entry.detail = detail;
        entry.stage = LiveStage.WORKING;
        entry.deepLink = buildOpenChatUrl('room', task.roomId, hostId);
        entry.tracked.key = roomKey;
        entry.tracked.targetKind = 'room';
        entry.tracked.targetId = task.roomId;
        entry.tracked.name = room !== undefined ? roomTitleOf(room, locale) : bot.name;
        entry.tracked.character = 'room';
        entry.tracked.sessionId = task.sessionId;
        entry.tracked.sinceMs = sinceMs;
        addEntry(entry);
        continue;
      }
      const botKey = `bot:${bot.id}`;
      if (entries.has(botKey)) {
        continue;
      }
      const prev = prevTargetOf(prevByKey, botKey);
      let sinceMs = validEpochMs(task.startedAt);
      if (sinceMs === undefined && prev !== undefined) {
        sinceMs = prev.sinceMs;
      }
      if (sinceMs === undefined) {
        sinceMs = nowMs;
      }
      const failure = latestFailureOfBot(bot, task.sessionId);
      const entry = new ActiveEntry();
      entry.tier = 2;
      entry.detail = detail;
      entry.stage = LiveStage.WORKING;
      entry.deepLink = buildOpenChatUrl('bot', bot.id, hostId);
      entry.tracked.key = botKey;
      entry.tracked.targetKind = 'bot';
      entry.tracked.targetId = bot.id;
      entry.tracked.name = bot.name;
      entry.tracked.character = botCharacterOf(bot);
      const color = botColorOf(bot);
      if (color !== undefined) {
        entry.tracked.color = color;
      }
      entry.tracked.sessionId = task.sessionId;
      entry.tracked.sinceMs = sinceMs;
      if (bot.latestTurn !== undefined) {
        entry.tracked.lastTurn = bot.latestTurn;
      }
      const failureAt = validEpochMs(failure === undefined ? undefined : failure.at);
      if (failureAt !== undefined) {
        entry.tracked.lastFailureAt = failureAt;
      }
      addEntry(entry);
    }
  }

  // steps：换回合清空，追加当前阶段（最多 4）
  const collected: ActiveEntry[] = [];
  entries.forEach((entry: ActiveEntry) => {
    collected.push(entry);
  });
  for (let i = 0; i < collected.length; i += 1) {
    const entry = collected[i];
    const previous = prevByKey.get(entry.tracked.key);
    let isNewTurn = false;
    if (entry.tracked.targetKind === 'room') {
      isNewTurn = previous !== undefined && previous.roundSinceMs !== undefined
        && entry.tracked.roundSinceMs !== undefined
        && previous.roundSinceMs !== entry.tracked.roundSinceMs;
    } else {
      isNewTurn = previous !== undefined && previous.sinceMs !== undefined
        && entry.tracked.sinceMs !== undefined
        && previous.sinceMs !== entry.tracked.sinceMs;
    }
    const previousSteps = stepsForTurn(previous === undefined ? [] : previous.steps, isNewTurn);
    entry.tracked.stage = entry.stage;
    entry.tracked.steps = appendStep(previousSteps, entry.stage);
  }
  return collected;
}

/** mark-states `RUNNING_STATES`（activity 兜底用）。 */
const RUNNING_WORDS: Set<string> = new Set<string>(['thinking', 'searching', 'working', 'sending', 'orbit', 'done']);
const ACTIVE_TASK_STATUS: Set<string> = new Set<string>(['running', 'waiting_work']);

function botByIdOf(team: TeamState, botId: string): Bot | undefined {
  for (let i = 0; i < team.bots.length; i += 1) {
    if (team.bots[i].id === botId) {
      return team.bots[i];
    }
  }
  return undefined;
}

function roomByIdOf(team: TeamState, roomId: string): Room | undefined {
  const rooms: Room[] = team.rooms === undefined ? [] : team.rooms;
  for (let i = 0; i < rooms.length; i += 1) {
    if (rooms[i].id === roomId) {
      return rooms[i];
    }
  }
  return undefined;
}

// ---------------------------------------------------------------- 失败判定

class FailureProbe {
  failed: boolean = false;
  reason: string = '';
}

/** 某个 tracked 目标是否在本回合失败（上游 `detectFailureForTracked`）。 */
function detectFailureForTracked(tracked: LiveTarget, team: TeamState, locale: string): FailureProbe {
  const probe = new FailureProbe();
  if (tracked.targetKind === 'bot') {
    const bot = botByIdOf(team, tracked.targetId);
    if (bot === undefined) {
      return probe;
    }
    if (bot.blocked !== undefined && (bot.blocked.roomId === undefined || bot.blocked.roomId.length === 0)) {
      probe.failed = true;
      const code = cleanLine(bot.blocked.code);
      probe.reason = code.length > 0 ? code : failedText(locale);
      return probe;
    }
    const failure = latestFailureOfBot(bot, tracked.sessionId);
    if (failure !== undefined) {
      const failAt = validEpochMs(failure.at);
      const prevFailAt = tracked.lastFailureAt === undefined ? 0 : tracked.lastFailureAt;
      const isNewFailureByTime = failAt !== undefined && failAt > prevFailAt
        && (tracked.sinceMs === undefined || failAt >= tracked.sinceMs - 5000);
      const tail = team.botTails === undefined ? undefined : team.botTails.get(bot.id);
      const latestTurn = tail !== undefined && tail.latestTurn !== undefined
        ? tail.latestTurn : bot.latestTurn;
      const isUnresolvedTurnFailure = failure.turn > 0
        && (tracked.lastTurn === undefined || failure.turn > tracked.lastTurn)
        && !(latestTurn !== undefined && latestTurn > failure.turn);
      if (isNewFailureByTime || isUnresolvedTurnFailure) {
        probe.failed = true;
        const reason = cleanLine(failure.message.length > 0 ? failure.message : failure.code);
        probe.reason = reason.length > 0 ? reason : failedText(locale);
        return probe;
      }
    }
    for (let i = 0; i < bot.tasks.length; i += 1) {
      const task = bot.tasks[i];
      if (task.status !== 'failed') {
        continue;
      }
      if (tracked.sessionId !== undefined && tracked.sessionId.length > 0 && task.sessionId !== tracked.sessionId) {
        continue;
      }
      const end = validEpochMs(task.endedAt > 0 ? task.endedAt : task.updatedAt);
      const endedAt = end === undefined ? 0 : end;
      if (tracked.sinceMs !== undefined && endedAt < tracked.sinceMs - 5000) {
        continue;
      }
      probe.failed = true;
      const reason = cleanLine(task.error.length > 0 ? task.error : task.title);
      probe.reason = reason.length > 0 ? reason : failedText(locale);
      return probe;
    }
    return probe;
  }
  if (tracked.targetKind === 'room') {
    for (let i = 0; i < team.bots.length; i += 1) {
      const blocked = team.bots[i].blocked;
      if (blocked !== undefined && blocked.roomId !== undefined && blocked.roomId === tracked.targetId) {
        probe.failed = true;
        const code = cleanLine(blocked.code);
        probe.reason = code.length > 0 ? code : failedText(locale);
        return probe;
      }
    }
  }
  return probe;
}

// ---------------------------------------------------------------- 主归约

function payloadOf(kind: string, locale: string): LivePayload {
  const payload = new LivePayload();
  payload.enabled = true;
  payload.active = true;
  payload.kind = kind;
  payload.chip = chipFor(kind, locale);
  payload.localeTag = staleLabelFor(locale);
  payload.accentHex = kind === LiveKind.RUNNING ? LiveAccents.RUNNING
    : kind === LiveKind.WAITING ? LiveAccents.WAITING
      : kind === LiveKind.DONE ? LiveAccents.DONE : LiveAccents.FAILED;
  return payload;
}

function inactive(locale: string, force: boolean): LiveResult {
  const result = new LiveResult();
  result.payload.enabled = true;
  result.payload.active = false;
  result.payload.localeTag = isZh(locale) ? 'zh' : 'en';
  result.payload.forceRefresh = force;
  result.snapshot = emptyLiveSnapshot();
  return result;
}

/**
 * 实况归约。`team === undefined` 视为未连上（不出实况）。
 * 与上游一致：prefs 关闭 / 团队为空 → inactive；等待 > 运行 > 结算 > 空闲。
 */
export function reduceLiveActivity(team: TeamState | undefined, opts: LiveOptions): LiveResult {
  const nowMs = opts.nowMs > 0 ? opts.nowMs : Date.now();
  const locale = opts.locale;
  const liveEnabled = opts.prefs.enabled && opts.prefs.liveActivity;
  const hostId = opts.hostId.trim();

  if (!liveEnabled) {
    const result = inactive(locale, opts.forceRefresh);
    result.payload.enabled = false;
    return result;
  }
  if (team === undefined) {
    return inactive(locale, opts.forceRefresh);
  }

  const prevTracked: LiveTarget[] = opts.prev === undefined ? [] : opts.prev.tracked;
  const prevByKey = new Map<string, LiveTarget>();
  for (let i = 0; i < prevTracked.length; i += 1) {
    prevByKey.set(prevTracked[i].key, prevTracked[i]);
  }
  const activeEntries = collectActiveEntries(team, hostId, nowMs, prevByKey, locale);
  const urgentWaiting = collectUrgentWaiting(team, locale);

  // 优先级 1：紧急等待
  if (urgentWaiting.length > 0) {
    const primary = urgentWaiting[0];
    const totalWaiting = urgentWaiting.length;
    const badgeCount = totalWaiting - 1;
    const primaryRoom = primary.roomId.length > 0 ? roomByIdOf(team, primary.roomId) : undefined;
    const primaryBot = primary.botId.length > 0 ? botByIdOf(team, primary.botId) : undefined;
    const singleTargetTitle = primaryRoom !== undefined ? roomTitleOf(primaryRoom, locale)
      : (primaryBot !== undefined && primaryBot.name.length > 0 ? primaryBot.name : 'DS Bot');
    const title = totalWaiting > 1 ? needsYouText(locale) : singleTargetTitle;
    const character = primaryRoom !== undefined ? 'room' : botCharacterOf(primaryBot);
    const publicText = totalWaiting > 1 ? itemsWaitingText(totalWaiting, locale)
      : genericWaitingText(primary.kind, locale);
    const summary = cleanLine(primary.summary);
    const detailText = totalWaiting > 1
      ? (summary.length > 0 ? `${singleTargetTitle}: ${summary}` : publicText)
      : (summary.length > 0 ? summary : publicText);
    const text = opts.prefs.preview ? cleanLine(detailText, 120) : publicText;
    let deepLink = buildOpenChatUrl('needs', '', hostId);
    if (totalWaiting <= 1 && !primary.inboxOnly) {
      if (primary.roomId.length > 0) {
        deepLink = buildOpenChatUrl('room', primary.roomId, hostId);
      } else if (primary.botId.length > 0) {
        deepLink = buildOpenChatUrl('bot', primary.botId, hostId);
      }
    }
    const sinceMs = validEpochMs(primary.at);
    const avatarColor = primaryRoom !== undefined ? undefined : botColorOf(primaryBot);
    const waitGroups = groupWaiting(urgentWaiting, locale);
    const waitBotIds = new Set<string>();
    for (let i = 0; i < urgentWaiting.length; i += 1) {
      const item = urgentWaiting[i];
      waitBotIds.add(item.botId.length > 0 ? item.botId : (item.roomId.length > 0 ? item.roomId : item.key));
    }
    const leadText = opts.prefs.preview ? waitingLeadLine(primary.summary, primary.kind, locale) : '';
    const leadName = opts.prefs.preview && !startsWithTargetName(leadText, singleTargetTitle)
      ? singleTargetTitle : '';

    const payload = payloadOf(LiveKind.WAITING, locale);
    payload.title = title;
    payload.text = text;
    payload.publicText = publicText;
    payload.badgeCount = badgeCount;
    if (sinceMs !== undefined) {
      payload.sinceMs = sinceMs;
    }
    payload.character = character;
    payload.preview = opts.prefs.preview;
    payload.deepLink = deepLink;
    payload.eventId = `waiting:${primary.key}:${totalWaiting}`;
    payload.stage = LiveStage.WAITING;
    payload.stageLabel = genericWaitingText(primary.kind, locale);
    payload.waitGroups = waitGroups;
    payload.waitSuffixText = waitingSuffix(locale);
    payload.waitBotsText = waitBotsText(waitBotIds.size, locale);
    if (leadName.length > 0) {
      payload.leadName = leadName;
    }
    if (leadText.length > 0) {
      payload.leadText = leadText;
    }
    if (avatarColor !== undefined) {
      payload.avatarColor = avatarColor;
    }
    payload.forceRefresh = opts.forceRefresh;
    const result = new LiveResult();
    result.payload = payload;
    result.snapshot.tracked = trackedOf(activeEntries);
    return result;
  }

  // 优先级 2：运行中的目标
  if (activeEntries.length > 0) {
    activeEntries.sort((a: ActiveEntry, b: ActiveEntry): number => {
      const aActive = sameChatTarget(opts.activeChat, a.tracked.targetKind, a.tracked.targetId) ? 0 : 1;
      const bActive = sameChatTarget(opts.activeChat, b.tracked.targetKind, b.tracked.targetId) ? 0 : 1;
      if (aActive !== bActive) {
        return aActive - bActive;
      }
      if (a.tier !== b.tier) {
        return a.tier - b.tier;
      }
      const sinceDiff = (b.tracked.sinceMs === undefined ? 0 : b.tracked.sinceMs)
        - (a.tracked.sinceMs === undefined ? 0 : a.tracked.sinceMs);
      if (sinceDiff !== 0) {
        return sinceDiff;
      }
      if (a.tracked.key === b.tracked.key) {
        return 0;
      }
      return a.tracked.key < b.tracked.key ? -1 : 1;
    });
    const primary = activeEntries[0];
    const badgeCount = activeEntries.length - 1;
    const publicText = badgeCount > 0 ? botsWorkingText(activeEntries.length, locale) : workingOnText(locale);
    const detail = cleanLine(primary.detail, 120);
    const text = opts.prefs.preview ? (detail.length > 0 ? detail : publicText) : publicText;
    const payload = payloadOf(LiveKind.RUNNING, locale);
    payload.title = primary.tracked.name;
    payload.text = text;
    payload.publicText = publicText;
    payload.badgeCount = badgeCount;
    if (primary.tracked.sinceMs !== undefined) {
      payload.sinceMs = primary.tracked.sinceMs;
    }
    payload.character = primary.tracked.character;
    payload.preview = opts.prefs.preview;
    payload.deepLink = primary.deepLink;
    payload.eventId = `running:${primary.tracked.key}:${primary.tracked.sinceMs === undefined ? 0 : primary.tracked.sinceMs}:${activeEntries.length}`;
    payload.stage = primary.stage;
    payload.stageLabel = stageLabelFor(primary.stage, locale);
    payload.steps = primary.tracked.steps.slice(0);
    if (badgeCount > 0) {
      payload.othersText = botAlsoWorkingText(badgeCount, locale);
    }
    if (primary.tracked.color !== undefined && primary.tracked.color.length > 0) {
      payload.avatarColor = primary.tracked.color;
    }
    payload.forceRefresh = opts.forceRefresh;
    const result = new LiveResult();
    result.payload = payload;
    result.snapshot.tracked = trackedOf(activeEntries);
    return result;
  }

  // 优先级 3：结算（完成/失败），停留 15 秒
  if (prevTracked.length > 0) {
    const candidates: LiveTarget[] = [];
    if (opts.isForeground) {
      for (let i = 0; i < prevTracked.length; i += 1) {
        if (!sameChatTarget(opts.activeChat, prevTracked[i].targetKind, prevTracked[i].targetId)) {
          candidates.push(prevTracked[i]);
        }
      }
    } else {
      for (let i = 0; i < prevTracked.length; i += 1) {
        candidates.push(prevTracked[i]);
      }
    }
    let chosen: LiveTarget | undefined = undefined;
    let chosenFailure = new FailureProbe();
    if (candidates.length > 0) {
      chosen = candidates[0];
      for (let i = 0; i < candidates.length; i += 1) {
        const probe = detectFailureForTracked(candidates[i], team, locale);
        if (probe.failed) {
          chosen = candidates[i];
          chosenFailure = probe;
          break;
        }
      }
    } else if (prevTracked.length > 1) {
      for (let i = 0; i < prevTracked.length; i += 1) {
        const probe = detectFailureForTracked(prevTracked[i], team, locale);
        if (probe.failed) {
          chosen = prevTracked[i];
          chosenFailure = probe;
          break;
        }
      }
    }
    if (chosen !== undefined) {
      const kind = chosenFailure.failed ? LiveKind.FAILED : LiveKind.DONE;
      const bot = chosen.targetKind === 'bot' ? botByIdOf(team, chosen.targetId) : undefined;
      const room = chosen.targetKind === 'room' ? roomByIdOf(team, chosen.targetId) : undefined;
      const title = room !== undefined ? roomTitleOf(room, locale)
        : (bot !== undefined && bot.name.length > 0 ? bot.name : chosen.name);
      const publicText = kind === LiveKind.FAILED ? failedText(locale) : completedText(locale);
      let previewSnippet = publicText;
      if (kind === LiveKind.FAILED) {
        previewSnippet = chosenFailure.reason.length > 0 ? chosenFailure.reason : publicText;
      } else {
        const rawPreview = bot !== undefined && bot.preview !== undefined ? bot.preview
          : (room !== undefined ? room.preview : undefined);
        const cleaned = cleanLine(rawPreview, 120);
        previewSnippet = cleaned.length > 0 ? cleaned : publicText;
      }
      const targetKind = chosen.targetKind === 'room' ? 'room'
        : (chosen.targetKind === 'bot' ? 'bot' : 'needs');
      const deepLink = targetKind === 'needs' ? buildOpenChatUrl('needs', '', hostId)
        : buildOpenChatUrl(targetKind, chosen.targetId, hostId);
      const settle = new LiveSettle();
      settle.kind = kind;
      settle.targetKey = chosen.key;
      settle.targetKind = targetKind;
      settle.targetId = chosen.targetId;
      settle.title = title;
      settle.character = chosen.character;
      if (chosen.color !== undefined && chosen.color.length > 0) {
        settle.avatarColor = chosen.color;
      }
      settle.detailText = previewSnippet;
      settle.publicText = publicText;
      settle.deepLink = deepLink;
      settle.eventId = `${kind}:${chosen.key}:${nowMs}`;
      settle.untilMs = nowMs + LIVE_SETTLE_MS;
      const payload = buildSettlePayload(settle, opts.prefs.preview, locale);
      payload.forceRefresh = opts.forceRefresh;
      const result = new LiveResult();
      result.payload = payload;
      result.snapshot.settle = settle;
      result.settleDelayMs = LIVE_SETTLE_MS;
      return result;
    }
    return inactive(locale, opts.forceRefresh);
  }

  // 仍在停留中的结算
  const prevSettle = opts.prev === undefined ? undefined : opts.prev.settle;
  if (prevSettle !== undefined) {
    const viewingSettled = opts.isForeground
      && sameChatTarget(opts.activeChat, prevSettle.targetKind, prevSettle.targetId);
    const remaining = prevSettle.untilMs - nowMs;
    if (!viewingSettled && remaining > 0) {
      const payload = buildSettlePayload(prevSettle, opts.prefs.preview, locale);
      payload.forceRefresh = opts.forceRefresh;
      const result = new LiveResult();
      result.payload = payload;
      result.snapshot.settle = prevSettle;
      result.settleDelayMs = remaining;
      return result;
    }
  }

  return inactive(locale, opts.forceRefresh);
}

function trackedOf(entries: ActiveEntry[]): LiveTarget[] {
  const list: LiveTarget[] = [];
  for (let i = 0; i < entries.length; i += 1) {
    list.push(entries[i].tracked);
  }
  return list;
}

function buildSettlePayload(settle: LiveSettle, preview: boolean, locale: string): LivePayload {
  const payload = payloadOf(settle.kind, locale);
  payload.title = settle.title;
  payload.text = preview ? settle.detailText : settle.publicText;
  payload.publicText = settle.publicText;
  payload.badgeCount = 0;
  payload.character = settle.character;
  if (settle.avatarColor !== undefined) {
    payload.avatarColor = settle.avatarColor;
  }
  payload.preview = preview;
  payload.deepLink = settle.deepLink;
  payload.eventId = settle.eventId;
  payload.stage = settle.kind;
  payload.stageLabel = stageLabelFor(settle.kind, locale);
  payload.untilMs = settle.untilMs;
  return payload;
}

// ---------------------------------------------------------------- 等待摘要辅助

/** 去掉工具 ID 前缀/裸工具名，再拼摘要（上游 `waitingLeadLine`）。 */
function waitingLeadLine(summary: string, kind: string, locale: string): string {
  const parts = cleanLine(summary).split(/\s+·\s+/);
  const kept: string[] = [];
  for (let i = 0; i < parts.length; i += 1) {
    const stripped = stripLeadingToolPrefix(parts[i].trim());
    if (stripped.length > 0 && !isRawToolToken(stripped)) {
      kept.push(stripped);
    }
  }
  const joined = cleanLine(kept.join(' · '), 64);
  if (joined.length > 0) {
    return joined;
  }
  return kind.length > 0 ? cleanLine(genericWaitingText(kind, locale), 64) : '';
}

const RAW_TOOL_NAMES: Set<string> = new Set<string>([
  'bash', 'exec', 'shell', 'sh', 'zsh', 'terminal', 'cmd', 'powershell',
  'read', 'write', 'edit', 'patch', 'grep', 'glob', 'find', 'ls',
  'fetch', 'search', 'browser', 'computer', 'mail', 'email', 'python', 'node'
]);

function isRawToolToken(token: string): boolean {
  const trimmed = token.trim();
  if (trimmed.length === 0) {
    return false;
  }
  if (/^[a-z][a-z0-9]*(?:_{1,2}[a-z0-9]+)+$/i.test(trimmed)) {
    return true;
  }
  return RAW_TOOL_NAMES.has(trimmed.toLowerCase());
}

function stripLeadingToolPrefix(segment: string): string {
  const match = segment.match(/^([A-Za-z][A-Za-z0-9_.-]{1,64}):\s*(.*)$/);
  if (match !== null && isRawToolToken(match[1])) {
    return match[2].trim();
  }
  return segment;
}

/** 摘要是否已以目标名开头（避免「Coder · Coder …」）。 */
function startsWithTargetName(leadText: string, targetTitle: string): boolean {
  const title = targetTitle.trim();
  if (title.length === 0 || leadText.length === 0) {
    return false;
  }
  if (leadText.toLowerCase().indexOf(title.toLowerCase()) !== 0) {
    return false;
  }
  const nextChar = leadText.substring(title.length, title.length + 1);
  if (nextChar.length === 0) {
    return true;
  }
  if (/[A-Za-z0-9]$/.test(title)) {
    return !/[A-Za-z0-9]/.test(nextChar);
  }
  return true;
}

/** 结算目标是否仍在停留期内（供驱动层决定下一次唤醒）。 */
export function settleRemainingMs(snapshot: LiveSnapshot | undefined, nowMs: number): number {
  if (snapshot === undefined || snapshot.settle === undefined) {
    return 0;
  }
  return Math.max(0, snapshot.settle.untilMs - nowMs);
}
