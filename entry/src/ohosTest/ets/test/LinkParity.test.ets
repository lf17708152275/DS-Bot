// 链路层对拍（D-017）。
//
// 「对拍」= 同一条输入分别喂给 RN 与鸿蒙侧的实现，比对输出。期望值不是手写的
// 猜测，而是在 Node 24 里**真实跑 RN v0.4.12 源码**得到的：
//
//   node gen-link-parity.mjs
//     // frames.ts 零依赖直跑；
//     // pairing.ts / cloud-auth-core.ts 剥离 import 行后跑（@noble 未安装，
//     // 被剥离的符号只出现在本表不调用的函数体内）。
//
// 覆盖：DSBB 二进制消息编解码、二进制 relay 帧（含 counter > 2^32）、
// UUID↔字节、能力协商（全有或全无）、hello codec 校验真值表、
// cloud-auth URL 白名单真值表（canSend/official/origin/auth-info/issuer/
// trusted/mobile-callback/accountAuthError）。
//
// 对拍修正记录：acceptNegotiatedCapabilities 原实现静默跳过 selected 里的
// 非字符串项，RN 是 `!selected.every(item => typeof item === 'string')` 的
// **全有或全无**语义——本表 negoMixed 用例暴露后已修 `link/Frames.ets`。

import { describe, it, expect } from '@ohos/hypium';
import {
  LINK_PATH, RemoteMessage, encodeMessage, decodeMessageWithBinary,
  encodeBinaryRelayFrame, decodeBinaryRelayFrame, uuidToBytes, uuidBytesToHex,
  acceptNegotiatedCapabilities
} from '../../../main/ets/link/Frames';
import { utf8, utf8Decode } from '../../../main/ets/link/Crypto';
import {
  BINARY_RPC_FEATURE, HandshakeHello, encodeHandshakeHello, decodeHandshakeHello
} from '../../../main/ets/link/SecureTransport';
import {
  DEFAULT_CLOUD_AUTH_ISSUER, MobileAuthCallback, canSendCloudTokenToRelay,
  isOfficialRelayUrl, relayHttpOrigin, relayAuthInfoUrl, normalizeCloudAuthIssuer,
  isRelayTrustedForIssuer, parseMobileAuthCallbackUrl, isAccountAuthError
} from '../../../main/ets/data/CloudAuth';

// ---------------------------------------------------------------- helpers

const HEX_CHARS: string = '0123456789abcdef';

function toHex(bytes: Uint8Array): string {
  let out = '';
  for (let i = 0; i < bytes.byteLength; i += 1) {
    out += HEX_CHARS[bytes[i] >> 4] + HEX_CHARS[bytes[i] & 0x0f];
  }
  return out;
}

function repeatChar(ch: string, count: number): string {
  let out = '';
  for (let i = 0; i < count; i += 1) {
    out += ch;
  }
  return out;
}

/** 跑 fn，返回抛出的 Error.message；不抛则返回 'NO_THROW'（= 对拍失败）。 */
function throwMessage(fn: () => void): string {
  try {
    fn();
    return 'NO_THROW';
  } catch (error) {
    return (error as Error).message;
  }
}

function orNull(value: string | null): string {
  return value === null ? 'null' : value;
}

class ChatParams {
  text: string = '';
}

class ChatPayload {
  method: string = '';
  params: ChatParams = new ChatParams();
}

function sampleMessage(): RemoteMessage {
  const params = new ChatParams();
  params.text = 'hi';
  const payload = new ChatPayload();
  payload.method = 'chat';
  payload.params = params;
  const message: RemoteMessage = {
    v: 1,
    id: 'fixed-id-000',
    type: 'rpc.request',
    timestamp: 1734300000000,
    payload: payload
  };
  return message;
}

// node gen-link-parity.mjs 实测（frames.encodeMessage(msg, bin) 的 hex）。
const DSBB_HEX: string =
  '44534242010000007d7b2276223a312c226964223a2266697865642d69642d303030222c22747970' +
  '65223a227270632e72657175657374222c2274696d657374616d70223a3137333433303030303030' +
  '30302c227061796c6f6164223a7b226d6574686f64223a2263686174222c22706172616d73223a7b' +
  '2274657874223a226869227d7d7d4453425400ff';
const PLAIN_TEXT: string =
  '{"v":1,"id":"fixed-id-000","type":"rpc.request","timestamp":1734300000000,' +
  '"payload":{"method":"chat","params":{"text":"hi"}}}';
// frames.encodeBinaryRelayFrame(uuidToBytes('0F0E0D0C-…'), 0x11223344, utf8('ciphertext!'))
const RELAY_HEX: string =
  '01000f0e0d0c0b0a4909880706050403020100000000112233446369706865727465787421';
// counter = 4294967301（2^32 + 5，超出 32 位的高位字节必须还在）。
const BIG_HEX: string =
  '01000f0e0d0c0b0a490988070605040302010000000100000005626967';
const UUID_HEX: string = '0f0e0d0c0b0a49098807060504030201';

// ---------------------------------------------------------------- 表数据

class UrlRow {
  url: string;
  /** 'true' / 'false' / 期望值 / 'null'。 */
  expect: string;

  constructor(url: string, expect: string) {
    this.url = url;
    this.expect = expect;
  }
}

const RELAY_URLS: string[] = [
  'wss://relay.dsbot.app/v1/link',
  'wss://relay.dsbot.app/v1/link/',
  'wss://relay.dsbot.app:443/v1/link',
  'wss://relay.dsbot.app:8443/v1/link',
  'wss://relay.dsbot.app.evil.com/v1/link',
  'wss://user:pass@relay.dsbot.app/v1/link',
  'ws://127.0.0.1:8080/v1/link',
  'ws://localhost/v1/link',
  'ws://[::1]:8080/v1/link',
  'ws://192.168.1.5/v1/link',
  'https://relay.dsbot.app/v1/link',
  'not a url',
  ''
];

// core.canSendCloudTokenToRelay 实测：只看传输安全（wss 且无 userinfo），
// 与「是否官方 relay」无关（.evil.com 也是 true）。
const CAN_SEND_ROWS: UrlRow[] = [
  new UrlRow(RELAY_URLS[0], 'true'),
  new UrlRow(RELAY_URLS[1], 'true'),
  new UrlRow(RELAY_URLS[2], 'true'),
  new UrlRow(RELAY_URLS[3], 'true'),
  new UrlRow(RELAY_URLS[4], 'true'),
  new UrlRow(RELAY_URLS[5], 'false'),
  new UrlRow(RELAY_URLS[6], 'true'),
  new UrlRow(RELAY_URLS[7], 'true'),
  new UrlRow(RELAY_URLS[8], 'true'),
  new UrlRow(RELAY_URLS[9], 'false'),
  new UrlRow(RELAY_URLS[10], 'false'),
  new UrlRow(RELAY_URLS[11], 'false'),
  new UrlRow(RELAY_URLS[12], 'false')
];

const OFFICIAL_ROWS: UrlRow[] = [
  new UrlRow(RELAY_URLS[0], 'true'),
  new UrlRow(RELAY_URLS[1], 'true'),
  new UrlRow(RELAY_URLS[2], 'true'),
  new UrlRow(RELAY_URLS[3], 'false'),
  new UrlRow(RELAY_URLS[4], 'false'),
  new UrlRow(RELAY_URLS[5], 'false'),
  new UrlRow(RELAY_URLS[6], 'false'),
  new UrlRow(RELAY_URLS[7], 'false'),
  new UrlRow(RELAY_URLS[8], 'false'),
  new UrlRow(RELAY_URLS[9], 'false'),
  new UrlRow(RELAY_URLS[10], 'false'),
  new UrlRow(RELAY_URLS[11], 'false'),
  new UrlRow(RELAY_URLS[12], 'false')
];

const ORIGIN_ROWS: UrlRow[] = [
  new UrlRow(RELAY_URLS[0], 'https://relay.dsbot.app'),
  new UrlRow(RELAY_URLS[1], 'https://relay.dsbot.app'),
  new UrlRow(RELAY_URLS[2], 'https://relay.dsbot.app'),
  new UrlRow(RELAY_URLS[3], 'https://relay.dsbot.app:8443'),
  new UrlRow(RELAY_URLS[4], 'https://relay.dsbot.app.evil.com'),
  new UrlRow(RELAY_URLS[5], 'null'),
  new UrlRow(RELAY_URLS[6], 'http://127.0.0.1:8080'),
  new UrlRow(RELAY_URLS[7], 'http://localhost'),
  new UrlRow(RELAY_URLS[8], 'http://[::1]:8080'),
  new UrlRow(RELAY_URLS[9], 'null'),
  new UrlRow(RELAY_URLS[10], 'null'),
  new UrlRow(RELAY_URLS[11], 'null'),
  new UrlRow(RELAY_URLS[12], 'null')
];

// 注意 :443 会随协议归一消失（WHATWG 默认端口规则）；userinfo 在 auth-info
// 路径**不**被拒绝（RN 只查协议与回环，与 canSend 白名单不同层）。
const AUTH_INFO_ROWS: UrlRow[] = [
  new UrlRow(RELAY_URLS[0], 'https://relay.dsbot.app/v1/auth-info'),
  new UrlRow(RELAY_URLS[1], 'https://relay.dsbot.app/v1/auth-info'),
  new UrlRow(RELAY_URLS[2], 'https://relay.dsbot.app/v1/auth-info'),
  new UrlRow(RELAY_URLS[3], 'https://relay.dsbot.app:8443/v1/auth-info'),
  new UrlRow(RELAY_URLS[4], 'https://relay.dsbot.app.evil.com/v1/auth-info'),
  new UrlRow(RELAY_URLS[5], 'https://user:pass@relay.dsbot.app/v1/auth-info'),
  new UrlRow(RELAY_URLS[6], 'http://127.0.0.1:8080/v1/auth-info'),
  new UrlRow(RELAY_URLS[7], 'http://localhost/v1/auth-info'),
  new UrlRow(RELAY_URLS[8], 'http://[::1]:8080/v1/auth-info'),
  new UrlRow(RELAY_URLS[9], 'null'),
  new UrlRow(RELAY_URLS[10], 'null'),
  new UrlRow(RELAY_URLS[11], 'null'),
  new UrlRow(RELAY_URLS[12], 'null')
];

const ISSUER_ROWS: UrlRow[] = [
  new UrlRow('https://auth.dsbot.app', 'https://auth.dsbot.app'),
  new UrlRow('  https://auth.example.com/path  ', 'https://auth.example.com'),
  new UrlRow('http://localhost:3000', 'http://localhost:3000'),
  new UrlRow('http://127.0.0.1', 'http://127.0.0.1'),
  new UrlRow('http://example.com', 'null'),
  new UrlRow('https://user@author.com', 'null'),
  new UrlRow('https://author.com#frag', 'null'),
  new UrlRow('garbage', 'null'),
  new UrlRow('', 'null')
];

class TrustRow {
  url: string;
  /** 空串表示 RN 传 undefined。 */
  issuer: string;
  trusted: string[];
  expect: boolean;

  constructor(url: string, issuer: string, trusted: string[], expect: boolean) {
    this.url = url;
    this.issuer = issuer;
    this.trusted = trusted;
    this.expect = expect;
  }
}

const TRUST_ROWS: TrustRow[] = [
  new TrustRow('wss://relay.dsbot.app/v1/link', 'https://auth.dsbot.app', [], true),
  new TrustRow('wss://relay.example.com/v1/link', 'https://auth.dsbot.app', [], false),
  new TrustRow('wss://auth.example.com/v1/link', 'https://auth.example.com', [], true),
  new TrustRow('ws://127.0.0.1:9000/v1/link', 'http://localhost:5173', [], true),
  new TrustRow('wss://relay.example.com/v1/link', 'https://auth.dsbot.app',
    ['https://relay.example.com'], true),
  new TrustRow('wss://relay.example.com/v1/link', 'https://auth.dsbot.app',
    ['  https://relay.example.com/  '], true),
  new TrustRow('ws://192.168.1.5/v1/link', 'https://auth.dsbot.app', [], false),
  new TrustRow('wss://relay.dsbot.app/v1/link', '', [], false)
];

class CallbackRow {
  url: string;
  valid: boolean;
  state: string = '';
  code: string = '';
  error: string = '';

  constructor(url: string, valid: boolean, state: string, code: string, error: string) {
    this.url = url;
    this.valid = valid;
    this.state = state;
    this.code = code;
    this.error = error;
  }
}

const CALLBACK_ROWS: CallbackRow[] = [
  new CallbackRow('dsbot://auth/callback?code=C1&state=S1', true, 'S1', 'C1', ''),
  new CallbackRow('dsbot://auth/callback/?code=C1&state=S1', true, 'S1', 'C1', ''),
  new CallbackRow('dsbot://auth/callback?error=access_denied&state=S1', true, 'S1', '', 'access_denied'),
  new CallbackRow('dsbot://auth/callback?code=C1&error=access_denied&state=S1', true, 'S1', 'C1', 'access_denied'),
  new CallbackRow('dsbot://auth/callback?state=S1', false, '', '', ''),
  new CallbackRow('dsbot://auth/callback?code=C1', false, '', '', ''),
  // host 大小写不敏感。
  new CallbackRow('dsbot://AUTH/callback?code=C1&state=S1', true, 'S1', 'C1', ''),
  new CallbackRow('dsbot://auth/other?code=C1&state=S1', false, '', '', ''),
  new CallbackRow('dsbot://other/callback?code=C1&state=S1', false, '', '', ''),
  // 首尾空白容忍。
  new CallbackRow('  dsbot://auth/callback?code=C1&state=S1  ', true, 'S1', 'C1', ''),
  new CallbackRow('https://auth/callback?code=C1&state=S1', false, '', '', ''),
  new CallbackRow('not a url', false, '', '', ''),
  new CallbackRow('', false, '', '', '')
];

// ---------------------------------------------------------------- tests

export default function linkParityTest() {
  describe('FramesBinaryParity', () => {
    it('constants', 0, () => {
      expect(LINK_PATH).assertEqual('/v1/link');
      expect(BINARY_RPC_FEATURE).assertEqual('binary-rpc');
      expect(DEFAULT_CLOUD_AUTH_ISSUER).assertEqual('https://auth.dsbot.app');
    });

    it('dsbbEncodeDecode', 0, () => {
      const message = sampleMessage();
      const bin = new Uint8Array([0x44, 0x53, 0x42, 0x54, 0x00, 0xff]);
      const withBin = encodeMessage(message, bin);
      // 9 字节头（DSBB 魔数 + 版本 + 4 字节大端 metaLen）+ 125 字节 JSON + 6 字节二进制。
      expect(withBin.byteLength).assertEqual(140);
      expect(toHex(withBin)).assertEqual(DSBB_HEX);
      const decoded = decodeMessageWithBinary(withBin);
      expect(decoded.message.id).assertEqual('fixed-id-000');
      expect(decoded.message.type).assertEqual('rpc.request');
      expect(JSON.stringify(decoded.message.payload))
        .assertEqual('{"method":"chat","params":{"text":"hi"}}');
      expect(decoded.binary !== undefined).assertEqual(true);
      expect(toHex(decoded.binary as Uint8Array)).assertEqual('4453425400ff');
    });

    it('plainJsonPath', 0, () => {
      const message = sampleMessage();
      const plain = encodeMessage(message);
      expect(utf8Decode(plain)).assertEqual(PLAIN_TEXT);
      const decoded = decodeMessageWithBinary(plain);
      expect(decoded.message.id).assertEqual('fixed-id-000');
      // 无 DSBB 魔数 → 走纯 JSON 路径，binary 侧车为 undefined。
      expect(decoded.binary === undefined).assertEqual(true);
    });

    it('dsbbHeaderGuards', 0, () => {
      const message = sampleMessage();
      const bin = new Uint8Array([0x44, 0x53, 0x42, 0x54, 0x00, 0xff]);
      const withBin = encodeMessage(message, bin);
      const badVersion = withBin.slice();
      badVersion[4] = 2;
      expect(throwMessage(() => {
        decodeMessageWithBinary(badVersion);
      })).assertEqual('Binary remote message header is invalid.');
      const badMetaLen = withBin.slice();
      badMetaLen[5] = 0;
      badMetaLen[6] = 0;
      badMetaLen[7] = 0;
      badMetaLen[8] = 0;
      expect(throwMessage(() => {
        decodeMessageWithBinary(badMetaLen);
      })).assertEqual('Binary remote message length is invalid.');
    });

    it('uuidBytes', 0, () => {
      const bytes = uuidToBytes('0F0E0D0C-0B0A-4909-8807-060504030201');
      expect(bytes !== undefined).assertEqual(true);
      expect(toHex(bytes as Uint8Array)).assertEqual(UUID_HEX);
      expect(uuidBytesToHex(bytes as Uint8Array)).assertEqual(UUID_HEX);
      expect(uuidToBytes('not-a-uuid') === undefined).assertEqual(true);
      expect(uuidToBytes('') === undefined).assertEqual(true);
      expect(uuidToBytes('0f0e0d0c-0b0a-4909-8807-06050403020') === undefined).assertEqual(true);
    });

    it('binaryRelayFrames', 0, () => {
      const bytes = uuidToBytes('0F0E0D0C-0B0A-4909-8807-060504030201') as Uint8Array;
      const frame = encodeBinaryRelayFrame(bytes, 0x11223344, utf8('ciphertext!'));
      expect(toHex(frame)).assertEqual(RELAY_HEX);
      const decoded = decodeBinaryRelayFrame(frame);
      expect(decoded.connectionIdHex).assertEqual(UUID_HEX);
      expect(decoded.counter).assertEqual(287454020);
      expect(utf8Decode(decoded.ciphertext)).assertEqual('ciphertext!');
      // counter > 2^32：高低两个 32 位字都要往返。
      const big = encodeBinaryRelayFrame(bytes, 4294967301, utf8('big'));
      expect(toHex(big)).assertEqual(BIG_HEX);
      expect(decodeBinaryRelayFrame(big).counter).assertEqual(4294967301);
    });

    it('relayFrameGuards', 0, () => {
      const bytes = uuidToBytes('0F0E0D0C-0B0A-4909-8807-060504030201') as Uint8Array;
      expect(throwMessage(() => {
        encodeBinaryRelayFrame(new Uint8Array(15), 1, utf8('x'));
      })).assertEqual('Binary relay connection id must be 16 bytes.');
      expect(throwMessage(() => {
        encodeBinaryRelayFrame(bytes, -1, utf8('x'));
      })).assertEqual('Binary relay counter is invalid.');
      expect(throwMessage(() => {
        encodeBinaryRelayFrame(bytes, 1.5, utf8('x'));
      })).assertEqual('Binary relay counter is invalid.');
      const frame = encodeBinaryRelayFrame(bytes, 1, utf8('x'));
      const badVersion = frame.slice();
      badVersion[0] = 2;
      expect(throwMessage(() => {
        decodeBinaryRelayFrame(badVersion);
      })).assertEqual('Binary relay frame header is invalid.');
      const badReserved = frame.slice();
      badReserved[1] = 1;
      expect(throwMessage(() => {
        decodeBinaryRelayFrame(badReserved);
      })).assertEqual('Binary relay frame header is invalid.');
    });

    it('negotiatedCapabilities', 0, () => {
      // 全有或全无：selected 混入非字符串（这里的 1）→ 整体作废返回 []。
      // 对拍修正用例：原实现会静默跳过 1 并继续协商，与 RN every() 语义不符。
      const mixed: Object[] = ['x', 'transport.relay', 1, 'transport.relay'];
      expect(JSON.stringify(acceptNegotiatedCapabilities(
        ['transport.relay.binary', 'transport.relay', 'x'], mixed))).assertEqual('[]');
      expect(JSON.stringify(acceptNegotiatedCapabilities(
        ['a'], 'nope'))).assertEqual('[]');
      // 全部合法：按 offered 顺序保留交集。
      expect(JSON.stringify(acceptNegotiatedCapabilities(
        ['a', 'b'], ['b', 'a']))).assertEqual('["a","b"]');
      expect(JSON.stringify(acceptNegotiatedCapabilities(
        ['a', 'b', 'c'], ['c', 'a']))).assertEqual('["a","c"]');
      // selected 重复项去重后不影响。
      expect(JSON.stringify(acceptNegotiatedCapabilities(
        ['a', 'b'], ['b', 'b', 'a']))).assertEqual('["a","b"]');
      expect(JSON.stringify(acceptNegotiatedCapabilities(
        [], ['a']))).assertEqual('[]');
    });
  });

  describe('HelloCodecParity', () => {
    it('helloEncode', 0, () => {
      const hello: HandshakeHello = { name: 'Test Phone', pairingCode: '123-456', features: ['binary-rpc'] };
      expect(utf8Decode(encodeHandshakeHello(hello)))
        .assertEqual('{"name":"Test Phone","pairingCode":"123-456","features":["binary-rpc"]}');
      const minimal: HandshakeHello = { name: 'Only Name' };
      expect(utf8Decode(encodeHandshakeHello(minimal))).assertEqual('{"name":"Only Name"}');
      const full: HandshakeHello = { name: 'N', pairingCode: 'PC', features: ['a', 'b'] };
      expect(utf8Decode(encodeHandshakeHello(full)))
        .assertEqual('{"name":"N","pairingCode":"PC","features":["a","b"]}');
    });

    it('helloRoundtrip', 0, () => {
      const hello: HandshakeHello = { name: 'Test Phone', pairingCode: '123-456', features: ['binary-rpc'] };
      const back = decodeHandshakeHello(encodeHandshakeHello(hello));
      expect(back.name).assertEqual('Test Phone');
      expect(back.pairingCode).assertEqual('123-456');
      expect(JSON.stringify(back.features)).assertEqual('["binary-rpc"]');
      const bare = decodeHandshakeHello(utf8('{"name":"x"}'));
      expect(bare.name).assertEqual('x');
      expect(bare.pairingCode === undefined).assertEqual(true);
      const withFeatures = decodeHandshakeHello(utf8('{"name":"x","features":["binary-rpc"]}'));
      expect(JSON.stringify(withFeatures.features)).assertEqual('["binary-rpc"]');
      // 空数据 → 空 hello（RN decodeHandshakeHello 的 byteLength === 0 分支）。
      const empty = decodeHandshakeHello(new Uint8Array(0));
      expect(empty.name === undefined).assertEqual(true);
      expect(empty.pairingCode === undefined).assertEqual(true);
      expect(empty.features === undefined).assertEqual(true);
    });

    it('helloEncodeValidation', 0, () => {
      expect(repeatChar('a', 65).length).assertEqual(65);
      // name：只限长度 ≤ 64，**允许空串**（对拍确认 RN 无 length === 0 检查）。
      expect(throwMessage(() => {
        encodeHandshakeHello({ name: repeatChar('a', 65) });
      })).assertEqual('The device name is invalid.');
      expect(utf8Decode(encodeHandshakeHello({ name: '' }))).assertEqual('{"name":""}');
      expect(throwMessage(() => {
        encodeHandshakeHello({ name: 5 as Object as string });
      })).assertEqual('The device name is invalid.');
      expect(utf8Decode(encodeHandshakeHello({}))).assertEqual('{}');
      // pairingCode：1..128。
      expect(throwMessage(() => {
        encodeHandshakeHello({ name: 'n', pairingCode: '' });
      })).assertEqual('The pairing code is invalid.');
      expect(throwMessage(() => {
        encodeHandshakeHello({ name: 'n', pairingCode: repeatChar('c', 129) });
      })).assertEqual('The pairing code is invalid.');
      // features：≤16 项、每项 1..32 字符。
      const many: string[] = [];
      for (let i = 0; i < 17; i += 1) {
        many.push(`f${i}`);
      }
      expect(throwMessage(() => {
        encodeHandshakeHello({ name: 'n', features: many });
      })).assertEqual('The handshake features are invalid.');
      expect(throwMessage(() => {
        encodeHandshakeHello({ name: 'n', features: [repeatChar('x', 33)] });
      })).assertEqual('The handshake features are invalid.');
      expect(throwMessage(() => {
        encodeHandshakeHello({ name: 'n', features: [''] });
      })).assertEqual('The handshake features are invalid.');
      expect(throwMessage(() => {
        encodeHandshakeHello({ name: 'n', features: 'a' as Object as string[] });
      })).assertEqual('The handshake features are invalid.');
    });

    it('helloDecodeGuards', 0, () => {
      // 非对象（数字/数组/null/字符串）→ 'The handshake hello is invalid.'
      expect(throwMessage(() => {
        decodeHandshakeHello(utf8('5'));
      })).assertEqual('The handshake hello is invalid.');
      expect(throwMessage(() => {
        decodeHandshakeHello(utf8('[1,2]'));
      })).assertEqual('The handshake hello is invalid.');
      expect(throwMessage(() => {
        decodeHandshakeHello(utf8('null'));
      })).assertEqual('The handshake hello is invalid.');
      expect(throwMessage(() => {
        decodeHandshakeHello(utf8('"hi"'));
      })).assertEqual('The handshake hello is invalid.');
      // decode 后同样过 checkHello 校验。
      expect(throwMessage(() => {
        decodeHandshakeHello(utf8(`{"name":"${repeatChar('x', 65)}"}`));
      })).assertEqual('The device name is invalid.');
      expect(throwMessage(() => {
        decodeHandshakeHello(utf8('{"name":"x","features":[""]}'));
      })).assertEqual('The handshake features are invalid.');
    });
  });

  describe('CloudAuthUrlParity', () => {
    it('canSendTable', 0, () => {
      for (let i = 0; i < CAN_SEND_ROWS.length; i += 1) {
        const row = CAN_SEND_ROWS[i];
        expect(`${canSendCloudTokenToRelay(row.url)}`).assertEqual(row.expect);
      }
    });

    it('officialRelayTable', 0, () => {
      for (let i = 0; i < OFFICIAL_ROWS.length; i += 1) {
        const row = OFFICIAL_ROWS[i];
        expect(`${isOfficialRelayUrl(row.url)}`).assertEqual(row.expect);
      }
    });

    it('httpOriginTable', 0, () => {
      for (let i = 0; i < ORIGIN_ROWS.length; i += 1) {
        const row = ORIGIN_ROWS[i];
        expect(orNull(relayHttpOrigin(row.url))).assertEqual(row.expect);
      }
    });

    it('authInfoUrlTable', 0, () => {
      for (let i = 0; i < AUTH_INFO_ROWS.length; i += 1) {
        const row = AUTH_INFO_ROWS[i];
        expect(orNull(relayAuthInfoUrl(row.url))).assertEqual(row.expect);
      }
    });

    it('normalizeIssuerTable', 0, () => {
      for (let i = 0; i < ISSUER_ROWS.length; i += 1) {
        const row = ISSUER_ROWS[i];
        expect(orNull(normalizeCloudAuthIssuer(row.url))).assertEqual(row.expect);
      }
      // undefined → null。
      expect(orNull(normalizeCloudAuthIssuer(undefined))).assertEqual('null');
    });

    it('trustedTable', 0, () => {
      for (let i = 0; i < TRUST_ROWS.length; i += 1) {
        const row = TRUST_ROWS[i];
        const issuer = row.issuer === '' ? undefined : row.issuer;
        expect(`${isRelayTrustedForIssuer(row.url, issuer, row.trusted)}`)
          .assertEqual(`${row.expect}`);
      }
      // 默认 issuer + 官方 relay（省略 trusted 列表参数）。
      expect(isRelayTrustedForIssuer('wss://relay.dsbot.app/v1/link', 'https://auth.dsbot.app'))
        .assertEqual(true);
    });

    it('mobileCallbackTable', 0, () => {
      for (let i = 0; i < CALLBACK_ROWS.length; i += 1) {
        const row = CALLBACK_ROWS[i];
        const parsed = parseMobileAuthCallbackUrl(row.url);
        if (!row.valid) {
          expect(parsed === null).assertEqual(true);
          continue;
        }
        expect(parsed !== null).assertEqual(true);
        const callback = parsed as MobileAuthCallback;
        expect(callback.state).assertEqual(row.state);
        if (row.code === '') {
          expect(callback.code === undefined).assertEqual(true);
        } else {
          expect(callback.code).assertEqual(row.code);
        }
        if (row.error === '') {
          expect(callback.error === undefined).assertEqual(true);
        } else {
          expect(callback.error).assertEqual(row.error);
        }
      }
    });

    it('accountAuthErrorTable', 0, () => {
      const required: Record<string, Object> = { 'code': 'ACCOUNT_AUTH_REQUIRED' };
      expect(isAccountAuthError(required)).assertEqual(true);
      const expired: Record<string, Object> = { 'code': 'ACCOUNT_AUTH_EXPIRED' };
      expect(isAccountAuthError(expired)).assertEqual(true);
      const invalid: Record<string, Object> = { 'code': 'ACCOUNT_AUTH_INVALID' };
      expect(isAccountAuthError(invalid)).assertEqual(true);
      const offline: Record<string, Object> = { 'code': 'HOST_OFFLINE' };
      expect(isAccountAuthError(offline)).assertEqual(false);
      const plain: Record<string, Object> = { 'message': 'x' };
      expect(isAccountAuthError(plain)).assertEqual(false);
    });
  });
}
