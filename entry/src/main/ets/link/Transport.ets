import { MAX_RELAY_BYTES_PER_SECOND, MAX_RELAY_FRAME_BYTES, MAX_RELAY_FRAMES_PER_SECOND } from './Frames';

export interface TransportStats {
  mode: string;
  connected: boolean;
  bytesSent: number;
  bytesReceived: number;
}

export type MessageHandler = (data: Uint8Array) => void;
export type CloseHandler = () => void;

export interface RemoteTransport {
  connect(): Promise<void>;
  send(data: Uint8Array): Promise<void>;
  onMessage(cb: MessageHandler): () => void;
  onClose(cb: CloseHandler): () => void;
  probe(timeoutMs?: number): void;
  close(): Promise<void>;
  getStats(): TransportStats;
  supportsBinary?(): boolean;
}

export interface ConnectionInfo {
  connectionId: string;
  localDeviceId: string;
  remoteDeviceId: string;
}

export type HandshakeHandler = (step: number, data: Uint8Array) => void;

export interface SecureHandshakeTransport extends RemoteTransport {
  connectionInfo(): ConnectionInfo;
  sendHandshake(step: number, data: Uint8Array): Promise<void>;
  onHandshake(cb: HandshakeHandler): () => void;
  closeReason: Error | undefined;
}

export abstract class BaseTransport implements RemoteTransport {
  protected handlers: Set<MessageHandler> = new Set<MessageHandler>();
  protected closeHandlers: Set<CloseHandler> = new Set<CloseHandler>();

  onMessage(cb: MessageHandler): () => void {
    this.handlers.add(cb);
    return () => {
      this.handlers.delete(cb);
    };
  }

  onClose(cb: CloseHandler): () => void {
    this.closeHandlers.add(cb);
    return () => {
      this.closeHandlers.delete(cb);
    };
  }

  protected emit(data: Uint8Array): void {
    this.handlers.forEach((handler: MessageHandler) => {
      handler(data);
    });
  }

  protected emitClose(): void {
    this.closeHandlers.forEach((handler: CloseHandler) => {
      handler();
    });
  }

  abstract connect(): Promise<void>;
  abstract send(data: Uint8Array): Promise<void>;
  abstract probe(timeoutMs?: number): void;
  abstract close(): Promise<void>;
  abstract getStats(): TransportStats;
}

// Bounds Relay buffering without changing frame order. OHOS WebSocket does not
// expose bufferedAmount, so pacing uses a per-socket time budget.
export class RelayPacer {
  nextAt: number = 0;
}

export async function waitForRelayCapacity(pacer: RelayPacer, isOpen: () => boolean, wireBytes: number): Promise<void> {
  const now = Date.now();
  const due = Math.max(now, pacer.nextAt);
  const byteInterval = wireBytes > 0
    ? (1000 * wireBytes) / (MAX_RELAY_BYTES_PER_SECOND - MAX_RELAY_FRAME_BYTES)
    : 0;
  const interval = Math.max(1000 / (MAX_RELAY_FRAMES_PER_SECOND - 1), byteInterval);
  pacer.nextAt = due + interval;
  if (due > now) {
    const waitMs = Math.ceil(due - now);
    await new Promise<void>((resolve: () => void) => {
      setTimeout(resolve, waitMs);
    });
  }
  if (!isOpen()) {
    throw new Error('Relay transport closed');
  }
}