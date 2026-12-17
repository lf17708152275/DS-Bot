// Ported from `deep-view/core/formula.js`: a bounded expression interpreter
// (no eval / property access / assignment / loops). `{ '=': expr }` formulas,
// `let` names and chart values can all reach this module.

import { DvVal, isRec } from '../DvTypes';

class FormulaError extends Error {
  constructor(message: string) {
    super(message);
  }
}

function fail(message: string): never {
  throw new FormulaError(message);
}

/** Spec of one built-in function. `max < 0` means unbounded argument count. */
class FnSpec {
  min: number = 1;
  max: number = 1;
  run: (args: DvVal[]) => DvVal = () => null;

  static of(min: number, max: number, run: (args: DvVal[]) => DvVal): FnSpec {
    const spec = new FnSpec();
    spec.min = min;
    spec.max = max;
    spec.run = run;
    return spec;
  }
}

function num(value: DvVal): number {
  if (typeof value === 'number') {
    return value as number;
  }
  if (typeof value === 'boolean') {
    return (value as boolean) ? 1 : 0;
  }
  const text = typeof value === 'string' ? value as string : '';
  if (text.trim() !== '') {
    const parsed = Number(text);
    if (!Number.isNaN(parsed)) {
      return parsed;
    }
  }
  return fail(`${JSON.stringify(value)} is not a number`);
}

function numbersOf(value: DvVal): number[] {
  if (!Array.isArray(value)) {
    return fail('expected a list of numbers');
  }
  const list = value as (Object | null)[];
  if (list.length > 1000) {
    return fail('list exceeds the limit of 1000');
  }
  const out: number[] = [];
  for (let i = 0; i < list.length; i += 1) {
    out.push(num(list[i]));
  }
  return out;
}

function sumOf(values: number[]): number {
  let total = 0;
  for (let i = 0; i < values.length; i += 1) {
    total += values[i];
  }
  return total;
}

function digitsOf(digits: DvVal): number {
  const value = num(digits);
  if (!Number.isInteger(value) || value < 0 || value > 10) {
    return fail('digits must be a whole number from 0 to 10');
  }
  return value;
}

function roundTo(value: number, digits: number): number {
  const scale = Math.pow(10, digits);
  return Math.round(value * scale) / scale;
}

function grouped(value: number, digits: number): string {
  if (!Number.isFinite(value)) {
    return String(value);
  }
  const fixed = Math.abs(roundTo(value, digits)).toFixed(digits);
  const dot = fixed.indexOf('.');
  const whole = dot >= 0 ? fixed.substring(0, dot) : fixed;
  const part = dot >= 0 ? fixed.substring(dot + 1) : '';
  const joined = Number(whole + part);
  const sign = value < 0 && joined !== 0 ? '-' : '';
  let groupedWhole = '';
  let count = 0;
  for (let i = whole.length - 1; i >= 0; i -= 1) {
    groupedWhole = whole.charAt(i) + groupedWhole;
    count += 1;
    if (count % 3 === 0 && i > 0) {
      groupedWhole = ',' + groupedWhole;
    }
  }
  return `${sign}${groupedWhole}${part !== '' ? `.${part}` : ''}`;
}

function joinText(list: (Object | null)[], separator: string): string {
  const parts: string[] = [];
  for (let i = 0; i < list.length; i += 1) {
    parts.push(show(list[i]));
  }
  return parts.join(separator);
}

function containsValue(values: DvVal, expected: DvVal): boolean {
  if (Array.isArray(values)) {
    const list = values as (Object | null)[];
    for (let i = 0; i < list.length; i += 1) {
      if (list[i] === expected) {
        return true;
      }
    }
    return false;
  }
  if (typeof values === 'string' && typeof expected === 'string') {
    if (expected === '') {
      return false;
    }
    return (values as string).indexOf(expected as string) >= 0;
  }
  return false;
}

function lengthOf(value: DvVal): number {
  if (typeof value === 'string') {
    return (value as string).length;
  }
  if (Array.isArray(value)) {
    return (value as (Object | null)[]).length;
  }
  if (isRec(value)) {
    return Object.keys(value as Record<string, DvVal>).length;
  }
  if (value === null) {
    return 0;
  }
  return fail('expected text, a list or an object');
}

function countOf(value: DvVal): number {
  if (Array.isArray(value)) {
    return (value as (Object | null)[]).length;
  }
  if (isRec(value)) {
    return Object.keys(value as Record<string, DvVal>).length;
  }
  if (value === null || value === '') {
    return 0;
  }
  return 1;
}

function buildFunctions(): Map<string, FnSpec> {
  const out = new Map<string, FnSpec>();
  out.set('min', FnSpec.of(1, -1, (args: DvVal[]): DvVal => {
    let best = num(args[0]);
    for (let i = 1; i < args.length; i += 1) {
      best = Math.min(best, num(args[i]));
    }
    return best;
  }));
  out.set('max', FnSpec.of(1, -1, (args: DvVal[]): DvVal => {
    let best = num(args[0]);
    for (let i = 1; i < args.length; i += 1) {
      best = Math.max(best, num(args[i]));
    }
    return best;
  }));
  out.set('abs', FnSpec.of(1, 1, (args: DvVal[]): DvVal => Math.abs(num(args[0]))));
  out.set('floor', FnSpec.of(1, 1, (args: DvVal[]): DvVal => Math.floor(num(args[0]))));
  out.set('ceil', FnSpec.of(1, 1, (args: DvVal[]): DvVal => Math.ceil(num(args[0]))));
  out.set('sqrt', FnSpec.of(1, 1, (args: DvVal[]): DvVal => Math.sqrt(num(args[0]))));
  out.set('pow', FnSpec.of(2, 2, (args: DvVal[]): DvVal => Math.pow(num(args[0]), num(args[1]))));
  out.set('round', FnSpec.of(1, 2, (args: DvVal[]): DvVal => {
    const digits = args.length > 1 ? digitsOf(args[1]) : 0;
    return roundTo(num(args[0]), digits);
  }));
  out.set('clamp', FnSpec.of(3, 3, (args: DvVal[]): DvVal => {
    return Math.min(Math.max(num(args[0]), num(args[1])), num(args[2]));
  }));
  out.set('fixed', FnSpec.of(1, 2, (args: DvVal[]): DvVal => {
    const digits = args.length > 1 ? digitsOf(args[1]) : 0;
    return roundTo(num(args[0]), digits).toFixed(digits);
  }));
  out.set('format', FnSpec.of(1, 2, (args: DvVal[]): DvVal => {
    const digits = args.length > 1 ? digitsOf(args[1]) : 0;
    return grouped(num(args[0]), digits);
  }));
  out.set('percent', FnSpec.of(1, 2, (args: DvVal[]): DvVal => {
    const digits = args.length > 1 ? digitsOf(args[1]) : 0;
    return `${grouped(num(args[0]) * 100, digits)}%`;
  }));
  out.set('count', FnSpec.of(1, 1, (args: DvVal[]): DvVal => countOf(args[0])));
  out.set('sum', FnSpec.of(1, 1, (args: DvVal[]): DvVal => sumOf(numbersOf(args[0]))));
  out.set('mean', FnSpec.of(1, 1, (args: DvVal[]): DvVal => {
    const values = numbersOf(args[0]);
    return values.length === 0 ? 0 : sumOf(values) / values.length;
  }));
  out.set('avg', FnSpec.of(1, 1, (args: DvVal[]): DvVal => {
    const values = numbersOf(args[0]);
    return values.length === 0 ? 0 : sumOf(values) / values.length;
  }));
  out.set('join', FnSpec.of(1, 2, (args: DvVal[]): DvVal => {
    const separator = args.length > 1 ? show(args[1]) : ', ';
    if (Array.isArray(args[0])) {
      return joinText(args[0] as (Object | null)[], separator);
    }
    return show(args[0] === null ? '' : args[0]);
  }));
  out.set('contains', FnSpec.of(2, 2, (args: DvVal[]): DvVal => containsValue(args[0], args[1])));
  out.set('length', FnSpec.of(1, 1, (args: DvVal[]): DvVal => lengthOf(args[0])));
  out.set('sin', FnSpec.of(1, 1, (args: DvVal[]): DvVal => Math.sin(num(args[0]))));
  out.set('cos', FnSpec.of(1, 1, (args: DvVal[]): DvVal => Math.cos(num(args[0]))));
  out.set('tan', FnSpec.of(1, 1, (args: DvVal[]): DvVal => Math.tan(num(args[0]))));
  out.set('exp', FnSpec.of(1, 1, (args: DvVal[]): DvVal => Math.exp(num(args[0]))));
  out.set('ln', FnSpec.of(1, 1, (args: DvVal[]): DvVal => Math.log(num(args[0]))));
  out.set('log', FnSpec.of(1, 1, (args: DvVal[]): DvVal => Math.log10(num(args[0]))));
  out.set('log2', FnSpec.of(1, 1, (args: DvVal[]): DvVal => Math.log2(num(args[0]))));
  return out;
}

export const FUNCTIONS: Map<string, FnSpec> = buildFunctions();

function buildFormulaFunctions(): string[] {
  const out: string[] = [];
  FUNCTIONS.forEach((value: FnSpec, key: string) => {
    out.push(key);
  });
  return out;
}

function buildConstants(): Map<string, DvVal> {
  const out = new Map<string, DvVal>();
  out.set('true', true);
  out.set('false', false);
  return out;
}

function buildMathConstants(): Map<string, DvVal> {
  const out = new Map<string, DvVal>();
  out.set('PI', Math.PI);
  out.set('pi', Math.PI);
  out.set('E', Math.E);
  return out;
}

export const FORMULA_FUNCTIONS: string[] = buildFormulaFunctions();

const CONSTANTS: Map<string, DvVal> = buildConstants();

export const MATH_CONSTANTS: Map<string, DvVal> = buildMathConstants();

const MAX_NESTING: number = 64;

export function isName(value: DvVal | undefined): boolean {
  if (typeof value !== 'string') {
    return false;
  }
  const text = value as string;
  if (text.length === 0) {
    return false;
  }
  const first = text.charAt(0);
  const alpha = (first >= 'A' && first <= 'Z') || (first >= 'a' && first <= 'z') || first === '_';
  if (!alpha) {
    return false;
  }
  for (let i = 1; i < text.length; i += 1) {
    const ch = text.charAt(i);
    if (!((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch === '_')) {
      return false;
    }
  }
  return true;
}

/** Formula AST node. */
export class FNode {
  /** `'value' | 'name' | 'unary' | 'if' | 'call' | 'binary'`. */
  type: string = '';
  value: DvVal = null;
  name: string = '';
  op: string = '';
  left: FNode | undefined = undefined;
  right: FNode | undefined = undefined;
  inner: FNode | undefined = undefined;
  test: FNode | undefined = undefined;
  yes: FNode | undefined = undefined;
  no: FNode | undefined = undefined;
  args: FNode[] = [];

  static kind(type: string): FNode {
    const node = new FNode();
    node.type = type;
    return node;
  }
}

class FTok {
  kind: string = '';
  value: string = '';
  num: number = 0;
  at: number = 0;
}

const OPERATORS: string[] = ['==', '!=', '<=', '>=', '&&', '||', '**', '^', '+', '-', '*', '/', '%', '<', '>', '!', '?', ':', '(', ')', ','];

function isWs(ch: string): boolean {
  return ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r' || ch === '\f' || ch === '\v';
}

function isDigit(ch: string): boolean {
  return ch >= '0' && ch <= '9';
}

function matchNumber(source: string, at: number): number {
  const n = source.length;
  let i = at;
  let digits = 0;
  while (i < n && isDigit(source.charAt(i))) {
    i += 1;
    digits += 1;
  }
  if (i < n && source.charAt(i) === '.') {
    i += 1;
    while (i < n && isDigit(source.charAt(i))) {
      i += 1;
      digits += 1;
    }
  }
  if (digits === 0) {
    return -1;
  }
  if (i < n && (source.charAt(i) === 'e' || source.charAt(i) === 'E')) {
    let j = i + 1;
    if (j < n && (source.charAt(j) === '+' || source.charAt(j) === '-')) {
      j += 1;
    }
    let expDigits = 0;
    while (j < n && isDigit(source.charAt(j))) {
      j += 1;
      expDigits += 1;
    }
    if (expDigits > 0) {
      i = j;
    }
  }
  return i;
}

function matchName(source: string, at: number): number {
  const n = source.length;
  const first = source.charAt(at);
  const alpha = (first >= 'A' && first <= 'Z') || (first >= 'a' && first <= 'z') || first === '_';
  if (!alpha) {
    return -1;
  }
  let i = at + 1;
  while (i < n) {
    const ch = source.charAt(i);
    if ((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || isDigit(ch) || ch === '_') {
      i += 1;
    } else {
      break;
    }
  }
  return i;
}

function tokenizeFormula(source: string): FTok[] {
  const tokens: FTok[] = [];
  let at = 0;
  while (at < source.length) {
    const ch = source.charAt(at);
    if (isWs(ch)) {
      at += 1;
      continue;
    }
    const numEnd = matchNumber(source, at);
    if (numEnd >= 0) {
      const tok = new FTok();
      tok.kind = 'number';
      tok.num = Number(source.substring(at, numEnd));
      tok.at = at;
      tokens.push(tok);
      at = numEnd;
      continue;
    }
    const nameEnd = matchName(source, at);
    if (nameEnd >= 0) {
      const tok = new FTok();
      tok.kind = 'name';
      tok.value = source.substring(at, nameEnd);
      tok.at = at;
      tokens.push(tok);
      at = nameEnd;
      continue;
    }
    if (ch === '"' || ch === "'") {
      let end = at + 1;
      let text = '';
      while (end < source.length && source.charAt(end) !== ch) {
        if (source.charAt(end) === '\\' && end + 1 < source.length) {
          text += source.charAt(end + 1);
          end += 2;
          continue;
        }
        text += source.charAt(end);
        end += 1;
      }
      if (end >= source.length) {
        fail(`unclosed string at ${at + 1}`);
      }
      const tok = new FTok();
      tok.kind = 'string';
      tok.value = text;
      tok.at = at;
      tokens.push(tok);
      at = end + 1;
      continue;
    }
    let operator = '';
    for (let i = 0; i < OPERATORS.length; i += 1) {
      if (source.startsWith(OPERATORS[i], at)) {
        operator = OPERATORS[i];
        break;
      }
    }
    if (operator === '') {
      fail(`unexpected ${JSON.stringify(ch)} at ${at + 1}`);
    }
    const tok = new FTok();
    tok.kind = 'op';
    tok.value = operator;
    tok.at = at;
    tokens.push(tok);
    at += operator.length;
  }
  return tokens;
}

const BINARY: string[][] = [['||'], ['&&'], ['==', '!='], ['<', '<=', '>', '>='], ['+', '-'], ['*', '/', '%']];

class FormulaParser {
  private tokens: FTok[];
  private index: number = 0;
  private depth: number = 0;

  constructor(tokens: FTok[]) {
    this.tokens = tokens;
  }

  private peek(): FTok | undefined {
    return this.index < this.tokens.length ? this.tokens[this.index] : undefined;
  }

  private isOp(value: string): boolean {
    const tok = this.peek();
    return tok !== undefined && tok.kind === 'op' && tok.value === value;
  }

  private expect(value: string): void {
    if (!this.isOp(value)) {
      const tok = this.peek();
      fail(tok !== undefined ? `expected "${value}" at ${tok.at + 1}` : `expected "${value}" at the end`);
    }
    this.index += 1;
  }

  private nest(read: () => FNode): FNode {
    this.depth += 1;
    if (this.depth > MAX_NESTING) {
      fail(`nested more than ${MAX_NESTING} levels`);
    }
    const node = read();
    this.depth -= 1;
    return node;
  }

  private ternaryNode(): FNode {
    return this.nest((): FNode => {
      const test = this.binary(0);
      if (!this.isOp('?')) {
        return test;
      }
      this.index += 1;
      const yes = this.ternaryNode();
      this.expect(':');
      const node = FNode.kind('if');
      node.test = test;
      node.yes = yes;
      node.no = this.ternaryNode();
      return node;
    });
  }

  private binary(level: number): FNode {
    if (level === BINARY.length) {
      return this.unary();
    }
    let left = this.binary(level + 1);
    while (true) {
      const tok = this.peek();
      if (tok === undefined || tok.kind !== 'op' || BINARY[level].indexOf(tok.value) < 0) {
        break;
      }
      const op = tok.value;
      this.index += 1;
      const node = FNode.kind('binary');
      node.op = op;
      node.left = left;
      node.right = this.binary(level + 1);
      left = node;
    }
    return left;
  }

  private unary(): FNode {
    if (this.isOp('-') || this.isOp('!') || this.isOp('+')) {
      const tok = this.peek();
      const op = tok === undefined ? '' : tok.value;
      this.index += 1;
      return this.nest((): FNode => {
        const node = FNode.kind('unary');
        node.op = op;
        node.inner = this.unary();
        return node;
      });
    }
    return this.power();
  }

  private power(): FNode {
    const left = this.primary();
    if (this.isOp('**') || this.isOp('^')) {
      this.index += 1;
      return this.nest((): FNode => {
        const node = FNode.kind('binary');
        node.op = '**';
        node.left = left;
        node.right = this.unary();
        return node;
      });
    }
    return left;
  }

  private primary(): FNode {
    const token = this.peek();
    if (token === undefined) {
      fail('the formula ends too early');
    }
    const tok = token as FTok;
    this.index += 1;
    if (tok.kind === 'number' || tok.kind === 'string') {
      const node = FNode.kind('value');
      node.value = tok.kind === 'number' ? tok.num : tok.value;
      return node;
    }
    if (tok.kind === 'op' && tok.value === '(') {
      const inner = this.ternaryNode();
      this.expect(')');
      return inner;
    }
    if (tok.kind !== 'name') {
      fail(`unexpected "${tok.value}" at ${tok.at + 1}`);
    }
    if (!this.isOp('(')) {
      if (CONSTANTS.has(tok.value)) {
        const node = FNode.kind('value');
        node.value = CONSTANTS.get(tok.value) as DvVal;
        return node;
      }
      const node = FNode.kind('name');
      node.name = tok.value;
      return node;
    }
    const fn = FUNCTIONS.get(tok.value);
    if (fn === undefined) {
      fail(`unknown function "${tok.value}"; allowed: ${FORMULA_FUNCTIONS.join(', ')}`);
    }
    const spec = fn as FnSpec;
    this.index += 1;
    const args: FNode[] = [];
    if (!this.isOp(')')) {
      args.push(this.ternaryNode());
      while (this.isOp(',')) {
        this.index += 1;
        args.push(this.ternaryNode());
      }
    }
    this.expect(')');
    if (args.length < spec.min || (spec.max >= 0 && args.length > spec.max)) {
      const count = spec.min === spec.max ? String(spec.min) : (spec.max < 0 ? `at least ${spec.min}` : `${spec.min} or ${spec.max}`);
      const plural = spec.max === 1 ? '' : 's';
      fail(`${tok.value}() takes ${count} argument${plural}; got ${args.length}`);
    }
    const node = FNode.kind('call');
    node.name = tok.value;
    node.args = args;
    return node;
  }

  parse(): FNode {
    if (this.tokens.length === 0) {
      fail('the formula is empty');
    }
    const tree = this.ternaryNode();
    if (this.index < this.tokens.length) {
      const tok = this.peek();
      fail(`unexpected "${tok === undefined ? '' : tok.value}" at ${tok === undefined ? 0 : tok.at + 1}`);
    }
    return tree;
  }
}

function namesIn(node: FNode, found: Set<string>): void {
  if (node.type === 'name') {
    found.add(node.name);
  } else if (node.type === 'unary') {
    if (node.inner !== undefined) {
      namesIn(node.inner, found);
    }
  } else if (node.type === 'binary') {
    if (node.left !== undefined) {
      namesIn(node.left, found);
    }
    if (node.right !== undefined) {
      namesIn(node.right, found);
    }
  } else if (node.type === 'if') {
    if (node.test !== undefined) {
      namesIn(node.test, found);
    }
    if (node.yes !== undefined) {
      namesIn(node.yes, found);
    }
    if (node.no !== undefined) {
      namesIn(node.no, found);
    }
  } else if (node.type === 'call') {
    for (let i = 0; i < node.args.length; i += 1) {
      namesIn(node.args[i], found);
    }
  }
}

/** Result of `compileFormula`: `error` empty means success. */
export class FormulaCompile {
  tree: FNode | undefined = undefined;
  names: string[] = [];
  error: string = '';

  static failed(message: string): FormulaCompile {
    const out = new FormulaCompile();
    out.error = message;
    return out;
  }
}

export function compileFormula(source: string): FormulaCompile {
  try {
    const tree = new FormulaParser(tokenizeFormula(source)).parse();
    const found = new Set<string>();
    namesIn(tree, found);
    const out = new FormulaCompile();
    out.tree = tree;
    out.names = [];
    found.forEach((name: string) => {
      out.names.push(name);
    });
    return out;
  } catch (error) {
    if (error instanceof FormulaError) {
      return FormulaCompile.failed((error as FormulaError).message);
    }
    throw error as Error;
  }
}

/** A name -> value lookup. */
export type FormulaLookup = (name: string) => DvVal;

function truthy(value: DvVal): boolean {
  if (typeof value === 'string') {
    return (value as string) !== '';
  }
  if (value === null) {
    return false;
  }
  return Boolean(value);
}

function runNode(node: FNode, lookup: FormulaLookup): DvVal {
  if (node.type === 'value') {
    return node.value;
  }
  if (node.type === 'name') {
    return lookup(node.name);
  }
  if (node.type === 'unary') {
    const inner = runNode(node.inner as FNode, lookup);
    if (node.op === '!') {
      return !truthy(inner);
    }
    return node.op === '-' ? -num(inner) : num(inner);
  }
  if (node.type === 'if') {
    return truthy(runNode(node.test as FNode, lookup)) ? runNode(node.yes as FNode, lookup) : runNode(node.no as FNode, lookup);
  }
  if (node.type === 'call') {
    const spec = FUNCTIONS.get(node.name);
    if (spec === undefined) {
      return fail(`unknown function "${node.name}"`);
    }
    const values: DvVal[] = [];
    for (let i = 0; i < node.args.length; i += 1) {
      values.push(runNode(node.args[i], lookup));
    }
    return (spec as FnSpec).run(values);
  }
  return runBinary(node, lookup);
}

function runBinary(node: FNode, lookup: FormulaLookup): DvVal {
  if (node.op === '&&') {
    return truthy(runNode(node.left as FNode, lookup)) ? runNode(node.right as FNode, lookup) : false;
  }
  if (node.op === '||') {
    const left = runNode(node.left as FNode, lookup);
    return truthy(left) ? left : runNode(node.right as FNode, lookup);
  }
  const left = runNode(node.left as FNode, lookup);
  const right = runNode(node.right as FNode, lookup);
  if (node.op === '**') {
    return Math.pow(num(left), num(right));
  }
  if (node.op === '+') {
    if (typeof left === 'string' || typeof right === 'string') {
      return `${show(left)}${show(right)}`;
    }
    return num(left) + num(right);
  }
  if (node.op === '-') {
    return num(left) - num(right);
  }
  if (node.op === '*') {
    return num(left) * num(right);
  }
  if (node.op === '/') {
    return num(left) / num(right);
  }
  if (node.op === '%') {
    return num(left) % num(right);
  }
  if (node.op === '==') {
    return left === right;
  }
  if (node.op === '!=') {
    return left !== right;
  }
  if (node.op === '<') {
    return num(left) < num(right);
  }
  if (node.op === '<=') {
    return num(left) <= num(right);
  }
  if (node.op === '>') {
    return num(left) > num(right);
  }
  return num(left) >= num(right);
}

/** `show`: numbers lose float noise. */
export function show(value: DvVal): string {
  if (typeof value === 'number') {
    const n = value as number;
    return Number.isFinite(n) ? String(Number(n.toPrecision(12))) : String(n);
  }
  return String(value);
}

/** A view scope: input values plus `let` names computed on demand. */
class Scope {
  private inputs: Map<string, DvVal>;
  private lets: Map<string, FNode>;
  private done: Map<string, DvVal> = new Map<string, DvVal>();
  private busy: Set<string> = new Set<string>();

  constructor(inputs: Map<string, DvVal>, lets: Map<string, FNode>) {
    this.inputs = inputs;
    this.lets = lets;
  }

  lookup(name: string): DvVal {
    if (this.inputs.has(name)) {
      return this.inputs.get(name) as DvVal;
    }
    if (this.done.has(name)) {
      return this.done.get(name) as DvVal;
    }
    const tree = this.lets.get(name);
    if (tree === undefined) {
      if (MATH_CONSTANTS.has(name)) {
        return MATH_CONSTANTS.get(name) as DvVal;
      }
      return fail(`unknown name "${name}"`);
    }
    if (this.busy.has(name)) {
      return fail(`"${name}" refers to itself`);
    }
    this.busy.add(name);
    try {
      const value = runNode(tree, (item: string): DvVal => this.lookup(item));
      this.done.set(name, value);
      return value;
    } finally {
      this.busy.delete(name);
    }
  }
}

export function createScope(inputs: Map<string, DvVal>, lets: Map<string, FNode>): FormulaLookup {
  const scope = new Scope(inputs, lets);
  return (name: string): DvVal => scope.lookup(name);
}

/** Result of `evaluate`: `error` empty means success. */
export class EvalResult {
  value: DvVal = null;
  error: string = '';
}

export function evaluate(tree: FNode, lookup: FormulaLookup): EvalResult {
  try {
    const out = new EvalResult();
    out.value = runNode(tree, lookup);
    return out;
  } catch (error) {
    if (error instanceof FormulaError) {
      const out = new EvalResult();
      out.error = (error as FormulaError).message;
      return out;
    }
    if (error instanceof RangeError) {
      const out = new EvalResult();
      out.error = 'the formula is too deep to work out';
      return out;
    }
    throw error as Error;
  }
}
