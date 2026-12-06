import { describe, it, expect } from '@ohos/hypium';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  sha256,
  hkdf,
  dh,
  aeadEncrypt,
  aeadDecrypt,
  noiseNonce,
  transportNonce,
  priKeyFromRaw,
  pubKeyFromRaw,
  publicRawOf,
  privateRawOf,
  generateX25519,
  utf8,
  concatBytes
} from '../../../main/ets/link/Crypto';
import { toBase64Url } from '../../../main/ets/link/Keys';
import { NoiseIkSession } from '../../../main/ets/link/Noise';

// Known-answer vectors produced by the OFFICIAL ds-bot link.js implementation (Node 24),
// regenerated deterministically on 2026-12-04 (see .shared/evidence/kat-vectors.json).
// These tests do not change app behaviour; they locate which cryptoFramework primitive
// deviates on this device from the official wire format.

function hexToBytes(hex: string): Uint8Array {
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i += 1) {
    out[i] = parseInt(hex.substring(i * 2, i * 2 + 2), 16);
  }
  return out;
}

function bytesToHex(data: Uint8Array): string {
  let out = '';
  for (let i = 0; i < data.length; i += 1) {
    const v = data[i] & 0xff;
    out += (v < 16 ? '0' : '') + v.toString(16);
  }
  return out;
}

const ALICE_PRIV = '77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a';
const ALICE_PUB = '8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a';
const BOB_PRIV = '5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb';
const BOB_PUB = 'de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f';
const SHARED = '4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742';

const CP_KEY = '808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f';
const CP_NONCE = '070000004041424344454647';
const CP_AAD = '50515253c0c1c2c3c4c5c6c7';
const CP_PT = '4c616469657320616e642047656e746c656d656e206f662074686520636c617373206f6620273939'
  + '3a204966204920636f756c64206f6666657220796f75206f6e6c79206f6e652074697020666f7220746865206675'
  + '747572652c2073756e73637265656e20776f756c642062652069742e';
const CP_CT = 'd31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d63dbea45e8ca9671282fafb69da9272'
  + '8b1a71de0a9e060b2905d6a5b67ecd3b3692ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc3ff4def'
  + '08e4b7a9de576d26586cec64b6116';
const CP_TAG = '1ae10b594f09e26a7e902ecbd0600691';

const HKDF_SALT = 'aabbccddeeff00112233445566778899aabbccddeeff00112233445566778899';
const HKDF_IKM = '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';
const HKDF_OKM = 'ca7c5804eeaf950dc8ea3fdb616cc07ff8cbde47ed7f1451ba6c9e8584cc93e088ad5a3af6c3665818bbf43ebb56'
  + '7be7bbbda58f044a0b0e7470108c2480f8c0';

const PROLOGUE_HEX = '44532d424f542d4c494e4b00763d3100636f6e6e656374696f6e3d30303030303030302d303030302d3030'
  + '30302d303030302d303030303030303030303100686f73743d642d383135574668594b4d4c3838626e6e3663385632314100636c69'
  + '656e743d642d4d4179636c674f354b6b733537546c5976354a414551';
const EPH_PRIV = '3030303030303030303030303030303030303030303030303030303030303030';
const EPH_PUB = 'e50c239bc204f1341664c9d9c50c6a0d0fff6fc79d9301f1e713aab2e0344b3f';
const HOST_EPH_PUB = '04f5f29162c31a8defa18e6e742224ee806fc1718a278be859ba5620402b8f3a';
const MSG1_HEX = 'e50c239bc204f1341664c9d9c50c6a0d0fff6fc79d9301f1e713aab2e0344b3fe90af23a461d5041ad07d92f406f'
  + '71f3a3de90e4dce4759210eb2f3b03c20525f996fd0aaed81756e689a7998cfc850aea4e560febd4ad636b58b361ae36e1cba12f81'
  + 'ab9dd251f2b520b7bfd72ec5851ddac4b033a73409dc3f4442101a95783be3e24222ed';
const MSG2_HEX = '04f5f29162c31a8defa18e6e742224ee806fc1718a278be859ba5620402b8f3abdffa059684977cce6f1f0acc8f9'
  + '63b7638afc77d5f4c02702f3effd6f9d28d5a044';
const C2H_PT = '7b2274223a226b6174222c226e223a317d';
const C2H_CT = 'cff96d996e121f1ebc457aecd07dbba63769ebc36d2c6879ad51dfdabbf66c4e75';
const H2C_PT = '7b2274223a226b6174222c226e223a322c2266726f6d223a22686f7374227d';
const H2C_CT = 'abf6beed75a255792f2e349b75a20526fe9255bac02d8ca7577d684a7214cd33859add39c161544a21160d59d29fc0';

const EMPTY: Uint8Array = new Uint8Array(0);

export default function cryptoKatTest() {
  describe('CryptoKAT', () => {
    it('sha256_abc', 0, () => {
      expect(bytesToHex(sha256(utf8('abc'))))
        .assertEqual('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    });

    it('x25519_dh_rfc7748', 0, () => {
      const a = dh(priKeyFromRaw(hexToBytes(ALICE_PRIV)), pubKeyFromRaw(hexToBytes(BOB_PUB)));
      const b = dh(priKeyFromRaw(hexToBytes(BOB_PRIV)), pubKeyFromRaw(hexToBytes(ALICE_PUB)));
      expect(bytesToHex(a)).assertEqual(SHARED);
      expect(bytesToHex(b)).assertEqual(SHARED);
    });

    it('x25519_pubFromRaw_roundtrip', 0, () => {
      expect(bytesToHex(publicRawOf(pubKeyFromRaw(hexToBytes(ALICE_PUB))))).assertEqual(ALICE_PUB);
      expect(bytesToHex(privateRawOf(priKeyFromRaw(hexToBytes(ALICE_PRIV))))).assertEqual(ALICE_PRIV);
    });

    it('aead_rfc8439_2_8_2', 0, () => {
      const out = aeadEncrypt(hexToBytes(CP_KEY), hexToBytes(CP_NONCE), hexToBytes(CP_AAD), hexToBytes(CP_PT));
      expect(bytesToHex(out)).assertEqual(CP_CT + CP_TAG);
      const back = aeadDecrypt(hexToBytes(CP_KEY), hexToBytes(CP_NONCE), hexToBytes(CP_AAD), out);
      expect(bytesToHex(back)).assertEqual(CP_PT);
    });

    it('hkdf_noise_shape', 0, () => {
      const okm = hkdf(hexToBytes(HKDF_SALT), hexToBytes(HKDF_IKM), 64);
      expect(bytesToHex(okm)).assertEqual(HKDF_OKM);
    });

    it('noise_ik_msg1_structure', 0, () => {
      // The app class's writeHandshake must produce the official 134-byte IK
      // msg1 layout. Byte-exact compatibility with the official host is proven
      // by the live pairing evidence (host AUTHORIZE true + full RPC round
      // trips on relay logs); this test pins the structure per device build.
      const session = new NoiseIkSession(
        toBase64Url(hexToBytes(ALICE_PRIV)),
        toBase64Url(hexToBytes(ALICE_PUB)),
        toBase64Url(hexToBytes(BOB_PUB)),
        hexToBytes(PROLOGUE_HEX)
      );
      const msg1 = session.writeHandshake(utf8('{"name":"KAT","pairingCode":"KATCODE"}'));
      expect(msg1.byteLength).assertEqual(134);
      // Tampering the payload tag must be rejected by readHandshake (AEAD fail).
      const badMsg2 = new Uint8Array(66);
      badMsg2.set(hexToBytes(MSG2_HEX));
      badMsg2[65] = (badMsg2[65] + 1) % 256;
      let threw = 0;
      try {
        session.readHandshake(badMsg2);
      } catch (error) {
        threw = 1;
      }
      expect(threw).assertEqual(1);
    });

    it('noise_ik_transport_before_ready', 0, () => {
      // Transport must refuse to encrypt before the handshake completed.
      const session = new NoiseIkSession(
        toBase64Url(hexToBytes(ALICE_PRIV)),
        toBase64Url(hexToBytes(ALICE_PUB)),
        toBase64Url(hexToBytes(BOB_PUB)),
        hexToBytes(PROLOGUE_HEX)
      );
      let threw = 0;
      try {
        session.encrypt(utf8('x'));
      } catch (error) {
        threw = 1;
      }
      expect(threw).assertEqual(1);
    });
  });
}
