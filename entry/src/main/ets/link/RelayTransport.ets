import { webSocket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  ConnectAcceptedPayload,
  ConnectRejectedPayload,
  ConnectRequestPayload,
  ControlFrame,
  createControlFrame,
  decodeControlFrame,
  encodeControlFrame,
  HelloAckPayload,
  HelloPayload,
  MAX_CONTROL_FRAME_BYTES,
  MAX_RELAY_FRAME_BYTES,
  PROTOCOL_VERSION,
  RelayPayload,
  SecureHandshakePayload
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

const RELAY_CAPABILITY: string = 'transport.relay';

export class RelayTransportOptions {
  deviceId: string = '';
  identityKey: string = '';
  accessToken: string = '';
  targetDeviceId: string = '';
  pairingCode: string = '';
  capabilities?: string[];
  handshakeTimeoutMs?: number;
  watchdogIntervalMs?: number;
  watchdogSilenceMs?: number;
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
  private relayCounter: number = 0;
  closeReason: Error | undefined = undefined;
  private readyResolve: (() => void) | undefined = undefined;
  private readyReject: ((error: Error) => void) | undefined = undefined;
  private handshakeTimer: number | undefined = undefined;
  private watchdog: number | undefined = undefined;
  private probeTimer: number | undefined = undefined;
  private maxControlBytes: number = MAX_CONTROL_FRAME_BYTES;
  private maxRelayBytes: number = MAX_RELAY_FRAME_BYTES;
  private lastHeard: number = 0;
  private probeAt: number = 0;
  private pingSentAt: number = 0;
  private probeDeadline: number = 0;
  private endCurrent: ((reason?: Error, emit?: boolean) => void) | undefined = undefined;

  constructor(url: string, options: RelayTransportOptions) {
    super();
    this.url = url;
    this.options = options;
  }

  async connect(): Promise<void> {
    if (this.socket !== undefined) {
      return;
    }
    const socket = webSocket.createWebSocket();
    this.socket = socket;
    this.connected = false;
    this.connectionId = undefined;
    this.closeReason = undefined;
    this.relayCounter = 0;
    this.maxControlBytes = MAX_CONTROL_FRAME_BYTES;
    this.maxRelayBytes = MAX_RELAY_FRAME_BYTES;
    this.lastHeard = Date.now();
    this.clearProbe();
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
      this.sendHello();
    });
    socket.on('message', (err: BusinessError, data: string | ArrayBuffer) => {
      if (stale()) {
        return;
      }
      this.lastHeard = Date.now();
      this.clearProbe();
      this.handleSocketMessage(data);
    });
    socket.on('close', (err: BusinessError, result: webSocket.CloseResult) => {
      if (ended) {
        return;
      }
      if (this.socket !== undefined && stale()) {
        return;
      }
      endSocket(undefined, true);
    });
    socket.on('error', (err: BusinessError) => {
      if (stale()) {
        return;
      }
      this.failConnection(taggedError('SERVER_UNREACHABLE',
        `RelayTransport failed (socket error): code=${err?.code ?? '?'} message=${err?.message ?? '?'} url=${this.url}`));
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
    const payload: RelayPayload = {
      connectionId: this.connectionId,
      targetDeviceId: this.options.targetDeviceId,
      counter: this.relayCounter,
      ciphertext: toBase64Url(data)
    };
    const frame = encodeControlFrame(createControlFrame('relay', payload), this.maxControlBytes, this.maxRelayBytes);
    await waitForRelayCapacity(this.pacer, () => this.socket === socket && this.connected, utf8(frame).byteLength);
    if (this.socket !== socket || !this.connected) {
      throw new Error('relay transport is not connected');
    }
    await socket.send(frame);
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
      this.endCurrent?.(taggedError('SERVER_UNREACHABLE', 'The Server stopped answering'));
    }, Math.max(0, limit));
  }

  async close(): Promise<void> {
    if (this.handshakeTimer !== undefined) {
      clearTimeout(this.handshakeTimer);
      this.handshakeTimer = undefined;
    }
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

  private offeredCapabilities(): string[] {
    return this.options.capabilities ?? [RELAY_CAPABILITY];
  }

  private sendHello(): void {
    const payload: HelloPayload = {
      role: 'client',
      deviceId: this.options.deviceId,
      identityKey: this.options.identityKey,
      accessToken: this.options.accessToken,
      protocols: [PROTOCOL_VERSION],
      capabilities: this.offeredCapabilities()
    };
    if (this.options.pairingCode.length > 0) {
      payload.pairingCode = this.options.pairingCode;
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
        throw new Error('Relay control frames must be text JSON');
      }
      const frame: ControlFrame = decodeControlFrame(data);
      if (frame.type === 'hello.ack') {
        const payload = frame.payload as HelloAckPayload;
        if (payload.protocol !== PROTOCOL_VERSION) {
          throw new Error('Server selected an unsupported protocol version');
        }
        this.maxControlBytes = typeof payload.maxControlFrameBytes === 'number' ? payload.maxControlFrameBytes : MAX_CONTROL_FRAME_BYTES;
        this.maxRelayBytes = typeof payload.maxRelayFrameBytes === 'number' ? payload.maxRelayFrameBytes : MAX_RELAY_FRAME_BYTES;
        const negotiated = payload.capabilities ?? [];
        if (negotiated.indexOf(RELAY_CAPABILITY) < 0) {
          throw new Error('Server did not negotiate the required Relay capability');
        }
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
          typeof payload.counter !== 'number' || typeof payload.ciphertext !== 'string') {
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
          typeof payload.step !== 'number' || typeof payload.data !== 'string') {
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
    if (this.handshakeTimer !== undefined) {
      clearTimeout(this.handshakeTimer);
      this.handshakeTimer = undefined;
    }
    const resolve = this.readyResolve;
    this.readyResolve = undefined;
    this.readyReject = undefined;
    if (resolve !== undefined) {
      resolve();
    }
  }

  private failConnection(error: Error): void {
    if (this.handshakeTimer !== undefined) {
      clearTimeout(this.handshakeTimer);
      this.handshakeTimer = undefined;
    }
    const reject = this.readyReject;
    this.readyResolve = undefined;
    this.readyReject = undefined;
    if (reject === undefined) {
      const end = this.endCurrent;
      if (end !== undefined) {
        end(error);
        return;
      }
      this.closeReason = error;
      return;
    }
    reject(error);
    const end = this.endCurrent;
    if (end !== undefined) {
      end(undefined, false);
    }
  }

  private startWatchdog(socket: webSocket.WebSocket, stale: () => boolean): void {
    this.clearWatchdog();
    this.watchdog = setInterval(() => {
      if (stale() || !this.connected || this.connectionId === undefined) {
        return;
      }
      const now = Date.now();
      if (this.probeAt > 0) {
        if (now - Math.max(this.lastHeard, this.probeAt) >= (this.options.probeTimeoutMs ?? 10000)) {
          this.endCurrent?.(taggedError('SERVER_UNREACHABLE', 'The Server stopped answering'));
        }
        return;
      }
      if (now - this.lastHeard >= (this.options.watchdogSilenceMs ?? 15000)) {
        this.probeNow(now);
      }
    }, this.options.watchdogIntervalMs ?? 5000);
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