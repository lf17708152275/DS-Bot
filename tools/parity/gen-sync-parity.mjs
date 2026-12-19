// T020 / J-08 对拍期望值生成器：状态同步代际 + 写队列。
//
// 上游 `mobile/src/team/link.ts` 是 React hook，判定逻辑嵌在闭包里；这里按其
// `apply`/`ask`/`requireFull`/`rebuild`/`detach`/握手/`revision` 分支逐条写成纯函数
// （生成器读上游源码并断言关键谓词仍在，防止上游改动后静默漂移），再驱动场景脚本。
//
// 产出 `tools/parity/sync-parity.json` + `entry/src/ohosTest/ets/test/SyncGenerationParityData.ets`。
//
// 用法：node tools/parity/gen-sync-parity.mjs [RN_ROOT] [JSON_OUT] [ETS_OUT]

import { DEFAULT_RN_ROOT, etsString, readUpstream, writeFileEnsured } from './lib/upstream.mjs';

const rnRoot = process.argv[2] ?? DEFAULT_RN_ROOT;
const jsonOut = process.argv[3] ?? 'tools/parity/sync-parity.json';
const etsOut = process.argv[4] ?? 'entry/src/ohosTest/ets/test/SyncGenerationParityData.ets';

// ---- 上游守卫：这些谓词是代际语义的核心，缺一条就说明基线 drifted ----
const linkSrc = readUpstream(rnRoot, 'mobile/src/team/link.ts');
const GUARDS = [
  'asked.gen < baselineGen.current',
  'const freshFull = forceFull.current && next.unchanged !== true && asked.since === -1 && asked.gen === forceFullGen.current',
  'if (next.revision < revision.current)',
  'forceFullGen.current += 1',
  'baselineGen.current = forceFullGen.current',
  'const restarted = hostBoot.current === undefined ? bootUnknown.current : hostBoot.current !== helloResult.boot',
  'const rolledBackOrSame = typeof helloResult.revision === \'number\'',
  'if (event === \'revision\' && typeof data?.revision === \'number\' && data.revision <= revision.current) rebuild()',
  'if (hostBoot.current === undefined && revision.current >= 0) bootUnknown.current = true',
  'const prev = writeQueues.current.get(queueKey)',
];
const missing = GUARDS.filter(g => !linkSrc.includes(g));
if (missing.length > 0) {
  throw new Error(`upstream link.ts drifted; missing:\n${missing.join('\n')}`);
}

// ------------------------------------------------------------ 纯判定（镜像 link.ts）
class SyncModel {
  constructor() {
    this.revision = -1;
    this.forceFull = false;
    this.gen = 0;
    this.baselineGen = 0;
    this.hostBoot = undefined;
    this.bootUnknown = false;
  }
  apply(nextRevision, unchanged, askedGen, askedSince) {
    if (askedGen < this.baselineGen) return false;
    const freshFull = this.forceFull && unchanged !== true && askedSince === -1 && askedGen === this.gen;
    if (nextRevision < this.revision) {
      if (!freshFull) return false;
      this.gen += 1;
      this.baselineGen = this.gen;
    }
    this.revision = nextRevision;
    if (freshFull) this.forceFull = false;
    return true;
  }
  ask() {
    return { since: this.forceFull ? -1 : this.revision, gen: this.gen };
  }
  requireFull() {
    this.forceFull = true;
    this.gen += 1;
  }
  rebuild() {
    this.requireFull();
    this.baselineGen = this.gen;
  }
  handshake(boot, helloRevision, revisionBeforeHello) {
    const restarted = this.hostBoot === undefined ? this.bootUnknown : this.hostBoot !== boot;
    const rolledBackOrSame = typeof helloRevision === 'number' && revisionBeforeHello >= 0 && helloRevision <= revisionBeforeHello;
    this.hostBoot = boot;
    this.bootUnknown = false;
    if (restarted || rolledBackOrSame) {
      this.rebuild();
      return true;
    }
    return false;
  }
  detach(hadWrites) {
    if (this.hostBoot === undefined && this.revision >= 0) this.bootUnknown = true;
    if (hadWrites) this.requireFull();
  }
  onRevisionEvent(revision) {
    if (revision <= this.revision) {
      this.rebuild();
      return true;
    }
    return false;
  }
}

// ------------------------------------------------------------ 场景脚本
// 每步：op + 入参；期望记录该步之后全部状态。
const SCENARIOS = [
  {
    name: 'old-generation-answer-voided',
    steps: [
      { op: 'ask' },
      { op: 'apply', nextRevision: 5, unchanged: false, since: -1, gen: 0 },
      { op: 'rebuild' },
      { op: 'apply', nextRevision: 6, unchanged: false, since: 5, gen: 0 },
      { op: 'ask' },
      { op: 'apply', nextRevision: 6, unchanged: false, since: -1, gen: 1 },
    ],
  },
  {
    name: 'refused-write-rolls-back-at-lower-revision',
    steps: [
      { op: 'apply', nextRevision: 5, unchanged: false, since: -1, gen: 0 },
      { op: 'requireFull' },
      { op: 'apply', nextRevision: 4, unchanged: false, since: -1, gen: 1 },
      { op: 'apply', nextRevision: 3, unchanged: false, since: 4, gen: 2 },
    ],
  },
  {
    name: 'boot-change-rebuilds',
    steps: [
      { op: 'handshake', boot: 'boot-1', helloRevision: 5, revisionBeforeHello: -1 },
      { op: 'apply', nextRevision: 5, unchanged: false, since: -1, gen: 0 },
      { op: 'detach', hadWrites: false },
      { op: 'handshake', boot: 'boot-2', helloRevision: 3, revisionBeforeHello: 5 },
    ],
  },
  {
    name: 'boot-unknown-rebuilds',
    steps: [
      { op: 'apply', nextRevision: 7, unchanged: false, since: -1, gen: 0 },
      { op: 'detach', hadWrites: false },
      { op: 'handshake', boot: 'boot-2', helloRevision: 7, revisionBeforeHello: 7 },
    ],
  },
  {
    name: 'same-boot-hello-rollback',
    steps: [
      { op: 'handshake', boot: 'boot-1', helloRevision: 9, revisionBeforeHello: -1 },
      { op: 'apply', nextRevision: 9, unchanged: false, since: 9, gen: 0 },
      { op: 'handshake', boot: 'boot-1', helloRevision: 6, revisionBeforeHello: 9 },
    ],
  },
  {
    name: 'revision-event-low-rebuilds',
    steps: [
      { op: 'apply', nextRevision: 6, unchanged: false, since: -1, gen: 0 },
      { op: 'revisionEvent', revision: 7 },
      { op: 'revisionEvent', revision: 6 },
    ],
  },
  {
    name: 'forcefull-exits-only-on-full-answer',
    steps: [
      { op: 'apply', nextRevision: 5, unchanged: false, since: -1, gen: 0 },
      { op: 'requireFull' },
      { op: 'apply', nextRevision: 5, unchanged: true, since: -1, gen: 1 },
      { op: 'ask' },
      { op: 'apply', nextRevision: 5, unchanged: false, since: -1, gen: 1 },
      { op: 'ask' },
    ],
  },
  {
    name: 'drop-with-write-in-flight-requires-full',
    steps: [
      { op: 'apply', nextRevision: 5, unchanged: false, since: -1, gen: 0 },
      { op: 'detach', hadWrites: true },
      { op: 'ask' },
    ],
  },
];

function stepResult(model, step, boolResult) {
  return {
    applied: step.op === 'apply' ? boolResult === true : false,
    boolResult: boolResult === true,
    since: model.forceFull ? -1 : model.revision,
    gen: model.gen,
    revision: model.revision,
    forceFull: model.forceFull,
    baselineGen: model.baselineGen,
    hostBoot: model.hostBoot === undefined ? '' : model.hostBoot,
    bootUnknown: model.bootUnknown,
  };
}

const scenarios = SCENARIOS.map(scene => {
  const model = new SyncModel();
  const steps = [];
  for (const step of scene.steps) {
    let boolResult;
    if (step.op === 'apply') boolResult = model.apply(step.nextRevision, step.unchanged, step.gen, step.since);
    else if (step.op === 'ask') boolResult = false;
    else if (step.op === 'requireFull') { model.requireFull(); boolResult = false; }
    else if (step.op === 'rebuild') { model.rebuild(); boolResult = false; }
    else if (step.op === 'handshake') boolResult = model.handshake(step.boot, step.helloRevision, step.revisionBeforeHello);
    else if (step.op === 'detach') { model.detach(step.hadWrites); boolResult = false; }
    else if (step.op === 'revisionEvent') boolResult = model.onRevisionEvent(step.revision);
    else throw new Error(`unknown op ${step.op}`);
    steps.push({ step, expected: stepResult(model, step, boolResult) });
  }
  return { name: scene.name, steps };
});

// 写队列：同 key 串行、不同 key 并发；失败仍释放（由纯规划模拟顺序）。
function planSerialWrites(keys) {
  const roundOf = [];
  const lastRound = new Map();
  for (let i = 0; i < keys.length; i += 1) {
    const prev = lastRound.get(keys[i]);
    const round = prev === undefined ? 0 : prev + 1;
    roundOf.push(round);
    lastRound.set(keys[i], round);
  }
  const order = keys.map((_k, i) => i);
  order.sort((a, b) => (roundOf[a] !== roundOf[b] ? roundOf[a] - roundOf[b] : a - b));
  let max = 0;
  for (const round of lastRound.values()) max = Math.max(max, round + 1);
  return { startOrder: order, maxPerKey: max };
}

const serialCases = [
  { name: 'same-endpoint-serial', keysCsv: 'side-ask,side-ask,memory-view' },
  { name: 'three-same-target', keysCsv: 'update-room:r1,update-room:r1,update-room:r1' },
  { name: 'different-endpoints-parallel', keysCsv: 'a,b,c' },
  { name: 'failure-still-releases', keysCsv: 'update-room:r1,update-room:r1,mark-now' },
].map(c => {
  const plan = planSerialWrites(c.keysCsv.split(','));
  return { scene: c, startOrderCsv: plan.startOrder.join(','), maxPerKey: plan.maxPerKey };
});

// ------------------------------------------------------------ JSON
const payload = { rnRoot, generatedBy: 'tools/parity/gen-sync-parity.mjs', scenarios, serialCases };
writeFileEnsured(jsonOut, JSON.stringify(payload, null, 2) + '\n');

// ------------------------------------------------------------ ETS
const q = etsString;
let ets = `// 由 \`tools/parity/gen-sync-parity.mjs\` 从 RN v0.4.14 \`team/link.ts\` 语义机械生成。
// **不要手改**：唯一来源是 \`tools/parity/sync-parity.json\`。

export class SyncStep {
  op: string = '';
  nextRevision: number = 0;
  unchanged: boolean = false;
  since: number = 0;
  gen: number = 0;
  boot: string = '';
  helloRevision: number = 0;
  revisionBeforeHello: number = 0;
  hadWrites: boolean = false;
  revision: number = 0;
}

export class SyncStepExpected {
  applied: boolean = false;
  boolResult: boolean = false;
  since: number = -1;
  gen: number = 0;
  revision: number = -1;
  forceFull: boolean = false;
  baselineGen: number = 0;
  hostBoot: string = '';
  bootUnknown: boolean = false;
}

export class SyncScenario {
  name: string = '';
  steps: SyncStep[] = [];
  expected: SyncStepExpected[] = [];
}

export class SyncSerialCase {
  name: string = '';
  keysCsv: string = '';
  startOrderCsv: string = '';
  maxPerKey: number = 0;
}

export const SYNC_SCENARIOS: SyncScenario[] = [
`;
for (const scene of scenarios) {
  ets += `  { name: ${q(scene.name)}, steps: [\n`;
  for (const s of scene.steps) {
    const st = s.step;
    ets += `    { op: ${q(st.op)}, nextRevision: ${st.nextRevision ?? 0}, unchanged: ${st.unchanged === true}, since: ${st.since ?? 0}, gen: ${st.gen ?? 0}, boot: ${q(st.boot ?? '')}, helloRevision: ${st.helloRevision ?? 0}, revisionBeforeHello: ${st.revisionBeforeHello ?? 0}, hadWrites: ${st.hadWrites === true}, revision: ${st.revision ?? 0} },\n`;
  }
  ets += '  ], expected: [\n';
  for (const s of scene.steps) {
    const e = s.expected;
    ets += `    { applied: ${e.applied}, boolResult: ${e.boolResult}, since: ${e.since}, gen: ${e.gen}, revision: ${e.revision}, forceFull: ${e.forceFull}, baselineGen: ${e.baselineGen}, hostBoot: ${q(e.hostBoot)}, bootUnknown: ${e.bootUnknown} },\n`;
  }
  ets += '  ] },\n';
}
ets += '];\n\nexport const SYNC_SERIAL_CASES: SyncSerialCase[] = [\n';
for (const c of serialCases) {
  ets += `  { name: ${q(c.scene.name)}, keysCsv: ${q(c.scene.keysCsv)}, startOrderCsv: ${q(c.startOrderCsv)}, maxPerKey: ${c.maxPerKey} },\n`;
}
ets += '];\n';

writeFileEnsured(etsOut, ets);
process.stdout.write(`wrote ${jsonOut} (${scenarios.length} scenarios, ${serialCases.length} serial cases) and ${etsOut}\n`);
