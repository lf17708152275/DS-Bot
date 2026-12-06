import { util } from '@kit.ArkTS';
import { generateX25519, publicRawOf, privateRawOf, sha256, randomBytes } from './Crypto';

const b64 = new util.Base64Helper();

// base64url without padding, exactly as the link/ library emits.
export function toBase64Url(bytes: Uint8Array): string {
  const encoded = b64.encodeToStringSync(bytes, util.Type.BASIC_URL_SAFE);
  return encoded.replaceAll('=', '');
}

const BASE64URL_RE: RegExp = /^[A-Za-z0-9_-]*$/;

export function fromBase64Url(value: string): Uint8Array {
  if (!BASE64URL_RE.test(value)) {
    throw new Error('Invalid base64url string.');
  }
  if (value.length % 4 === 1) {
    throw new Error('Invalid base64url string.');
  }
  let padded = value;
  const rem = value.length % 4;
  if (rem === 2) {
    padded = value + '==';
  } else if (rem === 3) {
    padded = value + '=';
  }
  return b64.decodeSync(padded, util.Type.BASIC_URL_SAFE);
}

export class KeyPairValue {
  publicKey: string = '';
  privateKey: string = '';
}

export function generateKeyPair(): KeyPairValue {
  const pair = generateX25519();
  const out = new KeyPairValue();
  out.publicKey = toBase64Url(publicRawOf(pair.pubKey));
  out.privateKey = toBase64Url(privateRawOf(pair.priKey));
  return out;
}

// A device's id is derived from its identity key, so the Server can check one against the other.
export function deviceIdFor(publicKey: string): string {
  const raw = fromBase64Url(publicKey);
  if (raw.byteLength !== 32) {
    throw new Error('X25519 public keys must be 32 bytes');
  }
  const digest = sha256(raw).slice(0, 16);
  return `d-${toBase64Url(digest)}`;
}

export function randomToken(bytes: number = 32): string {
  return toBase64Url(randomBytes(bytes));
}