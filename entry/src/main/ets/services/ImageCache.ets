// 字节预算 LRU 图片缓存 + 有界并发抓取 + 二进制分块回包拼装
// （RN `mobile/src/team/image-cache.ts` v0.4.12 的 1:1 移植）。
//
// 语义（image-cache.test.ts 全覆盖，T033 对拍）：
//   - 三份独立 LRU：预览图（16 MB / 120 条）、原图（24 MB / 8 条）、Markdown 图
//     （16 MB / 64 条）；`get` 刷新热度，`set` 超条数/超预算从最旧端逐出。
//   - 共享有界并发（同时最多 3 个在途请求，全缓存共用一个闸门）：快速滚动时
//     不会打爆 Relay / Host。
//   - 在途去重（inFlightImages / inFlightMarkdown）：同一张图并发请求只发一次
//     RPC，后来的共享同一个 Promise。
//   - 分块回包拼装（readRemainingImageChunks）：首块 `done: false` + `nextOffset`
//     就继续按 offset 拉，每块校验 `nextOffset === offset + 本块字节数`，对不上
//     抛 `Image transfer failed`（文件被换/丢块的防陈旧校验）。
//   - `markdown-image` 的 `knownRev` 条件请求：命中未变化回 `unchanged: true` 时
//     原地复用缓存条目；条件请求在途时条目被 LRU 逐出则不带 knownRev 重取一次，
//     绝不把 unchanged 回包当成坏图。
//
// 平台差异（对齐 RN 原生，非 Web）：
//   - 无 Blob URL：RN 的 `canUseBlobUrls()`/`revokeNow`/`revokeOrDefer` 只在 Web
//     生效，原生（鸿蒙同）`objectUrl` 恒 false，条目就是内存里的 `data:` URI
//     （base64 进 JS 堆），被逐出只丢引用，由 GC 收。
//   - `retainImageEntry` 因此是 no-op：保留签名与调用点形状（RN items.tsx /
//     markdown.tsx 的 useEffect 清理函数）不变。
//   - 预算口径 = 编码后字符串长度（RN 原生 `bytes: b64.length` 同口径），
//     不是解码字节数。
//
// 调用方注入 `call` / `callBinary`（RN 同签名），由 `TeamStore.caller()` /
// `TeamStore.binaryCaller()` 提供（`context.tsx:96`：host 未协商二进制链路时
// callBinary 为 undefined，走 JSON+base64 分块回退）。

import { util } from '@kit.ArkTS';
import { Photo } from '../data/Models';
import { asRecord, at } from '../data/Parse';
import { BinaryAnswer, RawBinaryCaller, RawCaller } from '../data/api/Rpc';
import { byTier } from '../common/DeviceTier';
import { utf8Decode } from '../link/Crypto';

// ---------------------------------------------------------------- 常量

/** 同时在途的图片请求上限（预览/原图/Markdown 共用一个闸门）。 */
const MAX_CONCURRENT_FETCHES: number = 3;
// 预算按设备档位取（common/DeviceTier）：base64 字符串全在 ArkTS 堆里，低端机照抄高档预算
// 会让堆直接翻倍。高档 = 1:1 复刻时的原始值（16/120、24/8、16/64）。
const PREVIEW_BUDGET_BYTES: number = byTier(6, 10, 16) * 1024 * 1024;
const PREVIEW_MAX_ENTRIES: number = byTier(60, 90, 120);
const ORIGINAL_BUDGET_BYTES: number = byTier(8, 14, 24) * 1024 * 1024;
const ORIGINAL_MAX_ENTRIES: number = byTier(4, 6, 8);
const MD_BUDGET_BYTES: number = byTier(6, 10, 16) * 1024 * 1024;
const MD_MAX_ENTRIES: number = byTier(32, 48, 64);

const base64Helper: util.Base64Helper = new util.Base64Helper();

// ---------------------------------------------------------------- 条目

/** 一张已缓存的图（RN `CachedImage`；无 Web 专属的 `blob`/`refCount`/`evicted`）。 */
export class CachedImage {
  /** `data:` URI（原生路径）；SVG 条目无 uri 只有 svg 原文。 */
  uri?: string;
  mime?: string;
  /** Markdown 内嵌 SVG 的原文（鸿蒙 Image 不直接渲染，由视图层决定）。 */
  svg?: string;
  /** `markdown-image` 的版本号（条件请求 knownRev / 预览复用都用它）。 */
  rev?: string;
  isPreview?: boolean;
  /** 计入 LRU 预算的字节数（data URI 按编码后长度计）。 */
  bytes: number = 0;
  /** 恒 false（无 Blob URL；见文件头「平台差异」）。 */
  objectUrl: boolean = false;
  at: number = 0;
}

/** `bytesToImageUri` / `base64ToImageUri` 的产物（RN 的内联对象）。 */
export class EncodedImage {
  uri: string = '';
  objectUrl: boolean = false;
  bytes: number = 0;
}

/** `photoFromCachedImage` 的 data URI 前缀（RN 同正则）。 */
const DATA_URI_PREFIX: RegExp = /^data:([^;]+);base64,/i;

/**
 * 从缓存条目里提一张 `Photo`（RN `photoFromCachedImage`）：保存/分享需要的是
 * { mime, base64 } 而不是 URI。uri 不是 data URI（外部链接）或 base64 为空 →
 * undefined。
 */
export function photoFromCachedImage(entry: CachedImage | undefined, name?: string): Photo | undefined {
  if (entry === undefined) {
    return undefined;
  }
  const uri: string | undefined = entry.uri;
  if (uri === undefined) {
    return undefined;
  }
  const match: RegExpExecArray | null = DATA_URI_PREFIX.exec(uri);
  if (match === null) {
    return undefined;
  }
  const data: string = uri.slice(match[0].length);
  if (data.length === 0) {
    return undefined;
  }
  const photo: Photo = new Photo();
  const mime: string | undefined = entry.mime;
  photo.mime = mime !== undefined ? mime : match[1].toLowerCase();
  photo.data = data;
  if (name !== undefined) {
    photo.name = name;
  }
  return photo;
}

/**
 * UI 持有计数（RN `retainImageEntry`）：Web 上被逐出的 Blob URL 要等最后一个
 * 挂载方卸载才 revoke。鸿蒙无 Blob URL，被逐出条目只丢引用，这里保留签名与
 * 调用点形状（`useEffect` 的清理函数）不变。
 */
export function retainImageEntry(_entry: CachedImage | undefined): () => void {
  return (): void => {};
}

// ---------------------------------------------------------------- URI 编码

/** 原始字节 → `data:` URI（RN `bytesToImageUri` 原生分支）。 */
export function bytesToImageUri(bytes: Uint8Array, mime: string): EncodedImage {
  const b64: string = base64Helper.encodeToStringSync(bytes);
  const out: EncodedImage = new EncodedImage();
  out.uri = `data:${mime};base64,${b64}`;
  out.bytes = b64.length;
  return out;
}

/** base64 → `data:` URI（RN `base64ToImageUri` 原生分支：直接拼，不解码再编码）。 */
export function base64ToImageUri(base64: string, mime: string): EncodedImage {
  const out: EncodedImage = new EncodedImage();
  out.uri = `data:${mime};base64,${base64}`;
  out.bytes = base64.length;
  return out;
}

// ---------------------------------------------------------------- 字节预算 LRU

/** 字节预算 + 条数上限的 LRU（RN `BoundedImageLru`；`get` 刷新热度）。 */
export class BoundedImageLru {
  private map: Map<string, CachedImage> = new Map<string, CachedImage>();
  private totalBytes: number = 0;
  private readonly maxBytes: number;
  private readonly maxEntries: number;

  constructor(maxBytes: number, maxEntries: number) {
    this.maxBytes = maxBytes;
    this.maxEntries = maxEntries;
  }

  get(key: string): CachedImage | undefined {
    const entry: CachedImage | undefined = this.map.get(key);
    if (entry === undefined) {
      return undefined;
    }
    this.map.delete(key);
    this.map.set(key, entry);
    return entry;
  }

  set(key: string, entry: CachedImage): void {
    const prev: CachedImage | undefined = this.map.get(key);
    if (prev !== undefined) {
      this.totalBytes -= prev.bytes;
      this.map.delete(key);
    }
    this.map.set(key, entry);
    this.totalBytes += entry.bytes;
    while (this.map.size > this.maxEntries || (this.totalBytes > this.maxBytes && this.map.size > 1)) {
      let oldestKey: string | undefined = undefined;
      for (const key0 of this.map.keys()) {
        oldestKey = key0;
        break;
      }
      if (oldestKey === undefined) {
        break;
      }
      const oldest: CachedImage | undefined = this.map.get(oldestKey);
      this.map.delete(oldestKey);
      if (oldest !== undefined) {
        this.totalBytes -= oldest.bytes;
      }
    }
  }

  values(): CachedImage[] {
    const out: CachedImage[] = [];
    this.map.forEach((entry: CachedImage) => {
      out.push(entry);
    });
    return out;
  }

  size(): number {
    return this.map.size;
  }

  bytes(): number {
    return this.totalBytes;
  }

  clear(): void {
    this.map.clear();
    this.totalBytes = 0;
  }
}

// ---------------------------------------------------------------- 有界并发

// 共享闸门：快速滚动时不让并发的图片请求打爆 Relay / Host。
let activeFetches: number = 0;
const waitQueue: Array<() => void> = new Array<() => void>();

function releaseFetchSlot(): void {
  activeFetches -= 1;
  const next: (() => void) | undefined = waitQueue.shift();
  if (next !== undefined) {
    next();
  }
}

/** RN `runBounded`：同时最多 3 个在途；排队者的槽位由先行者释放时让出。 */
function runBounded<T>(task: () => Promise<T>): Promise<T> {
  if (activeFetches < MAX_CONCURRENT_FETCHES) {
    activeFetches += 1;
    return task().then((value: T): T => {
      releaseFetchSlot();
      return value;
    }, (error: Error): T => {
      releaseFetchSlot();
      throw error;
    });
  }
  return new Promise<T>((resolve, reject) => {
    waitQueue.push((): void => {
      activeFetches += 1;
      task().then((value: T): void => {
        releaseFetchSlot();
        resolve(value);
      }, (error: Error): void => {
        releaseFetchSlot();
        reject(error);
      });
    });
  });
}

// ---------------------------------------------------------------- 缓存实例

export const previewImageCache: BoundedImageLru = new BoundedImageLru(PREVIEW_BUDGET_BYTES, PREVIEW_MAX_ENTRIES);
export const originalImageCache: BoundedImageLru =
  new BoundedImageLru(ORIGINAL_BUDGET_BYTES, ORIGINAL_MAX_ENTRIES);
export const markdownImageCache: BoundedImageLru = new BoundedImageLru(MD_BUDGET_BYTES, MD_MAX_ENTRIES);

const inFlightImages: Map<string, Promise<CachedImage>> = new Map<string, Promise<CachedImage>>();
const inFlightMarkdown: Map<string, Promise<CachedImage | undefined>> =
  new Map<string, Promise<CachedImage | undefined>>();

// ---------------------------------------------------------------- 分块回包

/** base64 → 原始字节（RN `decodeBase64Slice`；鸿蒙统一 `Base64Helper`）。 */
function decodeBase64Slice(base64: string): Uint8Array {
  return base64Helper.decodeSync(base64);
}

function concatUint8Arrays(parts: Uint8Array[]): Uint8Array {
  if (parts.length === 1) {
    return parts[0];
  }
  let total: number = 0;
  for (const part of parts) {
    total += part.byteLength;
  }
  const joined: Uint8Array = new Uint8Array(total);
  let offset: number = 0;
  for (const part of parts) {
    joined.set(part, offset);
    offset += part.byteLength;
  }
  return joined;
}

/**
 * `image` / `markdown-image` 分块回包的元信息（RN `ChunkedImageMeta`）。
 * `nextOffset`/`hasDone` 用哨兵区分「host 没给」和「给了 0/false」。
 */
class ChunkedImageMeta {
  mime: string = '';
  /** `image` 端点：本块 base64（二进制帧路径为空，字节在 sidecar 里）。 */
  data: string = '';
  /** `markdown-image` 端点：本块 base64。 */
  bytes: string = '';
  rev: string = '';
  unchanged: boolean = false;
  preview: boolean = false;
  size: number = 0;
  /** 下一块偏移；`-1` = host 没给（RN `nextOffset?: number` 的 undefined 哨兵）。 */
  nextOffset: number = -1;
  /** host 是否给了 `done` 字段（RN `done?: boolean` 三态：没给不进分块分支）。 */
  hasDone: boolean = false;
  done: boolean = false;
}

function metaStr(record: Record<string, Object>, key: string): string {
  const value: Object | undefined = at(record, key);
  if (typeof value === 'string') {
    return value as string;
  }
  return '';
}

function metaBool(record: Record<string, Object>, key: string): boolean {
  const value: Object | undefined = at(record, key);
  if (typeof value === 'boolean') {
    return value as boolean;
  }
  return false;
}

function metaNum(record: Record<string, Object>, key: string, fallback: number): number {
  const value: Object | undefined = at(record, key);
  if (typeof value === 'number') {
    return value as number;
  }
  return fallback;
}

function parseChunkedImageMeta(raw: Object): ChunkedImageMeta {
  const record: Record<string, Object> = asRecord(raw);
  const meta: ChunkedImageMeta = new ChunkedImageMeta();
  meta.mime = metaStr(record, 'mime');
  meta.data = metaStr(record, 'data');
  meta.bytes = metaStr(record, 'bytes');
  meta.rev = metaStr(record, 'rev');
  meta.unchanged = metaBool(record, 'unchanged');
  meta.preview = metaBool(record, 'preview');
  meta.size = metaNum(record, 'size', 0);
  meta.nextOffset = metaNum(record, 'nextOffset', -1);
  const done: Object | undefined = at(record, 'done');
  if (typeof done === 'boolean') {
    meta.hasDone = true;
    meta.done = done as boolean;
  }
  return meta;
}

/**
 * 把首块之后的分块拉完并拼成整份字节（RN `readRemainingImageChunks`）。
 * `makeChunkRequest` 负责复制 base 载荷字段 + `offset` / `version`。
 * 每块校验 `nextOffset === offset + 本块字节数`，未完块为空也视为失败 ——
 * 对不上就是传输断了或文件被换，直接抛 `Image transfer failed`。
 */
async function readRemainingImageChunks(
  endpoint: string,
  field: string,
  makeChunkRequest: (offset: number, version: string) => Object,
  firstMeta: ChunkedImageMeta,
  firstBinary: Uint8Array | undefined,
  call: RawCaller,
  callBinary: RawBinaryCaller | undefined,
): Promise<Uint8Array> {
  let firstSlice: Uint8Array;
  const firstText: string = field === 'data' ? firstMeta.data : firstMeta.bytes;
  if (firstBinary !== undefined) {
    firstSlice = firstBinary;
  } else if (firstText.length > 0) {
    firstSlice = decodeBase64Slice(firstText);
  } else {
    firstSlice = new Uint8Array(0);
  }
  const parts: Uint8Array[] = [firstSlice];
  let offset: number = firstMeta.nextOffset;
  const version: string = firstMeta.rev;
  for (;;) {
    const request: Object = makeChunkRequest(offset, version);
    let meta: ChunkedImageMeta = new ChunkedImageMeta();
    let bin: Uint8Array | undefined = undefined;
    if (callBinary !== undefined) {
      const answer: BinaryAnswer = await callBinary(endpoint, request, undefined, undefined);
      meta = parseChunkedImageMeta(answer.value);
      bin = answer.binary;
    } else {
      const raw: Object = await call(endpoint, request);
      meta = parseChunkedImageMeta(raw);
    }
    let slice: Uint8Array;
    const text: string = field === 'data' ? meta.data : meta.bytes;
    if (bin !== undefined) {
      slice = bin;
    } else if (text.length > 0) {
      slice = decodeBase64Slice(text);
    } else {
      slice = new Uint8Array(0);
    }
    if (meta.nextOffset !== offset + slice.byteLength || (!meta.done && slice.byteLength === 0)) {
      throw new Error('Image transfer failed');
    }
    parts.push(slice);
    offset = meta.nextOffset;
    if (meta.done) {
      break;
    }
  }
  return concatUint8Arrays(parts);
}

// ---------------------------------------------------------------- 端点载荷

/** `image` 端点载荷（`chunkable: true` + 首块/续块的 `offset`/`version`）。 */
class ImageFetchParams {
  sessionId: string = '';
  attachmentId: string = '';
  chunkable: boolean = true;
  preview?: boolean;
  /** 仅二进制链路：告知 host 回二进制 sidecar。 */
  binary?: boolean;
  offset?: number;
  version?: string;
}

/** `markdown-image` 端点载荷。 */
class MarkdownImageFetchParams {
  sessionId: string = '';
  path: string = '';
  botId?: string;
  chunkable: boolean = true;
  preview?: boolean;
  knownRev?: string;
  binary?: boolean;
  offset?: number;
  version?: string;
}

// ---------------------------------------------------------------- 会话附件图

/**
 * 取一张会话附件图（RN `fetchChatImageEntry`）：命中 LRU 或在途去重直接回，
 * 否则有界并发发起 `image` 请求（`chunkable: true`，二进制链路加 `binary: true`），
 * 分块回包拼完编码成 data URI 存进对应缓存。
 * `preview` 决定用预览缓存（缩略图）还是原图缓存。
 */
export function fetchChatImageEntry(call: RawCaller, callBinary: RawBinaryCaller | undefined,
  sessionId: string, attachmentId: string, preview: boolean): Promise<CachedImage> {
  const cache: BoundedImageLru = preview ? previewImageCache : originalImageCache;
  const cacheKey: string = `${sessionId}:${attachmentId}`;
  const hit: CachedImage | undefined = cache.get(cacheKey);
  if (hit !== undefined && hit.uri !== undefined) {
    return Promise.resolve(hit);
  }
  const flightKey: string = `${preview ? 'p' : 'o'}:${cacheKey}`;
  const existing: Promise<CachedImage> | undefined = inFlightImages.get(flightKey);
  if (existing !== undefined) {
    return existing;
  }
  // offset < 0 = 首块请求（不带 offset 字段）；version 非空才回传（RN 同款展开）。
  const makeRequest = (offset: number, version: string): Object => {
    const params: ImageFetchParams = new ImageFetchParams();
    params.sessionId = sessionId;
    params.attachmentId = attachmentId;
    params.chunkable = true;
    if (preview) {
      params.preview = true;
    }
    if (callBinary !== undefined) {
      params.binary = true;
    }
    if (offset >= 0) {
      params.offset = offset;
    }
    if (version.length > 0) {
      params.version = version;
    }
    return params;
  };
  const cleanup = (): void => {
    if (inFlightImages.get(flightKey) === promise) {
      inFlightImages.delete(flightKey);
    }
  };
  const promise: Promise<CachedImage> = runBounded(async (): Promise<CachedImage> => {
    let meta: ChunkedImageMeta = new ChunkedImageMeta();
    let rawBinary: Uint8Array | undefined = undefined;
    if (callBinary !== undefined) {
      const answer: BinaryAnswer = await callBinary('image', makeRequest(-1, ''), undefined, undefined);
      meta = parseChunkedImageMeta(answer.value);
      rawBinary = answer.binary;
    } else {
      const raw: Object = await call('image', makeRequest(-1, ''));
      meta = parseChunkedImageMeta(raw);
    }
    const mime: string = meta.mime.length > 0 ? meta.mime : 'image/png';
    let encoded: EncodedImage | undefined = undefined;
    if (meta.hasDone && !meta.done && meta.nextOffset >= 0) {
      const fullBytes: Uint8Array = await readRemainingImageChunks('image', 'data', makeRequest,
        meta, rawBinary, call, callBinary);
      if (fullBytes.byteLength > 0) {
        encoded = bytesToImageUri(fullBytes, mime);
      }
    } else if (rawBinary !== undefined && rawBinary.byteLength > 0) {
      encoded = bytesToImageUri(rawBinary, mime);
    } else if (meta.data.length > 0) {
      encoded = base64ToImageUri(meta.data, mime);
    }
    if (encoded === undefined) {
      throw new Error('Empty image response');
    }
    const entry: CachedImage = new CachedImage();
    entry.uri = encoded.uri;
    entry.mime = mime;
    entry.bytes = encoded.bytes;
    entry.objectUrl = encoded.objectUrl;
    entry.isPreview = preview;
    entry.at = Date.now();
    cache.set(cacheKey, entry);
    return entry;
  }).then((entry: CachedImage): CachedImage => {
    cleanup();
    return entry;
  }, (error: Error): CachedImage => {
    cleanup();
    throw error;
  });
  inFlightImages.set(flightKey, promise);
  return promise;
}

/** 同 `fetchChatImageEntry`，只回 URI 字符串（RN `fetchChatImage`）。 */
export async function fetchChatImage(call: RawCaller, callBinary: RawBinaryCaller | undefined,
  sessionId: string, attachmentId: string, preview: boolean): Promise<string> {
  const entry: CachedImage = await fetchChatImageEntry(call, callBinary, sessionId, attachmentId, preview);
  const uri: string | undefined = entry.uri;
  return uri !== undefined ? uri : '';
}

// ---------------------------------------------------------------- Markdown 内嵌图

/** `fetchMarkdownImage` 的请求参数（RN 的 params 内联对象）。 */
export class MarkdownImageRequest {
  sessionId: string = '';
  path: string = '';
  botId: string = '';
  preview: boolean = false;
  /** 条件请求：命中未变化的 rev 时 host 回 `unchanged: true`（空 = 非条件请求）。 */
  knownRev: string = '';
}

/** `runOnce` 的产物（RN 解构 `{ meta, rawBinary }` 的具名替身）。 */
class MarkdownFetchAnswer {
  meta: ChunkedImageMeta = new ChunkedImageMeta();
  rawBinary: Uint8Array | undefined = undefined;
}

/**
 * 取一张 Markdown 内嵌图（RN `fetchMarkdownImage`）：
 *   - `knownRev` 条件请求命中未变化 → 原地复用缓存条目（持引用的调用方看到的
 *     还是同一对象）；条件请求在途时条目被 LRU 逐出 → 不带 knownRev 重取一次。
 *   - `image/svg+xml` → 存原文不编码 URI（视图层决定怎么渲染）。
 *   - 已缓存原图且本次只是预览、rev 一致 → 直接复用，不重复占预算。
 *   - 其余走分块/二进制/base64 与会话附件图相同的拼装路径；全空 → undefined
 *     （RN null；调用方回退 alt 文本）。
 */
export function fetchMarkdownImage(call: RawCaller, callBinary: RawBinaryCaller | undefined,
  params: MarkdownImageRequest, cacheKey: string): Promise<CachedImage | undefined> {
  const flightKey: string = `${params.preview ? 'p' : 'o'}:${cacheKey}`;
  const existing: Promise<CachedImage | undefined> | undefined = inFlightMarkdown.get(flightKey);
  if (existing !== undefined) {
    return existing;
  }
  // knownRev 只随首块请求走（RN basePayload 不含 knownRev，runOnce 单独加）。
  const makeRequest = (offset: number, version: string, knownRev: string): Object => {
    const request: MarkdownImageFetchParams = new MarkdownImageFetchParams();
    request.sessionId = params.sessionId;
    request.path = params.path;
    request.chunkable = true;
    if (params.botId.length > 0) {
      request.botId = params.botId;
    }
    if (params.preview) {
      request.preview = true;
    }
    if (knownRev.length > 0) {
      request.knownRev = knownRev;
    }
    if (callBinary !== undefined) {
      request.binary = true;
    }
    if (offset >= 0) {
      request.offset = offset;
    }
    if (version.length > 0) {
      request.version = version;
    }
    return request;
  };
  const runOnce = async (knownRev: string): Promise<MarkdownFetchAnswer> => {
    const answer: MarkdownFetchAnswer = new MarkdownFetchAnswer();
    if (callBinary !== undefined) {
      const binaryAnswer: BinaryAnswer =
        await callBinary('markdown-image', makeRequest(-1, '', knownRev), undefined, undefined);
      answer.meta = parseChunkedImageMeta(binaryAnswer.value);
      answer.rawBinary = binaryAnswer.binary;
    } else {
      const raw: Object = await call('markdown-image', makeRequest(-1, '', knownRev));
      answer.meta = parseChunkedImageMeta(raw);
    }
    return answer;
  };
  const cleanup = (): void => {
    if (inFlightMarkdown.get(flightKey) === promise) {
      inFlightMarkdown.delete(flightKey);
    }
  };
  const promise: Promise<CachedImage | undefined> =
    runBounded(async (): Promise<CachedImage | undefined> => {
      let fetched: MarkdownFetchAnswer = await runOnce(params.knownRev);
      let meta: ChunkedImageMeta = fetched.meta;
      let rawBinary: Uint8Array | undefined = fetched.rawBinary;
      let cached: CachedImage | undefined = markdownImageCache.get(cacheKey);
      // 条件请求在途时条目被 LRU 逐出：不带 knownRev 重取一次，
      // 绝不能把 unchanged 回包当成一张坏图（RN 同款防陈旧逻辑）。
      if (meta.unchanged && cached === undefined && params.knownRev.length > 0) {
        fetched = await runOnce('');
        meta = fetched.meta;
        rawBinary = fetched.rawBinary;
        cached = markdownImageCache.get(cacheKey);
      }
      if (meta.unchanged && cached !== undefined) {
        // 原地改：持引用的调用方（保存/分享）看到的还是同一条目。
        if (meta.rev.length > 0) {
          cached.rev = meta.rev;
        }
        cached.at = Date.now();
        return cached;
      }
      const mime: string = meta.mime.length > 0 ? meta.mime : 'image/png';
      if (mime === 'image/svg+xml') {
        let svg: string | undefined = undefined;
        if (rawBinary !== undefined) {
          svg = utf8Decode(rawBinary);
        } else if (meta.bytes.length > 0) {
          svg = utf8Decode(decodeBase64Slice(meta.bytes));
        }
        if (svg === undefined) {
          return undefined;
        }
        const entry: CachedImage = new CachedImage();
        entry.svg = svg;
        entry.mime = mime;
        entry.rev = meta.rev.length > 0 ? meta.rev : undefined;
        entry.isPreview = false;
        entry.bytes = svg.length;
        entry.objectUrl = false;
        entry.at = Date.now();
        markdownImageCache.set(cacheKey, entry);
        return entry;
      }
      // 已缓存原图且本次只是预览请求、rev 一致 → 复用，不重复占预算。
      if (params.preview && cached !== undefined && cached.isPreview !== true
        && cached.uri !== undefined && (meta.rev.length === 0 || cached.rev === meta.rev)) {
        cached.at = Date.now();
        return cached;
      }
      let encoded: EncodedImage | undefined = undefined;
      if (meta.hasDone && !meta.done && meta.nextOffset >= 0) {
        const makeChunkRequest = (offset: number, version: string): Object => makeRequest(offset, version, '');
        const fullBytes: Uint8Array = await readRemainingImageChunks('markdown-image', 'bytes',
          makeChunkRequest, meta, rawBinary, call, callBinary);
        if (fullBytes.byteLength > 0) {
          encoded = bytesToImageUri(fullBytes, mime);
        }
      } else if (rawBinary !== undefined && rawBinary.byteLength > 0) {
        encoded = bytesToImageUri(rawBinary, mime);
      } else if (meta.bytes.length > 0) {
        encoded = base64ToImageUri(meta.bytes, mime);
      }
      if (encoded === undefined) {
        return undefined;
      }
      const entry: CachedImage = new CachedImage();
      entry.uri = encoded.uri;
      entry.mime = mime;
      entry.rev = meta.rev.length > 0 ? meta.rev : undefined;
      entry.isPreview = meta.preview;
      entry.bytes = encoded.bytes;
      entry.objectUrl = encoded.objectUrl;
      entry.at = Date.now();
      markdownImageCache.set(cacheKey, entry);
      return entry;
    }).then((entry: CachedImage | undefined): CachedImage | undefined => {
      cleanup();
      return entry;
    }, (error: Error): CachedImage | undefined => {
      cleanup();
      throw error;
    });
  inFlightMarkdown.set(flightKey, promise);
  return promise;
}

// ---------------------------------------------------------------- 清空

/** 三份缓存一起清（RN `clearAllImageCaches`；`TeamStore.start` 换电脑时调用，RN link.ts:247）。 */
export function clearAllImageCaches(): void {
  previewImageCache.clear();
  originalImageCache.clear();
  markdownImageCache.clear();
}
