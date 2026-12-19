// 模型菜单纯逻辑（1:1 移植 RN v0.4.14 `mobile/src/team/model-picker.ts`）。
//
// 只做分组 / 过滤 / 当前组 / 展开判定 / 档位排序与标签 / 本机 agent 归一化与合并，
// 不做网络与 UI。文案取上游 `t()` 在 zh 下的实际渲染值（D-076 口径：无 i18n 模块，
// 'CLI default' → 'CLI 默认'，'Default' → '默认'）。

import { LocalAgentsView } from './Models';

/** 思考档位（`reasoning.efforts[]`）。 */
export class ReasonItem {
  id: string = '';
  name: string = '';
}

/** 模型的思考档位组（`reasoning`）。 */
export class Reasoning {
  efforts: ReasonItem[] = [];
  /** 模型点名的默认档；空串 = 没点名。 */
  defaultEffort: string = '';
}

/**
 * 模型条目（`ModelItem = TeamState.models[number] & {id,provider,providerName,needsKey,reasoning}`）。
 * `providerName`/`provider` 空串 = 上游缺失（`?? ref.split('/')[0]` 回退）。
 */
export class ModelItem {
  ref: string = '';
  id: string = '';
  name: string = '';
  provider: string = '';
  providerName: string = '';
  needsKey: boolean = false;
  efforts: ReasonItem[] = [];
  defaultEffort: string = '';
}

/** 一个供应商分组。`id` 是分组键（provider），`label` 是展示名（可能带消歧后缀）。 */
export class ModelGroup {
  id: string = '';
  label: string = '';
  models: ModelItem[] = [];
}

/** 本机 CLI agent 条目（上游 `LocalAgentEntry`）。 */
export class LocalAgentEntry {
  route: string = '';
  name: string = '';
  baseRoute: string = '';
  profileId: string = '';
  version: string = '';
  command: string = '';
  args: string[] = [];
  signIn: string = '';
  /** `undefined` = 主机没给（不要当成未登录 → 用 hasSignedIn 判）。 */
  signedIn?: boolean;
  hasSignedIn: boolean = false;
}

/** 每个本机 agent 的模型分组（`filterLocalAgents` 的一行）。 */
export class LocalAgentGroup {
  agent: LocalAgentEntry = new LocalAgentEntry();
  models: ModelItem[] = [];
}

/** `groupOpen` 的入参（上游内联对象收成具名类）。 */
export class GroupOpenInput {
  id: string = '';
  index: number = 0;
  /** undefined = 当前没有组；空串视同 undefined。 */
  currentId?: string;
  filtering: boolean = false;
  manual: Record<string, boolean> = {};
}

// ---------------------------------------------------------------- 本机 agent 路由判定

// 与 `ds-bot/src/shared/agent-routes.js:AGENT_BADGES` 的键一致。
const LOCAL_CLIS: Set<string> = new Set<string>([
  'devin-cli', 'claude-code', 'codex-cli', 'cursor-cli', 'copilot-cli', 'gemini-cli',
  'antigravity', 'opencode', 'cline', 'kilo', 'goose', 'grok-cli', 'kimi-cli',
  'qwen-code', 'codebuddy', 'qoder', 'minimax-code', 'glm-cli', 'kiro-cli',
  'factory-droid', 'auggie', 'mistral-vibe', 'junie', 'iflow'
]);

/** `routeOf(ref)`：`ref` 的供应商段（第一个 `/` 之前）。 */
export function routeOf(ref: string): string {
  const slash = ref.indexOf('/');
  return slash >= 0 ? ref.substring(0, slash) : ref;
}

/** `isLocalRoute(ref)`：provider 段是否是本机 CLI agent 路由（含 profile 与 acp 自定义）。 */
export function isLocalRoute(ref: string): boolean {
  const provider = routeOf(ref);
  if (!provider.startsWith('local-')) {
    return false;
  }
  if (provider.startsWith('local-acp-')) {
    return true;
  }
  let base = provider;
  const at = provider.indexOf('@');
  if (at > 0) {
    base = provider.substring(0, at);
  }
  const cli = base.substring('local-'.length);
  return LOCAL_CLIS.has(cli);
}

function refPrefix(ref: string): string {
  return routeOf(ref);
}

function modelOf(seed: ModelItem): ModelItem {
  return seed;
}

// ---------------------------------------------------------------- 分组 / 过滤

/** 模型分组（上游 `groupModels`）：按 provider 聚合，同名供应商用 `(provider)` 消歧。 */
export function groupModels(models: ModelItem[]): ModelGroup[] {
  const order: string[] = [];
  const byProvider: Map<string, ModelItem[]> = new Map<string, ModelItem[]>();
  for (let i = 0; i < models.length; i += 1) {
    const model = models[i];
    const provider = model.provider.length > 0 ? model.provider
      : (model.providerName.length > 0 ? model.providerName : refPrefix(model.ref));
    const list = byProvider.get(provider);
    if (list === undefined) {
      byProvider.set(provider, [model]);
      order.push(provider);
    } else {
      list.push(model);
    }
  }
  // names：以「展示名键」计数（providerName 或 ref 前缀），同名者加消歧后缀。
  const names: Map<string, number> = new Map<string, number>();
  for (let i = 0; i < order.length; i += 1) {
    const list = byProvider.get(order[i]);
    if (list === undefined || list.length === 0) {
      continue;
    }
    const baseName = list[0].providerName.length > 0 ? list[0].providerName : refPrefix(list[0].ref);
    const prev = names.get(baseName);
    names.set(baseName, (prev === undefined ? 0 : prev) + 1);
  }
  const groups: ModelGroup[] = [];
  for (let i = 0; i < order.length; i += 1) {
    const provider = order[i];
    const list = byProvider.get(provider);
    if (list === undefined) {
      continue;
    }
    const baseName = list[0].providerName.length > 0 ? list[0].providerName : provider;
    const baseKeyName = list[0].providerName.length > 0 ? list[0].providerName : refPrefix(list[0].ref);
    const count = names.get(baseKeyName);
    const group = new ModelGroup();
    group.id = provider;
    group.label = (count === undefined ? 0 : count) > 1 ? `${baseName} (${provider})` : baseName;
    group.models = list;
    groups.push(group);
  }
  return groups;
}

/** 模型的展示名（`modelNameOf`）：本机默认模型显示「CLI 默认」。 */
export function modelNameOf(model: ModelItem): string {
  return model.id === 'default' && isLocalRoute(model.ref) ? 'CLI 默认' : model.name;
}

function splitTokens(query: string): string[] {
  const trimmed = query.trim().toLowerCase();
  if (trimmed.length === 0) {
    return [];
  }
  const parts = trimmed.split(/\s+/u);
  const out: string[] = [];
  for (let i = 0; i < parts.length; i += 1) {
    if (parts[i].length > 0) {
      out.push(parts[i]);
    }
  }
  return out;
}

function matchesAll(hay: string, tokens: string[]): boolean {
  for (let i = 0; i < tokens.length; i += 1) {
    if (hay.indexOf(tokens[i]) < 0) {
      return false;
    }
  }
  return true;
}

/** 跨组过滤（`filterModelGroups`）：tokens 全部命中 name / 展示名 / ref / provider / providerName。 */
export function filterModelGroups(models: ModelItem[], query: string): ModelGroup[] {
  const tokens = splitTokens(query);
  const groups = groupModels(models);
  if (tokens.length === 0) {
    return groups;
  }
  const out: ModelGroup[] = [];
  for (let i = 0; i < groups.length; i += 1) {
    const group = groups[i];
    const kept: ModelItem[] = [];
    for (let j = 0; j < group.models.length; j += 1) {
      const model = group.models[j];
      const hay = `${model.name} ${modelNameOf(model)} ${model.ref} ${model.provider} ${model.providerName}`.toLowerCase();
      if (matchesAll(hay, tokens)) {
        kept.push(model);
      }
    }
    if (kept.length > 0) {
      const filtered = new ModelGroup();
      filtered.id = group.id;
      filtered.label = group.label;
      filtered.models = kept;
      out.push(filtered);
    }
  }
  return out;
}

/** 分组的键（`groupIdOf`）。 */
export function groupIdOf(list: ModelItem[]): string {
  if (list.length === 0) {
    return '';
  }
  return list[0].provider.length > 0 ? list[0].provider : refPrefix(list[0].ref);
}

/** 当前模型所在的组（`currentGroupId`）；不在任何组返回 undefined。 */
export function currentGroupId(groups: ModelGroup[], current: string | undefined): string | undefined {
  if (current === undefined || current.length === 0) {
    return undefined;
  }
  for (let i = 0; i < groups.length; i += 1) {
    const list = groups[i].models;
    for (let j = 0; j < list.length; j += 1) {
      if (list[j].ref === current) {
        return groupIdOf(list);
      }
    }
  }
  return undefined;
}

/** 分组是否展开（`groupOpen`）：过滤时全开；手动优先；否则当前组 / 首组。 */
export function groupOpen(input: GroupOpenInput): boolean {
  if (input.filtering) {
    return true;
  }
  const chosen = input.manual[input.id];
  if (chosen !== undefined) {
    return chosen;
  }
  const current = input.currentId;
  if (current === undefined || current.length === 0) {
    return input.index === 0;
  }
  return input.id === current;
}

/** 切换分组后的 manual 表（`toggledGroup`）。 */
export function toggledGroup(manual: Record<string, boolean>, id: string, open: boolean): Record<string, boolean> {
  const next: Record<string, boolean> = {};
  const keys = Object.keys(manual);
  for (let i = 0; i < keys.length; i += 1) {
    next[keys[i]] = manual[keys[i]];
  }
  next[id] = !open;
  return next;
}

// ---------------------------------------------------------------- 思考档位

const EFFORT_RANK: string[] = ['off', 'none', 'minimal', 'low', 'medium', 'high', 'xhigh', 'max'];

function rankOf(id: string): number {
  const rank = EFFORT_RANK.indexOf(id.trim().toLowerCase());
  return rank;
}

class EffortRanked {
  index: number = 0;
  rank: number = -1;
  item: ReasonItem = new ReasonItem();
}

/** 档位排序（`orderedEfforts`）：认识的名次排前，其余按原序垫后；无认识名次则原样。 */
export function orderedEfforts(efforts: ReasonItem[]): ReasonItem[] {
  if (efforts.length < 2) {
    return efforts.slice(0);
  }
  let anyKnown = false;
  for (let i = 0; i < efforts.length; i += 1) {
    if (rankOf(efforts[i].id) >= 0) {
      anyKnown = true;
      break;
    }
  }
  if (!anyKnown) {
    return efforts.slice(0);
  }
  const ranked: EffortRanked[] = [];
  for (let i = 0; i < efforts.length; i += 1) {
    const entry = new EffortRanked();
    entry.index = i;
    entry.rank = rankOf(efforts[i].id);
    entry.item = efforts[i];
    ranked.push(entry);
  }
  ranked.sort((a: EffortRanked, b: EffortRanked): number => {
    const aKnown = a.rank >= 0;
    const bKnown = b.rank >= 0;
    if (aKnown && bKnown) {
      if (a.rank !== b.rank) {
        return a.rank - b.rank;
      }
      return a.index - b.index;
    }
    if (aKnown) {
      return -1;
    }
    if (bKnown) {
      return 1;
    }
    return a.index - b.index;
  });
  const out: ReasonItem[] = [];
  for (let i = 0; i < ranked.length; i += 1) {
    out.push(ranked[i].item);
  }
  return out;
}

/** 档位显示名（`effortLabel`）：选中档 > 模型默认档 > 「默认」；无档位返回 undefined。 */
export function effortLabel(reasoning: Reasoning | undefined, effort: string | undefined): string | undefined {
  const efforts = orderedEfforts(reasoning === undefined ? [] : reasoning.efforts);
  if (efforts.length === 0) {
    return undefined;
  }
  let picked: string | undefined = undefined;
  if (effort !== undefined) {
    for (let i = 0; i < efforts.length; i += 1) {
      if (efforts[i].id === effort) {
        picked = effort;
        break;
      }
    }
  }
  const defaultEffort = reasoning === undefined ? '' : reasoning.defaultEffort;
  const current = picked !== undefined ? picked : (defaultEffort.length > 0 ? defaultEffort : undefined);
  if (current === undefined) {
    return '默认';
  }
  for (let i = 0; i < efforts.length; i += 1) {
    if (efforts[i].id === current) {
      return efforts[i].name;
    }
  }
  return current;
}

/** 一档（`effortStops[]`）。`effort` 空串 = 「默认」哨兵档。 */
export class EffortStop {
  effort: string = '';
  label: string = '';
}

/** 档位停点（`effortStops`）：模型点名默认档 → 就是各档；否则档首插「默认」。 */
export function effortStops(reasoning: Reasoning | undefined): EffortStop[] {
  const efforts = orderedEfforts(reasoning === undefined ? [] : reasoning.efforts);
  if (efforts.length === 0) {
    return [];
  }
  const defaultEffort = reasoning === undefined ? '' : reasoning.defaultEffort;
  let hasDefault = false;
  for (let i = 0; i < efforts.length; i += 1) {
    if (defaultEffort.length > 0 && efforts[i].id === defaultEffort) {
      hasDefault = true;
      break;
    }
  }
  const out: EffortStop[] = [];
  if (!hasDefault) {
    const sentinel = new EffortStop();
    sentinel.effort = '';
    sentinel.label = '默认';
    out.push(sentinel);
  }
  for (let i = 0; i < efforts.length; i += 1) {
    const stop = new EffortStop();
    stop.effort = efforts[i].id;
    stop.label = efforts[i].name;
    out.push(stop);
  }
  return out;
}

// ---------------------------------------------------------------- 本机 agent

/** `local-agents` 回包归一（`normalizeLocalAgents`）：detected + 可用 profiles + 可用 custom。 */
export function normalizeLocalAgents(view: LocalAgentsView | undefined): LocalAgentEntry[] {
  if (view === undefined) {
    return [];
  }
  const out: LocalAgentEntry[] = [];
  for (let i = 0; i < view.detected.length; i += 1) {
    const agent = view.detected[i];
    const entry = new LocalAgentEntry();
    entry.route = agent.route;
    entry.name = agent.name;
    entry.version = agent.version;
    entry.signIn = agent.signIn;
    if (agent.signedIn !== undefined) {
      entry.signedIn = agent.signedIn;
      entry.hasSignedIn = true;
    }
    out.push(entry);
  }
  for (let i = 0; i < view.profiles.length; i += 1) {
    const profile = view.profiles[i];
    if (profile.available === false) {
      continue;
    }
    const entry = new LocalAgentEntry();
    entry.route = profile.route;
    entry.baseRoute = profile.baseRoute;
    entry.profileId = profile.id;
    entry.name = profile.displayName.length > 0 ? profile.displayName : profile.name;
    entry.version = profile.version;
    entry.signIn = profile.signIn;
    if (profile.signedIn !== undefined) {
      entry.signedIn = profile.signedIn;
      entry.hasSignedIn = true;
    }
    out.push(entry);
  }
  for (let i = 0; i < view.custom.length; i += 1) {
    const agent = view.custom[i];
    if (agent.available === false) {
      continue;
    }
    const entry = new LocalAgentEntry();
    entry.route = agent.route;
    entry.name = agent.name;
    entry.command = agent.command;
    entry.args = agent.args;
    out.push(entry);
  }
  return out;
}

/** 某 agent 的模型（`localAgentModelsFor`）：roster 里同 route 的；没有则造一个 CLI 默认。 */
export function localAgentModelsFor(rosterModels: ModelItem[], route: string, agentName: string): ModelItem[] {
  const list: ModelItem[] = [];
  for (let i = 0; i < rosterModels.length; i += 1) {
    if (routeOf(rosterModels[i].ref) === route) {
      list.push(rosterModels[i]);
    }
  }
  if (list.length > 0) {
    return list;
  }
  const fallback = new ModelItem();
  fallback.ref = `${route}/default`;
  fallback.id = 'default';
  fallback.name = 'CLI default';
  fallback.provider = route;
  fallback.providerName = agentName;
  return [fallback];
}

/** 合并本机 agent（`mergeLocalAgents`）：去重 route，再从 roster 补本机模型路由，最后补当前引擎。 */
export function mergeLocalAgents(agents: LocalAgentEntry[], rosterModels: ModelItem[],
  currentEngine: string | undefined): LocalAgentEntry[] {
  const seen: Set<string> = new Set<string>();
  const out: LocalAgentEntry[] = [];
  for (let i = 0; i < agents.length; i += 1) {
    const agent = agents[i];
    if (agent.route.length === 0 || seen.has(agent.route)) {
      continue;
    }
    seen.add(agent.route);
    out.push(agent);
  }
  const fallbackOrder: string[] = [];
  const fallbackByRoute: Map<string, LocalAgentEntry> = new Map<string, LocalAgentEntry>();
  for (let i = 0; i < rosterModels.length; i += 1) {
    const ref = rosterModels[i].ref;
    const route = routeOf(ref);
    if (!isLocalRoute(ref) || seen.has(route) || fallbackByRoute.has(route)) {
      continue;
    }
    const entry = new LocalAgentEntry();
    entry.route = route;
    entry.name = rosterModels[i].providerName.length > 0 ? rosterModels[i].providerName : route;
    fallbackByRoute.set(route, entry);
    fallbackOrder.push(route);
  }
  if (currentEngine !== undefined && currentEngine.length > 0 && isLocalRoute(currentEngine) &&
    !seen.has(currentEngine) && !fallbackByRoute.has(currentEngine)) {
    const entry = new LocalAgentEntry();
    entry.route = currentEngine;
    entry.name = currentEngine;
    fallbackByRoute.set(currentEngine, entry);
    fallbackOrder.push(currentEngine);
  }
  for (let i = 0; i < fallbackOrder.length; i += 1) {
    const entry = fallbackByRoute.get(fallbackOrder[i]);
    if (entry !== undefined) {
      out.push(entry);
    }
  }
  return out;
}

/** 过滤本机 agent（`filterLocalAgents`）：先匹配 agent 名/route，再按模型名匹配。 */
export function filterLocalAgents(agents: LocalAgentEntry[], rosterModels: ModelItem[],
  query: string): LocalAgentGroup[] {
  const tokens = splitTokens(query);
  const result: LocalAgentGroup[] = [];
  for (let i = 0; i < agents.length; i += 1) {
    const agent = agents[i];
    const models = localAgentModelsFor(rosterModels, agent.route, agent.name);
    const group = new LocalAgentGroup();
    group.agent = agent;
    if (tokens.length === 0) {
      group.models = models;
      result.push(group);
      continue;
    }
    const agentHay = `${agent.name} ${agent.route}`.toLowerCase();
    if (matchesAll(agentHay, tokens)) {
      group.models = models;
      result.push(group);
      continue;
    }
    const matched: ModelItem[] = [];
    for (let j = 0; j < models.length; j += 1) {
      const model = models[j];
      const hay = `${agentHay} ${model.name} ${modelNameOf(model)} ${model.ref} ${model.providerName}`.toLowerCase();
      if (matchesAll(hay, tokens)) {
        matched.push(model);
      }
    }
    if (matched.length > 0) {
      group.models = matched;
      result.push(group);
    }
  }
  return result;
}
