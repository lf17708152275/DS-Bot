// 手机应用的更新通道（T050 / US9）。
//
// 语义权威：RN `mobile/src/team/app-update.ts`（纯逻辑）+ `mobile/src/team/app-update-store.ts`
// （状态机）。逐段对齐：
//   - semver 解析/比较（含 prerelease 排序；RN 用 BigInt，这里用「数字串按长度再按字典序」
//     做任意精度比较——结果与 BigInt 完全一致，且不引入 bigint 类型）；
//   - 通道：stable 永不给 prerelease；alpha 可收更新的 prerelease 与「同核 stable 转正」；
//   - 节流：`AUTO_CHECK_INTERVAL_MS = 4h`，快照命中即水合、不再发网络；
//   - 状态机：idle → checking → up-to-date / available；dismissed / error 收口；
//   - safeHttpsUrl / normalizeMirrorBase / parseSha256Sums / stripDownloadTable 1:1。
//
// 平台差异（D-001 / D-073）：
//   - 鸿蒙不允许三方应用自装 HAP：没有 download/install 原生链路。`install()` 只把页面
//     拉起应用市场（或发行页），保留 RN 的 `installing` 过渡但很快回到 `available`；
//     `downloading` / `ready` 在本端不可达（常量保留以对齐 RN 词表）；
//   - Release 资产名不能用 RN 的 `DS-Bot-<version>-android.apk`：`harmonyHapName()` 产出
//     `DS-Bot-<version>-harmony.hap`，镜像清单文件名用 `*-harmony.json`；
//   - `dismissed` 阶段与 `updatePromptedVersion` 落盘是鸿蒙侧新增（RN 没有「不再提示」），
//     对位任务书「已提示版本不再弹」；
//   - 网络层用 `@kit.NetworkKit` 代替 fetch：鸿蒙 http 拿不到重定向后的最终地址，
//     `isSafeUpdateUrl` 只校验请求地址与清单里给出的外链。
//
// 与 `services/UpdateService.ets` 的分工：那个类是「电脑端 `update-check` 端点 + 跳应用市场」
// 的薄封装（页面既有的 DS Bot / DSH 段在用）；本文件是手机应用自身更新通道的引擎。

import { bundleManager } from '@kit.AbilityKit';
import { http } from '@kit.NetworkKit';
import { url } from '@kit.ArkTS';
import { Prefs, UpdateInfo } from '../data/Models';
import { readPrefs, writePrefs } from '../data/Store';
import { TeamStore } from '../data/TeamStore';
import { UpdateService } from './UpdateService';

/** 同 RN `REPO` / `RELEASES_API_URL` / `LATEST_RELEASE_URL`。 */
export const UPDATE_REPO: string = 'Fei-Craft/DS-Bot';
export const RELEASES_API_URL: string = 'https://api.github.com/repos/Fei-Craft/DS-Bot/releases?per_page=100';
export const LATEST_RELEASE_URL: string = 'https://github.com/Fei-Craft/DS-Bot/releases/latest';
/** RN `AUTO_CHECK_INTERVAL_MS = 4 * 60 * 60_000`。 */
export const AUTO_CHECK_INTERVAL_MS: number = 4 * 60 * 60 * 1000;

const SUMS_NAME: string = 'SHA256SUMS.txt';
const SHA256_RE: RegExp = new RegExp('^[0-9a-f]{64}$', 'i');
const DOWNLOAD_BLOCK_RE: RegExp = new RegExp('<!--\\s*downloads\\s*-->[\\s\\S]*?<!--\\s*/downloads\\s*-->', 'gi');
const FETCH_TIMEOUT_MS: number = 15000;

export const UPDATE_CHANNEL_STABLE: string = 'stable';
export const UPDATE_CHANNEL_ALPHA: string = 'alpha';

export const PHASE_IDLE: string = 'idle';
export const PHASE_CHECKING: string = 'checking';
export const PHASE_UP_TO_DATE: string = 'up-to-date';
export const PHASE_AVAILABLE: string = 'available';
export const PHASE_INSTALLING: string = 'installing';
export const PHASE_DISMISSED: string = 'dismissed';
export const PHASE_ERROR: string = 'error';

/** RN `ParsedVersion`：core 存数字串（任意精度比较），`hasPre` 代 `pre !== null`。 */
export class ParsedVersion {
  major: string = '0';
  minor: string = '0';
  patch: string = '0';
  pre: string[] = [];
  hasPre: boolean = false;
}

/** RN `AndroidReleaseInfo` 的鸿蒙对位（`apkName` → `hapName`）。 */
export class ReleaseInfo {
  version: string = '';
  hapName: string = '';
  sha256: string = '';
  size: number = 0;
  downloadUrls: string[] = [];
  releasePageUrl: string = '';
  notes: string = '';
  publishedAt?: string;
}

/** RN `UpdateCheckResult`（判别联合摊平成 `status` 字段 + 可选 release）。 */
export class UpdateCheckResult {
  /** `'available' | 'up-to-date' | 'unchanged'`。 */
  status: string = 'up-to-date';
  release?: ReleaseInfo;
  etag: string = '';
  currentVersion: string = '';
}

/** RN `PersistedUpdateSnapshot`。 */
export class PersistedUpdateSnapshot {
  appVersion: string = '';
  channel: string = UPDATE_CHANNEL_STABLE;
  mirror: string = '';
  checkedAt: number = 0;
  /** `'up-to-date' | 'available'`。 */
  status: string = 'up-to-date';
  release?: ReleaseInfo;
  etag: string = '';
}

/** RN `CheckUpdateOptions`（`fetch` 由注入端口代替）。 */
export class CheckUpdateOptions {
  currentVersion: string = '';
  channel: string = '';
  customMirror: string = '';
  etag: string = '';
  allowLoopbackHttp: boolean = false;
}

/** `normalizeMirrorBase` / `normalizeUpdateChannel` 的返回值（`ok = false` 代 RN null）。 */
export class UpdateSaveResult {
  ok: boolean = false;
  value: string = '';

  constructor(ok: boolean, value: string) {
    this.ok = ok;
    this.value = value;
  }
}

// ---------------------------------------------------------------- semver（RN app-update.ts）

function isDigits(text: string): boolean {
  if (text.length === 0) {
    return false;
  }
  for (let i = 0; i < text.length; i += 1) {
    const code = text.charCodeAt(i);
    if (code < 0x30 || code > 0x39) {
      return false;
    }
  }
  return true;
}

/** 去掉前导零（`"007"` → `"7"`、`"0"` → `"0"`），供字典序比较。 */
function stripLeadingZeros(text: string): string {
  let index = 0;
  while (index < text.length - 1 && text.charCodeAt(index) === 0x30) {
    index += 1;
  }
  return text.substring(index);
}

/** 非负整数（十进制串）比较：先比长度再比字典序 —— 与 RN 的 BigInt 比较等价。 */
function compareNumericText(left: string, right: string): number {
  const a = stripLeadingZeros(left);
  const b = stripLeadingZeros(right);
  if (a.length !== b.length) {
    return a.length > b.length ? 1 : -1;
  }
  if (a === b) {
    return 0;
  }
  return a > b ? 1 : -1;
}

/** RN `parseVersion`：`v` 前缀、1~3 段数字 core、可选 `-pre.tag`。 */
export function parseVersion(version: string | undefined): ParsedVersion | undefined {
  if (version === undefined) {
    return undefined;
  }
  let value = version.trim();
  if (value.startsWith('v')) {
    value = value.substring(1);
  }
  const sep = value.indexOf('-');
  const core = sep < 0 ? value : value.substring(0, sep);
  const pre: string[] = sep < 0 ? [] : value.substring(sep + 1).split('.');
  const hasPre = sep >= 0;
  if (hasPre) {
    for (let i = 0; i < pre.length; i += 1) {
      if (pre[i] === '') {
        return undefined;
      }
    }
  }
  const parts = core.split('.');
  if (parts.length === 0 || parts.length > 3) {
    return undefined;
  }
  for (let i = 0; i < parts.length; i += 1) {
    if (!isDigits(parts[i])) {
      return undefined;
    }
  }
  const parsed = new ParsedVersion();
  parsed.major = parts.length > 0 ? parts[0] : '0';
  parsed.minor = parts.length > 1 ? parts[1] : '0';
  parsed.patch = parts.length > 2 ? parts[2] : '0';
  parsed.pre = pre;
  parsed.hasPre = hasPre;
  return parsed;
}

/** RN `isNewerVersion`（标准 SemVer 排序：`0.4.10-alpha.5 < 0.4.10`）。 */
export function isNewerVersion(candidate: string, current: string): boolean {
  const newer = parseVersion(candidate);
  const older = parseVersion(current);
  if (newer === undefined || older === undefined) {
    return false;
  }
  const newerCore: string[] = [newer.major, newer.minor, newer.patch];
  const olderCore: string[] = [older.major, older.minor, older.patch];
  for (let i = 0; i < 3; i += 1) {
    const diff = compareNumericText(newerCore[i], olderCore[i]);
    if (diff !== 0) {
      return diff > 0;
    }
  }
  if (!newer.hasPre) {
    return older.hasPre;
  }
  if (!older.hasPre) {
    return false;
  }
  const len = Math.max(newer.pre.length, older.pre.length);
  for (let i = 0; i < len; i += 1) {
    if (i >= newer.pre.length) {
      return false;
    }
    if (i >= older.pre.length) {
      return true;
    }
    const left = newer.pre[i];
    const right = older.pre[i];
    if (left === right) {
      continue;
    }
    const leftNum = isDigits(left);
    const rightNum = isDigits(right);
    if (leftNum && rightNum) {
      return compareNumericText(left, right) > 0;
    }
    if (leftNum !== rightNum) {
      return !leftNum;
    }
    return left > right;
  }
  return false;
}

/** RN `normalizeUpdateChannel`：非法值回 `''`（代 null）。 */
export function normalizeUpdateChannel(value: string | undefined): string {
  if (value === undefined) {
    return '';
  }
  const normalized = value.trim().toLowerCase();
  if (normalized === UPDATE_CHANNEL_STABLE || normalized === UPDATE_CHANNEL_ALPHA) {
    return normalized;
  }
  return '';
}

/** RN `defaultUpdateChannel`：prerelease 版本默认 alpha。 */
export function defaultUpdateChannel(currentVersion: string): string {
  return isPrereleaseVersion(currentVersion) ? UPDATE_CHANNEL_ALPHA : UPDATE_CHANNEL_STABLE;
}

/**
 * RN `isEligibleVersion`（单调、通道感知）：
 * - stable 永不给 prerelease；
 * - alpha 给任何严格更新的 SemVer（含同核 stable 转正）。
 */
export function isEligibleVersion(candidate: string, current: string, channel: string = ''): boolean {
  const cand = parseVersion(candidate);
  const cur = parseVersion(current);
  if (cand === undefined || cur === undefined) {
    return false;
  }
  const normalized = normalizeUpdateChannel(channel);
  const resolved = normalized.length > 0 ? normalized : defaultUpdateChannel(current);
  if (resolved === UPDATE_CHANNEL_STABLE && cand.hasPre) {
    return false;
  }
  return isNewerVersion(candidate, current);
}

/**
 * RN `isPrereleaseVersion`。注意 RN 写的是 `parseVersion(version)?.pre !== null`：
 * 解析失败时 `undefined !== null` 为 **true**（未知版本按 prerelease 处理，于是
 * `defaultUpdateChannel` 给 alpha）。这里保留同一口径，避免与 RN 分叉。
 */
export function isPrereleaseVersion(version: string): boolean {
  const parsed = parseVersion(version);
  return parsed === undefined ? true : parsed.hasPre;
}

/** RN `androidApkName` 的鸿蒙对位。 */
export function harmonyHapName(version: string): string {
  return 'DS-Bot-' + version + '-harmony.hap';
}

// ---------------------------------------------------------------- URL 与文本（RN app-update.ts）

/** RN `isSafeUpdateUrl`：仅 https（或 dev 下的本机 http），禁凭据/空白/控制字符。 */
export function isSafeUpdateUrl(raw: string | undefined, allowLoopbackHttp: boolean = false): boolean {
  if (raw === undefined) {
    return false;
  }
  const trimmed = raw.trim();
  if (trimmed.length === 0 || trimmed !== raw || trimmed.length > 1024) {
    return false;
  }
  // 不自行过滤空白/控制字符：RN 直接交给 WHATWG `new URL`（它会把空格编码成 %20、
  // 剥掉 \t\n\r、把反斜杠当分隔符），对拍向量依赖这个口径 —— 自行加严会与 RN 分叉
  // （见 T052 的 `https://example.com/a b` / `a\b` 两条）。这里先做同样的规范化再解析。
  let probe = trimmed.replace(new RegExp('[\\t\\n\\r]', 'g'), '');
  probe = probe.replace(new RegExp(' ', 'g'), '%20');
  probe = probe.replace(new RegExp('\\\\', 'g'), '/');
  let parsed: url.URL;
  try {
    parsed = url.URL.parseURL(probe);
  } catch (error) {
    return false;
  }
  if (parsed.username.length > 0 || parsed.password.length > 0 || parsed.hostname.length === 0) {
    return false;
  }
  if (parsed.protocol === 'https:') {
    return true;
  }
  if (allowLoopbackHttp && parsed.protocol === 'http:') {
    const host = parsed.hostname.toLowerCase();
    // RN 列表是 `[::1]`；部分实现的 hostname 去掉方括号，两种都认，结果与 RN 一致。
    return host === '127.0.0.1' || host === 'localhost' || host === '10.0.2.2' ||
      host === '[::1]' || host === '::1';
  }
  return false;
}

/** RN `normalizeMirrorBase`：去尾斜杠；空串清空；非法地址 `ok=false`。 */
export function normalizeMirrorBase(input: string, allowLoopbackHttp: boolean = false): UpdateSaveResult {
  let trimmed = input.trim();
  while (trimmed.endsWith('/')) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  if (trimmed.length === 0) {
    return new UpdateSaveResult(true, '');
  }
  if (!isSafeUpdateUrl(trimmed, allowLoopbackHttp)) {
    return new UpdateSaveResult(false, '');
  }
  return new UpdateSaveResult(true, trimmed);
}

/** RN `parseSha256Sums`（严格按文件名匹配；重复且不一致回 `''` 代 null）。 */
export function parseSha256Sums(text: string, fileName: string): string {
  let matched = '';
  const lines = text.split('\n');
  const rowRe = new RegExp('^([0-9a-fA-F]{64})\\s+\\*?(.+)$');
  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i].replace('\r', '').trim();
    if (line.length === 0 || line.startsWith('#')) {
      continue;
    }
    const match = rowRe.exec(line);
    if (match === null) {
      continue;
    }
    const hash = match[1].toLowerCase();
    const name = match[2].trim();
    if (name !== fileName) {
      continue;
    }
    if (matched.length > 0 && matched !== hash) {
      return '';
    }
    matched = hash;
  }
  return matched;
}

/** RN `parseGitHubDigest`（`sha256:<64hex>`）。 */
export function parseGitHubDigest(digest: string | undefined): string {
  if (digest === undefined) {
    return '';
  }
  const match = new RegExp('^sha256:([0-9a-fA-F]{64})$').exec(digest.trim());
  return match === null ? '' : match[1].toLowerCase();
}

/** RN `parseReleaseMirrorUrl`（notes 里 `… [Mirror] (https://…)` 行）。 */
export function parseReleaseMirrorUrl(body: string, fileName: string, allowLoopbackHttp: boolean = false): string {
  if (body.length === 0) {
    return '';
  }
  let escaped = '';
  for (let i = 0; i < fileName.length; i += 1) {
    const ch = fileName.charAt(i);
    if ('\\^$.|?*+()[]{}'.indexOf(ch) >= 0) {
      escaped += '\\';
    }
    escaped += ch;
  }
  const rowRe = new RegExp(escaped + '[^\\r\\n]*?\\[[^\\]]*Mirror[^\\]]*\\]\\(([^)\\s]+)\\)', 'i');
  const match = rowRe.exec(body);
  if (match === null) {
    return '';
  }
  return isSafeUpdateUrl(match[1], allowLoopbackHttp) ? match[1] : '';
}

/** RN `stripDownloadTable`：去掉生成的下表并压空行。 */
export function stripDownloadTable(body: string): string {
  if (body.length === 0) {
    return '';
  }
  let text = body.replace(DOWNLOAD_BLOCK_RE, '');
  text = text.replace(new RegExp('\\r\\n', 'g'), '\n');
  text = text.replace(new RegExp('\\n{3,}', 'g'), '\n\n');
  return text.trim();
}

/** RN `formatMegabytes`。 */
export function formatMegabytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) {
    return '';
  }
  const mb = bytes / (1024 * 1024);
  if (mb >= 10) {
    return Math.round(mb).toString() + ' MB';
  }
  return mb.toFixed(1) + ' MB';
}

// ---------------------------------------------------------------- 快照（RN app-update-store.ts）

interface RawRelease {
  version?: string;
  hapName?: string;
  sha256?: string;
  size?: number;
  downloadUrls?: string[];
  releasePageUrl?: string;
  notes?: string;
  publishedAt?: string;
}

function releaseFromRaw(raw: RawRelease | undefined): ReleaseInfo | undefined {
  if (raw === undefined || typeof raw.version !== 'string' || typeof raw.sha256 !== 'string') {
    return undefined;
  }
  const release = new ReleaseInfo();
  release.version = raw.version;
  release.sha256 = raw.sha256;
  release.hapName = typeof raw.hapName === 'string' ? raw.hapName : harmonyHapName(raw.version);
  release.size = typeof raw.size === 'number' ? raw.size : 0;
  release.downloadUrls = Array.isArray(raw.downloadUrls) ? raw.downloadUrls : [];
  release.releasePageUrl = typeof raw.releasePageUrl === 'string' ? raw.releasePageUrl : '';
  release.notes = typeof raw.notes === 'string' ? raw.notes : '';
  if (typeof raw.publishedAt === 'string') {
    release.publishedAt = raw.publishedAt;
  }
  return release;
}

interface RawSnapshot {
  appVersion?: string;
  channel?: string;
  mirror?: string;
  checkedAt?: number;
  status?: string;
  release?: RawRelease;
  etag?: string;
}

/** RN `parseSnapshot`：版本/通道/镜像不匹配或损坏一律作废（回 undefined 代 null）。 */
export function parseSnapshot(raw: string, appVersion: string, channel: string,
  mirror: string): PersistedUpdateSnapshot | undefined {
  if (raw.length === 0) {
    return undefined;
  }
  let parsed: RawSnapshot;
  try {
    parsed = JSON.parse(raw) as RawSnapshot;
  } catch (error) {
    return undefined;
  }
  if (parsed === null || typeof parsed !== 'object') {
    return undefined;
  }
  const savedChannel = normalizeUpdateChannel(parsed.channel);
  const resolvedChannel = savedChannel.length > 0 ? savedChannel : defaultUpdateChannel(appVersion);
  const savedMirror = typeof parsed.mirror === 'string' ? parsed.mirror : '';
  if (parsed.appVersion !== appVersion || resolvedChannel !== channel || savedMirror !== mirror) {
    return undefined;
  }
  if (typeof parsed.checkedAt !== 'number' || !Number.isFinite(parsed.checkedAt)) {
    return undefined;
  }
  const snapshot = new PersistedUpdateSnapshot();
  snapshot.appVersion = appVersion;
  snapshot.channel = channel;
  snapshot.mirror = mirror;
  snapshot.checkedAt = parsed.checkedAt;
  snapshot.etag = typeof parsed.etag === 'string' ? parsed.etag : '';
  if (parsed.status === 'up-to-date') {
    snapshot.status = 'up-to-date';
    return snapshot;
  }
  if (parsed.status === 'available') {
    const release = releaseFromRaw(parsed.release);
    if (release === undefined || !isEligibleVersion(release.version, appVersion, channel)) {
      return undefined;
    }
    snapshot.status = 'available';
    snapshot.release = release;
    return snapshot;
  }
  return undefined;
}

/** RN `JSON.stringify(snapshot)`（缺失字段不写，与 RN 展开同形）。 */
export function serializeSnapshot(snapshot: PersistedUpdateSnapshot): string {
  const raw: Record<string, Object> = {};
  raw['appVersion'] = snapshot.appVersion;
  raw['channel'] = snapshot.channel;
  raw['mirror'] = snapshot.mirror;
  raw['checkedAt'] = snapshot.checkedAt;
  raw['status'] = snapshot.status;
  if (snapshot.release !== undefined) {
    raw['release'] = snapshot.release;
  }
  if (snapshot.etag.length > 0) {
    raw['etag'] = snapshot.etag;
  }
  return JSON.stringify(raw);
}

// ---------------------------------------------------------------- 网络（RN fetchSafe / checkAndroidUpdate）

/** `http.request` 的归一结果（body 一律按字符串取）。 */
class HttpReply {
  ok: boolean = false;
  status: number = 0;
  body: string = '';
  etag: string = '';
  url: string = '';
}

function headerString(header: Record<string, Object> | undefined, name: string): string {
  if (header === undefined) {
    return '';
  }
  const lower = name.toLowerCase();
  const keys = Object.keys(header);
  for (let i = 0; i < keys.length; i += 1) {
    if (keys[i].toLowerCase() === lower) {
      const value = header[keys[i]];
      return typeof value === 'string' ? value : '';
    }
  }
  return '';
}

/** RN `fetchSafe` 的鸿蒙版：发前校验地址，15s 有界超时。 */
async function httpGet(target: string, headers: Record<string, string>, allowLoopbackHttp: boolean): Promise<HttpReply> {
  if (!isSafeUpdateUrl(target, allowLoopbackHttp)) {
    throw new Error('Only HTTPS update URLs are allowed');
  }
  const request = http.createHttp();
  try {
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.GET,
      header: headers,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: FETCH_TIMEOUT_MS,
      readTimeout: FETCH_TIMEOUT_MS,
      usingCache: false
    };
    const response = await request.request(target, options);
    const reply = new HttpReply();
    reply.status = response.responseCode;
    reply.ok = response.responseCode >= 200 && response.responseCode < 300;
    const result = response.result;
    reply.body = typeof result === 'string' ? result as string : '';
    reply.etag = headerString(response.header as Record<string, Object>, 'etag');
    reply.url = target;
    return reply;
  } catch (error) {
    throw error instanceof Error ? error : new Error('update fetch failed');
  } finally {
    request.destroy();
  }
}

interface RawManifest {
  version?: string;
  sha256?: string;
  hapName?: string;
  hapUrl?: string;
  size?: number;
  releasePageUrl?: string;
  notes?: string;
  publishedAt?: string;
}

/** 从镜像清单回包取一个可选 release（字段缺失即跳过）。 */
function releaseFromManifest(data: RawManifest, mirrorBase: string, currentVersion: string,
  channel: string, allowLoopbackHttp: boolean): ReleaseInfo | undefined {
  let version = typeof data.version === 'string' ? data.version.trim() : '';
  if (version.startsWith('v')) {
    version = version.substring(1);
  }
  if (version.length === 0 || parseVersion(version) === undefined) {
    return undefined;
  }
  if (!isEligibleVersion(version, currentVersion, channel)) {
    return undefined;
  }
  const sha256 = typeof data.sha256 === 'string' && SHA256_RE.test(data.sha256.trim())
    ? data.sha256.trim().toLowerCase() : '';
  if (sha256.length === 0) {
    return undefined;
  }
  const hapName = typeof data.hapName === 'string' && new RegExp('^[A-Za-z0-9._-]+\\.hap$').test(data.hapName)
    ? data.hapName
    : harmonyHapName(version);
  const mirrorHap = typeof data.hapUrl === 'string' ? data.hapUrl : mirrorBase + '/' + encodeURIComponent(hapName);
  const githubHap = 'https://github.com/' + UPDATE_REPO + '/releases/download/v' +
    encodeURIComponent(version) + '/' + encodeURIComponent(hapName);
  const urls: string[] = [];
  if (isSafeUpdateUrl(mirrorHap, allowLoopbackHttp)) {
    urls.push(mirrorHap);
  }
  if (isSafeUpdateUrl(githubHap, allowLoopbackHttp) && urls.indexOf(githubHap) < 0) {
    urls.push(githubHap);
  }
  if (urls.length === 0) {
    return undefined;
  }
  const release = new ReleaseInfo();
  release.version = version;
  release.hapName = hapName;
  release.sha256 = sha256;
  release.size = typeof data.size === 'number' && data.size > 0 ? data.size : 0;
  release.downloadUrls = urls;
  release.releasePageUrl = typeof data.releasePageUrl === 'string' && isSafeUpdateUrl(data.releasePageUrl, allowLoopbackHttp)
    ? data.releasePageUrl
    : 'https://github.com/' + UPDATE_REPO + '/releases/tag/v' + version;
  release.notes = typeof data.notes === 'string' ? stripDownloadTable(data.notes) : '';
  if (typeof data.publishedAt === 'string') {
    release.publishedAt = data.publishedAt;
  }
  return release;
}

/** RN `tryCustomMirrorManifest`（清单文件按平台换成 `*-harmony.json`）。 */
async function tryCustomMirrorManifest(mirrorBase: string, currentVersion: string, channel: string,
  userAgent: string, allowLoopbackHttp: boolean): Promise<UpdateCheckResult | undefined> {
  const manifests: string[] = channel === UPDATE_CHANNEL_ALPHA
    ? ['alpha-harmony.json', 'latest-harmony.json']
    : ['latest-harmony.json'];
  let sawValidManifest = false;
  let best: ReleaseInfo | undefined = undefined;
  for (let i = 0; i < manifests.length; i += 1) {
    try {
      const headers: Record<string, string> = { 'user-agent': userAgent, 'accept': 'application/json' };
      const reply = await httpGet(mirrorBase + '/' + manifests[i], headers, allowLoopbackHttp);
      if (!reply.ok) {
        continue;
      }
      const data = JSON.parse(reply.body) as RawManifest;
      let version = typeof data.version === 'string' ? data.version.trim() : '';
      if (version.startsWith('v')) {
        version = version.substring(1);
      }
      if (version.length === 0 || parseVersion(version) === undefined) {
        continue;
      }
      sawValidManifest = true;
      const release = releaseFromManifest(data, mirrorBase, currentVersion, channel, allowLoopbackHttp);
      if (release === undefined) {
        continue;
      }
      if (best === undefined || isNewerVersion(release.version, best.version)) {
        best = release;
      }
    } catch (error) {
      // 换下一个清单候选（RN 同）。
    }
  }
  if (best !== undefined) {
    const result = new UpdateCheckResult();
    result.status = 'available';
    result.release = best;
    return result;
  }
  if (sawValidManifest) {
    const result = new UpdateCheckResult();
    result.status = 'up-to-date';
    result.currentVersion = currentVersion;
    return result;
  }
  return undefined;
}

interface RawAsset {
  name?: string;
  browser_download_url?: string;
  size?: number;
  digest?: string;
}

interface RawGithubRelease {
  tag_name?: string;
  draft?: boolean;
  prerelease?: boolean;
  html_url?: string;
  body?: string;
  published_at?: string;
  assets?: RawAsset[];
}

/** RN `fallbackLatestRedirect`：`/releases/latest` 的 tag 解析（重定向后地址平台不可见）。 */
async function fallbackLatestRedirect(latestUrl: string, currentVersion: string, channel: string,
  customMirror: string, userAgent: string, allowLoopbackHttp: boolean): Promise<UpdateCheckResult> {
  const headers: Record<string, string> = { 'user-agent': userAgent };
  const reply = await httpGet(latestUrl, headers, allowLoopbackHttp);
  if (!reply.ok) {
    throw new Error('Update check failed (HTTP ' + reply.status + ')');
  }
  const finalUrl = reply.url;
  const tagMatch = new RegExp('\\/releases\\/tag\\/v?([^/?#]+)').exec(finalUrl);
  if (tagMatch === null) {
    throw new Error('Could not resolve the latest release version.');
  }
  let version = decodeURIComponent(tagMatch[1]);
  if (version.startsWith('v')) {
    version = version.substring(1);
  }
  if (!isEligibleVersion(version, currentVersion, channel)) {
    const result = new UpdateCheckResult();
    result.status = 'up-to-date';
    result.currentVersion = currentVersion;
    return result;
  }
  const hapName = harmonyHapName(version);
  const baseDownload = 'https://github.com/' + UPDATE_REPO + '/releases/download/v' + encodeURIComponent(version);
  const sumsHeaders: Record<string, string> = { 'user-agent': userAgent, 'accept': 'text/plain, */*' };
  const sumsReply = await httpGet(baseDownload + '/' + SUMS_NAME, sumsHeaders, allowLoopbackHttp);
  const sha256 = sumsReply.ok ? parseSha256Sums(sumsReply.body, hapName) : '';
  if (sha256.length === 0) {
    throw new Error('Release checksum file is missing the Harmony HAP digest.');
  }
  const urls: string[] = [];
  if (customMirror.length > 0) {
    const mirrorHap = customMirror + '/' + encodeURIComponent(hapName);
    if (isSafeUpdateUrl(mirrorHap, allowLoopbackHttp)) {
      urls.push(mirrorHap);
    }
  }
  const githubHap = baseDownload + '/' + encodeURIComponent(hapName);
  if (isSafeUpdateUrl(githubHap, allowLoopbackHttp) && urls.indexOf(githubHap) < 0) {
    urls.push(githubHap);
  }
  if (urls.length === 0) {
    throw new Error('No valid download URL found for the Harmony HAP.');
  }
  const release = new ReleaseInfo();
  release.version = version;
  release.hapName = hapName;
  release.sha256 = sha256;
  release.size = 0;
  release.downloadUrls = urls;
  release.releasePageUrl = 'https://github.com/' + UPDATE_REPO + '/releases/tag/v' + version;
  release.notes = '';
  const result = new UpdateCheckResult();
  result.status = 'available';
  result.release = release;
  return result;
}

/**
 * RN `checkAndroidUpdate` 的鸿蒙版：镜像清单 → GitHub Releases（304 → unchanged；
 * 非 alpha 遇 403/429/5xx 退 latest 重定向）→ 挑选 eligible 且带合法 HAP 资产的最新 release。
 */
export async function checkHarmonyUpdate(options: CheckUpdateOptions): Promise<UpdateCheckResult> {
  const allowLoopbackHttp = options.allowLoopbackHttp;
  let currentVersion = options.currentVersion.trim();
  if (currentVersion.startsWith('v')) {
    currentVersion = currentVersion.substring(1);
  }
  const normalizedChannel = normalizeUpdateChannel(options.channel);
  const channel = normalizedChannel.length > 0 ? normalizedChannel : defaultUpdateChannel(currentVersion);
  const allowPrerelease = channel === UPDATE_CHANNEL_ALPHA;
  const userAgent = 'DS-Bot-Harmony/' + (currentVersion.length > 0 ? currentVersion : '0.0.0');
  const mirrorResult = normalizeMirrorBase(options.customMirror, allowLoopbackHttp);
  const customMirror = mirrorResult.ok ? mirrorResult.value : '';

  if (customMirror.length > 0) {
    const fromMirror = await tryCustomMirrorManifest(customMirror, currentVersion, channel, userAgent, allowLoopbackHttp);
    if (fromMirror !== undefined) {
      return fromMirror;
    }
  }

  const headers: Record<string, string> = {
    'accept': 'application/vnd.github+json',
    'user-agent': userAgent
  };
  if (options.etag.length > 0) {
    headers['if-none-match'] = options.etag;
  }

  let reply: HttpReply;
  try {
    reply = await httpGet(RELEASES_API_URL, headers, allowLoopbackHttp);
  } catch (networkError) {
    if (!allowPrerelease) {
      return fallbackLatestRedirect(LATEST_RELEASE_URL, currentVersion, channel, customMirror, userAgent, allowLoopbackHttp);
    }
    throw networkError as Error;
  }

  if (reply.status === 304) {
    const unchanged = new UpdateCheckResult();
    unchanged.status = 'unchanged';
    unchanged.currentVersion = currentVersion;
    return unchanged;
  }
  if (!reply.ok) {
    if (!allowPrerelease && (reply.status === 403 || reply.status === 429 || reply.status >= 500)) {
      return fallbackLatestRedirect(LATEST_RELEASE_URL, currentVersion, channel, customMirror, userAgent, allowLoopbackHttp);
    }
    throw new Error('Update check failed (HTTP ' + reply.status + ')');
  }

  const etag = reply.etag;
  const parsedBody = JSON.parse(reply.body) as Object;
  if (!Array.isArray(parsedBody)) {
    throw new Error('Invalid releases response.');
  }
  const releases = parsedBody as Object[];

  let chosen: ReleaseInfo | undefined = undefined;
  let chosenItem: RawGithubRelease | undefined = undefined;
  for (let i = 0; i < releases.length; i += 1) {
    const item = releases[i] as RawGithubRelease;
    if (item === null || typeof item !== 'object' || item.draft === true) {
      continue;
    }
    if (item.prerelease === true && !allowPrerelease) {
      continue;
    }
    let version = typeof item.tag_name === 'string' ? item.tag_name : '';
    if (version.startsWith('v')) {
      version = version.substring(1);
    }
    if (!isEligibleVersion(version, currentVersion, channel)) {
      continue;
    }
    const hapName = harmonyHapName(version);
    const assets: RawAsset[] = Array.isArray(item.assets) ? item.assets : [];
    let hap: RawAsset | undefined = undefined;
    for (let j = 0; j < assets.length; j += 1) {
      const asset = assets[j];
      if (asset !== null && typeof asset === 'object' && asset.name === hapName &&
        isSafeUpdateUrl(asset.browser_download_url, allowLoopbackHttp)) {
        hap = asset;
        break;
      }
    }
    if (hap === undefined) {
      continue;
    }
    if (chosen === undefined || isNewerVersion(version, chosen.version)) {
      const downloadUrl = typeof hap.browser_download_url === 'string' ? hap.browser_download_url : '';
      const release = new ReleaseInfo();
      release.version = version;
      release.hapName = hapName;
      release.sha256 = '';
      release.size = typeof hap.size === 'number' && hap.size > 0 ? hap.size : 0;
      const urls: string[] = [];
      if (downloadUrl.length > 0) {
        urls.push(downloadUrl);
      }
      release.downloadUrls = urls;
      release.releasePageUrl = typeof item.html_url === 'string' && isSafeUpdateUrl(item.html_url, allowLoopbackHttp)
        ? item.html_url
        : 'https://github.com/' + UPDATE_REPO + '/releases/tag/v' + version;
      release.notes = typeof item.body === 'string' ? stripDownloadTable(item.body) : '';
      if (typeof item.published_at === 'string') {
        release.publishedAt = item.published_at;
      }
      chosen = release;
      chosenItem = item;
    }
  }

  if (chosen === undefined || chosenItem === undefined) {
    const result = new UpdateCheckResult();
    result.status = 'up-to-date';
    result.currentVersion = currentVersion;
    result.etag = etag;
    return result;
  }
  const picked: ReleaseInfo = chosen;
  const pickedItem: RawGithubRelease = chosenItem;

  const hapName = harmonyHapName(picked.version);
  const apiDigest = parseGitHubDigest(picked.sha256);
  // SHA256SUMS 资产不在挑选阶段读取：这里按选中的 release 再扫一次资产表。
  let sumsDigest = '';
  const assets: RawAsset[] = Array.isArray(pickedItem.assets) ? pickedItem.assets : [];
  for (let i = 0; i < assets.length; i += 1) {
    const asset = assets[i];
    if (asset !== null && typeof asset === 'object' && asset.name === SUMS_NAME &&
      isSafeUpdateUrl(asset.browser_download_url, allowLoopbackHttp)) {
      const sumsUrl = typeof asset.browser_download_url === 'string' ? asset.browser_download_url : '';
      if (sumsUrl.length > 0) {
        try {
          const sumsHeaders: Record<string, string> = { 'user-agent': userAgent, 'accept': 'text/plain, */*' };
          const sumsReply = await httpGet(sumsUrl, sumsHeaders, allowLoopbackHttp);
          sumsDigest = sumsReply.ok ? parseSha256Sums(sumsReply.body, hapName) : '';
        } catch (error) {
          sumsDigest = '';
        }
      }
      break;
    }
  }
  if (sumsDigest.length > 0 && apiDigest.length > 0 && sumsDigest !== apiDigest) {
    throw new Error('Release checksum mismatch between SHA256SUMS.txt and release metadata.');
  }
  const sha256 = sumsDigest.length > 0 ? sumsDigest : apiDigest;
  if (sha256.length === 0) {
    throw new Error('Release does not provide a verified SHA-256 checksum for the Harmony HAP.');
  }
  picked.sha256 = sha256;

  const releaseMirrorUrl = parseReleaseMirrorUrl(picked.notes, hapName, allowLoopbackHttp);
  const urls: string[] = [];
  if (customMirror.length > 0) {
    const mirrorHap = customMirror + '/' + encodeURIComponent(hapName);
    if (isSafeUpdateUrl(mirrorHap, allowLoopbackHttp)) {
      urls.push(mirrorHap);
    }
  }
  if (releaseMirrorUrl.length > 0 && urls.indexOf(releaseMirrorUrl) < 0) {
    urls.push(releaseMirrorUrl);
  }
  for (let i = 0; i < picked.downloadUrls.length; i += 1) {
    if (urls.indexOf(picked.downloadUrls[i]) < 0) {
      urls.push(picked.downloadUrls[i]);
    }
  }
  if (urls.length === 0) {
    throw new Error('No valid download URL found for the Harmony HAP.');
  }
  picked.downloadUrls = urls;

  const result = new UpdateCheckResult();
  result.status = 'available';
  result.release = picked;
  result.etag = etag;
  return result;
}

/** 本机版本名（`versionName`；失败回 `''`）。 */
export function selfVersionName(): string {
  try {
    const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
    if (info !== undefined && info.versionName.length > 0) {
      return info.versionName;
    }
  } catch (error) {
    // 取不到版本：检查更新按 '0.0.0' 处理，由调用方显示「—」。
  }
  return '';
}

/** 「安装」落点：应用市场（已上架）/ 浏览器（发行页）。 */
export function openUpdateTarget(release: ReleaseInfo): Promise<boolean> {
  const service = new UpdateService(TeamStore.instance);
  const info = new UpdateInfo();
  info.notesUrl = release.releasePageUrl.length > 0 ? release.releasePageUrl : LATEST_RELEASE_URL;
  info.repoUrl = 'https://github.com/' + UPDATE_REPO;
  info.url = LATEST_RELEASE_URL;
  return service.openStore(info);
}

// ---------------------------------------------------------------- 状态（RN AppUpdateState）

/**
 * RN `AppUpdateState` 的鸿蒙版。`@Trace` 让页面直接读字段即可订阅。
 * 与 RN 的差异：`release` 用 `undefined` 代 `null`；`checkedAt` 用 `0` 代 `null`；
 * `cached` 不存在（没有本地 HAP 缓存，D-073）。
 */
@ObservedV2
export class AppUpdateState {
  @Trace supported: boolean = true;
  @Trace currentVersion: string = '';
  @Trace channel: string = UPDATE_CHANNEL_STABLE;
  @Trace phase: string = PHASE_IDLE;
  @Trace release: ReleaseInfo | undefined = undefined;
  @Trace bytesWritten: number = 0;
  @Trace totalBytes: number = 0;
  @Trace progress: number = -1;
  @Trace canInstall: boolean = true;
  @Trace waitingForPermission: boolean = false;
  @Trace error: string = '';
  @Trace checkedAt: number = 0;
  /** 已提示过的版本（D-073）；`''` = 无。 */
  @Trace promptedVersion: string = '';
}

/** 可注入端口（测试替身；生产默认值即真实现）。 */
export class AppUpdatePorts {
  readPrefs: () => Promise<Prefs> = (): Promise<Prefs> => readPrefs();
  writePrefs: (patch: Prefs) => Promise<void> = (patch: Prefs): Promise<void> => writePrefs(patch);
  checkUpdate: (options: CheckUpdateOptions) => Promise<UpdateCheckResult> =
    (options: CheckUpdateOptions): Promise<UpdateCheckResult> => checkHarmonyUpdate(options);
  openStore: (release: ReleaseInfo) => Promise<boolean> =
    (release: ReleaseInfo): Promise<boolean> => openUpdateTarget(release);
  currentVersion: () => string = (): string => selfVersionName();
  now: () => number = (): number => Date.now();
}

/**
 * RN `app-update-store.ts` 的移植：单例 + 订阅 + 代数令牌（checkGen）。
 * 可注入端口让 ohosTest 能在无网络/无真 prefs 的环境里跑状态机（T052）。
 */
@ObservedV2
export class AppUpdateStore {
  private static _instance: AppUpdateStore | undefined = undefined;

  static get instance(): AppUpdateStore {
    if (AppUpdateStore._instance === undefined) {
      AppUpdateStore._instance = new AppUpdateStore();
    }
    return AppUpdateStore._instance;
  }

  @Trace state: AppUpdateState = new AppUpdateState();

  private ports: AppUpdatePorts;
  private lastEtag: string = '';
  private bootChecked: boolean = false;
  private checkGen: number = 0;
  private activeCheckGen: number = 0;
  private listeners: Set<() => void> = new Set<() => void>();

  constructor(ports: AppUpdatePorts = new AppUpdatePorts()) {
    this.ports = ports;
    const version = ports.currentVersion();
    this.state.currentVersion = version;
    this.state.channel = defaultUpdateChannel(version);
  }

  /** 测试用：回到初始快照（RN `resetAppUpdateStoreForTest`）。 */
  resetForTest(currentVersion: string, channel: string = ''): void {
    this.lastEtag = '';
    this.bootChecked = false;
    this.checkGen = 0;
    this.activeCheckGen = 0;
    const state = new AppUpdateState();
    state.currentVersion = currentVersion;
    state.channel = channel.length > 0 ? channel : defaultUpdateChannel(currentVersion);
    this.state = state;
    this.notify();
  }

  stateOf(): AppUpdateState {
    return this.state;
  }

  subscribe(listener: () => void): () => void {
    this.listeners.add(listener);
    return (): void => {
      this.listeners.delete(listener);
    };
  }

  private notify(): void {
    this.listeners.forEach((listener: () => void) => {
      listener();
    });
  }

  /** RN `startAppUpdateMonitor` 的冷启部分：只跑一次节流检查。 */
  start(): () => void {
    if (!this.bootChecked) {
      this.bootChecked = true;
      void this.check(false);
    }
    return (): void => undefined;
  }

  private async persistSnapshot(snapshot: PersistedUpdateSnapshot | undefined): Promise<void> {
    const prefs = await this.ports.readPrefs();
    prefs.updateCheckAt = snapshot !== undefined ? String(snapshot.checkedAt) : '';
    prefs.updateSnapshot = snapshot !== undefined ? serializeSnapshot(snapshot) : '';
    await this.ports.writePrefs(prefs);
  }

  private async hydrateFromSnapshot(snapshot: PersistedUpdateSnapshot, gen: number): Promise<void> {
    if (snapshot.etag.length > 0) {
      this.lastEtag = snapshot.etag;
    }
    if (snapshot.status === 'up-to-date' || snapshot.release === undefined) {
      if (gen !== this.checkGen) {
        return;
      }
      this.state.phase = PHASE_UP_TO_DATE;
      this.state.release = undefined;
      this.state.checkedAt = snapshot.checkedAt;
      this.state.error = '';
      this.notify();
      return;
    }
    if (gen !== this.checkGen) {
      return;
    }
    const release = snapshot.release;
    this.state.release = release;
    this.state.phase = this.state.promptedVersion === release.version ? PHASE_DISMISSED : PHASE_AVAILABLE;
    this.state.canInstall = true;
    this.state.checkedAt = snapshot.checkedAt;
    this.state.error = '';
    this.state.bytesWritten = 0;
    this.state.totalBytes = release.size;
    this.state.progress = -1;
    this.notify();
  }

  /**
   * RN `checkForAppUpdate`：manual 同步翻 checking（防连点），非 manual 走节流 +
   * 快照水合。代数令牌保证「保存镜像 / 切通道」能把在途检查作废。
   */
  async check(manual: boolean): Promise<void> {
    if (!this.state.supported) {
      return;
    }
    if (this.activeCheckGen !== 0 || this.state.phase === PHASE_CHECKING) {
      return;
    }
    const gen = ++this.checkGen;
    this.activeCheckGen = gen;
    if (manual) {
      this.state.phase = PHASE_CHECKING;
      this.state.error = '';
      this.notify();
    }
    try {
      const prefs = await this.ports.readPrefs();
      if (gen !== this.checkGen) {
        return;
      }
      const customMirror = prefs.updateMirror;
      const normalizedChannel = normalizeUpdateChannel(prefs.updateChannel);
      const channel = normalizedChannel.length > 0 ? normalizedChannel : defaultUpdateChannel(this.state.currentVersion);
      if (this.state.channel !== channel) {
        this.state.channel = channel;
      }
      this.state.promptedVersion = prefs.updatePromptedVersion;
      const snapshot = parseSnapshot(prefs.updateSnapshot, this.state.currentVersion, channel, customMirror);
      const now = this.ports.now();

      if (!manual) {
        if (snapshot !== undefined && this.state.phase === PHASE_IDLE) {
          await this.hydrateFromSnapshot(snapshot, gen);
          if (gen !== this.checkGen) {
            return;
          }
        } else if (prefs.updateCacheVersion.length > 0 && prefs.updateCacheVersion !== this.state.currentVersion) {
          prefs.updateCacheVersion = this.state.currentVersion;
          await this.ports.writePrefs(prefs);
        }
        if (prefs.autoUpdate === 'off') {
          return;
        }
        if (snapshot !== undefined && now - snapshot.checkedAt < AUTO_CHECK_INTERVAL_MS) {
          return;
        }
        this.state.phase = PHASE_CHECKING;
        this.state.error = '';
        this.notify();
      }

      const options = new CheckUpdateOptions();
      options.currentVersion = this.state.currentVersion;
      options.channel = channel;
      options.customMirror = customMirror;
      options.etag = manual ? '' : this.lastEtag;
      options.allowLoopbackHttp = false;
      const result = await this.ports.checkUpdate(options);
      if (gen !== this.checkGen) {
        return;
      }
      const checkedAt = this.ports.now();

      if (result.status === 'unchanged') {
        const status = this.state.release !== undefined ? 'available' : 'up-to-date';
        const snapshotNext = new PersistedUpdateSnapshot();
        snapshotNext.appVersion = this.state.currentVersion;
        snapshotNext.channel = channel;
        snapshotNext.mirror = customMirror;
        snapshotNext.checkedAt = checkedAt;
        snapshotNext.status = status;
        snapshotNext.release = this.state.release;
        snapshotNext.etag = this.lastEtag;
        void this.persistSnapshot(snapshotNext);
        const current = this.state.release;
        if (current !== undefined) {
          this.state.phase = this.state.promptedVersion === current.version ? PHASE_DISMISSED : PHASE_AVAILABLE;
        } else {
          this.state.phase = PHASE_UP_TO_DATE;
        }
        this.state.checkedAt = checkedAt;
        this.notify();
        return;
      }
      this.lastEtag = result.etag;

      if (result.status === 'up-to-date' || result.release === undefined) {
        const snapshotNext = new PersistedUpdateSnapshot();
        snapshotNext.appVersion = this.state.currentVersion;
        snapshotNext.channel = channel;
        snapshotNext.mirror = customMirror;
        snapshotNext.checkedAt = checkedAt;
        snapshotNext.status = 'up-to-date';
        snapshotNext.etag = this.lastEtag;
        void this.persistSnapshot(snapshotNext);
        prefs.updateCacheVersion = this.state.currentVersion;
        void this.ports.writePrefs(prefs);
        this.state.phase = PHASE_UP_TO_DATE;
        this.state.release = undefined;
        this.state.checkedAt = checkedAt;
        this.state.error = '';
        this.notify();
        return;
      }

      const release = result.release;
      const snapshotNext = new PersistedUpdateSnapshot();
      snapshotNext.appVersion = this.state.currentVersion;
      snapshotNext.channel = channel;
      snapshotNext.mirror = customMirror;
      snapshotNext.checkedAt = checkedAt;
      snapshotNext.status = 'available';
      snapshotNext.release = release;
      snapshotNext.etag = this.lastEtag;
      void this.persistSnapshot(snapshotNext);
      prefs.updateCacheVersion = this.state.currentVersion;
      void this.ports.writePrefs(prefs);
      this.state.release = release;
      this.state.phase = this.state.promptedVersion === release.version ? PHASE_DISMISSED : PHASE_AVAILABLE;
      this.state.canInstall = true;
      this.state.checkedAt = checkedAt;
      this.state.error = '';
      this.state.bytesWritten = 0;
      this.state.totalBytes = release.size;
      this.state.progress = -1;
      this.notify();
    } catch (failure) {
      if (gen !== this.checkGen) {
        return;
      }
      const message = failure instanceof Error ? failure.message : String(failure);
      this.state.phase = PHASE_ERROR;
      this.state.error = message;
      this.state.checkedAt = this.ports.now();
      this.notify();
    } finally {
      if (this.activeCheckGen === gen) {
        this.activeCheckGen = 0;
      }
    }
  }

  /** 「不再提示这个版本」：记下版本号并落到 prefs（D-073）。 */
  dismiss(): void {
    const release = this.state.release;
    if (release === undefined) {
      return;
    }
    this.state.promptedVersion = release.version;
    this.state.phase = PHASE_DISMISSED;
    this.notify();
    void this.persistPrompted(release.version);
  }

  private async persistPrompted(version: string): Promise<void> {
    try {
      const prefs = await this.ports.readPrefs();
      prefs.updatePromptedVersion = version;
      await this.ports.writePrefs(prefs);
    } catch (error) {
      // 落盘失败不影响本次会话内的「已忽略」。
    }
  }

  /** RN `installDownloadedUpdate` → 鸿蒙：拉起应用市场/发行页，状态回到可提示。 */
  async install(): Promise<void> {
    const release = this.state.release;
    if (release === undefined) {
      return;
    }
    if (this.state.phase === PHASE_INSTALLING) {
      return;
    }
    this.state.phase = PHASE_INSTALLING;
    this.state.error = '';
    this.notify();
    try {
      await this.ports.openStore(release);
    } catch (error) {
      // 打不开也不改变「有可用更新」的事实（RN 安装失败同样保留 release）。
    }
    this.state.phase = this.state.promptedVersion === release.version ? PHASE_DISMISSED : PHASE_AVAILABLE;
    this.notify();
  }

  /** RN `saveUpdateMirror`：作废在途检查 + 清快照。 */
  async saveMirror(raw: string): Promise<UpdateSaveResult> {
    const normalized = normalizeMirrorBase(raw, false);
    if (!normalized.ok) {
      return new UpdateSaveResult(false, '');
    }
    this.checkGen += 1;
    this.activeCheckGen = 0;
    const prefs = await this.ports.readPrefs();
    prefs.updateMirror = normalized.value;
    await this.ports.writePrefs(prefs);
    this.lastEtag = '';
    void this.persistSnapshot(undefined);
    if (this.state.phase !== PHASE_INSTALLING) {
      this.state.phase = PHASE_IDLE;
      this.state.release = undefined;
      this.state.error = '';
      this.state.checkedAt = 0;
      this.state.bytesWritten = 0;
      this.state.totalBytes = 0;
      this.state.progress = -1;
    }
    this.notify();
    return new UpdateSaveResult(true, normalized.value);
  }

  /** RN `saveUpdateChannel`：切通道即作废在途检查并复位。 */
  async saveChannel(next: string): Promise<UpdateSaveResult> {
    const normalized = normalizeUpdateChannel(next);
    if (normalized.length === 0) {
      return new UpdateSaveResult(false, '');
    }
    this.checkGen += 1;
    this.activeCheckGen = 0;
    const prefs = await this.ports.readPrefs();
    prefs.updateChannel = normalized;
    await this.ports.writePrefs(prefs);
    this.lastEtag = '';
    void this.persistSnapshot(undefined);
    if (this.state.phase !== PHASE_INSTALLING) {
      this.state.channel = normalized;
      this.state.phase = PHASE_IDLE;
      this.state.release = undefined;
      this.state.error = '';
      this.state.checkedAt = 0;
      this.state.bytesWritten = 0;
      this.state.totalBytes = 0;
      this.state.progress = -1;
    } else {
      this.state.channel = normalized;
    }
    this.notify();
    return new UpdateSaveResult(true, normalized);
  }
}
