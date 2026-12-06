// docx 预览：解压 → 读 `word/document.xml` → 转 Markdown。
//
// 对齐 RN `mobile/src/team/file-preview.ts:121-179`（`fflate` 解压 + `htmlparser2` 解析）。
// 鸿蒙侧用系统 `@ohos.zlib.decompressFile` 解 zip，再用 `common/DocxText.ets` 的纯函数
// 把 WordprocessingML 转成 Markdown，最后交给会话页的阅读器渲染。
//
// 限制与 RN 一致：文件超过 4 MB、正文超过 2 MB 都直接报「太大」，不做部分解析。

import { zlib } from '@kit.BasicServicesKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { docxBodyToMarkdown, MAX_DOCX_TEXT } from '../common/DocxText';

/** 整份 docx 的上限（RN `MAX_DOCX` = 4 MB）。 */
export const MAX_DOCX_BYTES: number = 4 * 1024 * 1024;

export class DocxPreviewError extends Error {
  readonly kind: string;

  constructor(kind: string, message: string) {
    super(message);
    this.name = 'DocxPreviewError';
    this.kind = kind;
  }
}

export function isDocxName(name: string): boolean {
  return name.toLowerCase().endsWith('.docx');
}

/** 解压目录固定复用，避免每次预览都在缓存里堆一份。 */
function previewDir(workDir: string): string {
  return workDir + '/docx-preview';
}

function removeTree(path: string): void {
  try {
    const entries = fs.listFileSync(path);
    for (let i = 0; i < entries.length; i += 1) {
      const child = path + '/' + entries[i];
      try {
        if (fs.statSync(child).isDirectory()) {
          removeTree(child);
        } else {
          fs.unlinkSync(child);
        }
      } catch (error) {
      }
    }
    fs.rmdirSync(path);
  } catch (error) {
  }
}

/** 目录不存在才建：`mkdirSync(path, true)` 在部分版本上对「已存在」会抛 `File exists`。 */
function ensureDir(path: string): void {
  try {
    fs.mkdirSync(path, true);
  } catch (error) {
    // 已经存在就够用了。
  }
}

/**
 * 读一份 docx 的正文。
 *
 * @param docxPath 已落盘的 .docx 路径（`FileFetcher` 下载产物）
 * @param workDir  应用缓存目录（`context.filesDir`）
 */
export async function readDocxMarkdown(docxPath: string, workDir: string): Promise<string> {
  let size = 0;
  try {
    size = fs.statSync(docxPath).size;
  } catch (error) {
    throw new DocxPreviewError('unreadable', '这个文件读不出来');
  }
  if (size > MAX_DOCX_BYTES) {
    throw new DocxPreviewError('too-large', '这个文件太大，没法在这里预览');
  }
  const outDir = previewDir(workDir);
  removeTree(outDir);
  // `decompressFile` 要求目标目录**已存在**（它只往里解，不建目录）。
  try {
    ensureDir(outDir);
  } catch (error) {
    throw new DocxPreviewError('unreadable', '缓存目录建不出来');
  }
  // `zlib.decompressFile` 认扩展名：`.docx` 是 zip 但系统只按 `.zip` 走解压，
  // 所以先复制成 `.zip` 再解，解完立刻删掉副本。
  const zipPath = workDir + '/docx-input.zip';
  try {
    fs.copyFileSync(docxPath, zipPath);
  } catch (error) {
    throw new DocxPreviewError('unreadable', '这个文件读不出来');
  }
  try {
    await zlib.decompressFile(zipPath, outDir);
  } catch (error) {
    try {
      fs.unlinkSync(zipPath);
    } catch (ignored) {
    }
    removeTree(outDir);
    throw new DocxPreviewError('unreadable', '这个文件不是可以打开的 docx');
  }
  try {
    fs.unlinkSync(zipPath);
  } catch (ignored) {
  }
  const xmlPath = outDir + '/word/document.xml';
  let xml = '';
  try {
    if (fs.statSync(xmlPath).size > MAX_DOCX_TEXT) {
      throw new DocxPreviewError('too-large', '这个文件太大，没法在这里预览');
    }
    xml = fs.readTextSync(xmlPath);
  } catch (error) {
    removeTree(outDir);
    if (error instanceof DocxPreviewError) {
      throw error as DocxPreviewError;
    }
    throw new DocxPreviewError('unreadable', '这个 docx 里没有正文');
  }
  const markdown = docxBodyToMarkdown(xml);
  removeTree(outDir);
  if (markdown.length === 0) {
    throw new DocxPreviewError('unreadable', '这个 docx 里没有可读的正文');
  }
  return markdown;
}
