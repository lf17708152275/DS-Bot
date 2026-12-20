// 单一数据源：加密链路生命周期 · 15s 轮询 · feed 事件总线 · 写后 state 落地。
//
// Batch 0 改造要点：
//   1. 合并改由 `Merge.ets` 的 `mergeTeamState` 做逐块合并 ——
//      修掉旧 `mergeTeam` 在 `unchanged === true` 时只保留 7 个字段、
//      把 questions/views/approvals/inbox 静默丢空的 bug；
//   2. 解析改由 `Parse.ets` 的 `parseTeamState` 做（含 32 块）；
//   3. 端点调用全部下沉到 `data/api/*`，本类只做「连接 + 状态 + 事件」，
//      通过 `ApiEnv` 注入 call/callState/callBinary，避免 TeamStore 与 api 循环依赖。
//
// 对外成员保持不变（`team`/`online`/`linked`/`revision`/`call`/`loadChat`/`sendText`/
// `sendAgentText`/`fetchAvatar`/`instance` 等），现有页面无需改动。

import { ChatPage, DeviceIdentity, Hello, SavedComputer, TeamState } from './Models';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { callBot, callBotBinary, callBotState, ConnectionError, openLink } from './Connection';
import { parseTeamState } from './Parse';
import { mergeTeamState } from './Merge';
import { RpcClient } from '../link/RpcClient';
import { EventPayload } from '../link/Frames';
import { LinkAbortSignal } from '../link/Abort';
import { ApiEnv, ApiError, BinaryAnswer, RawBinaryCaller, RawCaller, StateAnswer, StatePayload, asApiError } from './api/Rpc';
import { ChatApi } from './api/ChatApi';
import { TeamApi } from './api/TeamApi';
import { MgmtApi } from './api/MgmtApi';
import { FileApi } from './api/FileApi';
import { NoticeApi } from './api/NoticeApi';
import { UpdateApi } from './api/UpdateApi';
import { probeDocumentStaging } from '../common/FilePick';
import { clearAllImageCaches } from '../services/ImageCache';
import { isAccountAuthError } from './CloudAuth';
import { AppState } from '../common/AppState';
import { AskedRead, SyncGeneration } from './SyncGeneration';

const POLL_MS: number = 15000;
const RETRY_MS: number = 2000;
/** 账号类错误的重连节流（RN link.ts:22 `AUTH_RETRY_MS`）。 */
const AUTH_RETRY_MS: number = 30000;

export class SendResult {
  ok: boolean = false;
  error: string = '';
}

/**
 * feed 事件监听：`event` 是事件名（`revision`/`live`/`message`/`stream`/…），
 * `data` 是事件载荷（电脑端 `feed.js` 的 publish 原文，形状随事件而变）。
 *
 * `data` 必须带 —— RN 的会话页靠 `message` 事件的载荷实时追加回复
 * （`Chat.tsx:421`），光有事件名拿不到 `sessionId` / `item` 就没法做。
 */
export type FeedListener = (event: string, data: Object) => void;

@ObservedV2
export class TeamStore {
  private static _instance: TeamStore | undefined = undefined;

  static get instance(): TeamStore {
    if (TeamStore._instance === undefined) {
      TeamStore._instance = new TeamStore();
    }
    return TeamStore._instance;
  }

  @Trace online: boolean = false;
  @Trace linked: boolean = false;
  @Trace connecting: boolean = false;
  @Trace error: string = '';
  @Trace hello: Hello | undefined = undefined;
  @Trace team: TeamState | undefined = undefined;
  @Trace lastRttMs: number = 0;
  @Trace heartbeatMs: number = POLL_MS;
  /** 已应用的最新 revision（`-1` = 从来没读到过）。 */
  @Trace revision: number = -1;
  /**
   * 最近一次握手的电脑端 `boot`（v0.4.14 `hello.boot`）。
   * 断链/重建时清空；`boot` 变化意味着电脑端重启过，其磁盘上的 revision 可能比
   * 手机内存里的低，不能按旧修订号比较（T021 的全量重建依据）。
   */
  @Trace hostBoot: string = '';

  private client: RpcClient | undefined = undefined;
  private computer: SavedComputer | undefined = undefined;
  private identity: DeviceIdentity | undefined = undefined;
  private liveKey: string | undefined = undefined;
  private stopped: boolean = true;
  private linking: boolean = false;
  private hadLink: boolean = false;
  private failStreak: number = 0;
  private retryTimer: number | undefined = undefined;
  private pollTimer: number | undefined = undefined;
  private reading: boolean = false;
  private again: boolean = false;
  private unsubscribeClose: (() => void) | undefined = undefined;
  private unsubscribeEvent: (() => void) | undefined = undefined;
  private feedListeners: Set<FeedListener> = new Set<FeedListener>();
  private avatarCache: Map<string, string> = new Map<string, string>();
  private sessions: Map<string, string> = new Map<string, string>();
  private requestSeq: number = 0;
  /** T021：读/写代际的唯一判定源（纯函数，已由 T020 对拍覆盖）。 */
  private sync: SyncGeneration = new SyncGeneration();
  /** T022：写请求按端点串行（同端点不并发；`finally` 释放，失败不吞后续）。 */
  private writeQueues: Map<string, Promise<void>> = new Map<string, Promise<void>>();
  /** 在途写数量：断链时 >0 说明可能显示过主机没接受的猜测 → 下次全量。 */
  private inFlightWrites: number = 0;

  // api 域客户端：只持有 ApiEnv，不持有 RpcClient。
  // 字段初始化顺序保证 `env` 先于各 client 建立；构造函数只负责把函数注入 env。
  private env: ApiEnv = new ApiEnv();
  private chatApi: ChatApi = new ChatApi(this.env);
  private teamApi: TeamApi = new TeamApi(this.env);
  private mgmtApi: MgmtApi = new MgmtApi(this.env);
  private fileApi: FileApi = new FileApi(this.env);
  private noticeApi: NoticeApi = new NoticeApi(this.env);
  private updateApi: UpdateApi = new UpdateApi(this.env);

  constructor() {
    this.env.call = (endpoint: string, payload: Object): Promise<Object> => this.callRaw(endpoint, payload);
    this.env.callState = (endpoint: string, payload: Object, state: Object): Promise<StateAnswer> =>
      this.callRawState(endpoint, payload, state);
    this.env.callBinary = (endpoint: string, payload: Object, binary: Uint8Array | undefined,
      signal: LinkAbortSignal | undefined): Promise<BinaryAnswer> =>
      this.callRawBinary(endpoint, payload, binary, signal);
    this.env.stateProvider = (): Object => this.statePayload();
    this.env.onState = (state: TeamState, askedGen: number, askedSince: number): boolean =>
      this.applyState(state, askedGen, askedSince);
    this.env.onStateRejected = (): void => {
      // 旧代际 / 更低 revision 的写回包不被采用：下一次读拿全量。
      this.sync.requireFull();
      this.poll();
    };
    this.env.onWriteNoState = (endpoint: string): void => {
      this.poll();
    };
  }

  /** 各域 api（页面/Batch 2+ 通过 `TeamStore.instance.mgmt` 取用，仍然只有一条出口）。 */
  get mgmt(): MgmtApi {
    return this.mgmtApi;
  }

  get files(): FileApi {
    return this.fileApi;
  }

  get notices(): NoticeApi {
    return this.noticeApi;
  }

  get updates(): UpdateApi {
    return this.updateApi;
  }

  get chat(): ChatApi {
    return this.chatApi;
  }

  get teamClient(): TeamApi {
    return this.teamApi;
  }

  hostDeviceId(): string {
    return this.computer !== undefined ? this.computer.hostDeviceId : '';
  }

  computerName(): string {
    return this.computer !== undefined ? this.computer.name : '';
  }

  /** 当前电脑的 server 地址（RN `computer?.server`；AccountPage 的 issuer 探测用）。 */
  computerServer(): string {
    return this.computer !== undefined ? this.computer.server : '';
  }

  hostKeyFingerprint(): string {
    const key = this.computer !== undefined ? this.computer.hostKey : '';
    if (key.length === 0) {
      return '—';
    }
    if (key.length <= 8) {
      return key + ' · X25519';
    }
    return key.substring(0, 4) + '…' + key.substring(key.length - 4) + ' · X25519';
  }

  rttMs(): number {
    return this.lastRttMs;
  }

  heartbeatIntervalMs(): number {
    return this.heartbeatMs;
  }

  onFeed(listener: FeedListener): () => void {
    this.feedListeners.add(listener);
    return () => {
      this.feedListeners.delete(listener);
    };
  }

  start(computer: SavedComputer, identity: DeviceIdentity): void {
    const switched = this.computer === undefined || this.computer.hostDeviceId !== computer.hostDeviceId;
    this.computer = computer;
    this.identity = identity;
    if (switched) {
      this.resetState();
      // RN link.ts:247：link 会话开始时清空图片缓存 ——
      // 上一台电脑的图不能串进新会话（防陈旧）。
      clearAllImageCaches();
    }
    this.stopped = false;
    if (this.client === undefined && !this.linking) {
      this.connect();
    }
  }

  stop(): void {
    this.stopped = true;
    this.clearTimers();
    const client = this.client;
    this.client = undefined;
    this.linked = false;
    this.online = false;
    if (client !== undefined) {
      client.close().catch((): void => undefined);
    }
  }

  probe(): void {
    if (this.client === undefined) {
      if (!this.stopped && !this.linking) {
        this.connect();
      }
      return;
    }
    const t0: number = Date.now();
    this.client.probe(2500);
    this.lastRttMs = Date.now() - t0;
    this.poll();
  }

  refresh(): void {
    this.poll();
  }

  /** 通用直调（保留给尚未迁移到 api 的页面）。 */
  async call<T>(endpoint: string, payload: Object): Promise<T> {
    const value = await this.callRaw(endpoint, payload);
    return value as T;
  }

  /**
   * 服务层（图片缓存等）的只读调用出口，箭头包装避免调用方散落 `this` 绑定。
   * 对应 RN `context` 的 `call`。
   */
  caller(): RawCaller {
    return (endpoint: string, payload: Object): Promise<Object> => this.callRaw(endpoint, payload);
  }

  /**
   * 服务层的二进制调用出口（RN `context.tsx:96`：host 未协商二进制链路时返回
   * undefined，调用方回退 JSON+base64 分块路径）。
   */
  binaryCaller(): RawBinaryCaller | undefined {
    const client = this.client;
    if (client === undefined || !client.supportsBinary()) {
      return undefined;
    }
    return (endpoint: string, payload: Object, binary: Uint8Array | undefined,
      signal: LinkAbortSignal | undefined): Promise<BinaryAnswer> =>
      this.callRawBinary(endpoint, payload, binary, signal);
  }

  // ------------------------------------------------------------ 会话 / 消息

  async loadChat(kind: string, id: string, cursor: Object | undefined): Promise<ChatPage> {
    const page = await this.chatApi.loadChat(kind, id, cursor);
    this.rememberSession(kind, id, page);
    return page;
  }

  private rememberSession(kind: string, id: string, page: ChatPage): void {
    const sid = page.sessionId;
    if (sid !== undefined && sid.length > 0) {
      this.sessions.set(kind + ':' + id, sid);
    }
  }

  async createAgentSession(agentId: string): Promise<string> {
    return this.chatApi.agentSession(agentId);
  }

  /**
   * `send`：`sessionId` 非空时由调用方指定落点（v0.4.15 `/new-part`：`ChatPage` 用
   * `sendPart` 算出新段 / Bot 当前段 / 页面段，见 D-114）；空则退回 `sessions` 记忆或读页。
   */
  async sendText(kind: string, id: string, text: string, images: string[] = [],
    files: string[] = [], requestId: string = '', sessionId: string = ''): Promise<void> {
    // host 契约（channel.js 'send'）：必须给 sessionId。
    let sid = sessionId.length > 0 ? sessionId : this.sessions.get(kind + ':' + id);
    if (sid === undefined || sid.length === 0) {
      const page = await this.loadChat(kind, id, undefined);
      sid = page.sessionId;
    }
    if (sid === undefined || sid.length === 0) {
      throw new ConnectionError('bot/no-session', 'The computer did not name a session for this chat.');
    }
    // `requestId` 非空 = 调用方（outbox）自带幂等 id；空 = 旧路径自造一个。
    await this.chatApi.send(sid, text, requestId.length > 0 ? requestId : this.nextRequestId(), images, files);
    this.poll();
  }

  async sendAgentText(sessionId: string, text: string, requestId: string = ''): Promise<void> {
    await this.chatApi.send(sessionId, text, requestId.length > 0 ? requestId : this.nextRequestId(), []);
    this.poll();
  }

  private nextRequestId(): string {
    this.requestSeq += 1;
    return Date.now().toString(36) + '-' + this.requestSeq.toString(36);
  }

  async fetchAvatar(id: string, isRoom: boolean, ref: string): Promise<string | undefined> {
    const cached = this.avatarCache.get(ref);
    if (cached !== undefined) {
      return cached;
    }
    try {
      const answer = await this.teamApi.avatar(isRoom ? '' : id, isRoom ? id : '');
      if (answer.image.length > 0) {
        const key = answer.ref.length > 0 ? answer.ref : ref;
        this.avatarCache.set(key, answer.image);
        return answer.image;
      }
    } catch (error) {
      return undefined;
    }
    return undefined;
  }

  // ------------------------------------------------------------ 端点调用（注入给 api 层）

  private async callRaw(endpoint: string, payload: Object): Promise<Object> {
    const client = this.client;
    if (client === undefined) {
      throw new ApiError('link/offline', 'Not connected to the computer yet.');
    }
    hilog.info(0x4453, 'DSBot', 'call %{public}s start', endpoint);
    const t0: number = Date.now();
    try {
      const result = await callBot<Object>(client, endpoint, payload);
      this.lastRttMs = Date.now() - t0;
      hilog.info(0x4453, 'DSBot', 'call %{public}s ok rtt=%{public}dms', endpoint, this.lastRttMs);
      return result;
    } catch (error) {
      this.lastRttMs = Date.now() - t0;
      const apiError = asApiError(error as Object);
      hilog.error(0x4453, 'DSBot', 'call %{public}s fail %{public}s', endpoint, apiError.code);
      throw apiError;
    }
  }

  private async callRawState(endpoint: string, payload: Object, state: Object): Promise<StateAnswer> {
    const client = this.client;
    if (client === undefined) {
      throw new ApiError('link/offline', 'Not connected to the computer yet.');
    }
    // T022：同一端点的写串行（前一个结束才发下一个）；`finally` 释放，
    // 前一个失败不会吞掉后续（队列尾 never rejects）。
    const key = endpoint;
    const prev = this.writeQueues.get(key);
    let release: () => void = (): void => undefined;
    const tail = new Promise<void>((resolve: () => void): void => {
      release = resolve;
    });
    this.writeQueues.set(key, tail);
    if (prev !== undefined) {
      try {
        await prev;
      } catch (error) {
        // 队列尾永远 resolve；这里仅兜底。
      }
    }
    this.inFlightWrites += 1;
    const asked: AskedRead = this.sync.ask();
    // 排队期间代际可能变化（如前面的写被拒触发 forceFull）：按排到时的 `since` 发。
    const typedState = state as StatePayload;
    typedState.since = asked.since;
    const t0: number = Date.now();
    try {
      const answer = await callBotState(client, endpoint, payload, state);
      answer.askedGen = asked.gen;
      answer.askedSince = asked.since;
      this.lastRttMs = Date.now() - t0;
      return answer;
    } catch (error) {
      this.lastRttMs = Date.now() - t0;
      throw asApiError(error as Object);
    } finally {
      this.inFlightWrites = Math.max(0, this.inFlightWrites - 1);
      release();
      if (this.writeQueues.get(key) === tail) {
        this.writeQueues.delete(key);
      }
    }
  }

  /** 二进制分块 RPC 帧（RN `link.ts:203` `callBinary`）：请求/回包都可带原始二进制
   *  sidecar（零 base64）。host 未协商二进制能力时按 `BINARY_UNSUPPORTED` 拒绝，
   *  与 RN 一致；`signal` 供上传中止（T027 `abortStagedAttachment`）透传到链路层。 */
  private async callRawBinary(endpoint: string, payload: Object, binary: Uint8Array | undefined,
    signal: LinkAbortSignal | undefined): Promise<BinaryAnswer> {
    const client = this.client;
    if (client === undefined) {
      throw new ApiError('link/offline', 'Not connected to the computer yet.');
    }
    if (!client.supportsBinary()) {
      throw new ApiError('BINARY_UNSUPPORTED', 'Binary link is not supported by this host');
    }
    const t0: number = Date.now();
    try {
      const answer = await callBotBinary(client, endpoint, payload, binary, signal);
      this.lastRttMs = Date.now() - t0;
      return answer;
    } catch (error) {
      this.lastRttMs = Date.now() - t0;
      throw asApiError(error as Object);
    }
  }

  /** 写操作带上的 state 入参（与 RN `link.ts:275` 一致：`since` 来自 `ask()`）。 */
  private statePayload(): Object {
    const params = new StatePayload();
    params.since = this.sync.ask().since;
    params.avatars = 'ref';
    params.live = this.liveKey;
    return params;
  }

  // ------------------------------------------------------------ 状态落地

  private resetState(): void {
    this.sync.reset();
    this.revision = -1;
    this.liveKey = undefined;
    this.hostBoot = '';
    this.online = false;
    this.linked = false;
    this.error = '';
    this.hello = undefined;
    this.team = undefined;
    this.writeQueues.clear();
    this.inFlightWrites = 0;
    AppState.instance.clearTeamTheme();
  }

  /**
   * 所有 state 回包的唯一入口（轮询回包与写回包共用）。
   * T021：带代际判定——旧代际应答作废；只有「进入 forceFull 后发出的 -1 全量应答」
   * 能把手机带到更低 revision。返回是否采用（未采用时调用方重读）。
   */
  private applyState(next: TeamState | undefined, askedGen: number = this.sync.gen,
    askedSince: number = this.sync.ask().since): boolean {
    if (next === undefined) {
      return false;
    }
    const applied = this.sync.apply(next.revision, next.unchanged === true, askedGen, askedSince);
    if (!applied) {
      return false;
    }
    this.revision = this.sync.revision;
    if (typeof next.liveKey === 'string') {
      this.liveKey = next.liveKey;
    }
    this.team = mergeTeamState(this.team, next);
    // T048：把电脑端团队 prefs 的主题设置下发给 AppState（多主题，D-072）。
    const prefs = this.team.prefs;
    if (prefs !== undefined) {
      AppState.instance.setTeamTheme(prefs.theme, prefs.accent, prefs.themes);
    }
    return true;
  }

  /** 兼容旧入口：直接给一份原始 state JSON。 */
  private apply(raw: Object): void {
    this.applyState(parseTeamState(raw));
  }

  // ------------------------------------------------------------ 连接生命周期

  private clearTimers(): void {
    if (this.retryTimer !== undefined) {
      clearTimeout(this.retryTimer);
      this.retryTimer = undefined;
    }
    if (this.pollTimer !== undefined) {
      clearTimeout(this.pollTimer);
      this.pollTimer = undefined;
    }
  }

  /**
   * RN `scheduleReconnect(authFailed)`（link.ts:257-261 + `reconnectDelayMs`）：
   * 账号类错误按 AUTH_RETRY_MS（30s）节流；其余首断立即重拨
   * （hadLink && failStreak === 0 → 0），之后 RETRY_MS（2s）。
   */
  private scheduleRetry(authFailed: boolean = false): void {
    if (this.stopped) {
      return;
    }
    const delay = authFailed ? AUTH_RETRY_MS : (this.hadLink && this.failStreak === 0 ? 0 : RETRY_MS);
    this.failStreak += 1;
    if (this.retryTimer !== undefined) {
      clearTimeout(this.retryTimer);
    }
    this.retryTimer = setTimeout(() => {
      this.retryTimer = undefined;
      this.connect();
    }, delay);
  }

  private async connect(): Promise<void> {
    if (this.stopped || this.linking || this.client !== undefined) {
      return;
    }
    const computer = this.computer;
    const identity = this.identity;
    if (computer === undefined || identity === undefined) {
      return;
    }
    hilog.info(0x4453, 'DSBot', 'connect: server=%{public}s', computer.server);
    this.linking = true;
    this.connecting = true;
    try {
      // RN 语义：重连不带配对码（openLink 的 pairingCode 仅首次配对传入；
      // 传 '' 会被 hello 校验拒绝）。
      const connected = await openLink(computer, identity);
      if (this.stopped) {
        connected.close().catch((): void => undefined);
        return;
      }
      this.client = connected;
      this.linked = true;
      this.error = '';
      this.unsubscribeClose = connected.onClose(() => {
        this.handleClose(connected);
      });
      this.unsubscribeEvent = connected.onEvent((event: EventPayload) => {
        this.handleEvent(event);
      });
      // 首读与握手并行（RN `link.ts:575-580`）：读发出时的 revision 是判断
      // 「握手带回更低 revision」的基线。
      const revisionBeforeHello = this.revision;
      this.poll();
      const hello = await this.teamApi.hello();
      if (this.stopped || this.client !== connected) {
        return;
      }
      if (hello.api === null) {
        this.error = 'update-required';
        this.linked = false;
        this.online = false;
        this.client = undefined;
        this.unsubscribeClose?.();
        this.unsubscribeEvent?.();
        connected.close().catch((): void => undefined);
        this.scheduleRetry();
        return;
      }
      this.hello = hello;
      // v0.4.14：记录电脑端启动标识并判定重建（`mobile/src/team/link.ts:596-610`）。
      // 电脑端重启 / 换机 / 同 boot 但磁盘回到更低 revision → 作废旧代际并读全量。
      const helloRevision = hello.revision !== undefined ? hello.revision : -1;
      const rebuild = this.sync.handshake(hello.boot, helloRevision, revisionBeforeHello);
      this.hostBoot = this.sync.hostBoot;
      if (rebuild) {
        this.poll();
      }
      // RN `link.ts:444-451`：老 host 不报 `stage-file` 能力位，用缺文件名的
      // `stage-file` 探测是否真的支持文档暂存（探到 = 支持）；探到且链路未断/未换
      // 就给 hello 补上能力位。RN 的 `Platform.OS === 'android'` 门不设 —— 鸿蒙侧
      // 恒为手机端（04 台账 D-058）。
      if (hello.capabilities.indexOf('stage-file') < 0) {
        const connectedClient = connected;
        void probeDocumentStaging((endpoint: string, payload: Object): Promise<Object> =>
          this.callRaw(endpoint, payload)).then((supported: boolean) => {
          if (supported && !this.stopped && this.client === connectedClient) {
            const patched = new Hello();
            patched.api = hello.api;
            patched.boot = hello.boot;
            patched.seq = hello.seq;
            patched.revision = hello.revision;
            patched.readOnly = hello.readOnly;
            patched.memory = hello.memory;
            patched.capabilities = hello.capabilities.concat(['stage-file']);
            this.hello = patched;
          }
        });
      }
      this.online = true;
      this.error = '';
      this.hadLink = true;
      this.failStreak = 0;
    } catch (failure) {
      const client = this.client;
      if (client !== undefined) {
        this.client = undefined;
        this.linked = false;
        this.online = false;
        this.unsubscribeClose?.();
        this.unsubscribeEvent?.();
        client.close().catch((): void => undefined);
      }
      const code = failure instanceof ApiError ? failure.code : (failure as Error).message;
      hilog.error(0x4453, 'DSBot', 'connect fail: %{public}s', code);
      this.error = code;
      if (code === 'NOT_PAIRED' || code === 'PAIRING_REJECTED') {
        // RN link.ts:542-548 `rejected(failure)`：终端性配对拒绝（电脑端移除设备）
        // 是最终态 —— 停掉一切自动重连（含挂起的 retry 定时器）并清空 team，
        // UI 回到「未配对」；否则 `finally` 之后的重试会再次拨号。
        if (this.retryTimer !== undefined) {
          clearTimeout(this.retryTimer);
          this.retryTimer = undefined;
        }
        this.team = undefined;
        AppState.instance.clearTeamTheme();
        return;
      }
      // 账号类错误按 30s 节流重试（RN `scheduleReconnect(authFailed)`）。
      this.scheduleRetry(isAccountAuthError(failure));
    } finally {
      this.linking = false;
      this.connecting = false;
    }
  }

  private handleClose(client: RpcClient): void {
    if (this.client !== client) {
      return;
    }
    this.client = undefined;
    this.linked = false;
    this.online = false;
    this.unsubscribeClose?.();
    this.unsubscribeEvent?.();
    this.unsubscribeClose = undefined;
    this.unsubscribeEvent = undefined;
    // T021：断链时记录「boot 未知」与在途写；下次握手/读按需全量重建。
    this.sync.detach(this.inFlightWrites > 0);
    this.scheduleRetry();
  }

  private handleEvent(event: EventPayload): void {
    if (event.event === 'revision') {
      // T021：同/低 revision 事件说明电脑端采用了磁盘快照 → 作废旧代际并重建。
      const revision = this.revisionOfEvent(event.data);
      if (revision >= 0 && this.sync.onRevisionEvent(revision)) {
        this.poll();
      }
    }
    if (event.event === 'revision' || event.event === 'live') {
      this.poll();
    }
    this.feedListeners.forEach((listener: FeedListener) => {
      listener(event.event, event.data);
    });
  }

  private revisionOfEvent(data: Object): number {
    const raw = (data as Record<string, Object>).revision;
    return typeof raw === 'number' ? raw as number : -1;
  }

  private async poll(): Promise<void> {
    const client = this.client;
    if (this.stopped || client === undefined) {
      return;
    }
    if (this.reading) {
      this.again = true;
      return;
    }
    this.reading = true;
    try {
      const asked: AskedRead = this.sync.ask();
      const next = await this.teamApi.state(asked.since, this.liveKey);
      if (this.stopped || this.client !== client) {
        return;
      }
      const applied = this.applyState(next, asked.gen, asked.since);
      if (!applied) {
        // 旧代际 / 更低 revision 的读应答被作废：立刻按新代际重读。
        this.again = true;
      }
      this.error = '';
      hilog.info(0x4453, 'DSBot', 'poll apply rev=%{public}d bots=%{public}d',
        this.revision, this.team === undefined ? -1 : this.team.bots.length);
    } catch (failure) {
      if (!this.stopped && this.client === client) {
        this.error = failure instanceof ApiError ? failure.code : (failure as Error).message;
      }
    } finally {
      this.reading = false;
      if (!this.stopped && this.client === client) {
        if (this.again) {
          this.again = false;
          this.poll();
        } else {
          if (this.pollTimer !== undefined) {
            clearTimeout(this.pollTimer);
          }
          this.pollTimer = setTimeout(() => {
            this.pollTimer = undefined;
            this.poll();
          }, POLL_MS);
        }
      } else {
        this.again = false;
      }
    }
  }

  /** 兼容旧字段名：外部若调用过 `store.apply(...)` 的语义仍可用。 */
  feedCount(): number {
    return this.feedListeners.size;
  }

  /** 诊断用：当前快照的 revision 与 bot 数（`DiagnosticsPage` 只读行）。 */
  snapshotLabel(): string {
    const bots = this.team === undefined ? -1 : this.team.bots.length;
    return 'rev ' + String(this.revision) + ' · ' + String(bots) + ' bots';
  }

  /** 内部：给页面在测试里手工灌一份 state 用。 */
  injectState(raw: Object): void {
    this.apply(raw);
  }
}
