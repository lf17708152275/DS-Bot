// 选附件：走**系统文件管理器**（`DocumentViewPicker`），不再只拉图库。
//
// 为什么改：RN 侧 `composer.tsx:62` 用的是 `expo-image-picker` 的相册多选，
// 手机上只能发照片。用户要求能发任意文件（pdf/docx/zip…），所以鸿蒙侧改用文件选择器：
//   · 选到图片（jpeg/png/webp/gif）→ 压到 2048 的 JPEG → `stage-image`（与 RN 同一条链路）
//   · 其余 → 原字节 → `stage-file`（`channel.js:1481` 的端点，上限 16 MB）
//
// `stage-file` 之后 `send` 的 `files[]` 引用这些 staged id —— 这点和图片完全对称。

import { fileIo as fs } from '@kit.CoreFileKit';
import { picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x4453;
const TAG: string = 'FilePick';

/** 图片最长边（RN `composer.tsx:20` 的 `LONG_SIDE`）。 */
const MAX_IMAGE_SIDE: number = 2048;
/** JPEG 质量（RN 的 `compress: 0.82`）。 */
const JPEG_QUALITY: number = 82;
/** 分块读取的块大小。 */
const READ_CHUNK: number = 1024 * 1024;

/** `stage-file` 的上限（电脑端 `channel.js:21` 的 `STAGED_FILE_MAX`）。 */
export const MAX_FILE_BYTES: number = 16 * 1024 * 1024;

/** `stage-image` 认的四种类型（电脑端 `channel.js:18` 的 `STAGED_TYPES`）。 */
const STAGED_IMAGE_MIMES: string[] = ['image/jpeg', 'image/png', 'image/webp', 'image/gif'];

/** 一份待发送的附件。图片走 `stage-image`（`base64` + `uri`），其余走 `stage-file`（`base64`）。 */
export class AttachDraft {
  name: string = '';
  mime: string = 'application/octet-stream';
  /** 发送用：图片是压过后的 JPEG，其余是原文件字节。 */
  base64: string = '';
  /** 仅图片：`data:image/jpeg;base64,…`，给输入卡上方的缩略图。 */
  uri: string = '';
  isImage: boolean = false;
  /** 原文件字节数（列表上显示）。 */
  bytes: number = 0;
}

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

/** 把整份文件读进内存。超过上限或不认识就返回 `undefined`。 */
function readAll(uri: string, cap: number): Uint8Array | undefined {
  let file: fs.File | undefined = undefined;
  try {
    file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
    const size = fs.statSync(file.fd).size;
    if (size <= 0 || size > cap) {
      return undefined;
    }
    const out = new Uint8Array(size);
    let offset = 0;
    while (offset < size) {
      const chunk = new ArrayBuffer(Math.min(size - offset, READ_CHUNK));
      const read = fs.readSync(file.fd, chunk, { offset: offset });
      if (read <= 0) {
        break;
      }
      out.set(new Uint8Array(chunk, 0, read), offset);
      offset += read;
    }
    if (offset !== size) {
      return undefined;
    }
    return out;
  } catch (error) {
    hilog.warn(DOMAIN, TAG, 'readAll failed: %{public}s', (error as Error).message);
    return undefined;
  } finally {
    if (file !== undefined) {
      try {
        fs.closeSync(file);
      } catch (error) {
        // 关不掉不影响已读到的字节。
      }
    }
  }
}

/** 图片 → 最长边 2048 的 JPEG，返回 base64。失败返回空串。 */
async function jpegOf(uri: string): Promise<string> {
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
      return '';
    }
    const longest = Math.max(width, height);
    const scale = longest > MAX_IMAGE_SIDE ? MAX_IMAGE_SIDE / longest : 1;
    const options: image.DecodingOptions = {
      desiredSize: {
        width: Math.max(1, Math.round(width * scale)),
        height: Math.max(1, Math.round(height * scale))
      }
    };
    pixel = await source.createPixelMap(options);
    const packer = image.createImagePacker();
    const packed = await packer.packToData(pixel, { format: 'image/jpeg', quality: JPEG_QUALITY });
    return new util.Base64Helper().encodeToStringSync(new Uint8Array(packed));
  } catch (error) {
    hilog.warn(DOMAIN, TAG, 'jpegOf failed: %{public}s', (error as Error).message);
    return '';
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
 * 拉起系统文件管理器多选，返回可直接发送的附件草稿。
 * 取消选择 / 单个文件读不出来 → 返回的数组里没有它（不抛错，避免打断用户）。
 */
export async function pickAttachments(context: common.Context, max: number): Promise<AttachDraft[]> {
  const options = new picker.DocumentSelectOptions();
  options.maxSelectNumber = max > 0 ? max : 9;
  const viewPicker = new picker.DocumentViewPicker(context);
  let uris: string[] = [];
  try {
    uris = await viewPicker.select(options);
  } catch (error) {
    hilog.warn(DOMAIN, TAG, 'document picker failed: %{public}s', (error as Error).message);
    return [];
  }
  const drafts: AttachDraft[] = [];
  for (let i = 0; i < uris.length; i += 1) {
    const uri = uris[i];
    const name = nameOf(uri);
    const mime = mimeOf(name);
    const isImage = STAGED_IMAGE_MIMES.indexOf(mime) >= 0;
    const bytes = readAll(uri, MAX_FILE_BYTES);
    if (bytes === undefined) {
      hilog.warn(DOMAIN, TAG, 'skipped %{public}s (unreadable or over cap)', name);
      continue;
    }
    const draft = new AttachDraft();
    draft.name = isImage ? (name.length > 0 ? name : 'image') : name;
    draft.mime = mime;
    draft.bytes = bytes.length;
    draft.isImage = isImage;
    if (isImage) {
      const jpeg = await jpegOf(uri);
      if (jpeg.length === 0) {
        continue;
      }
      // 统一按 JPEG 发（`stage-image` 只认四种类型，压缩后一律 jpeg）。
      draft.base64 = jpeg;
      draft.mime = 'image/jpeg';
      draft.uri = 'data:image/jpeg;base64,' + jpeg;
      const dot = draft.name.lastIndexOf('.');
      if (dot > 0) {
        draft.name = draft.name.substring(0, dot) + '.jpg';
      }
    } else {
      draft.base64 = new util.Base64Helper().encodeToStringSync(bytes);
    }
    drafts.push(draft);
  }
  return drafts;
}
