// 图片的「保存到相册 / 分享」服务（RN `mobile/src/team/save-image.ts` +
// `save-image-core.ts` v0.4.12 的移植；`Photo` 模型在 `data/Models.ets`）。
//
// RN 的平台路径：Android 10+ 走 MediaStore（免存储权限），老 Android 没有
// 「存相册」只有分享。鸿蒙对应：`photoAccessHelper` 的
// `MediaAssetChangeRequest.createImageAssetRequest` + `SaveButton` 安全组件 ——
// 免权限弹窗，授权来自用户点击安全组件（UI 由 T031 在查看器里接，本层只提供
// 必须在授权窗口内跑完的保存调用）。
//
// 分享：字节先落 `cacheDir/shared-photos/{时间戳}-{随机}/` 临时文件（分享面板
// 只吃文件），30 分钟 TTL 清扫（RN `pruneSharedPhotos`），成功不删（面板还在
// 读）、失败删半成品。系统分享面板复用 `FileFetcher.share` 同款
// `systemShare.ShareController`。
//
// 文案：zh 词典内联（RN `mobile/src/ui/i18n.ts:144-155`；本工程无 i18n 模块，
// 页面文案均为硬编码 zh 的既有惯例）。

import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { systemShare } from '@kit.ShareKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { Photo } from '../data/Models';
import { at } from '../data/Parse';

// ---------------------------------------------------------------- 常量

/** MIME → 扩展名目录（RN `EXTENSIONS`）：决定画廊/分享面板认不认这个格式。 */
const EXTENSIONS: Record<string, Object> = {
  'image/png': 'png',
  'image/jpeg': 'jpg',
  'image/jpg': 'jpg',
  'image/webp': 'webp',
  'image/gif': 'gif',
  'image/heic': 'heic',
  'image/heif': 'heif',
  'image/bmp': 'bmp',
  'image/avif': 'avif'
};

/** 分享/存相册临时文件所在的 cache 子目录（RN `SHARE_CACHE_DIR`）。 */
const SHARE_CACHE_DIR: string = 'shared-photos';
/** 临时文件保留时长（RN `SHARE_CACHE_TTL_MS`，30 分钟）。 */
const SHARE_CACHE_TTL_MS: number = 30 * 60 * 1000;

/** 分享面板认的 UTD（`@ohos.data.uniformTypeDescriptor` 的图片类）。 */
const UTD_IMAGE: string = 'general.image';

const base64Helper: util.Base64Helper = new util.Base64Helper();

// ---------------------------------------------------------------- 错误与文案

/** 带 `code` 的失败（RN `failPhoto`：`Error & { code }`）。 */
export class PhotoError extends Error {
  code: string = '';

  constructor(code: string, message: string) {
    super(message);
    this.code = code;
  }
}

/** 画廊/分享被告知的标准 MIME 拼写（RN `galleryMime`：`image/jpg` 归一为 `image/jpeg`）。 */
export function galleryMime(mime: string): string {
  const lower: string = mime.toLowerCase();
  return lower === 'image/jpg' ? 'image/jpeg' : lower;
}

/**
 * 这张图为什么完全没法转交（RN `photoUnavailable`）：画廊不收的格式（如 SVG）
 * 照常显示，但永不保存/分享。可转交返回 `''`（哨兵代 RN 的 undefined）。
 */
export function photoUnavailable(photo: Photo): string {
  return extensionOf(galleryMime(photo.mime)).length === 0
    ? '这种图片格式不能保存或分享' // RN: 'This image format cannot be saved or shared'
    : '';
}

/**
 * 画廊/分享面板里显示的文件名（RN `galleryName`）：名字跟着字节走 —— 去路径
 * 分隔符与控制字符、剥原扩展名与前导点、空白裁掉，空了回退 `DS Bot`，再按
 * MIME 补标准扩展名（扩展名决定哪些应用能接手）。
 * 不支持的格式抛 `PhotoError('unsupported-format')`。
 */
export function galleryName(photo: Photo): string {
  const extension: string = extensionOf(photo.mime.toLowerCase());
  if (extension.length === 0) {
    throw new PhotoError('unsupported-format', '这种图片格式不能保存到相册'); // RN: 'This image format cannot be saved to the gallery'
  }
  const rawName: string = photo.name !== undefined ? photo.name : '';
  const raw: string = rawName.replace(/[\\/:\x00-\x1f]/g, '_').trim();
  const base: string = raw.replace(/\.[A-Za-z0-9]{1,5}$/, '').replace(/^[.\s]+/, '').trim();
  return (base.length === 0 ? 'DS Bot' : base) + '.' + extension;
}

/** 保存失败时给用户看的话（RN `saveFailure`：按 `code` 分流）。 */
export function saveFailure(error: Object): string {
  if (error instanceof PhotoError) {
    if (error.code === 'unsupported-format') {
      return '这种图片格式不能保存到相册'; // RN: 'This image format cannot be saved to the gallery'
    }
    if (error.code === 'unsupported') {
      return '这台手机还不能保存到相册'; // RN: 'Saving to the gallery is not available on this phone'
    }
  }
  return '保存到相册失败'; // RN: 'Could not save this photo to the gallery'
}

/**
 * base64 → 原始字节（RN `decodePhotoBytes`）：空白裁掉，空数据/解码为空抛
 * `PhotoError('empty-photo')`；非法 base64 让 `decodeSync` 自己抛。
 */
export function decodePhotoBytes(data: string): Uint8Array {
  const trimmed: string = data.trim();
  if (trimmed.length === 0) {
    throw new PhotoError('empty-photo', '分享这张图片失败'); // RN: 'Could not share this photo'
  }
  const bytes: Uint8Array = base64Helper.decodeSync(trimmed);
  if (bytes.byteLength === 0) {
    throw new PhotoError('empty-photo', '分享这张图片失败');
  }
  return bytes;
}

// ---------------------------------------------------------------- 保存到相册

/**
 * 这台手机有没有「存相册」路径（RN `canSaveToGallery`：Android 10+ 的
 * MediaStore）。鸿蒙：`photoAccessHelper` 是手机能力，有 —— 真正的授权来自
 * T031 的 `SaveButton` 安全组件点击。
 */
export function canSaveToGallery(): boolean {
  return canIUse('SystemCapability.FileManagement.PhotoAccessHelper');
}

/**
 * 存进系统相册（RN `saveImageToGallery` → MediaStore；鸿蒙 → 安全组件路径的
 * `MediaAssetChangeRequest.createImageAssetRequest` + `applyChanges`，免权限）。
 * 必须在 `SaveButton` 的授权窗口内跑完 —— 由 T031 的查看器在 onClick 里调。
 * 临时文件用完即删（TTL 清扫兜底）。
 */
export async function saveImageToGallery(context: common.UIAbilityContext, photo: Photo): Promise<void> {
  if (!canSaveToGallery()) {
    throw new PhotoError('unsupported', '这台手机还不能保存到相册');
  }
  const name: string = galleryName(photo);
  const bytes: Uint8Array = decodePhotoBytes(photo.data);
  const now: number = Date.now();
  const rootPath: string = context.cacheDir + '/' + SHARE_CACHE_DIR;
  pruneSharedPhotos(rootPath, now);
  const dirPath: string = rootPath + '/' + now.toString() + '-' + randomSuffix();
  const filePath: string = writePhotoBytes(dirPath, name, bytes);
  try {
    const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
    const request: photoAccessHelper.MediaAssetChangeRequest =
      photoAccessHelper.MediaAssetChangeRequest.createImageAssetRequest(context, fileUri.getUriFromPath(filePath));
    await helper.applyChanges(request);
  } finally {
    discardDir(dirPath);
  }
}

// ---------------------------------------------------------------- 分享

/**
 * 弹系统分享面板分享这张图（RN `shareImage`）：先落临时文件（面板只吃文件），
 * 成功不删（面板还在读，30 分钟 TTL 清扫收尾）、失败删半成品。
 */
export async function shareImage(context: common.UIAbilityContext, photo: Photo): Promise<void> {
  const name: string = galleryName(photo);
  const bytes: Uint8Array = decodePhotoBytes(photo.data);
  const now: number = Date.now();
  const rootPath: string = context.cacheDir + '/' + SHARE_CACHE_DIR;
  pruneSharedPhotos(rootPath, now);
  const dirPath: string = rootPath + '/' + now.toString() + '-' + randomSuffix();
  const filePath: string = writePhotoBytes(dirPath, name, bytes);
  try {
    await sharePhotoFile(context, filePath, name);
  } catch (error) {
    discardDir(dirPath);
    throw error as Error;
  }
}

// ---------------------------------------------------------------- 内部

/** `EXTENSIONS` 查表；没有该 MIME 返回 `''`。 */
function extensionOf(mime: string): string {
  const value: Object | undefined = at(EXTENSIONS, mime);
  if (typeof value === 'string') {
    return value as string;
  }
  return '';
}

function randomSuffix(): string {
  return Math.random().toString(36).slice(2);
}

/** 建目录（含父级）并写入字节，返回文件路径。 */
function writePhotoBytes(dirPath: string, name: string, bytes: Uint8Array): string {
  fs.mkdirSync(dirPath, true);
  const filePath: string = dirPath + '/' + name;
  const fd: fs.File = fs.openSync(filePath, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
  try {
    fs.writeSync(fd.fd, bytes.buffer as ArrayBuffer);
  } finally {
    fs.closeSync(fd);
  }
  return filePath;
}

/** 整目录删掉（先清文件再删目录）；best-effort，绝不阻塞主流程。 */
function discardDir(dirPath: string): void {
  try {
    const names: string[] = fs.listFileSync(dirPath);
    for (const entryName of names) {
      try {
        fs.unlinkSync(dirPath + '/' + entryName);
      } catch (inner) {
        // 单个文件删不掉继续。
      }
    }
    fs.rmdirSync(dirPath);
  } catch (error) {
    // 目录不存在就算了。
  }
}

/**
 * 清扫过期的分享临时文件（RN `pruneSharedPhotos`）：条目名
 * `{时间戳}-{随机}`（兼容 RN 的 `photo-{时间戳}-` 前缀），超过 30 分钟删。
 * best-effort —— 清理失败绝不阻塞分享。
 */
function pruneSharedPhotos(rootPath: string, now: number): void {
  try {
    if (!fs.accessSync(rootPath)) {
      return;
    }
    const names: string[] = fs.listFileSync(rootPath);
    for (const entryName of names) {
      const match: RegExpExecArray | null = /^(?:photo-)?(\d+)-/.exec(entryName);
      if (match === null) {
        continue;
      }
      const createdAt: number = Number(match[1]);
      if (!Number.isFinite(createdAt) || now - createdAt <= SHARE_CACHE_TTL_MS) {
        continue;
      }
      const entryPath: string = rootPath + '/' + entryName;
      try {
        const stat: fs.Stat = fs.statSync(entryPath);
        if (stat.isDirectory()) {
          discardDir(entryPath);
        } else {
          try {
            fs.unlinkSync(entryPath);
          } catch (inner) {
            // ignore
          }
        }
      } catch (inner) {
        // ignore
      }
    }
  } catch (error) {
    // best-effort 清理绝不阻塞分享。
  }
}

/** 拉起系统分享面板（`FileFetcher.share` 同款 `systemShare`，图片用 DETAIL 预览）。 */
async function sharePhotoFile(context: common.UIAbilityContext, path: string, name: string): Promise<void> {
  const record: systemShare.SharedRecord = {
    utd: UTD_IMAGE,
    uri: fileUri.getUriFromPath(path),
    title: name
  };
  const data: systemShare.SharedData = new systemShare.SharedData(record);
  const controller: systemShare.ShareController = new systemShare.ShareController(data);
  const options: systemShare.ShareControllerOptions = {
    selectionMode: systemShare.SelectionMode.SINGLE,
    previewMode: systemShare.SharePreviewMode.DETAIL
  };
  await controller.show(context, options);
}
