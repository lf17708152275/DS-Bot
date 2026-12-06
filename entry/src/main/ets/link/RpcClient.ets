import {
  createRpcRequest,
  decodeMessage,
  encodeMessage,
  EventPayload,
  RemoteMessage,
  RpcErrorPayload,
  RpcResponsePayload
} from './Frames';
import { RemoteTransport, TransportStats } from './Transport';

export class RpcClientError extends Error {
  code: string;

  constructor(code: string, message: string) {
    super(message);
    this.code = code;
  }
}

export interface RpcOptions {
  timeoutMs?: number;
}

class PendingCall {
  method: string = '';
  timer: number = 0;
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

/** Request and reply over one secure transport. A call is sent once. */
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

  rpc<T>(method: string, params: Object, options: RpcOptions = {}): Promise<T> {
    const timeoutMs = validTimeout(options.timeoutMs) ?? this.timeoutMs;
    const request = createRpcRequest(method, params);
    const wire = encodeMessage(request);
    const result = new Promise<Object>((resolve, reject) => {
      const timer = setTimeout(() => {
        this.rejectPending(request.id, 'RPC_TIMEOUT', `RPC ${method} timed out after ${timeoutMs}ms`);
      }, timeoutMs);
      const call = new PendingCall();
      call.method = method;
      call.timer = timer;
      call.done = (value: Object): void => {
        resolve(value);
      };
      call.fail = (code: string, message: string): void => {
        reject(new RpcClientError(code, message));
      };
      this.pending.set(request.id, call);
    });
    try {
      this.transport.send(wire).catch((error: Error) => {
        this.rejectPending(request.id, 'TRANSPORT_CLOSED', this.sendErrorMessage(error));
      });
    } catch (error) {
      this.rejectPending(request.id, 'TRANSPORT_CLOSED', this.sendErrorMessage(error instanceof Error ? error : new Error('link send failed')));
    }
    return result.then((value: Object): T => value as T);
  }

  onEvent(handler: RpcEventHandler): () => void {
    this.eventHandlers.add(handler);
    return () => {
      this.eventHandlers.delete(handler);
    };
  }

  onClose(handler: RpcCloseHandler): () => void {
    this.closeHandlers.add(handler);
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
    this.rejectAll('CLIENT_CLOSED');
    this.notifyClose();
    await this.transport.close();
  }

  private handleTransportClose(): void {
    this.rejectAll('TRANSPORT_CLOSED');
    this.notifyClose();
  }

  private handleMessage(data: Uint8Array): void {
    let message: RemoteMessage;
    try {
      message = decodeMessage(data);
    } catch (error) {
      return;
    }
    if (message.type === 'rpc.response') {
      const payload = message.payload as RpcResponsePayload;
      const call = this.takePending(payload.requestId);
      if (call !== undefined) {
        call.done(payload.result);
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
    return call;
  }

  private rejectPending(requestId: string, code: string, message: string): void {
    const call = this.takePending(requestId);
    if (call !== undefined) {
      call.fail(code, message);
    }
  }

  private rejectAll(code: string): void {
    const ids: string[] = [];
    this.pending.forEach((value: PendingCall, key: string) => {
      ids.push(key);
    });
    for (let i = 0; i < ids.length; i += 1) {
      const call = this.takePending(ids[i]);
      if (call !== undefined) {
        call.fail(code, `RPC ${call.method} ended because the link closed`);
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
