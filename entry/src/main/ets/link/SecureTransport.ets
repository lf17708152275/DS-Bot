import {
  MessageHandler,
  RemoteTransport,
  SecureHandshakeTransport,
  TransportStats
} from './Transport';
import { SecureMessageCodec } from './Frames';
import { createNoisePrologue, NoiseIkSession } from './Noise';
import { utf8, utf8Decode } from './Crypto';
import { hilog } from '@kit.PerformanceAnalysisKit';

const LOG_DOMAIN: number = 0x4453;

/** What each side may ask the other for inside the encrypted handshake. */
export const BINARY_RPC_FEATURE: string = 'binary-rpc';

export interface SecureIdentity {
  deviceId: string;
  publicKey: string;
  privateKey: string;
}

export interface PairedHost {
  deviceId: string;
  identityKey: string;
}

export interface HandshakeHello {
  name?: string;
  pairingCode?: string;
  features?: string[];
}

const MAX_HELLO_NAME: number = 64;
const MAX_HELLO_CODE: number = 128;
const MAX_HELLO_FEATURES: number = 16;
const MAX_HELLO_FEATURE_LENGTH: number = 32;

export function encodeHandshakeHello(hello: HandshakeHello): Uint8Array {
  return utf8(JSON.stringify(checkHello(hello)));
}

export function decodeHandshakeHello(data: Uint8Array): HandshakeHello {
  if (data.byteLength === 0) {
    return {};
  }
  const parsed: Object | null = JSON.parse(utf8Decode(data)) as Object | null;
  if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
    throw new Error('The handshake hello is invalid.');
  }
  return checkHello(parsed as HandshakeHello);
}

function checkHello(raw: HandshakeHello): HandshakeHello {
  const hello: HandshakeHello = {};
  if (raw.name !== undefined) {
    if (typeof raw.name !== 'string' || raw.name.length > MAX_HELLO_NAME) {
      throw new Error('The device name is invalid.');
    }
    hello.name = raw.name;
  }
  if (raw.pairingCode !== undefined) {
    if (typeof raw.pairingCode !== 'string' || raw.pairingCode.length === 0 || raw.pairingCode.length > MAX_HELLO_CODE) {
      throw new Error('The pairing code is invalid.');
    }
    hello.pairingCode = raw.pairingCode;
  }
  if (raw.features !== undefined) {
    if (!Array.isArray(raw.features) || raw.features.length > MAX_HELLO_FEATURES) {
      throw new Error('The handshake features are invalid.');
    }
    for (let i = 0; i < raw.features.length; i += 1) {
      const item = raw.features[i];
      if (typeof item !== 'string' || item.length === 0 || item.length > MAX_HELLO_FEATURE_LENGTH) {
        throw new Error('The handshake features are invalid.');
      }
    }
    hello.features = raw.features;
  }
  return hello;
}

/** End-to-end Noise channel from this phone to one paired computer, over any carrier. */
export class SecureTransport implements RemoteTransport {
  private noise: NoiseIkSession | undefined = undefined;
  private unsubscribeInner: (() => void) | undefined = undefined;
  private readonly incoming: SecureMessageCodec = new SecureMessageCodec();
  private readonly outgoing: SecureMessageCodec = new SecureMessageCodec();
  private closed: boolean = false;
  private sendTail: Promise<void> = Promise.resolve();
  private readonly inner: SecureHandshakeTransport;
  private readonly identity: SecureIdentity;
  private readonly host: PairedHost;
  private readonly hello: HandshakeHello;
  private readonly handshakeTimeoutMs: number;
  private remoteHello: HandshakeHello | undefined = undefined;

  constructor(inner: SecureHandshakeTransport, identity: SecureIdentity, host: PairedHost,
    hello: HandshakeHello = {}, handshakeTimeoutMs: number = 10000) {
    this.inner = inner;
    this.identity = identity;
    this.host = host;
    this.hello = hello;
    this.handshakeTimeoutMs = handshakeTimeoutMs;
    if (host.identityKey.length === 0) {
      throw new Error('The paired computer has no identity key.');
    }
  }

  async connect(): Promise<void> {
    this.closed = false;
    this.incoming.reset();
    this.outgoing.reset();
    await this.inner.connect();
    const info = this.inner.connectionInfo();
    if (info.localDeviceId !== this.identity.deviceId || info.remoteDeviceId !== this.host.deviceId) {
      await this.inner.close();
      throw new Error('The Server connected this phone to a different device.');
    }
    const noise = new NoiseIkSession(
      this.identity.privateKey,
      this.identity.publicKey,
      this.host.identityKey,
      createNoisePrologue(info.connectionId, this.host.deviceId, this.identity.deviceId)
    );
    this.noise = noise;
    hilog.info(LOG_DOMAIN, 'DSBot', 'sec.connect noise ready');
    try {
      const localHello: HandshakeHello = {};
      localHello.name = this.hello.name;
      localHello.pairingCode = this.hello.pairingCode;
      localHello.features = this.hello.features !== undefined ? this.hello.features : [BINARY_RPC_FEATURE];
      const reply = await this.waitForResponder(noise, localHello);
      this.remoteHello = decodeHandshakeHello(reply);
      hilog.info(LOG_DOMAIN, 'DSBot', 'sec.connect handshake ok reply=%{public}d', reply.byteLength);
    } catch (error) {
      const code = (error as object as Record<string, Object>)['code'];
      hilog.error(LOG_DOMAIN, 'DSBot', 'sec.connect fail code=%{public}s msg=%{public}s',
        code === undefined ? 'none' : String(code),
        error instanceof Error ? error.message : String(error));
      noise.destroy();
      this.noise = undefined;
      await this.inner.close();
      throw error instanceof Error ? error : new Error('The secure handshake failed.');
    }
  }

  async send(data: Uint8Array): Promise<void> {
    const run = this.sendTail.then(() => this.sendNow(data));
    this.sendTail = run.catch((): void => undefined);
    return run;
  }

  onMessage(cb: MessageHandler): () => void {
    if (this.unsubscribeInner !== undefined) {
      this.unsubscribeInner();
    }
    this.unsubscribeInner = this.inner.onMessage((data: Uint8Array) => {
      const noise = this.noise;
      if (noise === undefined || !noise.complete || this.closed) {
        return;
      }
      let message: Uint8Array | undefined = undefined;
      try {
        message = this.incoming.decode(noise.decrypt(data));
      } catch (error) {
        this.close().catch((): void => undefined);
        return;
      }
      if (message !== undefined) {
        cb(message);
      }
    });
    return () => {
      if (this.unsubscribeInner !== undefined) {
        this.unsubscribeInner();
        this.unsubscribeInner = undefined;
      }
    };
  }

  onClose(handler: () => void): () => void {
    return this.inner.onClose(handler);
  }

  probe(timeoutMs?: number): void {
    this.inner.probe(timeoutMs);
  }

  async close(): Promise<void> {
    if (this.closed) {
      return;
    }
    this.closed = true;
    if (this.unsubscribeInner !== undefined) {
      this.unsubscribeInner();
      this.unsubscribeInner = undefined;
    }
    this.incoming.reset();
    this.outgoing.reset();
    this.noise?.destroy();
    this.noise = undefined;
    await this.inner.close();
  }

  getStats(): TransportStats {
    return this.inner.getStats();
  }

  /** Whether both sides negotiated raw binary sidecar RPC payloads over Noise. */
  supportsBinary(): boolean {
    return this.remoteHello !== undefined && this.remoteHello.features !== undefined &&
      this.remoteHello.features.indexOf(BINARY_RPC_FEATURE) >= 0;
  }

  hostHello(): HandshakeHello | undefined {
    return this.remoteHello;
  }

  private async sendNow(data: Uint8Array): Promise<void> {
    const frames = this.outgoing.encode(data);
    try {
      for (let i = 0; i < frames.length; i += 1) {
        await this.inner.send(this.requireNoise().encrypt(frames[i]));
      }
    } catch (error) {
      await this.close().catch((): void => undefined);
      throw error instanceof Error ? error : new Error('The secure channel send failed.');
    }
  }

  private requireNoise(): NoiseIkSession {
    if (this.noise === undefined || !this.noise.complete || this.closed) {
      throw new Error('The secure channel is not connected.');
    }
    return this.noise;
  }

  private waitForResponder(noise: NoiseIkSession, hello: HandshakeHello): Promise<Uint8Array> {
    return new Promise<Uint8Array>((resolve: (value: Uint8Array) => void, reject: (error: Error) => void) => {
      let settled = false;
      const finish = (error?: Error, reply: Uint8Array = new Uint8Array(0)): void => {
        if (settled) {
          return;
        }
        settled = true;
        clearTimeout(timer);
        unsubscribe();
        unsubscribeClose();
        if (error === undefined) {
          resolve(reply);
        } else {
          reject(error);
        }
      };
      const timer = setTimeout(() => {
        finish(new Error('The secure handshake timed out.'));
      }, this.handshakeTimeoutMs);
      const unsubscribe = this.inner.onHandshake((step: number, data: Uint8Array) => {
        if (settled) {
          return;
        }
        try {
          if (step !== 2) {
            throw new Error('The secure handshake arrived out of order.');
          }
          const reply = noise.readHandshake(data);
          if (!noise.complete) {
            throw new Error('The secure handshake did not complete.');
          }
          finish(undefined, reply);
        } catch (error) {
          finish(error instanceof Error ? error : new Error('The secure handshake failed.'));
        }
      });
      const unsubscribeClose = this.inner.onClose(() => {
        const reason = this.inner.closeReason;
        finish(reason ?? new Error('The link closed during the secure handshake.'));
      });
      const helloBytes = encodeHandshakeHello(hello);
      hilog.info(LOG_DOMAIN, 'DSBot', 'sec.hello bytes=%{public}d fields=%{public}d',
        helloBytes.byteLength, Object.keys(hello).length);
      this.inner.sendHandshake(1, noise.writeHandshake(helloBytes)).catch((error: Error) => {
        finish(error instanceof Error ? error : new Error('The secure handshake failed.'));
      });
    });
  }
}