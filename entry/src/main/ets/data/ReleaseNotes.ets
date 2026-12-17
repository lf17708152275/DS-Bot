// Release Notes（T051 / US9）。
//
// 语义权威：
//   - `mobile/src/team/release-notes.ts`（已见版本判定 / 首启静默记录 / 待展示版本）；
//   - `ds-bot/src/shared/release-notes.js`（cleanSemver / compareSemver / getReleaseEntry /
//     pendingReleaseVersions / selectReleaseNotes / safeHttpsUrl）；
//   - `mobile/src/ui/ReleaseNotesModal.tsx`（弹层内容，见 `view/ReleaseNotesSheet.ets`）。
//
// 平台映射（D-074）：
//   - RN 把「已见版本」写 SecureStore（key `dsbot.release-notes.last-seen-version`）；
//     鸿蒙落 `data/SecureStore.ets`（preferences），键名一致；
//   - RN 的 `useMobileReleaseNotes`（模块级 store + host 过滤）不移植：鸿蒙用页面内
//     `@Local notesOpen` 开关 + `ReleaseNotesSheet` 组件（设置/更新页各自持有）；
//   - 任务书里说的「按钮（更新/稍后/不再显示）」与 RN v0.4.12 不符：RN 弹层只有
//     「完整更新日志」与「知道了」，「不再显示」实际是 `last-seen-version` 落盘
//     （打开即记，见 `checkMobileReleaseNotes`），没有按钮；按 RN 源码为准。
//   - RN 弹层里正文是纯文本列表（不是 markdown 渲染），这里保持一致。

import { url } from '@kit.ArkTS';
import { SecureStore } from './SecureStore';
import {
  ReleaseNoteBlock,
  ReleaseNotesEntry,
  ReleaseSponsorNote,
  releaseNotesData
} from './ReleaseNotesData';

/** RN `RELEASE_NOTES_SEEN_KEY`。 */
export const RELEASE_NOTES_SEEN_KEY: string = 'dsbot.release-notes.last-seen-version';

// ---------------------------------------------------------------- semver（shared/semver.js）

const SEMVER_RE: RegExp = new RegExp('^v?(\\d+)\\.(\\d+)\\.(\\d+)(?:-([0-9A-Za-z.-]+))?(?:\\+[0-9A-Za-z.-]+)?$');

/** RN `ParsedSemver`：core 用数字（RN 用 Number），`hasPre` 代 `pre !== null`。 */
export class ParsedSemver {
  major: number = 0;
  minor: number = 0;
  patch: number = 0;
  pre: string[] = [];
  hasPre: boolean = false;
  clean: string = '';
}

/** RN `parseSemver`（strip 前导 `v`、忽略 `+build`）。 */
export function parseSemver(value: string | undefined): ParsedSemver | undefined {
  if (value === undefined) {
    return undefined;
  }
  const match = SEMVER_RE.exec(value.trim());
  if (match === null) {
    return undefined;
  }
  const pre: string[] = match[4] === undefined ? [] : match[4].split('.');
  const hasPre = match[4] !== undefined;
  if (hasPre) {
    for (let i = 0; i < pre.length; i += 1) {
      if (pre[i] === '') {
        return undefined;
      }
    }
  }
  const parsed = new ParsedSemver();
  parsed.major = Number(match[1]);
  parsed.minor = Number(match[2]);
  parsed.patch = Number(match[3]);
  parsed.pre = pre;
  parsed.hasPre = hasPre;
  parsed.clean = parsed.major.toString() + '.' + parsed.minor.toString() + '.' + parsed.patch.toString() +
    (hasPre ? '-' + pre.join('.') : '');
  return parsed;
}

/** RN `cleanSemver`（回 `''` 代 null）。 */
export function cleanSemver(value: string | undefined): string {
  const parsed = parseSemver(value);
  return parsed === undefined ? '' : parsed.clean;
}

/** RN `compareSemver`：-1 / 0 / 1（解析失败按 0）。 */
export function compareSemver(a: string, b: string): number {
  const left = parseSemver(a);
  const right = parseSemver(b);
  if (left === undefined || right === undefined) {
    return 0;
  }
  if (left.major !== right.major) {
    return left.major > right.major ? 1 : -1;
  }
  if (left.minor !== right.minor) {
    return left.minor > right.minor ? 1 : -1;
  }
  if (left.patch !== right.patch) {
    return left.patch > right.patch ? 1 : -1;
  }
  if (!left.hasPre && !right.hasPre) {
    return 0;
  }
  if (!left.hasPre) {
    return 1;
  }
  if (!right.hasPre) {
    return -1;
  }
  const len = Math.max(left.pre.length, right.pre.length);
  for (let i = 0; i < len; i += 1) {
    if (i >= left.pre.length) {
      return -1;
    }
    if (i >= right.pre.length) {
      return 1;
    }
    const l = left.pre[i];
    const r = right.pre[i];
    if (l === r) {
      continue;
    }
    const lNum = /^\d+$/.test(l);
    const rNum = /^\d+$/.test(r);
    if (lNum && rNum) {
      const diff = Number(l) - Number(r);
      if (diff !== 0) {
        return diff > 0 ? 1 : -1;
      }
      continue;
    }
    if (lNum !== rNum) {
      return lNum ? -1 : 1;
    }
    return l > r ? 1 : -1;
  }
  return 0;
}

/** RN `isNewerRelease`。 */
export function isNewerRelease(candidate: string, current: string): boolean {
  return parseSemver(candidate) !== undefined && parseSemver(current) !== undefined &&
    compareSemver(candidate, current) > 0;
}

// ---------------------------------------------------------------- 外部链接（shared/release-notes.js）

function hasControlChar(text: string): boolean {
  for (let i = 0; i < text.length; i += 1) {
    const code = text.charCodeAt(i);
    if (code <= 0x1f || code === 0x7f) {
      return true;
    }
  }
  return false;
}

/**
 * RN `safeHttpsUrl`：只放行 `https://authority/...`，禁控制字符/反斜杠/空白/凭据，
 * 返回规范化后的绝对 URL（`''` 代 undefined）。
 *
 * 与 RN 的差异：authority 的细粒度校验（IPv4/IPv6/ASCII LDH 标签逐段检查）由
 * `url.URL` 解析器承担 —— 鸿蒙的 WHATWG 实现同样拒绝非法主机。回包仍是同一口径：
 * 非法即 `''`，合法即 `href`。
 */
export function safeHttpsUrl(value: string | undefined): string {
  if (value === undefined || hasControlChar(value)) {
    return '';
  }
  const trimmed = value.trim();
  if (trimmed.indexOf('\\') >= 0 || /\s/.test(trimmed)) {
    return '';
  }
  const match = new RegExp('^[Hh][Tt][Tt][Pp][Ss]:\\/\\/([^/?#]+)([/?#].*)?$').exec(trimmed);
  if (match === null) {
    return '';
  }
  const authority = match[1];
  if (authority.indexOf('@') >= 0 || authority.length === 0) {
    return '';
  }
  let origin: url.URL;
  try {
    origin = url.URL.parseURL('https://' + authority + '/');
  } catch (error) {
    return '';
  }
  if (origin.protocol !== 'https:' || origin.hostname.length === 0 ||
    origin.username.length > 0 || origin.password.length > 0) {
    return '';
  }
  const rest = match[2] === undefined ? '' : match[2];
  const suffix = rest.length === 0 ? '/' : (rest.startsWith('/') ? rest : '/' + rest);
  const base = origin.href.endsWith('/') ? origin.href.substring(0, origin.href.length - 1) : origin.href;
  const canonical = base + suffix;
  try {
    const parsed = url.URL.parseURL(canonical);
    if (parsed.protocol === 'https:' && parsed.hostname === origin.hostname &&
      parsed.username.length === 0 && parsed.password.length === 0) {
      return parsed.href;
    }
  } catch (error) {
    // 落到 authority 校验后的重建串（RN 对 shim 同样的兜底）。
  }
  return canonical;
}

// ---------------------------------------------------------------- 条目查询（shared/release-notes.js）

/** RN `getReleaseEntry`：精确命中优先；prerelease 回退到 base（`0.4.10-alpha.4` → `0.4.10`）。 */
export function getReleaseEntry(version: string | undefined,
  releases: ReleaseNotesEntry[] = releaseNotesData()): ReleaseNotesEntry | undefined {
  const parsed = parseSemver(version);
  if (parsed === undefined) {
    return undefined;
  }
  for (let i = 0; i < releases.length; i += 1) {
    if (cleanSemver(releases[i].version) === parsed.clean) {
      return releases[i];
    }
  }
  if (parsed.hasPre) {
    const base = parsed.major.toString() + '.' + parsed.minor.toString() + '.' + parsed.patch.toString();
    for (let i = 0; i < releases.length; i += 1) {
      if (cleanSemver(releases[i].version) === base) {
        return releases[i];
      }
    }
  }
  return undefined;
}

/**
 * RN `pendingReleaseVersions`：当前版本比 lastSeen 新且有捆绑说明时回 `[current]`；
 * 同周期 prerelease 都回退到同一 base 条目不重复弹。
 */
export function pendingReleaseVersions(current: string, lastSeenVersion: string,
  releases: ReleaseNotesEntry[] = releaseNotesData()): string[] {
  const curParsed = parseSemver(current);
  if (curParsed === undefined || releases.length === 0) {
    return [];
  }
  const cur = curParsed.clean;
  const seen = lastSeenVersion.length === 0 ? '' : cleanSemver(lastSeenVersion);
  if (seen.length > 0 && compareSemver(cur, seen) <= 0) {
    return [];
  }
  const match = getReleaseEntry(cur, releases);
  if (match === undefined) {
    return [];
  }
  if (seen.length > 0 && curParsed.hasPre && cleanSemver(match.version) !== cur) {
    const seenMatch = getReleaseEntry(seen, releases);
    if (seenMatch !== undefined && cleanSemver(seenMatch.version) === cleanSemver(match.version)) {
      return [];
    }
  }
  return [cur];
}

function normalizeSponsorValue(raw: ReleaseSponsorNote | undefined): ReleaseSponsorNote | undefined {
  if (raw === undefined) {
    return undefined;
  }
  const title = raw.title.trim();
  const body = raw.body.trim();
  if (title.length === 0 || body.length === 0) {
    return undefined;
  }
  const sponsor = new ReleaseSponsorNote();
  sponsor.title = title;
  sponsor.body = body;
  sponsor.provider = raw.provider.trim();
  sponsor.url = safeHttpsUrl(raw.url);
  sponsor.ctaLabel = raw.ctaLabel.trim();
  sponsor.setupLabel = raw.setupLabel.trim();
  return sponsor;
}

/** RN `normalizeNoteValue` 的 ArkTS 版：空标题/空列表整块丢弃。 */
function normalizeBlock(raw: ReleaseNoteBlock | undefined): ReleaseNoteBlock | undefined {
  if (raw === undefined) {
    return undefined;
  }
  const items: string[] = [];
  for (let i = 0; i < raw.items.length; i += 1) {
    const item = raw.items[i];
    if (typeof item === 'string' && item.trim().length > 0) {
      items.push(item);
    }
  }
  if (items.length === 0) {
    return undefined;
  }
  const block = new ReleaseNoteBlock();
  block.intro = raw.intro.trim();
  block.items = items;
  block.outro = raw.outro.trim();
  const sponsor = normalizeSponsorValue(raw.sponsor);
  if (sponsor !== undefined) {
    block.sponsor = sponsor;
  }
  return block;
}

/**
 * RN `selectReleaseNotes` 的确定性回退：
 * - `zh-TW/zh-HK/zh-MO/zh-Hant` → `zh-TW` → `zh` → `en`
 * - `zh`/`zh-CN`/`zh-SG`/`zh-Hans` → `zh` → `en`
 * - 其他 → 精确 → 基础语言 → `en` → 第一个可用语言
 */
export function selectReleaseNotes(entry: ReleaseNotesEntry | undefined, locale: string): ReleaseNoteBlock | undefined {
  if (entry === undefined) {
    return undefined;
  }
  const byLower: Map<string, ReleaseNoteBlock> = new Map<string, ReleaseNoteBlock>();
  entry.notes.forEach((value: ReleaseNoteBlock, key: string) => {
    const normalized = normalizeBlock(value);
    if (normalized !== undefined) {
      byLower.set(key.toLowerCase(), normalized);
    }
  });
  if (byLower.size === 0) {
    return undefined;
  }
  let raw = locale.trim().toLowerCase().replace(new RegExp('_', 'g'), '-');
  if (raw.length === 0) {
    raw = 'en';
  }
  const candidates: string[] = [];
  if (raw === 'zh-tw' || raw === 'zh-hk' || raw === 'zh-mo' || raw === 'zh-hant' || raw.startsWith('zh-hant-')) {
    candidates.push('zh-tw');
    candidates.push('zh');
    candidates.push('en');
  } else if (raw === 'zh' || raw === 'zh-cn' || raw === 'zh-sg' || raw === 'zh-hans' || raw.startsWith('zh-hans-')) {
    candidates.push('zh');
    candidates.push('en');
  } else {
    candidates.push(raw);
    const base = raw.split('-')[0];
    if (base.length > 0 && base !== raw) {
      candidates.push(base);
    }
    candidates.push('en');
  }
  for (let i = 0; i < candidates.length; i += 1) {
    const hit = byLower.get(candidates[i]);
    if (hit !== undefined) {
      return hit;
    }
  }
  let first: ReleaseNoteBlock | undefined = undefined;
  byLower.forEach((value: ReleaseNoteBlock) => {
    if (first === undefined) {
      first = value;
    }
  });
  return first;
}

// ---------------------------------------------------------------- 已见版本（team/release-notes.ts）

/** RN `MobileReleaseNotesCheckResult`。 */
export class ReleaseNotesCheckResult {
  show: boolean = false;
  /** `''` 代 null（当前版本解析失败）。 */
  current: string = '';
  versions: string[] = [];
}

/** RN `seedFreshInstallReleaseNotes`：全新安装时静默记下当前版本。 */
export async function seedFreshInstallReleaseNotes(currentVersion: string): Promise<void> {
  const current = cleanSemver(currentVersion);
  if (current.length === 0) {
    return;
  }
  const rawSeen = await SecureStore.getString(RELEASE_NOTES_SEEN_KEY, '');
  if (rawSeen.length > 0 && cleanSemver(rawSeen).length > 0) {
    return;
  }
  await SecureStore.putString(RELEASE_NOTES_SEEN_KEY, current);
}

/**
 * RN `checkMobileReleaseNotes`：
 * - 全新安装（无 seen 且无既有身份）：静默记录当前版本，不弹；
 * - 升级（有身份无 seen，或 seen < current）：只弹当前版本一次；
 * - 同版本 / 仅 build 元数据变化 / 降级：静默，不回退 seen；
 * - 落盘失败：保持未见，下次再试。
 */
export async function checkMobileReleaseNotes(currentVersion: string, hadExistingIdentity: boolean,
  releases: ReleaseNotesEntry[] = releaseNotesData()): Promise<ReleaseNotesCheckResult> {
  const result = new ReleaseNotesCheckResult();
  const current = cleanSemver(currentVersion);
  if (current.length === 0) {
    return result;
  }
  result.current = current;
  const rawSeen = await SecureStore.getString(RELEASE_NOTES_SEEN_KEY, '');
  const lastSeen = rawSeen.length > 0 ? cleanSemver(rawSeen) : '';

  if (lastSeen.length === 0 && !hadExistingIdentity) {
    await SecureStore.putString(RELEASE_NOTES_SEEN_KEY, current);
    return result;
  }
  if (lastSeen.length > 0 && compareSemver(current, lastSeen) <= 0) {
    return result;
  }
  const versions = pendingReleaseVersions(current, lastSeen, releases);
  if (versions.length === 0) {
    await SecureStore.putString(RELEASE_NOTES_SEEN_KEY, current);
    return result;
  }
  try {
    await SecureStore.putString(RELEASE_NOTES_SEEN_KEY, current);
  } catch (error) {
    return result;
  }
  result.show = true;
  result.versions = versions;
  return result;
}
