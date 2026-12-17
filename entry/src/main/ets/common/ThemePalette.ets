// 多主题色板引擎（T048）—— 1:1 移植 RN v0.4.12 的
// `ds-bot/src/shared/theme-palette.js`（114 行）+ `mobile/src/ui/tokens-core.ts`
// 的 `palette(dark, {theme, accent, themes})`。
//
// 语义要点（与桌面端同一套规则，手机不会漂移）：
// - 内置 5 套主题（deepseek/mono/paper/moonlight/fei），每套 light/dark 各 8 色；
// - 团队自带主题在 `prefs.themes` 里以 `my-…` 命名，经 `cleanTheme` 校验（8 色须
//   #rrggbb）后并入，不合规则者剔除（回退 deepseek）；
// - accent：团队选的主色（`prefs.accent`），dark 下按预设色的暗档取值（`darkAccent`），
//   没选则用主题自带 accent；
// - 由 8 色 `derivePaletteTokens` 推出 ink/ink2/ink3/line/hover/accentInk… 一套 token，
//   手机读成 `Palette`。
//
// 平台映射（D-072）：RN 的 `Palette` 是 24 字段新形状；本工程既有的 `common/Theme.ets`
// `Palette` 是全 UI 在用的 30+ 字段旧形状。为不破坏全部调用点，`themedPalette()`
// 把新 token 映射回旧字段（见 `applyTokens`），未覆盖的旧专有字段沿用基础明暗板推导。

import { Palette } from './Theme';

// ---------------------------------------------------------------- 类型

/** 一套主题某一模式的 8 色（RN `ThemeMode`）。 */
export class ThemeModeColors {
  bg: string = '#ffffff';
  sidebar: string = '#f7f7f7';
  bubble: string = '#eeeeee';
  card: string = '#ffffff';
  text: string = '#141414';
  user: string = '#070707';
  userText: string = '#fcfcfc';
  accent: string = '#4d6bfe';
}

/** 一套主题（RN `ThemeEntry`：label + light + dark）。 */
export class ThemeEntry {
  label: string = '';
  light: ThemeModeColors = new ThemeModeColors();
  dark: ThemeModeColors = new ThemeModeColors();
  /** 团队自带主题（`my-…`）标记；内置为 false。 */
  own: boolean = false;
}

/** 由 8 色推出的逻辑 token（RN `derivePaletteTokens` 的返回）。 */
export class DerivedTokens {
  ink: string = '';
  ink2: string = '';
  ink3: string = '';
  bubble: string = '';
  sidebar: string = '';
  main: string = '';
  card: string = '';
  line: string = '';
  line2: string = '';
  hover: string = '';
  active: string = '';
  accent: string = '';
  accentInk: string = '';
  user: string = '';
  userInk: string = '';
  tagBg: string = '';
  tagInk: string = '';
  warn: string = '';
}

// ---------------------------------------------------------------- 颜色工具

const DARK_INK: string = '#141414';

/** RN `isHex`：`#rrggbb`。 */
export function isHexColor(value: string): boolean {
  return /^#[0-9a-f]{6}$/i.test(value);
}

function channelOf(value: number): number {
  const c = value / 255;
  return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
}

/** RN `luminance`（`inks.js`）。 */
export function luminanceOf(hex: string): number {
  const r = parseInt(hex.substring(1, 3), 16);
  const g = parseInt(hex.substring(3, 5), 16);
  const b = parseInt(hex.substring(5, 7), 16);
  return 0.2126 * channelOf(r) + 0.7152 * channelOf(g) + 0.0722 * channelOf(b);
}

/** RN `appearance.js:contrast`。 */
export function contrastOf(a: string, b: string): number {
  const la = luminanceOf(a);
  const lb = luminanceOf(b);
  const hi = la >= lb ? la : lb;
  const lo = la >= lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/** RN `rgba`：`#rrggbb` + alpha → `rgba(r,g,b,a)`。 */
export function rgba(hex: string, alpha: number): string {
  const r = parseInt(hex.substring(1, 3), 16);
  const g = parseInt(hex.substring(3, 5), 16);
  const b = parseInt(hex.substring(5, 7), 16);
  return `rgba(${r},${g},${b},${alpha})`;
}

/**
 * RN `theme-palette.js:accentInk`：白字读得清（≥4.2:1）就用白，亮主色才落近黑。
 */
export function accentInkOf(accent: string): string {
  if (contrastOf('#ffffff', accent) >= 4.2) {
    return '#ffffff';
  }
  const la = luminanceOf(accent);
  return (la + 0.05) * (la + 0.05) > 1.05 * (luminanceOf(DARK_INK) + 0.05) ? DARK_INK : '#ffffff';
}

// ---------------------------------------------------------------- accent 预设色

// RN `links.js` 的 ACCENT_INKS 与对应 INKS 明暗两档（仅这七个预设参与 accent 归一）。
const ACCENT_IDS: string[] = ['deepseek', 'charcoal', 'graphite', 'rose', 'sky', 'tangerine', 'cobalt'];
const ACCENT_LIGHT: string[] = ['#4D6BFE', '#141416', '#2D2D2D', '#EC2F6B', '#0AA8D6', '#FF6900', '#082DFF'];
const ACCENT_DARK: string[] = ['#6A84FF', '#F1F2F4', '#D6D6DA', '#FF5A7A', '#2EE6E0', '#FF8A2E', '#5C78FF'];

/** RN `darkAccent`：预设主色暗档按明档反查；自定义色明暗相同。 */
export function darkAccent(accent: string): string {
  const lower = accent.toLowerCase();
  for (let i = 0; i < ACCENT_IDS.length; i += 1) {
    if (ACCENT_LIGHT[i].toLowerCase() === lower) {
      return ACCENT_DARK[i];
    }
  }
  return accent;
}

/** RN `accentIn`：当前模式显示的主色（团队选了用团队的，否则主题自带）。 */
export function accentIn(theme: ThemeEntry, modeName: string, accent: string): string {
  const chosen = modeName === 'dark' ? darkAccent(accent) : accent;
  if (chosen.length > 0) {
    return chosen;
  }
  return modeName === 'dark' ? theme.dark.accent : theme.light.accent;
}

// ---------------------------------------------------------------- 推导 token

/** RN `derivePaletteTokens`：一套模式 8 色 + dark + accent → 逻辑 token。 */
export function derivePaletteTokens(mode: ThemeModeColors, dark: boolean, accent: string): DerivedTokens {
  const t = new DerivedTokens();
  t.ink = mode.text;
  t.ink2 = rgba(mode.text, 0.6);
  t.ink3 = rgba(mode.text, 0.36);
  t.bubble = mode.bubble;
  t.sidebar = mode.sidebar;
  t.main = mode.bg;
  t.card = mode.card;
  t.line = rgba(mode.text, 0.08);
  t.line2 = rgba(mode.text, 0.15);
  // 注意：RN 源码里 hover/active 的 alpha 字面量写成 `.09` / `.12`（无前导 0），
  // ArkUI 的颜色解析不接受这种写法，会回落成透明（分段控件轨道整条消失）。
  // 这里统一走 rgba() 生成规范格式 `rgba(r,g,b,0.09)`。
  t.hover = dark ? rgba('#a0a0a0', 0.12) : rgba('#777777', 0.09);
  t.active = dark ? rgba('#a0a0a0', 0.2) : rgba('#777777', 0.17);
  t.accent = accent;
  t.accentInk = accentInkOf(accent);
  t.user = mode.user;
  t.userInk = mode.userText;
  t.tagBg = rgba(mode.text, dark ? 0.09 : 0.06);
  t.tagInk = rgba(mode.text, 0.58);
  t.warn = dark ? '#f0b84a' : '#8a5a00';
  return t;
}

// ---------------------------------------------------------------- 主题解析

function modeColors(bg: string, sidebar: string, bubble: string, card: string, text: string,
  user: string, userText: string, accent: string): ThemeModeColors {
  const m = new ThemeModeColors();
  m.bg = bg;
  m.sidebar = sidebar;
  m.bubble = bubble;
  m.card = card;
  m.text = text;
  m.user = user;
  m.userText = userText;
  m.accent = accent;
  return m;
}

function entry(label: string, light: ThemeModeColors, dark: ThemeModeColors): ThemeEntry {
  const e = new ThemeEntry();
  e.label = label;
  e.light = light;
  e.dark = dark;
  return e;
}

/** RN `BUILT_IN_THEMES`（5 套 × light/dark × 8 色，逐字对齐）。 */
export function builtInThemes(): Map<string, ThemeEntry> {
  const out: Map<string, ThemeEntry> = new Map<string, ThemeEntry>();
  out.set('deepseek', entry('DeepSeek',
    modeColors('#fcfcfc', '#f7f7f7', '#eeeeee', '#ffffff', '#141414', '#070707', '#fcfcfc', '#4d6bfe'),
    modeColors('#141414', '#1b1b1b', '#262626', '#1f1f1f', '#f2f2f2', '#f2f2f2', '#141414', '#4d6bfe')));
  out.set('mono', entry('Mono',
    modeColors('#ffffff', '#f9f9f9', '#f0f0f0', '#ffffff', '#0d0d0d', '#0d0d0d', '#ffffff', '#0d0d0d'),
    modeColors('#0f0f0f', '#171717', '#242424', '#1c1c1c', '#f4f4f4', '#f4f4f4', '#0f0f0f', '#f4f4f4')));
  out.set('paper', entry('Paper',
    modeColors('#faf9f5', '#f3f0e8', '#ebe7dc', '#ffffff', '#1f1e1b', '#2b2a26', '#faf9f5', '#d97757'),
    modeColors('#1f1e1b', '#262521', '#34322d', '#2a2925', '#f3f0e8', '#f3f0e8', '#1f1e1b', '#e08a6d')));
  out.set('moonlight', entry('Moonlight',
    modeColors('#f7f9fc', '#eef2f8', '#e5ebf5', '#ffffff', '#121826', '#1e3a8a', '#ffffff', '#1e86ff'),
    modeColors('#0b1020', '#10172a', '#1a2340', '#141c33', '#e8edf7', '#3b6fd8', '#ffffff', '#4f9dff')));
  out.set('fei', entry('Fei',
    modeColors('#faf6ee', '#f3ede2', '#efe8db', '#fdfbf7', '#211f1b', '#e2eeec', '#163f46', '#1e8294'),
    modeColors('#1d1c19', '#23221e', '#2d2b26', '#27251f', '#f2ede3', '#1f4a51', '#e6f1f0', '#3fa9ba')));
  return out;
}

/** RN `USER_THEME` / `MAX_USER_THEMES`。 */
const USER_THEME = /^my-[a-z0-9-]{1,28}$/;
const THEME_KEYS: string[] = ['bg', 'sidebar', 'bubble', 'card', 'text', 'user', 'userText', 'accent'];

function readStr(record: Record<string, Object>, key: string): string {
  const value = record[key];
  return typeof value === 'string' ? value as string : '';
}

function colorAt(record: Record<string, Object>, key: string): string {
  return readStr(record, key);
}

/**
 * RN `cleanTheme`（`appearance.js`）：校验一套团队主题——`label` 非空（≤40），light/dark
 * 各 8 色须 `#rrggbb`；不合法返回 `undefined`（RN `refuse` 抛错 → resolveThemes catch 剔除）。
 */
export function cleanTheme(raw: Object): ThemeEntry | undefined {
  if (raw === null || raw === undefined || typeof raw !== 'object' || Array.isArray(raw)) {
    return undefined;
  }
  const root = raw as Record<string, Object>;
  const label = readStr(root, 'label').trim();
  if (label.length === 0) {
    return undefined;
  }
  const e = new ThemeEntry();
  e.label = label.length > 40 ? label.substring(0, 40) : label;
  e.own = true;
  const lightRaw = root['light'];
  const darkRaw = root['dark'];
  if (lightRaw === undefined || darkRaw === undefined ||
    typeof lightRaw !== 'object' || typeof darkRaw !== 'object' ||
    lightRaw === null || darkRaw === null) {
    return undefined;
  }
  const lightRec = lightRaw as Record<string, Object>;
  const darkRec = darkRaw as Record<string, Object>;
  if (!fillMode(lightRec, e.light) || !fillMode(darkRec, e.dark)) {
    return undefined;
  }
  return e;
}

function fillMode(record: Record<string, Object>, target: ThemeModeColors): boolean {
  const values: string[] = [];
  for (let i = 0; i < THEME_KEYS.length; i += 1) {
    const color = colorAt(record, THEME_KEYS[i]);
    if (!isHexColor(color)) {
      return false;
    }
    values.push(color.toLowerCase());
  }
  target.bg = values[0];
  target.sidebar = values[1];
  target.bubble = values[2];
  target.card = values[3];
  target.text = values[4];
  target.user = values[5];
  target.userText = values[6];
  target.accent = values[7];
  return true;
}

/**
 * RN `resolveThemes`：内置主题 + 团队自带（`prefs.themes` 里合 `USER_THEME` 且过 cleanTheme）。
 * 不合格的 key 直接不并入（回退默认）。
 */
export function resolveThemes(themes: Record<string, Object> | undefined): Map<string, ThemeEntry> {
  const out = builtInThemes();
  if (themes === undefined) {
    return out;
  }
  const keys = Object.keys(themes);
  for (let i = 0; i < keys.length; i += 1) {
    const id = keys[i];
    if (!USER_THEME.test(id)) {
      continue;
    }
    const cleaned = cleanTheme(themes[id]);
    if (cleaned !== undefined) {
      out.set(id, cleaned);
    }
  }
  return out;
}

// ---------------------------------------------------------------- 落到既有 Palette

/**
 * 把推导 token 映射回既有 `Palette`（D-072）。重叠字段取新 token，旧专有字段以基础
 * 明暗板为底、按语义调整，保证全部既有调用点拿到合理色值。
 */
function applyTokens(t: DerivedTokens, dark: boolean): Palette {
  const p = new Palette();
  p.bg = t.main;
  p.ink = t.ink;
  p.ink2 = t.ink2;
  p.sub = t.ink3;
  p.accent = t.accent;
  p.card = t.card;
  p.home = t.sidebar;
  p.hover = t.hover;
  p.line = t.line;
  p.hair = t.line2;
  p.danger = '#e02135';
  p.ok = '#00c972';
  p.qing = '#00c972';
  p.qingd = t.accent;
  p.qingDecor = t.accent;
  p.xiang = '#ff9800';
  p.xiangd = t.warn;
  p.moxi = t.ink;
  p.moxid = t.ink2;
  p.chipQingBg = t.tagBg;
  p.chipXiangBg = t.tagBg;
  p.tabBg = t.main;
  p.buttonBg = t.card;
  p.swOffBg = t.line2;
  p.swOnBg = t.accent;
  p.stepTrack = t.line2;
  p.stepDone = '#00c972';
  p.stepCur = '#ff9800';
  p.bubbleThem = t.bubble;
  p.bubbleMe = t.user;
  p.codeChip = t.tagBg;
  p.navbarBg = t.card;
  p.divider = t.line2;
  p.avatarText = t.userInk;
  p.avatarInk = t.ink;
  return p;
}

/**
 * RN `palette(dark, {theme, accent, themes})` 的等价入口：给团队主题名 / 主色 / 自带主题
 * 表，产出既有 `Palette`。主题名找不到（或空）回退 `deepseek`。
 */
export function themedPalette(dark: boolean, themeName: string, accent: string,
  themes: Record<string, Object> | undefined): Palette {
  const resolved = resolveThemes(themes);
  const chosen = resolved.get(themeName);
  const theme = chosen !== undefined ? chosen : (resolved.get('deepseek') as ThemeEntry);
  const mode = dark ? theme.dark : theme.light;
  const use = accentIn(theme, dark ? 'dark' : 'light', accent);
  const tokens = derivePaletteTokens(mode, dark, use);
  return applyTokens(tokens, dark);
}
