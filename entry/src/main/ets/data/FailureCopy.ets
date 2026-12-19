// 失败文案与恢复动作（1:1 移植 RN v0.4.14 `mobile/src/screens/chat/failure-copy.ts`）。
//
// 文案取上游 `t()` 在 zh 下的实际渲染值（Node 直跑生成期望值）。`status <= 0` 视同
// 上游的 undefined（host 的 HTTP 状态恒为正；本地模型 BotBlocked.status 缺省 0）。

import { canCallEndpoint } from '../common/Permissions';
import { BotBlocked, BotFailure } from './Models';

/** 失败卡能带的可执行动作集合（`blockedActions` 的结果）。 */
export class BlockedActions {
  key: boolean = false;
  topUp: boolean = false;
  newPart: boolean = false;
  keyLabel: string = '';
}

/** 失败卡上的两个按钮（`failureCardActions`）。 */
export class FailureCardActions {
  modelFix: boolean = false;
  resume: boolean = false;
}

/** 当前会话这一段的失败（`currentChatFailure` 的返回）。 */
export class ChatFailure {
  code: string = '';
  message: string = '';
  provider: string = '';
  status: number = 0;
  hasStatus: boolean = false;
}

function hasStatus(status: number | undefined): boolean {
  return status !== undefined && status > 0;
}

/** 错误码 → 用户可读文案（含原因与下一步）。 */
export function failureText(code: string, name: string, provider: string, status: number | undefined,
  canContinue: boolean = true): string {
  const providerText = provider.length > 0 ? provider : '模型服务';
  switch (code) {
    case 'MISSING_CREDENTIAL':
      return `${name} 用的模型还没有 API Key。`;
    case 'INVALID_CREDENTIAL':
      return '这个 API Key 的格式不对。';
    case 'AUTH':
      return hasStatus(status) ? `${providerText} 不接受现在的 API Key（${status as number}）。`
        : `${providerText} 不接受现在的 API Key。`;
    case 'CONTENT_POLICY':
      return hasStatus(status)
        ? `${providerText} 的内容审核拦截了这次请求（${status as number}）。问题不在 API Key；请修改输入内容或新开一个对话。`
        : `${providerText} 的内容审核拦截了这次请求。问题不在 API Key；请修改输入内容或新开一个对话。`;
    case 'CONTENT_REFUSED':
      return hasStatus(status)
        ? `${providerText} 因内容安全策略拒绝了这次请求（${status as number}）。请修改输入内容或新开一个对话。`
        : `${providerText} 因内容安全策略拒绝了这次请求。请修改输入内容或新开一个对话。`;
    case 'INPUT_CONTENT_BLOCKED':
      return '模型服务拦截了这次输入。';
    case 'QUOTA':
      return hasStatus(status) ? `${providerText} 的余额或额度不够了（${status as number}）。`
        : `${providerText} 的余额或额度不够了。`;
    case 'ACCOUNT_QUOTA':
      return 'DeepSeek 账号余额不足。';
    case 'ACCOUNT_SIGN_IN_REQUIRED':
    case 'ACCOUNT_SIGNED_OUT':
    case 'ACCOUNT_TOKEN_INVALID':
      return 'DeepSeek 账号的登录失效了。';
    case 'TRANSPORT':
    case 'TIMEOUT':
      return '连不上模型服务。';
    case 'RATE_LIMIT':
      return hasStatus(status) ? `请求太频繁（${status as number}）。稍等片刻再重试。`
        : '请求太频繁，稍等一会儿再试。';
    case 'SERVER':
      return hasStatus(status) ? `${providerText} 出错了（${status as number}）。` : '模型服务出错了。';
    case 'INVALID_REQUEST':
    case 'BAD_REQUEST':
      return hasStatus(status) ? `${providerText} 拒绝了这次请求（${status as number}）。` : '模型服务拒绝了请求。';
    case 'INTERRUPTED':
      return 'DeepSeek Harness 中断，本轮未能完成。';
    case 'CONTEXT_WINDOW_EXCEEDED':
      return '这段对话已超出上下文窗口。换到新的一段即可继续。';
    case 'IMAGE_REQUEST_TOO_LARGE':
      return `图片超出 ${providerText} 限制。请发送更小的图片或切换模型。`;
    case 'REQUEST_TOO_LARGE':
      return hasStatus(status)
        ? `${providerText} 因请求体积过大拒绝了这次请求（${status as number}）。换到新的一段或减少发送内容再试。`
        : `这次请求体积过大，超出了 ${providerText} 的限制。换到新的一段或减少发送内容再试。`;
    case 'TOOL_HISTORY_INVALID':
      return '这段对话的历史里留有不完整的工具调用记录。换到新的一段即可继续。';
    case 'INVALID_REPLAY_STATE':
      return '对话历史无法恢复，换到新的一段即可继续。';
    case 'UNKNOWN_MODEL':
      return '这个模型不存在或当前不可用。换个模型试试。';
    case 'MODEL_UNSUPPORTED':
      return `${providerText} 不支持这个模型。换个模型试试。`;
    case 'UNSUPPORTED_CONTENT':
      return '当前模型不支持这条消息里的部分内容（如图片或附件）。';
    case 'UNSUPPORTED_OPTION':
      return '当前模型不支持当前的某项请求设置。';
    case 'UNSUPPORTED_REASONING_EFFORT':
      return '当前模型不支持所选的思考档位。';
    case 'EMPTY_RESPONSE':
      return '模型返回了空回复。再试一次。';
    case 'STREAM_CLOSED':
      return '模型还没答完连接就断开了。再试一次。';
    case 'INVALID_TOOL_ARGUMENTS':
    case 'MALFORMED_RESPONSE':
      return '模型返回的内容无法解析。再试一次。';
    case 'INVALID_CONFIG':
      return '模型配置有误。检查模型设置，或换个模型。';
    case 'CLIENT_UPGRADE_REQUIRED':
      return '需要更新 DS Bot 才能使用这个模型服务。';
    case 'LOCAL_AGENT_MISSING':
      return '本地 Agent 不可用，请检查安装状态或换个模型。';
    case 'LOCAL_AGENT_SIGNIN':
      return '本地 Agent 需要先登录才能运行。';
    case 'LOCAL_AGENT_QUOTA':
      return '本地 Agent 额度已用尽。';
    case 'LOCAL_AGENT_BUSY':
      return '本地 Agent 正忙，请稍后重试。';
    case 'LOCAL_AGENT_EXIT':
      return '本地 Agent 意外退出，请重试。';
    case 'LOCAL_AGENT_ERROR':
      return '本地 Agent 运行出错。';
    case 'LOCAL_AGENT_MODEL':
      return '本地 Agent 无法切换该模型，请换个模型试试。';
    case 'LOCAL_AGENT_MODE':
      return '本地 Agent 无法切换到所选权限模式。';
    case 'LOCAL_AGENT_SESSION_LOST':
      return '本地 Agent 会话无法恢复';
    case 'NO_ADAPTER':
      return '这个 Bot 使用的模型服务已不存在';
    case 'MODEL_SWITCH_COMPACTION_FAILED':
      return '无法为这个模型压缩对话。请重试或选择其他模型。';
    case 'TURN_PAUSED_LOOP':
      return canContinue
        ? `${name} 的工具调用连续失败或重复循环，已自动暂停。回复指导或点击「继续」。`
        : `${name} 的工具调用连续失败或重复循环，已自动暂停。回复指导即可继续。`;
    case 'TURN_PAUSED_SWITCH_LIMIT':
      return canContinue
        ? `${name} 已连续多次自动换段仍未结束，已自动暂停。回复指导或点击「继续」。`
        : `${name} 已连续多次自动换段仍未结束，已自动暂停。回复指导即可继续。`;
    default:
      return '本轮执行失败。';
  }
}

// 需要「换到新的一段」才算修复的错误码。
const NEW_PART_CODES: Set<string> = new Set<string>([
  'CONTEXT_WINDOW_EXCEEDED',
  'REQUEST_TOO_LARGE',
  'INPUT_CONTENT_BLOCKED',
  'TOOL_HISTORY_INVALID',
  'INVALID_REPLAY_STATE'
]);

/** 卡死卡出哪些按钮（`blockedActions`；`provider` 参数保留上游签名，判定用 blocked 自身）。 */
export function blockedActions(code: string, provider: string): BlockedActions {
  const out = new BlockedActions();
  out.key = code === 'MISSING_CREDENTIAL' || code === 'INVALID_CREDENTIAL' || code === 'AUTH';
  out.topUp = (code === 'QUOTA' && provider === 'deepseek-official') || code === 'ACCOUNT_QUOTA';
  out.newPart = NEW_PART_CODES.has(code);
  out.keyLabel = code === 'MISSING_CREDENTIAL' ? '填入 API Key' : '重新填 Key';
  return out;
}

// 换模型就能修的失败（对齐 turn-error.js fixesFor 里与模型相关的条目）。
const MODEL_FIX_CODES: Set<string> = new Set<string>([
  'NO_ADAPTER', 'UNKNOWN_MODEL', 'MODEL_UNSUPPORTED', 'UNSUPPORTED_CONTENT',
  'UNSUPPORTED_REASONING_EFFORT', 'UNSUPPORTED_OPTION', 'INVALID_CONFIG',
  'MODEL_SWITCH_COMPACTION_FAILED', 'LOCAL_AGENT_MISSING', 'LOCAL_AGENT_MODEL',
  'LOCAL_AGENT_MODE', 'LOCAL_AGENT_SIGNIN', 'LOCAL_AGENT_QUOTA'
]);

/** 这个错误码是否「换个模型」即可修（`offersModelFix`）。 */
export function offersModelFix(code: string): boolean {
  return code.length > 0 && MODEL_FIX_CODES.has(code);
}

const PAUSED_CODES: Set<string> = new Set<string>(['TURN_PAUSED_LOOP', 'TURN_PAUSED_SWITCH_LIMIT']);

/** 失败卡上的按钮（`failureCardActions`）：换模型 / 继续（暂停段且本平台可调用 resume）。 */
export function failureCardActions(code: string, platformOs: string): FailureCardActions {
  const out = new FailureCardActions();
  out.modelFix = offersModelFix(code);
  out.resume = code.length > 0 && PAUSED_CODES.has(code) && canCallEndpoint('resume', platformOs);
  return out;
}

// 同一失败的两次记录（rememberFailure + blockBot）时间戳相差不超过 2s。
const SAME_FAILURE_MS: number = 2000;

function failureOfBlock(failure: BotFailure | undefined, blocked: BotBlocked | undefined): boolean {
  if (failure === undefined || blocked === undefined || failure.code !== blocked.code) {
    return false;
  }
  // 老主机不盖时间戳（0）：同码即视为同一次失败。
  if (failure.at <= 0 || blocked.at <= 0) {
    return true;
  }
  return Math.abs(blocked.at - failure.at) <= SAME_FAILURE_MS;
}

/** `bot.blocked` 报告的那次失败的上游 message；被同段更新失败替换后返回 undefined。 */
export function blockedFailureMessage(blocked: BotBlocked | undefined,
  failures: Map<string, BotFailure> | undefined): string | undefined {
  if (blocked === undefined || blocked.sessionId === undefined) {
    return undefined;
  }
  const failure = failures === undefined ? undefined : failures.get(blocked.sessionId);
  return failureOfBlock(failure, blocked) ? (failure as BotFailure).message : undefined;
}

/**
 * 当前会话这一段的失败（`currentChatFailure`）：按 part 取，被更晚的回合取代的不算，
 * `bot.blocked` 已报告的那次不重复成第二张卡；页面停留在旧一段时（hostSessionId 不一致）返回空。
 */
export function currentChatFailure(failures: Map<string, BotFailure> | undefined, sessionId: string,
  latestTurn: number | undefined, blocked: BotBlocked | undefined,
  hostSessionId: string | undefined): ChatFailure | undefined {
  if (hostSessionId !== undefined && hostSessionId.length > 0 && hostSessionId !== sessionId) {
    return undefined;
  }
  if (failures === undefined) {
    return undefined;
  }
  const candidates: BotFailure[] = [];
  failures.forEach((failure: BotFailure, partSessionId: string) => {
    if (failure.code.length === 0) {
      return;
    }
    if (partSessionId !== sessionId) {
      return;
    }
    if (blocked !== undefined && blocked.sessionId !== undefined &&
      partSessionId === blocked.sessionId && failureOfBlock(failure, blocked)) {
      return;
    }
    const turn = failure.turn;
    if (turn >= 1 && latestTurn !== undefined && latestTurn > turn) {
      return;
    }
    candidates.push(failure);
  });
  if (candidates.length === 0) {
    return undefined;
  }
  let chosen = candidates[0];
  for (let i = 1; i < candidates.length; i += 1) {
    if (candidates[i].at > chosen.at) {
      chosen = candidates[i];
    }
  }
  const out = new ChatFailure();
  out.code = chosen.code;
  out.message = chosen.message;
  out.provider = chosen.provider;
  return out;
}
