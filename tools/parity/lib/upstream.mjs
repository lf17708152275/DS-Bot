// 对拍脚手架的共享小工具（T008）。
//
// 既有 `gen-deepview-parity.mjs` / `gen-followup-parity.mjs` 都是「自包含」的：
// 直接 `import(pathToFileURL(...))` 跑上游 TS（Node 24 原生剥类型），需要剥离
// React/hook 时再截取纯函数段写临时文件。这里把那几种手法收敛成可复用函数，
// 新生成器（T009 起）优先用它；不想引依赖的生成器仍可保持自包含。
//
// 用法：
//   import { importUpstream, loadPureSegment, etsString, writeFileEnsured } from './lib/upstream.mjs'
//
// 注意：本文件只服务 Node 侧生成器，**不会被 ArkTS 工程引用**。

import { pathToFileURL } from 'node:url';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';

/** 默认上游仓库位置（可用环境变量或参数覆盖）。 */
export const DEFAULT_RN_ROOT = process.env.DSBOT_RN_ROOT ?? 'E:/ai/ds-bot/DS-Bot';

/** 直接 import 一个上游 `.ts` / `.js` 模块（Node 24 剥类型）。 */
export async function importUpstream(rnRoot, relPath) {
  const absolute = path.join(rnRoot, relPath);
  return import(pathToFileURL(absolute).href);
}

/** 读取上游文本源文件。 */
export function readUpstream(rnRoot, relPath) {
  return readFileSync(path.join(rnRoot, relPath), 'utf8');
}

/**
 * 剥掉文件的 import 语句（多行 import 也处理），返回纯代码段。
 * 适用于「纯函数段不依赖任何 import」的模块；有依赖时请用 `loadPureSegment` 的
 * `shimImport` 参数注入。
 */
export function stripImports(source) {
  return source.replace(/^\s*import[\s\S]*?from\s+['"][^'"]+['"];?\s*$/gm, '')
    .replace(/^\s*import\s+['"][^'"]+['"];?\s*$/gm, '');
}

/**
 * 从某个锚点开始截取（例如 `const under =`），去掉前面的 React Context/hook 段；
 * 再剥掉残余 import，写进临时 `.mjs` 后 import。
 *
 * @param {string} rnRoot
 * @param {string} relPath
 * @param {{ cutAt?: string, shim?: string }} [options]
 *   cutAt：起始锚点文本；shim：追加到文件头的依赖注入代码（例如 `const t = ...`）
 */
export async function loadPureSegment(rnRoot, relPath, options = {}) {
  const source = readUpstream(rnRoot, relPath);
  const start = options.cutAt === undefined ? 0 : source.indexOf(options.cutAt);
  if (options.cutAt !== undefined && start < 0) {
    throw new Error(`cutAt not found in ${relPath}: ${options.cutAt}`);
  }
  const segment = stripImports(source.slice(start));
  const dir = path.join(tmpdir(), 'dsbot-parity');
  mkdirSync(dir, { recursive: true });
  const name = `${path.basename(relPath).replace(/[^\w.-]/g, '_')}-${process.pid}-${Date.now()}.mjs`;
  const file = path.join(dir, name);
  writeFileSync(file, `${options.shim ?? ''}\n${segment}`);
  return import(pathToFileURL(file).href);
}

/** 生成 ETS 字符串字面量（统一双引号转义）。 */
export function etsString(value) {
  return JSON.stringify(value);
}

/** 确保父目录存在后写文件。 */
export function writeFileEnsured(filePath, text) {
  mkdirSync(path.dirname(filePath), { recursive: true });
  writeFileSync(filePath, text);
}
