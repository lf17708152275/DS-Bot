// `data/api/` 的公共底座：错误类型、调用签名、注入环境。
//
// 边界（ADR-1 规则 1/2/4）：
// - api 层**不持有 RpcClient**，只拿 `ApiEnv` 里的两个函数，避免 TeamStore ↔ api 循环依赖；
// - api 方法只做三件事：拼 payload → 调用 → 转强类型。不缓存、不重试、不弹提示；
// - 错误一律 `ApiError`，`code` 透传 host 的 `error.code`。

import { TeamState } from '../Models';
import { LinkAbortSignal } from '../../link/Abort';

/** 所有 api 层错误的唯一类型。`code` 与 host 的 `error.code` 同名（如 `bot/not-found`）。 */
export class ApiError extends Error {
  code: string = '';
  /** host 回包 `error.details`（v0.4.12 起透传，如上传冲突的 `expectedOffset`）。 */
  details: Object | undefined = undefined;

  constructor(code: string, message: string) {
    super(message);
    this.code = code;
  }
}

/** 写操作的强类型回包：`value` + host 顺带回来的 `state`（省一次轮询）。 */
export class StateAnswer {
  value: Object = new Object();
  state: TeamState | undefined = undefined;
  /** 这次写发出时读用的代际（T022：旧代际应答作废）。 */
  askedGen: number = -1;
  /** 这次写发出时读用的 `since`（`-1` = 全量）。 */
  askedSince: number = -1;
}

/** 二进制调用的强类型回包（RN `link.ts` `callBinary` 的 `{ value, binary? }`）：
 *  JSON 结果 + 原始二进制 sidecar（零 base64，`bot/conflict` 的 `expectedOffset`
 *  等仍在 `value`/`ApiError.details` 里）。 */
export class BinaryAnswer {
  value: Object = new Object();
  binary: Uint8Array | undefined = undefined;
}

/** 只读调用：`(endpoint, payload) => value`。 */
export type RawCaller = (endpoint: string, payload: Object) => Promise<Object>;

/** 带 state 的写调用：`(endpoint, payload, state) => { value, state }`。 */
export type RawStateCaller = (endpoint: string, payload: Object, state: Object) => Promise<StateAnswer>;

/** 带二进制 sidecar 的调用（RN `link.ts` `callBinary`）：`(endpoint, payload, binary?, signal?) => { value, binary? }`。 */
export type RawBinaryCaller = (endpoint: string, payload: Object, binary: Uint8Array | undefined,
  signal: LinkAbortSignal | undefined) => Promise<BinaryAnswer>;

/** 由 TeamStore 注入；未注入 = 还没连上。 */
export class ApiEnv {
  call: RawCaller | undefined = undefined;
  callState: RawStateCaller | undefined = undefined;
  /** 二进制分块 RPC 帧调用（US3 上传管线），由 TeamStore 注入。 */
  callBinary: RawBinaryCaller | undefined = undefined;
  /** 写操作要给 host 带的 state 载荷（`since/avatars/live`），由 TeamStore 决定。 */
  stateProvider: (() => Object) | undefined = undefined;
  /** 写回包带了 state 时的落点（= `TeamStore.applyState`），返回是否采用。 */
  onState: ((state: TeamState, askedGen: number, askedSince: number) => boolean) | undefined = undefined;
  /** 写回包的 state 未被采用（旧代际 / 更低 revision）→ 触发一次全量重读。 */
  onStateRejected: (() => void) | undefined = undefined;
  /** 写回包没带 state → 仍需一次重读（对齐上游 PENDING_MUTATING / 乐观写）。 */
  onWriteNoState: ((endpoint: string) => void) | undefined = undefined;
}

/** 只读调用：`(endpoint, payload) => value`。 */
export async function callRead(env: ApiEnv, endpoint: string, payload: Object): Promise<Object> {
  const call = requireCaller(env);
  return call(endpoint, payload);
}

/** 写调用：带上 state，回包里的 state 立刻交给 `TeamStore.applyState`。 */
export async function callWrite(env: ApiEnv, endpoint: string, payload: Object): Promise<StateAnswer> {
  const callState = requireStateCaller(env);
  const answer = await callState(endpoint, payload, statePayloadOf(env));
  const apply = env.onState;
  if (answer.state !== undefined) {
    const applied = apply !== undefined
      ? apply(answer.state, answer.askedGen, answer.askedSince)
      : true;
    if (!applied) {
      const rejected = env.onStateRejected;
      if (rejected !== undefined) {
        rejected();
      }
    }
  } else {
    // 主机没顺带 state（写只改 pending 卡片等）：仍需一次重读。
    const noState = env.onWriteNoState;
    if (noState !== undefined) {
      noState(endpoint);
    }
  }
  return answer;
}

export function requireCaller(env: ApiEnv): RawCaller {
  const call = env.call;
  if (call === undefined) {
    throw new ApiError('link/offline', 'Not connected to the computer yet.');
  }
  return call;
}

export function requireStateCaller(env: ApiEnv): RawStateCaller {
  const callState = env.callState;
  if (callState === undefined) {
    throw new ApiError('link/offline', 'Not connected to the computer yet.');
  }
  return callState;
}

export function requireBinaryCaller(env: ApiEnv): RawBinaryCaller {
  const callBinary = env.callBinary;
  if (callBinary === undefined) {
    throw new ApiError('link/offline', 'Not connected to the computer yet.');
  }
  return callBinary;
}

/** 二进制分块 RPC 帧调用（RN `link.ts` `callBinary` 语义）：`value` + 可选二进制
 *  回包 sidecar。`BINARY_UNSUPPORTED`（host 不支持二进制链路）与 `link/offline`
 *  都以 `ApiError.code` 抛出，由 TeamStore 注入的实现负责。 */
export async function callBinary(env: ApiEnv, endpoint: string, payload: Object,
  binary: Uint8Array | undefined, signal: LinkAbortSignal | undefined): Promise<BinaryAnswer> {
  const call = requireBinaryCaller(env);
  return call(endpoint, payload, binary, signal);
}

/** 把任意抛出物收敛成 `ApiError`，保留 host 的 `code` 与 `details`。 */
export function asApiError(failure: Object): ApiError {
  if (failure instanceof ApiError) {
    return failure;
  }
  const rawCode = (failure as Record<string, Object>).code;
  const code = typeof rawCode === 'string' && rawCode.length > 0 ? (rawCode as string) : 'bot/error';
  const message = failure instanceof Error ? failure.message : 'The computer rejected the call.';
  const error = new ApiError(code, message);
  const rawDetails = (failure as Record<string, Object>).details;
  if (rawDetails !== undefined) {
    error.details = rawDetails;
  }
  return error;
}

/** `state` 端点/写回包里的 state 载荷（`since`/`avatars`/`live`），由 TeamStore 决定取值。 */
export class StatePayload {
  since: number = -1;
  avatars: string = 'ref';
  live: string | undefined = undefined;
}

export function statePayloadOf(env: ApiEnv): Object {
  const provider = env.stateProvider;
  if (provider === undefined) {
    const fallback = new StatePayload();
    fallback.since = -1;
    return fallback;
  }
  return provider();
}

// ---------------------------------------------------------------- 轻量取值（回包字段）

/** 读回包里的字符串字段；缺失返回 `''`。 */
export function fieldStr(raw: Object, key: string): string {
  const record = raw as Record<string, Object>;
  const value = record[key];
  if (typeof value === 'string') {
    return value as string;
  }
  return '';
}
