// 文件下载 / 落盘 / 分享（`file-download` 分块协议的驱动层）。
//
// 协议（`ds-bot/src/shared/file-chunks.js`）：调用方按 `offset` → `nextOffset` 逐块拉。
// 电脑端在分块模式下**总会**返回 `nextOffset`（最后一小块也带），真正的结束标志是
// `done === true`；老 host（不分块）没有 `nextOffset` / `done`，此时 `hasNext === false` 即整文件。
//
// **一致性校验是双保险**：
//   1. `version`（主）：电脑端给的是字符串 —— 附件路径给 `attachmentId`（`mobile.js:835`），溢出文件给
//      sha256 hex（`mobile.js:880`）。`FileChunk.version` 已改成 `string`，所以能真正比较：
//      附件被换成另一个 → id 变；同一文件内容被改 → 哈希变。首块记下，之后每块必须一致。
//   2. `size` + 总量（兜底）：每块 `size` 必须等于首块（`size = ref.bytes`），收满后
//      `written === size`。老 host 不带 `version` 时靠这一层；也能挡住"长度变了"的文件替换。
//   两层都不冲突，任一命中即抛 `file/version-changed` / `file/size-mismatch` 并删半成品。
//
// 本层只负责：拼块 / 落盘 / 失败清理 / 重名规避 / 类型判定 / 分享授权 URI / 分享面板。
// 不负责：要不要下载、显示什么文案、无权限怎么引导（交给页面）。

import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { systemShare } from '@kit.ShareKit';
import { common } from '@kit.AbilityKit';
import { FileApi, FileDownloadParams } from '../data/api/FileApi';
import { acquireTransferHold } from '../data/TransferHold';

/** 分享用的 UTD（`@ohos.data.uniformTypeDescriptor` 的 `UniformDataType.FILE` / `PLAIN_TEXT`）。 */
const UTD_FILE: string = 'general.file';
const UTD_PLAIN_TEXT: string = 'general.plain-text';

/** 单次下载最多拉多少块（电脑端异常时不至于无限循环）。 */
const MAX_CHUNKS: number = 2000;
/** 单文件总大小上限 64 MiB。 */
const MAX_TOTAL_BYTES: number = 64 * 1024 * 1024;
/** 沙箱子目录名（`filesDir/downloads/`）。 */
const DIR_NAME: string = 'downloads';
/** 文件名里保留的原名长度上限。 */
const MAX_NAME_CHARS: number = 60;

/** 文件类型：只分三类，够决定"怎么展示"。 */
export const KIND_IMAGE: string = 'image';
export const KIND_TEXT: string = 'text';
export const KIND_OTHER: string = 'other';

/** 下载失败。`code` 供页面做分支（展示文案 / 是否重试），`message` 一律中文可读。 */
export class FileFetchError extends Error {
  code: string = '';

  constructor(code: string, message: string) {
    super(message);
    this.code = code;
  }
}

/** 一块的进度快照（给页面的进度条用）。 */
export class FetchProgress {
  /** 已写入字节数。 */
  offset: number = 0;
  /** 电脑端声明的总字节数，未知为 0。 */
  total: number = 0;
  /** 已拉块数。 */
  chunks: number = 0;
}

/** 落盘结果。 */
export class FetchedFile {
  /** 沙箱绝对路径（`fs` 系列 API 直接用这个）。 */
  path: string = '';
  /** 原始文件名（展示用）。 */
  name: string = '';
  mime: string = '';
  bytes: number = 0;
  /** 分块协议里的文件版本（`attachmentId` 或内容 sha256；老 host 为空串）。 */
  version: string = '';
  chunks: number = 0;
  /** `KIND_IMAGE` / `KIND_TEXT` / `KIND_OTHER`。 */
  kind: string = KIND_OTHER;
}

export class FileFetcher {
  private static shared: FileFetcher | undefined = undefined;

  private api: FileApi;
  private root: string;
  private helper: util.Base64Helper = new util.Base64Helper();

  constructor(api: FileApi, filesDir: string) {
    this.api = api;
    this.root = filesDir + '/' + DIR_NAME;
    this.ensureDir(this.root);
  }

  /**
   * 进程内单例：沙箱目录跟着 `filesDir` 走，同一个目录复用同一个实例。
   * 页面上用法：`FileFetcher.of(getContext(this).filesDir)`。
   */
  static of(api: FileApi, filesDir: string): FileFetcher {
    if (FileFetcher.shared === undefined || FileFetcher.shared.root !== filesDir + '/' + DIR_NAME) {
      FileFetcher.shared = new FileFetcher(api, filesDir);
    }
    return FileFetcher.shared;
  }

  // ------------------------------------------------------------ 下载

  /**
   * 驱动分块循环，把整份文件写进沙箱，返回**沙箱绝对路径**。
   * 需要文件名 / mime / 类型判断时用 `fetchFile()`。
   */
  async fetchAll(params: FileDownloadParams,
    onProgress?: (progress: FetchProgress) => void): Promise<string> {
    const file = await this.fetchFile(params, onProgress);
    return file.path;
  }

  /**
   * 同上，但返回完整元信息。`params` 里的 `offset` / `version` 会被本层覆盖，
   * 调用方不需要自己维护（只要给 `sessionId` / `attachmentId` / `path` / `botId` / `file`）。
   */
  async fetchFile(params: FileDownloadParams,
    onProgress?: (progress: FetchProgress) => void): Promise<FetchedFile> {
    const request = new FileDownloadParams();
    request.sessionId = params.sessionId;
    request.attachmentId = params.attachmentId;
    request.path = params.path;
    request.botId = params.botId;
    request.file = params.file;
    request.parent = params.parent;

    let path = '';
    let fd: fs.File | undefined = undefined;
    let written = 0;
    let chunks = 0;
    let version = '';
    let offset = 0;
    let name = '';
    let mime = '';
    let declared = 0;

    // C-15：分块下载期间持有「传输保持」，退后台/断链时据此延后关链路（幂等释放）。
    const releaseHold = acquireTransferHold();
    try {
      for (;;) {
        if (chunks >= MAX_CHUNKS) {
          throw new FileFetchError('file/too-many-chunks',
            '这个文件的分块数量异常（已拉 ' + chunks.toString() + ' 块仍未结束），已停止下载。');
        }
        request.offset = offset;
        // `FileDownloadParams.version` 是 `number`（数据层未改），而这里拿到的是字符串 —— 不回传。
        // 电脑端只在溢出文件分支校验 `body.version`（`mobile.js:880`），不回传等于"不校验"，
        // 一致性由本层自己做，不影响正确性。
        const chunk = await this.api.downloadChunk(request);
        chunks += 1;

        if (chunks === 1) {
          // 首块决定文件名 / mime / 版本；后续块只认版本。
          name = chunk.name.length > 0 ? chunk.name : this.fallbackName(params);
          mime = chunk.mime;
          declared = chunk.size;
          version = chunk.version;
          path = this.targetPath(name, params);
          fd = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
        } else if (version.length > 0 && chunk.version.length > 0 && chunk.version !== version) {
          // 主校验：版本变了说明电脑端那份文件已被换掉（另一个附件 / 内容被改），不能拼。
          throw new FileFetchError('file/version-changed',
            '文件在下载过程中被替换了（版本 ' + version + ' → ' + chunk.version + '），请重新下载。');
        }

        if (chunk.bytes.length > 0) {
          const bytes = this.helper.decodeSync(chunk.bytes);
          written += bytes.length;
          if (written > MAX_TOTAL_BYTES) {
            throw new FileFetchError('file/too-large',
              '文件超过 64 MB 上限，已停止下载（已写入 ' + written.toString() + ' 字节）。');
          }
          if (fd !== undefined) {
            fs.writeSync(fd.fd, bytes.buffer as ArrayBuffer);
          }
        }

        if (onProgress !== undefined) {
          const progress = new FetchProgress();
          progress.offset = written;
          progress.total = declared;
          progress.chunks = chunks;
          onProgress(progress);
        }

        // 一致性：每块的 `size` 必须与首块一致（文件被换掉时 `size = ref.bytes` 会变）。
        if (chunk.size > 0 && declared > 0 && chunk.size !== declared) {
          throw new FileFetchError('file/version-changed',
            '文件在下载过程中被替换了（大小 ' + declared.toString() + ' → ' + chunk.size.toString() +
              '），请重新下载。');
        }

        // 结束条件：老 host 没有下一块 / 电脑端标了 done / 已经收满声明长度。
        if (!chunk.hasNext || chunk.done) {
          break;
        }
        if (declared > 0 && written >= declared) {
          break;
        }
        if (chunk.nextOffset <= offset) {
          // 电脑端回了"还有下一块"但 offset 不前进 → 死循环保护。
          throw new FileFetchError('file/no-progress',
            '电脑端返回的分块进度没有前进（停在 ' + offset.toString() + ' 字节），已停止下载。');
        }
        offset = chunk.nextOffset;
      }

      if (declared > 0 && written !== declared) {
        throw new FileFetchError('file/size-mismatch',
          '收到的字节数与电脑端声明的不一致（收到 ' + written.toString() + ' / 应为 ' +
            declared.toString() + '），文件可能被替换过，请重新下载。');
      }

      if (fd !== undefined) {
        fs.closeSync(fd);
        fd = undefined;
      }
      const result = new FetchedFile();
      result.path = path;
      result.name = name;
      result.mime = mime;
      result.bytes = written;
      result.version = version;
      result.chunks = chunks;
      result.kind = FileFetcher.kindOf(name, mime);
      return result;
    } catch (failure) {
      // 半成品必须删：留着会让下一次"同名"命中一个坏文件。
      this.discard(fd, path);
      if (failure instanceof FileFetchError) {
        throw failure as FileFetchError;
      }
      throw new FileFetchError('file/download-failed',
        failure instanceof Error ? failure.message : '下载文件失败。');
    } finally {
      releaseHold();
    }
  }

  /** 把 `image` / `markdown-image` 的 base64 落盘（分享与外部打开都需要沙箱文件）。 */
  saveBlob(base64: string, name: string, mime: string, key: string): FetchedFile {
    const safeName = name.length > 0 ? name : 'image';
    const path = this.targetPath(safeName, this.identityParams(key));
    const bytes = this.helper.decodeSync(base64);
    if (bytes.length > MAX_TOTAL_BYTES) {
      throw new FileFetchError('file/too-large', '图片超过 64 MB 上限，已停止保存。');
    }
    const fd = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
    try {
      fs.writeSync(fd.fd, bytes.buffer as ArrayBuffer);
    } finally {
      fs.closeSync(fd);
    }
    const result = new FetchedFile();
    result.path = path;
    result.name = safeName;
    result.mime = mime;
    result.bytes = bytes.length;
    result.kind = FileFetcher.kindOf(safeName, mime);
    return result;
  }

  // ------------------------------------------------------------ 分享

  /**
   * 拉起系统分享面板。`context` 用组件里的 `getContext(this) as common.UIAbilityContext`。
   * 文件必须已经落在沙箱里（先 `fetchAll` / `saveBlob`），否则 `fileUri` 拿不到可授权 URI。
   */
  async share(context: common.UIAbilityContext, file: FetchedFile): Promise<void> {
    const record: systemShare.SharedRecord = {
      utd: file.kind === KIND_TEXT ? UTD_PLAIN_TEXT : UTD_FILE,
      uri: fileUri.getUriFromPath(file.path),
      title: file.name
    };
    const data = new systemShare.SharedData(record);
    const controller = new systemShare.ShareController(data);
    const options: systemShare.ShareControllerOptions = {
      selectionMode: systemShare.SelectionMode.SINGLE,
      previewMode: file.kind === KIND_IMAGE ? systemShare.SharePreviewMode.DETAIL : systemShare.SharePreviewMode.DEFAULT
    };
    await controller.show(context, options);
  }

  // ------------------------------------------------------------ 工具

  /** 按文件名 + mime 判定展示类型。 */
  static kindOf(name: string, mime: string): string {
    const lowerMime = mime.toLowerCase();
    if (lowerMime.indexOf('image/') === 0) {
      return KIND_IMAGE;
    }
    if (lowerMime.indexOf('text/') === 0) {
      return KIND_TEXT;
    }
    const dot = name.lastIndexOf('.');
    const ext = dot >= 0 ? name.substring(dot + 1).toLowerCase() : '';
    if (ext === 'jpg' || ext === 'jpeg' || ext === 'png' || ext === 'gif' || ext === 'webp' ||
      ext === 'bmp' || ext === 'heic' || ext === 'heif' || ext === 'svg') {
      return KIND_IMAGE;
    }
    if (ext === 'txt' || ext === 'md' || ext === 'markdown' || ext === 'json' || ext === 'log' ||
      ext === 'csv' || ext === 'yml' || ext === 'yaml' || ext === 'xml' || ext === 'html' ||
      ext === 'js' || ext === 'ts' || ext === 'ets' || ext === 'sh' || ext === 'py') {
      return KIND_TEXT;
    }
    return KIND_OTHER;
  }

  /** 沙箱绝对路径（给页面显示「已保存到…」用）。 */
  pathOf(file: FetchedFile): string {
    return file.path;
  }

  // ------------------------------------------------------------ 内部

  private ensureDir(dir: string): void {
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
    } catch (failure) {
      // 已存在（并发创建）时 `mkdirSync` 会抛，这里只兜住目录已可用的情形。
      try {
        fs.accessSync(dir);
      } catch (inner) {
        throw new FileFetchError('file/no-dir', '无法创建下载目录：' + dir);
      }
    }
  }

  /**
   * 目标路径：原名 + 身份键。同名不同附件靠身份键区分，**不互相覆盖**。
   * 身份键取 `attachmentId`；没有就取 `path` / `botId` / `seq` 的稳定短哈希。
   */
  private targetPath(name: string, params: FileDownloadParams): string {
    const dot = name.lastIndexOf('.');
    const base = dot > 0 ? name.substring(0, dot) : name;
    const ext = dot > 0 ? name.substring(dot) : '';
    const key = this.keyOf(params);
    const safeBase = this.sanitize(base);
    const clipped = safeBase.length > MAX_NAME_CHARS ? safeBase.substring(0, MAX_NAME_CHARS) : safeBase;
    return this.root + '/' + clipped + '-' + key + this.sanitizeExt(ext);
  }

  private identityParams(key: string): FileDownloadParams {
    const params = new FileDownloadParams();
    params.attachmentId = key;
    return params;
  }

  private keyOf(params: FileDownloadParams): string {
    if (params.attachmentId !== undefined && params.attachmentId.length > 0) {
      return this.sanitize(params.attachmentId);
    }
    const seed = (params.path ?? '') + '|' + (params.botId ?? '') + '|' + (params.sessionId ?? '');
    if (seed.length === 0) {
      return 'file';
    }
    let hash = 0;
    for (let i = 0; i < seed.length; i += 1) {
      hash = (hash * 31 + seed.charCodeAt(i)) % 2147483647;
    }
    return 'p' + hash.toString();
  }

  private fallbackName(params: FileDownloadParams): string {
    if (params.path !== undefined && params.path.length > 0) {
      const slash = params.path.lastIndexOf('/');
      const tail = slash >= 0 ? params.path.substring(slash + 1) : params.path;
      if (tail.length > 0) {
        return tail;
      }
    }
    return 'file-' + this.keyOf(params);
  }

  /** 去掉路径分隔符与控制字符，避免跳出 `downloads/` 或出现奇怪文件名。 */
  private sanitize(value: string): string {
    let out = '';
    for (let i = 0; i < value.length; i += 1) {
      const ch = value.charAt(i);
      const code = value.charCodeAt(i);
      if (ch === '/' || ch === '\\' || ch === ':' || ch === '*' || ch === '?' || ch === '"' ||
        ch === '<' || ch === '>' || ch === '|' || code < 32) {
        out += '_';
      } else {
        out += ch;
      }
    }
    return out.length > 0 ? out : 'file';
  }

  private sanitizeExt(ext: string): string {
    if (ext.length === 0 || ext.length > 12) {
      return '';
    }
    for (let i = 1; i < ext.length; i += 1) {
      const code = ext.charCodeAt(i);
      const ch = ext.charAt(i);
      const isDigit = code >= 48 && code <= 57;
      const isLetter = (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
      if (!isDigit && !isLetter && ch !== '.') {
        return '';
      }
    }
    return ext.toLowerCase();
  }

  private discard(fd: fs.File | undefined, path: string): void {
    if (fd !== undefined) {
      try {
        fs.closeSync(fd);
      } catch (failure) {
        // 关不掉也要继续删文件。
      }
    }
    if (path.length > 0) {
      try {
        fs.unlinkSync(path);
      } catch (failure) {
        // 已经不存在就算了。
      }
    }
  }
}
