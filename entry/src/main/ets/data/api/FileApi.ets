// C 组（文件/图片）：`file-download` / `file-text` / `image` / `markdown-image` 下载侧
// + `stage-upload-start/chunk/finish/abort` 流式分块上传 + `stage-image`/`stage-file`
// 旧主机回退 + `photo-bytes` 的 data URI 图片读取（RN `team/upload.ts` + `team/photo-bytes.ts`）。
//
// `file-download` 是分块协议（`ds-bot/src/shared/file-chunks.js`）：调用方循环
// `offset` → `nextOffset`，`version` 变了说明文件已换（要报错重下）。本层只搬一块。
//
// 上传（RN `team/upload.ts`）：
//   - 分块主机（`hello.capabilities` 含 `stage-upload-chunks`）：256 KiB 一片直接走
//     二进制 RPC 帧（零 base64）；≤256 KiB 走 1-RTT 快速路径（`final: true` 一次成）；
//     大文件流式 start → chunk… → finish，`bot/conflict` + `details.expectedOffset`
//     最多续传重试 3 次；取消时把 `signal` 一路透传到链路层，并 best-effort
//     `stage-upload-abort` 清掉 host 侧临时文件。
//   - 旧主机（无 `stage-upload-chunks`）：整段 base64 走 `stage-image`/`stage-file`
//     单发（≤2.8 MB，4 MiB 加密信封内）；取消时迟到的 staged id 也会被补删。
//   - RN 的 transfer-hold（上传期间推迟 RN 后台 60s 断链）不移植：鸿蒙侧
//     TeamStore 无后台断链逻辑。
//
// 图片读取（RN `team/photo-bytes.ts`）：手机只保留正文里 `data:` 内嵌图的字节；
// 链接图只显示不下载。base64 必须能解、非空且 ≤8 MB 才算「有图」。

import { util } from '@kit.ArkTS';
import { FileChunk, ImageBlob, Photo, StageUploadAck, TextFile } from '../Models';
import { asRecord, at, parseFileChunk, parseImageBlob, parseStageUploadAck, parseTextFile } from '../Parse';
import { ApiEnv, ApiError, callBinary, callRead } from './Rpc';
import { LinkAbortSignal } from '../../link/Abort';
import { acquireTransferHold } from '../TransferHold';

// ---------------------------------------------------------------- 常量与类型

/** 一片 256 KiB（RN `UPLOAD_CHUNK_BYTES`）。 */
export const UPLOAD_CHUNK_BYTES: number = 256 * 1024;
/** 旧主机单发 JSON+base64 的上限（4 MiB 加密信封内留余量）。 */
const LEGACY_SINGLE_MAX_BYTES: number = Math.floor(2.8 * 1024 * 1024);
/** `bot/conflict` + `expectedOffset` 的续传重试上限。 */
const MAX_CONFLICT_RETRIES: number = 3;
/** 客户端侧文件名清洗要跟 host 的 stage 清洗完全一致（回显行 = 乐观行，outbox 才能退休）。 */
const MAX_FILENAME_LENGTH: number = 255;

/** 附件种类（RN `PickedAttachment['kind']`）。 */
export const ATTACHMENT_KIND_IMAGE: string = 'image';
export const ATTACHMENT_KIND_FILE: string = 'file';

/**
 * 一份待上传的附件（RN `PickedAttachment`）。`readSlice` 按需读原始字节，
 * 由 T028 的选取层（`common/FilePick.ets`）绑定 —— 大文件不整段进内存。
 */
export class PickedAttachment {
  id: string = '';
  /** `ATTACHMENT_KIND_IMAGE` / `ATTACHMENT_KIND_FILE`。 */
  kind: string = '';
  name: string = '';
  mediaType: string = '';
  size: number = 0;
  /** 仅图片：本地缩略图（`data:` URI 或沙箱路径），给输入卡上方预览。 */
  previewUri: string = '';
  readSlice: (offset: number, length: number) => Promise<Uint8Array> =
    (_offset: number, _length: number): Promise<Uint8Array> => {
      return Promise.reject(new Error('readSlice not bound'));
    };
  cleanup?: () => void;
}

/** `uploadAttachment` 的控制项（RN `UploadOptions`；call/callBinary 由 `ApiEnv` 提供）。 */
export class UploadOptions {
  /** host 是否支持分块上传（`hello.capabilities` 含 `stage-upload-chunks`）。 */
  canChunkUpload: boolean = false;
  /** 取消信号：中止后续分片并触发 `stage-upload-abort` 清理。 */
  signal?: LinkAbortSignal;
  /** 进度回调 `(loaded, total)`。 */
  onProgress?: (loaded: number, total: number) => void;
  /** 拿到流式 uploadId 时回调（取消时用于 `stage-upload-abort`）。 */
  onUploadId?: (uploadId: string) => void;
}

/** 上传完成后的 staged 产物（RN `UploadedStage`）：`send` 的 `images`/`files` 引用它的 id。 */
export class UploadedStage {
  id: string = '';
  /** `ATTACHMENT_KIND_IMAGE` / `ATTACHMENT_KIND_FILE`。 */
  kind: string = '';
  size: number = 0;
}

/** 取消上传的错误（RN `abortError()`：name `AbortError` / message `Upload aborted`）。 */
export class UploadAbortError extends Error {
  /** 仅有实例字段的标记位（ArkTS 对无字段类按结构化类型报错）；也供调用方判定。 */
  readonly isUploadAbort: boolean = true;

  constructor() {
    super('Upload aborted');
    this.name = 'AbortError';
  }
}

// ---------------------------------------------------------------- 端点载荷

class StageUploadStartParams {
  kind: string = '';
  name: string = '';
  mediaType: string = '';
  size: number = 0;
  final: boolean = false;
  /** 仅 JSON 回退路径：分片 base64（二进制帧路径不带）。 */
  data?: string;
}

class StageUploadChunkParams {
  uploadId: string = '';
  offset: number = 0;
  final: boolean = false;
  /** 仅 JSON 回退路径。 */
  data?: string;
}

class StageUploadFinishParams {
  uploadId: string = '';
}

/** `stage-upload-abort` 的目标：二选一（uploadId = 传了一半；id = 迟到的整段 staged）。 */
export class StageUploadAbortParams {
  uploadId?: string;
  id?: string;
}

class LegacyStageImageParams {
  mediaType: string = '';
  name: string = '';
  data: string = '';
}

class LegacyStageFileParams {
  name: string = '';
  data: string = '';
}

// ---------------------------------------------------------------- 工具

const base64Helper: util.Base64Helper = new util.Base64Helper();

/** 原始字节 → base64（RN `bytesToBase64`；鸿蒙侧统一走 `util.Base64Helper`）。 */
export function bytesToBase64(bytes: Uint8Array): string {
  return base64Helper.encodeToStringSync(bytes);
}

/**
 * 客户端侧文件名清洗（RN `sanitizeAttachmentName`）：去路径、去控制字符、
 * 超 255 截断但保住扩展名；空/`.`/`..` 回退 `upload.bin`。
 */
export function sanitizeAttachmentName(raw: string): string {
  const parts: string[] = raw.split(/[\\/]/);
  const tail: string = parts.length > 0 ? parts[parts.length - 1] : '';
  const base: string = tail.replace(/[\x00-\x1f\x7f]/g, '').trim();
  const dot: number = base.lastIndexOf('.');
  const extension: string = dot > 0 && base.length - dot < MAX_FILENAME_LENGTH ? base.slice(dot) : '';
  if (base === '' || base === '.' || base === '..') {
    return 'upload.bin';
  }
  if (base.length <= MAX_FILENAME_LENGTH) {
    return base;
  }
  return base.slice(0, MAX_FILENAME_LENGTH - extension.length) + extension;
}

/** 人读的大小（RN `formatBytes`）：`1.2 MB` / `3 KB` / `512 B`；非法输入给空串。 */
export function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes < 0) {
    return '';
  }
  if (bytes < 1024) {
    return `${bytes} B`;
  }
  if (bytes < 1024 * 1024) {
    return `${Math.max(1, Math.round(bytes / 1024))} KB`;
  }
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

/** `signal` 先到就按取消结算（底层 RPC 继续跑完但结果丢弃）；已取消直接拒绝。 */
function raceAbort<T>(promise: Promise<T>, signal: LinkAbortSignal | undefined): Promise<T> {
  if (signal === undefined) {
    return promise;
  }
  if (signal.aborted) {
    void promise.catch((): void => {});
    return Promise.reject(new UploadAbortError());
  }
  return new Promise<T>((resolve, reject) => {
    const onAbort = (): void => {
      reject(new UploadAbortError());
    };
    signal.addEventListener(onAbort);
    promise.then((value: T): void => {
      signal.removeEventListener(onAbort);
      resolve(value);
    }, (error: Error): void => {
      signal.removeEventListener(onAbort);
      reject(error);
    });
  });
}

/** `bot/conflict` 的 `details.expectedOffset`；缺失返回 undefined。 */
function expectedOffsetOf(details: Object): number | undefined {
  const record: Record<string, Object> = asRecord(details);
  const value: Object | undefined = at(record, 'expectedOffset');
  if (typeof value === 'number') {
    return value as number;
  }
  return undefined;
}

// ---------------------------------------------------------------- 旧文件类参数（下载侧）

/**
 * `file-download` 的 target 字段在不同调用点不一样（附件 / markdown 文件 / 长文文件），
 * 因此全部可选，由调用方按场景填。`offset` / `version` 由分块循环维护。
 */
export class FileDownloadParams {
  sessionId?: string;
  attachmentId?: string;
  path?: string;
  botId?: string;
  /** `file-text` / 长文下载的 file 描述对象（`{attachmentId, parent?}`）。 */
  file?: Object;
  parent?: Object;
  /** 老 host 用 `seq` + `index` 定位单个 Session 内的附件（RN `fileTarget`）。 */
  seq?: number;
  index?: number;
  offset: number = 0;
  /**
   * 文件版本。电脑端那边是**字符串**（附件路径给 `attachmentId`、溢出文件给 sha256 hex，
   * `mobile.js:835` / `:880`）。
   *
   * **当前实现刻意不回传**：一致性由 `services/FileFetcher.ets` 的「version 逐块比对 +
   * size 恒等 + 总量相等」双保险自己扛。若将来要回传，**直接传字符串**，不要再转成 number
   * （电脑端 `body.version !== version` 会因此把下载判成 `unavailable`）。
   */
  version?: string;
}

class FileTextParams {
  file: Object = new Object();
}

/**
 * 传给 `file-text` / `file-download` 的 file 描述对象。
 * 就是 RN `team/file-preview.ts:35-40` 的 `fileTarget()` 产物：有 `attachmentId` 就只给
 * `{sessionId, attachmentId}`，否则退化到 `{sessionId, seq, index}`。
 */
export class ChatFileTarget {
  name: string = '';
  sessionId?: string;
  attachmentId?: string;
  seq?: number;
  index?: number;
}

class ImageParams {
  sessionId: string = '';
  attachmentId: string = '';
  preview?: boolean;
  parent?: Object;
}

class MarkdownImageParams {
  sessionId: string = '';
  path: string = '';
  botId?: string;
  knownRev?: string;
}

// ---------------------------------------------------------------- 图片字节（RN `team/photo-bytes.ts`）

/** 手机保留的图片上限（更大的只显示不留存）。 */
export const MAX_PHOTO_BYTES: number = 8 * 1024 * 1024;

/** 图片拿不到字节的原因（RN `PhotoUnavailable`）。 */
export const PHOTO_UNAVAILABLE_TOO_LARGE: string = 'too-large';
export const PHOTO_UNAVAILABLE_NOT_AN_IMAGE: string = 'not-an-image';
export const PHOTO_UNAVAILABLE_NO_BYTES: string = 'no-bytes';
export const PHOTO_UNAVAILABLE_EXTERNAL: string = 'external';

/** `photoFromDataUri` 的产物：`photo` 与 `unavailable` 二选一（`''` = 可用）。 */
export class PhotoRead {
  photo: Photo | undefined = undefined;
  /** `PHOTO_UNAVAILABLE_*` 之一；`''` 表示拿到了图。 */
  unavailable: string = '';
}

/** base64 字符集：只在结尾垫 0-2 个 `=`。 */
const BASE64_PATTERN: RegExp = /^[A-Za-z0-9+/]+={0,2}$/;
/** `data:image/…;base64,…`（MIME 只认 `image/`）。 */
const DATA_URI_PATTERN: RegExp = /^data:(image\/[a-z0-9.+-]+);base64,([\sA-Za-z0-9+/=]*)$/i;

/**
 * 正文里 `data:` 内嵌图的字节（RN `photoFromDataUri`）：base64 可解、非空、≤8 MB
 * 才算有图；其它情况按原因拒绝。无垫号的文本补齐；已带 `=` 的原样收（截断的
 * `QQ=` 不许补成 `QQ==`）。
 */
export function photoFromDataUri(uri: string): PhotoRead {
  const empty = new PhotoRead();
  empty.unavailable = PHOTO_UNAVAILABLE_NO_BYTES;
  const match: RegExpExecArray | null = DATA_URI_PATTERN.exec(uri);
  if (match === null) {
    const miss = new PhotoRead();
    miss.unavailable = /^data:image\//i.test(uri)
      ? PHOTO_UNAVAILABLE_NO_BYTES : PHOTO_UNAVAILABLE_NOT_AN_IMAGE;
    return miss;
  }
  const data: string = match[2].replace(/\s+/g, '');
  if (data === '') {
    return empty;
  }
  let padded: string = data;
  if (!data.includes('=')) {
    const pad: number = (4 - data.length % 4) % 4;
    for (let i: number = 0; i < pad; i += 1) {
      padded += '=';
    }
  }
  if (padded.length % 4 !== 0 || !BASE64_PATTERN.test(padded)) {
    return empty;
  }
  // 大小先从文本算出，超限的根本不解码。
  const size: number = Math.floor(padded.length / 4) * 3
    - (padded.endsWith('==') ? 2 : padded.endsWith('=') ? 1 : 0);
  if (size > MAX_PHOTO_BYTES) {
    const tooLarge = new PhotoRead();
    tooLarge.unavailable = PHOTO_UNAVAILABLE_TOO_LARGE;
    return tooLarge;
  }
  try {
    base64Helper.decodeSync(padded);
  } catch (error) {
    return empty;
  }
  if (size === 0) {
    return empty;
  }
  const ok = new PhotoRead();
  const photo = new Photo();
  photo.mime = match[1].toLowerCase();
  photo.data = padded;
  ok.photo = photo;
  return ok;
}

/** 字节还原成查看器显示的 URI：屏幕上看到的就是点开传出去的。 */
export function photoUri(photo: Photo): string {
  return `data:${photo.mime};base64,${photo.data}`;
}

// ---------------------------------------------------------------- FileApi

export class FileApi {
  private env: ApiEnv;

  constructor(env: ApiEnv) {
    this.env = env;
  }

  /** 下载一块。`chunk.hasNext === false` 视为“老 host 一次给整文件”。 */
  async downloadChunk(params: FileDownloadParams): Promise<FileChunk> {
    const raw = await callRead(this.env, 'file-download', params);
    return parseFileChunk(raw);
  }

  /** 小文件直读（`Chat.tsx:355` 的“读全文”）。 */
  async fileText(file: Object): Promise<TextFile> {
    const params = new FileTextParams();
    params.file = file;
    const raw = await callRead(this.env, 'file-text', params);
    return parseTextFile(raw);
  }

  /** 附件图：`preview=true` 取缩略图，否则取原图。远端链接禁止读 session 日志（`parent`）。 */
  async image(sessionId: string, attachmentId: string, preview: boolean): Promise<ImageBlob> {
    const params = new ImageParams();
    params.sessionId = sessionId;
    params.attachmentId = attachmentId;
    if (preview) {
      params.preview = true;
    }
    const raw = await callRead(this.env, 'image', params);
    return parseImageBlob(raw);
  }

  /** Markdown 内嵌图：带 `knownRev` 命中未变化的图时回 `unchanged: true`。 */
  async markdownImage(sessionId: string, path: string, botId: string, knownRev: string): Promise<ImageBlob> {
    const params = new MarkdownImageParams();
    params.sessionId = sessionId;
    params.path = path;
    if (botId.length > 0) {
      params.botId = botId;
    }
    if (knownRev.length > 0) {
      params.knownRev = knownRev;
    }
    const raw = await callRead(this.env, 'markdown-image', params);
    return parseImageBlob(raw);
  }

  // ---------------------------------------------------------------- 上传（RN `team/upload.ts`）

  /**
   * 流式上传一份附件（RN `uploadAttachment`）。分块主机走二进制 RPC 帧
   * （≤256 KiB 的 1-RTT 快速路径 + 大文件流式分块）；旧主机整段 base64 单发。
   * 失败时 best-effort `stage-upload-abort` 清掉 host 侧临时文件。
   */
  async uploadAttachment(item: PickedAttachment, options: UploadOptions): Promise<UploadedStage> {
    const signal: LinkAbortSignal | undefined = options.signal;
    if (signal !== undefined && signal.aborted) {
      throw new UploadAbortError();
    }
    // C-15：分块上传期间持有「传输保持」，退后台/断链时据此延后关链路（幂等释放）。
    const releaseHold: (() => void) | undefined = options.canChunkUpload ? acquireTransferHold() : undefined;
    let activeUploadId: string | undefined = undefined;
    try {
      if (!options.canChunkUpload) {
        return await this.uploadLegacy(item, options);
      }
      const total: number = item.size;
      const useBinary: boolean = this.env.callBinary !== undefined;

      // ≤256 KiB：1-RTT 快速路径，`final: true` 一次成。
      if (total <= UPLOAD_CHUNK_BYTES) {
        let slice: Uint8Array;
        if (total > 0) {
          slice = await item.readSlice(0, total);
        } else {
          slice = new Uint8Array(0);
        }
        if (signal !== undefined && signal.aborted) {
          throw new UploadAbortError();
        }
        this.reportProgress(options, Math.min(slice.byteLength, total), Math.max(1, total));
        const payload = new StageUploadStartParams();
        payload.kind = item.kind;
        payload.name = item.name;
        payload.mediaType = item.mediaType;
        payload.size = slice.byteLength;
        payload.final = true;
        if (!useBinary) {
          payload.data = bytesToBase64(slice);
        }
        const ack: StageUploadAck = await this.callStageStart(payload, slice, useBinary, signal);
        this.reportProgress(options, total, Math.max(1, total));
        return this.stageOf(ack, item.kind, total);
      }

      // 流式分块：第一片随 start 发出去，剩下的边读边发。
      const firstLen: number = Math.min(UPLOAD_CHUNK_BYTES, total);
      const firstSlice: Uint8Array = await item.readSlice(0, firstLen);
      if (signal !== undefined && signal.aborted) {
        throw new UploadAbortError();
      }
      const startPayload = new StageUploadStartParams();
      startPayload.kind = item.kind;
      startPayload.name = item.name;
      startPayload.mediaType = item.mediaType;
      startPayload.size = total;
      startPayload.final = false;
      if (!useBinary) {
        startPayload.data = bytesToBase64(firstSlice);
      }
      const started: StageUploadAck = await this.callStageStart(startPayload, firstSlice, useBinary, signal);

      activeUploadId = started.uploadId !== undefined ? started.uploadId : '';
      const onUploadId = options.onUploadId;
      if (onUploadId !== undefined) {
        onUploadId(activeUploadId);
      }
      let offset: number = started.offset;
      const chunkBytes: number = started.chunkBytes !== undefined && started.chunkBytes > 0
        ? Math.min(started.chunkBytes, UPLOAD_CHUNK_BYTES)
        : UPLOAD_CHUNK_BYTES;
      this.reportProgress(options, offset, total);

      let conflictRetries: number = 0;
      while (offset < total) {
        if (signal !== undefined && signal.aborted) {
          throw new UploadAbortError();
        }
        const end: number = Math.min(total, offset + chunkBytes);
        const isFinal: boolean = end >= total;
        const slice: Uint8Array = await item.readSlice(offset, end - offset);
        if (signal !== undefined && signal.aborted) {
          throw new UploadAbortError();
        }
        const chunkPayload = new StageUploadChunkParams();
        chunkPayload.uploadId = activeUploadId !== undefined ? activeUploadId : '';
        chunkPayload.offset = offset;
        chunkPayload.final = isFinal;
        if (!useBinary) {
          chunkPayload.data = bytesToBase64(slice);
        }
        try {
          let ack: StageUploadAck;
          if (useBinary) {
            const answer = await callBinary(this.env, 'stage-upload-chunk', chunkPayload, slice, signal);
            ack = parseStageUploadAck(answer.value);
          } else {
            const raw = await raceAbort<Object>(callRead(this.env, 'stage-upload-chunk', chunkPayload), signal);
            ack = parseStageUploadAck(raw);
          }
          conflictRetries = 0;
          offset = ack.offset;
          this.reportProgress(options, offset, total);
          if (ack.done && ack.id !== undefined) {
            activeUploadId = undefined;
            return this.stageOf(ack, item.kind, total);
          }
        } catch (failure) {
          // `bot/conflict` + `expectedOffset`：host 侧已有部分字节，从它说的偏移续传。
          if (failure instanceof ApiError && failure.code === 'bot/conflict'
            && failure.details !== undefined && conflictRetries < MAX_CONFLICT_RETRIES) {
            const expected: number | undefined = expectedOffsetOf(failure.details);
            if (expected !== undefined) {
              conflictRetries += 1;
              offset = expected;
              continue;
            }
          }
          throw failure as Error;
        }
      }

      if (signal !== undefined && signal.aborted) {
        throw new UploadAbortError();
      }
      const finishPayload = new StageUploadFinishParams();
      finishPayload.uploadId = activeUploadId !== undefined ? activeUploadId : '';
      const rawFinished: Object =
        await raceAbort<Object>(callRead(this.env, 'stage-upload-finish', finishPayload), signal);
      const finished: StageUploadAck = parseStageUploadAck(rawFinished);
      activeUploadId = undefined;
      this.reportProgress(options, total, total);
      return this.stageOf(finished, item.kind, total);
    } catch (error) {
      if (activeUploadId !== undefined) {
        const target = new StageUploadAbortParams();
        target.uploadId = activeUploadId;
        void this.abortStagedAttachment(target);
      }
      throw error as Error;
    } finally {
      if (releaseHold !== undefined) {
        releaseHold();
      }
    }
  }

  /**
   * 取消/清理 host 侧的暂存（RN `abortStagedAttachment`）：`uploadId`（传了一半）
   * 或 `id`（迟到的整段 staged）二选一；best-effort，host 空闲清扫也会兜底。
   */
  async abortStagedAttachment(target: StageUploadAbortParams): Promise<void> {
    const hasUploadId: boolean = target.uploadId !== undefined && target.uploadId.length > 0;
    const hasId: boolean = target.id !== undefined && target.id.length > 0;
    if (!hasUploadId && !hasId) {
      return;
    }
    try {
      await callRead(this.env, 'stage-upload-abort', target);
    } catch (error) {
      // best-effort；host 空闲清扫会收走被放弃的上传。
    }
  }

  /** `stage-upload-start` 的两条路：二进制帧（带 slice sidecar）/ JSON+base64。 */
  private async callStageStart(payload: StageUploadStartParams, slice: Uint8Array, useBinary: boolean,
    signal: LinkAbortSignal | undefined): Promise<StageUploadAck> {
    if (useBinary) {
      const answer = await callBinary(this.env, 'stage-upload-start', payload, slice, signal);
      return parseStageUploadAck(answer.value);
    }
    const raw = await raceAbort<Object>(callRead(this.env, 'stage-upload-start', payload), signal);
    return parseStageUploadAck(raw);
  }

  /** 旧主机整段单发（RN `uploadLegacy`）：≤2.8 MB，base64 一次给完。 */
  private async uploadLegacy(item: PickedAttachment, options: UploadOptions): Promise<UploadedStage> {
    const signal: LinkAbortSignal | undefined = options.signal;
    if (item.size > LEGACY_SINGLE_MAX_BYTES) {
      throw new ApiError('bot/refused', 'Update DS Bot on the computer to send files larger than 2.8 MB');
    }
    let bytes: Uint8Array;
    if (item.size > 0) {
      bytes = await item.readSlice(0, item.size);
    } else {
      bytes = new Uint8Array(0);
    }
    if (signal !== undefined && signal.aborted) {
      throw new UploadAbortError();
    }
    this.reportProgress(options, Math.floor(item.size * 0.5), Math.max(1, item.size));
    const data: string = bytesToBase64(bytes);
    let rpcPromise: Promise<Object>;
    if (item.kind === ATTACHMENT_KIND_IMAGE) {
      const params = new LegacyStageImageParams();
      params.mediaType = item.mediaType;
      params.name = item.name;
      params.data = data;
      rpcPromise = callRead(this.env, 'stage-image', params);
    } else {
      const params = new LegacyStageFileParams();
      params.name = item.name;
      params.data = data;
      rpcPromise = callRead(this.env, 'stage-file', params);
    }
    // 单发 RPC 在途时被取消：迟到的 staged id 也要补删，别给 host 留垃圾。
    void rpcPromise.then((late: Object): void => {
      if (signal !== undefined && signal.aborted) {
        const ack: StageUploadAck = parseStageUploadAck(late);
        if (ack.id !== undefined) {
          const target = new StageUploadAbortParams();
          target.id = ack.id;
          void this.abortStagedAttachment(target);
        }
      }
    }, (_error: Error): void => {});
    const raw: Object = await raceAbort<Object>(rpcPromise, signal);
    this.reportProgress(options, item.size, Math.max(1, item.size));
    const stage = new UploadedStage();
    const ack: StageUploadAck = parseStageUploadAck(raw);
    stage.id = ack.id !== undefined ? ack.id : '';
    stage.kind = item.kind;
    stage.size = item.size;
    return stage;
  }

  private reportProgress(options: UploadOptions, loaded: number, total: number): void {
    const onProgress = options.onProgress;
    if (onProgress !== undefined) {
      onProgress(loaded, total);
    }
  }

  /** 回包 → `UploadedStage`；`size` 没给就用本地总量兜底（RN `res.size ?? total`）。 */
  private stageOf(ack: StageUploadAck, kind: string, total: number): UploadedStage {
    const stage = new UploadedStage();
    stage.id = ack.id !== undefined ? ack.id : '';
    stage.kind = kind;
    stage.size = ack.size !== undefined ? ack.size : total;
    return stage;
  }
}
