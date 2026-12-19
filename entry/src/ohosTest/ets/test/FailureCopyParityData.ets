// 由 `tools/parity/gen-failure-copy-parity.mjs` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 `tools/parity/failure-copy-parity.json`。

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
  { name: "missing-credential", code: "MISSING_CREDENTIAL", nameArg: "Coder", provider: "DeepSeek", status: -1, canContinue: true, expected: "Coder 用的模型还没有 API Key。" },
  { name: "invalid-credential", code: "INVALID_CREDENTIAL", nameArg: "Coder", provider: "DeepSeek", status: -1, canContinue: true, expected: "这个 API Key 的格式不对。" },
  { name: "auth-no-status", code: "AUTH", nameArg: "Coder", provider: "OpenAI", status: -1, canContinue: true, expected: "OpenAI 不接受现在的 API Key。" },
  { name: "auth-status", code: "AUTH", nameArg: "Coder", provider: "OpenAI", status: 401, canContinue: true, expected: "OpenAI 不接受现在的 API Key（401）。" },
  { name: "content-policy", code: "CONTENT_POLICY", nameArg: "Coder", provider: "OpenAI", status: 400, canContinue: true, expected: "OpenAI 的内容审核拦截了这次请求（400）。问题不在 API Key；请修改输入内容或新开一个对话。" },
  { name: "quota-status", code: "QUOTA", nameArg: "Coder", provider: "DeepSeek", status: 402, canContinue: true, expected: "DeepSeek 的余额或额度不够了（402）。" },
  { name: "account-quota", code: "ACCOUNT_QUOTA", nameArg: "Coder", provider: "DeepSeek", status: -1, canContinue: true, expected: "DeepSeek 账号余额不足。" },
  { name: "rate-limit-status", code: "RATE_LIMIT", nameArg: "Coder", provider: "OpenAI", status: 429, canContinue: true, expected: "请求太频繁（429）。稍等片刻再重试。" },
  { name: "server-status", code: "SERVER", nameArg: "Coder", provider: "OpenAI", status: 500, canContinue: true, expected: "OpenAI 出错了（500）。" },
  { name: "context-window", code: "CONTEXT_WINDOW_EXCEEDED", nameArg: "Coder", provider: "OpenAI", status: -1, canContinue: true, expected: "这段对话已超出上下文窗口。换到新的一段即可继续。" },
  { name: "unknown-model", code: "UNKNOWN_MODEL", nameArg: "Coder", provider: "OpenAI", status: -1, canContinue: true, expected: "这个模型不存在或当前不可用。换个模型试试。" },
  { name: "local-agent-exit", code: "LOCAL_AGENT_EXIT", nameArg: "Beacon", provider: "", status: -1, canContinue: true, expected: "本地 Agent 意外退出，请重试。" },
  { name: "local-agent-model", code: "LOCAL_AGENT_MODEL", nameArg: "Beacon", provider: "", status: -1, canContinue: true, expected: "本地 Agent 无法切换该模型，请换个模型试试。" },
  { name: "local-agent-mode", code: "LOCAL_AGENT_MODE", nameArg: "Beacon", provider: "", status: -1, canContinue: true, expected: "本地 Agent 无法切换到所选权限模式。" },
  { name: "local-agent-missing", code: "LOCAL_AGENT_MISSING", nameArg: "Beacon", provider: "", status: -1, canContinue: true, expected: "本地 Agent 不可用，请检查安装状态或换个模型。" },
  { name: "local-agent-session-lost", code: "LOCAL_AGENT_SESSION_LOST", nameArg: "Beacon", provider: "", status: -1, canContinue: true, expected: "本地 Agent 会话无法恢复" },
  { name: "no-adapter", code: "NO_ADAPTER", nameArg: "Beacon", provider: "", status: -1, canContinue: true, expected: "这个 Bot 使用的模型服务已不存在" },
  { name: "paused-loop-continue", code: "TURN_PAUSED_LOOP", nameArg: "Beacon", provider: "", status: -1, canContinue: true, expected: "Beacon 的工具调用连续失败或重复循环，已自动暂停。回复指导或点击「继续」。" },
  { name: "paused-loop-no-continue", code: "TURN_PAUSED_LOOP", nameArg: "Beacon", provider: "", status: -1, canContinue: false, expected: "Beacon 的工具调用连续失败或重复循环，已自动暂停。回复指导即可继续。" },
  { name: "paused-switch-limit", code: "TURN_PAUSED_SWITCH_LIMIT", nameArg: "Beacon", provider: "", status: -1, canContinue: false, expected: "Beacon 已连续多次自动换段仍未结束，已自动暂停。回复指导即可继续。" },
  { name: "unknown-code", code: "SOMETHING_UNKNOWN", nameArg: "Beacon", provider: "", status: -1, canContinue: true, expected: "本轮执行失败。" },
];

export const FAILURE_BLOCKED_CASES: PickBlockedActionsCase[] = [
  { name: "missing-cred", code: "MISSING_CREDENTIAL", provider: "deepseek-official", expectedKey: true, expectedTopUp: false, expectedNewPart: false, expectedKeyLabel: "填入 API Key" },
  { name: "invalid-cred", code: "INVALID_CREDENTIAL", provider: "openai", expectedKey: true, expectedTopUp: false, expectedNewPart: false, expectedKeyLabel: "重新填 Key" },
  { name: "auth", code: "AUTH", provider: "openai", expectedKey: true, expectedTopUp: false, expectedNewPart: false, expectedKeyLabel: "重新填 Key" },
  { name: "quota-official", code: "QUOTA", provider: "deepseek-official", expectedKey: false, expectedTopUp: true, expectedNewPart: false, expectedKeyLabel: "重新填 Key" },
  { name: "quota-other", code: "QUOTA", provider: "openai", expectedKey: false, expectedTopUp: false, expectedNewPart: false, expectedKeyLabel: "重新填 Key" },
  { name: "account-quota", code: "ACCOUNT_QUOTA", provider: "deepseek-official", expectedKey: false, expectedTopUp: true, expectedNewPart: false, expectedKeyLabel: "重新填 Key" },
  { name: "new-part", code: "CONTEXT_WINDOW_EXCEEDED", provider: "openai", expectedKey: false, expectedTopUp: false, expectedNewPart: true, expectedKeyLabel: "重新填 Key" },
];

export const FAILURE_MODEL_FIX_CASES: PickModelFixCase[] = [
  { name: "LOCAL_AGENT_MODEL", code: "LOCAL_AGENT_MODEL", expected: true },
  { name: "LOCAL_AGENT_MISSING", code: "LOCAL_AGENT_MISSING", expected: true },
  { name: "UNKNOWN_MODEL", code: "UNKNOWN_MODEL", expected: true },
  { name: "INVALID_CONFIG", code: "INVALID_CONFIG", expected: true },
  { name: "LOCAL_AGENT_EXIT", code: "LOCAL_AGENT_EXIT", expected: false },
  { name: "SERVER", code: "SERVER", expected: false },
  { name: "TURN_PAUSED_LOOP", code: "TURN_PAUSED_LOOP", expected: false },
  { name: "undefined", code: "", expected: false },
];

export const FAILURE_CARD_ACTION_CASES: PickCardActionsCase[] = [
  { name: "TURN_PAUSED_LOOP-ios", code: "TURN_PAUSED_LOOP", platformOs: "ios", expectedModelFix: false, expectedResume: true },
  { name: "TURN_PAUSED_LOOP-android", code: "TURN_PAUSED_LOOP", platformOs: "android", expectedModelFix: false, expectedResume: true },
  { name: "TURN_PAUSED_LOOP-web", code: "TURN_PAUSED_LOOP", platformOs: "web", expectedModelFix: false, expectedResume: false },
  { name: "TURN_PAUSED_SWITCH_LIMIT-ios", code: "TURN_PAUSED_SWITCH_LIMIT", platformOs: "ios", expectedModelFix: false, expectedResume: true },
  { name: "TURN_PAUSED_SWITCH_LIMIT-android", code: "TURN_PAUSED_SWITCH_LIMIT", platformOs: "android", expectedModelFix: false, expectedResume: true },
  { name: "TURN_PAUSED_SWITCH_LIMIT-web", code: "TURN_PAUSED_SWITCH_LIMIT", platformOs: "web", expectedModelFix: false, expectedResume: false },
  { name: "LOCAL_AGENT_MODEL-ios", code: "LOCAL_AGENT_MODEL", platformOs: "ios", expectedModelFix: true, expectedResume: false },
  { name: "LOCAL_AGENT_MODEL-android", code: "LOCAL_AGENT_MODEL", platformOs: "android", expectedModelFix: true, expectedResume: false },
  { name: "LOCAL_AGENT_MODEL-web", code: "LOCAL_AGENT_MODEL", platformOs: "web", expectedModelFix: true, expectedResume: false },
  { name: "UNKNOWN_MODEL-ios", code: "UNKNOWN_MODEL", platformOs: "ios", expectedModelFix: true, expectedResume: false },
  { name: "UNKNOWN_MODEL-android", code: "UNKNOWN_MODEL", platformOs: "android", expectedModelFix: true, expectedResume: false },
  { name: "UNKNOWN_MODEL-web", code: "UNKNOWN_MODEL", platformOs: "web", expectedModelFix: true, expectedResume: false },
  { name: "SERVER-ios", code: "SERVER", platformOs: "ios", expectedModelFix: false, expectedResume: false },
  { name: "SERVER-android", code: "SERVER", platformOs: "android", expectedModelFix: false, expectedResume: false },
  { name: "SERVER-web", code: "SERVER", platformOs: "web", expectedModelFix: false, expectedResume: false },
  { name: "AUTH-ios", code: "AUTH", platformOs: "ios", expectedModelFix: false, expectedResume: false },
  { name: "AUTH-android", code: "AUTH", platformOs: "android", expectedModelFix: false, expectedResume: false },
  { name: "AUTH-web", code: "AUTH", platformOs: "web", expectedModelFix: false, expectedResume: false },
];

export const FAILURE_BLOCKED_MSG_CASES: PickBlockedMsgCase[] = [
  { name: "same-failure-reports-message", blockedCode: "LOCAL_AGENT_EXIT", blockedSessionId: "part-1", blockedAt: 10, failuresCsv: "part-1~3~LOCAL_AGENT_EXIT~gone~11", expected: "gone" },
  { name: "later-failure-superseded", blockedCode: "LOCAL_AGENT_EXIT", blockedSessionId: "part-1", blockedAt: 10, failuresCsv: "part-1~4~LOCAL_AGENT_MODEL~switched~50", expected: "" },
  { name: "no-session", blockedCode: "LOCAL_AGENT_EXIT", blockedSessionId: "", blockedAt: -1, failuresCsv: "part-1~3~LOCAL_AGENT_EXIT~gone~10", expected: "" },
  { name: "older-host-no-time", blockedCode: "SERVER", blockedSessionId: "part-2", blockedAt: -1, failuresCsv: "part-2~-1~SERVER~boom~-1", expected: "boom" },
];

export const FAILURE_CURRENT_CASES: PickCurrentFailureCase[] = [
  { name: "current-part-failure", failuresCsv: "part-1~3~SERVER~boom~100~openai|part-0~2~AUTH~bad key~50~openai", sessionId: "part-1", latestTurn: 3, blockedCode: "", blockedSessionId: "", blockedAt: -1, hostSessionId: "", expected: "SERVER|boom|openai|-1" },
  { name: "superseded-by-turn", failuresCsv: "part-1~2~SERVER~boom~100~", sessionId: "part-1", latestTurn: 3, blockedCode: "", blockedSessionId: "", blockedAt: -1, hostSessionId: "", expected: "" },
  { name: "blocked-dedup", failuresCsv: "part-1~3~LOCAL_AGENT_MODEL~x~10~", sessionId: "part-1", latestTurn: 3, blockedCode: "LOCAL_AGENT_MODEL", blockedSessionId: "part-1", blockedAt: 10, hostSessionId: "", expected: "" },
  { name: "host-session-mismatch", failuresCsv: "part-old~2~SERVER~boom~100~", sessionId: "part-old", latestTurn: 2, blockedCode: "", blockedSessionId: "", blockedAt: -1, hostSessionId: "part-new", expected: "" },
  { name: "host-session-match", failuresCsv: "part-old~2~SERVER~boom~100~", sessionId: "part-old", latestTurn: 2, blockedCode: "", blockedSessionId: "", blockedAt: -1, hostSessionId: "part-old", expected: "SERVER|boom||-1" },
  { name: "no-failures", failuresCsv: "", sessionId: "part-1", latestTurn: 3, blockedCode: "", blockedSessionId: "", blockedAt: -1, hostSessionId: "", expected: "" },
];
