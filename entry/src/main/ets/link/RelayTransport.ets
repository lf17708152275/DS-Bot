import { webSocket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  acceptNegotiatedCapabilities,
  ConnectAcceptedPayload,
  ConnectRejectedPayload,
  ConnectRequestPayload,
  ControlFrame,
  createControlFrame,
  decodeBinaryRelayFrame,
  decodeControlFrame,
  encodeBinaryRelayFrame,
  encodeControlFrame,
  HelloAckPayload,
  HelloPayload,
  MAX_CONTROL_FRAME_BYTES,
  MAX_RELAY_FRAME_BYTES,
  PROTOCOL_VERSION,
  RELAY_BINARY_CAPABILITY,
  RELAY_CAPABILITY,
  RelayPayload,
  SecureHandshakePayload,
  uuidBytesToHex,
  uuidToBytes
} from './Frames';
import { fromBase64Url, toBase64Url } from './Keys';
import { utf8 } from './Crypto';
import {
  BaseTransport,
  ConnectionInfo,
  HandshakeHandler,
  RelayPacer,
  SecureHandshakeTransport,
  TransportStats,
  waitForRelayCapacity
} from './Transport';

export class RelayTransportOptions {
  deviceId: string = '';
  identityKey: string = '';
  accessToken: string = '';
  /** Optional cloud account JWT (or async provider) for auth-enabled Relay Servers. */
  accountToken?: string;
  getAccountToken?: () => string | undefined | Promise<string | undefined>;
  targetDeviceId: string = '';
  capabilities?: string[];
  handshakeTimeoutMs?: number;
  /** How often a ready socket's silence is checked; default 5 s. */
  watchdogIntervalMs?: number;
  /** Silence after which a ready socket is probed; default 15 s. */
  watchdogSilenceMs?: number;
  /** Silence after a probe that declares the link dead; default 10 s. */
  probeTimeoutMs?: number;
}

function taggedError(code: string, message: string): Error {
  const error = new RelayError(code, message);
  return error;
}

class RelayError extends Error {
  code: string;

  constructor(code: string, message: string) {
    super(message);
    this.code = code;
  }
}

interface PingPayload {
  nonce: number;
}

function toArrayBuffer(bytes: Uint8Array): ArrayBuffer {
  return bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
}

/** Client side of the Server's Relay: the Server only forwards ciphertext. */
export class RelayTransport extends BaseTransport implements SecureHandshakeTransport {
  private readonly url: string;
  private readonly options: RelayTransportOptions;
  private readonly handshakeHandlers: Set<HandshakeHandler> = new Set<HandshakeHandler>();
  private readonly pacer: RelayPacer = new RelayPacer();
  private socket: webSocket.WebSocket | undefined = undefined;
  private connected: boolean = false;
  private bytesSent: number = 0;
  private bytesReceived: number = 0;
  private connectionId: string | undefined = undefined;
  private connectionIdBytes: Uint8Array | undefined = undefined;
  private connectionIdHex: string | undefined = undefined;
  private serverBinaryRelay: boolean = false;
  private binaryRelay: boolean = false;
  private relayCounter: number = 0;
  private lastReceivedCounter: number = -1;
  closeReason: Error | undefined = undefined;
  private readyResolve: (() => void) | undefined = undefined;
  private readyReject: ((error: Error) => void) | undefined = undefined;
  private handshakeTimer: number | undefined = undefined;
  private watchdog: number | undefined = undefined;
  private connectGen: number = 0;
  private connecting: boolean = false;
  private abortPreConnect: (() => void) | undefined = undefined;
  /** Last frame heard from the current socket, unanswered probe start/last ping timestamps (0 = none), and its timer. */
  private lastHeard: number = 0;
  private probeAt: number = 0;
  private pingSentAt: number = 0;
  private probeDeadline: number = 0;
  private probeTimer: number | undefined = undefined;
  private suspendGraceUsed: boolean = false;
  /** Ends the current socket (reports its close once, without waiting for its close event). */
  private endCurrent: ((reason?: Error, emit?: boolean) => void) | undefined = undefined;
  private maxControlBytes: number = MAX_CONTROL_FRAME_BYTES;
  private maxRelayBytes: number = MAX_RELAY_FRAME_BYTES;

  constructor(url: string, options: RelayTransportOptions) {
    super();
    this.url = url;
    this.options = options;
  }

  async connect(): Promise<void> {
    if (this.socket !== undefined || this.connecting) {
      return;
    }
    const gen = ++this.connectGen;
    let prefetchedToken: string | undefined = this.options.accountToken;
    if (this.options.getAccountToken !== undefined) {
      this.connecting = true;
      try {
        const fetched = await this.fetchAccountToken();
        if (this.connectGen !== gen) {
          throw taggedError('SERVER_UNREACHABLE', 'Relay connection closed');
        }
        prefetchedToken = fetched;
      } finally {
        if (this.connectGen === gen) {
          this.connecting = false;
        }
      }
    }
    const socket = webSocket.createWebSocket();
    this.socket = socket;
    this.connected = false;
    this.connectionId = undefined;
    this.connectionIdBytes = undefined;
    this.connectionIdHex = undefined;
    this.serverBinaryRelay = false;
    this.binaryRelay = false;
    this.closeReason = undefined;
    this.relayCounter = 0;
    this.lastReceivedCounter = -1;
    this.suspendGraceUsed = false;
    this.maxControlBytes = MAX_CONTROL_FRAME_BYTES;
    this.maxRelayBytes = MAX_RELAY_FRAME_BYTES;
    this.lastHeard = Date.now();
    this.clearProbe();

    // Every event from this socket counts only while it is still the current
    // one: a timed-out or replaced socket may still deliver late events, and
    // a stale close must never clear the live connection.
    let ended = false;
    const stale = (): boolean => this.socket !== socket || ended;

    const detach = (): void => {
      socket.off('open');
      socket.off('message');
      socket.off('close');
      socket.off('error');
    };
    const endSocket = (reason?: Error, emit: boolean = true): void => {
      if (ended) {
        return;
      }
      ended = true;
      detach();
      if (reason !== undefined) {
        this.closeReason = reason;
      }
      const pendingReject = this.readyReject;
      this.readyResolve = undefined;
      this.readyReject = undefined;
      if (pendingReject !== undefined) {
        pendingReject(reason ?? taggedError('SERVER_UNREACHABLE',
          'The relay connection closed before it was ready'));
      }
      this.connected = false;
      if (this.socket === socket) {
        this.socket = undefined;
        this.connectionId = undefined;
        this.connectionIdBytes = undefined;
        this.connectionIdHex = undefined;
        this.binaryRelay = false;
        this.endCurrent = undefined;
      }
      this.clearWatchdog();
      this.clearProbe();
      socket.close().catch((): boolean => false);
      if (emit) {
        this.emitClose();
      }
    };
    this.endCurrent = endSocket;

    socket.on('open', (err: BusinessError, value: Object) => {
      if (stale()) {
        return;
      }
      this.connected = true;
      this.lastHeard = Date.now();
      this.sendHello(prefetchedToken);
    });
    socket.on('message', (err: BusinessError, data: string | ArrayBuffer) => {
      if (stale()) {
        return;
      }
      this.lastHeard = Date.now();
      this.suspendGraceUsed = false;
      this.clearProbe();
      this.handleSocketMessage(data);
    });
    socket.on('close', (err: BusinessError, result: webSocket.CloseResult) => {
      if (ended) {
        return;
      }
      // Only a newer socket makes this close stale: a socket that
      // failConnection or close() cleared still has to report the close.
      if (this.socket !== undefined && stale()) {
        return;
      }
      ended = true;
      detach();
      this.clearWatchdog();
      this.clearProbe();
      if (this.readyReject !== undefined) {
        this.failConnection(taggedError('SERVER_UNREACHABLE',
          'Relay control channel closed before it was ready'));
      }
      this.connected = false;
      if (this.socket === socket) {
        this.socket = undefined;
        this.connectionId = undefined;
        this.connectionIdBytes = undefined;
        this.connectionIdHex = undefined;
        this.binaryRelay = false;
        this.endCurrent = undefined;
      }
      this.emitClose();
    });
    socket.on('error', (err: BusinessError) => {
      if (stale()) {
        return;
      }
      this.failConnection(taggedError('SERVER_UNREACHABLE',
        `RelayTransport failed to connect to ${this.url}`));
    });

    // The Relay only forwards Noise-IK ciphertext; the computer's identity is pinned
    // and authenticated inside the Noise handshake, so a relay TLS certificate cannot
    // be used to impersonate the host. Some HarmonyOS TLS stacks reject valid chains
    // issued by newer Let's Encrypt intermediates (e.g. YR2 -> Root YR), so we skip the
    // relay's server-certificate check to keep the E2E-secured link reachable.
    //
    // The Relay's front proxy rejects any WebSocket upgrade carrying an `Origin`
    // header (HTTP 403) — and HarmonyOS' WebSocket always sends `Origin: <host>`.
    // An empty header value makes HarmonyOS omit the header entirely, which the Relay
    // accepts (101). Same applies to `User-Agent`.
    const requestOptions: webSocket.WebSocketRequestOptions = {
      skipServerCertVerification: true,
      header: { 'User-Agent': '', 'Origin': '' }
    };
    socket.connect(this.url, requestOptions).catch((err: BusinessError) => {
      if (stale()) {
        return;
      }
      this.failConnection(taggedError('SERVER_UNREACHABLE',
        `RelayTransport failed (connect): code=${err?.code ?? '?'} message=${err?.message ?? '?'} url=${this.url}`));
    });

    this.startWatchdog(socket, stale);
    this.handshakeTimer = setTimeout(() => {
      if (stale()) {
        return;
      }
      this.failConnection(taggedError('SERVER_UNREACHABLE', 'Relay control handshake timed out'));
    }, this.options.handshakeTimeoutMs ?? 10000);

    return new Promise<void>((resolve: () => void, reject: (error: Error) => void) => {
      this.readyResolve = resolve;
      this.readyReject = reject;
    });
  }

  async send(data: Uint8Array): Promise<void> {
    const socket = this.socket;
    if (socket === undefined || !this.connected) {
      throw new Error('relay transport is not connected');
    }
    if (this.connectionId === undefined) {
      throw new Error('relay connection has not been authorized');
    }
    if (this.binaryRelay && this.connectionIdBytes !== undefined) {
      const frame = encodeBinaryRelayFrame(this.connectionIdBytes, this.relayCounter, data, this.maxRelayBytes);
      await waitForRelayCapacity(this.pacer, () => this.socket === socket && this.connected, frame.byteLength);
      if (this.socket !== socket || !this.connected) {
        throw new Error('relay transport is not connected');
      }
      await socket.send(toArrayBuffer(frame));
    } else {
      const payload: RelayPayload = {
        connectionId: this.connectionId,
        targetDeviceId: this.options.targetDeviceId,
        counter: this.relayCounter,
        ciphertext: toBase64Url(data)
      };
      const text = encodeControlFrame(createControlFrame('relay', payload), this.maxControlBytes, this.maxRelayBytes);
      await waitForRelayCapacity(this.pacer, () => this.socket === socket && this.connected, utf8(text).byteLength);
      if (this.socket !== socket || !this.connected) {
        throw new Error('relay transport is not connected');
      }
      await socket.send(text);
    }
    this.bytesSent += data.byteLength;
    this.relayCounter += 1;
  }

  connectionInfo(): ConnectionInfo {
    if (this.connectionId === undefined) {
      throw new Error('relay connection has not been authorized');
    }
    return {
      connectionId: this.connectionId,
      localDeviceId: this.options.deviceId,
      remoteDeviceId: this.options.targetDeviceId
    };
  }

  async sendHandshake(step: number, data: Uint8Array): Promise<void> {
    if (!this.connected || this.connectionId === undefined) {
      throw new Error('relay connection has not been authorized');
    }
    const payload: SecureHandshakePayload = {
      connectionId: this.connectionId,
      targetDeviceId: this.options.targetDeviceId,
      step: step,
      data: toBase64Url(data)
    };
    this.sendControl('secure.handshake', payload);
  }

  onHandshake(cb: HandshakeHandler): () => void {
    this.handshakeHandlers.add(cb);
    return () => {
      this.handshakeHandlers.delete(cb);
    };
  }

  /** Ask the Server for a liveness reply now; a dead socket ends itself promptly. */
  probe(timeoutMs?: number): void {
    const socket = this.socket;
    if (socket === undefined || this.connectionId === undefined || !this.connected) {
      return;
    }
    const limit = timeoutMs ?? (this.options.probeTimeoutMs ?? 10000);
    const now = Date.now();
    if (this.probeAt === 0 || now - this.pingSentAt >= Math.min(limit, 1000)) {
      this.probeNow(now);
    }
    const deadline = now + limit;
    if (this.probeTimer !== undefined && deadline >= this.probeDeadline) {
      return;
    }
    if (this.probeTimer !== undefined) {
      clearTimeout(this.probeTimer);
    }
    this.probeDeadline = deadline;
    this.probeTimer = setTimeout(() => {
      this.probeTimer = undefined;
      this.probeDeadline = 0;
      if (this.socket !== socket || this.probeAt === 0) {
        return;
      }
      // Incoming frames already clear probeAt via socket.on('message'); reaching this
      // deadline means zero bytes arrived since the first unanswered probe.
      this.endCurrent?.(taggedError('SERVER_UNREACHABLE', 'The Server stopped answering'));
    }, Math.max(0, limit));
  }

  async close(): Promise<void> {
    this.connectGen += 1;
    this.connecting = false;
    this.abortPreConnect?.();
    if (this.readyReject !== undefined) {
      this.failConnection(taggedError('SERVER_UNREACHABLE', 'Relay connection closed'));
      return;
    }
    this.clearHandshake();
    this.clearProbe();
    const end = this.endCurrent;
    if (end !== undefined) {
      end();
      return;
    }
    const socket = this.socket;
    this.socket = undefined;
    this.connectionId = undefined;
    this.connected = false;
    if (socket !== undefined) {
      await socket.close().catch(() => false);
    }
  }

  getStats(): TransportStats {
    return {
      mode: this.connected ? 'Relay' : 'Disconnected',
      connected: this.connected,
      bytesSent: this.bytesSent,
      bytesReceived: this.bytesReceived
    };
  }

  private fetchAccountToken(): Promise<string | undefined> {
    return new Promise<string | undefined>((resolve, reject) => {
      let settled = false;
      const finish = (error?: Error, value?: string): void => {
        if (settled) {
          return;
        }
        settled = true;
        if (this.abortPreConnect === onAbort) {
          this.abortPreConnect = undefined;
        }
        if (error !== undefined) {
          reject(error);
        } else {
          resolve(value);
        }
      };
      const onAbort = (): void => {
        finish(taggedError('SERVER_UNREACHABLE', 'Relay connection closed'));
      };
      this.abortPreConnect = onAbort;
      const provider = this.options.getAccountToken;
      if (provider === undefined) {
        finish(undefined, this.options.accountToken);
        return;
      }
      let fetched: string | undefined | Promise<string | undefined>;
      try {
        fetched = provider();
      } catch (error) {
        finish(undefined, this.options.accountToken);
        return;
      }
      Promise.resolve(fetched).then((token: string | undefined): void => {
        finish(undefined, token !== undefined && token.length > 0 ? token : this.options.accountToken);
      }).catch((): void => {
        finish(undefined, this.options.accountToken);
      });
    });
  }

  private offeredCapabilities(): string[] {
    return this.options.capabilities ?? [RELAY_CAPABILITY, RELAY_BINARY_CAPABILITY];
  }

  private sendHello(accountToken: string | undefined): void {
    const payload: HelloPayload = {
      role: 'client',
      deviceId: this.options.deviceId,
      identityKey: this.options.identityKey,
      accessToken: this.options.accessToken,
      protocols: [PROTOCOL_VERSION],
      capabilities: this.offeredCapabilities()
    };
    if (accountToken !== undefined && accountToken.length > 0) {
      payload.accountToken = accountToken;
    }
    try {
      this.sendControl('hello', payload);
    } catch (error) {
      this.failConnection(taggedError('SERVER_UNREACHABLE', 'Failed to send Relay hello'));
    }
  }

  private handleSocketMessage(data: string | ArrayBuffer): void {
    try {
      if (typeof data !== 'string') {
        if (!this.binaryRelay || this.connectionIdHex === undefined) {
          throw new Error('Relay control frames must be text JSON');
        }
        const bytes = new Uint8Array(data);
        const decoded = decodeBinaryRelayFrame(bytes, this.maxRelayBytes);
        if (decoded.connectionIdHex !== this.connectionIdHex || decoded.counter <= this.lastReceivedCounter) {
          throw new Error('Received a relay frame for an unknown connection');
        }
        this.lastReceivedCounter = decoded.counter;
        this.bytesReceived += decoded.ciphertext.byteLength;
        this.emit(decoded.ciphertext);
        return;
      }
      const frame: ControlFrame = decodeControlFrame(data);
      if (frame.type === 'hello.ack') {
        const payload = frame.payload as HelloAckPayload;
        if (payload.protocol !== PROTOCOL_VERSION) {
          throw new Error('Server selected an unsupported protocol version');
        }
        this.maxControlBytes = typeof payload.maxControlFrameBytes === 'number' ? payload.maxControlFrameBytes : MAX_CONTROL_FRAME_BYTES;
        this.maxRelayBytes = typeof payload.maxRelayFrameBytes === 'number' ? payload.maxRelayFrameBytes : MAX_RELAY_FRAME_BYTES;
        const negotiated = acceptNegotiatedCapabilities(this.offeredCapabilities(),
          payload.capabilities !== undefined ? payload.capabilities : []);
        if (negotiated.indexOf(RELAY_CAPABILITY) < 0) {
          throw new Error('Server did not negotiate the required Relay capability');
        }
        this.serverBinaryRelay = negotiated.indexOf(RELAY_BINARY_CAPABILITY) >= 0;
        const request: ConnectRequestPayload = { hostDeviceId: this.options.targetDeviceId };
        this.sendControl('connect.request', request);
        return;
      }
      if (frame.type === 'connect.accepted') {
        const payload = frame.payload as ConnectAcceptedPayload;
        if (typeof payload.connectionId !== 'string' || payload.connectionId.length === 0) {
          throw new Error('connect.accepted did not include a connectionId');
        }
        this.connectionId = payload.connectionId;
        const idBytes = this.serverBinaryRelay && payload.binary === true
          ? uuidToBytes(payload.connectionId)
          : undefined;
        this.connectionIdBytes = idBytes;
        this.connectionIdHex = idBytes === undefined ? undefined : uuidBytesToHex(idBytes);
        this.binaryRelay = idBytes !== undefined;
        this.finishConnection();
        return;
      }
      if (frame.type === 'connect.rejected' || frame.type === 'error') {
        const payload = frame.payload as ConnectRejectedPayload;
        const message = typeof payload.message === 'string' ? payload.message : 'Server rejected the relay connection';
        throw taggedError(payload.code ?? 'SERVER_UNREACHABLE', message);
      }
      if (frame.type === 'relay') {
        const payload = frame.payload as RelayPayload;
        if (payload.connectionId !== this.connectionId || payload.targetDeviceId !== this.options.deviceId ||
          !Number.isSafeInteger(payload.counter) || typeof payload.ciphertext !== 'string') {
          throw new Error('Received a relay frame for an unknown connection');
        }
        const bytes = fromBase64Url(payload.ciphertext);
        this.bytesReceived += bytes.byteLength;
        this.emit(bytes);
        return;
      }
      if (frame.type === 'secure.handshake') {
        const payload = frame.payload as SecureHandshakePayload;
        if (payload.connectionId !== this.connectionId || payload.targetDeviceId !== this.options.deviceId ||
          !Number.isSafeInteger(payload.step) || typeof payload.data !== 'string') {
          throw new Error('Received a secure handshake frame for an unknown connection');
        }
        const bytes = fromBase64Url(payload.data);
        this.handshakeHandlers.forEach((handler: HandshakeHandler) => {
          handler(payload.step, bytes);
        });
        return;
      }
      if (frame.type === 'ping') {
        this.sendControl('pong', frame.payload);
      }
    } catch (error) {
      this.failConnection(error instanceof Error ? error : new Error('Invalid relay control frame'));
    }
  }

  private sendControl(type: string, payload: Object): void {
    const socket = this.socket;
    if (socket === undefined || !this.connected) {
      throw new Error('relay control socket is not open');
    }
    const text = encodeControlFrame(createControlFrame(type, payload), this.maxControlBytes, this.maxRelayBytes);
    socket.send(text).catch(() => undefined);
  }

  private finishConnection(): void {
    this.clearHandshake();
    const resolve = this.readyResolve;
    this.readyResolve = undefined;
    this.readyReject = undefined;
    if (resolve !== undefined) {
      resolve();
    }
  }

  private failConnection(error: Error): void {
    this.clearHandshake();
    const reject = this.readyReject;
    this.readyResolve = undefined;
    this.readyReject = undefined;
    if (reject === undefined) {
      // Already ready: giving up on the socket is a close, reported at once.
      const end = this.endCurrent;
      if (end !== undefined) {
        end(error);
        return;
      }
      this.closeReason = error;
      return;
    }
    reject(error);
    // A socket that never became ready is ended quietly — its late close
    // event must not be reported as a dropped connection.
    const end = this.endCurrent;
    if (end !== undefined) {
      end(undefined, false);
    }
  }

  private clearHandshake(): void {
    if (this.handshakeTimer !== undefined) {
      clearTimeout(this.handshakeTimer);
      this.handshakeTimer = undefined;
    }
  }

  private startWatchdog(socket: webSocket.WebSocket, stale: () => boolean): void {
    this.clearWatchdog();
    const watchdogIntervalMs = this.options.watchdogIntervalMs ?? 5000;
    const probeTimeoutMs = this.options.probeTimeoutMs ?? 10000;
    const silenceMs = this.options.watchdogSilenceMs ?? 15000;
    const wakeGapMs = watchdogIntervalMs * 2;
    const suspendJumpMs = Math.max(wakeGapMs, probeTimeoutMs);
    let lastTick = Date.now();
    this.watchdog = setInterval(() => {
      if (stale()) {
        return;
      }
      const now = Date.now();
      const tickGap = now - lastTick;
      lastTick = now;
      if (this.connectionId === undefined) {
        return;
      }
      // On mobile OSes, timers freeze while the app is suspended and may fire
      // before queued socket frames. Grant at most one wake grace probe per
      // silence stretch so a repeatedly throttled timer still declares a
      // genuinely dead socket closed. Mid-probe checks `wakeGapMs` (2 *
      // interval) independently of `probeTimeoutMs` so longer mobile probe
      // windows still detect a short stall instead of killing the socket on wake.
      const stalledWhileProbing = this.probeAt > 0 && tickGap >= wakeGapMs;
      if ((tickGap >= suspendJumpMs || stalledWhileProbing) && !this.suspendGraceUsed) {
        this.suspendGraceUsed = true;
        if (this.probeTimer === undefined || now >= this.probeDeadline || stalledWhileProbing) {
          this.clearProbe();
          this.probe(probeTimeoutMs);
        }
        return;
      }
      if (this.probeAt > 0) {
        if (now - Math.max(this.lastHeard, this.probeAt) >= probeTimeoutMs) {
          this.endCurrent?.(taggedError('SERVER_UNREACHABLE', 'The Server stopped answering'));
        } else if (now - this.pingSentAt >= Math.max(1000, Math.floor(probeTimeoutMs / 2))) {
          this.probeNow(now);
        }
        return;
      }
      if (now - this.lastHeard >= silenceMs) {
        this.probeNow(now);
      }
    }, watchdogIntervalMs);
  }

  private clearWatchdog(): void {
    if (this.watchdog !== undefined) {
      clearInterval(this.watchdog);
      this.watchdog = undefined;
    }
  }

  private clearProbe(): void {
    this.probeAt = 0;
    this.pingSentAt = 0;
    this.probeDeadline = 0;
    if (this.probeTimer !== undefined) {
      clearTimeout(this.probeTimer);
      this.probeTimer = undefined;
    }
  }

  private probeNow(now: number): void {
    if (this.socket === undefined) {
      return;
    }
    if (this.probeAt === 0) {
      this.probeAt = now;
    }
    this.pingSentAt = now;
    const payload: PingPayload = { nonce: now };
    try {
      this.sendControl('ping', payload);
    } catch (error) {
      this.endCurrent?.(taggedError('SERVER_UNREACHABLE', 'The Server stopped answering'));
    }
  }
}
