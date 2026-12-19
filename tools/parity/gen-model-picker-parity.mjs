// T025 / J-04 对拍期望值生成器：模型菜单纯逻辑（`model-picker.ts`）。
//
// 直跑 RN v0.4.14 `mobile/src/team/model-picker.ts`（Node 24 原生剥类型），
// 用同一批场景驱动上游纯函数，产出：
//   - `tools/parity/model-picker-parity.json`（唯一来源，便于人查）；
//   - `entry/src/ohosTest/ets/test/ModelPickerParityData.ets`（机械生成的 ETS 数据）。
//
// 覆盖：分组（含同名供应商消歧）、搜索过滤、当前组、展开判定、档位排序/标签/停点、
// 本机 agent 归一化 / 合并 / 每 agent 模型 / 过滤。文案锁定 zh 实际渲染值（Node 直跑）。
//
// 用法：node tools/parity/gen-model-picker-parity.mjs [RN_ROOT] [JSON_OUT] [ETS_OUT]

import { DEFAULT_RN_ROOT, etsString, importUpstream, writeFileEnsured } from './lib/upstream.mjs';

const rnRoot = process.argv[2] ?? DEFAULT_RN_ROOT;
const jsonOut = process.argv[3] ?? 'tools/parity/model-picker-parity.json';
const etsOut = process.argv[4] ?? 'entry/src/ohosTest/ets/test/ModelPickerParityData.ets';

const picker = await importUpstream(rnRoot, 'mobile/src/team/model-picker.ts');

// ------------------------------------------------------------------ 中文 translate（与 App zh 口径一致）
const ZH = {
  'CLI default': 'CLI 默认',
  'Default': '默认',
};
const zhTranslate = (text, vars) => {
  const hit = ZH[text] !== undefined ? ZH[text] : text;
  return vars === undefined
    ? hit
    : hit.replace(/\{(\w+)\}/g, (_, k) => String(vars[k] ?? ''));
};

// ------------------------------------------------------------------ 模型目录（gen 与 ETS 共用同一份）
// 字段：ref/id/name/provider/providerName/efforts/defaultEffort。
// providerName 缺失用 undefined（上游 `?? ref.split('/')[0]` 回退）。
const MODELS = [
  { ref: 'deepseek-official/deepseek-chat', id: 'deepseek-chat', name: 'DeepSeek Chat', provider: 'deepseek-official', providerName: 'DeepSeek', efforts: [{ id: 'low', name: 'Low' }, { id: 'high', name: 'High' }], defaultEffort: 'high' },
  { ref: 'deepseek-official/deepseek-reasoner', id: 'deepseek-reasoner', name: 'DeepSeek Reasoner', provider: 'deepseek-official', providerName: 'DeepSeek', efforts: [], defaultEffort: '' },
  { ref: 'openai/gpt-5', id: 'gpt-5', name: 'GPT-5', provider: 'openai', providerName: 'OpenAI', efforts: [{ id: 'minimal', name: 'Minimal' }, { id: 'medium', name: 'Medium' }, { id: 'xhigh', name: 'Extra High' }], defaultEffort: '' },
  { ref: 'openai-azure/gpt-5', id: 'gpt-5', name: 'GPT-5 (Azure)', provider: 'openai-azure', providerName: 'OpenAI', efforts: [], defaultEffort: '' },
  { ref: 'local-codex-cli/default', id: 'default', name: 'CLI default', provider: 'local-codex-cli', providerName: 'Codex CLI', efforts: [], defaultEffort: '' },
  { ref: 'local-codex-cli/gpt-5-codex', id: 'gpt-5-codex', name: 'GPT-5 Codex', provider: 'local-codex-cli', providerName: 'Codex CLI', efforts: [{ id: 'high', name: 'High' }], defaultEffort: 'high' },
  { ref: 'local-claude-code@work/sonnet', id: 'sonnet', name: 'Sonnet', provider: 'local-claude-code@work', providerName: 'Claude Code (work)', efforts: [], defaultEffort: '' },
  { ref: 'local-acp-foo/default', id: 'default', name: 'CLI default', provider: 'local-acp-foo', providerName: 'Custom Foo', efforts: [], defaultEffort: '' },
  { ref: 'openrouter/llama', id: 'llama', name: 'Llama', provider: 'openrouter', providerName: undefined, efforts: [], defaultEffort: '' },
];

function upstreamModel(seed) {
  return {
    ref: seed.ref,
    id: seed.id,
    name: seed.name,
    provider: seed.provider,
    ...(seed.providerName === undefined ? {} : { providerName: seed.providerName }),
    reasoning: { efforts: seed.efforts, defaultEffort: seed.defaultEffort === '' ? undefined : seed.defaultEffort },
  };
}

function idxModels(csv) {
  if (csv === '') return [];
  return csv.split(',').map(n => upstreamModel(MODELS[Number(n)]));
}

// ------------------------------------------------------------------ 序列化（与 ETS 测试同构）
// 分组：`label|ref1,ref2;;label|ref`，空 → ''。
function groupsCsv(groups) {
  return groups.map(([label, list]) => `${label}|${list.map(m => m.ref).join(',')}`).join(';;');
}
// 档位：`id:name,...,`（id 可空，用前导 `:name`）。
function effortsCsv(efforts) {
  return efforts.map(e => `${e.id === undefined ? '' : e.id}:${e.name}`).join(',');
}
// 归一化 agent 条目：`route~name~baseRoute~profileId~signedIn`，签名用 '' / true / false。
function agentEntryCsv(e) {
  const signed = e.signedIn === undefined || e.signedIn === null ? '' : String(e.signedIn);
  return `${e.route}~${e.name}~${e.baseRoute === undefined ? '' : e.baseRoute}~${e.profileId === undefined ? '' : e.profileId}~${signed}`;
}

// ------------------------------------------------------------------ 场景
const GROUP_CASES = [
  { name: 'all-models', modelIdxsCsv: '0,1,2,3' },
  { name: 'duplicate-provider-name', modelIdxsCsv: '2,3' },
  { name: 'provider-name-missing-fallback', modelIdxsCsv: '2,8' },
  { name: 'local-only', modelIdxsCsv: '4,5,6,7' },
  { name: 'single', modelIdxsCsv: '0' },
  { name: 'empty', modelIdxsCsv: '' },
];

const FILTER_CASES = [
  { name: 'query-deepseek', modelIdxsCsv: '0,1,2,4,5', query: 'deepseek' },
  { name: 'query-two-tokens-and', modelIdxsCsv: '0,1,2,3', query: 'openai azure' },
  { name: 'query-ref-prefix', modelIdxsCsv: '4,5,6', query: 'claude' },
  { name: 'query-name-cn', modelIdxsCsv: '4,5', query: 'CLI 默认' },
  { name: 'no-match', modelIdxsCsv: '0,2', query: 'zzz' },
  { name: 'empty-query-passthrough', modelIdxsCsv: '0,1', query: '   ' },
];

const CURRENT_GROUP_CASES = [
  { name: 'inside-openai', modelIdxsCsv: '0,1,2,3', current: 'openai/gpt-5', expected: 'openai' },
  { name: 'inside-azure', modelIdxsCsv: '0,1,2,3', current: 'openai-azure/gpt-5', expected: 'openai-azure' },
  { name: 'not-present', modelIdxsCsv: '0,1', current: 'openai/gpt-5', expected: '' },
  { name: 'empty-current', modelIdxsCsv: '0,1', current: '', expected: '' },
  { name: 'local-profile', modelIdxsCsv: '4,5,6,7', current: 'local-claude-code@work/sonnet', expected: 'local-claude-code@work' },
];

const GROUP_OPEN_CASES = [
  { name: 'filtering-always-open', id: 'openai', index: 2, currentId: 'deepseek-official', filtering: true, manualCsv: '' },
  { name: 'manual-true', id: 'openai', index: 2, currentId: 'deepseek-official', filtering: false, manualCsv: 'openai' },
  { name: 'manual-false-wins', id: 'openai', index: 0, currentId: 'openai', filtering: false, manualCsv: 'openai,deepseek-official' },
  { name: 'current-group', id: 'openai', index: 1, currentId: 'openai', filtering: false, manualCsv: '' },
  { name: 'no-current-first-open', id: 'openai', index: 0, currentId: '', filtering: false, manualCsv: '' },
  { name: 'no-current-other-closed', id: 'openai', index: 1, currentId: '', filtering: false, manualCsv: '' },
];

const EFFORT_ORDER_CASES = [
  { name: 'already-ordered', efforts: [{ id: 'low', name: 'Low' }, { id: 'medium', name: 'Medium' }, { id: 'high', name: 'High' }] },
  { name: 'ranks-sort', efforts: [{ id: 'high', name: 'High' }, { id: 'off', name: 'Off' }, { id: 'xhigh', name: 'Extra' }, { id: 'low', name: 'Low' }] },
  { name: 'unknown-keep-tail', efforts: [{ id: 'high', name: 'High' }, { id: 'custom', name: 'Custom' }, { id: 'low', name: 'Low' }, { id: 'weird', name: 'Weird' }] },
  { name: 'no-ranks-passthrough', efforts: [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }] },
  { name: 'single', efforts: [{ id: 'high', name: 'High' }] },
  { name: 'empty', efforts: [] },
];

const EFFORT_LABEL_CASES = [
  { name: 'picked-effort', efforts: [{ id: 'low', name: 'Low' }, { id: 'high', name: 'High' }], defaultEffort: 'high', effort: 'low' },
  { name: 'falls-to-default', efforts: [{ id: 'low', name: 'Low' }, { id: 'high', name: 'High' }], defaultEffort: 'high', effort: 'unknown' },
  { name: 'no-default-sentinel', efforts: [{ id: 'low', name: 'Low' }, { id: 'high', name: 'High' }], defaultEffort: '', effort: '' },
  { name: 'empty-efforts', efforts: [], defaultEffort: 'high', effort: 'low' },
];

const EFFORT_STOPS_CASES = [
  { name: 'default-is-level', efforts: [{ id: 'low', name: 'Low' }, { id: 'high', name: 'High' }], defaultEffort: 'high' },
  { name: 'default-sentinel-first', efforts: [{ id: 'low', name: 'Low' }, { id: 'high', name: 'High' }], defaultEffort: '' },
  { name: 'unordered-levels', efforts: [{ id: 'high', name: 'High' }, { id: 'low', name: 'Low' }], defaultEffort: 'high' },
  { name: 'empty', efforts: [], defaultEffort: '' },
];

// ------------------------------------------------------------------ 本机 agent
const AGENT_VIEWS = [
  {
    name: 'mixed',
    detected: [{ route: 'local-codex-cli', name: 'Codex CLI', version: '1.2.3', signIn: 'oauth', signedIn: true }],
    profiles: [
      { id: 'work', route: 'local-claude-code@work', baseRoute: 'local-claude-code', name: 'Claude Code', displayName: 'Claude Code (work)', signedIn: false, available: true },
      { id: 'off', route: 'local-claude-code@off', baseRoute: 'local-claude-code', name: 'Claude Code', displayName: 'Claude (off)', available: false },
    ],
    custom: [
      { route: 'local-acp-foo', name: 'Foo', command: 'foo', available: true },
      { route: 'local-acp-bar', name: 'Bar', command: 'bar', available: false },
    ],
  },
  {
    name: 'detected-only',
    detected: [
      { route: 'local-codex-cli', name: 'Codex CLI', signedIn: null },
      { route: 'local-gemini-cli', name: 'Gemini', signedIn: undefined },
    ],
    profiles: [],
    custom: [],
  },
  { name: 'empty', detected: [], profiles: [], custom: [] },
];

const MERGE_CASES = [
  { name: 'dedupe-and-fallback', agents: [{ route: 'local-codex-cli', name: 'Codex CLI' }, { route: 'local-codex-cli', name: 'dup' }], rosterIdxsCsv: '4,5,6', currentEngine: '' },
  { name: 'current-engine-appended', agents: [], rosterIdxsCsv: '0,2', currentEngine: 'local-acp-zzz' },
  { name: 'local-roster-becomes-agent', agents: [], rosterIdxsCsv: '4,5', currentEngine: '' },
  { name: 'non-local-ignored', agents: [], rosterIdxsCsv: '0,1,2', currentEngine: 'dsh' },
];

const LOCAL_MODELS_CASES = [
  { name: 'route-models', rosterIdxsCsv: '4,5,6', agentRoute: 'local-codex-cli', agentName: 'Codex CLI' },
  { name: 'route-missing-default', rosterIdxsCsv: '4,5,6', agentRoute: 'local-acp-foo', agentName: 'Foo' },
  { name: 'no-roster', rosterIdxsCsv: '', agentRoute: 'local-codex-cli', agentName: 'Codex CLI' },
];

const FILTER_AGENT_CASES = [
  { name: 'agent-name-match', agents: [{ route: 'local-codex-cli', name: 'Codex CLI' }, { route: 'local-acp-foo', name: 'Foo' }], rosterIdxsCsv: '4,5,7', query: 'codex' },
  { name: 'model-name-match', agents: [{ route: 'local-codex-cli', name: 'Codex CLI' }], rosterIdxsCsv: '4,5', query: 'gpt-5-codex' },
  { name: 'route-match', agents: [{ route: 'local-acp-foo', name: 'Foo' }], rosterIdxsCsv: '7', query: 'acp' },
  { name: 'no-match', agents: [{ route: 'local-codex-cli', name: 'Codex CLI' }], rosterIdxsCsv: '4,5', query: 'zzz' },
];

// ------------------------------------------------------------------ 驱动上游
function upstreamAgent(seed) {
  return { route: seed.route, name: seed.name, signedIn: seed.signedIn === undefined ? null : seed.signedIn };
}

const groupCases = GROUP_CASES.map(c => {
  const groups = picker.groupModels(idxModels(c.modelIdxsCsv));
  return { name: c.name, modelIdxsCsv: c.modelIdxsCsv, expectedCsv: groupsCsv(groups) };
});

const filterCases = FILTER_CASES.map(c => {
  const groups = picker.filterModelGroups(idxModels(c.modelIdxsCsv), c.query, zhTranslate);
  return { name: c.name, modelIdxsCsv: c.modelIdxsCsv, query: c.query, expectedCsv: groupsCsv(groups) };
});

const currentGroupCases = CURRENT_GROUP_CASES.map(c => {
  const groups = picker.groupModels(idxModels(c.modelIdxsCsv));
  const got = picker.currentGroupId(groups, c.current === '' ? undefined : c.current);
  return { name: c.name, modelIdxsCsv: c.modelIdxsCsv, current: c.current, expected: got === undefined ? '' : got };
});

const groupOpenCases = GROUP_OPEN_CASES.map(c => {
  const manual = {};
  if (c.manualCsv !== '') {
    for (const id of c.manualCsv.split(',')) manual[id] = true;
  }
  const got = picker.groupOpen({ id: c.id, index: c.index, currentId: c.currentId === '' ? undefined : c.currentId, filtering: c.filtering, manual });
  return { name: c.name, id: c.id, index: c.index, currentId: c.currentId, filtering: c.filtering, manualCsv: c.manualCsv, expected: got };
});

const effortOrderCases = EFFORT_ORDER_CASES.map(c => ({
  name: c.name,
  effortsCsv: effortsCsv(c.efforts),
  expectedIdsCsv: picker.orderedEfforts(c.efforts).map(e => e.id).join(','),
}));

const effortLabelCases = EFFORT_LABEL_CASES.map(c => ({
  name: c.name,
  effortsCsv: effortsCsv(c.efforts),
  defaultEffort: c.defaultEffort,
  effort: c.effort,
  expected: picker.effortLabel({ efforts: c.efforts, defaultEffort: c.defaultEffort === '' ? undefined : c.defaultEffort }, c.effort === '' ? undefined : c.effort, zhTranslate),
}));

const effortStopsCases = EFFORT_STOPS_CASES.map(c => {
  const stops = picker.effortStops({ efforts: c.efforts, defaultEffort: c.defaultEffort === '' ? undefined : c.defaultEffort }, zhTranslate);
  return {
    name: c.name,
    effortsCsv: effortsCsv(c.efforts),
    defaultEffort: c.defaultEffort,
    expectedCsv: stops.map(s => `${s.effort === undefined ? '' : s.effort}~${s.label}`).join(','),
  };
});

const agentViewCases = AGENT_VIEWS.map(v => {
  const view = {
    detected: v.detected,
    profiles: v.profiles,
    custom: v.custom,
  };
  const entries = picker.normalizeLocalAgents(view);
  return {
    name: v.name,
    detected: v.detected,
    profiles: v.profiles,
    custom: v.custom,
    expectedCsv: entries.map(agentEntryCsv).join(';'),
  };
});

const mergeCases = MERGE_CASES.map(c => {
  const agents = c.agents.map(a => ({ route: a.route, name: a.name, signedIn: null }));
  const merged = picker.mergeLocalAgents(agents, idxModels(c.rosterIdxsCsv), c.currentEngine === '' ? undefined : c.currentEngine);
  return {
    name: c.name,
    agents: c.agents,
    rosterIdxsCsv: c.rosterIdxsCsv,
    currentEngine: c.currentEngine,
    expectedRoutesCsv: merged.map(a => a.route).join(','),
    expectedNamesCsv: merged.map(a => a.name).join(','),
  };
});

const localModelsCases = LOCAL_MODELS_CASES.map(c => {
  const models = picker.localAgentModelsFor(idxModels(c.rosterIdxsCsv), { route: c.agentRoute, name: c.agentName });
  return {
    name: c.name,
    rosterIdxsCsv: c.rosterIdxsCsv,
    agentRoute: c.agentRoute,
    agentName: c.agentName,
    expectedRefsCsv: models.map(m => m.ref).join(','),
    expectedNamesCsv: models.map(m => m.name).join(','),
  };
});

const filterAgentCases = FILTER_AGENT_CASES.map(c => {
  const agents = c.agents.map(a => ({ route: a.route, name: a.name, signedIn: null }));
  const result = picker.filterLocalAgents(agents, idxModels(c.rosterIdxsCsv), c.query, zhTranslate);
  return {
    name: c.name,
    agents: c.agents,
    rosterIdxsCsv: c.rosterIdxsCsv,
    query: c.query,
    expectedCsv: result.map(r => `${r.agent.route}~${r.models.map(m => m.ref).join(',')}`).join(';'),
  };
});

// ------------------------------------------------------------------ JSON
const payload = {
  rnRoot,
  generatedBy: 'tools/parity/gen-model-picker-parity.mjs',
  zh: ZH,
  models: MODELS,
  groupCases, filterCases, currentGroupCases, groupOpenCases,
  effortOrderCases, effortLabelCases, effortStopsCases,
  agentViewCases, mergeCases, localModelsCases, filterAgentCases,
};
writeFileEnsured(jsonOut, JSON.stringify(payload, null, 2) + '\n');

// ------------------------------------------------------------------ ETS
const q = etsString;
let ets = `// 由 \`tools/parity/gen-model-picker-parity.mjs\` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 \`tools/parity/model-picker-parity.json\`。

export class PickEffortSeed {
  id: string = '';
  name: string = '';
}

export class PickModelSeed {
  ref: string = '';
  id: string = '';
  name: string = '';
  provider: string = '';
  providerName: string = '';
  efforts: PickEffortSeed[] = [];
  defaultEffort: string = '';
}

export class PickGroupCase {
  name: string = '';
  modelIdxsCsv: string = '';
  expectedCsv: string = '';
}

export class PickFilterCase {
  name: string = '';
  modelIdxsCsv: string = '';
  query: string = '';
  expectedCsv: string = '';
}

export class PickCurrentGroupCase {
  name: string = '';
  modelIdxsCsv: string = '';
  current: string = '';
  expected: string = '';
}

export class PickGroupOpenCase {
  name: string = '';
  id: string = '';
  index: number = 0;
  currentId: string = '';
  filtering: boolean = false;
  manualCsv: string = '';
  expected: boolean = false;
}

export class PickEffortOrderCase {
  name: string = '';
  effortsCsv: string = '';
  expectedIdsCsv: string = '';
}

export class PickEffortLabelCase {
  name: string = '';
  effortsCsv: string = '';
  defaultEffort: string = '';
  effort: string = '';
  expected: string = '';
}

export class PickEffortStopsCase {
  name: string = '';
  effortsCsv: string = '';
  defaultEffort: string = '';
  expectedCsv: string = '';
}

export class PickAgentDetectedSeed {
  route: string = '';
  name: string = '';
  version: string = '';
  signIn: string = '';
  signedInCsv: string = '';
}

export class PickAgentProfileSeed {
  id: string = '';
  route: string = '';
  baseRoute: string = '';
  name: string = '';
  displayName: string = '';
  version: string = '';
  signIn: string = '';
  signedInCsv: string = '';
  availableCsv: string = '';
}

export class PickAgentCustomSeed {
  route: string = '';
  name: string = '';
  command: string = '';
  argsCsv: string = '';
  availableCsv: string = '';
}

export class PickAgentViewCase {
  name: string = '';
  detected: PickAgentDetectedSeed[] = [];
  profiles: PickAgentProfileSeed[] = [];
  custom: PickAgentCustomSeed[] = [];
  expectedCsv: string = '';
}

export class PickAgentSeed {
  route: string = '';
  name: string = '';
  signedInCsv: string = '';
}

export class PickMergeCase {
  name: string = '';
  agents: PickAgentSeed[] = [];
  rosterIdxsCsv: string = '';
  currentEngine: string = '';
  expectedRoutesCsv: string = '';
  expectedNamesCsv: string = '';
}

export class PickLocalModelsCase {
  name: string = '';
  rosterIdxsCsv: string = '';
  agentRoute: string = '';
  agentName: string = '';
  expectedRefsCsv: string = '';
  expectedNamesCsv: string = '';
}

export class PickFilterAgentCase {
  name: string = '';
  agents: PickAgentSeed[] = [];
  rosterIdxsCsv: string = '';
  query: string = '';
  expectedCsv: string = '';
}

export const PICK_MODELS: PickModelSeed[] = [
`;

for (const m of MODELS) {
  const efforts = m.efforts.map(e => `{ id: ${q(e.id)}, name: ${q(e.name)} }`).join(', ');
  ets += `  { ref: ${q(m.ref)}, id: ${q(m.id)}, name: ${q(m.name)}, provider: ${q(m.provider)}, providerName: ${q(m.providerName === undefined ? '' : m.providerName)}, efforts: [${efforts}], defaultEffort: ${q(m.defaultEffort)} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_GROUP_CASES: PickGroupCase[] = [\n';
for (const c of groupCases) {
  ets += `  { name: ${q(c.name)}, modelIdxsCsv: ${q(c.modelIdxsCsv)}, expectedCsv: ${q(c.expectedCsv)} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_FILTER_CASES: PickFilterCase[] = [\n';
for (const c of filterCases) {
  ets += `  { name: ${q(c.name)}, modelIdxsCsv: ${q(c.modelIdxsCsv)}, query: ${q(c.query)}, expectedCsv: ${q(c.expectedCsv)} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_CURRENT_GROUP_CASES: PickCurrentGroupCase[] = [\n';
for (const c of currentGroupCases) {
  ets += `  { name: ${q(c.name)}, modelIdxsCsv: ${q(c.modelIdxsCsv)}, current: ${q(c.current)}, expected: ${q(c.expected)} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_GROUP_OPEN_CASES: PickGroupOpenCase[] = [\n';
for (const c of groupOpenCases) {
  ets += `  { name: ${q(c.name)}, id: ${q(c.id)}, index: ${c.index}, currentId: ${q(c.currentId)}, filtering: ${c.filtering}, manualCsv: ${q(c.manualCsv)}, expected: ${c.expected} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_EFFORT_ORDER_CASES: PickEffortOrderCase[] = [\n';
for (const c of effortOrderCases) {
  ets += `  { name: ${q(c.name)}, effortsCsv: ${q(c.effortsCsv)}, expectedIdsCsv: ${q(c.expectedIdsCsv)} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_EFFORT_LABEL_CASES: PickEffortLabelCase[] = [\n';
for (const c of effortLabelCases) {
  ets += `  { name: ${q(c.name)}, effortsCsv: ${q(c.effortsCsv)}, defaultEffort: ${q(c.defaultEffort)}, effort: ${q(c.effort)}, expected: ${q(c.expected === undefined ? '' : c.expected)} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_EFFORT_STOPS_CASES: PickEffortStopsCase[] = [\n';
for (const c of effortStopsCases) {
  ets += `  { name: ${q(c.name)}, effortsCsv: ${q(c.effortsCsv)}, defaultEffort: ${q(c.defaultEffort)}, expectedCsv: ${q(c.expectedCsv)} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_AGENT_VIEW_CASES: PickAgentViewCase[] = [\n';
for (const c of agentViewCases) {
  const det = c.detected.map(d => `{ route: ${q(d.route)}, name: ${q(d.name)}, version: ${q(d.version ?? '')}, signIn: ${q(d.signIn ?? '')}, signedInCsv: ${q(d.signedIn === true ? 'true' : d.signedIn === false ? 'false' : '')} }`).join(', ');
  const prof = c.profiles.map(p => `{ id: ${q(p.id)}, route: ${q(p.route)}, baseRoute: ${q(p.baseRoute ?? '')}, name: ${q(p.name)}, displayName: ${q(p.displayName ?? '')}, version: ${q(p.version ?? '')}, signIn: ${q(p.signIn ?? '')}, signedInCsv: ${q(p.signedIn === true ? 'true' : p.signedIn === false ? 'false' : '')}, availableCsv: ${q(p.available === true ? 'true' : p.available === false ? 'false' : '')} }`).join(', ');
  const cus = c.custom.map(x => `{ route: ${q(x.route)}, name: ${q(x.name)}, command: ${q(x.command ?? '')}, argsCsv: ${q((x.args ?? []).join(','))}, availableCsv: ${q(x.available === true ? 'true' : x.available === false ? 'false' : '')} }`).join(', ');
  ets += `  { name: ${q(c.name)}, detected: [${det}], profiles: [${prof}], custom: [${cus}], expectedCsv: ${q(c.expectedCsv)} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_MERGE_CASES: PickMergeCase[] = [\n';
for (const c of mergeCases) {
  const agents = c.agents.map(a => `{ route: ${q(a.route)}, name: ${q(a.name)}, signedInCsv: '' }`).join(', ');
  ets += `  { name: ${q(c.name)}, agents: [${agents}], rosterIdxsCsv: ${q(c.rosterIdxsCsv)}, currentEngine: ${q(c.currentEngine)}, expectedRoutesCsv: ${q(c.expectedRoutesCsv)}, expectedNamesCsv: ${q(c.expectedNamesCsv)} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_LOCAL_MODELS_CASES: PickLocalModelsCase[] = [\n';
for (const c of localModelsCases) {
  ets += `  { name: ${q(c.name)}, rosterIdxsCsv: ${q(c.rosterIdxsCsv)}, agentRoute: ${q(c.agentRoute)}, agentName: ${q(c.agentName)}, expectedRefsCsv: ${q(c.expectedRefsCsv)}, expectedNamesCsv: ${q(c.expectedNamesCsv)} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_FILTER_AGENT_CASES: PickFilterAgentCase[] = [\n';
for (const c of filterAgentCases) {
  const agents = c.agents.map(a => `{ route: ${q(a.route)}, name: ${q(a.name)}, signedInCsv: '' }`).join(', ');
  ets += `  { name: ${q(c.name)}, agents: [${agents}], rosterIdxsCsv: ${q(c.rosterIdxsCsv)}, query: ${q(c.query)}, expectedCsv: ${q(c.expectedCsv)} },\n`;
}
ets += '];\n';

writeFileEnsured(etsOut, ets);
process.stdout.write(`wrote ${jsonOut} (g${groupCases.length} f${filterCases.length} cg${currentGroupCases.length} go${groupOpenCases.length} eo${effortOrderCases.length} el${effortLabelCases.length} es${effortStopsCases.length} av${agentViewCases.length} m${mergeCases.length} lm${localModelsCases.length} fa${filterAgentCases.length}) and ${etsOut}\n`);
