// C 组（文件/图片）4 个端点：`file-download` / `file-text` / `image` / `markdown-image`。
//
// `file-download` 是分块协议（`ds-bot/src/shared/file-chunks.js`）：调用方循环
// `offset` → `nextOffset`，`version` 变了说明文件已换（要报错重下）。本层只搬一块。

import { FileChunk, ImageBlob, TextFile } from '../Models';
import { parseFileChunk, parseImageBlob, parseTextFile } from '../Parse';
import { ApiEnv, callRead } from './Rpc';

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
}
