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

import { TeamState, WorkBot, WorkRoom } from './Models';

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
