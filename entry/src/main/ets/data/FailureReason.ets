// 失败原因提取（1:1 移植 RN v0.4.14 `ds-bot/src/shared/failure-reason.js`，D-102）。
//
// 纯逻辑：拆开内嵌 JSON 错误体 / HTML 网关页，解析 host 构造的本地 Agent 失败包裹，
// 保留外来 stderr 源标记（"CUDA:"），丢弃已知噪声前缀（重抛错误码、HTTP 状态数字、
// JS 错误类名）。台账 D-095 的补齐项。
//
// ArkTS 约束：正则用 `RegExp`；集合用 `Set<string>`；`JSON.parse` 结果按 `Object`
// 处理再校验（`asRecord` / `at` 同 Parse.ets）；无联合类型、无解构、无裸 `any`。

/** 失败原因的默认长度上限（上游 `PROVIDER_REASON_MAX`）。 */
export const PROVIDER_REASON_MAX: number = 180;

/** `extractFailureReason` 的「不截断」哨兵（对应上游 `max: false`）。 */
export const EXTRACT_UNCAPPED: number = -1;

/** 本地 Agent host 层自己构造的失败码（外部 HTTP 错误体不会用这些码）。 */
export const LOCAL_AGENT_FAILURE_CODES: Set<string> = new Set<string>([
  'LOCAL_AGENT_MISSING',
  'LOCAL_AGENT_SIGNIN',
  'LOCAL_AGENT_QUOTA',
  'LOCAL_AGENT_BUSY',
  'LOCAL_AGENT_EXIT',
  'LOCAL_AGENT_ERROR',
  'LOCAL_AGENT_MODEL',
  'LOCAL_AGENT_MODE',
  'LOCAL_AGENT_SESSION_LOST',
]);

/** 原始消息需走 host 包裹/提取路径的失败码（登录/额度/忙消息从不内嵌 JSON 或 stderr）。 */
export const LOCAL_AGENT_HOST_REASON_CODES: Set<string> = new Set<string>([
  'LOCAL_AGENT_MISSING',
  'LOCAL_AGENT_EXIT',
  'LOCAL_AGENT_MODEL',
  'LOCAL_AGENT_MODE',
  'LOCAL_AGENT_SESSION_LOST',
]);

/**
 * host 构造的本地 Agent 外包消息（内嵌任意内部 detail：ACP JSON-RPC 错误体或 CLI stderr）。
 * 只对内部 detail 做结构化提取，保留 Agent 名、模型 ID 与末尾指引。
 */
export const LOCAL_AGENT_DETAIL_WRAPPERS: RegExp[] = [
  new RegExp("^(.+? did not switch to the model .+?:\\s+)([\\s\\S]+?)(\\.\\s*Pick another model in the Bot's settings\\.?)?$"),
  new RegExp('^(.+? could not start:\\s+)([\\s\\S]+)()$'),
  new RegExp('^(.+? stopped reading input:\\s+)([\\s\\S]+)()$'),
  new RegExp('^(.+? exited with code [^:]+:\\s+)([\\s\\S]+)()$'),
  new RegExp('^(.+? exited on [^:]+:\\s+)([\\s\\S]+)()$'),
  new RegExp('^(.+? exited \\([^)]+\\):\\s+)([\\s\\S]+)()$'),
  new RegExp('^(.+? exited:\\s+)([\\s\\S]+)()$'),
];

/** 运行中被移除本地 Agent 配置时 `adapter.js:closeRoute` 的那条 LOCAL_AGENT_MISSING。 */
export const LOCAL_AGENT_PROFILE_REMOVED: RegExp =
  new RegExp('\\bstopped: the local agent profile was removed\\.?\\s*$');

/** DSH LLM 层供应商中立的失败短标签（英文源串；中文在 `FailureReasonText` 翻译）。 */
export const FAILURE_SHORT_LABELS: Record<string, string> = {
  'MISSING_CREDENTIAL': 'The model has no API key',
  'INVALID_CREDENTIAL': 'The API key is not in the right format',
  'AUTH': 'The API key was rejected',
  'CONTENT_POLICY': 'The model service blocked the content',
  'CONTENT_REFUSED': 'The model service refused the content',
  'INPUT_CONTENT_BLOCKED': 'The model service blocked this input',
  'QUOTA': 'The account is out of quota',
  'ACCOUNT_QUOTA': 'The account is out of quota',
  'ACCOUNT_SIGN_IN_REQUIRED': 'The DeepSeek account needs a sign-in',
  'ACCOUNT_SIGNED_OUT': 'The DeepSeek account is signed out',
  'ACCOUNT_TOKEN_INVALID': 'The DeepSeek account sign-in has expired',
  'RATE_LIMIT': 'Too many requests to the model',
  'CONTEXT_WINDOW_EXCEEDED': 'The conversation is too long for the model',
  'IMAGE_REQUEST_TOO_LARGE': 'An image in the request is too large for the model service',
  'REQUEST_TOO_LARGE': 'The request is too large for the model service',
  'TOOL_HISTORY_INVALID': 'The conversation history has an incomplete tool call',
  'LOCAL_AGENT_SESSION_LOST': 'The local agent session could not be resumed',
  'LOCAL_AGENT_MISSING': 'The local agent is not available',
  'LOCAL_AGENT_SIGNIN': 'The local agent needs a sign-in',
  'LOCAL_AGENT_QUOTA': 'The local agent is out of quota',
  'LOCAL_AGENT_BUSY': 'The local agent is busy right now',
  'LOCAL_AGENT_EXIT': 'The local agent closed unexpectedly',
  'LOCAL_AGENT_ERROR': 'The local agent failed',
  'LOCAL_AGENT_MODEL': 'The local agent could not switch to that model',
  'LOCAL_AGENT_MODE': 'The local agent could not switch permission mode',
  'INVALID_REQUEST': 'The model service refused the request',
  'BAD_REQUEST': 'The model service refused the request',
  'SERVER': 'The model service failed',
  'NO_ADAPTER': 'The model service this Bot is set to no longer exists',
  'UNKNOWN_MODEL': 'This model is unavailable or not found',
  'MODEL_UNSUPPORTED': 'This model is not supported by the provider',
  'UNSUPPORTED_CONTENT': 'This model does not support part of the message',
  'UNSUPPORTED_OPTION': 'This model does not support one of the request settings',
  'UNSUPPORTED_REASONING_EFFORT': 'This model does not support the chosen thinking level',
  'EMPTY_RESPONSE': 'The model returned an empty reply',
  'STREAM_CLOSED': 'The connection closed before the model finished',
  'INVALID_TOOL_ARGUMENTS': 'The model returned an unreadable reply',
  'MALFORMED_RESPONSE': 'The model returned an unreadable reply',
  'INVALID_REPLAY_STATE': 'The conversation history could not be replayed',
  'INVALID_CONFIG': 'The model configuration is invalid',
  'CLIENT_UPGRADE_REQUIRED': 'DS Bot needs to be updated to use this model service',
  'TIMEOUT': 'The model took too long to answer',
  'TRANSPORT': 'Could not reach the model service',
  'INTERRUPTED': 'DeepSeek Harness stopped before this turn finished',
  'MODEL_SWITCH_COMPACTION_FAILED': 'The conversation could not be compacted for the model switch',
  'TURN_PAUSED_LOOP': 'Paused to prevent a repeating loop',
  'TURN_PAUSED_SWITCH_LIMIT': 'Paused after repeated automatic part switches',
  'COORDINATION': 'The team coordination service hit an error',
  'SESSION': 'Its group conversation could not open',
  'SESSION_RESET': 'Its group conversation could not open, so it starts a new one next time',
};

/** 直接展示提取出的供应商原因才讲得清「为什么失败」的失败码（AUTH 不会，供应商可能回显密钥）。 */
export const DETAIL_BEARING_CODES: Set<string> = new Set<string>([
  'INVALID_REQUEST',
  'BAD_REQUEST',
  'PI_AI_ERROR',
  'UNKNOWN',
  'SERVER',
  'UNSUPPORTED_CONTENT',
  'UNSUPPORTED_OPTION',
  'UNSUPPORTED_REASONING_EFFORT',
  'INVALID_CONFIG',
  'INVALID_REPLAY_STATE',
  'LOCAL_AGENT_ERROR',
  'LOCAL_AGENT_EXIT',
  'LOCAL_AGENT_MODEL',
  'LOCAL_AGENT_MODE',
  'LOCAL_AGENT_SESSION_LOST',
  'COORDINATION',
  'SESSION',
  'SESSION_RESET',
]);

// ---------------------------------------------------------------- 内部正则

// 重抛包裹：JS 异常类名是分类噪声，不是 stderr 源标记。
const CLASS_PREFIX: RegExp = new RegExp(
  '^(?:BadRequestError|AuthenticationError|PermissionDeniedError|NotFoundError|ConflictError|' +
  'UnprocessableEntityError|RateLimitError|InternalServerError|APIConnectionError|APIError|LlmError|Error)\\s*:\\s*', 'i');
// 载荷前的 HTTP 状态数字（"400: {...}"、"502 <html>…"）；状态本身是 host 记在 code 旁的事实。
const STATUS_PREFIX: RegExp = new RegExp('^(?:(?:HTTP\\s*)?\\d{3})(?::\\s*|\\s+)', 'i');
// 全大写下划线 token，可能带状态："INVALID_REQUEST 400: "。
const FOREIGN_PREFIX: RegExp = new RegExp('^([A-Z][A-Z0-9_]{2,})(?:\\s+(\\d{3}))?\\s*:\\s*');

const HOST_GUIDANCE_TAILS: RegExp[] = [
  new RegExp("(?:^|\\s+)Pick another model in the Bot's settings\\.?\\s*$", 'i'),
  new RegExp('(?:^|\\s+)Pick a permission preset for this Session\\.?\\s*$', 'i'),
];

// 截断/不透明 JSON 载荷无 message/msg/detail（如 opaque JSON）：绝不把原始 JSON 丢给 UI。
const RAW_JSON_PAYLOAD: RegExp =
  new RegExp('^(?:(?:HTTP\\s*)?\\d{3}(?::\\s*|\\s+))?(?:\\{|\\[(?:\\s*\\{|\\s*"|\\s*\\]))', 'i');

// 解释不了任何东西的通用噪声词（"400 Bad Request"、"Request failed"）。
export const GENERIC_NOISE_MESSAGE: RegExp = new RegExp(
  '^(?:(?:http\\s*)?\\d{3}(?:\\s*[:\\-\\u2013]\\s*|\\s+)?)?(?:bad request|invalid request|payload too large|' +
  'request entity too large|content too large|internal server error|bad gateway|service unavailable|' +
  'gateway timeout|forbidden|unauthorized|not found|too many requests|status code(?:\\s*\\(no body\\))?|' +
  'request failed|the model call failed|unknown error|error)\\.?$', 'i');

const HTML_TAG: RegExp = new RegExp('</?[a-z][a-z0-9-]*(?:\\s[^<>]*)?/?>', 'i');

// ---------------------------------------------------------------- 工具

function escapeRegExp(text: string): string {
  return text.replace(new RegExp('[.*+?^${}()|[\\]\\\\]', 'g'), '\\$&');
}

/** 取字典里的一项；`null` 视为缺失（与 Parse.ets 的 `at` 同语义）。 */
function at(map: Record<string, Object>, key: string): Object | undefined {
  const value = map[key] as Object | null;
  if (value === null) {
    return undefined;
  }
  return value as Object | undefined;
}

function asRecord(value: Object): Record<string, Object> {
  return value as Record<string, Object>;
}

function decodeJsonString(body: string): string {
  try {
    return JSON.parse('"' + body + '"') as string;
  } catch (error) {
    return body;
  }
}

function pickJsonReason(value: Object | undefined, depth: number): string {
  if (depth > 4 || value === undefined || value === null) {
    return '';
  }
  if (typeof value === 'string') {
    return (value as string).trim();
  }
  if (Array.isArray(value)) {
    const list = value as Object[];
    for (let i = 0; i < list.length; i += 1) {
      const picked = pickJsonReason(list[i], depth + 1);
      if (picked !== '') {
        return picked;
      }
    }
    return '';
  }
  if (typeof value !== 'object') {
    return '';
  }
  const rec = asRecord(value as Object);
  const errorVal = at(rec, 'error');
  if (errorVal !== undefined) {
    const nested = pickJsonReason(errorVal, depth + 1);
    if (nested !== '') {
      return nested;
    }
  }
  const errorsVal = at(rec, 'errors');
  if (Array.isArray(errorsVal)) {
    const nested = pickJsonReason(errorsVal as Object[], depth + 1);
    if (nested !== '') {
      return nested;
    }
  }
  const keys: string[] = ['message', 'msg', 'detail', 'error_description', 'reason'];
  for (let i = 0; i < keys.length; i += 1) {
    const v = at(rec, keys[i]);
    if (typeof v === 'string' && (v as string).trim() !== '') {
      return (v as string).trim();
    }
  }
  const codeVal = at(rec, 'code');
  const code = typeof codeVal === 'string' ? (codeVal as string).trim() : '';
  const typeVal = at(rec, 'type');
  const type = typeof typeVal === 'string' ? (typeVal as string).trim() : '';
  if (code !== '' && !new RegExp('^invalid_request_error$', 'i').test(code)) {
    return code;
  }
  if (type !== '' && !new RegExp('^(?:error|invalid_request_error)$', 'i').test(type)) {
    return type;
  }
  return '';
}

/** JSON 错误体里的简明原因；无可解析载荷时返回 ''（截断 JSON 仍能取到 message）。 */
export function jsonEmbeddedReason(text: string): string {
  const startMatch = new RegExp('[{\\[]').exec(text);
  const jsonStart = startMatch === null ? -1 : startMatch.index;
  if (jsonStart < 0 || (jsonStart > 0 && !new RegExp('[:\\s]$').test(text.slice(0, jsonStart)))) {
    return '';
  }
  const candidate = text.slice(jsonStart);
  try {
    const parsed = JSON.parse(candidate) as Object;
    return pickJsonReason(parsed, 0);
  } catch (error) {
    const match = new RegExp('"(?:message|msg|detail)"\\s*:\\s*"((?:[^"\\\\]|\\\\.)+)"').exec(candidate);
    if (match !== null) {
      return decodeJsonString(match[1]);
    }
    // host 在字符串中途截断：字符串永不闭合。完整转义仍解码，半个转义丢弃。
    const cut = new RegExp(
      '"(?:message|msg|detail)"\\s*:\\s*"((?:[^"\\\\]|\\\\(?:u[0-9a-fA-F]{4}|[^u]))*)(?:\\\\(?:u[0-9a-fA-F]{0,3})?)?$')
      .exec(candidate);
    if (cut === null) {
      return '';
    }
    const partial = decodeJsonString(cut[1]).trim();
    return partial === '' ? '' : partial + '…';
  }
}

/** 去掉 HTML 标签的可读文本；被截断一半的标签也丢弃。 */
function stripHtmlTags(text: string): string {
  return text.replace(new RegExp('<[^>]*>', 'g'), ' ')
    .replace(new RegExp('<[^>]*$'), ' ')
    .replace(new RegExp('\\s+', 'g'), ' ')
    .trim();
}

/** 网关错误页（nginx/Cloudflare 502/413）读其 title，无标题则读其正文；非 HTML 返 ''。 */
export function htmlEmbeddedReason(text: string): string {
  const startMatch = new RegExp('<(?:!doctype|html|head|body)\\b', 'i').exec(text);
  const start = startMatch === null ? -1 : startMatch.index;
  if (start < 0 || (start > 0 && !new RegExp('[:\\s]$').test(text.slice(0, start)))) {
    return '';
  }
  const page = text.slice(start);
  const titleMatch = new RegExp('<title[^>]*>([^<]+)<\\/title>', 'i').exec(page);
  if (titleMatch !== null && titleMatch[1].trim() !== '') {
    return titleMatch[1].trim();
  }
  return stripHtmlTags(page);
}

function structuredReason(text: string): string {
  const json = jsonEmbeddedReason(text);
  if (json !== '') {
    return json;
  }
  return htmlEmbeddedReason(text);
}

// 末尾的 request-id 注解属于「技术细节」，不进原因。
const REQUEST_ID_TAIL: RegExp =
  new RegExp('\\s*[(\\[]\\s*(?:request[-_ ]?id|x-request-id)\\s*[:=]\\s*[^\\])]+[)\\]]\\s*$', 'i');

function stripRequestId(text: string): string {
  return text.replace(REQUEST_ID_TAIL, '');
}

/** 解开内嵌载荷并剥离噪声前缀；`code` 是 host 已分类的失败码，重抛的副本是噪声。 */
export function extractEmbeddedReason(rawText: string, code: string | undefined): string {
  let text = rawText.trim();
  if (text === '') {
    return '';
  }
  const exactCode = code !== undefined && new RegExp('^[A-Z][A-Z0-9_]*$').test(code) ? code : undefined;
  for (let guard = 0; guard < 6 && text !== ''; guard += 1) {
    if (exactCode !== undefined) {
      const own = new RegExp('^' + escapeRegExp(exactCode) + '(?:\\s+\\d{3})?\\s*:\\s*').exec(text);
      if (own !== null) {
        text = text.slice(own[0].length).trim();
        continue;
      }
    }
    const direct = structuredReason(text);
    if (direct !== '') {
      text = direct;
      continue;
    }
    const status = STATUS_PREFIX.exec(text);
    if (status !== null) {
      // 光秃数字不足以判噪声：其后跟结构化载荷或噪声/外来链时才剥，句首像年份的数字保留。
      const rest = text.slice(status[0].length);
      if (structuredReason(rest) !== '' || CLASS_PREFIX.test(rest) || FOREIGN_PREFIX.test(rest) ||
        new RegExp('^\\s*<').test(rest)) {
        text = rest.trim();
        continue;
      }
    }
    const klass = CLASS_PREFIX.exec(text);
    if (klass !== null) {
      text = text.slice(klass[0].length).trim();
      continue;
    }
    const foreign = FOREIGN_PREFIX.exec(text);
    if (foreign !== null) {
      const rest = text.slice(foreign[0].length).trim();
      // 前缀带重抛状态（foreign[2]）或剩余可解为结构化载荷：token 是噪声；否则保留（CUDA: …）。
      if (foreign[2] !== undefined || structuredReason(rest) !== '') {
        text = rest;
        continue;
      }
    }
    break;
  }
  return stripRequestId(text.replace(new RegExp('\\s+', 'g'), ' ')).trim();
}

function dropHostGuidance(text: string): string {
  for (let i = 0; i < HOST_GUIDANCE_TAILS.length; i += 1) {
    const tail = HOST_GUIDANCE_TAILS[i];
    if (tail.test(text)) {
      return text.replace(tail, '').trim();
    }
  }
  return text;
}

/**
 * host 构造的本地 Agent 失败消息里的原因：包裹前缀原样保留，只解开内嵌 detail，
 * 去掉 host 指引尾（卡片自己给修法，本地化再加译版）。无包裹匹配返回 undefined，
 * 调用方回退到普通提取。
 */
export function extractLocalAgentDetail(message: string): string | undefined {
  const stripped = message.trim();
  for (let i = 0; i < LOCAL_AGENT_DETAIL_WRAPPERS.length; i += 1) {
    const pattern = LOCAL_AGENT_DETAIL_WRAPPERS[i];
    const match = pattern.exec(stripped);
    if (match === null) {
      continue;
    }
    const prefix = match[1];
    const inner = match[2];
    const innerExtract = extractEmbeddedReason(inner, undefined);
    let cleanedInner = dropHostGuidance(
      innerExtract !== '' ? innerExtract : inner.trim().replace(new RegExp('\\s+', 'g'), ' '));
    // stderr 尾部的零散标记读作正文。
    if (HTML_TAG.test(cleanedInner)) {
      cleanedInner = stripHtmlTags(cleanedInner);
    }
    // 无可读内容的载荷（不透明/截断 JSON）是卡片噪声：只留 host 摘要，去掉悬空冒号。
    // 方括号日志前缀是普通正文，原样保留。
    if (cleanedInner === '' || RAW_JSON_PAYLOAD.test(cleanedInner)) {
      return prefix.replace(new RegExp(':\\s*$'), '').trim();
    }
    return (prefix + cleanedInner).replace(new RegExp('\\s+', 'g'), ' ').trim();
  }
  return undefined;
}

/**
 * 一条失败消息的完整提取（web 端 `extractProviderReason` 的形状）：本地 Agent host 码先解包裹，
 * 其余直接解内嵌载荷。'' 表示没有可用原因。调用方应先本地化再套长度上限。
 *
 * @param max 长度上限；`EXTRACT_UNCAPPED`（-1）表示不截断（对应上游 `max: false`）。
 */
export function extractFailureReason(raw: string, code: string | undefined,
  max: number = PROVIDER_REASON_MAX): string {
  const text = raw.trim();
  if (text === '') {
    return '';
  }
  let extracted = '';
  if (code !== undefined && LOCAL_AGENT_HOST_REASON_CODES.has(code)) {
    const withoutCode = text.replace(new RegExp('^' + escapeRegExp(code) + '(?:\\s+\\d{3})?\\s*:\\s*'), '').trim();
    const detail = extractLocalAgentDetail(withoutCode);
    extracted = detail !== undefined ? detail : extractEmbeddedReason(withoutCode, code);
  } else {
    extracted = extractEmbeddedReason(text, code);
  }
  if (extracted === '' || RAW_JSON_PAYLOAD.test(extracted) || GENERIC_NOISE_MESSAGE.test(extracted) ||
    new RegExp('^\\d{3}\\s+status\\s+code\\b(?:\\s*\\(no body\\))?$', 'i').test(extracted)) {
    return '';
  }
  if (max >= 0 && extracted.length > max) {
    return extracted.slice(0, max - 1).trimEnd() + '…';
  }
  return extracted;
}

/**
 * auth 形失败（精确 AUTH、HTTP_401/403，或非内容策略的 401/403 状态）：绝不展示原始供应商消息，
 * 因为供应商可能回显 API Key。
 */
export function isAuthLikeFailure(code: string | undefined, status: number | undefined): boolean {
  if (code === 'AUTH' || code === 'HTTP_401' || code === 'HTTP_403') {
    return true;
  }
  if (code === 'CONTENT_POLICY' || code === 'CONTENT_REFUSED') {
    return false;
  }
  const numeric = Number(status);
  return numeric === 401 || numeric === 403;
}

/**
 * 把提取出的供应商原因直接展示在 UI 是否更清楚地解释错误。`message` 让「通常已说清」的错误码
 * 显示那条补充原因的单独消息：运行中的本地 Agent 被用户移除配置。
 */
export function shouldShowProviderReason(code: string | undefined, status: number | undefined,
  message: string | undefined): boolean {
  if (isAuthLikeFailure(code, status)) {
    return false;
  }
  if (code === undefined || code === '') {
    return true;
  }
  if (DETAIL_BEARING_CODES.has(code) || new RegExp('^HTTP_\\d{3}$').test(code)) {
    return true;
  }
  if (code === 'LOCAL_AGENT_MISSING') {
    return message !== undefined && LOCAL_AGENT_PROFILE_REMOVED.test(message.trim());
  }
  return FAILURE_SHORT_LABELS[code] === undefined;
}
