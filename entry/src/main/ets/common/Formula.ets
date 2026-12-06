// 自研最小表达式求值器（ADR-3 阶段 2 的落地件）。
//
// 来源：`mobile/src/deep-view.d.ts` 的 6 个函数（compileFormula / createScope / evaluate /
// isFormula / choiceValue / show）。`deep-view@0.1.2` 源码不可得，所以这里是**按接口重写**，
// 不是逐行移植 —— 行为不保证与桌面端一致，只保证「同样的语法子集给出同样的结果」。
//
// 语法子集（只做这些）：
//   - 数字字面量（整数/小数，支持前导 `-` 由一元运算符处理）
//   - 字符串字面量（单引号或双引号）
//   - 标识符（来自 inputs / lets）
//   - `+ - * / %`、括号、`== != < <= > >=`、`&& || !`、三元 `? :`
//   - 函数 `sum min max round floor ceil abs len`
// 明确不做：属性访问 `.`、数组/对象字面量、模板串、赋值、正则、日期。
//
// 硬约束：解析或求值失败一律返回 `undefined`，**绝不抛异常** —— 卡片渲染不能因为
// 一个公式挂掉。数值格式化由调用方（`show`）决定。

const KIND_NUM: string = 'num';
const KIND_STR: string = 'str';
const KIND_BOOL: string = 'bool';

const TOK_NUM: string = 'num';
const TOK_STR: string = 'str';
const TOK_NAME: string = 'name';
const TOK_OP: string = 'op';
const TOK_END: string = 'end';

const OP_NUM: string = 'num';
const OP_STR: string = 'str';
const OP_NAME: string = 'name';
const OP_CALL: string = 'call';
const OP_NEG: string = 'neg';
const OP_NOT: string = 'not';
const OP_TERNARY: string = 'ternary';

const MAX_LET_DEPTH: number = 32;

// 不依赖 `Number()` / `Number.isNaN` 等静态成员：ArkTS 里它们的行为面不如手写明确，
// 而且手写后求值路径完全不抛异常。
function isNanValue(value: number): boolean {
  return value !== value;
}

function isFiniteValue(value: number): boolean {
  return value === value && value !== Infinity && value !== -Infinity;
}

function isIntegerValue(value: number): boolean {
  return isFiniteValue(value) && Math.floor(value) === value;
}

/** 字符串 → 数字；不合法返回 `NaN`（调用方用 `isNanValue` 判）。 */
function parseNumberText(text: string): number {
  let at = 0;
  let sign = 1;
  if (text.length === 0) {
    return NaN;
  }
  if (text.charAt(0) === '-') {
    sign = -1;
    at = 1;
  } else if (text.charAt(0) === '+') {
    at = 1;
  }
  let seenDigit = false;
  let value = 0;
  while (at < text.length && isDigit(text.charAt(at))) {
    value = value * 10 + (text.charCodeAt(at) - 48);
    seenDigit = true;
    at += 1;
  }
  if (at < text.length && text.charAt(at) === '.') {
    at += 1;
    let scale = 0.1;
    while (at < text.length && isDigit(text.charAt(at))) {
      value += (text.charCodeAt(at) - 48) * scale;
      scale = scale / 10;
      seenDigit = true;
      at += 1;
    }
  }
  if (!seenDigit || at !== text.length) {
    return NaN;
  }
  return sign * value;
}

// ---------------------------------------------------------------- 值

/** 求值结果。`kind` 收窄成三个常量，避免用 `any`/联合类型。 */
export class FormulaValue {
  kind: string = KIND_NUM;
  num: number = 0;
  text: string = '';
  flag: boolean = false;

  static ofNumber(value: number): FormulaValue {
    const out = new FormulaValue();
    out.kind = KIND_NUM;
    out.num = value;
    return out;
  }

  static ofText(value: string): FormulaValue {
    const out = new FormulaValue();
    out.kind = KIND_STR;
    out.text = value;
    return out;
  }

  static ofBool(value: boolean): FormulaValue {
    const out = new FormulaValue();
    out.kind = KIND_BOOL;
    out.flag = value;
    return out;
  }

  isNumber(): boolean {
    return this.kind === KIND_NUM;
  }

  /** 数值化：字符串按 `Number()` 转换，非数字串得到 `NaN`（由调用方判 `isNaN`）。 */
  asNumber(): number {
    if (this.kind === KIND_NUM) {
      return this.num;
    }
    if (this.kind === KIND_BOOL) {
      return this.flag ? 1 : 0;
    }
    const trimmed = this.text.trim();
    if (trimmed.length === 0) {
      return 0;
    }
    const parsed = parseNumberText(trimmed);
    return isNanValue(parsed) ? NaN : parsed;
  }

  asText(): string {
    if (this.kind === KIND_STR) {
      return this.text;
    }
    if (this.kind === KIND_BOOL) {
      return this.flag ? 'true' : 'false';
    }
    return formatNumber(this.num);
  }

  truthy(): boolean {
    if (this.kind === KIND_BOOL) {
      return this.flag;
    }
    if (this.kind === KIND_NUM) {
      return this.num !== 0 && !isNanValue(this.num);
    }
    return this.text.length > 0;
  }
}

/** 数字 → 文本：整数不带小数点，小数最多 3 位且去掉尾零。 */
export function formatNumber(value: number): string {
  if (!isFiniteValue(value)) {
    return '—';
  }
  if (isIntegerValue(value)) {
    return String(value);
  }
  const fixed = value.toFixed(3);
  let end = fixed.length;
  while (end > 0 && fixed.charAt(end - 1) === '0') {
    end -= 1;
  }
  if (end > 0 && fixed.charAt(end - 1) === '.') {
    end -= 1;
  }
  return fixed.substring(0, end);
}

/** `deep-view` 的 `show()`：把求值结果变成给人看的文本。 */
export function show(value: FormulaValue | undefined): string {
  if (value === undefined) {
    return '';
  }
  return value.asText();
}

// ---------------------------------------------------------------- 词法

class Token {
  kind: string = TOK_END;
  text: string = '';
  num: number = 0;
  at: number = 0;
}

function isDigit(ch: string): boolean {
  return ch >= '0' && ch <= '9';
}

function isNameStart(ch: string): boolean {
  return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch === '_' || ch === '$';
}

function isNamePart(ch: string): boolean {
  return isNameStart(ch) || isDigit(ch);
}

function isSpace(ch: string): boolean {
  return ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r';
}

/** 词法分析；遇到无法识别的字符返回 `undefined`。 */
function tokenize(source: string): Token[] | undefined {
  const out: Token[] = [];
  let at = 0;
  while (at < source.length) {
    const ch = source.charAt(at);
    if (isSpace(ch)) {
      at += 1;
      continue;
    }
    if (isDigit(ch)) {
      const start = at;
      while (at < source.length && isDigit(source.charAt(at))) {
        at += 1;
      }
      if (at < source.length && source.charAt(at) === '.') {
        at += 1;
        while (at < source.length && isDigit(source.charAt(at))) {
          at += 1;
        }
      }
      const token = new Token();
      token.kind = TOK_NUM;
      token.text = source.substring(start, at);
      token.num = parseNumberText(token.text);
      token.at = start;
      if (isNanValue(token.num)) {
        return undefined;
      }
      out.push(token);
      continue;
    }
    if (ch === '\'' || ch === '"') {
      const quote = ch;
      const start = at;
      at += 1;
      let body = '';
      let closed = false;
      while (at < source.length) {
        const cur = source.charAt(at);
        if (cur === '\\' && at + 1 < source.length) {
          body += source.charAt(at + 1);
          at += 2;
          continue;
        }
        if (cur === quote) {
          at += 1;
          closed = true;
          break;
        }
        body += cur;
        at += 1;
      }
      if (!closed) {
        return undefined;
      }
      const token = new Token();
      token.kind = TOK_STR;
      token.text = body;
      token.at = start;
      out.push(token);
      continue;
    }
    if (isNameStart(ch)) {
      const start = at;
      while (at < source.length && isNamePart(source.charAt(at))) {
        at += 1;
      }
      const token = new Token();
      token.kind = TOK_NAME;
      token.text = source.substring(start, at);
      token.at = start;
      out.push(token);
      continue;
    }
    const two = at + 1 < source.length ? source.substring(at, at + 2) : '';
    if (two === '==' || two === '!=' || two === '<=' || two === '>=' || two === '&&' || two === '||') {
      const token = new Token();
      token.kind = TOK_OP;
      token.text = two;
      token.at = at;
      out.push(token);
      at += 2;
      continue;
    }
    if (ch === '+' || ch === '-' || ch === '*' || ch === '/' || ch === '%' || ch === '<' ||
      ch === '>' || ch === '!' || ch === '?' || ch === ':' || ch === '(' || ch === ')' || ch === ',') {
      const token = new Token();
      token.kind = TOK_OP;
      token.text = ch;
      token.at = at;
      out.push(token);
      at += 1;
      continue;
    }
    return undefined;
  }
  const end = new Token();
  end.kind = TOK_END;
  end.at = source.length;
  out.push(end);
  return out;
}

// ---------------------------------------------------------------- 语法树

/**
 * 表达式节点。`op` 取值：`num` / `str` / `name` / `call` / `neg` / `not` / `ternary`
 * 以及二元运算符本身（`+`、`==` 等）。
 */
export class FormulaNode {
  op: string = OP_NUM;
  num: number = 0;
  text: string = '';
  kids: FormulaNode[] = [];
}

/** 编译结果。用 `ok` 而不是联合类型，避免调用方每处都写类型收窄。 */
export class FormulaCompiled {
  ok: boolean = false;
  error: string = '';
  root: FormulaNode | undefined = undefined;
  /** 引用到的标识符（诊断用，与 `deep-view` 的 `names` 对齐）。 */
  names: string[] = [];
}

class Parser {
  private toks: Token[] = [];
  private at: number = 0;
  private failed: boolean = false;

  constructor(toks: Token[]) {
    this.toks = toks;
  }

  hasFailed(): boolean {
    return this.failed;
  }

  private peek(): Token {
    return this.toks[this.at];
  }

  private take(): Token {
    const token = this.toks[this.at];
    if (this.at < this.toks.length - 1) {
      this.at += 1;
    }
    return token;
  }

  private isOp(text: string): boolean {
    const token = this.peek();
    return token.kind === TOK_OP && token.text === text;
  }

  private eatOp(text: string): boolean {
    if (!this.isOp(text)) {
      return false;
    }
    this.take();
    return true;
  }

  parse(): FormulaNode | undefined {
    const node = this.ternary();
    if (this.failed || node === undefined) {
      return undefined;
    }
    if (this.peek().kind !== TOK_END) {
      return undefined;
    }
    return node;
  }

  private ternary(): FormulaNode | undefined {
    const cond = this.binary(0);
    if (cond === undefined) {
      return undefined;
    }
    if (!this.eatOp('?')) {
      return cond;
    }
    const whenTrue = this.ternary();
    if (whenTrue === undefined) {
      return undefined;
    }
    if (!this.eatOp(':')) {
      this.failed = true;
      return undefined;
    }
    const whenFalse = this.ternary();
    if (whenFalse === undefined) {
      return undefined;
    }
    const node = new FormulaNode();
    node.op = OP_TERNARY;
    node.kids = [cond, whenTrue, whenFalse];
    return node;
  }

  // 优先级从低到高：|| → && → 相等 → 关系 → 加减 → 乘除 → 一元 → 基本
  private binary(level: number): FormulaNode | undefined {
    const levels: string[][] = [
      ['||'],
      ['&&'],
      ['==', '!='],
      ['<', '<=', '>', '>='],
      ['+', '-'],
      ['*', '/', '%']
    ];
    if (level >= levels.length) {
      return this.unary();
    }
    let left = this.binary(level + 1);
    if (left === undefined) {
      return undefined;
    }
    while (true) {
      const ops = levels[level];
      let matched = '';
      for (let i = 0; i < ops.length; i += 1) {
        if (this.isOp(ops[i])) {
          matched = ops[i];
          break;
        }
      }
      if (matched.length === 0) {
        return left;
      }
      this.take();
      const right = this.binary(level + 1);
      if (right === undefined) {
        return undefined;
      }
      const node = new FormulaNode();
      node.op = matched;
      node.kids = [left, right];
      left = node;
    }
  }

  private unary(): FormulaNode | undefined {
    if (this.eatOp('!')) {
      const inner = this.unary();
      if (inner === undefined) {
        return undefined;
      }
      const node = new FormulaNode();
      node.op = OP_NOT;
      node.kids = [inner];
      return node;
    }
    if (this.eatOp('-')) {
      const inner = this.unary();
      if (inner === undefined) {
        return undefined;
      }
      const node = new FormulaNode();
      node.op = OP_NEG;
      node.kids = [inner];
      return node;
    }
    this.eatOp('+');
    return this.primary();
  }

  private primary(): FormulaNode | undefined {
    const token = this.peek();
    if (token.kind === TOK_NUM) {
      this.take();
      const node = new FormulaNode();
      node.op = OP_NUM;
      node.num = token.num;
      return node;
    }
    if (token.kind === TOK_STR) {
      this.take();
      const node = new FormulaNode();
      node.op = OP_STR;
      node.text = token.text;
      return node;
    }
    if (token.kind === TOK_NAME) {
      this.take();
      if (this.eatOp('(')) {
        const args: FormulaNode[] = [];
        if (!this.isOp(')')) {
          while (true) {
            const arg = this.ternary();
            if (arg === undefined) {
              return undefined;
            }
            args.push(arg);
            if (!this.eatOp(',')) {
              break;
            }
          }
        }
        if (!this.eatOp(')')) {
          this.failed = true;
          return undefined;
        }
        const call = new FormulaNode();
        call.op = OP_CALL;
        call.text = token.text;
        call.kids = args;
        return call;
      }
      const name = new FormulaNode();
      name.op = OP_NAME;
      name.text = token.text;
      return name;
    }
    if (this.eatOp('(')) {
      const inner = this.ternary();
      if (inner === undefined) {
        return undefined;
      }
      if (!this.eatOp(')')) {
        this.failed = true;
        return undefined;
      }
      return inner;
    }
    this.failed = true;
    return undefined;
  }
}

function collectNames(node: FormulaNode | undefined, into: string[]): void {
  if (node === undefined) {
    return;
  }
  if (node.op === OP_NAME) {
    if (into.indexOf(node.text) < 0) {
      into.push(node.text);
    }
    return;
  }
  for (let i = 0; i < node.kids.length; i += 1) {
    collectNames(node.kids[i], into);
  }
}

/** `compileFormula(source)`；失败时 `ok === false`，`root` 为 `undefined`。绝不抛异常。 */
export function compileFormula(source: string): FormulaCompiled {
  const result = new FormulaCompiled();
  try {
    if (source === null || source === undefined) {
      result.error = 'empty';
      return result;
    }
    if (source.trim().length === 0) {
      result.error = 'empty';
      return result;
    }
    const toks = tokenize(source);
    if (toks === undefined) {
      result.error = 'token';
      return result;
    }
    const parser = new Parser(toks);
    const root = parser.parse();
    if (root === undefined || parser.hasFailed()) {
      result.error = 'syntax';
      return result;
    }
    result.ok = true;
    result.root = root;
    const names: string[] = [];
    collectNames(root, names);
    result.names = names;
  } catch (failure) {
    result.ok = false;
    result.error = 'exception';
    result.root = undefined;
  }
  return result;
}

// ---------------------------------------------------------------- 作用域与求值

function isRecordValue(value: Object | undefined): boolean {
  return value !== undefined && value !== null && !Array.isArray(value) && typeof value === 'object';
}

/** 把 `inputs`/`lets` 里的字面量转成 `FormulaValue`；不认识的类型返回 `undefined`。 */
export function literalOf(value: Object | undefined): FormulaValue | undefined {
  if (value === undefined || value === null) {
    return undefined;
  }
  if (typeof value === 'number') {
    return FormulaValue.ofNumber(value as number);
  }
  if (typeof value === 'string') {
    return FormulaValue.ofText(value as string);
  }
  if (typeof value === 'boolean') {
    return FormulaValue.ofBool(value as boolean);
  }
  return undefined;
}

/** `{ '=': expr }` 判定；`value` 只在这里允许 `Object`（解析边界）。 */
export function isFormula(value: Object | undefined): boolean {
  if (!isRecordValue(value)) {
    return false;
  }
  const record = value as Record<string, Object>;
  return typeof record['='] === 'string';
}

/** 取 `{ '=': expr }` 里的表达式源码；不是公式返回 `''`。 */
export function formulaSource(value: Object | undefined): string {
  if (!isRecordValue(value)) {
    return '';
  }
  const record = value as Record<string, Object>;
  const inner = record['='];
  return typeof inner === 'string' ? inner as string : '';
}

/**
 * 作用域：`inputs`（slider/number/choice/toggle 的当前值）优先，其次 `lets`（编译后的树）。
 * `lets` 之间允许互相引用，用 `resolving` 防环、`MAX_LET_DEPTH` 防深递归。
 */
export class FormulaScope {
  private inputs: Map<string, FormulaValue> = new Map<string, FormulaValue>();
  private lets: Map<string, FormulaNode> = new Map<string, FormulaNode>();
  private resolving: Set<string> = new Set<string>();
  private depth: number = 0;

  constructor(inputs?: Map<string, FormulaValue>, lets?: Map<string, FormulaNode>) {
    if (inputs !== undefined) {
      this.inputs = inputs;
    }
    if (lets !== undefined) {
      this.lets = lets;
    }
  }

  setInput(name: string, value: FormulaValue): void {
    this.inputs.set(name, value);
  }

  setLet(name: string, node: FormulaNode): void {
    this.lets.set(name, node);
  }

  lookup(name: string): FormulaValue | undefined {
    const seeded = this.inputs.get(name);
    if (seeded !== undefined) {
      return seeded;
    }
    const node = this.lets.get(name);
    if (node === undefined) {
      return undefined;
    }
    if (this.resolving.has(name) || this.depth >= MAX_LET_DEPTH) {
      return undefined;
    }
    this.resolving.add(name);
    this.depth += 1;
    const value = evaluate(node, this);
    this.depth -= 1;
    this.resolving.delete(name);
    return value;
  }
}

/** `createScope(inputs, lets)` —— 与 `deep-view` 同名同义。 */
export function createScope(inputs: Map<string, FormulaValue>, lets: Map<string, FormulaNode>): FormulaScope {
  return new FormulaScope(inputs, lets);
}

function equalValues(left: FormulaValue, right: FormulaValue): boolean {
  if (left.kind === KIND_STR || right.kind === KIND_STR) {
    return left.asText() === right.asText();
  }
  const a = left.asNumber();
  const b = right.asNumber();
  if (isNanValue(a) || isNanValue(b)) {
    return left.asText() === right.asText();
  }
  return a === b;
}

function compareValues(left: FormulaValue, right: FormulaValue): number {
  if (left.kind === KIND_STR && right.kind === KIND_STR) {
    if (left.text < right.text) {
      return -1;
    }
    return left.text > right.text ? 1 : 0;
  }
  const a = left.asNumber();
  const b = right.asNumber();
  if (isNanValue(a) || isNanValue(b)) {
    return NaN;
  }
  if (a < b) {
    return -1;
  }
  return a > b ? 1 : 0;
}

function callFunction(name: string, args: FormulaValue[]): FormulaValue | undefined {
  if (name === 'sum') {
    let total = 0;
    for (let i = 0; i < args.length; i += 1) {
      const n = args[i].asNumber();
      if (isNanValue(n)) {
        return undefined;
      }
      total += n;
    }
    return FormulaValue.ofNumber(total);
  }
  if (name === 'min' || name === 'max') {
    if (args.length === 0) {
      return undefined;
    }
    let best = args[0].asNumber();
    if (isNanValue(best)) {
      return undefined;
    }
    for (let i = 1; i < args.length; i += 1) {
      const n = args[i].asNumber();
      if (isNanValue(n)) {
        return undefined;
      }
      if (name === 'min' ? n < best : n > best) {
        best = n;
      }
    }
    return FormulaValue.ofNumber(best);
  }
  if (name === 'round' || name === 'floor' || name === 'ceil' || name === 'abs') {
    if (args.length === 0) {
      return undefined;
    }
    const n = args[0].asNumber();
    if (isNanValue(n)) {
      return undefined;
    }
    if (name === 'floor') {
      return FormulaValue.ofNumber(Math.floor(n));
    }
    if (name === 'ceil') {
      return FormulaValue.ofNumber(Math.ceil(n));
    }
    if (name === 'abs') {
      return FormulaValue.ofNumber(Math.abs(n));
    }
    const digits = args.length > 1 ? args[1].asNumber() : 0;
    const scale = Math.pow(10, isNanValue(digits) ? 0 : Math.max(0, Math.min(6, digits)));
    return FormulaValue.ofNumber(Math.round(n * scale) / scale);
  }
  if (name === 'len') {
    if (args.length === 0) {
      return undefined;
    }
    return FormulaValue.ofNumber(args[0].asText().length);
  }
  return undefined;
}

/** 求值。任何异常路径（未知函数、除零、类型不合）都返回 `undefined`，绝不抛异常。 */
export function evaluate(node: FormulaNode | undefined, scope: FormulaScope): FormulaValue | undefined {
  try {
    return evalNode(node, scope);
  } catch (failure) {
    return undefined;
  }
}

function evalNode(node: FormulaNode | undefined, scope: FormulaScope): FormulaValue | undefined {
  if (node === undefined) {
    return undefined;
  }
  const op = node.op;
  if (op === OP_NUM) {
    return FormulaValue.ofNumber(node.num);
  }
  if (op === OP_STR) {
    return FormulaValue.ofText(node.text);
  }
  if (op === OP_NAME) {
    return scope.lookup(node.text);
  }
  if (op === OP_NOT) {
    const inner = evaluate(node.kids[0], scope);
    return inner === undefined ? undefined : FormulaValue.ofBool(!inner.truthy());
  }
  if (op === OP_NEG) {
    const inner = evaluate(node.kids[0], scope);
    if (inner === undefined) {
      return undefined;
    }
    const n = inner.asNumber();
    return isNanValue(n) ? undefined : FormulaValue.ofNumber(-n);
  }
  if (op === OP_TERNARY) {
    const cond = evaluate(node.kids[0], scope);
    if (cond === undefined) {
      return undefined;
    }
    return evaluate(cond.truthy() ? node.kids[1] : node.kids[2], scope);
  }
  if (op === OP_CALL) {
    const args: FormulaValue[] = [];
    for (let i = 0; i < node.kids.length; i += 1) {
      const value = evaluate(node.kids[i], scope);
      if (value === undefined) {
        return undefined;
      }
      args.push(value);
    }
    return callFunction(node.text, args);
  }
  const left = evaluate(node.kids[0], scope);
  if (left === undefined) {
    return undefined;
  }
  // 短路：`&&` / `||` 的第二操作数按需求值。
  if (op === '&&') {
    if (!left.truthy()) {
      return FormulaValue.ofBool(false);
    }
    const right = evaluate(node.kids[1], scope);
    return right === undefined ? undefined : FormulaValue.ofBool(right.truthy());
  }
  if (op === '||') {
    if (left.truthy()) {
      return FormulaValue.ofBool(true);
    }
    const right = evaluate(node.kids[1], scope);
    return right === undefined ? undefined : FormulaValue.ofBool(right.truthy());
  }
  const right = evaluate(node.kids[1], scope);
  if (right === undefined) {
    return undefined;
  }
  if (op === '==') {
    return FormulaValue.ofBool(equalValues(left, right));
  }
  if (op === '!=') {
    return FormulaValue.ofBool(!equalValues(left, right));
  }
  if (op === '<' || op === '<=' || op === '>' || op === '>=') {
    const order = compareValues(left, right);
    if (isNanValue(order)) {
      return undefined;
    }
    if (op === '<') {
      return FormulaValue.ofBool(order < 0);
    }
    if (op === '<=') {
      return FormulaValue.ofBool(order <= 0);
    }
    if (op === '>') {
      return FormulaValue.ofBool(order > 0);
    }
    return FormulaValue.ofBool(order >= 0);
  }
  if (op === '+') {
    if (left.kind === KIND_STR || right.kind === KIND_STR) {
      return FormulaValue.ofText(left.asText() + right.asText());
    }
    const a = left.asNumber();
    const b = right.asNumber();
    return isNanValue(a) || isNanValue(b) ? undefined : FormulaValue.ofNumber(a + b);
  }
  const a = left.asNumber();
  const b = right.asNumber();
  if (isNanValue(a) || isNanValue(b)) {
    return undefined;
  }
  if (op === '-') {
    return FormulaValue.ofNumber(a - b);
  }
  if (op === '*') {
    return FormulaValue.ofNumber(a * b);
  }
  if (b === 0) {
    // 除零不返回 Infinity：卡片上出现 Infinity 比占位更糟。
    return undefined;
  }
  if (op === '/') {
    return FormulaValue.ofNumber(a / b);
  }
  if (op === '%') {
    return FormulaValue.ofNumber(a % b);
  }
  return undefined;
}

/**
 * 选项值：`deep-view` 的 `choiceValue`。ArkTS 侧的选项是 `{label, value}`，
 * `value` 可以是字面量或公式；公式求不出来时退回 `label`。
 */
export function choiceValue(label: string, value: Object | undefined, scope: FormulaScope): FormulaValue {
  if (value === undefined || value === null) {
    return FormulaValue.ofText(label);
  }
  if (isFormula(value)) {
    const compiled = compileFormula(formulaSource(value));
    if (compiled.ok) {
      const resolved = evaluate(compiled.root, scope);
      if (resolved !== undefined) {
        return resolved;
      }
    }
    return FormulaValue.ofText(label);
  }
  const literal = literalOf(value);
  return literal !== undefined ? literal : FormulaValue.ofText(label);
}

// ---------------------------------------------------------------- 自测

