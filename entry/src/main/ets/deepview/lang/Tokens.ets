// 移植自 `deep-view/lang/tokens.js`。词法单元枚举 + 词法单元类型。

/** RN `T` 常量表（数字必须一一对应，仅内部使用）。 */
export class T {
  static readonly Newline: number = 0;
  static readonly LParen: number = 1;
  static readonly RParen: number = 2;
  static readonly LBrack: number = 3;
  static readonly RBrack: number = 4;
  static readonly LBrace: number = 5;
  static readonly RBrace: number = 6;
  static readonly Comma: number = 7;
  static readonly Colon: number = 8;
  static readonly Equals: number = 9;
  static readonly True: number = 10;
  static readonly False: number = 11;
  static readonly Null: number = 12;
  static readonly EOF: number = 13;
  static readonly Str: number = 14;
  static readonly Num: number = 15;
  static readonly Ident: number = 16;
  static readonly Type: number = 17;
  static readonly Dot: number = 18;
  static readonly Plus: number = 19;
  static readonly Minus: number = 20;
  static readonly Star: number = 21;
  static readonly Slash: number = 22;
  static readonly Percent: number = 23;
  static readonly EqEq: number = 24;
  static readonly NotEq: number = 25;
  static readonly Greater: number = 26;
  static readonly Less: number = 27;
  static readonly GreaterEq: number = 28;
  static readonly LessEq: number = 29;
  static readonly And: number = 30;
  static readonly Or: number = 31;
  static readonly Not: number = 32;
  static readonly Question: number = 33;
  static readonly Pow: number = 34;
  static readonly Caret: number = 35;
}

/**
 * 一个词法单元。RN 的 token 是 `{t, v?, start}`：
 * - `v` 在 JS 里既可能是 string（Str/Ident/Type）也可能是 number（Num）；
 *    ArkTS 禁 union，拆成 `text` / `num` 两个字段 + `hasValue`。
 */
export class Token {
  t: number = T.EOF;
  /** Str / Ident / Type 的文本值。 */
  text: string = '';
  /** Num 的数值。 */
  num: number = 0;
  hasValue: boolean = false;
  start: number = 0;

  static of(t: number, start: number): Token {
    const token = new Token();
    token.t = t;
    token.start = start;
    return token;
  }

  static textOf(t: number, text: string, start: number): Token {
    const token = new Token();
    token.t = t;
    token.text = text;
    token.hasValue = true;
    token.start = start;
    return token;
  }

  static numOf(value: number, start: number): Token {
    const token = new Token();
    token.t = T.Num;
    token.num = value;
    token.hasValue = true;
    token.start = start;
    return token;
  }
}

/** 解析器在末尾使用的固定 EOF（RN `tokens[pos] ?? {t:T.EOF}`）。 */
export const EOF_TOKEN: Token = Token.of(T.EOF, 0);
