// 附件选取（RN `mobile/src/team/attachment-picker.ts` + `screens/chat/documents.ts` +
// `team/document-staging.ts`）。
//
// 新管线（RN 对齐，T027 的 `FileApi.uploadAttachment` 消费）：
//   · `pickImages` —— PhotoViewPicker 多选照片，逐张（并发 1，防 OOM）压到最长边
//     2048 的 JPEG（质量 82）落缓存沙箱；`PickedAttachment.readSlice` 按需分片读盘
//     （O(1) 内存，大图不整段进堆，RN `base64: false` 同款取舍）。
//   · `pickFiles` —— DocumentViewPicker 多选文档，原字节按需分片读。
//   · `checkDocumentCount` —— host 一次只暂存 20 个文档，超量整批拒绝
//     （RN `documents.ts` 的 `MAX_DOCUMENTS`；图片不占这个额度）。
//   · `probeDocumentStaging` —— 老 host 不报 capabilities，用缺文件名的 `stage-file`
//     探测是否真的支持文档暂存（RN `team/document-staging.ts`；只探支持，不落文件）。
//
// 与 RN 的差异（平台）：
//   · RN 的 expo-document-picker `copyToCacheDirectory: true` 把文档拷进应用缓存，
//     所以 `cleanup` 删的是缓存副本；鸿蒙 `DocumentViewPicker` 给的是文档管理器的
//     内容 URI（不拷贝），`cleanup` 必须是 no-op —— 否则会去删用户的原文件。
//   · `PhotoViewPicker` 不回文件名，图片统一叫 `photo.jpg`（RN 无名资产同样回退
//     `photo`）。
//   · web 变体（`prepareWebFiles`/剪贴板/拖放）与 `documents.ts` 的 3 MB 单发限制
//     不移植：那是 web 无分块上传时的回退路径，鸿蒙与 RN 原生同走分块管线。
//
// 草稿附件模型（RN `composer.tsx` 的 `DraftAttachment` / `DraftAttachmentHandle`）
// 定义在本文件（RN 在 composer.tsx）：Outbox（data 层）与 Composer（view 层）共用，
// 放这里避免 data → view 的反向依赖。T032 起发送链全程使用它：Composer 即选即
// 预暂存（stagedId/promise 落在 handle 上），ChatPage.deliver 复用或续传。

import { fileIo as fs } from '@kit.CoreFileKit';
import { picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ATTACHMENT_KIND_FILE, ATTACHMENT_KIND_IMAGE, PickedAttachment, UploadedStage, sanitizeAttachmentName } from '../data/api/FileApi';
import { asApiError } from '../data/api/Rpc';
import { LinkAbortSignal } from '../link/Abort';

const DOMAIN: number = 0x4453;
const TAG: string = 'FilePick';

/** 图片最长边（RN `attachment-picker.ts` 的 `LONG_SIDE`；web 侧 composer 同值）。 */
const LONG_SIDE: number = 2048;
/** JPEG 质量（RN `manipulateAsync` 的 `compress: 0.82`）。 */
const JPEG_QUALITY: number = 82;

/** host 一次只暂存 20 个文档（RN `documents.ts` 的 `MAX_DOCUMENTS`）。 */
export const MAX_DOCUMENTS: number = 20;

/** 文档选取一次最多给系统选择器的数量（RN `multiple: true` 无上限，系统侧给 50）。 */
const PICK_LIMIT: number = 50;

/** 扩展名 → MIME。够用即可：认不出的当 `application/octet-stream`，`stage-file` 不看类型。 */
function mimeOf(name: string): string {
  const dot = name.lastIndexOf('.');
  const ext = dot >= 0 ? name.substring(dot + 1).toLowerCase() : '';
  if (ext === 'jpg' || ext === 'jpeg') {
    return 'image/jpeg';
  }
  if (ext === 'png') {
    return 'image/png';
  }
  if (ext === 'webp') {
    return 'image/webp';
  }
  if (ext === 'gif') {
    return 'image/gif';
  }
  if (ext === 'pdf') {
    return 'application/pdf';
  }
  if (ext === 'txt') {
    return 'text/plain';
  }
  if (ext === 'md') {
    return 'text/markdown';
  }
  if (ext === 'docx') {
    return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
  }
  if (ext === 'doc') {
    return 'application/msword';
  }
  if (ext === 'xlsx') {
    return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  }
  if (ext === 'pptx') {
    return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
  }
  if (ext === 'zip') {
    return 'application/zip';
  }
  if (ext === 'json') {
    return 'application/json';
  }
  return 'application/octet-stream';
}

/** 从 `file://docs/…/a.pdf` 里取末段做名字（picker 不给单独的 name 字段）。 */
function nameOf(uri: string): string {
  const cut = Math.max(uri.lastIndexOf('/'), uri.lastIndexOf('%2F'));
  const tail = cut >= 0 ? uri.substring(cut + 1) : uri;
  let decoded = tail;
  try {
    decoded = decodeURIComponent(tail);
  } catch (error) {
    decoded = tail;
  }
  return decoded.length > 0 ? decoded : 'file';
}

let nextLocalSeq: number = 1;

/** RN `makeId`：`att-<时间戳>-<序号>`。 */
function makeAttachmentId(): string {
  nextLocalSeq += 1;
  return `att-${Date.now()}-${nextLocalSeq}`;
}

// ---------------------------------------------------------------- 草稿附件（RN composer.tsx:16-33）

/**
 * 一次预暂存的控制块（RN `DraftAttachmentHandle`）：deliver / 重试 / 移除 / 卸载
 * 清理都从它取最新的在途状态。可变对象，不进渲染状态（渲染字段在
 * `DraftAttachment` 上，变化靠克隆条目）。
 */
export class DraftAttachmentHandle {
  uploadId: string | undefined = undefined;
  stagedId: string | undefined = undefined;
  abort: LinkAbortSignal | undefined = undefined;
  promise: Promise<UploadedStage> | undefined = undefined;
}

/** 草稿状态（RN 的 `'queued' | 'uploading' | 'ready' | 'error'`）。 */
export const DRAFT_STATUS_QUEUED: string = 'queued';
export const DRAFT_STATUS_UPLOADING: string = 'uploading';
export const DRAFT_STATUS_ERROR: string = 'error';

/**
 * 输入卡里的一份附件草稿（RN `DraftAttachment`）：`item` 是 T028 选出的
 * `PickedAttachment`，预暂存的产物（stagedId）与在途句柄挂在条目与 handle 两处
 * （RN 同款双写：条目上的字段供重试/丢弃清理兜底，handle 上的供在途复用）。
 */
export class DraftAttachment {
  item: PickedAttachment = new PickedAttachment();
  status: string = DRAFT_STATUS_QUEUED;
  progress: number = 0;
  stagedId: string | undefined = undefined;
  uploadId: string | undefined = undefined;
  error: string | undefined = undefined;
  promise: Promise<UploadedStage> | undefined = undefined;
  abort: LinkAbortSignal | undefined = undefined;
  handle: DraftAttachmentHandle = new DraftAttachmentHandle();
}

// ---------------------------------------------------------------- 新管线（RN 对齐）

/**
 * O(1) 内存分片读（RN `readNativeSlice`）：每次调用开一次文件、从 `offset` 读
 * `length` 字节；读到文件尾就给短的。上传循环靠它流式喂 256 KiB 分片。
 */
async function readLocalSlice(uri: string, offset: number, length: number): Promise<Uint8Array> {
  if (length <= 0) {
    return new Uint8Array(0);
  }
  const file: fs.File = fs.openSync(uri, fs.OpenMode.READ_ONLY);
  try {
    const buffer: ArrayBuffer = new ArrayBuffer(length);
    const read: number = fs.readSync(file.fd, buffer, { offset: offset });
    if (read <= 0) {
      return new Uint8Array(0);
    }
    return new Uint8Array(buffer, 0, read);
  } finally {
    try {
      fs.closeSync(file);
    } catch (error) {
      // 关不掉不影响已读到的字节。
    }
  }
}

/** RN `safeDeleteUri`：删缓存沙箱里的临时文件；不存在/删不掉都静默。 */
function safeDeleteUri(uri: string): void {
  try {
    fs.unlinkSync(uri);
  } catch (error) {
    // ignore
  }
}

/** RN `fileSizeOf`：文件不存在或读不了 stat 给 0。 */
function fileSizeOf(uri: string): number {
  try {
    const size: number = fs.statSync(uri).size;
    return Number.isFinite(size) && size >= 0 ? size : 0;
  } catch (error) {
    return 0;
  }
}

/** 图片 → 最长边 2048 的 JPEG 字节。失败返回 undefined（RN `prepareNativePhoto` 的压缩步骤）。 */
async function produceJpegBytes(uri: string): Promise<Uint8Array | undefined> {
  let file: fs.File | undefined = undefined;
  let source: image.ImageSource | undefined = undefined;
  let pixel: image.PixelMap | undefined = undefined;
  try {
    file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
    source = image.createImageSource(file.fd);
    const info = await source.getImageInfo();
    const width = info.size.width;
    const height = info.size.height;
    if (width <= 0 || height <= 0) {
      return undefined;
    }
    const longest = Math.max(width, height);
    const scale = longest > LONG_SIDE ? LONG_SIDE / longest : 1;
    const options: image.DecodingOptions = {
      desiredSize: {
        width: Math.max(1, Math.round(width * scale)),
        height: Math.max(1, Math.round(height * scale))
      }
    };
    pixel = await source.createPixelMap(options);
    const packer = image.createImagePacker();
    const packed = await packer.packToData(pixel, { format: 'image/jpeg', quality: JPEG_QUALITY });
    return new Uint8Array(packed);
  } catch (error) {
    hilog.warn(DOMAIN, TAG, 'produceJpegBytes failed: %{public}s', (error as Error).message);
    return undefined;
  } finally {
    if (pixel !== undefined) {
      pixel.release();
    }
    if (source !== undefined) {
      source.release();
    }
    if (file !== undefined) {
      try {
        fs.closeSync(file);
      } catch (error) {
        // 同上。
      }
    }
  }
}

/**
 * RN `checkDocumentCount`（`screens/chat/documents.ts:10`）：host 一次只暂存 20 个
 * staged 文档，超量整批拒绝（提示由调用方翻译展示）。
 */
export function checkDocumentCount(count: number): void {
  if (count > MAX_DOCUMENTS) {
    // RN mobile 的 zh 词条（`ui/i18n.ts:50`）；本工程无 i18n 模块，文案内联（04 台账 D-026）。
    throw new Error('每条消息最多可发送 20 个文件');
  }
}

/**
 * RN `prepareNativePhoto`：一张照片 → 缩放压制的 JPEG 落缓存沙箱 → `PickedAttachment`。
 * 压出来 0 字节（解码失败等）返回 undefined，调用方跳过这张。
 */
async function prepareNativePhoto(context: common.Context, uri: string): Promise<PickedAttachment | undefined> {
  const bytes: Uint8Array | undefined = await produceJpegBytes(uri);
  if (bytes === undefined || bytes.byteLength === 0) {
    return undefined;
  }
  const name: string = `photo-${nextLocalSeq}.jpg`;
  const path: string = `${context.cacheDir}/${makeAttachmentId()}.jpg`;
  let file: fs.File | undefined = undefined;
  try {
    file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
    fs.writeSync(file.fd, bytes.buffer);
  } catch (error) {
    hilog.warn(DOMAIN, TAG, 'write staged jpeg failed: %{public}s', (error as Error).message);
    safeDeleteUri(path);
    return undefined;
  } finally {
    if (file !== undefined) {
      try {
        fs.closeSync(file);
      } catch (error) {
        // ignore
      }
    }
  }
  const size: number = fileSizeOf(path);
  if (size === 0) {
    safeDeleteUri(path);
    return undefined;
  }
  const item = new PickedAttachment();
  item.id = makeAttachmentId();
  item.kind = ATTACHMENT_KIND_IMAGE;
  item.name = name;
  item.mediaType = 'image/jpeg';
  item.size = size;
  item.previewUri = `file://${path}`;
  item.readSlice = (offset: number, length: number): Promise<Uint8Array> => readLocalSlice(path, offset, length);
  item.cleanup = (): void => {
    safeDeleteUri(path);
  };
  return item;
}

/**
 * RN `pickImages`：相册多选 → 逐张（并发 1，防手机 OOM）压 JPEG 落沙箱。
 * 取消选择/单张压不出来 → 数组里没有它（不抛错，不打断用户）。
 */
export async function pickImages(context: common.Context): Promise<PickedAttachment[]> {
  const options = new picker.PhotoSelectOptions();
  options.MIMEType = picker.PhotoViewMIMETypes.IMAGE_TYPE;
  options.maxSelectNumber = PICK_LIMIT;
  const viewPicker = new picker.PhotoViewPicker();
  let uris: string[] = [];
  try {
    const result = await viewPicker.select(options);
    uris = result.photoUris;
  } catch (error) {
    hilog.warn(DOMAIN, TAG, 'photo picker failed: %{public}s', (error as Error).message);
    return [];
  }
  const ready: PickedAttachment[] = [];
  for (let i = 0; i < uris.length; i += 1) {
    const prepared = await prepareNativePhoto(context, uris[i]);
    if (prepared !== undefined) {
      ready.push(prepared);
    }
  }
  return ready;
}

/**
 * RN `pickFiles`：系统文件管理器多选文档 → `PickedAttachment`（原字节按需分片读）。
 * 鸿蒙侧 `cleanup` 是 no-op（见文件头差异说明）。
 */
export async function pickFiles(context: common.Context): Promise<PickedAttachment[]> {
  const options = new picker.DocumentSelectOptions();
  options.maxSelectNumber = PICK_LIMIT;
  const viewPicker = new picker.DocumentViewPicker(context);
  let uris: string[] = [];
  try {
    uris = await viewPicker.select(options);
  } catch (error) {
    hilog.warn(DOMAIN, TAG, 'document picker failed: %{public}s', (error as Error).message);
    return [];
  }
  const out: PickedAttachment[] = [];
  for (let i = 0; i < uris.length; i += 1) {
    const uri = uris[i];
    const name: string = nameOf(uri);
    const item = new PickedAttachment();
    item.id = makeAttachmentId();
    item.kind = ATTACHMENT_KIND_FILE;
    item.name = sanitizeAttachmentName(name.length > 0 ? name : 'file');
    item.mediaType = mimeOf(item.name);
    item.size = fileSizeOf(uri);
    item.readSlice = (offset: number, length: number): Promise<Uint8Array> => readLocalSlice(uri, offset, length);
    out.push(item);
  }
  return out;
}

/**
 * RN `probeDocumentStaging`（`team/document-staging.ts`）：老 host 在校验载荷**之前**
 * 就查上传支持，所以缺文件名的 `stage-file` 能在不落文件的前提下探出支持与否——
 * `bot/invalid` = 支持（新 host 校验载荷报缺参）；不报错 = 不支持。
 * （RN `link.ts:444-451` 只在 capabilities 缺 `stage-file` 时探，探到就补能力位。）
 */
export async function probeDocumentStaging(
  call: (endpoint: string, payload: Object) => Promise<Object>): Promise<boolean> {
  try {
    await call('stage-file', new Object());
    return false;
  } catch (failure) {
    const err = asApiError(failure as Object);
    return err.code === 'bot/invalid';
  }
}

// ---------------------------------------------------------------- 文件头注的差异说明（承接）

// 兼容层（`AttachDraft` + `pickAttachments`）已随 T032 删除：发送链全程走
// `PickedAttachment` + `DraftAttachment` 预暂存管线（Composer 即选即传，
// ChatPage.deliver 复用 stagedId 续发）。D-026 的「能发任意文件」诉求由
// pickFiles（系统文件管理器）入口保留。

