// 移植自 `deep-view/lang/parser.js`。
//
// RN 用闭包工厂 `createStreamParser()`；ArkTS 落成一个类 `StreamParser`，
// 方法一一对应。**仅移植 `set`/`push`/`getResult` 路径**（整段源码解析）：
// 增量流式接口 `stepStreaming`（配合 `compileDeepUiLang` 的 owner 级缓存）
// 未移植，用整段解析代替 —— 结果语义等价，只少了增量优化（见 D-084）。

import { AstNode } from './Ast';
import { parseExpressionChecked } from './Expressions';
import { tokenize } from './Lexer';
import { autoClose, SkipItem, split } from './Statements';

/** dropped 的一项：`{ line, id?, reason }`。 */
export class DropItem {
  line: number = 0;
  id: string = '';
  reason: string = '';

  static of(line: number, id: string, reason: string): DropItem {
    const item = new DropItem();
    item.line = line;
    item.id = id;
    item.reason = reason;
    return item;
  }
}

/** 一条已解析语句：`{ id, expr, line }`。 */
export class StmtRecord {
  id: string = '';
  expr: AstNode = new AstNode();
  line: number = 0;

  static of(id: string, expr: AstNode, line: number): StmtRecord {
    const record = new StmtRecord();
    record.id = id;
    record.expr = expr;
    record.line = line;
    return record;
  }
}

/** RN parser 结果：`{ statements, dropped, incomplete, count }`。 */
export class ParseResult {
  statements: Map<string, StmtRecord> = new Map<string, StmtRecord>();
  dropped: DropItem[] = [];
  incomplete: boolean = false;
  count: number = 0;
}

function copyStatements(source: Map<string, StmtRecord>): Map<string, StmtRecord> {
  const out = new Map<string, StmtRecord>();
  source.forEach((value: StmtRecord, key: string) => {
    out.set(key, value);
  });
  return out;
}

/** RN `stripLineComment`：去掉行内 `//` 或 `#` 注释（字符串内不算）。 */
function stripLineComment(line: string): string {
  let inStr = '';
  for (let i = 0; i < line.length; i += 1) {
    const c = line.charAt(i);
    if (inStr !== '') {
      if (c === '\\' && i + 1 < line.length) {
        i += 1;
        continue;
      }
      if (c === inStr) {
        inStr = '';
      }
      continue;
    }
    if (c === '"' || c === "'") {
      inStr = c;
      continue;
    }
    if (c === '/' && i + 1 < line.length && line.charAt(i + 1) === '/') {
      return line.substring(0, i).trimEnd();
    }
    if (c === '#') {
      return line.substring(0, i).trimEnd();
    }
  }
  return line;
}

/** RN `stripComments`。 */
export function stripComments(input: string): string {
  let out = '';
  let pos = 0;
  while (pos <= input.length) {
    const nl = input.indexOf('\n', pos);
    if (nl === -1) {
      out += stripLineComment(input.substring(pos));
      break;
    }
    out += stripLineComment(input.substring(pos, nl)) + '\n';
    pos = nl + 1;
  }
  return out;
}

/** RN `preprocess`。 */
export function preprocess(input: string): string {
  return stripComments(input);
}

const STATEMENT_HEAD = new RegExp('^[ \\t]*[A-Za-z_][A-Za-z0-9_]*[ \\t]*=');

function nextLineStartsStatement(text: string, from: number): boolean {
  let at = from;
  while (at < text.length) {
    const end = text.indexOf('\n', at);
    const line = text.substring(at, end === -1 ? text.length : end);
    if (line.trim() !== '') {
      return STATEMENT_HEAD.test(line);
    }
    if (end === -1) {
      return false;
    }
    at = end + 1;
  }
  return false;
}

export class StreamParser {
  private buf: string = '';
  private rawCleanedEnd: number = 0;
  private cleanedPrefix: string = '';
  private cleaned: string = '';
  private completedEnd: number = 0;
  private completedLine: number = 1;
  private completedVersion: number = 0;
  private completed: Map<string, StmtRecord> = new Map<string, StmtRecord>();
  private completedDropped: DropItem[] = [];

  private lineAt(offset: number): number {
    const start = offset >= this.completedEnd ? this.completedEnd : 0;
    let line = offset >= this.completedEnd ? this.completedLine : 1;
    const limit = offset < this.cleaned.length ? offset : this.cleaned.length;
    for (let index = start; index < limit; index += 1) {
      if (this.cleaned.charAt(index) === '\n') {
        line += 1;
      }
    }
    return line;
  }

  private addStatements(text: string, base: number, into: Map<string, StmtRecord>, dropped: DropItem[]): number {
    if (text.trim() === '') {
      return 0;
    }
    let added = 0;
    const skipped: SkipItem[] = [];
    const stmts = split(tokenize(text), skipped);
    for (let i = 0; i < stmts.length; i += 1) {
      const stmt = stmts[i];
      const line = this.lineAt(base + stmt.start);
      const endAt = stmt.end === -1 ? text.length : stmt.end;
      const source = text.substring(stmt.start, endAt);
      if (autoClose(source).wasIncomplete) {
        dropped.push(DropItem.of(line, stmt.id, 'unclosed string or bracket'));
        continue;
      }
      const parsed = parseExpressionChecked(stmt.tokens);
      if (parsed.problem !== '') {
        dropped.push(DropItem.of(line, stmt.id, parsed.problem));
        continue;
      }
      into.set(stmt.id, StmtRecord.of(stmt.id, parsed.node, line));
      added += 1;
    }
    for (let i = 0; i < skipped.length; i += 1) {
      dropped.push(DropItem.of(this.lineAt(base + skipped[i].start), '', skipped[i].reason));
    }
    return added;
  }

  private refreshCleaned(): void {
    const lastNl = this.buf.lastIndexOf('\n');
    if (lastNl >= this.rawCleanedEnd) {
      let pos = this.rawCleanedEnd;
      while (pos <= lastNl) {
        const nl = this.buf.indexOf('\n', pos);
        this.cleanedPrefix += stripLineComment(this.buf.substring(pos, nl)) + '\n';
        pos = nl + 1;
      }
      this.rawCleanedEnd = lastNl + 1;
    }
    const tail = this.rawCleanedEnd < this.buf.length ? stripLineComment(this.buf.substring(this.rawCleanedEnd)) : '';
    this.cleaned = tail === '' ? this.cleanedPrefix : this.cleanedPrefix + tail;
  }

  private advanceCompletedWatermark(nextEnd: number): void {
    for (let index = this.completedEnd; index < nextEnd; index += 1) {
      if (this.cleaned.charAt(index) === '\n') {
        this.completedLine += 1;
      }
    }
    this.completedEnd = nextEnd;
  }

  private scanNewCompleted(complete: boolean): number {
    let depth = 0;
    let ternaryDepth = 0;
    let inStr = '';
    let esc = false;
    let stmtStart = this.completedEnd;
    for (let i = this.completedEnd; i < this.cleaned.length; i += 1) {
      const c = this.cleaned.charAt(i);
      const wasEscaped = esc;
      esc = false;
      if (inStr !== '') {
        if (!wasEscaped && c === inStr) {
          inStr = '';
          continue;
        }
        if (c === '\n' && nextLineStartsStatement(this.cleaned, i + 1)) {
          inStr = '';
        } else {
          if (!wasEscaped && c === '\\') {
            esc = true;
          }
          continue;
        }
      } else if (c === '"' || c === "'") {
        inStr = c;
        continue;
      }
      if (c === '(' || c === '[' || c === '{') {
        depth += 1;
      } else if (c === ')' || c === ']' || c === '}') {
        depth = Math.max(0, depth - 1);
      } else if (c === '?' && depth === 0) {
        ternaryDepth += 1;
      } else if (c === ':' && depth === 0 && ternaryDepth > 0) {
        ternaryDepth -= 1;
      } else if (c === '\n' && depth <= 0 && ternaryDepth <= 0) {
        let peek = i + 1;
        while (peek < this.cleaned.length) {
          const ch = this.cleaned.charAt(peek);
          if (ch === ' ' || ch === '\t' || ch === '\r' || ch === '\n') {
            peek += 1;
          } else {
            break;
          }
        }
        if (!complete && peek >= this.cleaned.length) {
          break;
        }
        if (peek < this.cleaned.length && (this.cleaned.charAt(peek) === '?' || this.cleaned.charAt(peek) === ':')) {
          continue;
        }
        const droppedBefore = this.completedDropped.length;
        const added = this.addStatements(this.cleaned.substring(stmtStart, i), stmtStart, this.completed, this.completedDropped);
        if (added > 0 || this.completedDropped.length !== droppedBefore) {
          this.completedVersion += 1;
        }
        stmtStart = i + 1;
        this.advanceCompletedWatermark(i + 1);
      }
    }
    return stmtStart;
  }

  private currentResult(complete: boolean): ParseResult {
    this.refreshCleaned();
    const pendingStart = this.scanNewCompleted(complete);
    const statements = copyStatements(this.completed);
    const dropped: DropItem[] = [];
    for (let i = 0; i < this.completedDropped.length; i += 1) {
      dropped.push(this.completedDropped[i]);
    }
    let incomplete = false;
    const pendingText = this.cleaned.substring(pendingStart);
    if (pendingText.trim() !== '') {
      if (autoClose(pendingText).wasIncomplete) {
        incomplete = true;
      }
      const before = dropped.length;
      this.addStatements(pendingText, pendingStart, statements, dropped);
      for (let index = before; index < dropped.length; index += 1) {
        if (dropped[index].reason === 'unclosed string or bracket') {
          incomplete = true;
        }
      }
    }
    const result = new ParseResult();
    result.statements = statements;
    result.dropped = dropped;
    result.incomplete = incomplete;
    result.count = statements.size;
    return result;
  }

  private reset(): void {
    this.buf = '';
    this.rawCleanedEnd = 0;
    this.cleanedPrefix = '';
    this.cleaned = '';
    this.completedEnd = 0;
    this.completedLine = 1;
    this.completedVersion += 1;
    this.completed.clear();
    this.completedDropped = [];
  }

  push(chunk: string, complete: boolean): ParseResult {
    this.buf += chunk;
    return this.currentResult(complete);
  }

  set(fullText: string, complete: boolean): ParseResult {
    if (fullText.length < this.buf.length || !fullText.startsWith(this.buf)) {
      this.reset();
    }
    this.buf = fullText;
    return this.currentResult(complete);
  }

  getResult(complete: boolean): ParseResult {
    return this.currentResult(complete);
  }
}

/** RN `createStreamParser`。 */
export function createStreamParser(): StreamParser {
  return new StreamParser();
}
