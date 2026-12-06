// 加密链路 + 端点调用信封（L2）。
//
// Batch 0 收缩：`parseTeamState` 整段迁出到 `data/Parse.ets`，本文件只留
// `openLink` / `callBot` / `callBotState` / `ConnectionError`。

import { RpcClient } from '../link/RpcClient';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { RelayTransport, RelayTransportOptions } from '../link/RelayTransport';
import { SecureTransport } from '../link/SecureTransport';
import { HandshakeHello } from '../link/SecureTransport';
import { DeviceIdentity, SavedComputer } from './Models';
import { deviceLabel } from '../common/DeviceName';
import { parseTeamState } from './Parse';
import { ApiError, StateAnswer } from './api/Rpc';

/** 链路级错误：继承 `ApiError`，api 层与页面可以统一按 `code` 处理。 */
export class ConnectionError extends ApiError {
  constructor(code: string, message: string) {
    super(code, message);
  }
}

interface RawBotError {
  code?: string;
  message?: string;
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

function validServer(server: string): boolean {
  return server.startsWith('wss://') || server.startsWith('ws://');
}

/** Opens the encrypted link to the computer. The pairing code goes only with the first connection. */
export async function openLink(computer: SavedComputer, identity: DeviceIdentity, pairingCode?: string): Promise<RpcClient> {
  if (!validServer(computer.server)) {
    throw new ConnectionError('SERVER_UNREACHABLE', 'Invalid relay server address');
  }
  const options = new RelayTransportOptions();
  options.deviceId = identity.deviceId;
  options.identityKey = identity.publicKey;
  options.accessToken = identity.accessToken;
  options.targetDeviceId = computer.hostDeviceId;
  if (pairingCode !== undefined && pairingCode.length > 0) {
    options.pairingCode = pairingCode;
  }
  const relay = new RelayTransport(computer.server, options);
  const hello: HandshakeHello = {};
  // 客户端标识：`<品牌> <型号代码> - <市场名称>`（如 `HUAWEI SGT-AL10 - HUAWEI Mate 80`），
  // 电脑端「设备」列表里显示的就是它。口径与兜底见 `common/DeviceName.ets`。
  hello.name = deviceLabel();
  // 电脑端「设备」列表显示的就是这个串，出门前记一条，排查配对后名字不对时有据可查。
  hilog.info(0x4453, 'DSBot', 'hello.name=%{public}s', hello.name);
  if (pairingCode !== undefined && pairingCode.length > 0) {
    hello.pairingCode = pairingCode;
  }
  const secure = new SecureTransport(
    relay,
    { deviceId: identity.deviceId, publicKey: identity.publicKey, privateKey: identity.privateKey },
    { deviceId: computer.hostDeviceId, identityKey: computer.hostKey },
    hello
  );
  const client = new RpcClient(secure);
  try {
    await client.connect();
  } catch (error) {
    const message = error instanceof Error ? error.message : 'The link could not be opened.';
    const rawCode = (error as Record<string, Object>).code;
    const code = typeof rawCode === 'string' && rawCode.length > 0 ? rawCode : 'SERVER_UNREACHABLE';
    throw new ConnectionError(code, message);
  }
  hilog.info(0x4453, 'DSBot', 'openLink connected, probing bot.hello');
  try {
    const probe = await client.rpc<Object>('bot', { endpoint: 'hello', payload: new Object() } as BotParams);
    hilog.info(0x4453, 'DSBot', 'openLink probe ok %{public}s', JSON.stringify(probe).slice(0, 120));
  } catch (error) {
    hilog.error(0x4453, 'DSBot', 'openLink probe fail %{public}s', error instanceof Error ? error.message : String(error));
    await client.close();
    throw error instanceof Error ? error : new Error('The link probe failed.');
  }
  return client;
}

/** Calls one DS Bot endpoint on the computer. */
export async function callBot<T>(client: RpcClient, endpoint: string, payload: Object = new Object()): Promise<T> {
  const params: BotParams = { endpoint: endpoint, payload: payload };
  const raw = await client.rpc<Object>('bot', params);
  const envelope = raw as BotEnvelope;
  if (envelope.ok !== true) {
    const error = envelope.error;
    throw new ConnectionError(error?.code ?? 'BOT_ERROR', error?.message ?? 'The computer rejected the call.');
  }
  return envelope.value as T;
}

/**
 * Same call carrying `state`, so a write reply can include the new team state.
 * 解析在这里完成：`StateAnswer.state` 已是强类型 `TeamState`（坏包 → undefined）。
 */
export async function callBotState(client: RpcClient, endpoint: string, payload: Object, state: Object): Promise<StateAnswer> {
  const params: BotStateParams = { endpoint: endpoint, payload: payload, state: state };
  const raw = await client.rpc<Object>('bot', params);
  const envelope = raw as BotEnvelope;
  if (envelope.ok !== true) {
    const error = envelope.error;
    throw new ConnectionError(error?.code ?? 'BOT_ERROR', error?.message ?? 'The computer rejected the call.');
  }
  const answer = new StateAnswer();
  answer.value = envelope.value !== undefined ? envelope.value : new Object();
  answer.state = envelope.state !== undefined ? parseTeamState(envelope.state) : undefined;
  return answer;
}
