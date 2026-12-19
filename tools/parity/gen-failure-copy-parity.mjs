// T034 / J-06 对拍期望值生成器：失败文案与动作（`failure-copy.ts`）。
//
// 直跑 RN v0.4.14 `mobile/src/screens/chat/failure-copy.ts`（Node 24 原生剥类型），
// `setLang('zh')` 后取实际渲染值，产出：
//   - `tools/parity/failure-copy-parity.json`
//   - `entry/src/ohosTest/ets/test/FailureCopyParityData.ets`
//
// 覆盖：错误码 → 文案（含 status / canContinue）、blockedActions、offersModelFix、
// failureCardActions（平台门）、blockedFailureMessage、currentChatFailure。

import { DEFAULT_RN_ROOT, etsString, importUpstream, writeFileEnsured } from './lib/upstream.mjs';

const rnRoot = process.argv[2] ?? DEFAULT_RN_ROOT;
const jsonOut = process.argv[3] ?? 'tools/parity/failure-copy-parity.json';
const etsOut = process.argv[4] ?? 'entry/src/ohosTest/ets/test/FailureCopyParityData.ets';

const i18n = await importUpstream(rnRoot, 'mobile/src/ui/i18n.ts');
if (typeof i18n.setLang === 'function') {
  i18n.setLang('zh');
}
const copy = await importUpstream(rnRoot, 'mobile/src/screens/chat/failure-copy.ts');

// ------------------------------------------------------------------ 场景
const TEXT_CASES = [
  { name: 'missing-credential', code: 'MISSING_CREDENTIAL', nameArg: 'Coder', provider: 'DeepSeek' },
  { name: 'invalid-credential', code: 'INVALID_CREDENTIAL', nameArg: 'Coder', provider: 'DeepSeek' },
  { name: 'auth-no-status', code: 'AUTH', nameArg: 'Coder', provider: 'OpenAI' },
  { name: 'auth-status', code: 'AUTH', nameArg: 'Coder', provider: 'OpenAI', status: 401 },
  { name: 'content-policy', code: 'CONTENT_POLICY', nameArg: 'Coder', provider: 'OpenAI', status: 400 },
  { name: 'quota-status', code: 'QUOTA', nameArg: 'Coder', provider: 'DeepSeek', status: 402 },
  { name: 'account-quota', code: 'ACCOUNT_QUOTA', nameArg: 'Coder', provider: 'DeepSeek' },
  { name: 'rate-limit-status', code: 'RATE_LIMIT', nameArg: 'Coder', provider: 'OpenAI', status: 429 },
  { name: 'server-status', code: 'SERVER', nameArg: 'Coder', provider: 'OpenAI', status: 500 },
  { name: 'context-window', code: 'CONTEXT_WINDOW_EXCEEDED', nameArg: 'Coder', provider: 'OpenAI' },
  { name: 'unknown-model', code: 'UNKNOWN_MODEL', nameArg: 'Coder', provider: 'OpenAI' },
  { name: 'local-agent-exit', code: 'LOCAL_AGENT_EXIT', nameArg: 'Beacon', provider: '' },
  { name: 'local-agent-model', code: 'LOCAL_AGENT_MODEL', nameArg: 'Beacon', provider: '' },
  { name: 'local-agent-mode', code: 'LOCAL_AGENT_MODE', nameArg: 'Beacon', provider: '' },
  { name: 'local-agent-missing', code: 'LOCAL_AGENT_MISSING', nameArg: 'Beacon', provider: '' },
  { name: 'local-agent-session-lost', code: 'LOCAL_AGENT_SESSION_LOST', nameArg: 'Beacon', provider: '' },
  { name: 'no-adapter', code: 'NO_ADAPTER', nameArg: 'Beacon', provider: '' },
  { name: 'paused-loop-continue', code: 'TURN_PAUSED_LOOP', nameArg: 'Beacon', provider: '', canContinue: true },
  { name: 'paused-loop-no-continue', code: 'TURN_PAUSED_LOOP', nameArg: 'Beacon', provider: '', canContinue: false },
  { name: 'paused-switch-limit', code: 'TURN_PAUSED_SWITCH_LIMIT', nameArg: 'Beacon', provider: '', canContinue: false },
  { name: 'unknown-code', code: 'SOMETHING_UNKNOWN', nameArg: 'Beacon', provider: '' },
];

const BLOCKED_CASES = [
  { name: 'missing-cred', code: 'MISSING_CREDENTIAL', provider: 'deepseek-official' },
  { name: 'invalid-cred', code: 'INVALID_CREDENTIAL', provider: 'openai' },
  { name: 'auth', code: 'AUTH', provider: 'openai' },
  { name: 'quota-official', code: 'QUOTA', provider: 'deepseek-official' },
  { name: 'quota-other', code: 'QUOTA', provider: 'openai' },
  { name: 'account-quota', code: 'ACCOUNT_QUOTA', provider: 'deepseek-official' },
  { name: 'new-part', code: 'CONTEXT_WINDOW_EXCEEDED', provider: 'openai' },
];

const MODEL_FIX_CODES = [
  'LOCAL_AGENT_MODEL', 'LOCAL_AGENT_MISSING', 'UNKNOWN_MODEL', 'INVALID_CONFIG',
  'LOCAL_AGENT_EXIT', 'SERVER', 'TURN_PAUSED_LOOP', ''
];

const CARD_ACTION_CASES = [];
for (const code of ['TURN_PAUSED_LOOP', 'TURN_PAUSED_SWITCH_LIMIT', 'LOCAL_AGENT_MODEL', 'UNKNOWN_MODEL', 'SERVER', 'AUTH']) {
  for (const os of ['ios', 'android', 'web']) {
    CARD_ACTION_CASES.push({ name: `${code}-${os}`, code, platformOs: os });
  }
}

// failures CSV：`sessionId~turn~code~message~at|...`；turn/at 用 -1 表示 undefined。
function failuresFromSeeds(seeds) {
  const map = {};
  for (const s of seeds) {
    map[s.sessionId] = {
      ...(s.turn === undefined ? {} : { turn: s.turn }),
      code: s.code,
      message: s.message,
      ...(s.provider === undefined ? {} : { provider: s.provider }),
      ...(s.at === undefined ? {} : { at: s.at }),
    };
  }
  return map;
}

const BLOCKED_MSG_CASES = [
  {
    name: 'same-failure-reports-message',
    blocked: { code: 'LOCAL_AGENT_EXIT', sessionId: 'part-1', at: 10 },
    failures: [{ sessionId: 'part-1', turn: 3, code: 'LOCAL_AGENT_EXIT', message: 'gone', at: 11 }],
  },
  {
    name: 'later-failure-superseded',
    blocked: { code: 'LOCAL_AGENT_EXIT', sessionId: 'part-1', at: 10 },
    failures: [{ sessionId: 'part-1', turn: 4, code: 'LOCAL_AGENT_MODEL', message: 'switched', at: 50 }],
  },
  {
    name: 'no-session',
    blocked: { code: 'LOCAL_AGENT_EXIT' },
    failures: [{ sessionId: 'part-1', turn: 3, code: 'LOCAL_AGENT_EXIT', message: 'gone', at: 10 }],
  },
  {
    name: 'older-host-no-time',
    blocked: { code: 'SERVER', sessionId: 'part-2' },
    failures: [{ sessionId: 'part-2', code: 'SERVER', message: 'boom' }],
  },
];

const CURRENT_FAILURE_CASES = [
  {
    name: 'current-part-failure',
    failures: [
      { sessionId: 'part-1', turn: 3, code: 'SERVER', message: 'boom', provider: 'openai', at: 100 },
      { sessionId: 'part-0', turn: 2, code: 'AUTH', message: 'bad key', provider: 'openai', at: 50 },
    ],
    sessionId: 'part-1',
    latestTurn: 3,
    blocked: null,
  },
  {
    name: 'superseded-by-turn',
    failures: [{ sessionId: 'part-1', turn: 2, code: 'SERVER', message: 'boom', at: 100 }],
    sessionId: 'part-1',
    latestTurn: 3,
    blocked: null,
  },
  {
    name: 'blocked-dedup',
    failures: [{ sessionId: 'part-1', turn: 3, code: 'LOCAL_AGENT_MODEL', message: 'x', at: 10 }],
    sessionId: 'part-1',
    latestTurn: 3,
    blocked: { code: 'LOCAL_AGENT_MODEL', sessionId: 'part-1', at: 10 },
  },
  {
    name: 'host-session-mismatch',
    failures: [{ sessionId: 'part-old', turn: 2, code: 'SERVER', message: 'boom', at: 100 }],
    sessionId: 'part-old',
    latestTurn: 2,
    blocked: null,
    hostSessionId: 'part-new',
  },
  {
    name: 'host-session-match',
    failures: [{ sessionId: 'part-old', turn: 2, code: 'SERVER', message: 'boom', at: 100 }],
    sessionId: 'part-old',
    latestTurn: 2,
    blocked: null,
    hostSessionId: 'part-old',
  },
  { name: 'no-failures', failures: [], sessionId: 'part-1', latestTurn: 3, blocked: null },
];

// ------------------------------------------------------------------ 驱动上游
const textCases = TEXT_CASES.map(c => {
  const expected = copy.failureText(c.code, c.nameArg, c.provider,
    c.status === undefined ? undefined : c.status,
    c.canContinue === undefined ? undefined : { canContinue: c.canContinue });
  return { name: c.name, code: c.code, nameArg: c.nameArg, provider: c.provider, status: c.status === undefined ? -1 : c.status, canContinue: c.canContinue !== false, expected };
});

const blockedCases = BLOCKED_CASES.map(c => {
  const actions = copy.blockedActions({ code: c.code, ...(c.provider ? { provider: c.provider } : {}) }, c.provider);
  return { name: c.name, code: c.code, provider: c.provider, expectedKey: actions.key, expectedTopUp: actions.topUp, expectedNewPart: actions.newPart, expectedKeyLabel: actions.keyLabel };
});

const modelFixCases = MODEL_FIX_CODES.map(code => ({
  name: code === '' ? 'undefined' : code,
  code,
  expected: copy.offersModelFix(code === '' ? undefined : code),
}));

const cardActionCases = CARD_ACTION_CASES.map(c => {
  const actions = copy.failureCardActions(c.code, c.platformOs);
  return { name: c.name, code: c.code, platformOs: c.platformOs, expectedModelFix: actions.modelFix, expectedResume: actions.resume };
});

const blockedMsgCases = BLOCKED_MSG_CASES.map(c => {
  const got = copy.blockedFailureMessage(c.blocked, failuresFromSeeds(c.failures));
  return {
    name: c.name,
    blockedCode: c.blocked.code,
    blockedSessionId: c.blocked.sessionId === undefined ? '' : c.blocked.sessionId,
    blockedAt: c.blocked.at === undefined ? -1 : c.blocked.at,
    failuresCsv: c.failures.map(f => `${f.sessionId}~${f.turn === undefined ? -1 : f.turn}~${f.code}~${f.message === undefined ? '' : f.message}~${f.at === undefined ? -1 : f.at}`).join('|'),
    expected: got === undefined ? '' : got,
  };
});

const currentFailureCases = CURRENT_FAILURE_CASES.map(c => {
  const got = copy.currentChatFailure(failuresFromSeeds(c.failures), c.sessionId,
    c.latestTurn === undefined ? undefined : c.latestTurn,
    c.blocked === null ? undefined : c.blocked,
    c.hostSessionId === undefined ? undefined : c.hostSessionId);
  return {
    name: c.name,
    failuresCsv: c.failures.map(f => `${f.sessionId}~${f.turn === undefined ? -1 : f.turn}~${f.code}~${f.message === undefined ? '' : f.message}~${f.at === undefined ? -1 : f.at}~${f.provider === undefined ? '' : f.provider}`).join('|'),
    sessionId: c.sessionId,
    latestTurn: c.latestTurn === undefined ? -1 : c.latestTurn,
    blockedCode: c.blocked === null ? '' : c.blocked.code,
    blockedSessionId: c.blocked === null || c.blocked.sessionId === undefined ? '' : c.blocked.sessionId,
    blockedAt: c.blocked === null || c.blocked.at === undefined ? -1 : c.blocked.at,
    hostSessionId: c.hostSessionId === undefined ? '' : c.hostSessionId,
    expected: got === undefined ? '' : `${got.code === undefined ? '' : got.code}|${got.message === undefined ? '' : got.message}|${got.provider === undefined ? '' : got.provider}|${got.status === undefined ? -1 : got.status}`,
  };
});

// ------------------------------------------------------------------ JSON
const payload = {
  rnRoot,
  generatedBy: 'tools/parity/gen-failure-copy-parity.mjs',
  textCases, blockedCases, modelFixCases, cardActionCases, blockedMsgCases, currentFailureCases,
};
writeFileEnsured(jsonOut, JSON.stringify(payload, null, 2) + '\n');

// ------------------------------------------------------------------ ETS
const q = etsString;
let ets = `// 由 \`tools/parity/gen-failure-copy-parity.mjs\` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 \`tools/parity/failure-copy-parity.json\`。

export class PickFailureTextCase {
  name: string = '';
  code: string = '';
  nameArg: string = '';
  provider: string = '';
  status: number = -1;
  canContinue: boolean = true;
  expected: string = '';
}

export class PickBlockedActionsCase {
  name: string = '';
  code: string = '';
  provider: string = '';
  expectedKey: boolean = false;
  expectedTopUp: boolean = false;
  expectedNewPart: boolean = false;
  expectedKeyLabel: string = '';
}

export class PickModelFixCase {
  name: string = '';
  code: string = '';
  expected: boolean = false;
}

export class PickCardActionsCase {
  name: string = '';
  code: string = '';
  platformOs: string = '';
  expectedModelFix: boolean = false;
  expectedResume: boolean = false;
}

export class PickBlockedMsgCase {
  name: string = '';
  blockedCode: string = '';
  blockedSessionId: string = '';
  blockedAt: number = -1;
  failuresCsv: string = '';
  expected: string = '';
}

export class PickCurrentFailureCase {
  name: string = '';
  failuresCsv: string = '';
  sessionId: string = '';
  latestTurn: number = -1;
  blockedCode: string = '';
  blockedSessionId: string = '';
  blockedAt: number = -1;
  hostSessionId: string = '';
  expected: string = '';
}

export const FAILURE_TEXT_CASES: PickFailureTextCase[] = [
`;
for (const c of textCases) {
  ets += `  { name: ${q(c.name)}, code: ${q(c.code)}, nameArg: ${q(c.nameArg)}, provider: ${q(c.provider)}, status: ${c.status}, canContinue: ${c.canContinue}, expected: ${q(c.expected)} },\n`;
}
ets += '];\n\n';

ets += 'export const FAILURE_BLOCKED_CASES: PickBlockedActionsCase[] = [\n';
for (const c of blockedCases) {
  ets += `  { name: ${q(c.name)}, code: ${q(c.code)}, provider: ${q(c.provider)}, expectedKey: ${c.expectedKey}, expectedTopUp: ${c.expectedTopUp}, expectedNewPart: ${c.expectedNewPart}, expectedKeyLabel: ${q(c.expectedKeyLabel)} },\n`;
}
ets += '];\n\n';

ets += 'export const FAILURE_MODEL_FIX_CASES: PickModelFixCase[] = [\n';
for (const c of modelFixCases) {
  ets += `  { name: ${q(c.name)}, code: ${q(c.code)}, expected: ${c.expected} },\n`;
}
ets += '];\n\n';

ets += 'export const FAILURE_CARD_ACTION_CASES: PickCardActionsCase[] = [\n';
for (const c of cardActionCases) {
  ets += `  { name: ${q(c.name)}, code: ${q(c.code)}, platformOs: ${q(c.platformOs)}, expectedModelFix: ${c.expectedModelFix}, expectedResume: ${c.expectedResume} },\n`;
}
ets += '];\n\n';

ets += 'export const FAILURE_BLOCKED_MSG_CASES: PickBlockedMsgCase[] = [\n';
for (const c of blockedMsgCases) {
  ets += `  { name: ${q(c.name)}, blockedCode: ${q(c.blockedCode)}, blockedSessionId: ${q(c.blockedSessionId)}, blockedAt: ${c.blockedAt}, failuresCsv: ${q(c.failuresCsv)}, expected: ${q(c.expected)} },\n`;
}
ets += '];\n\n';

ets += 'export const FAILURE_CURRENT_CASES: PickCurrentFailureCase[] = [\n';
for (const c of currentFailureCases) {
  ets += `  { name: ${q(c.name)}, failuresCsv: ${q(c.failuresCsv)}, sessionId: ${q(c.sessionId)}, latestTurn: ${c.latestTurn}, blockedCode: ${q(c.blockedCode)}, blockedSessionId: ${q(c.blockedSessionId)}, blockedAt: ${c.blockedAt}, hostSessionId: ${q(c.hostSessionId)}, expected: ${q(c.expected)} },\n`;
}
ets += '];\n';

writeFileEnsured(etsOut, ets);
process.stdout.write(`wrote ${jsonOut} (text${textCases.length} blocked${blockedCases.length} modelFix${modelFixCases.length} card${cardActionCases.length} msg${blockedMsgCases.length} current${currentFailureCases.length}) and ${etsOut}\n`);
