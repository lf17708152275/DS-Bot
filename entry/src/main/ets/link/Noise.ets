import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  aeadDecrypt,
  aeadEncrypt,
  concatBytes,
  dh,
  generateX25519,
  hkdf,
  noiseNonce,
  priKeyFromRaw,
  pubKeyFromRaw,
  publicRawOf,
  sha256,
  transportNonce,
  utf8
} from './Crypto';
import { fromBase64Url } from './Keys';

export const NOISE_IK_PROTOCOL: string = 'Noise_IK_25519_ChaChaPoly_SHA256';

const EMPTY: Uint8Array = new Uint8Array(0);

export class NoiseSessionError extends Error {
  code: string;

  constructor(code: string, message: string) {
    super(message);
    this.code = code;
  }
}

const NOISE_LOG_DOMAIN: number = 0x4453;

function noiseStage(stage: string, detail: string): void {
  hilog.info(NOISE_LOG_DOMAIN, 'DSBot', '%{public}s %{public}s', stage, detail);
}

function noiseFail(stage: string, error: Error): Error {
  const code = (error as object as Record<string, Object>)['code'];
  hilog.error(NOISE_LOG_DOMAIN, 'DSBot', 'noise fail %{public}s code=%{public}s msg=%{public}s',
    stage, code === undefined ? 'none' : String(code), error.message);
  return error;
}

// Binds the handshake to one connection between two known devices.
export function createNoisePrologue(connectionId: string, hostDeviceId: string, clientDeviceId: string): Uint8Array {
  const parts: string[] = [connectionId, hostDeviceId, clientDeviceId];
  for (let i = 0; i < parts.length; i += 1) {
    const value = parts[i];
    if (value.length === 0 || value.includes('\0')) {
      throw new TypeError('Noise prologue value is not safe.');
    }
  }
  return utf8(`DS-BOT-LINK\0v=1\0connection=${connectionId}\0host=${hostDeviceId}\0client=${clientDeviceId}`);
}

function requireKey(value: string, label: string): Uint8Array {
  const raw = fromBase64Url(value);
  if (raw.byteLength !== 32) {
    throw new NoiseSessionError('INVALID_KEY', `${label} must be a 32-byte X25519 key.`);
  }
  return raw;
}

function constantTimeEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.byteLength !== b.byteLength) {
    return false;
  }
  let diff = 0;
  for (let i = 0; i < a.byteLength; i += 1) {
    diff |= a[i] ^ b[i];
  }
  return diff === 0;
}

/**
 * Noise IK initiator. State machine over cryptoFramework primitives.
 * Handshake: -> e, es, s, ss ; <- e, ee, se
 */
export class NoiseIkSession {
  private h: Uint8Array;
  private ck: Uint8Array;
  private k: Uint8Array | undefined = undefined;
  private n: number = 0;
  private readonly sPri: cryptoFramework.PriKey;
  private readonly sPubRaw: Uint8Array;
  private ePri: cryptoFramework.PriKey | undefined = undefined;
  private readonly rsPub: cryptoFramework.PubKey;
  private readonly expectedRemoteRaw: Uint8Array;
  private sendKey: Uint8Array | undefined = undefined;
  private recvKey: Uint8Array | undefined = undefined;
  private sendN: number = 0;
  private recvN: number = 0;
  private completeFlag: boolean = false;
  private destroyed: boolean = false;
  private wroteFirst: boolean = false;

  constructor(localPrivateKey: string, localPublicKey: string, remotePublicKey: string, prologue: Uint8Array) {
    const priRaw = requireKey(localPrivateKey, 'local private key');
    const localPubRaw = requireKey(localPublicKey, 'local public key');
    const remotePubRaw = requireKey(remotePublicKey, 'remote public key');
    this.sPubRaw = localPubRaw;
    this.sPri = priKeyFromRaw(priRaw);
    this.rsPub = pubKeyFromRaw(remotePubRaw);
    this.expectedRemoteRaw = remotePubRaw;

    // InitializeSymmetric: protocol name is exactly 32 bytes, so h = name (no hash).
    const nameBytes = utf8(NOISE_IK_PROTOCOL);
    this.h = nameBytes.slice(0, 32);
    this.ck = this.h.slice(0, 32);
    this.mixHash(prologue);
    this.mixHash(remotePubRaw);
  }

  get complete(): boolean {
    return this.completeFlag;
  }

  writeHandshake(payload: Uint8Array): Uint8Array {
    this.assertLive();
    if (this.completeFlag) {
      throw new NoiseSessionError('NOISE_ALREADY_READY', 'The Noise handshake is already complete.');
    }
    if (this.wroteFirst) {
      throw new NoiseSessionError('NOISE_HANDSHAKE_ORDER', 'The initiator writes the first handshake message only once.');
    }
    this.wroteFirst = true;

    try {
      const e = generateX25519();
      this.ePri = e.priKey;
      const ePubRaw = publicRawOf(e.pubKey);

      // -> e
      this.h = concatHash(this.h, ePubRaw);
      // -> es
      const es = dh(this.ePri, this.rsPub);
      this.mixKey(es);
      noiseStage('ik.es', `payload=${payload.byteLength}`);
      // -> s (encrypted static)
      const ctS = aeadEncrypt(this.requireKeyStage(), noiseNonce(0), this.h, this.sPubRaw);
      this.h = concatHash(this.h, ctS);
      // -> ss
      const ss = dh(this.sPri, this.rsPub);
      this.mixKey(ss);
      // payload
      const ctP = aeadEncrypt(this.requireKeyStage(), noiseNonce(0), this.h, payload);
      this.h = concatHash(this.h, ctP);

      const out = new Uint8Array(32 + ctS.byteLength + ctP.byteLength);
      out.set(ePubRaw, 0);
      out.set(ctS, 32);
      out.set(ctP, 32 + ctS.byteLength);
      noiseStage('ik.msg1', `bytes=${out.byteLength}`);
      return out;
    } catch (error) {
      throw noiseFail('writeHandshake', error instanceof Error ? error : new Error(String(error)));
    }
  }

  readHandshake(message: Uint8Array): Uint8Array {
    this.assertLive();
    if (this.completeFlag) {
      throw new NoiseSessionError('NOISE_ALREADY_READY', 'The Noise handshake is already complete.');
    }
    if (!this.wroteFirst || message.byteLength < 32) {
      throw new NoiseSessionError('NOISE_HANDSHAKE_ORDER', 'The Noise handshake message arrived out of order.');
    }
    try {
      const eRemoteRaw = message.slice(0, 32);
      const rest = message.slice(32);
      noiseStage('m2.in', `bytes=${message.byteLength} rest=${rest.byteLength}`);

      // <- e
      this.h = concatHash(this.h, eRemoteRaw);
      const eRemote = pubKeyFromRaw(eRemoteRaw);
      // <- ee
      const ee = dh(this.requireEphemeral(), eRemote);
      this.mixKey(ee);
      noiseStage('m2.ee', 'ok');
      // <- se
      const se = dh(this.sPri, eRemote);
      this.mixKey(se);
      noiseStage('m2.se', 'ok');
      // payload
      const payload = aeadDecrypt(this.requireKeyStage(), noiseNonce(0), this.h, rest);
      this.h = concatHash(this.h, rest);
      noiseStage('m2.aead', `plain=${payload.byteLength}`);

      // Defense-in-depth: IK binds the host static key into the handshake hash
      // (the AEAD above can only open if rs == the key we expected), but we
      // still assert the stored expectation explicitly.
      if (!constantTimeEqual(publicRawOf(this.rsPub), this.expectedRemoteRaw)) {
        throw new NoiseSessionError('PEER_IDENTITY_MISMATCH', 'The peer key does not match the paired key.');
      }

      this.split();
      this.completeFlag = true;
      noiseStage('m2.done', 'split complete');
      return payload;
    } catch (error) {
      throw noiseFail('readHandshake', error instanceof Error ? error : new Error(String(error)));
    }
  }

  encrypt(plaintext: Uint8Array): Uint8Array {
    this.assertLive();
    if (!this.completeFlag || this.sendKey === undefined) {
      throw new NoiseSessionError('NOISE_NOT_READY', 'The Noise handshake is not complete.');
    }
    const ct = aeadEncrypt(this.sendKey, transportNonce(this.sendN), EMPTY, plaintext);
    this.sendN += 1;
    return ct;
  }

  decrypt(ciphertext: Uint8Array): Uint8Array {
    this.assertLive();
    if (!this.completeFlag || this.recvKey === undefined) {
      throw new NoiseSessionError('NOISE_NOT_READY', 'The Noise handshake is not complete.');
    }
    const pt = aeadDecrypt(this.recvKey, transportNonce(this.recvN), EMPTY, ciphertext);
    this.recvN += 1;
    return pt;
  }

  destroy(): void {
    this.destroyed = true;
    this.sendKey = undefined;
    this.recvKey = undefined;
    this.k = undefined;
  }

  private mixHash(data: Uint8Array): void {
    this.h = concatHash(this.h, data);
  }

  private mixKey(ikm: Uint8Array): void {
    const okm = hkdf(this.ck, ikm, 64);
    this.ck = okm.slice(0, 32);
    this.k = okm.slice(32, 64);
    this.n = 0;
  }

  private split(): void {
    const okm = hkdf(this.ck, EMPTY, 64);
    this.sendKey = okm.slice(0, 32);
    this.recvKey = okm.slice(32, 64);
    this.sendN = 0;
    this.recvN = 0;
  }

  private requireKeyStage(): Uint8Array {
    if (this.k === undefined) {
      throw new NoiseSessionError('NOISE_NOT_READY', 'The Noise cipher key is not ready.');
    }
    return this.k;
  }

  private requireEphemeral(): cryptoFramework.PriKey {
    if (this.ePri === undefined) {
      throw new NoiseSessionError('NOISE_NOT_READY', 'The ephemeral key is missing.');
    }
    return this.ePri;
  }

  private assertLive(): void {
    if (this.destroyed) {
      throw new NoiseSessionError('NOISE_DESTROYED', 'The Noise session is closed.');
    }
  }
}

function concatHash(prefix: Uint8Array, suffix: Uint8Array): Uint8Array {
  return sha256(concatBytes(prefix, suffix));
}