// 端点能力门（1:1 移植 RN `ds-bot/src/shared/browser-endpoints.js:canCallEndpoint`）。
//
// 上游语义（v0.4.14）：
// - 原生平台（android / ios / macos / windows）**没有**浏览器限制，任何端点都可调；
// - web 端只放行 `BROWSER_ALLOWED` 白名单，其余 fail-closed；
// - `local-agents` / `local-agent-models` / `local-agent-refresh` 属于 host 的
//   `TEAM_ENDPOINTS`（配对手机可调），但**不在**浏览器白名单里。
//
// 鸿蒙是原生平台：`canCallEndpoint` 与上游一样恒为 true（保留平台入参，便于对拍与
// 将来接入浏览器形态）。「主机不支持某端点」的降级由
// `canCallLocalAgents` + `isUnsupportedEndpointError` 承担：
// 能力/端点缺失时**按「不支持」返回空列表**，不向上抛错（T005 的归一依据）。

/** RN `BROWSER_ALLOWED`（v0.4.14 逐条搬，保持与上游同集）。 */
const BROWSER_ALLOWED: Set<string> = new Set<string>([
  // Team state, metadata, diagnostics, and read-only views
  'hello', 'state', 'notices', 'avatar', 'models', 'efforts', 'providers',
  'usage', 'usage-summary', 'run-stats', 'update-check',
  'diagnostics', 'diagnostics-log', 'diagnostics-clear',
  // Chat, group chat, attachments, cards, and safe pending-request cancellations
  'chat', 'room-chat', 'send', 'stage-image', 'stage-file',
  'stage-upload-start', 'stage-upload-chunk', 'stage-upload-finish', 'stage-upload-abort',
  'image', 'markdown-image',
  'file-text', 'file-download', 'stop-chat', 'stop-room-work',
  'answer-question', 'dismiss-question', 'view-reply', 'dismiss-view', 'dismiss-blocked',
  'approval-answer', 'btw-delete', 'secret-cancel', 'connector-request-cancel',
  'resume-work', 'cancel-work', 'resume-room-pause',
  // Bot background tasks
  'bot-stop-task',
  // Side questions
  'side-new', 'side-ask', 'side-cancel', 'side-close',
  // Bot and group management
  'create-bot', 'update-bot', 'duplicate-bot', 'delete-bot', 'set-main',
  'create-room', 'update-room', 'delete-room',
  // Folders, workspace, schedules, and memory
  'folders', 'folder-list', 'folder-mkdir', 'team-workspace',
  'schedules', 'schedule-create', 'schedule-delete', 'schedule-pause',
  'memory-view', 'memory-ask', 'memory-add', 'memory-edit', 'memory-forget',
  // Bot browser handoff controls
  'browser-frame', 'browser-takeover', 'browser-give-back', 'browser-stop',
]);

/** 判定为「主机不支持该端点」的错误码（降级为空列表，而不是红字/重试）。 */
const UNSUPPORTED_CODES: Set<string> = new Set<string>([
  'CAPABILITY_MISSING',
  'ENDPOINT_MISSING',
  'ENDPOINT_UNKNOWN',
  'UNSUPPORTED',
  'bot/unsupported',
]);

/** RN `canCallEndpoint(endpoint, platformOs)`：原生平台恒 true，web 走白名单。 */
export function canCallEndpoint(endpoint: string, platformOs: string = 'harmony'): boolean {
  if (platformOs !== 'web') {
    return true;
  }
  return BROWSER_ALLOWED.has(endpoint);
}

/** 把任意错误收敛成「端点不支持」判定（不带 `any`，只读 `code`）。 */
export function isUnsupportedEndpointError(failure: Object | undefined): boolean {
  if (failure === undefined) {
    return false;
  }
  const record = failure as Record<string, Object>;
  const raw = record['code'];
  if (typeof raw !== 'string') {
    return false;
  }
  return UNSUPPORTED_CODES.has(raw as string);
}
