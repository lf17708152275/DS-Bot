// 失败原因文案（1:1 移植 RN v0.4.14 `mobile/src/ui/i18n.ts` 的
// `localAgentHostText` / `knownFailure` / `cardFailureReasonText` / `failureReasonText`，D-102）。
//
// 本地化数据：
//  - `LOCAL_AGENT_HOST_ZH`：逐条搬上游 `ds-bot/src/client/locales/zh.js:LOCAL_AGENT_HOST_ERRORS`
//    的正则表（`[RegExp, 模板]`）。
//  - `SHORT_LABEL_ZH`：把上游 ZH 字典里 `FAILURE_SHORT_LABELS` 的英文源串翻成中文（键 = 英文串）。
// en 一律回退到英文源串（与上游 `t()` 在 en 下的行为一致）。

import {
  EXTRACT_UNCAPPED,
  FAILURE_SHORT_LABELS,
  extractFailureReason,
  isAuthLikeFailure,
  LOCAL_AGENT_HOST_REASON_CODES,
  PROVIDER_REASON_MAX,
  shouldShowProviderReason,
} from './FailureReason';

/** 一条本地 Agent host 消息的中文本地化规则（正则 + 替换模板）。 */
export class HostRule {
  pattern: RegExp;
  template: string;

  constructor(pattern: RegExp, template: string) {
    this.pattern = pattern;
    this.template = template;
  }
}

/** 上游 `zh.js:LOCAL_AGENT_HOST_ERRORS` 的逐条搬运（顺序有意义）。 */
export const LOCAL_AGENT_HOST_ZH: HostRule[] = [
  new HostRule(
    new RegExp("^(.+?) did not switch to the model (.+?): ([\\s\\S]+?)(?:\\.\\s*Pick another model in the Bot's settings\\.?)?$"),
    '$1 无法切换模型 $2：$3。请在 Bot 设置中更换模型'),
  new HostRule(new RegExp('^(.+?) did not switch to the model (.+?)\\.?$'),
    '$1 无法切换模型 $2。请在 Bot 设置中更换模型'),
  new HostRule(
    new RegExp('^(.+?) did not switch to a (.+?) mode, so the turn did not start(?:\\.\\s*Pick a permission preset for this Session\\.?)?$'),
    '$1 无法切换到 $2 权限模式，本轮未启动。请为该会话选择权限预设'),
  new HostRule(new RegExp('^(.+?) could not start: ([\\s\\S]+)$'), '$1 启动失败：$2'),
  new HostRule(new RegExp('^(.+?) could not start\\.?$'), '$1 启动失败'),
  new HostRule(new RegExp('^(.+?) closed while starting\\.?$'), '$1 启动过程中意外退出'),
  new HostRule(new RegExp('^(.+?) session closed while opening\\.?$'), '$1 会话打开过程中意外关闭'),
  new HostRule(new RegExp('^(.+?) session closed before opening\\.?$'), '$1 会话尚未打开即已关闭'),
  new HostRule(new RegExp('^(.+?) session closed before MCP started\\.?$'), '$1 会话在 MCP 启动前已关闭'),
  new HostRule(new RegExp('^(.+?) session closed while (?:claiming|starting) MCP\\.?$'),
    '$1 会话在启动 MCP 时意外关闭'),
  new HostRule(new RegExp('^the (.+?) session closed before its prompt was sent\\.?$', 'i'),
    '$1 会话在发送提示词前已关闭'),
  new HostRule(new RegExp('^the session closed\\.?$', 'i'), '会话已关闭'),
  new HostRule(new RegExp('^(.+?) session closed\\.?$'), '$1 会话已关闭'),
  new HostRule(new RegExp('^(.+?) worker is closed\\.?$'), '$1 进程已关闭'),
  new HostRule(new RegExp('^(.+?) stalled: no activity before the local-agent idle timeout\\.?$'),
    '$1 长时间无响应，已空闲超时'),
  new HostRule(new RegExp('^(.+?) stopped reading input: ([\\s\\S]+)$'), '$1 停止读取输入：$2'),
  new HostRule(new RegExp('^(.+?) stopped reading input\\.?$'), '$1 停止读取输入'),
  new HostRule(new RegExp('^(.+?) stopped: the local agent configuration changed\\.?$'),
    '$1 已停止：运行中修改了本地 Agent 配置'),
  new HostRule(new RegExp('^(.+?) stopped: the local agent profile was removed\\.?$'),
    '$1 已停止：运行中移除了本地 Agent 配置'),
  new HostRule(new RegExp('^(.+?) stopped: the account on this route changed\\.?$'),
    '$1 已停止：运行中切换了该线路的账号'),
  new HostRule(new RegExp('^(.+?) permission mode changed repeatedly while opening\\.?$'),
    '$1 打开过程中权限模式反复变更'),
  new HostRule(new RegExp('^(.+?) stdin is closed\\.?$'), '$1 输入通道已关闭'),
  new HostRule(new RegExp('^(.+?) exited while cancelling\\.?$'), '$1 取消过程中意外退出'),
  new HostRule(new RegExp('^(.+?) exited with code ([^:]+): ([\\s\\S]+)$'), '$1 意外退出（退出码 $2）：$3'),
  new HostRule(new RegExp('^(.+?) exited with code ([^:]+?)\\.?$'), '$1 意外退出（退出码 $2）'),
  new HostRule(new RegExp('^(.+?) exited on ([^:]+): ([\\s\\S]+)$'), '$1 意外退出（$2）：$3'),
  new HostRule(new RegExp('^(.+?) exited on ([^:]+?)\\.?$'), '$1 意外退出（$2）'),
  new HostRule(new RegExp('^(.+?) exited \\(([^)]+)\\): ([\\s\\S]+)$'), '$1 意外退出（$2）：$3'),
  new HostRule(new RegExp('^(.+?) exited \\(([^)]+)\\)\\.?$'), '$1 意外退出（$2）'),
  new HostRule(new RegExp('^(.+?) exited: ([\\s\\S]+)$'), '$1 意外退出：$2'),
  new HostRule(new RegExp('^(.+?) exited\\.?$'), '$1 意外退出'),
  new HostRule(new RegExp('^(.+?) no longer has this conversation\\.?$'), '$1 中已找不到这段对话'),
  new HostRule(new RegExp('^(.+?) did not acknowledge (?:cancel|interrupt) in time\\.?$'),
    '$1 未及时响应中断请求'),
  new HostRule(new RegExp('^(.+?) previous turn start timed out\\.?$'), '$1 上一轮启动超时'),
  new HostRule(new RegExp('^the saved local agent session could not be resumed(?: for maintenance)?\\.?$', 'i'),
    '无法恢复已保存的本地 Agent 会话'),
];

/** `FAILURE_SHORT_LABELS` 的英文源串 → 中文（键 = 上游英文 label；缺键回退英文）。 */
export const SHORT_LABEL_ZH: Record<string, string> = {
  'The model has no API key': '模型还没有 API Key',
  'The API key is not in the right format': 'API Key 格式不对',
  'The API key was rejected': 'API 密钥无效',
  'The model service blocked the content': '模型服务的内容审核拦截了这条内容',
  'The model service refused the content': '模型服务因内容安全拒绝了这条请求',
  'The model service blocked this input': '模型服务拦截了这次输入',
  'The account is out of quota': '账户额度已用尽',
  'The DeepSeek account needs a sign-in': 'DeepSeek 账号需要登录',
  'The DeepSeek account is signed out': 'DeepSeek 账号已退出登录',
  'The DeepSeek account sign-in has expired': 'DeepSeek 账号的登录失效了',
  'Too many requests to the model': '模型请求太频繁',
  'The conversation is too long for the model': '对话太长，超出模型上限',
  'The request is too large for the model service': '请求体积过大，超出模型服务限制',
  'The conversation history has an incomplete tool call': '对话历史里的工具调用记录不完整',
  'The local agent session could not be resumed': '本地 Agent 会话无法恢复',
  'The local agent is not available': '本地 Agent 不可用',
  'The local agent needs a sign-in': '本地 Agent 需要登录',
  'The local agent is out of quota': '本地 Agent 额度已用尽',
  'The local agent is busy right now': '本地 Agent 正忙',
  'The local agent closed unexpectedly': '本地 Agent 意外退出',
  'The local agent failed': '本地 Agent 出错',
  'The local agent could not switch to that model': '本地 Agent 无法切换该模型',
  'The local agent could not switch permission mode': '本地 Agent 无法切换权限模式',
  'The model service refused the request': '模型服务拒绝了请求',
  'The model service failed': '模型服务出错',
  'The model service this Bot is set to no longer exists': '这个 Bot 使用的模型服务已不存在',
  'This model is unavailable or not found': '这个模型不存在或当前不可用',
  'This model is not supported by the provider': '当前服务商不支持这个模型',
  'This model does not support part of the message': '当前模型不支持这条消息里的部分内容',
  'This model does not support one of the request settings': '当前模型不支持某项请求参数',
  'This model does not support the chosen thinking level': '当前模型不支持所选的思考档位',
  'The model returned an empty reply': '模型返回了空回复',
  'The connection closed before the model finished': '模型还没答完连接就断开了',
  'The model returned an unreadable reply': '模型返回的内容无法解析',
  'The conversation history could not be replayed': '对话历史无法恢复',
  'The model configuration is invalid': '模型配置有误',
  'DS Bot needs to be updated to use this model service': '需要更新 DS Bot 才能使用这个模型服务',
  'The model took too long to answer': '模型响应超时',
  'Could not reach the model service': '连不上模型服务',
  'DeepSeek Harness stopped before this turn finished': 'DeepSeek Harness 中断，本轮未完成',
  'The conversation could not be compacted for the model switch': '切换模型时无法压缩对话',
  'Paused to prevent a repeating loop': '已自动暂停以防重复循环',
  'Paused after repeated automatic part switches': '连续多次自动换段后已暂停',
  'The team coordination service hit an error': '团队协调服务出错',
  'Its group conversation could not open': '群聊会话无法打开',
  'Its group conversation could not open, so it starts a new one next time': '群聊会话无法打开，下次将新建会话',
};

function isZhLang(lang: string): boolean {
  return lang !== 'en';
}

/** 上游 `autospaced`：中文字与拉丁字母/数字之间补一个空格（Rn 无 CSS text-autospace）。 */
function autospaced(text: string): string {
  return text.replace(new RegExp('([\\u4e00-\\u9fff])([A-Za-z0-9])', 'g'), '$1 $2')
    .replace(new RegExp('([A-Za-z0-9])([\\u4e00-\\u9fff])', 'g'), '$1 $2');
}

// 已以句号结尾的 detail 在本地化指引跟随时不能打印双句号（上游 `joinLocalizedSentence`）。
function joinLocalizedSentence(text: string): string {
  return text.replace(new RegExp('[.。]+\\s*(?=[请請])', 'g'), '。').replace(new RegExp('。。+', 'g'), '。');
}

/** 本地 Agent host 失败消息走上游本地 Agent 中文规则，未知原因原样回退。 */
export function localAgentHostText(message: string, lang: string = 'zh'): string {
  if (message === '' || !isZhLang(lang)) {
    return message;
  }
  const trimmed = message.trim();
  for (let i = 0; i < LOCAL_AGENT_HOST_ZH.length; i += 1) {
    const rule = LOCAL_AGENT_HOST_ZH[i];
    if (rule.pattern.test(trimmed)) {
      return joinLocalizedSentence(trimmed.replace(rule.pattern, rule.template));
    }
  }
  return message;
}

/** 已知失败码的短词（共享上游 `FAILURE_SHORT_LABELS`）；未知码返回 undefined。 */
export function knownFailure(code: string | undefined, lang: string = 'zh'): string | undefined {
  if (code === undefined) {
    return undefined;
  }
  const label = FAILURE_SHORT_LABELS[code];
  if (label === undefined) {
    return undefined;
  }
  if (!isZhLang(lang)) {
    return label;
  }
  const zh = SHORT_LABEL_ZH[label];
  return autospaced(zh !== undefined ? zh : label);
}

/**
 * 失败/卡死卡标题下多出的那行原因：仅当 `shouldShowProviderReason` 认为上游 message 补充了
 * 标题才显示（QUOTA、RATE_LIMIT、LOCAL_AGENT_SIGNIN、普通 MISSING、auth 形失败一律隐藏）。
 * `lang` 缺省 zh（与上游手机端默认一致）。
 */
export function cardFailureReasonText(message: string | undefined, code: string | undefined,
  status: number | undefined = undefined, lang: string = 'zh'): string {
  if (!shouldShowProviderReason(code, status, message)) {
    return '';
  }
  if (message === undefined || message.trim() === '') {
    return '';
  }
  const extracted = extractFailureReason(message, code, EXTRACT_UNCAPPED);
  if (extracted === '') {
    return '';
  }
  const localized = isZhLang(lang) && code !== undefined && LOCAL_AGENT_HOST_REASON_CODES.has(code)
    ? localAgentHostText(extracted, lang)
    : extracted;
  return localized.length > PROVIDER_REASON_MAX
    ? localized.slice(0, PROVIDER_REASON_MAX - 1).trimEnd() + '…'
    : localized;
}

/**
 * 群回合失败行所说的原因：优先用「提取/本地化后的 detail」（在 `shouldShowProviderReason` 放行时），
 * 否则回退到错误码的本地化短标签（auth 形失败用 AUTH 标签、绝不泄露密钥；已知码如
 * RATE_LIMIT/NO_ADAPTER/SERVER 用其标签），这样通用噪声或空文本也不会让用户没有原因或看到裸码。
 */
export function failureReasonText(text: string | undefined, code: string | undefined,
  status: number | undefined = undefined, lang: string = 'zh'): string {
  const detail = cardFailureReasonText(text, code, status, lang);
  if (detail !== '') {
    return detail;
  }
  if (isAuthLikeFailure(code, status)) {
    const authLabel = knownFailure('AUTH', lang);
    return authLabel !== undefined ? authLabel : '';
  }
  const short = knownFailure(code, lang);
  if (short !== undefined) {
    return short;
  }
  return code !== undefined && code.trim() !== '' ? code : '';
}
