// @ 提及与 / 指令选择 —— 1:1 移植 RN v0.4.14 `mobile/src/screens/chat/composer-picker.ts`。
//
// 上游 625 行里绝大部分是纯逻辑（含 855 行测试），这里按「纯函数」落地，
// `view/Composer.ets` 只做面板渲染。函数与上游一一对应，平台差异见 04 台账 D-089。

import { Bot, CapabilityItem } from './Models';

/** 群聊「所有人」词表（上游 `ROOM_ALL_WORDS`）。 */
export const ROOM_ALL_WORDS: string[] = ['all', 'everyone', '所有人', '全体'];

const TRAILING_ASCII_TOKEN_CHAR: RegExp = /[A-Za-z0-9_-]/;

export const TRIGGER_KIND_MENTION: string = 'mention';
export const TRIGGER_KIND_COMMAND: string = 'command';

// ------------------------------------------------------------ 数据结构

export class ComposerTrigger {
  kind: string = '';
  start: number = 0;
  end: number = 0;
  query: string = '';
}

/** 候选行（提及与指令共用一份超集，`kind` 判别，避免联合类型）。 */
export class ComposerPickerItem {
  key: string = '';
  kind: string = '';
  label: string = '';
  description: string = '';
  insertText: string = '';
  command: string = '';
  badge: string = '';
  everyone: boolean = false;
  botId: string = '';
  botName: string = '';
  botRole: string = '';
  botShape: string = '';
  botColor: string = '';
  botImage: string = '';
  aliases: string[] = [];
}

export class EditResult {
  text: string = '';
  caret: number = 0;
}

export class TextSpan {
  start: number = 0;
  end: number = 0;
}

export class MentionSpan {
  start: number = 0;
  end: number = 0;
  name: string = '';
  everyone: boolean = false;
}

class RankedMention {
  rank: number = 0;
  item: ComposerPickerItem = new ComposerPickerItem();
}

class RankedSlash {
  rank: number = -1;
  item: ComposerPickerItem = new ComposerPickerItem();
}

/** 选择器上下文：由 ChatPage 从 TeamState 算好后传入，纯逻辑层不依赖 TeamStore。 */
export class ComposerContext {
  chatKind: string = 'bot';
  botId: string = '';
  roomId: string = '';
  roomMembers: string[] = [];
  bots: Bot[] = [];
  capabilities: CapabilityItem[] = [];
  canSide: boolean = false;
  canSchedules: boolean = false;
  canDetails: boolean = false;
  canMemory: boolean = false;
  everyoneLabel: string = '所有人';
  sideLabel: string = '旁聊';
  sideDesc: string = 'Ask without interrupting';
  scheduleLabel: string = '定时任务';
  scheduleDesc: string = '打开当前对话的定时任务';
  detailsLabel: string = '详情';
  detailsDesc: string = 'View conversation details';
  memoryLabel: string = '记忆';
  memoryDesc: string = '查看和编辑已保存的记忆';
  skillBadge: string = '技能';
}

/** 本地 `/` 指令（`kind` 判别；`error` 带文案）。 */
export class LocalSlashAction {
  kind: string = '';
  text: string = '';
  message: string = '';
}

export class LocalSlashErrors {
  sidePrivateOnly: string = '旁聊仅支持在 Bot 私聊中使用。';
  sideNoAttachments: string = '/side 不支持发送附件。';
  sideNeedsQuestion: string = '请在 /side 后面输入问题。';
  commandUnavailable: (command: string) => string =
    (command: string): string => command + ' 在当前对话中不可用。';
  commandNoAttachments: (command: string) => string =
    (command: string): string => command + ' 不支持发送附件。';
  commandNoArgs: (command: string) => string =
    (command: string): string => command + ' 不接受额外参数。';
}

// ------------------------------------------------------------ literal / mention spans

function isWordAscii(c: number): boolean {
  return (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c === 95 || c === 45;
}

function isGoesOnAt(text: string, pos: number): boolean {
  if (pos >= text.length) {
    return false;
  }
  const c = text.charCodeAt(pos);
  if (isWordAscii(c) || c === 47 || c === 92) {
    return true;
  }
  if (c === 46 && pos + 1 < text.length) {
    return isWordAscii(text.charCodeAt(pos + 1));
  }
  return false;
}

function isAddressBefore(c: number): boolean {
  return (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c === 95 || c === 46 || c === 47;
}

class FenceLead {
  openQuotes: number = 0;
  maxCloseSpaces: number = 3;
}

function parseFenceLead(value: string, lineStart: number, fencePos: number): FenceLead | undefined {
  let i = lineStart;
  let openQuotes = 0;
  let afterLastQuote = lineStart;
  let hasListMarker = false;
  let sp = 0;
  while (i < fencePos && value.charCodeAt(i) === 32 && sp < 3) {
    i += 1;
    sp += 1;
  }
  while (i < fencePos) {
    const c = value.charCodeAt(i);
    if (c === 62) {
      openQuotes += 1;
      i += 1;
      if (i < fencePos && value.charCodeAt(i) === 32) {
        i += 1;
      }
      afterLastQuote = i;
      hasListMarker = false;
    } else if (c === 45 || c === 42 || c === 43) {
      i += 1;
      if (i >= fencePos || value.charCodeAt(i) !== 32) {
        return undefined;
      }
      while (i < fencePos && value.charCodeAt(i) === 32) {
        i += 1;
      }
      hasListMarker = true;
      continue;
    } else if (c >= 48 && c <= 57) {
      let d = 0;
      while (i < fencePos && value.charCodeAt(i) >= 48 && value.charCodeAt(i) <= 57 && d < 9) {
        i += 1;
        d += 1;
      }
      if (i >= fencePos || (value.charCodeAt(i) !== 46 && value.charCodeAt(i) !== 41)) {
        return undefined;
      }
      i += 1;
      if (i >= fencePos || value.charCodeAt(i) !== 32) {
        return undefined;
      }
      while (i < fencePos && value.charCodeAt(i) === 32) {
        i += 1;
      }
      hasListMarker = true;
      continue;
    } else {
      return undefined;
    }
    let leadSp = 0;
    while (i < fencePos && value.charCodeAt(i) === 32 && leadSp < 3) {
      i += 1;
      leadSp += 1;
    }
  }
  const lead = new FenceLead();
  lead.openQuotes = openQuotes;
  lead.maxCloseSpaces = hasListMarker ? (fencePos - afterLastQuote) + 3 : 3;
  return lead;
}

function pushSpan(spans: TextSpan[], start: number, end: number): void {
  while (spans.length > 0 && spans[spans.length - 1].start >= start) {
    spans.pop();
  }
  const span = new TextSpan();
  span.start = start;
  span.end = end;
  spans.push(span);
}

/** 代码段 / 围栏 / Markdown 链接 = 字面文本（上游 `literalSpans` 的等价实现）。 */
export function literalSpans(text: string): TextSpan[] {
  const value = text !== undefined && text !== null ? text : '';
  if (value.length === 0) {
    return [];
  }
  const hasLink = value.indexOf('](') !== -1 || value.indexOf('][') !== -1;
  if (value.indexOf('`') === -1 && value.indexOf('~') === -1 && !hasLink) {
    return [];
  }
  const spans: TextSpan[] = [];
  const len = value.length;

  const matchFenceLine = (lineStart: number, contentEnd: number): TextSpan | undefined => {
    let s = lineStart;
    while (s < contentEnd) {
      const c = value.charCodeAt(s);
      if (c === 96 || c === 126) {
        break;
      }
      s += 1;
    }
    if (s >= contentEnd) {
      return undefined;
    }
    const fenceChar = value.charCodeAt(s);
    if (s + 2 >= contentEnd || value.charCodeAt(s + 1) !== fenceChar || value.charCodeAt(s + 2) !== fenceChar) {
      return undefined;
    }
    const lead = parseFenceLead(value, lineStart, s);
    if (lead === undefined) {
      return undefined;
    }
    let run = 3;
    while (s + run < contentEnd && value.charCodeAt(s + run) === fenceChar) {
      run += 1;
    }
    if (fenceChar === 96) {
      for (let j = s + run; j < contentEnd; j += 1) {
        if (value.charCodeAt(j) === 96) {
          return undefined;
        }
      }
    }
    let j = contentEnd;
    while (j < len && value.charCodeAt(j) !== 10) {
      j += 1;
    }
    let prevLineEnd = contentEnd;
    let closeEnd = len;
    while (j < len) {
      if (value.charCodeAt(j) === 10) {
        j += 1;
      }
      let cPos = j;
      let matchedQuotes = 0;
      while (matchedQuotes < lead.openQuotes) {
        let qsp = 0;
        while (cPos < len && value.charCodeAt(cPos) === 32 && qsp < 3) {
          cPos += 1;
          qsp += 1;
        }
        if (cPos < len && value.charCodeAt(cPos) === 62) {
          cPos += 1;
          if (cPos < len && value.charCodeAt(cPos) === 32) {
            cPos += 1;
          }
          matchedQuotes += 1;
        } else {
          break;
        }
      }
      if (matchedQuotes < lead.openQuotes) {
        closeEnd = prevLineEnd;
        break;
      }
      let sp = 0;
      while (cPos < len && value.charCodeAt(cPos) === 32 && sp < lead.maxCloseSpaces) {
        cPos += 1;
        sp += 1;
      }
      let closeRun = 0;
      while (cPos + closeRun < len && value.charCodeAt(cPos + closeRun) === fenceChar) {
        closeRun += 1;
      }
      if (closeRun >= run) {
        let k = cPos + closeRun;
        while (k < len && (value.charCodeAt(k) === 32 || value.charCodeAt(k) === 9 || value.charCodeAt(k) === 13)) {
          k += 1;
        }
        if (k === len || value.charCodeAt(k) === 10) {
          closeEnd = k;
          break;
        }
      }
      while (j < len && value.charCodeAt(j) !== 10) {
        j += 1;
      }
      prevLineEnd = j > 0 && value.charCodeAt(j - 1) === 13 ? j - 1 : j;
    }
    const span = new TextSpan();
    span.start = s;
    span.end = closeEnd;
    return span;
  };

  const matchLinkAfter = (pos: number, lineEnd: number): number => {
    if (pos >= lineEnd) {
      return -1;
    }
    const next = value.charCodeAt(pos);
    if (next === 40) {
      let k = pos + 1;
      let depth = 1;
      while (k < lineEnd && depth > 0) {
        const c = value.charCodeAt(k);
        if (c === 92 && k + 1 < lineEnd) {
          k += 2;
          continue;
        }
        if (c === 40) {
          depth += 1;
          if (depth > 33) {
            return -1;
          }
        } else if (c === 41) {
          depth -= 1;
        }
        k += 1;
      }
      return depth === 0 ? k : -1;
    }
    if (next === 91) {
      let k = pos + 1;
      while (k < lineEnd) {
        const c = value.charCodeAt(k);
        if (c === 91) {
          return -1;
        }
        if (c === 92 && k + 1 < lineEnd) {
          k += 2;
          continue;
        }
        if (c === 93) {
          return k + 1;
        }
        k += 1;
      }
      return -1;
    }
    return -1;
  };

  let i = 0;
  while (i < len) {
    let lineEnd = value.indexOf('\n', i);
    if (lineEnd === -1) {
      lineEnd = len;
    }
    const contentEnd = lineEnd > i && value.charCodeAt(lineEnd - 1) === 13 ? lineEnd - 1 : lineEnd;
    const fence = matchFenceLine(i, contentEnd);
    if (fence !== undefined) {
      pushSpan(spans, fence.start, fence.end);
      i = fence.end < len && value.charCodeAt(fence.end) === 10 ? fence.end + 1 : fence.end;
      continue;
    }
    const bracketStack: number[] = [];
    let p = i;
    while (p < contentEnd) {
      const c = value.charCodeAt(p);
      if (c === 92 && p + 1 < contentEnd) {
        p += 2;
        continue;
      }
      if (c === 96) {
        let run = 0;
        while (p + run < contentEnd && value.charCodeAt(p + run) === 96) {
          run += 1;
        }
        let q = p + run;
        let close = -1;
        while (q < contentEnd) {
          if (value.charCodeAt(q) === 96) {
            let r = 0;
            while (q + r < contentEnd && value.charCodeAt(q + r) === 96) {
              r += 1;
            }
            if (r === run) {
              close = q + r;
              break;
            }
            q += r;
          } else {
            q += 1;
          }
        }
        if (close !== -1) {
          pushSpan(spans, p, close);
          p = close;
          continue;
        }
        p += run;
        continue;
      }
      if (hasLink) {
        if (c === 91) {
          bracketStack.push(p);
          p += 1;
          continue;
        }
        if (c === 93 && bracketStack.length > 0) {
          const open = bracketStack.pop();
          const linkEnd = open === undefined ? -1 : matchLinkAfter(p + 1, contentEnd);
          if (linkEnd !== -1) {
            pushSpan(spans, open !== undefined ? open : p, linkEnd);
            p = linkEnd;
            continue;
          }
          p += 1;
          continue;
        }
      }
      p += 1;
    }
    i = lineEnd < len ? lineEnd + 1 : len;
  }
  return spans;
}

function asciiLower(c: number): number {
  return c >= 65 && c <= 90 ? c + 32 : c;
}

function fitsAtLower(text: string, at: number, lower: string, len: number, first: number): boolean {
  if (at + len > text.length) {
    return false;
  }
  const c0 = text.charCodeAt(at);
  if (c0 < 128 && first < 128 && asciiLower(c0) !== first) {
    return false;
  }
  if (isGoesOnAt(text, at + len)) {
    return false;
  }
  return text.substring(at, at + len).toLowerCase() === lower;
}

function overlaps(spans: TextSpan[], start: number, end: number): boolean {
  for (let i = 0; i < spans.length; i += 1) {
    if (start < spans[i].end && spans[i].start < end) {
      return true;
    }
  }
  return false;
}

class NamedEntry {
  name: string = '';
  lower: string = '';
  len: number = 0;
  first: number = 0;
}

/** `@Name` / `@all` 的最长匹配（上游 `mentionSpans`，不含引用标签）。 */
export function mentionSpans(text: string, names: string[]): MentionSpan[] {
  const value = text !== undefined && text !== null ? text : '';
  let at = value.indexOf('@');
  if (at === -1) {
    return [];
  }
  const skip: TextSpan[] = literalSpans(value);
  const byLength: NamedEntry[] = [];
  for (let i = 0; i < names.length; i += 1) {
    const name = names[i];
    if (name === undefined || name.length === 0) {
      continue;
    }
    const entry = new NamedEntry();
    entry.name = name;
    entry.lower = name.toLowerCase();
    entry.len = name.length;
    entry.first = entry.lower.charCodeAt(0);
    byLength.push(entry);
  }
  byLength.sort((a: NamedEntry, b: NamedEntry): number => b.len - a.len);
  const allEntries: NamedEntry[] = [];
  for (let i = 0; i < ROOM_ALL_WORDS.length; i += 1) {
    const word = ROOM_ALL_WORDS[i];
    const entry = new NamedEntry();
    entry.name = word;
    entry.lower = word.toLowerCase();
    entry.len = word.length;
    entry.first = entry.lower.charCodeAt(0);
    allEntries.push(entry);
  }
  const spans: MentionSpan[] = [];
  let skipIdx = 0;
  while (at !== -1) {
    if (at > 0 && isAddressBefore(value.charCodeAt(at - 1))) {
      at = value.indexOf('@', at + 1);
      continue;
    }
    while (skipIdx < skip.length && skip[skipIdx].end <= at) {
      skipIdx += 1;
    }
    if (skipIdx < skip.length && skip[skipIdx].start <= at) {
      at = skip[skipIdx].end - 1;
      at = value.indexOf('@', at + 1);
      continue;
    }
    let matchedName = '';
    for (let i = 0; i < byLength.length; i += 1) {
      const c = byLength[i];
      if (fitsAtLower(value, at + 1, c.lower, c.len, c.first)) {
        matchedName = c.name;
        break;
      }
    }
    let matchedAll = '';
    if (matchedName.length === 0) {
      for (let i = 0; i < allEntries.length; i += 1) {
        const entry = allEntries[i];
        if (fitsAtLower(value, at + 1, entry.lower, entry.len, entry.first)) {
          matchedAll = entry.name;
          break;
        }
      }
    }
    if (matchedName.length === 0 && matchedAll.length === 0) {
      at = value.indexOf('@', at + 1);
      continue;
    }
    const end = at + 1 + (matchedName.length > 0 ? matchedName.length : matchedAll.length);
    const span = new MentionSpan();
    span.start = at;
    span.end = end;
    span.name = matchedName;
    span.everyone = matchedName.length === 0;
    spans.push(span);
    at = value.indexOf('@', end);
  }
  return spans;
}

function insideMentionLiteral(text: string, start: number, end: number): boolean {
  if (start < 0 || start >= text.length) {
    return false;
  }
  const rangeEnd = Math.max(start + 1, end);
  return overlaps(literalSpans(text), start, rangeEnd);
}

// ------------------------------------------------------------ 触发与候选

/** 上游 `mentionCandidates`：群取成员；Bot 私聊取「其他可见 Bot」；Agent 不取。 */
export function mentionCandidates(chatKind: string, botId: string, roomMembers: string[], bots: Bot[]): Bot[] {
  if (chatKind === 'agent') {
    return [];
  }
  const byId = new Map<string, Bot>();
  for (let i = 0; i < bots.length; i += 1) {
    byId.set(bots[i].id, bots[i]);
  }
  if (chatKind === 'room') {
    const result: Bot[] = [];
    for (let i = 0; i < roomMembers.length; i += 1) {
      const entry = byId.get(roomMembers[i]);
      if (entry !== undefined) {
        result.push(entry);
      }
    }
    return result;
  }
  if (chatKind === 'bot') {
    const result: Bot[] = [];
    for (let i = 0; i < bots.length; i += 1) {
      if (bots[i].id !== botId && !bots[i].hidden) {
        result.push(bots[i]);
      }
    }
    return result;
  }
  return [];
}

/** 上游 `activeComposerTrigger`：返回当前光标所在的 `/` 或 `@` token。 */
export function activeComposerTrigger(text: string, caret: number, mentionNames: string[]): ComposerTrigger | undefined {
  if (text === undefined || text === null) {
    return undefined;
  }
  const pos = caret >= 0 && caret <= text.length && Math.floor(caret) === caret ? caret : text.length;
  const before = text.substring(0, pos);

  if (before.startsWith('/')) {
    const query = before.substring(1);
    if (!/\s/.test(query)) {
      let end = pos;
      while (end < text.length && TRAILING_ASCII_TOKEN_CHAR.test(text.charAt(end))) {
        end += 1;
      }
      const trigger = new ComposerTrigger();
      trigger.kind = TRIGGER_KIND_COMMAND;
      trigger.start = 0;
      trigger.end = end;
      trigger.query = query;
      return trigger;
    }
  }

  if (mentionNames.length > 0 && text.indexOf('@') !== -1) {
    const spans = mentionSpans(text, mentionNames);
    for (let i = 0; i < spans.length; i += 1) {
      const span = spans[i];
      if (pos <= span.start || pos > span.end) {
        continue;
      }
      if (insideMentionLiteral(text, span.start, span.end)) {
        continue;
      }
      const charBefore = span.start === 0 ? '' : text.charAt(span.start - 1);
      if (span.start > 0 && !/\s/.test(charBefore)) {
        continue;
      }
      const trigger = new ComposerTrigger();
      trigger.kind = TRIGGER_KIND_MENTION;
      trigger.start = span.start;
      trigger.end = span.end;
      trigger.query = text.substring(span.start + 1, pos);
      return trigger;
    }
  }

  const at = before.lastIndexOf('@');
  if (at >= 0) {
    if (insideMentionLiteral(text, at, Math.max(at + 1, pos))) {
      return undefined;
    }
    const charBefore = at === 0 ? '' : before.charAt(at - 1);
    if (at === 0 || /\s/.test(charBefore)) {
      const query = before.substring(at + 1);
      let fallbackEnd = pos;
      if (mentionNames.length === 0) {
        while (fallbackEnd < text.length && TRAILING_ASCII_TOKEN_CHAR.test(text.charAt(fallbackEnd))) {
          fallbackEnd += 1;
        }
      }
      if (!/[\s@]/.test(query)) {
        return mentionTrigger(at, fallbackEnd, query);
      }
      if (mentionNames.length > 0 && query.indexOf('@') === -1 && !/[\r\n]/.test(query) && !/\s$/.test(query)) {
        const lowerQuery = query.toLowerCase();
        let starts = false;
        for (let i = 0; i < mentionNames.length; i += 1) {
          if (mentionNames[i].toLowerCase().startsWith(lowerQuery)) {
            starts = true;
            break;
          }
        }
        if (starts) {
          return mentionTrigger(at, fallbackEnd, query);
        }
      }
    }
  }
  return undefined;
}

function mentionTrigger(start: number, end: number, query: string): ComposerTrigger {
  const trigger = new ComposerTrigger();
  trigger.kind = TRIGGER_KIND_MENTION;
  trigger.start = start;
  trigger.end = end;
  trigger.query = query;
  return trigger;
}

/** 上游 `applyTriggerText`：替换区间、合并重复空格、返回新光标。 */
export function applyTriggerText(text: string, start: number, end: number, replacement: string): EditResult {
  const s = Math.max(0, Math.min(start, text.length));
  const e = Math.max(s, Math.min(end, text.length));
  const needsTrim = replacement.endsWith(' ') && text.charAt(e) === ' ';
  const after = needsTrim ? text.substring(e + 1) : text.substring(e);
  const result = new EditResult();
  result.text = text.substring(0, s) + replacement + after;
  result.caret = s + replacement.length;
  return result;
}

/** 上游 `applyMentionInsert`：绝不吞掉用户后续文字，必要时回退空格分隔。 */
export function applyMentionInsert(text: string, start: number, end: number, insertText: string,
  mentionNames: string[]): EditResult {
  const s = Math.max(0, Math.min(start, text.length));
  let e = Math.max(s, Math.min(end, text.length));
  const unchanged = new EditResult();
  unchanged.text = text;
  unchanged.caret = e;
  if (insideMentionLiteral(text, s, Math.max(s + 1, e))) {
    return unchanged;
  }
  const trimmedInsert = insertText.trim();
  const pickedName = (trimmedInsert.startsWith('@') ? trimmedInsert.substring(1) : trimmedInsert).toLowerCase();
  if (pickedName.length > 0 && e > s + 1 && e < text.length && TRAILING_ASCII_TOKEN_CHAR.test(text.charAt(e))) {
    let ext = e;
    while (ext < text.length && TRAILING_ASCII_TOKEN_CHAR.test(text.charAt(ext))) {
      ext += 1;
    }
    const fullToken = text.substring(s + 1, ext).toLowerCase();
    let matchesPick = pickedName.indexOf(fullToken) !== -1 || fullToken.indexOf(pickedName) !== -1;
    if (!matchesPick && ROOM_ALL_WORDS.indexOf(pickedName) !== -1) {
      for (let i = 0; i < ROOM_ALL_WORDS.length; i += 1) {
        if (ROOM_ALL_WORDS[i].indexOf(fullToken) !== -1) {
          matchesPick = true;
          break;
        }
      }
    }
    if (matchesPick) {
      e = ext;
    }
  }
  const collapsed = applyTriggerText(text, s, e, insertText);
  if (mentionNames.length === 0) {
    return collapsed;
  }
  const nameEnd = s + trimmedInsert.length;

  const resolvesToPick = (value: string): boolean => {
    const spans = mentionSpans(value, mentionNames);
    let spanEnd = -1;
    for (let i = 0; i < spans.length; i += 1) {
      if (spans[i].start === s) {
        spanEnd = spans[i].end;
        break;
      }
    }
    const expectHostSpan = pickedName.length > 0
      && (ROOM_ALL_WORDS.indexOf(pickedName) !== -1 || containsName(mentionNames, pickedName));
    if (spanEnd === -1) {
      return !expectHostSpan;
    }
    return spanEnd <= nameEnd;
  };
  if (resolvesToPick(collapsed.text)) {
    return collapsed;
  }
  const head = text.substring(0, s) + insertText;
  const tail = text.substring(e);
  const caret = s + insertText.length;
  let longestName = 0;
  for (let i = 0; i < mentionNames.length; i += 1) {
    longestName = Math.max(longestName, mentionNames[i].length);
  }
  let separator = '';
  for (let i = 0; i <= longestName; i += 1) {
    const candidate = head + separator + tail;
    if (resolvesToPick(candidate)) {
      const result = new EditResult();
      result.text = candidate;
      result.caret = caret;
      return result;
    }
    separator += ' ';
  }
  const result = new EditResult();
  result.text = head + tail;
  result.caret = caret;
  return result;
}

function containsName(names: string[], lower: string): boolean {
  for (let i = 0; i < names.length; i += 1) {
    if (names[i].toLowerCase() === lower) {
      return true;
    }
  }
  return false;
}

/** 上游 `estimateCaretAfterEdit`：由文本 diff 同步估算光标。 */
export function estimateCaretAfterEdit(prevText: string, nextText: string, prevCaret: number): number {
  const clampedPrev = Math.max(0, Math.min(prevCaret, prevText.length));
  if (clampedPrev === prevText.length && nextText.startsWith(prevText)) {
    return nextText.length;
  }
  let prefix = 0;
  const maxPrefix = Math.min(prevText.length, nextText.length);
  while (prefix < maxPrefix && prevText.charAt(prefix) === nextText.charAt(prefix)) {
    prefix += 1;
  }
  let suffix = 0;
  const maxSuffix = Math.min(prevText.length - prefix, nextText.length - prefix);
  while (suffix < maxSuffix
    && prevText.charAt(prevText.length - 1 - suffix) === nextText.charAt(nextText.length - 1 - suffix)) {
    suffix += 1;
  }
  return nextText.length - suffix;
}

/** 上游 `buildMentionItems`：成员 + 「所有人」候选，按 query 过滤排序。 */
export function buildMentionItems(ctx: ComposerContext, query: string): ComposerPickerItem[] {
  if (ctx.chatKind === 'agent') {
    return [];
  }
  const needle = query.trim().toLowerCase();
  const candidates = mentionCandidates(ctx.chatKind, ctx.botId, ctx.roomMembers, ctx.bots);
  const matched: RankedMention[] = [];
  for (let i = 0; i < candidates.length; i += 1) {
    const entry = candidates[i];
    const lower = entry.name.toLowerCase();
    if (lower.indexOf(needle) === -1) {
      continue;
    }
    const rank = needle.length === 0 ? 0 : lower === needle ? 0 : lower.startsWith(needle) ? 2 : 4;
    const item = new ComposerPickerItem();
    item.key = 'bot:' + entry.id;
    item.kind = TRIGGER_KIND_MENTION;
    item.botId = entry.id;
    item.botName = entry.name;
    item.botRole = entry.role !== undefined ? entry.role : '';
    if (entry.avatar !== undefined) {
      item.botShape = entry.avatar.shape !== undefined ? entry.avatar.shape : '';
      item.botImage = entry.avatar.image !== undefined ? entry.avatar.image : '';
    }
    if (entry.color !== undefined) {
      item.botColor = entry.color;
    }
    item.label = entry.name;
    item.description = entry.role !== undefined ? entry.role : '';
    item.insertText = '@' + entry.name + ' ';
    const ranked = new RankedMention();
    ranked.rank = rank;
    ranked.item = item;
    matched.push(ranked);
  }

  let everyoneRanked: RankedMention | undefined = undefined;
  if (ctx.chatKind === 'room' && candidates.length > 1) {
    const words: string[] = [ctx.everyoneLabel.toLowerCase()];
    for (let i = 0; i < ROOM_ALL_WORDS.length; i += 1) {
      words.push(ROOM_ALL_WORDS[i].toLowerCase());
    }
    let anyStarts = false;
    for (let i = 0; i < words.length; i += 1) {
      if (words[i].startsWith(needle)) {
        anyStarts = true;
        break;
      }
    }
    if (anyStarts) {
      const labelLower = ctx.everyoneLabel.toLowerCase();
      const everyoneText = ROOM_ALL_WORDS.indexOf(labelLower) !== -1 ? '@' + ctx.everyoneLabel + ' ' : '@everyone ';
      let rank = 5;
      if (needle.length > 0) {
        let exact = false;
        for (let i = 0; i < words.length; i += 1) {
          if (words[i] === needle) {
            exact = true;
            break;
          }
        }
        rank = exact ? 1 : 3;
      }
      const item = new ComposerPickerItem();
      item.key = 'everyone';
      item.kind = TRIGGER_KIND_MENTION;
      item.everyone = true;
      item.label = ctx.everyoneLabel;
      item.description = membersDescription(candidates.length);
      item.insertText = everyoneText;
      everyoneRanked = new RankedMention();
      everyoneRanked.rank = rank;
      everyoneRanked.item = item;
    }
  }

  const ranked: RankedMention[] = matched.slice();
  if (everyoneRanked !== undefined) {
    ranked.push(everyoneRanked);
  }
  if (needle.length > 0) {
    ranked.sort((a: RankedMention, b: RankedMention): number => a.rank - b.rank);
  }
  const items: ComposerPickerItem[] = [];
  for (let i = 0; i < ranked.length; i += 1) {
    items.push(ranked[i].item);
  }
  return items;
}

function membersDescription(count: number): string {
  return count.toString() + ' members';
}

function enabledApprovedSkillNames(ctx: ComposerContext): Set<string> {
  const result = new Set<string>();
  if (ctx.chatKind !== 'bot' && ctx.chatKind !== 'room') {
    return result;
  }
  const capByName = new Map<string, CapabilityItem>();
  for (let i = 0; i < ctx.capabilities.length; i += 1) {
    capByName.set(ctx.capabilities[i].name, ctx.capabilities[i]);
  }
  const enabledNames = new Set<string>();
  const expandNames = (roots: string[], into: Set<string>): void => {
    const seen = new Set<string>();
    const stack: string[] = roots.slice();
    while (stack.length > 0) {
      const name = stack.pop();
      if (name === undefined || seen.has(name)) {
        continue;
      }
      seen.add(name);
      into.add(name);
      const entry = capByName.get(name);
      if (entry !== undefined && entry.kind === 'pack') {
        for (let i = 0; i < entry.items.length; i += 1) {
          stack.push(entry.items[i]);
        }
      }
    }
  };
  if (ctx.chatKind === 'bot') {
    for (let i = 0; i < ctx.bots.length; i += 1) {
      if (ctx.bots[i].id === ctx.botId) {
        expandNames(ctx.bots[i].capabilities, enabledNames);
        break;
      }
    }
  } else {
    const byId = new Map<string, Bot>();
    for (let i = 0; i < ctx.bots.length; i += 1) {
      byId.set(ctx.bots[i].id, ctx.bots[i]);
    }
    for (let i = 0; i < ctx.roomMembers.length; i += 1) {
      const member = byId.get(ctx.roomMembers[i]);
      if (member !== undefined) {
        expandNames(member.capabilities, enabledNames);
      }
    }
  }
  for (let i = 0; i < ctx.capabilities.length; i += 1) {
    const cap = ctx.capabilities[i];
    if (cap.kind !== 'skill' || cap.name.length === 0) {
      continue;
    }
    if (cap.approved === false || cap.status === 'needs-approval') {
      continue;
    }
    if (enabledNames.has(cap.name)) {
      result.add(cap.name.toLowerCase());
    }
  }
  return result;
}

/** 上游 `buildSlashItems`：内置本地指令 + 已启用的技能，按 query 排序。 */
export function buildSlashItems(ctx: ComposerContext, query: string): ComposerPickerItem[] {
  const all: ComposerPickerItem[] = [];
  if (ctx.chatKind === 'bot' && ctx.canSide) {
    all.push(builtinCommand('cmd:side', '/side', ctx.sideLabel, ctx.sideDesc, ['side']));
  }
  if (ctx.chatKind === 'bot' && ctx.canSchedules) {
    all.push(builtinCommand('cmd:scheduled-task', '/scheduled-task', ctx.scheduleLabel, ctx.scheduleDesc,
      ['schedule', 'scheduled-task', 'cron']));
  }
  if ((ctx.chatKind === 'bot' || ctx.chatKind === 'room') && ctx.canDetails) {
    all.push(builtinCommand('cmd:details', '/details', ctx.detailsLabel, ctx.detailsDesc, ['details', 'info']));
  }
  if ((ctx.chatKind === 'bot' || ctx.chatKind === 'room') && ctx.canMemory) {
    all.push(builtinCommand('cmd:memory', '/memory', ctx.memoryLabel, ctx.memoryDesc, ['memory']));
  }
  if (ctx.chatKind === 'bot' || ctx.chatKind === 'room') {
    const enabledSkills = enabledApprovedSkillNames(ctx);
    const seen = new Set<string>();
    for (let i = 0; i < all.length; i += 1) {
      seen.add(all[i].command.toLowerCase());
    }
    for (let i = 0; i < ctx.capabilities.length; i += 1) {
      const cap = ctx.capabilities[i];
      if (cap.kind !== 'skill' || cap.name.length === 0) {
        continue;
      }
      if (!enabledSkills.has(cap.name.toLowerCase())) {
        continue;
      }
      const command = '/' + cap.name;
      if (seen.has(command.toLowerCase())) {
        continue;
      }
      seen.add(command.toLowerCase());
      const item = new ComposerPickerItem();
      item.key = 'skill:' + cap.name;
      item.kind = TRIGGER_KIND_COMMAND;
      item.command = command;
      item.label = cap.name;
      item.description = cap.description;
      item.insertText = command + ' ';
      item.badge = ctx.skillBadge;
      all.push(item);
    }
  }

  const needle = query.trim().toLowerCase();
  if (needle.length === 0) {
    return all;
  }
  const ranked: RankedSlash[] = [];
  for (let i = 0; i < all.length; i += 1) {
    const item = all[i];
    const primary = item.command.substring(1).toLowerCase();
    let rank = -1;
    if (primary === needle) {
      rank = 0;
    } else if (aliasesExact(item.aliases, needle)) {
      rank = 1;
    } else if (primary.startsWith(needle)) {
      rank = 2;
    } else if (aliasesStart(item.aliases, needle)) {
      rank = 3;
    } else if (primary.indexOf(needle) !== -1 || aliasesExact(item.aliases, needle)) {
      rank = 4;
    } else if (item.label.toLowerCase().indexOf(needle) !== -1) {
      rank = 5;
    } else if (item.description.toLowerCase().indexOf(needle) !== -1) {
      rank = 6;
    }
    if (rank >= 0) {
      const entry = new RankedSlash();
      entry.rank = rank;
      entry.item = item;
      ranked.push(entry);
    }
  }
  ranked.sort((a: RankedSlash, b: RankedSlash): number => a.rank - b.rank);
  const result: ComposerPickerItem[] = [];
  for (let i = 0; i < ranked.length; i += 1) {
    result.push(ranked[i].item);
  }
  return result;
}

function aliasesExact(aliases: string[], needle: string): boolean {
  for (let i = 0; i < aliases.length; i += 1) {
    if (aliases[i].toLowerCase() === needle) {
      return true;
    }
  }
  return false;
}

function aliasesStart(aliases: string[], needle: string): boolean {
  for (let i = 0; i < aliases.length; i += 1) {
    if (aliases[i].toLowerCase().startsWith(needle)) {
      return true;
    }
  }
  return false;
}

function builtinCommand(key: string, command: string, label: string, description: string,
  aliases: string[]): ComposerPickerItem {
  const item = new ComposerPickerItem();
  item.key = key;
  item.kind = TRIGGER_KIND_COMMAND;
  item.command = command;
  item.label = label;
  item.description = description;
  item.insertText = command + ' ';
  item.aliases = aliases;
  return item;
}

/** 上游 `composerTriggerKey`：无触发 → 空串（ArkTS 无 null，统一用 undefined）。 */
export function composerTriggerKey(trigger: ComposerTrigger | undefined): string {
  if (trigger === undefined) {
    return '';
  }
  return trigger.kind + ':' + trigger.start;
}

// ------------------------------------------------------------ 本地 / 指令

class SlashLine {
  command: string = '';
  arg: string = '';
}

/** 把一行 `/cmd arg...` 拆成命令与参数（等价上游 `^\/cmd(?:\s+([\s\S]*))?$`）。 */
function splitSlashLine(trimmed: string): SlashLine | undefined {
  if (!trimmed.startsWith('/')) {
    return undefined;
  }
  let i = 1;
  while (i < trimmed.length) {
    const c = trimmed.charCodeAt(i);
    if (c === 32 || c === 9 || c === 10 || c === 13) {
      break;
    }
    i += 1;
  }
  const line = new SlashLine();
  line.command = trimmed.substring(0, i).toLowerCase();
  line.arg = i < trimmed.length ? trimmed.substring(i).trim() : '';
  return line;
}

/** 上游 `parseLocalSlashSubmit`：主机指令返回 undefined（按普通消息发送）。 */
export function parseLocalSlashSubmit(rawText: string, ctx: ComposerContext, hasAttachments: boolean,
  errors: LocalSlashErrors): LocalSlashAction | undefined {
  const trimmed = rawText.trim();
  if (!trimmed.startsWith('/')) {
    return undefined;
  }
  if (ctx.chatKind === 'agent') {
    return undefined;
  }
  const enabledSkills = enabledApprovedSkillNames(ctx);
  const line = splitSlashLine(trimmed);
  if (line === undefined) {
    return undefined;
  }

  if (line.command === '/side') {
    if (ctx.chatKind !== 'bot' || !ctx.canSide) {
      if (enabledSkills.has('side')) {
        return undefined;
      }
      return errorAction(errors.sidePrivateOnly);
    }
    if (hasAttachments) {
      return errorAction(errors.sideNoAttachments);
    }
    const question = line.arg.trim();
    if (question.length === 0) {
      return errorAction(errors.sideNeedsQuestion);
    }
    const action = new LocalSlashAction();
    action.kind = 'side';
    action.text = question;
    return action;
  }

  if (line.command !== '/scheduled-task' && line.command !== '/details' && line.command !== '/memory') {
    return undefined;
  }
  const cmd = line.command;
  let available = false;
  if (cmd === '/scheduled-task') {
    available = ctx.chatKind === 'bot' && ctx.canSchedules;
  } else if (cmd === '/details') {
    available = (ctx.chatKind === 'bot' || ctx.chatKind === 'room') && ctx.canDetails;
  } else {
    available = (ctx.chatKind === 'bot' || ctx.chatKind === 'room') && ctx.canMemory;
  }
  if (!available) {
    if (enabledSkills.has(cmd.substring(1))) {
      return undefined;
    }
    return errorAction(errors.commandUnavailable(cmd));
  }
  if (hasAttachments) {
    return errorAction(errors.commandNoAttachments(cmd));
  }
  if (line.arg.trim().length > 0) {
    return errorAction(errors.commandNoArgs(cmd));
  }
  const action = new LocalSlashAction();
  if (cmd === '/scheduled-task') {
    action.kind = 'schedules';
  } else if (cmd === '/details') {
    action.kind = 'details';
  } else {
    action.kind = 'memory';
  }
  return action;
}

function errorAction(message: string): LocalSlashAction {
  const action = new LocalSlashAction();
  action.kind = 'error';
  action.message = message;
  return action;
}

export const RECONCILE_CLEARED_MOUNTED: string = 'cleared-mounted';
export const RECONCILE_CLEARED_STORED: string = 'cleared-stored';
export const RECONCILE_KEPT: string = 'kept';

/** 上游 `reconcileSubmittedSlashDraft`：提交后仅在内容未变时清草稿。 */
export function reconcileSubmittedSlashDraft(mounted: boolean, submitted: string, submittedVersion: number,
  currentText: string, currentVersion: number, storedDraft: string, storedVersion: number,
  clearMounted: () => void, clearStored: () => void): string {
  if (mounted) {
    const versionMatches = submittedVersion < 0 || currentVersion === submittedVersion;
    if (currentText === submitted && versionMatches) {
      clearMounted();
      return RECONCILE_CLEARED_MOUNTED;
    }
    return RECONCILE_KEPT;
  }
  const versionMatches = submittedVersion < 0 || storedVersion === submittedVersion;
  if (storedDraft === submitted && versionMatches) {
    clearStored();
    return RECONCILE_CLEARED_STORED;
  }
  return RECONCILE_KEPT;
}

/** 上游 `shouldOpenSideAfterSubmit`：切会话 / 卸载 / 失焦后不再自动开侧栏。 */
export function shouldOpenSideAfterSubmit(mounted: boolean, focused: boolean, activeKey: string,
  latestKey: string): boolean {
  return mounted && focused && latestKey === activeKey;
}
