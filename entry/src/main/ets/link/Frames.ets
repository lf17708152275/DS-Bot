import { randomBytes, utf8, utf8Decode } from './Crypto';

export const PROTOCOL_VERSION: number = 1;
export const MAX_CONTROL_FRAME_BYTES: number = 64 * 1024;
export const MAX_RELAY_FRAME_BYTES: number = 1024 * 1024;
export const SECURE_FRAGMENT_CHUNK_BYTES: number = 48 * 1024;
export const MAX_RELAY_BYTES_PER_SECOND: number = 8 * MAX_RELAY_FRAME_BYTES;
export const MAX_RELAY_FRAMES_PER_SECOND: number = 512;
export const MAX_SECURE_MESSAGE_BYTES: number = 4 * 1024 * 1024;
export const SECURE_ASSEMBLY_TTL_MS: number = 30000;

const SECURE_FRAGMENT_MAGIC: number[] = [0x44, 0x53, 0x42, 0x46]; // DSBF
const SECURE_FRAGMENT_VERSION: number = 1;
const SECURE_FRAGMENT_HEADER_BYTES: number = 17;
const MAX_IN_FLIGHT_SECURE_MESSAGES: number = 8;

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
  pairingCode?: string;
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
}

export interface ConnectRequestPayload {
  hostDeviceId: string;
}

export interface ConnectAcceptedPayload {
  connectionId: string;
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
}

export interface EventPayload {
  event: string;
  data: Object;
  seq?: number;
}

export class FrameError extends Error {
  code: string;

  constructor(code: string, message: string) {
    super(message);
    this.code = code;
  }
}

export function randomId(): string {
  const bytes = randomBytes(16);
  let out = '';
  for (let i = 0; i < bytes.byteLength; i += 1) {
    out += bytes[i].toString(16).padStart(2, '0');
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

export function encodeControlFrame(frame: ControlFrame, maxControl: number = MAX_CONTROL_FRAME_BYTES,
  maxRelay: number = MAX_RELAY_FRAME_BYTES): string {
  assertEnvelope(frame);
  const encoded = JSON.stringify(frame);
  const limit = frame.type === 'relay' ? Math.min(maxRelay, MAX_RELAY_FRAME_BYTES) : Math.min(maxControl, MAX_CONTROL_FRAME_BYTES);
  if (utf8(encoded).byteLength > limit) {
    throw new FrameError('FRAME_TOO_LARGE', 'Control frame exceeds its limit.');
  }
  return encoded;
}

export function decodeControlFrame(text: string): ControlFrame {
  if (utf8(text).byteLength > MAX_RELAY_FRAME_BYTES) {
    throw new FrameError('FRAME_TOO_LARGE', 'Control frame exceeds the Relay frame limit.');
  }
  const frame = JSON.parse(text) as ControlFrame;
  assertEnvelope(frame);
  if (!contains(CONTROL_FRAME_TYPES, frame.type)) {
    throw new FrameError('INVALID_FRAME', 'Control frame type is invalid.');
  }
  return frame;
}

export function encodeMessage(message: RemoteMessage): Uint8Array {
  return utf8(JSON.stringify(message));
}

export function decodeMessage(data: Uint8Array): RemoteMessage {
  const text = utf8Decode(data);
  const message = JSON.parse(text) as RemoteMessage;
  if (message.v !== PROTOCOL_VERSION || typeof message.id !== 'string' || message.id.length === 0 ||
    typeof message.type !== 'string' || typeof message.timestamp !== 'number' ||
    message.payload === null || typeof message.payload !== 'object' ||
    !contains(MESSAGE_TYPES, message.type)) {
    throw new FrameError('INVALID_MESSAGE', 'Remote message is invalid.');
  }
  return message;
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