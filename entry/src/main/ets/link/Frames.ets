import { randomBytes, utf8, utf8Decode } from './Crypto';

export const PROTOCOL_VERSION: number = 1;
// Where the Relay Server listens; a bare relay host means this path.
export const LINK_PATH: string = '/v1/link';
export const RELAY_CAPABILITY: string = 'transport.relay';
export const RELAY_BINARY_CAPABILITY: string = 'transport.relay.binary';
export const MAX_CONTROL_FRAME_BYTES: number = 64 * 1024;
export const MAX_RELAY_FRAME_BYTES: number = 1024 * 1024;
export const SECURE_FRAGMENT_CHUNK_BYTES: number = 48 * 1024;
export const MAX_RELAY_BYTES_PER_SECOND: number = 8 * MAX_RELAY_FRAME_BYTES;
export const MAX_RELAY_FRAMES_PER_SECOND: number = 512;
export const MAX_SECURE_MESSAGE_BYTES: number = 4 * 1024 * 1024;

export const BINARY_RELAY_VERSION: number = 1;
export const BINARY_RELAY_HEADER_BYTES: number = 26;

const SECURE_FRAGMENT_MAGIC: number[] = [0x44, 0x53, 0x42, 0x46]; // DSBF
const SECURE_FRAGMENT_VERSION: number = 1;
const SECURE_FRAGMENT_HEADER_BYTES: number = 17;
const BINARY_MESSAGE_MAGIC: number[] = [0x44, 0x53, 0x42, 0x42]; // DSBB
const BINARY_MESSAGE_VERSION: number = 1;
const BINARY_MESSAGE_HEADER_BYTES: number = 9;
const MAX_IN_FLIGHT_SECURE_MESSAGES: number = 8;
export const SECURE_ASSEMBLY_TTL_MS: number = 30000;

const HEX_CHARS: string = '0123456789abcdef';
const UUID_RE: RegExp = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function utf8ByteLength(value: string): number {
  return utf8(value).byteLength;
}

export const CONTROL_FRAME_TYPES: string[] = [
  'hello', 'hello.ack', 'connect.request', 'connect.incoming', 'connect.accepted',
  'connect.rejected', 'secure.handshake', 'relay', 'ping', 'pong', 'error'
];

export const MESSAGE_TYPES: string[] = ['rpc.request', 'rpc.response', 'rpc.error', 'event'];

export interface ControlFrame {
  v: number;
  id: string;
  type: string;
  timestamp: number;
  payload: Object;
}

export interface RemoteMessage {
  v: number;
  id: string;
  type: string;
  timestamp: number;
  payload: Object;
}

export interface HelloPayload {
  role: string;
  deviceId: string;
  identityKey: string;
  accessToken: string;
  /** Optional cloud account JWT (Ed25519) for auth-enabled Relay Servers. */
  accountToken?: string;
  protocols: number[];
  capabilities: string[];
  clientVersion?: string;
}

export interface HelloAckPayload {
  protocol: number;
  serverVersion: string;
  connectionSessionId: string;
  heartbeatIntervalMs: number;
  maxControlFrameBytes: number;
  maxRelayFrameBytes: number;
  capabilities?: string[];
  authMode?: string; // 'off' | 'optional' | 'required'
  authIssuer?: string;
  accountId?: string;
}

export interface ConnectRequestPayload {
  hostDeviceId: string;
}

export interface ConnectIncomingPayload {
  connectionId: string;
  clientDeviceId: string;
  clientIdentityKey: string;
  binary?: boolean;
}

export interface ConnectAcceptedPayload {
  connectionId: string;
  binary?: boolean;
}

export interface ConnectRejectedPayload {
  connectionId: string;
  code?: string;
  message?: string;
}

export interface SecureHandshakePayload {
  connectionId: string;
  targetDeviceId: string;
  step: number;
  data: string;
}

export interface RelayPayload {
  connectionId: string;
  targetDeviceId: string;
  counter: number;
  ciphertext: string;
}

export interface ControlErrorPayload {
  code: string;
  message: string;
  retryable?: boolean;
  connectionId?: string;
}

export interface RpcRequestPayload {
  method: string;
  params: Object;
}

export interface RpcResponsePayload {
  requestId: string;
  result: Object;
}

export interface RpcErrorPayload {
  requestId: string;
  code: string;
  message: string;
  details?: Object;
  retryable?: boolean;
}

export interface EventPayload {
  event: string;
  data: Object;
  seq?: number;
}

export interface DecodedBinaryRelayFrame {
  connectionIdHex: string;
  counter: number;
  ciphertext: Uint8Array;
}

export class FrameError extends Error {
  code: string;

  constructor(code: string, message: string) {
    super(message);
    this.code = code;
  }
}

export function randomId(): string {
  // Matches RN's crypto.randomUUID(): 36-char lowercase hex with dashes, v4 bits set.
  const bytes = randomBytes(16);
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  let out = '';
  for (let i = 0; i < 16; i += 1) {
    out += bytes[i].toString(16).padStart(2, '0');
    if (i === 3 || i === 5 || i === 7 || i === 9) {
      out += '-';
    }
  }
  return out;
}

/** Keeps only the capabilities both sides offered, in the order this side offered them. */
export function acceptNegotiatedCapabilities(offered: string[], selected: Object): string[] {
  // 对拍（T013）修正：RN 是**全有或全无**——selected 里混入任何非字符串就整体作废，
  // 而不是跳过坏项继续协商。
  if (!Array.isArray(selected)) {
    return [];
  }
  const arr = selected as Object[];
  for (let i = 0; i < arr.length; i += 1) {
    if (typeof arr[i] !== 'string') {
      return [];
    }
  }
  const chosen = new Set<string>();
  for (let i = 0; i < arr.length; i += 1) {
    chosen.add(arr[i] as string);
  }
  const out: string[] = [];
  for (let i = 0; i < offered.length; i += 1) {
    if (chosen.has(offered[i])) {
      out.push(offered[i]);
    }
  }
  return out;
}

export function createControlFrame(type: string, payload: Object, id?: string): ControlFrame {
  const frame: ControlFrame = {
    v: PROTOCOL_VERSION,
    id: id ?? randomId(),
    type: type,
    timestamp: Date.now(),
    payload: payload
  };
  return frame;
}

export function createMessage(type: string, payload: Object, id?: string): RemoteMessage {
  const message: RemoteMessage = {
    v: PROTOCOL_VERSION,
    id: id ?? randomId(),
    type: type,
    timestamp: Date.now(),
    payload: payload
  };
  return message;
}

export function createRpcRequest(method: string, params: Object, id?: string): RemoteMessage {
  const payload: RpcRequestPayload = { method: method, params: params };
  return createMessage('rpc.request', payload, id);
}

function contains(list: string[], value: string): boolean {
  return list.indexOf(value) >= 0;
}

function assertEnvelope(value: ControlFrame): void {
  if (value.v !== PROTOCOL_VERSION || typeof value.id !== 'string' || value.id.length === 0 ||
    typeof value.type !== 'string' || typeof value.timestamp !== 'number' ||
    value.payload === null || typeof value.payload !== 'object') {
    throw new FrameError('INVALID_FRAME', 'Control frame is invalid.');
  }
}

function assertControlFrameSize(bytes: number, type: string, maxControl: number, maxRelay: number): void {
  const configured = type === 'relay' ? maxRelay : maxControl;
  const protocolMaximum = type === 'relay' ? MAX_RELAY_FRAME_BYTES : MAX_CONTROL_FRAME_BYTES;
  const maximum = configured === undefined ? protocolMaximum : Math.min(protocolMaximum, configured);
  if (!Number.isSafeInteger(maximum) || maximum <= 0) {
    throw new FrameError('INVALID_LIMIT', 'Control frame limit is invalid.');
  }
  if (bytes > maximum) {
    throw new FrameError('FRAME_TOO_LARGE',
      `${type === 'relay' ? 'Relay' : 'Control'} frame exceeds its limit.`);
  }
}

export function encodeControlFrame(frame: ControlFrame, maxControl: number = MAX_CONTROL_FRAME_BYTES,
  maxRelay: number = MAX_RELAY_FRAME_BYTES): string {
  assertEnvelope(frame);
  if (!contains(CONTROL_FRAME_TYPES, frame.type)) {
    throw new FrameError('INVALID_FRAME', 'Control frame is invalid.');
  }
  const encoded = JSON.stringify(frame);
  assertControlFrameSize(utf8ByteLength(encoded), frame.type, maxControl, maxRelay);
  return encoded;
}

export function decodeControlFrame(text: string, maxControl: number = MAX_CONTROL_FRAME_BYTES,
  maxRelay: number = MAX_RELAY_FRAME_BYTES): ControlFrame {
  if (utf8ByteLength(text) > MAX_RELAY_FRAME_BYTES) {
    throw new FrameError('FRAME_TOO_LARGE', 'Control frame exceeds the Relay frame limit.');
  }
  const frame = JSON.parse(text) as ControlFrame;
  assertEnvelope(frame);
  if (!contains(CONTROL_FRAME_TYPES, frame.type)) {
    throw new FrameError('INVALID_FRAME', 'Control frame is invalid.');
  }
  assertControlFrameSize(utf8ByteLength(text), frame.type, maxControl, maxRelay);
  return frame;
}

/** Wraps an RPC return value with a raw binary sidecar so the link skips base64 encoding. */
export class BinaryReply {
  readonly value: Object;
  readonly binary: Uint8Array;

  constructor(value: Object, binary: Uint8Array) {
    this.value = value;
    this.binary = binary;
  }
}

export function isBinaryReply(value: Object): boolean {
  return value instanceof BinaryReply;
}

export function encodeMessage(message: RemoteMessage, binary?: Uint8Array): Uint8Array {
  const jsonBytes = utf8(JSON.stringify(message));
  if (binary === undefined) {
    return jsonBytes;
  }
  const out = new Uint8Array(BINARY_MESSAGE_HEADER_BYTES + jsonBytes.byteLength + binary.byteLength);
  out.set(BINARY_MESSAGE_MAGIC, 0);
  out[4] = BINARY_MESSAGE_VERSION;
  const view = new DataView(out.buffer, out.byteOffset, out.byteLength);
  view.setUint32(5, jsonBytes.byteLength, false);
  out.set(jsonBytes, BINARY_MESSAGE_HEADER_BYTES);
  out.set(binary, BINARY_MESSAGE_HEADER_BYTES + jsonBytes.byteLength);
  return out;
}

export interface MessageWithBinary {
  message: RemoteMessage;
  binary?: Uint8Array;
}

export function decodeMessageWithBinary(data: Uint8Array): MessageWithBinary {
  if (isBinaryMessage(data)) {
    if (data.byteLength < BINARY_MESSAGE_HEADER_BYTES || data[4] !== BINARY_MESSAGE_VERSION) {
      throw new FrameError('INVALID_MESSAGE', 'Binary remote message header is invalid.');
    }
    const view = new DataView(data.buffer, data.byteOffset, data.byteLength);
    const metaLen = view.getUint32(5, false);
    const binStart = BINARY_MESSAGE_HEADER_BYTES + metaLen;
    if (metaLen === 0 || binStart > data.byteLength) {
      throw new FrameError('INVALID_MESSAGE', 'Binary remote message length is invalid.');
    }
    const metaText = utf8Decode(data.subarray(BINARY_MESSAGE_HEADER_BYTES, binStart));
    const message = parseRemoteMessageText(metaText);
    const out: MessageWithBinary = { message: message, binary: data.subarray(binStart) };
    return out;
  }
  const out: MessageWithBinary = { message: decodeMessage(data) };
  return out;
}

export function decodeMessage(data: Uint8Array): RemoteMessage {
  return parseRemoteMessageText(utf8Decode(data));
}

function parseRemoteMessageText(text: string): RemoteMessage {
  const message = JSON.parse(text) as RemoteMessage;
  if (message.v !== PROTOCOL_VERSION || typeof message.id !== 'string' || message.id.length === 0 ||
    typeof message.type !== 'string' || typeof message.timestamp !== 'number' ||
    message.payload === null || typeof message.payload !== 'object' ||
    !contains(MESSAGE_TYPES, message.type)) {
    throw new FrameError('INVALID_MESSAGE', 'Remote message is invalid.');
  }
  return message;
}

function isBinaryMessage(frame: Uint8Array): boolean {
  if (frame.byteLength < BINARY_MESSAGE_MAGIC.length) {
    return false;
  }
  for (let i = 0; i < BINARY_MESSAGE_MAGIC.length; i += 1) {
    if (frame[i] !== BINARY_MESSAGE_MAGIC[i]) {
      return false;
    }
  }
  return true;
}

/** Parses a canonical 36-char UUID into 16 raw bytes, or returns undefined if not a UUID. */
export function uuidToBytes(uuid: string): Uint8Array | undefined {
  if (!UUID_RE.test(uuid)) {
    return undefined;
  }
  const hex = uuid.replace(/-/g, '');
  const out = new Uint8Array(16);
  for (let i = 0; i < 16; i += 1) {
    out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  }
  return out;
}

/** Formats 16 raw UUID bytes as a 32-char lowercase hex lookup key. */
export function uuidBytesToHex(bytes: Uint8Array, offset: number = 0): string {
  let out = '';
  for (let i = 0; i < 16; i += 1) {
    const b = bytes[offset + i];
    out += HEX_CHARS[b >> 4] + HEX_CHARS[b & 0x0f];
  }
  return out;
}

export function encodeBinaryRelayFrame(connectionIdBytes: Uint8Array, counter: number,
  ciphertext: Uint8Array, maxRelay: number = MAX_RELAY_FRAME_BYTES): Uint8Array {
  if (connectionIdBytes.byteLength !== 16) {
    throw new FrameError('INVALID_FRAME', 'Binary relay connection id must be 16 bytes.');
  }
  if (!Number.isSafeInteger(counter) || counter < 0) {
    throw new FrameError('INVALID_FRAME', 'Binary relay counter is invalid.');
  }
  const total = BINARY_RELAY_HEADER_BYTES + ciphertext.byteLength;
  assertControlFrameSize(total, 'relay', MAX_CONTROL_FRAME_BYTES, maxRelay);
  const frame = new Uint8Array(total);
  frame[0] = BINARY_RELAY_VERSION;
  frame[1] = 0;
  frame.set(connectionIdBytes, 2);
  const view = new DataView(frame.buffer, frame.byteOffset, frame.byteLength);
  view.setUint32(18, Math.floor(counter / 0x100000000), false);
  view.setUint32(22, counter >>> 0, false);
  frame.set(ciphertext, BINARY_RELAY_HEADER_BYTES);
  return frame;
}

export function decodeBinaryRelayFrame(data: Uint8Array,
  maxRelay: number = MAX_RELAY_FRAME_BYTES): DecodedBinaryRelayFrame {
  assertControlFrameSize(data.byteLength, 'relay', MAX_CONTROL_FRAME_BYTES, maxRelay);
  if (data.byteLength < BINARY_RELAY_HEADER_BYTES || data[0] !== BINARY_RELAY_VERSION || data[1] !== 0) {
    throw new FrameError('INVALID_FRAME', 'Binary relay frame header is invalid.');
  }
  const view = new DataView(data.buffer, data.byteOffset, data.byteLength);
  const counter = view.getUint32(18, false) * 0x100000000 + view.getUint32(22, false);
  if (!Number.isSafeInteger(counter)) {
    throw new FrameError('INVALID_FRAME', 'Binary relay counter is invalid.');
  }
  const out: DecodedBinaryRelayFrame = {
    connectionIdHex: uuidBytesToHex(data, 2),
    counter: counter,
    ciphertext: data.subarray(BINARY_RELAY_HEADER_BYTES)
  };
  return out;
}

class FragmentAssembly {
  total: number = 0;
  totalBytes: number = 0;
  receivedBytes: number = 0;
  updatedAt: number = 0;
  chunks: Uint8Array[] = [];
}

/** Splits plaintext before Noise encryption and joins it after decryption. */
export class SecureMessageCodec {
  private nextMessageId: number = 1;
  private assemblies: Map<number, FragmentAssembly> = new Map<number, FragmentAssembly>();
  private readonly assemblyTtlMs: number;

  constructor(assemblyTtlMs: number = SECURE_ASSEMBLY_TTL_MS) {
    this.assemblyTtlMs = assemblyTtlMs;
  }

  encode(message: Uint8Array): Uint8Array[] {
    if (message.byteLength > MAX_SECURE_MESSAGE_BYTES) {
      throw new FrameError('MESSAGE_TOO_LARGE', 'Secure message exceeds the reassembly limit.');
    }
    if (message.byteLength <= SECURE_FRAGMENT_CHUNK_BYTES) {
      return [message];
    }
    const messageId = this.nextMessageId;
    this.nextMessageId = messageId === 0xffffffff ? 1 : messageId + 1;
    const total = Math.ceil(message.byteLength / SECURE_FRAGMENT_CHUNK_BYTES);
    const frames: Uint8Array[] = [];
    for (let index = 0; index < total; index += 1) {
      const start = index * SECURE_FRAGMENT_CHUNK_BYTES;
      const chunk = message.slice(start, Math.min(message.byteLength, start + SECURE_FRAGMENT_CHUNK_BYTES));
      const frame = new Uint8Array(SECURE_FRAGMENT_HEADER_BYTES + chunk.byteLength);
      frame.set(SECURE_FRAGMENT_MAGIC, 0);
      frame[4] = SECURE_FRAGMENT_VERSION;
      const view = new DataView(frame.buffer, frame.byteOffset, frame.byteLength);
      view.setUint32(5, messageId, false);
      view.setUint16(9, index, false);
      view.setUint16(11, total, false);
      view.setUint32(13, message.byteLength, false);
      frame.set(chunk, SECURE_FRAGMENT_HEADER_BYTES);
      frames.push(frame);
    }
    return frames;
  }

  decode(frame: Uint8Array): Uint8Array | undefined {
    const currentTime = Date.now();
    if (this.assemblies.size > 0) {
      this.sweepExpired(currentTime);
    }
    if (!isSecureFragment(frame)) {
      return frame;
    }
    if (frame.byteLength < SECURE_FRAGMENT_HEADER_BYTES || frame[4] !== SECURE_FRAGMENT_VERSION) {
      throw new FrameError('BAD_FRAGMENT', 'Secure fragment header is invalid.');
    }
    const view = new DataView(frame.buffer, frame.byteOffset, frame.byteLength);
    const messageId = view.getUint32(5, false);
    const index = view.getUint16(9, false);
    const total = view.getUint16(11, false);
    const totalBytes = view.getUint32(13, false);
    if (messageId === 0 || total < 2 || index >= total || totalBytes <= SECURE_FRAGMENT_CHUNK_BYTES ||
      totalBytes > MAX_SECURE_MESSAGE_BYTES || total !== Math.ceil(totalBytes / SECURE_FRAGMENT_CHUNK_BYTES)) {
      throw new FrameError('BAD_FRAGMENT', 'Secure fragment metadata is invalid.');
    }
    const expectedChunkBytes = Math.min(SECURE_FRAGMENT_CHUNK_BYTES, totalBytes - index * SECURE_FRAGMENT_CHUNK_BYTES);
    const chunk = frame.slice(SECURE_FRAGMENT_HEADER_BYTES);
    if (chunk.byteLength !== expectedChunkBytes) {
      throw new FrameError('BAD_FRAGMENT', 'Secure fragment length is invalid.');
    }

    let assembly = this.assemblies.get(messageId);
    if (assembly === undefined) {
      if (index !== 0 || this.assemblies.size >= MAX_IN_FLIGHT_SECURE_MESSAGES) {
        throw new FrameError('BAD_FRAGMENT', 'Secure fragment sequence is invalid.');
      }
      const created = new FragmentAssembly();
      created.total = total;
      created.totalBytes = totalBytes;
      created.updatedAt = currentTime;
      this.assemblies.set(messageId, created);
      assembly = created;
    }
    if (assembly.total !== total || assembly.totalBytes !== totalBytes || index !== assembly.chunks.length) {
      this.assemblies.delete(messageId);
      throw new FrameError('BAD_FRAGMENT', 'Secure fragment sequence is invalid.');
    }
    assembly.chunks.push(chunk.slice(0));
    assembly.receivedBytes += chunk.byteLength;
    assembly.updatedAt = currentTime;
    if (assembly.chunks.length < total) {
      return undefined;
    }
    this.assemblies.delete(messageId);
    if (assembly.receivedBytes !== totalBytes) {
      throw new FrameError('BAD_FRAGMENT', 'Secure message length is invalid.');
    }
    const message = new Uint8Array(totalBytes);
    let offset = 0;
    for (let i = 0; i < assembly.chunks.length; i += 1) {
      const part = assembly.chunks[i];
      message.set(part, offset);
      offset += part.byteLength;
    }
    return message;
  }

  reset(): void {
    this.nextMessageId = 1;
    this.assemblies.clear();
  }

  private sweepExpired(now: number): void {
    if (!Number.isFinite(this.assemblyTtlMs) || this.assemblyTtlMs <= 0) {
      return;
    }
    const expired: number[] = [];
    this.assemblies.forEach((value: FragmentAssembly, key: number) => {
      if (now - value.updatedAt > this.assemblyTtlMs) {
        expired.push(key);
      }
    });
    for (let i = 0; i < expired.length; i += 1) {
      this.assemblies.delete(expired[i]);
    }
  }
}

function isSecureFragment(frame: Uint8Array): boolean {
  if (frame.byteLength < SECURE_FRAGMENT_MAGIC.length) {
    return false;
  }
  for (let i = 0; i < SECURE_FRAGMENT_MAGIC.length; i += 1) {
    if (frame[i] !== SECURE_FRAGMENT_MAGIC[i]) {
      return false;
    }
  }
  return true;
}
