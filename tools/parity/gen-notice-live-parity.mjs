// T045 / J-01 对拍期望值生成器：通知与实况共用归约（节流窗口 / 当前会话抑制 / 总开关）。
//
// 直跑 RN v0.4.14 `mobile/src/team/live-activity.ts`（Node 24 原生剥类型）产出
// 「同一份状态、不同偏好/前后台/当前会话」下的实况 payload 期望；节流窗口的 800ms
// 直接读上游 `background-task.ts` 的 `BG_LIVE_DEBOUNCE_MS`（该文件依赖 React Native，
// 不 import，只静态核对常量存在后取值）。
//
// 产出：`tools/parity/notice-live-parity.json` + `entry/src/ohosTest/ets/test/NoticeLiveParityData.ets`

import { DEFAULT_RN_ROOT, etsString, importUpstream, readUpstream, writeFileEnsured } from './lib/upstream.mjs';

const rnRoot = process.argv[2] ?? DEFAULT_RN_ROOT;
const jsonOut = process.argv[3] ?? 'tools/parity/notice-live-parity.json';
const etsOut = process.argv[4] ?? 'entry/src/ohosTest/ets/test/NoticeLiveParityData.ets';

const live = await importUpstream(rnRoot, 'mobile/src/team/live-activity.ts');

// 上游后台路径的 800ms 去抖（`background-task.ts:20`）。
const bgSource = readUpstream(rnRoot, 'mobile/src/team/background-task.ts');
const debounceMatch = /export const BG_LIVE_DEBOUNCE_MS = (\d+)/.exec(bgSource);
if (debounceMatch === null) throw new Error('BG_LIVE_DEBOUNCE_MS not found upstream');
const bgDebounceMs = Number(debounceMatch[1]);
// 鸿蒙 FR-003：刷新间隔不超过约 1 秒（在上游 800ms 去抖之上再加最小间隔）。
const minIntervalMs = 1000;

function delayFor(elapsed) {
  return elapsed >= minIntervalMs ? bgDebounceMs : minIntervalMs - Math.max(0, elapsed);
}

const NOW = 100000;

function runningTeam() {
  return {
    bots: [{ id: 'b1', name: 'Coder', sessionId: 's1', tasks: [], failures: {} }],
    rooms: [],
    work: {
      bots: { b1: { since: 1000, tool: 'search', said: '', switching: false } },
      rooms: {}, turns: {}, agents: {}, approvals: [],
    },
    activity: {},
    inbox: { items: [] },
    botTails: {},
  };
}

function idleTeam() {
  return {
    bots: [{ id: 'b1', name: 'Coder', sessionId: 's1', tasks: [], failures: {} }],
    rooms: [],
    work: { bots: {}, rooms: {}, turns: {}, agents: {}, approvals: [] },
    activity: {},
    inbox: { items: [] },
    botTails: {},
  };
}

function trackedPrev() {
  return {
    tracked: [{
      key: 'bot:b1', targetKind: 'bot', targetId: 'b1', name: 'Coder',
      character: 'bot', sinceMs: 1000, stage: 'working', steps: [],
    }],
    settle: null,
  };
}

const CASES = [
  { name: 'master-off', team: runningTeam(), prev: null, enabled: false, liveActivity: true, preview: true, isForeground: false, chatKind: '', chatId: '' },
  { name: 'live-off', team: runningTeam(), prev: null, enabled: true, liveActivity: false, preview: true, isForeground: false, chatKind: '', chatId: '' },
  { name: 'preview-off-running', team: runningTeam(), prev: null, enabled: true, liveActivity: true, preview: false, isForeground: false, chatKind: '', chatId: '' },
  { name: 'master-off-settle', team: idleTeam(), prev: trackedPrev(), enabled: false, liveActivity: true, preview: true, isForeground: false, chatKind: '', chatId: '' },
  { name: 'foreground-same-chat-suppressed', team: idleTeam(), prev: trackedPrev(), enabled: true, liveActivity: true, preview: true, isForeground: true, chatKind: 'bot', chatId: 'b1' },
  { name: 'foreground-other-chat-settles', team: idleTeam(), prev: trackedPrev(), enabled: true, liveActivity: true, preview: true, isForeground: true, chatKind: 'bot', chatId: 'b2' },
  { name: 'background-same-chat-settles', team: idleTeam(), prev: trackedPrev(), enabled: true, liveActivity: true, preview: true, isForeground: false, chatKind: 'bot', chatId: 'b1' },
  { name: 'no-team', team: null, prev: null, enabled: true, liveActivity: true, preview: true, isForeground: false, chatKind: '', chatId: '' },
];

const cases = CASES.map(c => {
  const result = live.reduceLiveActivity(c.team, {
    hostId: 'host-1',
    prefs: { enabled: c.enabled, liveActivity: c.liveActivity, preview: c.preview },
    locale: 'zh',
    isForeground: c.isForeground,
    activeChat: c.chatKind === '' ? null : { kind: c.chatKind, id: c.chatId },
    prevSnapshot: c.prev,
    nowMs: NOW,
  });
  const payload = result.payload;
  return {
    name: c.name,
    enabledPref: c.enabled,
    livePref: c.liveActivity,
    previewPref: c.preview,
    isForeground: c.isForeground,
    chatKind: c.chatKind,
    chatId: c.chatId,
    hasTeam: c.team !== null,
    hasPrev: c.prev !== null,
    expectedActive: payload.active === true,
    expectedEnabled: payload.enabled === true,
    expectedSettleDelayMs: result.settleDelayMs ?? 0,
  };
});

const THROTTLE_CASES = [0, 500, 999, 1000, 5000, -1].map(elapsed => ({
  elapsed,
  expected: delayFor(elapsed),
}));

const payload = {
  rnRoot,
  generatedBy: 'tools/parity/gen-notice-live-parity.mjs',
  bgDebounceMs,
  minIntervalMs,
  cases,
  throttleCases: THROTTLE_CASES,
};
writeFileEnsured(jsonOut, JSON.stringify(payload, null, 2) + '\n');

const q = etsString;
let ets = `// 由 \`tools/parity/gen-notice-live-parity.mjs\` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 \`tools/parity/notice-live-parity.json\`。

export const NOTICE_LIVE_BG_DEBOUNCE_MS: number = ${bgDebounceMs};
export const NOTICE_LIVE_MIN_INTERVAL_MS: number = ${minIntervalMs};

export class NoticeLiveCase {
  name: string = '';
  enabledPref: boolean = true;
  livePref: boolean = true;
  previewPref: boolean = true;
  isForeground: boolean = false;
  chatKind: string = '';
  chatId: string = '';
  hasTeam: boolean = true;
  hasPrev: boolean = false;
  expectedActive: boolean = false;
  expectedEnabled: boolean = false;
  expectedSettleDelayMs: number = 0;
}

export class NoticeThrottleCase {
  elapsed: number = 0;
  expected: number = 0;
}

export const NOTICE_LIVE_CASES: NoticeLiveCase[] = [
`;
for (const c of cases) {
  ets += `  { name: ${q(c.name)}, enabledPref: ${c.enabledPref}, livePref: ${c.livePref}, previewPref: ${c.previewPref}, isForeground: ${c.isForeground}, chatKind: ${q(c.chatKind)}, chatId: ${q(c.chatId)}, hasTeam: ${c.hasTeam}, hasPrev: ${c.hasPrev}, expectedActive: ${c.expectedActive}, expectedEnabled: ${c.expectedEnabled}, expectedSettleDelayMs: ${c.expectedSettleDelayMs} },\n`;
}
ets += '];\n\n';

ets += 'export const NOTICE_THROTTLE_CASES: NoticeThrottleCase[] = [\n';
for (const c of THROTTLE_CASES) {
  ets += `  { elapsed: ${c.elapsed}, expected: ${c.expected} },\n`;
}
ets += '];\n';

writeFileEnsured(etsOut, ets);
process.stdout.write(`wrote ${jsonOut} and ${etsOut} (cases${cases.length} throttle${THROTTLE_CASES.length} bgDebounce${bgDebounceMs})\n`);
