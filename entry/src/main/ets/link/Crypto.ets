import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';

// Low-level crypto primitives built on @ohos.security.cryptoFramework.
// Noise IK (X25519 + ChaCha20-Poly1305 + SHA-256 + HKDF) uses ONLY these.

const encoder = new util.TextEncoder();
const decoder = new util.TextDecoder();

export function utf8(value: string): Uint8Array {
  return encoder.encodeInto(value);
}

export function utf8Decode(bytes: Uint8Array): string {
  return decoder.decodeToString(bytes);
}

export function concatBytes(a: Uint8Array, b: Uint8Array): Uint8Array {
  const out = new Uint8Array(a.byteLength + b.byteLength);
  out.set(a, 0);
  out.set(b, a.byteLength);
  return out;
}

export function randomBytes(length: number): Uint8Array {
  const rand = cryptoFramework.createRandom();
  const blob = rand.generateRandomSync(length);
  return blob.data;
}

export function sha256(data: Uint8Array): Uint8Array {
  const md = cryptoFramework.createMd('SHA256');
  const input: cryptoFramework.DataBlob = { data: data };
  md.updateSync(input);
  const out = md.digestSync();
  return out.data;
}

function toBlob(data: Uint8Array): cryptoFramework.DataBlob {
  const blob: cryptoFramework.DataBlob = { data: data };
  return blob;
}

// Noise HKDF: temp = HMAC(ck, ikm); then expand with empty info.
// The device HKDF KDF rejects empty ikm (split() needs it), so split() composes
// the extract step from HMAC|SHA256; the normal path keeps the hardware KDF.
function hmacSha256(key: Uint8Array, data: Uint8Array): Uint8Array {
  const mac = cryptoFramework.createMac('SHA256');
  const symKey = cryptoFramework.createSymKeyGenerator('HMAC').convertKeySync(toBlob(key));
  mac.initSync(symKey);
  if (data.byteLength > 0) {
    mac.updateSync(toBlob(data));
  }
  return mac.doFinalSync().data;
}

function hkdfExpand(prk: Uint8Array, length: number): Uint8Array {
  const t1 = hmacSha256(prk, new Uint8Array([1]));
  if (length <= 32) {
    return t1.slice(0, length);
  }
  const t2 = hmacSha256(prk, concatBytes(t1, new Uint8Array([2])));
  const out = new Uint8Array(length);
  out.set(t1, 0);
  out.set(t2.slice(0, length - 32), 32);
  return out;
}

export function hkdf(chainingKey: Uint8Array, ikm: Uint8Array, length: number): Uint8Array {
  if (ikm.byteLength === 0) {
    return hkdfExpand(hmacSha256(chainingKey, ikm), length);
  }
  const kdf = cryptoFramework.createKdf('HKDF|SHA256|EXTRACT_AND_EXPAND');
  const spec: cryptoFramework.HKDFSpec = {
    algName: 'HKDF',
    key: ikm,
    salt: chainingKey,
    info: new Uint8Array(0),
    keySize: length
  };
  const out = kdf.generateSecretSync(spec);
  return out.data;
}

// Raw X25519 keys travel on the wire as 32 bytes; cryptoFramework wants DER.
const PUB_PREFIX: number[] = [48, 42, 48, 5, 6, 3, 43, 101, 110, 3, 33, 0];
const PRI_PREFIX: number[] = [48, 46, 2, 1, 0, 48, 5, 6, 3, 43, 101, 110, 4, 34, 4, 32];

function withPrefix(prefix: number[], raw: Uint8Array): Uint8Array {
  const out = new Uint8Array(prefix.length + raw.byteLength);
  for (let i = 0; i < prefix.length; i += 1) {
    out[i] = prefix[i];
  }
  out.set(raw, prefix.length);
  return out;
}

function tail32(der: Uint8Array): Uint8Array {
  if (der.byteLength < 32) {
    throw new Error('Invalid X25519 key encoding.');
  }
  return der.slice(der.byteLength - 32);
}

export function pubDer(raw: Uint8Array): Uint8Array {
  return withPrefix(PUB_PREFIX, raw);
}

export function priDer(raw: Uint8Array): Uint8Array {
  return withPrefix(PRI_PREFIX, raw);
}

function keyGen(): cryptoFramework.AsyKeyGenerator {
  return cryptoFramework.createAsyKeyGenerator('X25519');
}

export function generateX25519(): cryptoFramework.KeyPair {
  return keyGen().generateKeyPairSync();
}

export function publicRawOf(pub: cryptoFramework.PubKey): Uint8Array {
  return tail32(pub.getEncoded().data);
}

export function privateRawOf(pri: cryptoFramework.PriKey): Uint8Array {
  return tail32(pri.getEncoded().data);
}

export function priKeyFromRaw(raw: Uint8Array): cryptoFramework.PriKey {
  const pair = keyGen().convertKeySync(null, toBlob(priDer(raw)));
  return pair.priKey;
}

export function pubKeyFromRaw(raw: Uint8Array): cryptoFramework.PubKey {
  const pair = keyGen().convertKeySync(toBlob(pubDer(raw)), null);
  return pair.pubKey;
}

export function dh(pri: cryptoFramework.PriKey, pub: cryptoFramework.PubKey): Uint8Array {
  const agreement = cryptoFramework.createKeyAgreement('X25519');
  const secret = agreement.generateSecretSync(pri, pub);
  return secret.data;
}

function chachaKey(key: Uint8Array): cryptoFramework.SymKey {
  const gen = cryptoFramework.createSymKeyGenerator('ChaCha20');
  return gen.convertKeySync(toBlob(key));
}

function aeadParams(nonce: Uint8Array, aad: Uint8Array): cryptoFramework.AeadParamsSpec {
  const params: cryptoFramework.AeadParamsSpec = {
    algName: 'AeadParamsSpec',
    nonce: nonce,
    authenticatedData: aad,
    tagLen: 16
  };
  return params;
}

export function aeadEncrypt(key: Uint8Array, nonce: Uint8Array, aad: Uint8Array, plaintext: Uint8Array): Uint8Array {
  const cipher = cryptoFramework.createCipher('ChaCha20|Poly1305');
  cipher.initSync(cryptoFramework.CryptoMode.ENCRYPT_MODE, chachaKey(key), aeadParams(nonce, aad));
  const out = cipher.doFinalSync(toBlob(plaintext));
  return out?.data ?? new Uint8Array(0);
}

export function aeadDecrypt(key: Uint8Array, nonce: Uint8Array, aad: Uint8Array, ciphertext: Uint8Array): Uint8Array {
  const cipher = cryptoFramework.createCipher('ChaCha20|Poly1305');
  cipher.initSync(cryptoFramework.CryptoMode.DECRYPT_MODE, chachaKey(key), aeadParams(nonce, aad));
  const out = cipher.doFinalSync(toBlob(ciphertext));
  return out?.data ?? new Uint8Array(0);
}

// Noise transport nonce matching the official host layout: 12 bytes = [4B zero][8B LE u64
// counter]. The reference (noble) AEAD reads bytes 0..4 as the starting block counter, so the
// ciphertext begins at block 1 for counter 0 (RFC 8439: block 0 feeds Poly1305). The 8-byte
// LE value goes into bytes 4..12 exactly like the official chachaNonce.
export function transportNonce(counter: number): Uint8Array {
  const nonce = new Uint8Array(12);
  let n = counter;
  for (let i = 4; i < 12; i += 1) {
    nonce[i] = n & 0xff;
    n = Math.floor(n / 256);
  }
  return nonce;
}

// Handshake nonces are always counter 0 in Noise. Verified against the official host: the
// handshake AEAD layers decrypt correctly with the all-zero nonce, so keep this form.
export function noiseNonce(counter: number): Uint8Array {
  const nonce = new Uint8Array(12);
  let n = counter;
  for (let i = 0; i < 4; i += 1) {
    nonce[i] = n & 0xff;
    n = Math.floor(n / 256);
  }
  return nonce;
}