import { describe, it, expect } from '@ohos/hypium';
import { toBase64Url, fromBase64Url, deviceIdFor, generateKeyPair, randomToken } from '../../../main/ets/link/Keys';
import { SecureMessageCodec } from '../../../main/ets/link/Frames';

function sameBytes(a: Uint8Array, b: Uint8Array): boolean {
  if (a.byteLength !== b.byteLength) {
    return false;
  }
  for (let i = 0; i < a.byteLength; i += 1) {
    if (a[i] !== b[i]) {
      return false;
    }
  }
  return true;
}

export default function linkCryptoTest() {
  describe('LinkCryptoTest', () => {
    it('base64urlRoundTrip', 0, () => {
      const bytes = new Uint8Array([0, 1, 2, 250, 251, 252, 253, 254, 255, 62, 63]);
      const encoded = toBase64Url(bytes);
      expect(encoded.indexOf('+') === -1).assertTrue();
      expect(encoded.indexOf('/') === -1).assertTrue();
      expect(encoded.indexOf('=') === -1).assertTrue();
      expect(sameBytes(fromBase64Url(encoded), bytes)).assertTrue();
    });

    it('deviceIdForLength', 0, () => {
      const pair = generateKeyPair();
      expect(pair.publicKey.length > 0).assertTrue();
      const id = deviceIdFor(pair.publicKey);
      expect(id.startsWith('d-')).assertTrue();
      expect(randomToken(16).length > 0).assertTrue();
    });

    it('fragmentationReassembly', 0, () => {
      const codec = new SecureMessageCodec();
      const payload = new Uint8Array(50000);
      for (let i = 0; i < payload.byteLength; i += 1) {
        payload[i] = i % 251;
      }
      const frames = codec.encode(payload);
      expect(frames.length === 2).assertTrue();
      const receiver = new SecureMessageCodec();
      let result: Uint8Array | undefined = undefined;
      for (let i = 0; i < frames.length; i += 1) {
        result = receiver.decode(frames[i]);
      }
      expect(result !== undefined).assertTrue();
      if (result !== undefined) {
        expect(sameBytes(result, payload)).assertTrue();
      }
    });

    it('smallMessageSingleFrame', 0, () => {
      const codec = new SecureMessageCodec();
      const payload = new Uint8Array([1, 2, 3, 4, 5]);
      const frames = codec.encode(payload);
      expect(frames.length === 1).assertTrue();
      expect(sameBytes(frames[0], payload)).assertTrue();
    });
  });
}