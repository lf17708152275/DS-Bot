// 对拍期望值生成器：流式累积 store（B-20，D-117）。
//
// 直跑上游 RN `mobile/src/screens/chat/streaming-store.ts` 的 `createStreamingStore`：
// 按脚本顺序喂事件，每一步之后记录 `getSnapshot()` / `getActive()`，以及文本通道、
// 活动通道各自被通知的累计次数。
//
// 关键语义（鸿蒙侧曾在这里出 bug）：流 `end` 会把文本清空，但**只通知活动通道**，
// 文本通道不响 —— 订阅方必须在活动通道回调里同步文本快照，否则流式气泡残留
// 与落盘行叠成两份（D-117）。
//
// 产出：`tools/parity/streaming-parity.json` + `entry/src/ohosTest/ets/test/StreamingParityData.ets`

import { DEFAULT_RN_ROOT, etsString, importUpstream, writeFileEnsured } from './lib/upstream.mjs';

const rnRoot = process.argv[2] ?? DEFAULT_RN_ROOT;
const jsonOut = process.argv[3] ?? 'tools/parity/streaming-parity.json';
const etsOut = process.argv[4] ?? 'entry/src/ohosTest/ets/test/StreamingParityData.ets';

const { createStreamingStore } = await importUpstream(rnRoot, 'mobile/src/screens/chat/streaming-store.ts');

const S = 's-1';
const ev = (event, attemptId = '', phase = '', text = '', sessionId = S) => ({ event, sessionId, attemptId, phase, text });

const specs = [
  { name: 'plainTurn', steps: [ev('stream', 'a1', 'start'), ev('stream', 'a1', '', 'Hel'), ev('stream', 'a1', '', 'lo'), ev('stream', 'a1', 'end')] },
  { name: 'twoAttemptsJoin', steps: [ev('stream', 'a1', 'start'), ev('stream', 'a2', 'start'), ev('stream', 'a1', '', 'A'), ev('stream', 'a2', '', 'B'), ev('stream', 'a1', 'end'), ev('stream', 'a2', 'end')] },
  { name: 'helloResetsPartial', steps: [ev('stream', 'a1', 'start'), ev('stream', 'a1', '', 'x'), ev('hello')] },
  { name: 'emptyStartEndNotifiesNobody', steps: [ev('stream', 'a1', 'start'), ev('stream', 'a1', 'end')] },
  { name: 'wrongSessionIgnored', steps: [ev('stream', 'a1', 'start', '', 's-other'), ev('stream', 'a1', '', 'nope', 's-other')] },
  { name: 'missingAttemptIgnored', steps: { steps: [ev('stream', '', '', 'nope')] }.steps },
  { name: 'unknownPhaseIgnored', steps: [ev('stream', 'a1', 'start'), ev('stream', 'a1', 'weird'), { event: 'revision' }] },
  { name: 'clearWhileActive', steps: [ev('stream', 'a1', 'start'), ev('stream', 'a1', '', 'abc'), { event: 'clear' }] },
  { name: 'endThenNewAttemptSameSession', steps: [ev('stream', 'a1', 'start'), ev('stream', 'a1', '', 'one'), ev('stream', 'a1', 'end'), ev('stream', 'a2', 'start'), ev('stream', 'a2', '', 'two')] },
];

const cases = specs.map(spec => {
  // 统一归一成五个字符串字段（缺省 '' 代 RN 的 undefined），避免数据文件出现 undefined。
  const steps = spec.steps.map(s => ({
    event: s.event ?? '',
    sessionId: s.sessionId ?? '',
    attemptId: s.attemptId ?? '',
    phase: s.phase ?? '',
    text: s.text ?? '',
  }));
  const store = createStreamingStore(S);
  let textCalls = 0;
  let activeCalls = 0;
  store.subscribeText(() => { textCalls += 1; });
  store.subscribeActive(() => { activeCalls += 1; });
  const expectedText = [];
  const expectedActive = [];
  const expectedTextCalls = [];
  const expectedActiveCalls = [];
  for (const step of steps) {
    if (step.event === 'clear') {
      store.clear();
    } else {
      store.feed(step.event, step.event === 'stream' ? { sessionId: step.sessionId === '' ? undefined : step.sessionId, attemptId: step.attemptId === '' ? undefined : step.attemptId, phase: step.phase === '' ? undefined : step.phase, text: step.text === '' ? undefined : step.text } : undefined);
    }
    expectedText.push(store.getSnapshot());
    expectedActive.push(store.getActive());
    expectedTextCalls.push(textCalls);
    expectedActiveCalls.push(activeCalls);
  }
  return {
    name: spec.name,
    steps,
    expectedText, expectedActive, expectedTextCalls, expectedActiveCalls,
  };
});

const payload = { rnRoot, generatedBy: 'tools/parity/gen-streaming-parity.mjs', sessionId: S, cases };
writeFileEnsured(jsonOut, JSON.stringify(payload, null, 2) + '\n');

const q = etsString;
let ets = `// 由 \`tools/parity/gen-streaming-parity.mjs\` 从 RN v0.4.15 \`mobile/src/screens/chat/streaming-store.ts\` 机械生成。
// **不要手改**：唯一来源是 \`tools/parity/streaming-parity.json\`。
//
// 约定：\`attemptId\` / \`phase\` / \`text\` / \`sessionId\` 的空串代表 RN 的 \`undefined\`；
// \`event === 'clear'\` 表示调用 \`store.clear()\`，其余按 \`feed(event, frame)\` 喂。

export class StreamingStep {
  event: string = '';
  sessionId: string = '';
  attemptId: string = '';
  phase: string = '';
  text: string = '';
}

export class StreamingCase {
  name: string = '';
  steps: StreamingStep[] = [];
  expectedText: string[] = [];
  expectedActive: boolean[] = [];
  expectedTextCalls: number[] = [];
  expectedActiveCalls: number[] = [];
}

export const STREAMING_SESSION_ID: string = ${q(S)};

export const STREAMING_CASES: StreamingCase[] = [
`;
for (const c of cases) {
  const steps = c.steps.map(s => `{ event: ${q(s.event)}, sessionId: ${q(s.sessionId)}, attemptId: ${q(s.attemptId)}, phase: ${q(s.phase)}, text: ${q(s.text)} }`).join(', ');
  ets += `  { name: ${q(c.name)}, steps: [${steps}], expectedText: [${c.expectedText.map(q).join(', ')}], expectedActive: [${c.expectedActive.join(', ')}], expectedTextCalls: [${c.expectedTextCalls.join(', ')}], expectedActiveCalls: [${c.expectedActiveCalls.join(', ')}] },\n`;
}
ets += '];\n';
writeFileEnsured(etsOut, ets);
process.stdout.write(`wrote ${jsonOut} and ${etsOut} (cases ${cases.length})\n`);
