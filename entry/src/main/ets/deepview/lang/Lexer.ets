// 移植自 `deep-view/lang/lexer.js`。
//
// JS 用带 `y` 标志的正则取数字；ArkTS 里手写扫描避免 `lastIndex` 语义差异，
// 匹配范围与 `/(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?/` 一致。

import { T, Token } from './Tokens';

function isDigit(ch: string): boolean {
  return ch >= '0' && ch <= '9';
}

/** 从 `from` 起匹配数字，返回结束下标；不匹配返回 -1。 */
function numberEnd(src: string, from: number): number {
  const n = src.length;
  let i = from;
  let digits = 0;
  while (i < n && isDigit(src.charAt(i))) {
    i += 1;
    digits += 1;
  }
  if (i < n && src.charAt(i) === '.') {
    i += 1;
    while (i < n && isDigit(src.charAt(i))) {
      i += 1;
      digits += 1;
    }
  }
  if (digits === 0) {
    return -1;
  }
  if (i < n && (src.charAt(i) === 'e' || src.charAt(i) === 'E')) {
    let j = i + 1;
    if (j < n && (src.charAt(j) === '+' || src.charAt(j) === '-')) {
      j += 1;
    }
    let expDigits = 0;
    while (j < n && isDigit(src.charAt(j))) {
      j += 1;
      expDigits += 1;
    }
    if (expDigits > 0) {
      i = j;
    }
  }
  return i;
}

function isAlpha(ch: string): boolean {
  return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch === '_';
}

function isWordPart(ch: string): boolean {
  return isAlpha(ch) || (ch >= '0' && ch <= '9');
}

/** RN `tokenize`。 */
export function tokenize(src: string): Token[] {
  const tokens: Token[] = [];
  let i = 0;
  const n = src.length;
  while (i < n) {
    while (i < n) {
      const ch = src.charAt(i);
      if (ch === ' ' || ch === '\t' || ch === '\r') {
        i += 1;
      } else {
        break;
      }
    }
    if (i >= n) {
      break;
    }
    const c = src.charAt(i);
    if (c === '\n') {
      tokens.push(Token.of(T.Newline, i));
      i += 1;
      continue;
    }
    if (c === '(') {
      tokens.push(Token.of(T.LParen, i));
      i += 1;
      continue;
    }
    if (c === ')') {
      tokens.push(Token.of(T.RParen, i));
      i += 1;
      continue;
    }
    if (c === '[') {
      tokens.push(Token.of(T.LBrack, i));
      i += 1;
      continue;
    }
    if (c === ']') {
      tokens.push(Token.of(T.RBrack, i));
      i += 1;
      continue;
    }
    if (c === '{') {
      tokens.push(Token.of(T.LBrace, i));
      i += 1;
      continue;
    }
    if (c === '}') {
      tokens.push(Token.of(T.RBrace, i));
      i += 1;
      continue;
    }
    if (c === ',') {
      tokens.push(Token.of(T.Comma, i));
      i += 1;
      continue;
    }
    if (c === ':') {
      tokens.push(Token.of(T.Colon, i));
      i += 1;
      continue;
    }
    if (c === '=') {
      if (i + 1 < n && src.charAt(i + 1) === '=') {
        tokens.push(Token.of(T.EqEq, i));
        i += 2;
      } else {
        tokens.push(Token.of(T.Equals, i));
        i += 1;
      }
      continue;
    }
    if (c === '!') {
      if (i + 1 < n && src.charAt(i + 1) === '=') {
        tokens.push(Token.of(T.NotEq, i));
        i += 2;
      } else {
        tokens.push(Token.of(T.Not, i));
        i += 1;
      }
      continue;
    }
    if (c === '>') {
      if (i + 1 < n && src.charAt(i + 1) === '=') {
        tokens.push(Token.of(T.GreaterEq, i));
        i += 2;
      } else {
        tokens.push(Token.of(T.Greater, i));
        i += 1;
      }
      continue;
    }
    if (c === '<') {
      if (i + 1 < n && src.charAt(i + 1) === '=') {
        tokens.push(Token.of(T.LessEq, i));
        i += 2;
      } else {
        tokens.push(Token.of(T.Less, i));
        i += 1;
      }
      continue;
    }
    if (c === '&') {
      if (i + 1 < n && src.charAt(i + 1) === '&') {
        tokens.push(Token.of(T.And, i));
        i += 2;
      } else {
        i += 1;
      }
      continue;
    }
    if (c === '|') {
      if (i + 1 < n && src.charAt(i + 1) === '|') {
        tokens.push(Token.of(T.Or, i));
        i += 2;
      } else {
        i += 1;
      }
      continue;
    }
    if (c === '.' && numberEnd(src, i) < 0) {
      tokens.push(Token.of(T.Dot, i));
      i += 1;
      continue;
    }
    if (c === '?') {
      tokens.push(Token.of(T.Question, i));
      i += 1;
      continue;
    }
    if (c === '+') {
      tokens.push(Token.of(T.Plus, i));
      i += 1;
      continue;
    }
    if (c === '*') {
      if (i + 1 < n && src.charAt(i + 1) === '*') {
        tokens.push(Token.of(T.Pow, i));
        i += 2;
      } else {
        tokens.push(Token.of(T.Star, i));
        i += 1;
      }
      continue;
    }
    if (c === '^') {
      tokens.push(Token.of(T.Caret, i));
      i += 1;
      continue;
    }
    if (c === '#' || (c === '/' && i + 1 < n && src.charAt(i + 1) === '/')) {
      while (i < n && src.charAt(i) !== '\n') {
        i += 1;
      }
      continue;
    }
    if (c === '/') {
      tokens.push(Token.of(T.Slash, i));
      i += 1;
      continue;
    }
    if (c === '%') {
      tokens.push(Token.of(T.Percent, i));
      i += 1;
      continue;
    }
    if (c === '"') {
      const start = i;
      i += 1;
      let isClosed = false;
      while (i < n) {
        const ch = src.charAt(i);
        if (ch === '\n') {
          break;
        }
        if (ch === '\\') {
          if (i + 1 < n && src.charAt(i + 1) === '\n') {
            break;
          }
          i += 2;
        } else if (ch === '"') {
          i += 1;
          isClosed = true;
          break;
        } else {
          i += 1;
        }
      }
      const rawString = src.substring(start, i);
      const validJsonString = isClosed ? rawString : `${rawString}"`;
      let text = '';
      let parsed = false;
      try {
        const decoded: Object = JSON.parse(validJsonString);
        if (typeof decoded === 'string') {
          text = decoded as string;
          parsed = true;
        }
      } catch (error) {
        parsed = false;
      }
      if (!parsed) {
        let stripped = rawString;
        if (stripped.startsWith('"')) {
          stripped = stripped.substring(1);
        }
        if (stripped.endsWith('"')) {
          stripped = stripped.substring(0, stripped.length - 1);
        }
        text = stripped;
      }
      tokens.push(Token.textOf(T.Str, text, start));
      continue;
    }
    if (c === "'") {
      const start = i;
      i += 1;
      let result = '';
      while (i < n) {
        const ch = src.charAt(i);
        if (ch === '\n') {
          break;
        }
        if (ch === '\\') {
          if (i + 1 < n && src.charAt(i + 1) === '\n') {
            break;
          }
          i += 1;
          if (i < n) {
            const esc = src.charAt(i);
            if (esc === "'") {
              result += "'";
            } else if (esc === '\\') {
              result += '\\';
            } else if (esc === 'n') {
              result += '\n';
            } else if (esc === 't') {
              result += '\t';
            } else {
              result += esc;
            }
            i += 1;
          }
        } else if (ch === "'") {
          i += 1;
          break;
        } else {
          result += ch;
          i += 1;
        }
      }
      tokens.push(Token.textOf(T.Str, result, start));
      continue;
    }
    if (c === '-') {
      let afterValue = false;
      if (tokens.length > 0) {
        const prev = tokens[tokens.length - 1];
        afterValue = prev.t === T.Num || prev.t === T.Str || prev.t === T.Ident || prev.t === T.Type
          || prev.t === T.RParen || prev.t === T.RBrack || prev.t === T.True || prev.t === T.False
          || prev.t === T.Null;
      }
      if (!(!afterValue && numberEnd(src, i + 1) >= 0)) {
        tokens.push(Token.of(T.Minus, i));
        i += 1;
        continue;
      }
    }
    const start = i;
    const end = numberEnd(src, c === '-' ? i + 1 : i);
    if (end >= 0) {
      i = end;
      const value = Number(src.substring(start, end));
      if (Number.isFinite(value)) {
        tokens.push(Token.numOf(value, start));
      }
      continue;
    }
    if (isAlpha(c)) {
      const start2 = i;
      while (i < n && isWordPart(src.charAt(i))) {
        i += 1;
      }
      const word = src.substring(start2, i);
      if (word === 'true') {
        tokens.push(Token.of(T.True, start2));
        continue;
      }
      if (word === 'false') {
        tokens.push(Token.of(T.False, start2));
        continue;
      }
      if (word === 'null') {
        tokens.push(Token.of(T.Null, start2));
        continue;
      }
      const kind = (c >= 'A' && c <= 'Z') ? T.Type : T.Ident;
      tokens.push(Token.textOf(kind, word, start2));
      continue;
    }
    i += 1;
  }
  tokens.push(Token.of(T.EOF, n));
  return tokens;
}
