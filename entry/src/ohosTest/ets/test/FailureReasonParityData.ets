// 由 `tools/parity/gen-failure-reason-parity.mjs` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 `tools/parity/failure-reason-parity.json`。

export class RefAuthCase {
  name: string = '';
  code: string = '';
  status: number = -1;
  expected: boolean = false;
}

export class RefShowCase {
  name: string = '';
  code: string = '';
  status: number = -1;
  message: string = '';
  expected: boolean = false;
}

export class RefJsonCase {
  name: string = '';
  text: string = '';
  expected: string = '';
}

export class RefHtmlCase {
  name: string = '';
  text: string = '';
  expected: string = '';
}

export class RefDetailCase {
  name: string = '';
  message: string = '';
  expected: string = '';
}

export class RefExtractCase {
  name: string = '';
  raw: string = '';
  code: string = '';
  expected: string = '';
}

export class RefCardCase {
  name: string = '';
  message: string = '';
  code: string = '';
  status: number = -1;
  lang: string = 'zh';
  expected: string = '';
}

export class RefReasonCase {
  name: string = '';
  text: string = '';
  code: string = '';
  status: number = -1;
  lang: string = 'zh';
  expected: string = '';
}

export const REF_AUTH_CASES: RefAuthCase[] = [
  { name: "auth", code: "AUTH", status: -1, expected: true },
  { name: "http-401", code: "HTTP_401", status: -1, expected: true },
  { name: "http-403", code: "HTTP_403", status: -1, expected: true },
  { name: "content-policy", code: "CONTENT_POLICY", status: 403, expected: false },
  { name: "content-refused", code: "CONTENT_REFUSED", status: -1, expected: false },
  { name: "status-401", code: "SERVER", status: 401, expected: true },
  { name: "status-403", code: "HTTP_500", status: 403, expected: true },
  { name: "status-500", code: "SERVER", status: 500, expected: false },
  { name: "status-string-401", code: "UNKNOWN", status: 401, expected: true },
  { name: "empty", code: "", status: -1, expected: false },
];

export const REF_SHOW_CASES: RefShowCase[] = [
  { name: "auth-hide", code: "AUTH", status: 401, message: "sk-xxx", expected: false },
  { name: "quota-label", code: "QUOTA", status: -1, message: "Insufficient Balance", expected: false },
  { name: "rate-limit-label", code: "RATE_LIMIT", status: -1, message: "429 Too Many Requests", expected: false },
  { name: "server-detail", code: "SERVER", status: -1, message: "boom", expected: true },
  { name: "http-code", code: "HTTP_502", status: -1, message: "bad gateway", expected: true },
  { name: "missing-unknown-label", code: "SOMETHING_UNKNOWN", status: -1, message: "why", expected: true },
  { name: "missing-empty", code: "", status: -1, message: "", expected: true },
  { name: "local-missing-plain", code: "LOCAL_AGENT_MISSING", status: -1, message: "Codex is not installed", expected: false },
  { name: "local-missing-removed", code: "LOCAL_AGENT_MISSING", status: -1, message: "Antigravity stopped: the local agent profile was removed.", expected: true },
  { name: "local-error", code: "LOCAL_AGENT_ERROR", status: -1, message: "Upstream worker is closed.", expected: true },
];

export const REF_JSON_CASES: RefJsonCase[] = [
  { name: "error-message", text: "400 {\"error\":{\"message\":\"Bad model\"}}", expected: "Bad model" },
  { name: "errors-array", text: "{\"error\":{\"errors\":[{\"msg\":\"nested reason\"}]}}", expected: "nested reason" },
  { name: "prefix-colon", text: "write EPIPE: {\"message\":\"pipe broke\"}", expected: "pipe broke" },
  { name: "plain-text", text: "no json here", expected: "" },
  { name: "truncated-opaque", text: "{\"error\":{\"code\":\"bad_thing\",\"extra\":\"", expected: "" },
  { name: "truncated-string", text: "{\"message\":\"cut off mid", expected: "cut off mid…" },
  { name: "direct-message", text: "{\"message\":\"top level\"}", expected: "top level" },
];

export const REF_HTML_CASES: RefHtmlCase[] = [
  { name: "title", text: "502 <html><head><title>Bad Gateway</title></head></html>", expected: "Bad Gateway" },
  { name: "no-title", text: "write EPIPE: <html><body><h1>Nginx Error Page</h1></body></html>", expected: "Nginx Error Page" },
  { name: "doctype", text: "<!doctype html><html><body>Server down</body></html>", expected: "Server down" },
  { name: "plain-text", text: "plain text", expected: "" },
  { name: "prefix-no-colon", text: "<html><title>Oops</title></html>", expected: "Oops" },
];

export const REF_DETAIL_CASES: RefDetailCase[] = [
  { name: "could-not-start-json", message: "Claude Code could not start: {\"type\":\"error\",\"error\":{\"message\":\"boom\"}}", expected: "Claude Code could not start: boom" },
  { name: "exited-code-cuda", message: "Claude Code exited with code 1: CUDA: out of memory", expected: "Claude Code exited with code 1: CUDA: out of memory" },
  { name: "stopped-reading", message: "Antigravity stopped reading input: write EPIPE: {\"type\":\"error\",\"error\":{\"message\":\"Overloaded\"}}", expected: "Antigravity stopped reading input: Overloaded" },
  { name: "exited-opaque-json", message: "Codex exited: {\"code\":\"bad_thing\",\"extra\":\"zzz", expected: "Codex exited" },
  { name: "no-wrapper", message: "just a plain message", expected: "" },
  { name: "guidance-tail", message: "Claude Code did not switch to the model gpt-5: refused. Pick another model in the Bot's settings.", expected: "Claude Code did not switch to the model gpt-5: refused" },
];

export const REF_EXTRACT_CASES: RefExtractCase[] = [
  { name: "auth-status", raw: "401: {\"error\":{\"message\":\"bad key\"}}", code: "AUTH", expected: "bad key" },
  { name: "json-message", raw: "400 {\"error\":{\"message\":\"Bad model\"}}", code: "INVALID_REQUEST", expected: "Bad model" },
  { name: "html-title", raw: "502 <html><title>Bad Gateway</title></html>", code: "SERVER", expected: "" },
  { name: "rethrow-code", raw: "INVALID_REQUEST 400: {\"message\":\"nope\"}", code: "INVALID_REQUEST", expected: "nope" },
  { name: "class-prefix", raw: "BadRequestError: 400 {\"message\":\"nope\"}", code: "INVALID_REQUEST", expected: "nope" },
  { name: "foreign-kept", raw: "CUDA: out of memory", code: "LOCAL_AGENT_EXIT", expected: "CUDA: out of memory" },
  { name: "noise-400", raw: "400 Bad Request", code: "BAD_REQUEST", expected: "" },
  { name: "noise-request-failed", raw: "Request failed", code: "SERVER", expected: "" },
  { name: "noise-internal", raw: "Internal Server Error", code: "SERVER", expected: "" },
  { name: "noise-unknown", raw: "Unknown error", code: "UNKNOWN", expected: "" },
  { name: "opaque-json", raw: "400: {\"error\":{\"code\":\"bad_thing\",\"extra\":\"zzz", code: "INVALID_REQUEST", expected: "" },
  { name: "request-id", raw: "Server exploded (request-id: abc-123)", code: "SERVER", expected: "Server exploded" },
  { name: "local-start", raw: "Claude Code could not start: {\"type\":\"error\",\"error\":{\"message\":\"boom\"}}", code: "LOCAL_AGENT_EXIT", expected: "Claude Code could not start: boom" },
  { name: "local-exit", raw: "Claude Code exited with code 1: CUDA: out of memory", code: "LOCAL_AGENT_EXIT", expected: "Claude Code exited with code 1: CUDA: out of memory" },
  { name: "overlong", raw: "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx", code: "SERVER", expected: "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx…" },
  { name: "empty", raw: "   ", code: "SERVER", expected: "" },
];

export const REF_CARD_CASES: RefCardCase[] = [
  { name: "quota-hidden", message: "Insufficient Balance", code: "QUOTA", status: -1, lang: "zh", expected: "" },
  { name: "rate-limit-hidden", message: "429 Too Many Requests", code: "RATE_LIMIT", status: -1, lang: "zh", expected: "" },
  { name: "auth-hidden", message: "bad key", code: "AUTH", status: 401, lang: "zh", expected: "" },
  { name: "server-json", message: "502 {\"error\":{\"message\":\"Upstream gateway overloaded\",\"detail\":\"trunc", code: "SERVER", status: 502, lang: "zh", expected: "Upstream gateway overloaded" },
  { name: "server-html", message: "502 <html><title>Bad Gateway</title></html>", code: "SERVER", status: 502, lang: "zh", expected: "" },
  { name: "local-exit-cuda", message: "Claude Code exited with code 1: CUDA: out of memory", code: "LOCAL_AGENT_EXIT", status: -1, lang: "zh", expected: "Claude Code 意外退出（退出码 1）：CUDA: out of memory" },
  { name: "local-error-plain", message: "Upstream worker is closed.", code: "LOCAL_AGENT_ERROR", status: -1, lang: "zh", expected: "Upstream worker is closed." },
  { name: "local-signin-hidden", message: "Claude Code needs a sign-in. Run claude login.", code: "LOCAL_AGENT_SIGNIN", status: -1, lang: "zh", expected: "" },
  { name: "local-missing-plain", message: "Codex is not installed", code: "LOCAL_AGENT_MISSING", status: -1, lang: "zh", expected: "" },
  { name: "local-missing-removed", message: "Antigravity stopped: the local agent profile was removed.", code: "LOCAL_AGENT_MISSING", status: -1, lang: "zh", expected: "Antigravity 已停止：运行中移除了本地 Agent 配置" },
  { name: "local-model-switch", message: "Claude Code did not switch to the model gpt-5: refused. Pick another model in the Bot's settings.", code: "LOCAL_AGENT_MODEL", status: -1, lang: "zh", expected: "Claude Code 无法切换模型 gpt-5：refused。请在 Bot 设置中更换模型" },
  { name: "local-exit-en", message: "Claude Code exited with code 1: CUDA: out of memory", code: "LOCAL_AGENT_EXIT", status: -1, lang: "en", expected: "Claude Code exited with code 1: CUDA: out of memory" },
  { name: "overlong", message: "Error: xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx", code: "SERVER", status: 500, lang: "zh", expected: "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx…" },
  { name: "empty-message", message: "   ", code: "SERVER", status: 500, lang: "zh", expected: "" },
];

export const REF_REASON_CASES: RefReasonCase[] = [
  { name: "quota-fallback-label", text: "Insufficient Balance", code: "QUOTA", status: -1, lang: "zh", expected: "账户额度已用尽" },
  { name: "auth-fallback", text: "sk-xxx", code: "AUTH", status: 401, lang: "zh", expected: "API 密钥无效" },
  { name: "server-label", text: "", code: "SERVER", status: -1, lang: "zh", expected: "模型服务出错" },
  { name: "no-adapter-label", text: "", code: "NO_ADAPTER", status: -1, lang: "zh", expected: "这个 Bot 使用的模型服务已不存在" },
  { name: "local-exit-label", text: "", code: "LOCAL_AGENT_EXIT", status: -1, lang: "zh", expected: "本地 Agent 意外退出" },
  { name: "unknown-code", text: "", code: "SOMETHING_UNKNOWN", status: -1, lang: "zh", expected: "SOMETHING_UNKNOWN" },
  { name: "unknown-no-code", text: "", code: "", status: -1, lang: "zh", expected: "" },
  { name: "detail-wins", text: "502 {\"error\":{\"message\":\"Upstream down\"}}", code: "SERVER", status: 502, lang: "zh", expected: "Upstream down" },
  { name: "local-exit-detail", text: "Claude Code exited with code 1: CUDA: out of memory", code: "LOCAL_AGENT_EXIT", status: -1, lang: "zh", expected: "Claude Code 意外退出（退出码 1）：CUDA: out of memory" },
  { name: "rate-limit-en", text: "429 Too Many Requests", code: "RATE_LIMIT", status: -1, lang: "en", expected: "Too many requests to the model" },
  { name: "server-label-en", text: "", code: "SERVER", status: -1, lang: "en", expected: "The model service failed" },
  { name: "label-MISSING_CREDENTIAL", text: "", code: "MISSING_CREDENTIAL", status: -1, lang: "zh", expected: "模型还没有 API Key" },
  { name: "label-INVALID_CREDENTIAL", text: "", code: "INVALID_CREDENTIAL", status: -1, lang: "zh", expected: "API Key 格式不对" },
  { name: "label-AUTH", text: "", code: "AUTH", status: -1, lang: "zh", expected: "API 密钥无效" },
  { name: "label-CONTENT_POLICY", text: "", code: "CONTENT_POLICY", status: -1, lang: "zh", expected: "模型服务的内容审核拦截了这条内容" },
  { name: "label-CONTENT_REFUSED", text: "", code: "CONTENT_REFUSED", status: -1, lang: "zh", expected: "模型服务因内容安全拒绝了这条请求" },
  { name: "label-INPUT_CONTENT_BLOCKED", text: "", code: "INPUT_CONTENT_BLOCKED", status: -1, lang: "zh", expected: "模型服务拦截了这次输入" },
  { name: "label-QUOTA", text: "", code: "QUOTA", status: -1, lang: "zh", expected: "账户额度已用尽" },
  { name: "label-ACCOUNT_QUOTA", text: "", code: "ACCOUNT_QUOTA", status: -1, lang: "zh", expected: "账户额度已用尽" },
  { name: "label-ACCOUNT_SIGN_IN_REQUIRED", text: "", code: "ACCOUNT_SIGN_IN_REQUIRED", status: -1, lang: "zh", expected: "DeepSeek 账号需要登录" },
  { name: "label-ACCOUNT_SIGNED_OUT", text: "", code: "ACCOUNT_SIGNED_OUT", status: -1, lang: "zh", expected: "DeepSeek 账号已退出登录" },
  { name: "label-ACCOUNT_TOKEN_INVALID", text: "", code: "ACCOUNT_TOKEN_INVALID", status: -1, lang: "zh", expected: "DeepSeek 账号的登录失效了" },
  { name: "label-RATE_LIMIT", text: "", code: "RATE_LIMIT", status: -1, lang: "zh", expected: "模型请求太频繁" },
  { name: "label-CONTEXT_WINDOW_EXCEEDED", text: "", code: "CONTEXT_WINDOW_EXCEEDED", status: -1, lang: "zh", expected: "对话太长，超出模型上限" },
  { name: "label-IMAGE_REQUEST_TOO_LARGE", text: "", code: "IMAGE_REQUEST_TOO_LARGE", status: -1, lang: "zh", expected: "An image in the request is too large for the model service" },
  { name: "label-REQUEST_TOO_LARGE", text: "", code: "REQUEST_TOO_LARGE", status: -1, lang: "zh", expected: "请求体积过大，超出模型服务限制" },
  { name: "label-TOOL_HISTORY_INVALID", text: "", code: "TOOL_HISTORY_INVALID", status: -1, lang: "zh", expected: "对话历史里的工具调用记录不完整" },
  { name: "label-LOCAL_AGENT_SESSION_LOST", text: "", code: "LOCAL_AGENT_SESSION_LOST", status: -1, lang: "zh", expected: "本地 Agent 会话无法恢复" },
  { name: "label-LOCAL_AGENT_MISSING", text: "", code: "LOCAL_AGENT_MISSING", status: -1, lang: "zh", expected: "本地 Agent 不可用" },
  { name: "label-LOCAL_AGENT_SIGNIN", text: "", code: "LOCAL_AGENT_SIGNIN", status: -1, lang: "zh", expected: "本地 Agent 需要登录" },
  { name: "label-LOCAL_AGENT_QUOTA", text: "", code: "LOCAL_AGENT_QUOTA", status: -1, lang: "zh", expected: "本地 Agent 额度已用尽" },
  { name: "label-LOCAL_AGENT_BUSY", text: "", code: "LOCAL_AGENT_BUSY", status: -1, lang: "zh", expected: "本地 Agent 正忙" },
  { name: "label-LOCAL_AGENT_ERROR", text: "", code: "LOCAL_AGENT_ERROR", status: -1, lang: "zh", expected: "本地 Agent 出错" },
  { name: "label-LOCAL_AGENT_MODEL", text: "", code: "LOCAL_AGENT_MODEL", status: -1, lang: "zh", expected: "本地 Agent 无法切换该模型" },
  { name: "label-LOCAL_AGENT_MODE", text: "", code: "LOCAL_AGENT_MODE", status: -1, lang: "zh", expected: "本地 Agent 无法切换权限模式" },
  { name: "label-INVALID_REQUEST", text: "", code: "INVALID_REQUEST", status: -1, lang: "zh", expected: "模型服务拒绝了请求" },
  { name: "label-BAD_REQUEST", text: "", code: "BAD_REQUEST", status: -1, lang: "zh", expected: "模型服务拒绝了请求" },
  { name: "label-UNKNOWN_MODEL", text: "", code: "UNKNOWN_MODEL", status: -1, lang: "zh", expected: "这个模型不存在或当前不可用" },
  { name: "label-MODEL_UNSUPPORTED", text: "", code: "MODEL_UNSUPPORTED", status: -1, lang: "zh", expected: "当前服务商不支持这个模型" },
  { name: "label-UNSUPPORTED_CONTENT", text: "", code: "UNSUPPORTED_CONTENT", status: -1, lang: "zh", expected: "当前模型不支持这条消息里的部分内容" },
  { name: "label-UNSUPPORTED_OPTION", text: "", code: "UNSUPPORTED_OPTION", status: -1, lang: "zh", expected: "当前模型不支持某项请求参数" },
  { name: "label-UNSUPPORTED_REASONING_EFFORT", text: "", code: "UNSUPPORTED_REASONING_EFFORT", status: -1, lang: "zh", expected: "当前模型不支持所选的思考档位" },
  { name: "label-EMPTY_RESPONSE", text: "", code: "EMPTY_RESPONSE", status: -1, lang: "zh", expected: "模型返回了空回复" },
  { name: "label-STREAM_CLOSED", text: "", code: "STREAM_CLOSED", status: -1, lang: "zh", expected: "模型还没答完连接就断开了" },
  { name: "label-INVALID_TOOL_ARGUMENTS", text: "", code: "INVALID_TOOL_ARGUMENTS", status: -1, lang: "zh", expected: "模型返回的内容无法解析" },
  { name: "label-MALFORMED_RESPONSE", text: "", code: "MALFORMED_RESPONSE", status: -1, lang: "zh", expected: "模型返回的内容无法解析" },
  { name: "label-INVALID_REPLAY_STATE", text: "", code: "INVALID_REPLAY_STATE", status: -1, lang: "zh", expected: "对话历史无法恢复" },
  { name: "label-INVALID_CONFIG", text: "", code: "INVALID_CONFIG", status: -1, lang: "zh", expected: "模型配置有误" },
  { name: "label-CLIENT_UPGRADE_REQUIRED", text: "", code: "CLIENT_UPGRADE_REQUIRED", status: -1, lang: "zh", expected: "需要更新 DS Bot 才能使用这个模型服务" },
  { name: "label-TIMEOUT", text: "", code: "TIMEOUT", status: -1, lang: "zh", expected: "模型响应超时" },
  { name: "label-TRANSPORT", text: "", code: "TRANSPORT", status: -1, lang: "zh", expected: "连不上模型服务" },
  { name: "label-INTERRUPTED", text: "", code: "INTERRUPTED", status: -1, lang: "zh", expected: "DeepSeek Harness 中断，本轮未完成" },
  { name: "label-MODEL_SWITCH_COMPACTION_FAILED", text: "", code: "MODEL_SWITCH_COMPACTION_FAILED", status: -1, lang: "zh", expected: "切换模型时无法压缩对话" },
  { name: "label-TURN_PAUSED_LOOP", text: "", code: "TURN_PAUSED_LOOP", status: -1, lang: "zh", expected: "已自动暂停以防重复循环" },
  { name: "label-TURN_PAUSED_SWITCH_LIMIT", text: "", code: "TURN_PAUSED_SWITCH_LIMIT", status: -1, lang: "zh", expected: "连续多次自动换段后已暂停" },
  { name: "label-COORDINATION", text: "", code: "COORDINATION", status: -1, lang: "zh", expected: "团队协调服务出错" },
  { name: "label-SESSION", text: "", code: "SESSION", status: -1, lang: "zh", expected: "群聊会话无法打开" },
  { name: "label-SESSION_RESET", text: "", code: "SESSION_RESET", status: -1, lang: "zh", expected: "群聊会话无法打开，下次将新建会话" },
];
