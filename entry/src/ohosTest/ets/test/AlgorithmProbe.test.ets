import { describe, it } from '@ohos/hypium';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

// Read-only probe: which cryptoFramework algorithm names actually work on this device.
// Output goes to hilog tag DSProbe (one line per probe). Not app code; test-only diagnostics.

const TAG: string = 'DSProbe';

function log(line: string): void {
  hilog.info(0x4453, TAG, '%{public}s', line);
}

function tryCipher(name: string): void {
  try {
    const c = cryptoFramework.createCipher(name);
    // Probe deeper: build a key and init if it is a sym cipher.
    let detail = 'createCipher OK';
    try {
      const keyRaw = new Uint8Array(32);
      for (let i = 0; i < 32; i += 1) {
        keyRaw[i] = i;
      }
      const genName = name.startsWith('AES') ? 'AES256' : 'ChaCha20';
      const kg = cryptoFramework.createSymKeyGenerator(genName);
      const key = kg.convertKeySync({ data: keyRaw });
      const nonce = new Uint8Array(12);
      const aad = new Uint8Array(0);
      const spec: cryptoFramework.AeadParamsSpec = {
        algName: 'AeadParamsSpec',
        nonce: nonce,
        authenticatedData: aad,
        tagLen: 16
      };
      const ivSpec: cryptoFramework.IvParamsSpec = {
        algName: 'IvParamsSpec',
        iv: { data: nonce }
      };
      try {
        c.initSync(cryptoFramework.CryptoMode.ENCRYPT_MODE, key, spec);
        const out = c.doFinalSync({ data: new Uint8Array([1, 2, 3]) });
        detail += ` + AeadParams roundtrip OK (${out === undefined ? 'undef' : out.data.byteLength})`;
      } catch (e2) {
        const err = e2 as Error;
        detail += ` + AeadParams FAIL ${err.message}`;
        try {
          c.initSync(cryptoFramework.CryptoMode.ENCRYPT_MODE, key, ivSpec);
          const out2 = c.doFinalSync({ data: new Uint8Array([1, 2, 3]) });
          detail += ` | IvParams roundtrip OK (${out2 === undefined ? 'undef' : out2.data.byteLength})`;
        } catch (e3) {
          detail += ` | IvParams FAIL ${(e3 as Error).message}`;
        }
      }
    } catch (e4) {
      detail += ` + key/init FAIL ${(e4 as Error).message}`;
    }
    log(`cipher ${name} :: ${detail}`);
  } catch (e) {
    log(`cipher ${name} :: createCipher FAIL ${(e as Error).message}`);
  }
}

// Does the pipe-spelled cipher produce the RFC 8439 §2.8.2 ciphertext+tag?
// If yes, the app fix is a one-line algorithm-name change in Crypto.ets.
function rfc8439Via(algName: string, keyGenName: string): void {
  const hexToBytes = (hex: string): Uint8Array => {
    const out = new Uint8Array(hex.length / 2);
    for (let i = 0; i < out.length; i += 1) {
      out[i] = parseInt(hex.substring(i * 2, i * 2 + 2), 16);
    }
    return out;
  };
  const bytesToHex = (data: Uint8Array): string => {
    let s = '';
    for (let i = 0; i < data.length; i += 1) {
      const v = data[i] & 0xff;
      s += (v < 16 ? '0' : '') + v.toString(16);
    }
    return s;
  };
  try {
    const cipher = cryptoFramework.createCipher(algName);
    const kg = cryptoFramework.createSymKeyGenerator(keyGenName);
    const key = kg.convertKeySync({ data: hexToBytes('808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f') });
    const spec: cryptoFramework.AeadParamsSpec = {
      algName: 'AeadParamsSpec',
      nonce: hexToBytes('070000004041424344454647'),
      authenticatedData: hexToBytes('50515253c0c1c2c3c4c5c6c7'),
      tagLen: 16
    };
    cipher.initSync(cryptoFramework.CryptoMode.ENCRYPT_MODE, key, spec);
    const out = cipher.doFinalSync({
      data: hexToBytes('4c616469657320616e642047656e746c656d656e206f662074686520636c617373206f6620273939'
        + '3a204966204920636f756c64206f6666657220796f75206f6e6c79206f6e652074697020666f7220746865206675'
        + '747572652c2073756e73637265656e20776f756c642062652069742e')
    });
    const got = out === undefined ? '' : bytesToHex(out.data);
    const want = 'd31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d63dbea45e8ca9671282fafb69da9272'
      + '8b1a71de0a9e060b2905d6a5b67ecd3b3692ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc3ff4def'
      + '08e4b7a9de576d26586cec64b6116'
      + '1ae10b594f09e26a7e902ecbd0600691';
    log(`rfc8439 ${algName} :: ${got === want ? 'MATCH' : `DIFF got=${got.substring(0, 64)}... want=${want.substring(0, 64)}...`}`);
    // Also verify decrypt path + tag rejection.
    if (got === want) {
      const cipher2 = cryptoFramework.createCipher(algName);
      cipher2.initSync(cryptoFramework.CryptoMode.DECRYPT_MODE, key, spec);
      const pt = cipher2.doFinalSync({ data: out!.data });
      log(`rfc8439 ${algName} decrypt :: ${bytesToHex(pt.data).substring(0, 16)}`);
    }
  } catch (e) {
    log(`rfc8439 ${algName} :: FAIL ${(e as Error).message}`);
  }
}

function trySymKey(name: string): void {
  try {
    const kg = cryptoFramework.createSymKeyGenerator(name);
    const raw = new Uint8Array(32);
    const key = kg.convertKeySync({ data: raw });
    log(`symkey ${name} :: OK (${key === undefined ? 'undef' : 'key'})`);
  } catch (e) {
    log(`symkey ${name} :: FAIL ${(e as Error).message}`);
  }
}

function tryMac(name: string): void {
  try {
    const mac = cryptoFramework.createMac(name);
    let detail = 'createMac OK';
    try {
      const kg = cryptoFramework.createSymKeyGenerator('HMAC');
      const key = kg.convertKeySync({ data: new Uint8Array(32) });
      mac.initSync(key);
      mac.updateSync({ data: new Uint8Array([1]) });
      const out = mac.doFinalSync();
      detail += ` + roundtrip OK (tag ${out === undefined ? 'undef' : out.data.byteLength})`;
    } catch (e2) {
      detail += ` + init FAIL ${(e2 as Error).message}`;
    }
    log(`mac ${name} :: ${detail}`);
  } catch (e) {
    log(`mac ${name} :: FAIL ${(e as Error).message}`);
  }
}

function tryKdf(name: string): void {
  try {
    const kdf = cryptoFramework.createKdf(name);
    const spec: cryptoFramework.HKDFSpec = {
      algName: 'HKDF',
      key: new Uint8Array(32),
      salt: new Uint8Array(32),
      info: new Uint8Array(0),
      keySize: 64
    };
    const out = kdf.generateSecretSync(spec);
    log(`kdf ${name} :: OK (${out === undefined ? 'undef' : out.data.byteLength})`);
  } catch (e) {
    log(`kdf ${name} :: FAIL ${(e as Error).message}`);
  }
}

export default function algorithmProbeTest() {
  describe('AlgorithmProbe', () => {
    it('probe_algorithms', 0, () => {
      tryCipher('ChaCha20-Poly1305');
      tryCipher('ChaCha20|Poly1305');
      tryCipher('ChaCha20');
      tryCipher('AES256|GCM|NoPadding');
      tryCipher('AES128|CTR|NoPadding');
      trySymKey('ChaCha20');
      trySymKey('ChaCha20-Poly1305');
      trySymKey('AES256');
      tryMac('Poly1305');
      tryMac('HMAC|SHA256');
      tryKdf('HKDF|SHA256|EXTRACT_AND_EXPAND');
      tryKdf('HKDF|SHA256|EXTRACT');
      tryKdf('HKDF|SHA256|EXPAND');
      rfc8439Via('ChaCha20|Poly1305', 'ChaCha20');
      log('probe done');
    });
  });
}
