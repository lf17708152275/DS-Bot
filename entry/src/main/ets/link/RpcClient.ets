import {
  createRpcRequest,
  decodeMessageWithBinary,
  encodeMessage,
  EventPayload,
  MessageWithBinary,
  RemoteMessage,
  RpcErrorPayload,
  RpcResponsePayload
} from './Frames';
import { LinkAbortSignal } from './Abort';
import { RemoteTransport, TransportStats } from './Transport';

export class RpcClientError extends Error {
  code: string;

  constructor(code: string, message: string) {
    super(message);
    this.code = code;
    this.name = 'RpcClientError';
  }
}

export interface RpcOptions {
  timeoutMs?: number;
  /** 中止在途调用：abort 时按 RPC_ABORTED 结算（RN rpc-client 的 `{ signal }`）。 */
  signal?: LinkAbortSignal;
}

/** Reply shape of {@link RpcClient.rpcBinary}: JSON result plus a raw binary sidecar. */
export interface BinaryRpcReply<T> {
  result: T;
  binary?: Uint8Array;
}

class PendingCall {
  method: string = '';
  binaryResult: boolean = false;
  timer: number = 0;
  removeAbort: (() => void) | undefined = undefined;
  done: (value: Object) => void = () => undefined;
  fail: (code: string, message: string) => void = () => undefined;
}

export type RpcEventHandler = (event: EventPayload) => void;
export type RpcCloseHandler = () => void;

function validTimeout(value: number | undefined): number | undefined {
  if (value === undefined) {
    return undefined;
  }
  if (Number.isSafeInteger(value) && value > 0 && value <= 2147483647) {
    return value;
  }
  return undefined;
}

/**
 * Request and reply over one secure transport. A call is sent once: a timeout
 * or a closed link fails the call and never sends it again.
 */
export class RpcClient {
  private readonly pending: Map<string, PendingCall> = new Map<string, PendingCall>();
  private readonly eventHandlers: Set<RpcEventHandler> = new Set<RpcEventHandler>();
  private readonly closeHandlers: Set<RpcCloseHandler> = new Set<RpcCloseHandler>();
  private unsubscribeTransport: (() => void) | undefined = undefined;
  private unsubscribeClose: (() => void) | undefined = undefined;
  private closeNotified: boolean = false;
  private readonly transport: RemoteTransport;
  private readonly timeoutMs: number;

  constructor(transport: RemoteTransport, timeoutMs: number = 30000) {
    this.transport = transport;
    this.timeoutMs = timeoutMs;
  }

  async connect(): Promise<void> {
    if (this.unsubscribeTransport !== undefined) {
      return;
    }
    this.closeNotified = false;
    this.unsubscribeTransport = this.transport.onMessage((data: Uint8Array) => {
      this.handleMessage(data);
    });
    this.unsubscribeClose = this.transport.onClose(() => {
      this.handleTransportClose();
    });
    try {
      await this.transport.connect();
    } catch (error) {
      this.unsubscribeTransport();
      this.unsubscribeTransport = undefined;
      if (this.unsubscribeClose !== undefined) {
        this.unsubscribeClose();
        this.unsubscribeClose = undefined;
      }
      throw error instanceof Error ? error : new Error('link connect failed');
    }
  }

  supportsBinary(): boolean {
    return this.transport.supportsBinary !== undefined && this.transport.supportsBinary() === true;
  }

  rpc<T>(method: string, params: Object, options: RpcOptions = {}): Promise<T> {
    return this.sendRpc(method, params, undefined, false, options).then((value: Object): T => value as T);
  }

  /** Same call carrying an optional raw binary sidecar, replied the same way (zero base64). */
  rpcBinary<T>(method: string, params: Object, binary: Uint8Array | undefined,
    options: RpcOptions = {}): Promise<BinaryRpcReply<T>> {
    if (binary !== undefined && !this.supportsBinary()) {
      return Promise.reject(new RpcClientError('RPC_ABORTED', `RPC ${method} requires binary support`));
    }
    return this.sendRpc(method, params, binary, true, options)
      .then((value: Object): BinaryRpcReply<T> => value as BinaryRpcReply<T>);
  }

  onEvent(handler: RpcEventHandler): () => void {
    this.eventHandlers.add(handler);
    return () => {
      this.eventHandlers.delete(handler);
    };
  }

  onClose(handler: RpcCloseHandler): () => void {
    this.closeHandlers.add(handler);
    if (this.closeNotified) {
      setTimeout(() => {
        if (this.closeHandlers.has(handler)) {
          handler();
        }
      }, 0);
    }
    return () => {
      this.closeHandlers.delete(handler);
    };
  }

  getStats(): TransportStats {
    return this.transport.getStats();
  }

  probe(timeoutMs?: number): void {
    this.transport.probe(timeoutMs);
  }

  async close(): Promise<void> {
    if (this.unsubscribeTransport !== undefined) {
      this.unsubscribeTransport();
      this.unsubscribeTransport = undefined;
    }
    if (this.unsubscribeClose !== undefined) {
      this.unsubscribeClose();
      this.unsubscribeClose = undefined;
    }
    this.rejectAll('CLIENT_CLOSED', 'ended because the client closed');
    this.notifyClose();
    await this.transport.close();
  }

  private sendRpc(method: string, params: Object, binary: Uint8Array | undefined, binaryResult: boolean,
    options: RpcOptions): Promise<Object> {
    const signal = options.signal;
    if (signal !== undefined && signal.aborted) {
      return Promise.reject(rpcAbortedError(method));
    }
    const timeoutMs = validTimeout(options.timeoutMs) ?? this.timeoutMs;
    const request = createRpcRequest(method, params);
    const wire = encodeMessage(request, binary);
    const result = new Promise<Object>((resolve, reject) => {
      const timer = setTimeout(() => {
        this.rejectPending(request.id, 'RPC_TIMEOUT', `RPC ${method} timed out after ${timeoutMs}ms`);
      }, timeoutMs);
      const call = new PendingCall();
      call.method = method;
      call.binaryResult = binaryResult;
      call.timer = timer;
      call.done = (value: Object): void => {
        resolve(value);
      };
      call.fail = (code: string, message: string): void => {
        reject(new RpcClientError(code, message));
      };
      if (signal !== undefined) {
        const onAbort = (): void => {
          if (this.pending.get(request.id) === call) {
            this.rejectPending(request.id, 'RPC_ABORTED', `RPC ${method} was aborted`);
          }
        };
        signal.addEventListener(onAbort);
        call.removeAbort = (): void => {
          signal.removeEventListener(onAbort);
        };
      }
      this.pending.set(request.id, call);
    });
    // The write is not awaited, so a timeout or close still settles a call whose send stalls.
    try {
      this.transport.send(wire).catch((error: Error) => {
        this.rejectPending(request.id, 'TRANSPORT_CLOSED', this.sendErrorMessage(error));
      });
    } catch (error) {
      this.rejectPending(request.id, 'TRANSPORT_CLOSED', this.sendErrorMessage(error instanceof Error ? error : new Error('link send failed')));
    }
    return result;
  }

  private handleTransportClose(): void {
    this.rejectAll('TRANSPORT_CLOSED', 'ended because the link closed');
    this.notifyClose();
  }

  private handleMessage(data: Uint8Array): void {
    let decoded: MessageWithBinary;
    try {
      decoded = decodeMessageWithBinary(data);
    } catch (error) {
      return;
    }
    const message: RemoteMessage = decoded.message;
    if (message.type === 'rpc.response') {
      const payload = message.payload as RpcResponsePayload;
      const call = this.takePending(payload.requestId);
      if (call !== undefined) {
        if (call.binaryResult) {
          const reply: BinaryRpcReply<Object> = { result: payload.result, binary: decoded.binary };
          call.done(reply);
        } else {
          call.done(payload.result);
        }
      }
    } else if (message.type === 'rpc.error') {
      const payload = message.payload as RpcErrorPayload;
      const call = this.takePending(payload.requestId);
      if (call !== undefined) {
        call.fail(typeof payload.code === 'string' ? payload.code : 'RPC_ERROR',
          typeof payload.message === 'string' ? payload.message : 'RPC failed');
      }
    } else if (message.type === 'event') {
      const payload = message.payload as EventPayload;
      this.eventHandlers.forEach((handler: RpcEventHandler) => {
        handler(payload);
      });
    }
  }

  private takePending(requestId: string): PendingCall | undefined {
    const call = this.pending.get(requestId);
    if (call === undefined) {
      return undefined;
    }
    this.pending.delete(requestId);
    clearTimeout(call.timer);
    if (call.removeAbort !== undefined) {
      call.removeAbort();
    }
    return call;
  }

  private rejectPending(requestId: string, code: string, message: string): void {
    const call = this.takePending(requestId);
    if (call !== undefined) {
      call.fail(code, message);
    }
  }

  private rejectAll(code: string, reason: string): void {
    const ids: string[] = [];
    this.pending.forEach((value: PendingCall, key: string) => {
      ids.push(key);
    });
    for (let i = 0; i < ids.length; i += 1) {
      const call = this.takePending(ids[i]);
      if (call !== undefined) {
        call.fail(code, `RPC ${call.method} ${reason}`);
      }
    }
  }

  private notifyClose(): void {
    if (this.closeNotified) {
      return;
    }
    this.closeNotified = true;
    this.closeHandlers.forEach((handler: RpcCloseHandler) => {
      handler();
    });
  }

  private sendErrorMessage(error: Error): string {
    return error.message.length > 0 ? error.message : 'link send failed';
  }
}

function rpcAbortedError(method: string): RpcClientError {
  return new RpcClientError('RPC_ABORTED', `RPC ${method} was aborted`);
}
