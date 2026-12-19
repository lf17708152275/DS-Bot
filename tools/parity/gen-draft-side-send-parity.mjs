// T042 / J-07 对拍期望值生成器：侧边发送与草稿隔离（`draft-text.ts` + `side-send.ts`）。
//
// 直跑 RN v0.4.14 源码（Node 24 原生剥类型），产出：
//   - `tools/parity/draft-side-send-parity.json`
//   - `entry/src/ohosTest/ets/test/DraftSideSendParityData.ets`
//
// 草稿 store 是有全局版本计数器的有状态模块，所以这里按**同一顺序**执行全部用例，
// 把每一步的返回值记进 `stepsCsv`；ArkTS 测试以同样顺序重放同一串步骤。
// 步骤格式：`op~key~arg~arg2~expected`（`last` 的 expected 用 `!` 分隔三段）。

import { DEFAULT_RN_ROOT, etsString, importUpstream, writeFileEnsured } from './lib/upstream.mjs';

const rnRoot = process.argv[2] ?? DEFAULT_RN_ROOT;
const jsonOut = process.argv[3] ?? 'tools/parity/draft-side-send-parity.json';
const etsOut = process.argv[4] ?? 'entry/src/ohosTest/ets/test/DraftSideSendParityData.ets';

const draft = await importUpstream(rnRoot, 'mobile/src/screens/chat/draft-text.ts');
const side = await importUpstream(rnRoot, 'mobile/src/screens/chat/side-send.ts');

// ------------------------------------------------------------------ 草稿步骤重放器
const listeners = new Map();
const lastNotified = new Map();

function stepOf(op, key, arg = '', arg2 = '', expected = '') {
  return [op, key, arg, arg2, expected].join('~');
}

function listenStart(key) {
  const off = draft.subscribeDraftText(key, (snapshot, expectedText) => {
    lastNotified.set(key, `${snapshot.text}!${snapshot.version}!${expectedText === undefined ? '' : expectedText}`);
  });
  listeners.set(key, off);
}

function listenStop(key) {
  const off = listeners.get(key);
  if (off !== undefined) off();
  listeners.delete(key);
}

function boolText(value) {
  return value ? 'true' : 'false';
}

function replay(cases) {
  const out = [];
  for (const c of cases) {
    const steps = [];
    for (const s of c.steps) {
      const [op, key, arg, arg2] = s;
      if (op === 'keep') {
        steps.push(stepOf(op, key, arg, '', String(draft.keepDraftText(key, arg))));
      } else if (op === 'clear') {
        const version = arg2 === '' ? undefined : Number(arg2);
        steps.push(stepOf(op, key, arg, arg2, boolText(draft.clearDraftTextIfUnchanged(key, arg, version))));
      } else if (op === 'clearCur') {
        const version = draft.draftVersionOf(key);
        steps.push(stepOf(op, key, arg, String(version), boolText(draft.clearDraftTextIfUnchanged(key, arg, version))));
      } else if (op === 'clearStale') {
        const version = Math.max(0, draft.draftVersionOf(key) - 1);
        steps.push(stepOf(op, key, arg, String(version), boolText(draft.clearDraftTextIfUnchanged(key, arg, version))));
      } else if (op === 'text') {
        steps.push(stepOf(op, key, '', '', draft.draftTextOf(key)));
      } else if (op === 'version') {
        steps.push(stepOf(op, key, '', '', String(draft.draftVersionOf(key))));
      } else if (op === 'exists') {
        steps.push(stepOf(op, key, '', '', boolText(draft.draftEntryExists(key))));
      } else if (op === 'acquire') {
        const lock = draft.acquireSideSubmitLock(key);
        if (lock !== null) c.locks.push(lock);
        steps.push(stepOf(op, key, '', '', boolText(lock !== null)));
      } else if (op === 'release') {
        const lock = c.locks.pop();
        if (lock !== undefined) lock.release();
        steps.push(stepOf(op, key, '', '', boolText(draft.sideSubmitInFlight(key))));
      } else if (op === 'inflight') {
        steps.push(stepOf(op, key, '', '', boolText(draft.sideSubmitInFlight(key))));
      } else if (op === 'listenStart') {
        listenStart(key);
        steps.push(stepOf(op, key, '', '', 'true'));
      } else if (op === 'listenStop') {
        listenStop(key);
        steps.push(stepOf(op, key, '', '', 'true'));
      } else if (op === 'last') {
        const value = lastNotified.get(key) ?? '';
        steps.push(stepOf(op, key, '', '', value));
      } else {
        throw new Error(`unknown draft op ${op}`);
      }
    }
    out.push({ name: c.name, stepsCsv: steps.join(';'), steps: steps.length });
  }
  return out;
}

const DRAFT_CASES = [
  {
    name: 'version-increments',
    locks: [],
    steps: [
      ['keep', 'k', 'hi'], ['keep', 'k', 'hi'], ['keep', 'k', 'hey'],
      ['version', 'k'], ['text', 'k'],
    ],
  },
  {
    name: 'isolation-prune',
    locks: [],
    steps: [
      ['keep', 'a', 'A'], ['keep', 'b', 'B'], ['text', 'a'], ['text', 'b'], ['version', 'b'],
      ['keep', 'a', ''], ['exists', 'a'], ['exists', 'b'], ['text', 'a'],
    ],
  },
  {
    name: 'clear-if-unchanged',
    locks: [],
    steps: [
      ['keep', 'c', 'x'], ['clear', 'c', 'y', ''], ['clearCur', 'c', 'x'],
      ['text', 'c'], ['version', 'c'], ['clear', 'c', '', ''], ['version', 'c'],
    ],
  },
  {
    name: 'clear-version-guard',
    locks: [],
    steps: [
      ['keep', 'd', 'z'], ['clearStale', 'd', 'z'], ['text', 'd'], ['clearCur', 'd', 'z'],
    ],
  },
  {
    name: 'lock-basic',
    locks: [],
    steps: [
      ['keep', 'e', 'q'], ['acquire', 'e'], ['inflight', 'e'], ['acquire', 'e'],
      ['release', 'e'], ['inflight', 'e'], ['exists', 'e'],
    ],
  },
  {
    name: 'lock-keeps-entry',
    locks: [],
    steps: [
      ['keep', 'f', 'r'], ['acquire', 'f'], ['clearCur', 'f', 'r'],
      ['exists', 'f'], ['text', 'f'], ['release', 'f'], ['exists', 'f'],
    ],
  },
  {
    name: 'lock-stale-release',
    locks: [],
    steps: [
      ['keep', 'g', 's'], ['acquire', 'g'], ['release', 'g'], ['release', 'g'],
      ['acquire', 'g'], ['release', 'g'],
    ],
  },
  {
    name: 'listener',
    locks: [],
    steps: [
      ['listenStart', 'h'], ['keep', 'h', 'n1'], ['last', 'h'],
      ['clearCur', 'h', 'n1'], ['last', 'h'], ['listenStop', 'h'], ['keep', 'h', 'n2'], ['last', 'h'],
    ],
  },
];

const draftCases = replay(DRAFT_CASES);

// ------------------------------------------------------------------ 侧边发送
const SIDE_PLAN_CASES = [
  { name: 'plan-new', openId: null, chats: [], gone: false },
  { name: 'plan-ask', openId: 'c1', chats: [{ chatId: 'c1' }], gone: false },
  { name: 'plan-loading', openId: 'c2', chats: [{ chatId: 'c1' }], gone: false },
  { name: 'plan-gone', openId: 'c2', chats: [], gone: true },
  { name: 'plan-id-fallback', openId: 'old', chats: [{ id: 'old' }], gone: false },
  { name: 'plan-empty-chatid', openId: 'x', chats: [{ chatId: '', id: 'x' }], gone: true },
];

function chatsCsv(chats) {
  return chats.map(c => `${c.chatId === undefined ? '-' : c.chatId}~${c.id === undefined ? '-' : c.id}`).join(';');
}

const sidePlanCases = SIDE_PLAN_CASES.map(c => {
  const plan = side.sideSendPlan({ openId: c.openId, chats: c.chats, gone: c.gone });
  return {
    name: c.name,
    openId: c.openId === null ? '' : c.openId,
    chatsCsv: chatsCsv(c.chats),
    gone: c.gone,
    expectedKind: plan.kind,
    expectedChatId: plan.chatId === undefined ? '' : plan.chatId,
  };
});

const SIDE_GONE_CASES = [
  { name: 'gone-null-open', openId: null, chats: [], seen: [], botId: 'b1', fresh: 'none' },
  { name: 'gone-in-chats', openId: 'c1', chats: [{ chatId: 'c1' }], seen: [], botId: 'b1', fresh: 'none' },
  { name: 'gone-seen', openId: 'c9', chats: [], seen: ['c9'], botId: 'b1', fresh: 'none' },
  { name: 'gone-unknown', openId: 'c9', chats: [], seen: [], botId: 'b1', fresh: 'none' },
  { name: 'gone-fresh-absent', openId: 'c9', chats: [], seen: [], botId: 'b1', fresh: 'objectWithout' },
  { name: 'gone-fresh-not-object', openId: 'c9', chats: [], seen: [], botId: 'b1', fresh: 'notobject' },
  { name: 'gone-fresh-with', openId: 'c9', chats: [], seen: [], botId: 'b1', fresh: 'objectWith' },
  { name: 'gone-fresh-without', openId: 'c9', chats: [], seen: [], botId: 'b1', fresh: 'objectWithoutList' },
];

function freshFor(mode, openId) {
  if (mode === 'none') return undefined;
  if (mode === 'notobject') return 'nope';
  if (mode === 'objectWith') return { sideChats: { b1: [{ chatId: openId }] } };
  if (mode === 'objectWithoutList') return { sideChats: { b1: [] } };
  return { sideChats: { b2: [{ chatId: openId }] } };
}

const sideGoneCases = SIDE_GONE_CASES.map(c => {
  const got = side.sideChatGone({
    openId: c.openId,
    chats: c.chats,
    seen: new Set(c.seen),
    botId: c.botId,
    fresh: freshFor(c.fresh, c.openId),
  });
  return {
    name: c.name,
    openId: c.openId === null ? '' : c.openId,
    chatsCsv: chatsCsv(c.chats),
    seenCsv: c.seen.join(';'),
    botId: c.botId,
    freshMode: c.fresh,
    expected: got,
  };
});

// ------------------------------------------------------------------ JSON
const payload = {
  rnRoot,
  generatedBy: 'tools/parity/gen-draft-side-send-parity.mjs',
  draftCases,
  sidePlanCases,
  sideGoneCases,
};
writeFileEnsured(jsonOut, JSON.stringify(payload, null, 2) + '\n');

// ------------------------------------------------------------------ ETS
const q = etsString;
let ets = `// 由 \`tools/parity/gen-draft-side-send-parity.mjs\` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 \`tools/parity/draft-side-send-parity.json\`。

export class DraftStepCase {
  name: string = '';
  stepsCsv: string = '';
  steps: number = 0;
}

export class SidePlanCase {
  name: string = '';
  openId: string = '';
  chatsCsv: string = '';
  gone: boolean = false;
  expectedKind: string = '';
  expectedChatId: string = '';
}

export class SideGoneCase {
  name: string = '';
  openId: string = '';
  chatsCsv: string = '';
  seenCsv: string = '';
  botId: string = '';
  freshMode: string = '';
  expected: boolean = false;
}

export const DRAFT_STEP_CASES: DraftStepCase[] = [
`;
for (const c of draftCases) {
  ets += `  { name: ${q(c.name)}, stepsCsv: ${q(c.stepsCsv)}, steps: ${c.steps} },\n`;
}
ets += '];\n\n';

ets += 'export const SIDE_PLAN_CASES: SidePlanCase[] = [\n';
for (const c of sidePlanCases) {
  ets += `  { name: ${q(c.name)}, openId: ${q(c.openId)}, chatsCsv: ${q(c.chatsCsv)}, gone: ${c.gone}, expectedKind: ${q(c.expectedKind)}, expectedChatId: ${q(c.expectedChatId)} },\n`;
}
ets += '];\n\n';

ets += 'export const SIDE_GONE_CASES: SideGoneCase[] = [\n';
for (const c of sideGoneCases) {
  ets += `  { name: ${q(c.name)}, openId: ${q(c.openId)}, chatsCsv: ${q(c.chatsCsv)}, seenCsv: ${q(c.seenCsv)}, botId: ${q(c.botId)}, freshMode: ${q(c.freshMode)}, expected: ${c.expected} },\n`;
}
ets += '];\n';

writeFileEnsured(etsOut, ets);
process.stdout.write(`wrote ${jsonOut} (draft${draftCases.length} plan${sidePlanCases.length} gone${sideGoneCases.length}) and ${etsOut}\n`);
