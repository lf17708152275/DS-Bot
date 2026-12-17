// Deep View DSL 编译器对外门面（对应 RN `deep-view/core-lite.js` + `fence-languages.js`
// 的 mobile 闭包，见 D-084）。
//
// 对外 API（与 RN 同名同语义）：
// - `compileDeepUiLang(source, strict?)` → `{ state, title?, error?, shown?, skeletons? }`
// - `checkShownView(title, view)` → `{ error } | { title, view, interactive }`
// - `isDeepViewFenceLanguage(lang)` / `isDeepViewHtmlFenceLanguage(lang)`
// - `parseDeepUiLang` / `lowerDeepUiLang` 等中间层。
//
// `compileDeepUiLang` 的第三个参数 `owner`（RN 的增量缓存键）未移植：整段源码解析
// 结果与 owner 缓存的流式结果一致，只少了增量优化（D-084）。

import { DvRec, DvVal, asRec, isRec } from './DvTypes';
import { lowerDeepUiLang, Lowered, Problem, Skeleton } from './lang/Lower';
import { createStreamParser, ParseResult, StreamParser } from './lang/Parser';
import { ShownCheck, VIEW_BYTE_LIMIT, checkShownView, validateView, normalizeView, isFormula, ViewCheck } from './core/Views';

export { VIEW_BYTE_LIMIT, checkShownView, validateView, normalizeView, isFormula, ShownCheck, ViewCheck };
export { Lowered, Problem, Skeleton };
export { parseExpressionChecked } from './lang/Expressions';
export { literalValue } from './lang/Ast';

/** RN `LANG_SOURCE_MAX_CHARS = VIEW_BYTE_LIMIT * 4`。 */
export const LANG_SOURCE_MAX_CHARS: number = VIEW_BYTE_LIMIT * 4;

/** `parseDeepUiLang` 的结果（RN `createStreamParser().set(source, strict)`）。 */
export function parseDeepUiLang(source: string, strict: boolean = false): ParseResult {
  const parser: StreamParser = createStreamParser();
  return parser.set(source, strict);
}

/** `compileDeepUiLang` 的结果：`state` 为 `complete | partial | invalid`。 */
export class Compiled {
  state: string = 'partial';
  title: string = '';
  error: string = '';
  shown: DvRec | undefined = undefined;
  interactive: boolean = false;
  skeletons: Skeleton[] = [];
}

function uniqueProblems(problems: Problem[]): Problem[] {
  const seen = new Set<string>();
  const out: Problem[] = [];
  for (let i = 0; i < problems.length; i += 1) {
    const problem = problems[i];
    const key = `${problem.line}: ${problem.message}`;
    if (seen.has(key)) {
      continue;
    }
    seen.add(key);
    out.push(problem);
  }
  return out;
}

function finalizeCompiled(parse: ParseResult, strict: boolean): Compiled {
  const lowered: Lowered = lowerDeepUiLang(parse, !strict);
  const problems = uniqueProblems(lowered.errors);
  const messages: string[] = [];
  for (let i = 0; i < problems.length; i += 1) {
    messages.push(`${problems[i].message} (line ${problems[i].line})`);
  }
  const message = messages.join('; ');
  const out = new Compiled();
  if (lowered.view === undefined) {
    if (strict) {
      out.state = 'invalid';
      out.error = message === '' ? 'no root statement' : message;
      return out;
    }
    out.state = 'partial';
    out.title = lowered.title === undefined ? '' : lowered.title;
    return out;
  }
  const checked: ShownCheck = checkShownView(lowered.title, lowered.view);
  if (checked.error !== '') {
    if (strict) {
      out.state = 'invalid';
      out.error = message === '' ? checked.error : `${message}; ${checked.error}`;
      return out;
    }
    out.state = 'partial';
    out.title = lowered.title === undefined ? '' : lowered.title;
    return out;
  }
  if (strict) {
    if (problems.length > 0) {
      out.state = 'invalid';
      out.error = message;
      return out;
    }
    out.state = 'complete';
    out.title = checked.title;
    out.shown = checked.view;
    out.interactive = checked.interactive;
    return out;
  }
  if (problems.length > 0 || lowered.unresolved.length > 0 || lowered.incomplete) {
    out.state = 'partial';
    out.shown = checked.view;
    out.title = checked.title;
    out.interactive = checked.interactive;
    out.skeletons = lowered.skeletons;
    return out;
  }
  out.state = 'complete';
  out.title = checked.title;
  out.shown = checked.view;
  out.interactive = checked.interactive;
  return out;
}

/**
 * RN `compileDeepUiLang(source, strict, owner)`。`strict = true` 时任何问题都判
 * `invalid`；否则返回 `partial`（可能带 `shown` 与骨架占位）。
 */
export function compileDeepUiLang(source: string, strict: boolean = false): Compiled {
  if (source.length > LANG_SOURCE_MAX_CHARS) {
    const out = new Compiled();
    if (strict) {
      out.state = 'invalid';
      out.error = `Deep View Lang source exceeds limit of ${LANG_SOURCE_MAX_CHARS} characters`;
    } else {
      out.state = 'partial';
    }
    return out;
  }
  return finalizeCompiled(parseDeepUiLang(source, strict), strict);
}

// ------------------------------------------------------------------ fence 语言

export const DEEP_VIEW_FENCE_LANGUAGES: string[] = [
  'deepui',
  'deep-ui',
  'deep_ui',
  'deepview',
  'deep-view',
  'deep_view',
  'deepui-lang',
];

export const DEEP_VIEW_HTML_FENCE_LANGUAGES: string[] = ['deepui-html'];

function isSpaceChar(ch: string): boolean {
  return ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r' || ch === '\f' || ch === '\v';
}

function startsWithAt(text: string, at: number, word: string): boolean {
  if (at + word.length > text.length) {
    return false;
  }
  return text.substring(at, at + word.length).toLowerCase() === word;
}

/**
 * RN `isDeepViewFenceLanguage`（`fence-languages.js` 的正则）：
 * `^deep[-_\s]*(?:ui|view)(?:[-_\s]?lang)?(?:\s|$)`，不区分大小写。
 * ArkTS 的 RegExp 对非捕获组行为不稳，这里手写等价扫描。
 */
export function isDeepViewFenceLanguage(language: string): boolean {
  const text = language.trim();
  if (!startsWithAt(text, 0, 'deep')) {
    return false;
  }
  let at = 4;
  while (at < text.length && (text.charAt(at) === '-' || text.charAt(at) === '_' || isSpaceChar(text.charAt(at)))) {
    at += 1;
  }
  if (startsWithAt(text, at, 'ui')) {
    at += 2;
  } else if (startsWithAt(text, at, 'view')) {
    at += 4;
  } else {
    return false;
  }
  const save = at;
  if (at < text.length && (text.charAt(at) === '-' || text.charAt(at) === '_' || isSpaceChar(text.charAt(at)))) {
    at += 1;
  }
  if (startsWithAt(text, at, 'lang')) {
    at += 4;
  } else {
    at = save;
  }
  return at === text.length || isSpaceChar(text.charAt(at));
}

/** RN `isDeepViewHtmlFenceLanguage`。 */
export function isDeepViewHtmlFenceLanguage(language: string): boolean {
  return DEEP_VIEW_HTML_FENCE_LANGUAGES.indexOf(language.trim().toLowerCase()) >= 0;
}

/** `compileMobileDeepViewFence` 的结果：`ok` 为 false 时按普通代码块渲染。 */
export class FenceResult {
  ok: boolean = false;
  title: string = '';
  view: DvRec | undefined = undefined;
}

/**
 * RN `markdown.tsx:compileMobileDeepViewFence`：
 * 1. 空内容 → 失败；
 * 2. `{...}` JSON 载荷：有 `view` 字段就校验它，否则校验整个载荷；
 * 3. 其余按 DSL `compileDeepUiLang(raw, true)`，只有 `complete` 才算成功。
 */
export function compileDeepViewFence(raw: string): FenceResult {
  const out = new FenceResult();
  const trimmed = raw.trim();
  if (trimmed === '') {
    return out;
  }
  if (trimmed.startsWith('{')) {
    let payload: DvVal = null;
    try {
      const parsed: Object = JSON.parse(trimmed);
      payload = parsed;
    } catch (error) {
      return out;
    }
    if (!isRec(payload)) {
      return out;
    }
    const rec = asRec(payload);
    const hasView = rec['view'] !== undefined;
    const titleValue = hasView ? rec['title'] : undefined;
    const title = typeof titleValue === 'string' ? titleValue as string : undefined;
    const sent: DvVal = hasView ? rec['view'] : rec;
    const checked: ShownCheck = checkShownView(title, sent);
    if (checked.error !== '') {
      return out;
    }
    out.ok = true;
    out.title = checked.title;
    out.view = checked.view;
    return out;
  }
  const compiled = compileDeepUiLang(raw, true);
  if (compiled.state !== 'complete' || compiled.shown === undefined) {
    return out;
  }
  out.ok = true;
  out.title = compiled.title;
  out.view = compiled.shown;
  return out;
}
