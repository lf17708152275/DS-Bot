// 由 `tools/parity/gen-model-picker-parity.mjs` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 `tools/parity/model-picker-parity.json`。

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
  { ref: "deepseek-official/deepseek-chat", id: "deepseek-chat", name: "DeepSeek Chat", provider: "deepseek-official", providerName: "DeepSeek", efforts: [{ id: "low", name: "Low" }, { id: "high", name: "High" }], defaultEffort: "high" },
  { ref: "deepseek-official/deepseek-reasoner", id: "deepseek-reasoner", name: "DeepSeek Reasoner", provider: "deepseek-official", providerName: "DeepSeek", efforts: [], defaultEffort: "" },
  { ref: "openai/gpt-5", id: "gpt-5", name: "GPT-5", provider: "openai", providerName: "OpenAI", efforts: [{ id: "minimal", name: "Minimal" }, { id: "medium", name: "Medium" }, { id: "xhigh", name: "Extra High" }], defaultEffort: "" },
  { ref: "openai-azure/gpt-5", id: "gpt-5", name: "GPT-5 (Azure)", provider: "openai-azure", providerName: "OpenAI", efforts: [], defaultEffort: "" },
  { ref: "local-codex-cli/default", id: "default", name: "CLI default", provider: "local-codex-cli", providerName: "Codex CLI", efforts: [], defaultEffort: "" },
  { ref: "local-codex-cli/gpt-5-codex", id: "gpt-5-codex", name: "GPT-5 Codex", provider: "local-codex-cli", providerName: "Codex CLI", efforts: [{ id: "high", name: "High" }], defaultEffort: "high" },
  { ref: "local-claude-code@work/sonnet", id: "sonnet", name: "Sonnet", provider: "local-claude-code@work", providerName: "Claude Code (work)", efforts: [], defaultEffort: "" },
  { ref: "local-acp-foo/default", id: "default", name: "CLI default", provider: "local-acp-foo", providerName: "Custom Foo", efforts: [], defaultEffort: "" },
  { ref: "openrouter/llama", id: "llama", name: "Llama", provider: "openrouter", providerName: "", efforts: [], defaultEffort: "" },
];

export const PICK_GROUP_CASES: PickGroupCase[] = [
  { name: "all-models", modelIdxsCsv: "0,1,2,3", expectedCsv: "DeepSeek|deepseek-official/deepseek-chat,deepseek-official/deepseek-reasoner;;OpenAI (openai)|openai/gpt-5;;OpenAI (openai-azure)|openai-azure/gpt-5" },
  { name: "duplicate-provider-name", modelIdxsCsv: "2,3", expectedCsv: "OpenAI (openai)|openai/gpt-5;;OpenAI (openai-azure)|openai-azure/gpt-5" },
  { name: "provider-name-missing-fallback", modelIdxsCsv: "2,8", expectedCsv: "OpenAI|openai/gpt-5;;openrouter|openrouter/llama" },
  { name: "local-only", modelIdxsCsv: "4,5,6,7", expectedCsv: "Codex CLI|local-codex-cli/default,local-codex-cli/gpt-5-codex;;Claude Code (work)|local-claude-code@work/sonnet;;Custom Foo|local-acp-foo/default" },
  { name: "single", modelIdxsCsv: "0", expectedCsv: "DeepSeek|deepseek-official/deepseek-chat" },
  { name: "empty", modelIdxsCsv: "", expectedCsv: "" },
];

export const PICK_FILTER_CASES: PickFilterCase[] = [
  { name: "query-deepseek", modelIdxsCsv: "0,1,2,4,5", query: "deepseek", expectedCsv: "DeepSeek|deepseek-official/deepseek-chat,deepseek-official/deepseek-reasoner" },
  { name: "query-two-tokens-and", modelIdxsCsv: "0,1,2,3", query: "openai azure", expectedCsv: "OpenAI (openai-azure)|openai-azure/gpt-5" },
  { name: "query-ref-prefix", modelIdxsCsv: "4,5,6", query: "claude", expectedCsv: "Claude Code (work)|local-claude-code@work/sonnet" },
  { name: "query-name-cn", modelIdxsCsv: "4,5", query: "CLI 默认", expectedCsv: "Codex CLI|local-codex-cli/default" },
  { name: "no-match", modelIdxsCsv: "0,2", query: "zzz", expectedCsv: "" },
  { name: "empty-query-passthrough", modelIdxsCsv: "0,1", query: "   ", expectedCsv: "DeepSeek|deepseek-official/deepseek-chat,deepseek-official/deepseek-reasoner" },
];

export const PICK_CURRENT_GROUP_CASES: PickCurrentGroupCase[] = [
  { name: "inside-openai", modelIdxsCsv: "0,1,2,3", current: "openai/gpt-5", expected: "openai" },
  { name: "inside-azure", modelIdxsCsv: "0,1,2,3", current: "openai-azure/gpt-5", expected: "openai-azure" },
  { name: "not-present", modelIdxsCsv: "0,1", current: "openai/gpt-5", expected: "" },
  { name: "empty-current", modelIdxsCsv: "0,1", current: "", expected: "" },
  { name: "local-profile", modelIdxsCsv: "4,5,6,7", current: "local-claude-code@work/sonnet", expected: "local-claude-code@work" },
];

export const PICK_GROUP_OPEN_CASES: PickGroupOpenCase[] = [
  { name: "filtering-always-open", id: "openai", index: 2, currentId: "deepseek-official", filtering: true, manualCsv: "", expected: true },
  { name: "manual-true", id: "openai", index: 2, currentId: "deepseek-official", filtering: false, manualCsv: "openai", expected: true },
  { name: "manual-false-wins", id: "openai", index: 0, currentId: "openai", filtering: false, manualCsv: "openai,deepseek-official", expected: true },
  { name: "current-group", id: "openai", index: 1, currentId: "openai", filtering: false, manualCsv: "", expected: true },
  { name: "no-current-first-open", id: "openai", index: 0, currentId: "", filtering: false, manualCsv: "", expected: true },
  { name: "no-current-other-closed", id: "openai", index: 1, currentId: "", filtering: false, manualCsv: "", expected: false },
];

export const PICK_EFFORT_ORDER_CASES: PickEffortOrderCase[] = [
  { name: "already-ordered", effortsCsv: "low:Low,medium:Medium,high:High", expectedIdsCsv: "low,medium,high" },
  { name: "ranks-sort", effortsCsv: "high:High,off:Off,xhigh:Extra,low:Low", expectedIdsCsv: "off,low,high,xhigh" },
  { name: "unknown-keep-tail", effortsCsv: "high:High,custom:Custom,low:Low,weird:Weird", expectedIdsCsv: "low,high,custom,weird" },
  { name: "no-ranks-passthrough", effortsCsv: "a:A,b:B", expectedIdsCsv: "a,b" },
  { name: "single", effortsCsv: "high:High", expectedIdsCsv: "high" },
  { name: "empty", effortsCsv: "", expectedIdsCsv: "" },
];

export const PICK_EFFORT_LABEL_CASES: PickEffortLabelCase[] = [
  { name: "picked-effort", effortsCsv: "low:Low,high:High", defaultEffort: "high", effort: "low", expected: "Low" },
  { name: "falls-to-default", effortsCsv: "low:Low,high:High", defaultEffort: "high", effort: "unknown", expected: "High" },
  { name: "no-default-sentinel", effortsCsv: "low:Low,high:High", defaultEffort: "", effort: "", expected: "默认" },
  { name: "empty-efforts", effortsCsv: "", defaultEffort: "high", effort: "low", expected: "" },
];

export const PICK_EFFORT_STOPS_CASES: PickEffortStopsCase[] = [
  { name: "default-is-level", effortsCsv: "low:Low,high:High", defaultEffort: "high", expectedCsv: "low~Low,high~High" },
  { name: "default-sentinel-first", effortsCsv: "low:Low,high:High", defaultEffort: "", expectedCsv: "~默认,low~Low,high~High" },
  { name: "unordered-levels", effortsCsv: "high:High,low:Low", defaultEffort: "high", expectedCsv: "low~Low,high~High" },
  { name: "empty", effortsCsv: "", defaultEffort: "", expectedCsv: "" },
];

export const PICK_AGENT_VIEW_CASES: PickAgentViewCase[] = [
  { name: "mixed", detected: [{ route: "local-codex-cli", name: "Codex CLI", version: "1.2.3", signIn: "oauth", signedInCsv: "true" }], profiles: [{ id: "work", route: "local-claude-code@work", baseRoute: "local-claude-code", name: "Claude Code", displayName: "Claude Code (work)", version: "", signIn: "", signedInCsv: "false", availableCsv: "true" }, { id: "off", route: "local-claude-code@off", baseRoute: "local-claude-code", name: "Claude Code", displayName: "Claude (off)", version: "", signIn: "", signedInCsv: "", availableCsv: "false" }], custom: [{ route: "local-acp-foo", name: "Foo", command: "foo", argsCsv: "", availableCsv: "true" }, { route: "local-acp-bar", name: "Bar", command: "bar", argsCsv: "", availableCsv: "false" }], expectedCsv: "local-codex-cli~Codex CLI~~~true;local-claude-code@work~Claude Code (work)~local-claude-code~work~false;local-acp-foo~Foo~~~" },
  { name: "detected-only", detected: [{ route: "local-codex-cli", name: "Codex CLI", version: "", signIn: "", signedInCsv: "" }, { route: "local-gemini-cli", name: "Gemini", version: "", signIn: "", signedInCsv: "" }], profiles: [], custom: [], expectedCsv: "local-codex-cli~Codex CLI~~~;local-gemini-cli~Gemini~~~" },
  { name: "empty", detected: [], profiles: [], custom: [], expectedCsv: "" },
];

export const PICK_MERGE_CASES: PickMergeCase[] = [
  { name: "dedupe-and-fallback", agents: [{ route: "local-codex-cli", name: "Codex CLI", signedInCsv: '' }, { route: "local-codex-cli", name: "dup", signedInCsv: '' }], rosterIdxsCsv: "4,5,6", currentEngine: "", expectedRoutesCsv: "local-codex-cli,local-claude-code@work", expectedNamesCsv: "Codex CLI,Claude Code (work)" },
  { name: "current-engine-appended", agents: [], rosterIdxsCsv: "0,2", currentEngine: "local-acp-zzz", expectedRoutesCsv: "local-acp-zzz", expectedNamesCsv: "local-acp-zzz" },
  { name: "local-roster-becomes-agent", agents: [], rosterIdxsCsv: "4,5", currentEngine: "", expectedRoutesCsv: "local-codex-cli", expectedNamesCsv: "Codex CLI" },
  { name: "non-local-ignored", agents: [], rosterIdxsCsv: "0,1,2", currentEngine: "dsh", expectedRoutesCsv: "", expectedNamesCsv: "" },
];

export const PICK_LOCAL_MODELS_CASES: PickLocalModelsCase[] = [
  { name: "route-models", rosterIdxsCsv: "4,5,6", agentRoute: "local-codex-cli", agentName: "Codex CLI", expectedRefsCsv: "local-codex-cli/default,local-codex-cli/gpt-5-codex", expectedNamesCsv: "CLI default,GPT-5 Codex" },
  { name: "route-missing-default", rosterIdxsCsv: "4,5,6", agentRoute: "local-acp-foo", agentName: "Foo", expectedRefsCsv: "local-acp-foo/default", expectedNamesCsv: "CLI default" },
  { name: "no-roster", rosterIdxsCsv: "", agentRoute: "local-codex-cli", agentName: "Codex CLI", expectedRefsCsv: "local-codex-cli/default", expectedNamesCsv: "CLI default" },
];

export const PICK_FILTER_AGENT_CASES: PickFilterAgentCase[] = [
  { name: "agent-name-match", agents: [{ route: "local-codex-cli", name: "Codex CLI", signedInCsv: '' }, { route: "local-acp-foo", name: "Foo", signedInCsv: '' }], rosterIdxsCsv: "4,5,7", query: "codex", expectedCsv: "local-codex-cli~local-codex-cli/default,local-codex-cli/gpt-5-codex" },
  { name: "model-name-match", agents: [{ route: "local-codex-cli", name: "Codex CLI", signedInCsv: '' }], rosterIdxsCsv: "4,5", query: "gpt-5-codex", expectedCsv: "local-codex-cli~local-codex-cli/gpt-5-codex" },
  { name: "route-match", agents: [{ route: "local-acp-foo", name: "Foo", signedInCsv: '' }], rosterIdxsCsv: "7", query: "acp", expectedCsv: "local-acp-foo~local-acp-foo/default" },
  { name: "no-match", agents: [{ route: "local-codex-cli", name: "Codex CLI", signedInCsv: '' }], rosterIdxsCsv: "4,5", query: "zzz", expectedCsv: "" },
];
