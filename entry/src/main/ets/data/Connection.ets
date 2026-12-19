// 加密链路 + 端点调用信封（L2）。
//
// v0.4.12 对齐 `mobile/src/connection.ts`：
// - `openLink` 第四参 `OpenLinkOptions{signal?, handshakeTimeoutMs?}`：abort 立即
//   中止在途拨号（新拨号接管时旧拨号立刻作废）；
// - Cloud 账号 JWT 接缝（`data/CloudAuth.ets`）：`canSendCloudTokenToRelay` →
//   `loadCloudSession` → `resolveRelayTokenIssuer` → `getCloudAccessToken`，
//   `ACCOUNT_AUTH_EXPIRED` 时 `forceRefresh` 重试一次，`isAccountAuthError` 时
//   `invalidateRelayAuthInfo`；
// - `validServer` 用 WHATWG URL 解析（`ws:`/`wss:` 且 host 非空），不再是前缀判定；
// - 移除 `bot.hello` 探测（RN `openLink` 无探测）；
// - `callBot`/`callBotBinary`/`callBotState` 传播 `error.details`。
//
// Batch 0 收缩保持不变：`parseTeamState` 在 `data/Parse.ets`，本文件只留
// `openLink` / `callBot` / `callBotBinary` / `callBotState` / `ConnectionError`。
//
// v0.4.14 握手补充（T007）：`hello` 的**回包**不在这里解析。电脑端在
// `bot` 通道返回 `{ api, capabilities, boot, seq, revision?, readOnly?, memory? }`，
// 由 `data/api/TeamApi.ets:hello()` → `data/Parse.ets:parseHello` 强类型化，
// `data/TeamStore.ets` 记录 `hostBoot` / 最新 `revision`，断链时随 `resetState` 清理。
// 本文件发出的 `HandshakeHello`（name / pairingCode）与 v0.4.12 一致，无需改动。
//
// T022（v0.4.14 同步可靠性）：写请求的**串行队列与代际**都在 `data/TeamStore.ets`
// （`callRawState` 按端点排队、`Rpc.callWrite` 用 `askedGen/askedSince` 决定是否采用）。
// 本文件仍是「一封信 = 一次 `bot` RPC」的纯传输，`callBotState` 负责把回包 `state`
// 解析成强类型 `TeamState`；协议信封无字段变化。

import { RpcClient, RpcOptions } from '../link/RpcClient';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { url } from '@kit.ArkTS';
import { RelayTransport, RelayTransportOptions } from '../link/RelayTransport';
import { SecureTransport } from '../link/SecureTransport';
import { HandshakeHello } from '../link/SecureTransport';
import { LinkAbortSignal } from '../link/Abort';
import { DeviceIdentity, SavedComputer } from './Models';
import { deviceLabel } from '../common/DeviceName';
import { parseTeamState } from './Parse';
import { ApiError, BinaryAnswer, StateAnswer } from './api/Rpc';
import {
  canSendCloudTokenToRelay,
  getCloudAccessToken,
  invalidateRelayAuthInfo,
  isAccountAuthError,
  loadCloudSession,
  resolveRelayTokenIssuer,
  ResolveRelayTokenIssuerOptions
} from './CloudAuth';

/** 链路级错误：继承 `ApiError`，api 层与页面可以统一按 `code` 处理。 */
export class ConnectionError extends ApiError {
  constructor(code: string, message: string, details?: Object) {
    super(code, message);
    if (details !== undefined) {
      this.details = details;
    }
  }
}

interface RawBotError {
  code?: string;
  message?: string;
  details?: Object;
}

interface BotEnvelope {
  ok?: boolean;
  value?: Object;
  error?: RawBotError;
  state?: Object;
}

interface BotParams {
  endpoint: string;
  payload: Object;
}

interface BotStateParams {
  endpoint: string;
  payload: Object;
  state: Object;
}

/** `openLink` 的可选项（RN `OpenLinkOptions`）。 */
export class OpenLinkOptions {
  /** 中止在途拨号：新拨号接管时立刻作废旧拨号。 */
  signal?: LinkAbortSignal;
  /** 两段握手（Relay 控制信道 + 与电脑的加密握手）各自的超时；缺省保持 10s。 */
  handshakeTimeoutMs?: number;
}

function botErrorOf(envelope: BotEnvelope): ConnectionError {
  const error = envelope.error;
  return new ConnectionError(error?.code ?? 'BOT_ERROR',
    error?.message ?? 'The computer rejected the call.', error?.details);
}

function validServer(server: string): boolean {
  let parsed: url.URL | undefined = undefined;
  try {
    parsed = url.URL.parseURL(server);
  } catch (error) {
    return false;
  }
  if (parsed === undefined) {
    return false;
  }
  return (parsed.protocol === 'ws:' || parsed.protocol === 'wss:') && parsed.host.length > 0;
}

/** Opens the encrypted link to the computer. The pairing code goes only with the first connection. */
export async function openLink(computer: SavedComputer, identity: DeviceIdentity, pairingCode?: string,
  options: OpenLinkOptions = new OpenLinkOptions()): Promise<RpcClient> {
  const signal = options.signal;
  const handshakeTimeoutMs = options.handshakeTimeoutMs;
  const throwIfAborted = (): void => {
    if (signal !== undefined && signal.aborted) {
      throw new ConnectionError('LINK_ABORTED', 'Link dial aborted');
    }
  };
  throwIfAborted();
  if (!validServer(computer.server)) {
    throw new ConnectionError('SERVER_UNREACHABLE', 'Invalid relay server address');
  }
  const allowCloudToken = canSendCloudTokenToRelay(computer.server);
  const connectWith = async (forceRefresh: boolean): Promise<RpcClient> => {
    throwIfAborted();
    const session = allowCloudToken ? await loadCloudSession() : null;
    throwIfAborted();
    let expectedIssuer: string | null = null;
    if (session !== null) {
      const issuerOptions = new ResolveRelayTokenIssuerOptions();
      issuerOptions.bypassCache = forceRefresh;
      issuerOptions.sessionIssuer = session.issuer;
      if (signal !== undefined) {
        issuerOptions.signal = signal;
      }
      expectedIssuer = await resolveRelayTokenIssuer(computer.server, issuerOptions);
    }
    throwIfAborted();
    const relayOptions = new RelayTransportOptions();
    relayOptions.deviceId = identity.deviceId;
    relayOptions.identityKey = identity.publicKey;
    relayOptions.accessToken = identity.accessToken;
    relayOptions.targetDeviceId = computer.hostDeviceId;
    // Gateway 和 DirectHostLink 25s 一拍（75s 超时），watchdog 静默阈值放到一拍之后，
    // 空闲蜂窝/VPN 链路不做无谓探测。
    relayOptions.watchdogSilenceMs = 30000;
    relayOptions.probeTimeoutMs = 15000;
    if (handshakeTimeoutMs !== undefined) {
      relayOptions.handshakeTimeoutMs = handshakeTimeoutMs;
    }
    if (expectedIssuer !== null) {
      const issuer: string = expectedIssuer;
      relayOptions.getAccountToken = (): string | undefined | Promise<string | undefined> =>
        getCloudAccessToken(issuer, forceRefresh);
    }
    const relay = new RelayTransport(computer.server, relayOptions);
    const hello: HandshakeHello = {};
    // 客户端标识：`<品牌> <型号代码> - <市场名称>`（如 `HUAWEI SGT-AL10 - HUAWEI Mate 80`），
    // 电脑端「设备」列表里显示的就是它。口径与兜底见 `common/DeviceName.ets`。
    hello.name = deviceLabel();
    // 电脑端「设备」列表显示的就是这个串，出门前记一条，排查配对后名字不对时有据可查。
    hilog.info(0x4453, 'DSBot', 'hello.name=%{public}s', hello.name);
    if (pairingCode !== undefined) {
      hello.pairingCode = pairingCode;
    }
    const secure = new SecureTransport(
      relay,
      { deviceId: identity.deviceId, publicKey: identity.publicKey, privateKey: identity.privateKey },
      { deviceId: computer.hostDeviceId, identityKey: computer.hostKey },
      hello,
      handshakeTimeoutMs ?? 10000
    );
    const client = new RpcClient(secure);
    const onAbort = (): void => {
      client.close().catch((): boolean => false);
    };
    if (signal !== undefined) {
      if (signal.aborted) {
        onAbort();
        throwIfAborted();
      }
      signal.addEventListener(onAbort);
    }
    try {
      await client.connect();
      if (signal !== undefined && signal.aborted) {
        await client.close().catch((): boolean => false);
        throwIfAborted();
      }
      return client;
    } finally {
      if (signal !== undefined) {
        signal.removeEventListener(onAbort);
      }
    }
  };
  try {
    return await connectWith(false);
  } catch (failure) {
    // catch 参数是任意类型，统一收敛成 Error 再判定/重抛。
    const failureError: Error = failure instanceof Error ? failure
      : new ConnectionError('SERVER_UNREACHABLE', 'The link could not be opened.');
    if (signal !== undefined && signal.aborted) {
      throw failureError;
    }
    if (isAccountAuthError(failureError as Object)) {
      invalidateRelayAuthInfo(computer.server);
    }
    const rawCode = (failureError as Object as Record<string, Object>).code;
    if (rawCode === 'ACCOUNT_AUTH_EXPIRED') {
      return connectWith(true);
    }
    throw failureError;
  }
}

/** Calls one DS Bot endpoint on the computer, the same one its window calls. */
export async function callBot<T>(client: RpcClient, endpoint: string, payload: Object = new Object()): Promise<T> {
  const params: BotParams = { endpoint: endpoint, payload: payload };
  const envelope = await client.rpc<BotEnvelope>('bot', params);
  if (envelope.ok !== true) {
    throw botErrorOf(envelope);
  }
  return envelope.value as T;
}

/** Calls one DS Bot endpoint with an optional raw binary request/response sidecar (zero base64). */
export async function callBotBinary(client: RpcClient, endpoint: string, payload: Object = new Object(),
  binary?: Uint8Array, signal?: LinkAbortSignal): Promise<BinaryAnswer> {
  const params: BotParams = { endpoint: endpoint, payload: payload };
  const options: RpcOptions = {};
  if (signal !== undefined) {
    options.signal = signal;
  }
  const reply = await client.rpcBinary<BotEnvelope>('bot', params, binary, options);
  const envelope = reply.result;
  if (envelope.ok !== true) {
    throw botErrorOf(envelope);
  }
  const answer = new BinaryAnswer();
  answer.value = envelope.value !== undefined ? envelope.value : new Object();
  answer.binary = reply.binary;
  return answer;
}

/**
 * Same call carrying `state`, so a write reply can include the new team state.
 * 解析在这里完成：`StateAnswer.state` 已是强类型 `TeamState`（坏包 → undefined）。
 */
export async function callBotState(client: RpcClient, endpoint: string, payload: Object, state: Object): Promise<StateAnswer> {
  const params: BotStateParams = { endpoint: endpoint, payload: payload, state: state };
  const envelope = await client.rpc<BotEnvelope>('bot', params);
  if (envelope.ok !== true) {
    throw botErrorOf(envelope);
  }
  const answer = new StateAnswer();
  answer.value = envelope.value !== undefined ? envelope.value : new Object();
  answer.state = envelope.state !== undefined ? parseTeamState(envelope.state) : undefined;
  return answer;
}
