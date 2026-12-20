// T-C15 对拍期望值生成器：传输保持计数 / 幂等释放 / idle 单次触发 / 并发多持有。
//
// 直跑上游 RN v0.4.14 `mobile/src/team/transfer-hold.ts`（Node 24 原生剥类型），
// 用统一的「操作脚本」驱动：`acquire` / `release:<i>` / `hasList`，并注册 N 个监听者
// 记录 idle 触发顺序与次数。ETS 侧 `TransferHoldParity.test.ets` 用同一脚本驱动
// `data/TransferHold.ets`，逐字段比对。
//
// 产出：`tools/parity/transfer-hold-parity.json` + `entry/src/ohosTest/ets/test/TransferHoldParityData.ets`

import { DEFAULT_RN_ROOT, etsString, importUpstream, writeFileEnsured } from './lib/upstream.mjs';

const rnRoot = process.argv[2] ?? DEFAULT_RN_ROOT;
const jsonOut = process.argv[3] ?? 'tools/parity/transfer-hold-parity.json';
const etsOut = process.argv[4] ?? 'entry/src/ohosTest/ets/test/TransferHoldParityData.ets';

const mod = await importUpstream(rnRoot, 'mobile/src/team/transfer-hold.ts');
const { hasActiveTransferHolds, onTransferHoldsIdle, acquireTransferHold } = mod;

function runScenario(scenario) {
  // 注册监听者，记录 idle 触发顺序。
  const idleOrder = [];
  let idleTriggers = 0;
  const unsubs = [];
  for (let i = 0; i < scenario.listeners; i += 1) {
    const id = 'L' + i;
    unsubs.push(onTransferHoldsIdle(() => { idleOrder.push(id); }));
  }
  // 每个 idle 事件会一次性触发全部监听者；用「监听者数」把扁平顺序切成事件。
  const countTriggers = () => {
    if (scenario.listeners === 0) return 0;
    return idleOrder.length / scenario.listeners;
  };

  const handles = [];
  const hasSeq = [];
  for (const op of scenario.ops) {
    if (op === 'acquire') {
      handles.push(acquireTransferHold());
    } else if (op.startsWith('release:')) {
      const idx = Number(op.slice('release:'.length));
      if (idx >= 0 && idx < handles.length) handles[idx]();
    } else if (op === 'hasList') {
      hasSeq.push(hasActiveTransferHolds());
    }
    // 每次可能归零后刷新 idleTriggers
    idleTriggers = countTriggers();
  }
  idleTriggers = countTriggers();
  // 清理：释放所有句柄 + 退订监听者，回到 0，供下一场景使用。
  for (const h of handles) h();
  for (const u of unsubs) u();
  // 清理阶段可能又触发 idle，但已不在剧本观测范围内。
  return { hasSeq, idleOrder, idleTriggers };
}

const scenarios = [
  { name: 'singleHold', listeners: 1, ops: ['acquire', 'hasList', 'release:0', 'hasList'] },
  { name: 'idempotentRelease', listeners: 1, ops: ['acquire', 'release:0', 'release:0', 'hasList'] },
  { name: 'twoHolds', listeners: 1, ops: ['acquire', 'acquire', 'hasList', 'release:0', 'hasList', 'release:1', 'hasList'] },
  { name: 'concurrentMulti', listeners: 1, ops: ['acquire', 'acquire', 'acquire', 'release:0', 'hasList', 'release:1', 'hasList', 'release:2', 'hasList'] },
  { name: 'listenerOrder', listeners: 2, ops: ['acquire', 'release:0'] },
  { name: 'noListener', listeners: 0, ops: ['acquire', 'release:0', 'hasList'] },
];

const cases = scenarios.map(s => ({ name: s.name, listeners: s.listeners, ops: s.ops, ...runScenario(s) }));

const payload = {
  rnRoot,
  generatedBy: 'tools/parity/gen-transfer-hold-parity.mjs',
  cases,
};
writeFileEnsured(jsonOut, JSON.stringify(payload, null, 2) + '\n');

const q = etsString;
let ets = `// 由 \`tools/parity/gen-transfer-hold-parity.mjs\` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 \`tools/parity/transfer-hold-parity.json\`。

export class TransferHoldCase {
  name: string = '';
  listeners: number = 0;
  ops: string[] = [];
  hasSeq: boolean[] = [];
  idleOrder: string[] = [];
  idleTriggers: number = 0;
}

export const TRANSFER_HOLD_CASES: TransferHoldCase[] = [
`;
for (const c of cases) {
  ets += `  { name: ${q(c.name)}, listeners: ${c.listeners}, ops: [${c.ops.map(q).join(', ')}], hasSeq: [${c.hasSeq.map(b => String(b)).join(', ')}], idleOrder: [${c.idleOrder.map(q).join(', ')}], idleTriggers: ${c.idleTriggers} },\n`;
}
ets += '];\n';

writeFileEnsured(etsOut, ets);
process.stdout.write(`wrote ${jsonOut} and ${etsOut} (cases${cases.length})\n`);
