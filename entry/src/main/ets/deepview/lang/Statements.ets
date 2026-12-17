// 移植自 `deep-view/lang/statements.js`。

import { T, Token } from './Tokens';

/** RN `autoClose` 的结果。 */
export class AutoClose {
  text: string = '';
  wasIncomplete: boolean = false;
}

/** split 丢弃的一段（`skipped`）。 */
export class SkipItem {
  start: number = 0;
  reason: string = '';

  static of(start: number, reason: string): SkipItem {
    const item = new SkipItem();
    item.start = start;
    item.reason = reason;
    return item;
  }
}

/** 一条 `name = expr` 语句。`end` 为 -1 表示到文本末尾。 */
export class Stmt {
  id: string = '';
  idTokenType: number = T.Ident;
  tokens: Token[] = [];
  start: number = 0;
  end: number = -1;
}

/** RN `autoClose`：补全未闭合的字符串 / 括号。 */
export function autoClose(input: string): AutoClose {
  const stack: string[] = [];
  let inStr = '';
  let esc = false;
  for (let i = 0; i < input.length; i += 1) {
    const c = input.charAt(i);
    if (esc) {
      esc = false;
      continue;
    }
    if (c === '\\' && inStr !== '') {
      esc = true;
      continue;
    }
    if (inStr !== '') {
      if (c === inStr) {
        inStr = '';
      }
      continue;
    }
    if (c === '"' || c === "'") {
      inStr = c;
      continue;
    }
    if (c === '(' || c === '[' || c === '{') {
      stack.push(c);
    } else if (c === ')' && stack.length > 0 && stack[stack.length - 1] === '(') {
      stack.pop();
    } else if (c === ']' && stack.length > 0 && stack[stack.length - 1] === '[') {
      stack.pop();
    } else if (c === '}' && stack.length > 0 && stack[stack.length - 1] === '{') {
      stack.pop();
    }
  }
  const result = new AutoClose();
  const wasIncomplete = inStr !== '' || stack.length > 0;
  if (!wasIncomplete) {
    result.text = input;
    result.wasIncomplete = false;
    return result;
  }
  let out = input;
  if (inStr !== '') {
    if (esc) {
      out += '\\';
    }
    out += inStr;
  }
  for (let j = stack.length - 1; j >= 0; j -= 1) {
    out += stack[j] === '(' ? ')' : (stack[j] === '[' ? ']' : '}');
  }
  result.text = out;
  result.wasIncomplete = true;
  return result;
}

function startsStatement(tokens: Token[], index: number): boolean {
  if (index >= tokens.length) {
    return false;
  }
  const head = tokens[index];
  if (head.t !== T.Ident && head.t !== T.Type) {
    return false;
  }
  return index + 1 < tokens.length && tokens[index + 1].t === T.Equals;
}

/** RN `split`：把 token 流按语句切分。 */
export function split(tokens: Token[], skipped: SkipItem[]): Stmt[] {
  const stmts: Stmt[] = [];
  let pos = 0;
  while (pos < tokens.length) {
    while (pos < tokens.length && tokens[pos].t === T.Newline) {
      pos += 1;
    }
    if (pos >= tokens.length || tokens[pos].t === T.EOF) {
      break;
    }
    const tok = tokens[pos];
    const start = tok.start;
    if (tok.t !== T.Ident && tok.t !== T.Type) {
      while (pos < tokens.length && tokens[pos].t !== T.Newline && tokens[pos].t !== T.EOF) {
        pos += 1;
      }
      skipped.push(SkipItem.of(start, 'expected a statement that starts with a name'));
      continue;
    }
    const id = tok.text;
    const idTokenType = tok.t;
    pos += 1;
    if (pos >= tokens.length || tokens[pos].t !== T.Equals) {
      while (pos < tokens.length && tokens[pos].t !== T.Newline && tokens[pos].t !== T.EOF) {
        pos += 1;
      }
      skipped.push(SkipItem.of(start, `expected "=" after ${id}`));
      continue;
    }
    pos += 1;
    const expr: Token[] = [];
    let depth = 0;
    let ternaryDepth = 0;
    while (pos < tokens.length && tokens[pos].t !== T.EOF) {
      const tt = tokens[pos].t;
      if (tt === T.Newline) {
        let peek = pos + 1;
        while (peek < tokens.length && tokens[peek].t === T.Newline) {
          peek += 1;
        }
        const nextT = peek < tokens.length ? tokens[peek].t : T.EOF;
        if (depth <= 0 && ternaryDepth <= 0) {
          if (nextT === T.Question || (nextT === T.Colon && ternaryDepth > 0)) {
            pos += 1;
            continue;
          }
          break;
        }
        if (startsStatement(tokens, peek)) {
          break;
        }
        pos += 1;
        continue;
      }
      if (tt === T.LParen || tt === T.LBrack || tt === T.LBrace) {
        depth += 1;
      } else if ((tt === T.RParen || tt === T.RBrack || tt === T.RBrace) && depth > 0) {
        depth -= 1;
      } else if (tt === T.Question && depth === 0) {
        ternaryDepth += 1;
      } else if (tt === T.Colon && depth === 0 && ternaryDepth > 0) {
        ternaryDepth -= 1;
      }
      expr.push(tokens[pos]);
      pos += 1;
    }
    if (expr.length > 0) {
      const stmt = new Stmt();
      stmt.id = id;
      stmt.idTokenType = idTokenType;
      stmt.tokens = expr;
      stmt.start = start;
      stmt.end = pos < tokens.length ? tokens[pos].start : -1;
      stmts.push(stmt);
    } else {
      skipped.push(SkipItem.of(start, `${id} = has no expression`));
    }
  }
  return stmts;
}
