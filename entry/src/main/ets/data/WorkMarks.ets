// 工作标记与工作短语：Bot 正在做什么 → 头像标记的运动态 + ActionRow 的短语。
// 1:1 移植 RN 三处权威源（v0.4.12）：
//   `ds-bot/src/shared/mark-states.js`  —— RUNNING_STATES / toolState / botState / 头像徽章 / 移交判定；
//   `mobile/src/ui/phrases.ts`          —— ACTIVITY_PHRASES / TOOL_PHRASES / workPhrase / runningActivityOf；
//   `mobile/src/team/mark-state.ts`     —— ownWorkOf / botRunning / workMarkState。
//
// ArkTS 适配（对照原版逐条）：
//   文案取 zh 词典（`ds-bot/src/client/locales/zh.js:1446-1465,1733`）直接内联 ——
//   本工程无 i18n 模块，页面文案均为硬编码 zh。'Writing a file' 在 zh 词典里
//   **没有**条目（t() 回退英文键），这里同样保留英文原文。
//   `Object.hasOwn(ACTIVITY_PHRASES, w)` → `Record` 下标判空（工程惯例）。
//   `doing: WorkDetail | string` 联合 → `WorkBot | WorkRoom | string`（两类模型
//   都有 tool/said/note/target；switching/folder 只在 WorkBot 上，WorkRoom 视为 false）。

import {
  Bot,
  BotBlocked,
  BotFailure,
  BotTask,
  BrowserHold,
  ComputerAsk,
  ConnectorRequest,
  MailRequest,
  SecretRequest,
  TeamState,
  WorkBot,
  WorkRoom
} from './Models';

// ------------------------------------------------------------ mark-states.js

/** 全部标记态（顺序即展示优先级的参考，见 `avatar/states.js`）。 */
export const MARK_STATES: string[] = ['idle', 'thinking', 'searching', 'working', 'sending',
  'orbit', 'waiting', 'background', 'alert', 'failed', 'done', 'replied'];

/** 戴「工作中」徽章的态。 */
const RUNNING_STATE_SET: Set<string> = new Set<string>(['thinking', 'searching', 'working',
  'sending', 'orbit', 'done']);

/** 回合之间的态；跑着的回合显示它正在做的事而不是这些。 */
const BETWEEN_STATES: Set<string> = new Set<string>(['waiting', 'background', 'failed', 'replied']);

export function botState(running: boolean, activity: string | undefined, alert: string | undefined,
  failed: boolean = false, background: boolean = false, replied: boolean = false): string {
  const word = activity !== undefined ? activity : '';
  if (running) {
    return MARK_STATES.indexOf(word) >= 0 && !BETWEEN_STATES.has(word) ? word : 'working';
  }
  if (alert !== undefined && alert.length > 0) {
    return 'alert';
  }
  if (failed) {
    return 'failed';
  }
  if (word === 'waiting') {
    return 'waiting';
  }
  if (background) {
    return 'background';
  }
  return replied ? 'replied' : 'idle';
}

/** 工具名 → 标记态：消息/委托系 'sending'，检索系 'searching'，其余 'working'。 */
export function toolState(name: string): string {
  if (/^(message_bot|delegate_work|ask_back|answer_work|cancel_work|note_bot|stop_bot|create_bot|update_bot|create_group|update_group|delete_group|post_to_group)$/.test(name)) {
    return 'sending';
  }
  if (/search|fetch|browse|read|grep|glob|list|recall/i.test(name)) {
    return 'searching';
  }
  return 'working';
}

/** 一次只戴一个徽章：等回复 > 工作中 > 群管理员 > Main Bot。 */
export function avatarBadge(state: string, main: boolean = false, admin: boolean = false,
  badge: boolean = true): string {
  if (!badge) {
    return '';
  }
  if (state === 'alert') {
    return 'alert';
  }
  if (RUNNING_STATE_SET.has(state)) {
    return 'working';
  }
  if (admin) {
    return 'admin';
  }
  return main ? 'main' : '';
}

/**
 * RN `ui/badge.ts:badgeOf`：手机头像的角标（`alert` / `working` / `main` / `''`）。
 * 手机不给 Bot 画 admin 徽章（RN 把 `admin` 折成 `null`）。
 */
export function badgeOf(state: string, waiting: boolean = false, working: boolean = false,
  main: boolean = false, badge: boolean = true): string {
  const effective = state.length > 0 ? state
    : (waiting ? 'alert' : (working ? 'working' : 'idle'));
  const kind = avatarBadge(effective, main, false, badge);
  return kind === 'admin' ? '' : kind;
}

export function isBrowserHandoff(hold: Object | undefined): boolean {
  if (hold === undefined || !isRecordLike(hold)) {
    return false;
  }
  const record = hold as Record<string, Object>;
  return record['callId'] !== undefined && record['callId'] !== null;
}

export function isComputerHandoff(hold: Object | undefined): boolean {
  if (hold === undefined) {
    return false;
  }
  const record = isRecordLike(hold) ? hold as Record<string, Object> : undefined;
  if (record === undefined) {
    return false;
  }
  const by = record['by'];
  const fromBot = record['fromBot'];
  const callId = record['callId'];
  const reason = record['reason'];
  return by === 'bot' || fromBot === true || callId !== undefined ||
    (typeof reason === 'string' && (reason as string) !== '' && (reason as string) !== 'takeover');
}

function isRecordLike(value: Object): boolean {
  return !Array.isArray(value) && typeof value === 'object';
}

// ------------------------------------------------------------ phrases.ts

/** 活动词 → 短语（zh：`zh.js:1446-1450,1457`）。 */
const ACTIVITY_PHRASES: Record<string, string> = {
  'thinking': '想一想',
  'searching': '上网搜索',
  'working': '在做了',
  'sending': '在做了',
  'orbit': '在做了',
};

/** `[工具名正则, 短语]`；短语取 zh 词典（`zh.js:1455-1459,1465,1733`），
 *  'Writing a file' 无 zh 条目，保留英文（t() 的回退行为）。 */
const TOOL_PHRASES: [RegExp, string][] = [
  [/web_?search|search_?web/i, '上网搜索'],
  [/fetch|browse|browser|web/i, '阅读网页'],
  [/shell|bash|pwsh|powershell|exec|command|terminal/i, '运行命令'],
  [/^(read|view|cat)\b|read_/i, '打开文件'],
  [/write|edit|patch|create_file/i, 'Writing a file'],
  [/recall|memory|remember/i, '正在查看记忆'],
];

/**
 * Bot 私聊的前台运行详情：优先 `work.bots[id]`（结构化步骤，且必须属于它自己的
 * 会话 —— `roomId` 缺失），否则活动词**只有**落在 ACTIVITY_PHRASES 里才回退
 * （'waiting' / 'alert' 永不算运行）。
 */
export function runningActivityOf(workBot: WorkBot | undefined,
  activityWord: string | undefined): WorkBot | string | undefined {
  if (workBot !== undefined) {
    return workBot.roomId.length === 0 ? workBot : undefined;
  }
  if (activityWord !== undefined && ACTIVITY_PHRASES[activityWord] !== undefined) {
    return activityWord;
  }
  return undefined;
}

/**
 * 把「正在做什么」说成一句短语（桌面 cells.js 的口径）：先看它步骤里说了什么，
 * 否则按工具归类，再带上目标。字符串入参：活动词直接出短语，其他字符串当工具名。
 */
export function workPhrase(doing: WorkBot | WorkRoom | string | undefined): string {
  if (typeof doing === 'string') {
    const phrase = ACTIVITY_PHRASES[doing];
    if (phrase !== undefined) {
      return phrase;
    }
    // 非活动词的字符串按工具名处理（RN `{ tool: doing }`）。
    return toolLabel(doing, '');
  }
  if (doing === undefined) {
    return '想一想';
  }
  const switching = doing instanceof WorkBot ? doing.switching : false;
  const folder = doing instanceof WorkBot ? doing.folder : false;
  if (switching) {
    return folder ? '正在切换工作文件夹' : '整理记忆，换到新对话';
  }
  const own = (doing.said.length > 0 ? doing.said : doing.note).replace(/[\s.。…]+$/u, '');
  if (own.length > 0) {
    return own;
  }
  return toolLabel(doing.tool, doing.target);
}

function toolLabel(tool: string, target: string): string {
  if (tool.length === 0) {
    return '想一想';
  }
  let label = '在做了';
  for (let i = 0; i < TOOL_PHRASES.length; i += 1) {
    if (TOOL_PHRASES[i][0].test(tool)) {
      label = TOOL_PHRASES[i][1];
      break;
    }
  }
  return target.length > 0 ? `${label} · ${target}` : label;
}

// ------------------------------------------------------------ mark-state.ts

/** 后台任务里算「活着」的状态（RN `ACTIVE_TASK_STATUSES`）。 */
const ACTIVE_TASK_STATUS: Set<string> = new Set<string>(['running', 'waiting_work', 'waiting_approval']);

/** RN `directChatBlock`：Bot 在私聊里被凭证/余额卡住（群里卡住不算头像状态）。 */
export function directChatBlock(bot: Bot | undefined): BotBlocked | undefined {
  if (bot === undefined) {
    return undefined;
  }
  const blocked = bot.blocked;
  if (blocked === undefined) {
    return undefined;
  }
  return blocked.roomId === undefined || blocked.roomId.length === 0 ? blocked : undefined;
}

/** 一组请求里是否还有 `status === 'pending'`（`directOnly` 只收 roomId 缺省的私聊请求）。 */
function secretPending(list: SecretRequest[] | undefined, directOnly: boolean): boolean {
  if (list === undefined) {
    return false;
  }
  for (let i = 0; i < list.length; i += 1) {
    const roomId = list[i].roomId;
    const direct = roomId === undefined || roomId.length === 0;
    if (list[i].status === 'pending' && (!directOnly || direct)) {
      return true;
    }
  }
  return false;
}

function connectorPending(list: ConnectorRequest[] | undefined): boolean {
  if (list === undefined) {
    return false;
  }
  for (let i = 0; i < list.length; i += 1) {
    if (list[i].status === 'pending') {
      return true;
    }
  }
  return false;
}

function mailPending(list: MailRequest[] | undefined): boolean {
  if (list === undefined) {
    return false;
  }
  for (let i = 0; i < list.length; i += 1) {
    if (list[i].status === 'pending') {
      return true;
    }
  }
  return false;
}

/** 浏览器 hold 是否真的在等（`callId` 非空 —— 解析后的哨兵模型，D-023）。 */
function browserHoldWaiting(hold: BrowserHold | undefined): boolean {
  return hold !== undefined && hold.callId.length > 0;
}

/** 电脑 hold 的 typed 版（与 `Pending.isComputerHandoff` 同口径；不要用 Object 版）。 */
function computerHoldWaiting(hold: BrowserHold | undefined): boolean {
  if (hold === undefined) {
    return false;
  }
  return hold.by === 'bot' || hold.fromBot || hold.callId.length > 0 ||
    (hold.reason.length > 0 && hold.reason !== 'takeover');
}

/**
 * 这个 Bot 的头像标记态（RN `team/mark-state.ts:73-108` `botMarkState`）：
 * 先看电脑刚说的活动词，再叠加「等你回复 / 等你批准 / 卡住 / 失败 / 后台任务 / 未读回复」。
 * `replied` = 有未读回复（`hasUnreadBotReply`）；`latestTurn` 传 -1 表示未指定
 * （RN 的 `options?.latestTurn` undefined）。
 */
export function botMarkState(team: TeamState | undefined, bot: Bot,
  replied: boolean = false, latestTurn: number = -1): string {
  const id = bot.id;
  const part = bot.sessionId !== undefined && bot.sessionId.length > 0 ? bot.sessionId : id;
  const work = team !== undefined ? team.work : undefined;
  // 群里的批准画在群上，不画在成员头像上（#1623）。
  const approvals = work !== undefined ? work.approvals : [];
  let ownBlocking = false;
  let ownDeferred = false;
  for (let i = 0; i < approvals.length; i += 1) {
    const entry = approvals[i];
    const direct = entry.roomId === undefined || entry.roomId.length === 0;
    if (direct && entry.botId === id && entry.answerable !== false) {
      if (entry.taskId === undefined) {
        ownBlocking = true;
      } else {
        ownDeferred = true;
      }
    }
  }
  const live = team !== undefined ? team.computerLive : undefined;
  let fgComputer = false;
  if (live !== undefined) {
    live.asks.forEach((ask: ComputerAsk) => {
      if (ask.roomId.length === 0 && ask.botId === id) {
        fgComputer = true;
      }
    });
  }
  // 群内密钥（#2925）只进 Inbox，不算成员私聊的卡。
  const card = secretPending(team !== undefined ? getSecretRequests(team, id) : undefined, true) ||
    connectorPending(team !== undefined ? getConnectorRequests(team, id) : undefined) ||
    mailPending(team !== undefined ? getMailRequests(team, id) : undefined);
  const question = team !== undefined &&
    ((team.questions !== undefined && team.questions.has(part)) ||
      (team.views !== undefined && team.views.has(part)));
  const handoff = team !== undefined &&
    (browserHoldWaiting(team.browserHolds !== undefined ? team.browserHolds.get(id) : undefined) ||
      (live !== undefined && computerHoldWaiting(live.holds.get(id))));
  // 私聊的后台任务（不带 roomId）。
  let background = false;
  let taskWaitingApproval = false;
  for (let i = 0; i < bot.tasks.length; i += 1) {
    const task: BotTask = bot.tasks[i];
    const taskRoom = task.roomId;
    const inRoom = taskRoom !== undefined && taskRoom.length > 0;
    if (inRoom || !ACTIVE_TASK_STATUS.has(task.status)) {
      continue;
    }
    background = true;
    if (task.status === 'waiting_approval') {
      taskWaitingApproval = true;
    }
  }
  // 前台一停就等你答的卡；后台任务的批准/待学技能不停前台。
  const blocking = ownBlocking || fgComputer || card || question || handoff;
  const learning = team !== undefined && team.learning !== undefined ? team.learning.get(id) : undefined;
  const waits = blocking || ownDeferred || taskWaitingApproval ||
    (learning !== undefined && learning.length > 0);
  // 上一轮失败 / 私聊被卡（mark.js lastTurnFailed）。
  const failure: BotFailure | undefined = bot.failures.get(part);
  const tail = team !== undefined && team.botTails !== undefined ? team.botTails.get(id) : undefined;
  const turn = latestTurn >= 0 ? latestTurn
    : (tail !== undefined && tail.latestTurn !== undefined ? tail.latestTurn : bot.latestTurn);
  const failed = directChatBlock(bot) !== undefined ||
    (failure !== undefined && !(failure.turn >= 1 && turn !== undefined && turn > failure.turn));
  // 电脑对「Bot 在做什么」的原话。
  const activity = team !== undefined && team.activity !== undefined ? team.activity.get(id) : undefined;
  const doing = blocking ? 'alert' : (activity === 'alert' ? undefined : activity);
  return botState(botRunning(team, id), doing, waits ? 'alert' : undefined, failed,
    background, replied);
}

function getSecretRequests(team: TeamState, id: string): SecretRequest[] | undefined {
  return team.secretRequests !== undefined ? team.secretRequests.get(id) : undefined;
}

function getConnectorRequests(team: TeamState, id: string): ConnectorRequest[] | undefined {
  return team.connectorRequests !== undefined ? team.connectorRequests.get(id) : undefined;
}

function getMailRequests(team: TeamState, id: string): MailRequest[] | undefined {
  return team.mailRequests !== undefined ? team.mailRequests.get(id) : undefined;
}

/** 这个 Bot 现在是否在跑一个回合（自己的会话或群里）。 */
export function botRunning(team: TeamState | undefined, botId: string): boolean {
  const work = team !== undefined ? team.work : undefined;
  if (work !== undefined && work.bots.get(botId) !== undefined) {
    return true;
  }
  if (work === undefined) {
    return false;
  }
  let found = false;
  work.rooms.forEach((list: WorkRoom[]) => {
    if (found) {
      return;
    }
    for (let i = 0; i < list.length; i += 1) {
      if (list[i].botId === botId) {
        found = true;
        return;
      }
    }
  });
  return found;
}

/**
 * Bot 自己会话的前台工作（绝不算群工作 —— 即使 host 的 work.bots 在 Bot 只在
 * 群里干活时也回退成群回合）。ArkTS 联合返回：结构化（WorkBot）、活动词（string）
 * 或没有（undefined）。
 */
export function ownWorkOf(team: TeamState | undefined, botId: string): WorkBot | string | undefined {
  const work = team !== undefined ? team.work : undefined;
  const workBot = work !== undefined ? work.bots.get(botId) : undefined;
  if (workBot !== undefined) {
    return workBot.roomId.length === 0 ? workBot : undefined;
  }
  if (botRunning(team, botId)) {
    return undefined;
  }
  const activity = team !== undefined ? team.activity : undefined;
  return runningActivityOf(undefined, activity !== undefined ? activity.get(botId) : undefined);
}

/** 跑着的回合自己的标记（会话活动行）：没跑工具前 'thinking'，跑起来看工具。 */
export function workMarkState(doing: WorkBot | WorkRoom | string | undefined): string {
  if (typeof doing === 'string') {
    return RUNNING_STATE_SET.has(doing) ? doing : 'thinking';
  }
  const switching = doing !== undefined && doing instanceof WorkBot ? doing.switching : false;
  const tool = doing !== undefined ? doing.tool : '';
  return switching || tool.length === 0 ? 'thinking' : toolState(tool);
}
