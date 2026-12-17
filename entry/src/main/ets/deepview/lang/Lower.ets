// 移植自 `deep-view/lang/lower.js`：把 AST 降级成归一化前的视图 JSON。
//
// 输出与 RN 同形：节点是 `Record<string, Object | null>`，公式是 `{ "=": "..." }`，
// 值可以是标量 / 数组 / 对象。`LvResult` 取代 JS 的 `{ ok, value } | { ok: false }`。

import {
  DvRec,
  DvVal,
  asList,
  asRec,
  isRec,
  recOf,
  setProp
} from '../DvTypes';
import {
  ANSWER_TYPES,
  DSL_COMPONENTS,
  DslSig,
  INPUT_SET,
  REQUIRED_PROPS,
  SKELETON_SHAPES
} from '../core/Registry';
import { compileFormula, FORMULA_FUNCTIONS, MATH_CONSTANTS } from '../core/Formula';
import { AstEntry, AstNode, LitResult, literalValue, walkAST } from './Ast';
import { printFormula } from './FormulaPrint';
import { DropItem, ParseResult, StmtRecord } from './Parser';

/** 一条错误：`{ line, message }`。 */
export class Problem {
  line: number = 0;
  message: string = '';

  static of(line: number, message: string): Problem {
    const item = new Problem();
    item.line = line;
    item.message = message;
    return item;
  }
}

/** 一个骨架占位：`{ path, index, shape }`。 */
export class Skeleton {
  path: number[] = [];
  index: number = 0;
  shape: string = '';
}

/** 降级结果（RN `lowerDeepUiLang` 的返回值）。 */
export class Lowered {
  view: DvRec | undefined = undefined;
  title: string | undefined = undefined;
  errors: Problem[] = [];
  unresolved: string[] = [];
  dropped: DropItem[] = [];
  incomplete: boolean = false;
  skeletons: Skeleton[] = [];
}

/** 一个名字解析到的终点语句。 */
class Terminal {
  id: string = '';
  expr: AstNode = new AstNode();
  line: number = 0;
}

/** `splitArgs` 的结果。 */
class Args {
  positional: AstNode[] = [];
  named: AstEntry[] = [];
}

/** `arraySource` 的结果。 */
class ArraySource {
  ok: boolean = false;
  els: AstNode[] = [];
}

/** 降级上下文。 */
class LowerCtx {
  parse: ParseResult;
  errors: Problem[] = [];
  unresolved: string[] = [];
  used: Set<string> = new Set<string>();
  stack: string[] = [];
  referenced: Set<string> = new Set<string>();
  bindings: Set<string> = new Set<string>();
  skeletons: Skeleton[] = [];
  placeholders: boolean = false;

  constructor(parse: ParseResult, placeholders: boolean) {
    this.parse = parse;
    this.placeholders = placeholders;
  }
}

class LvResult {
  ok: boolean = false;
  value: DvVal = null;
  placeholder: string = '';

  static ok(value: DvVal): LvResult {
    const out = new LvResult();
    out.ok = true;
    out.value = value;
    return out;
  }

  static skip(): LvResult {
    return new LvResult();
  }

  static pending(shape: string): LvResult {
    const out = new LvResult();
    out.placeholder = shape;
    return out;
  }
}

const ITEMS: Map<string, string[]> = buildItems();
const ID_ITEMS: Set<string> = buildIdItems();
const ID_TYPES: Set<string> = buildIdTypes();
const FORBIDDEN_KEYS: Set<string> = buildForbidden();

function buildItems(): Map<string, string[]> {
  const out = new Map<string, string[]>();
  out.set('Step', ['label', 'status', 'detail', 'time']);
  out.set('Source', ['label', 'url']);
  out.set('Col', ['key', 'label', 'format', 'currency']);
  out.set('Series', ['name', 'values', 'type']);
  out.set('Node', ['label', 'detail', 'tone']);
  out.set('Edge', ['source', 'target', 'label']);
  out.set('Option', ['label', 'value']);
  return out;
}

function buildIdItems(): Set<string> {
  const out = new Set<string>();
  out.add('Node');
  return out;
}

function buildIdTypes(): Set<string> {
  const out = new Set<string>();
  INPUT_SET.forEach((value: string) => out.add(value));
  ANSWER_TYPES.forEach((value: string) => out.add(value));
  return out;
}

function buildForbidden(): Set<string> {
  const out = new Set<string>();
  out.add('__proto__');
  out.add('constructor');
  out.add('prototype');
  return out;
}

function problem(ctx: LowerCtx, line: number, message: string): void {
  ctx.errors.push(Problem.of(line, message));
}

function unresolvedRef(ctx: LowerCtx, name: string, line: number): LvResult {
  ctx.unresolved.push(name);
  problem(ctx, line, `unknown name ${name}`);
  return LvResult.pending('block');
}

function claim(ctx: LowerCtx, id: string, line: number): boolean {
  if (ctx.stack.indexOf(id) >= 0) {
    problem(ctx, line, `"${id}" refers to itself`);
    return false;
  }
  if (ctx.used.has(id)) {
    problem(ctx, line, `"${id}" is used more than once`);
    return false;
  }
  ctx.used.add(id);
  ctx.stack.push(id);
  return true;
}

function enter(ctx: LowerCtx, id: string, line: number): boolean {
  if (ctx.stack.indexOf(id) >= 0) {
    problem(ctx, line, `"${id}" refers to itself`);
    return false;
  }
  ctx.stack.push(id);
  return true;
}

function release(ctx: LowerCtx, id: string): void {
  const at = ctx.stack.lastIndexOf(id);
  if (at >= 0) {
    ctx.stack.splice(at, 1);
  }
}

function resolveTerminal(ctx: LowerCtx, name: string, line: number): Terminal | undefined {
  let current = name;
  const seen = new Set<string>();
  while (true) {
    const stmt = ctx.parse.statements.get(current);
    if (stmt === undefined) {
      return undefined;
    }
    if (stmt.expr.k !== 'Ref') {
      const terminal = new Terminal();
      terminal.id = current;
      terminal.expr = stmt.expr;
      terminal.line = stmt.line;
      return terminal;
    }
    if (seen.has(current)) {
      problem(ctx, line, `"${name}" refers to itself`);
      return undefined;
    }
    seen.add(current);
    current = stmt.expr.n;
  }
}

function literalOf(ctx: LowerCtx, node: AstNode, seen: Set<string> | undefined = undefined): LitResult {
  const visited = seen === undefined ? new Set<string>() : seen;
  const direct = literalValue(node);
  if (direct.ok) {
    return direct;
  }
  if (node.k !== 'Ref' || visited.has(node.n)) {
    return LitResult.none();
  }
  visited.add(node.n);
  const stmt = ctx.parse.statements.get(node.n);
  return stmt === undefined ? LitResult.none() : literalOf(ctx, stmt.expr, visited);
}

function objectOf(ctx: LowerCtx, node: AstNode, seen: Set<string> | undefined = undefined): AstNode | undefined {
  const visited = seen === undefined ? new Set<string>() : seen;
  if (node.k === 'Obj') {
    return node;
  }
  if (node.k !== 'Ref' || visited.has(node.n)) {
    return undefined;
  }
  visited.add(node.n);
  const stmt = ctx.parse.statements.get(node.n);
  return stmt === undefined ? undefined : objectOf(ctx, stmt.expr, visited);
}

function arrayOf(ctx: LowerCtx, node: AstNode, seen: Set<string> | undefined = undefined): AstNode | undefined {
  const visited = seen === undefined ? new Set<string>() : seen;
  if (node.k === 'Arr') {
    return node;
  }
  if (node.k !== 'Ref' || visited.has(node.n)) {
    return undefined;
  }
  visited.add(node.n);
  const stmt = ctx.parse.statements.get(node.n);
  return stmt === undefined ? undefined : arrayOf(ctx, stmt.expr, visited);
}

function classify(expr: AstNode): string {
  if (literalValue(expr).ok) {
    return 'literal';
  }
  if (expr.k === 'Comp') {
    return ITEMS.get(expr.name) === undefined ? 'component' : 'item';
  }
  if (expr.k === 'Call' || expr.k === 'BinOp' || expr.k === 'UnaryOp' || expr.k === 'Ternary') {
    return 'formula';
  }
  return 'collection';
}

function splitArgs(ctx: LowerCtx, args: AstNode[]): Args {
  const out = new Args();
  const last = args.length > 0 ? args[args.length - 1] : undefined;
  const object = last === undefined ? undefined : objectOf(ctx, last);
  if (object !== undefined) {
    for (let i = 0; i < args.length - 1; i += 1) {
      out.positional.push(args[i]);
    }
    out.named = object.entries;
    return out;
  }
  for (let i = 0; i < args.length; i += 1) {
    out.positional.push(args[i]);
  }
  return out;
}

function chartKindOf(ctx: LowerCtx, call: AstNode): string | undefined {
  const args = splitArgs(ctx, call.args);
  let arg: AstNode | undefined = undefined;
  for (let i = 0; i < args.named.length; i += 1) {
    if (args.named[i].key === 'kind') {
      arg = args.named[i].value;
      break;
    }
  }
  if (arg === undefined && args.positional.length > 0) {
    arg = args.positional[0];
  }
  const literal = arg === undefined ? LitResult.none() : literalOf(ctx, arg);
  return literal.ok && typeof literal.value === 'string' ? (literal.value as string).trim().toLowerCase() : undefined;
}

function isIdComponent(ctx: LowerCtx, call: AstNode): boolean {
  const signature = DSL_COMPONENTS.get(call.name);
  if (signature === undefined) {
    return false;
  }
  const type = (signature as DslSig).type;
  if (ID_TYPES.has(type)) {
    return true;
  }
  return type === 'chart' && chartKindOf(ctx, call) === 'scatter';
}

function explicitIdOf(ctx: LowerCtx, call: AstNode): string | undefined {
  const args = splitArgs(ctx, call.args);
  for (let i = 0; i < args.named.length; i += 1) {
    if (args.named[i].key === 'id') {
      const literal = literalOf(ctx, args.named[i].value);
      return literal.ok && typeof literal.value === 'string' ? literal.value as string : undefined;
    }
  }
  return undefined;
}

function mathPointIds(ctx: LowerCtx, call: AstNode): string[] {
  const args = splitArgs(ctx, call.args);
  const out: string[] = [];
  let entry: AstNode | undefined = undefined;
  for (let i = 0; i < args.named.length; i += 1) {
    if (args.named[i].key === 'mathPoints') {
      entry = args.named[i].value;
      break;
    }
  }
  if (entry === undefined) {
    return out;
  }
  const points = arrayOf(ctx, entry);
  if (points === undefined) {
    return out;
  }
  for (let i = 0; i < points.els.length; i += 1) {
    const point = objectOf(ctx, points.els[i]);
    if (point === undefined) {
      continue;
    }
    for (let j = 0; j < point.entries.length; j += 1) {
      if (point.entries[j].key === 'id') {
        const literal = literalOf(ctx, point.entries[j].value);
        if (literal.ok && typeof literal.value === 'string') {
          out.push(literal.value as string);
        }
      }
    }
  }
  return out;
}

function collectBindings(ctx: LowerCtx): Set<string> {
  const names = new Set<string>();
  ctx.parse.statements.forEach((stmt: StmtRecord) => {
    walkAST(stmt.expr, (node: AstNode) => {
      if (node.k !== 'Comp') {
        return;
      }
      const signature = DSL_COMPONENTS.get(node.name);
      if (signature === undefined) {
        return;
      }
      const explicit = explicitIdOf(ctx, node);
      if (isIdComponent(ctx, node)) {
        if (explicit !== undefined) {
          names.add(explicit);
        }
        if (node === stmt.expr) {
          names.add(stmt.id);
        }
      }
      if ((signature as DslSig).type === 'math') {
        const points = mathPointIds(ctx, node);
        for (let i = 0; i < points.length; i += 1) {
          names.add(`${points[i]}X`);
          names.add(`${points[i]}Y`);
        }
      }
    });
  });
  return names;
}

function cloneAst(node: AstNode): AstNode {
  const out = new AstNode();
  out.k = node.k;
  out.v = node.v;
  out.n = node.n;
  out.name = node.name;
  out.args = node.args;
  out.els = node.els;
  out.entries = node.entries;
  out.left = node.left;
  out.right = node.right;
  out.op = node.op;
  out.operand = node.operand;
  out.cond = node.cond;
  out.yes = node.yes;
  out.no = node.no;
  return out;
}

function mapAst(node: AstNode, fn: (node: AstNode) => AstNode): AstNode {
  const mapped = fn(node);
  const out = cloneAst(mapped);
  if (mapped.k === 'BinOp') {
    if (mapped.left !== undefined) {
      out.left = mapAst(mapped.left, fn);
    }
    if (mapped.right !== undefined) {
      out.right = mapAst(mapped.right, fn);
    }
    return out;
  }
  if (mapped.k === 'UnaryOp') {
    if (mapped.operand !== undefined) {
      out.operand = mapAst(mapped.operand, fn);
    }
    return out;
  }
  if (mapped.k === 'Ternary') {
    if (mapped.cond !== undefined) {
      out.cond = mapAst(mapped.cond, fn);
    }
    if (mapped.yes !== undefined) {
      out.yes = mapAst(mapped.yes, fn);
    }
    if (mapped.no !== undefined) {
      out.no = mapAst(mapped.no, fn);
    }
    return out;
  }
  if (mapped.k === 'Comp' || mapped.k === 'Call') {
    const args: AstNode[] = [];
    for (let i = 0; i < mapped.args.length; i += 1) {
      args.push(mapAst(mapped.args[i], fn));
    }
    out.args = args;
    return out;
  }
  if (mapped.k === 'Arr') {
    const els: AstNode[] = [];
    for (let i = 0; i < mapped.els.length; i += 1) {
      els.push(mapAst(mapped.els[i], fn));
    }
    out.els = els;
    return out;
  }
  if (mapped.k === 'Obj') {
    const entries: AstEntry[] = [];
    for (let i = 0; i < mapped.entries.length; i += 1) {
      entries.push(AstEntry.of(mapped.entries[i].key, mapAst(mapped.entries[i].value, fn)));
    }
    out.entries = entries;
    return out;
  }
  return out;
}

function substituteRef(ctx: LowerCtx, node: AstNode, line: number): AstNode {
  if (node.k !== 'Ref') {
    return node;
  }
  const terminal = resolveTerminal(ctx, node.n, line);
  if (terminal === undefined) {
    return node;
  }
  const kind = classify(terminal.expr);
  if (kind === 'literal') {
    return terminal.expr;
  }
  if (kind === 'formula') {
    return AstNode.ref(terminal.id);
  }
  if (kind === 'component') {
    const call = terminal.expr;
    if (isIdComponent(ctx, call)) {
      const explicit = explicitIdOf(ctx, call);
      return AstNode.ref(explicit !== undefined ? explicit : terminal.id);
    }
    return AstNode.ref(terminal.id);
  }
  return AstNode.ref(terminal.id);
}

function formulaText(ctx: LowerCtx, expr: AstNode, line: number): string | undefined {
  const substituted = mapAst(expr, (node: AstNode): AstNode => substituteRef(ctx, node, line));
  const names = new Set<string>();
  let bad = '';
  walkAST(substituted, (node: AstNode) => {
    if (node.k === 'Ref') {
      names.add(node.n);
    } else if (node.k === 'Call' && FORMULA_FUNCTIONS.indexOf(node.name) < 0) {
      if (bad === '') {
        bad = `unknown function "${node.name}"`;
      }
    }
  });
  if (bad !== '') {
    problem(ctx, line, bad);
    return undefined;
  }
  const nameList: string[] = [];
  names.forEach((name: string) => nameList.push(name));
  for (let i = 0; i < nameList.length; i += 1) {
    const name = nameList[i];
    if (ctx.bindings.has(name)) {
      continue;
    }
    const stmt = ctx.parse.statements.get(name);
    if (stmt !== undefined && stmt.expr.k !== 'Ref' && classify(stmt.expr) === 'formula') {
      ctx.referenced.add(name);
      continue;
    }
    if (MATH_CONSTANTS.has(name)) {
      continue;
    }
    if (stmt !== undefined) {
      problem(ctx, line, `"${name}" is not a value a formula can read`);
      return undefined;
    }
    unresolvedRef(ctx, name, line);
    return undefined;
  }
  return printFormula(substituted);
}

function notScalar(ctx: LowerCtx, line: number): LvResult {
  problem(ctx, line, 'expected a literal value here');
  return LvResult.skip();
}

function checkLiteralKeys(ctx: LowerCtx, node: AstNode, line: number): boolean {
  let ok = true;
  walkAST(node, (current: AstNode) => {
    if (current.k !== 'Obj') {
      return;
    }
    for (let i = 0; i < current.entries.length; i += 1) {
      if (!FORBIDDEN_KEYS.has(current.entries[i].key)) {
        continue;
      }
      problem(ctx, line, `"${current.entries[i].key}" cannot be a property name`);
      ok = false;
    }
  });
  return ok;
}

function setPropL(ctx: LowerCtx, target: DvRec, key: string, value: DvVal, line: number): void {
  if (FORBIDDEN_KEYS.has(key)) {
    problem(ctx, line, `"${key}" cannot be a property name`);
    return;
  }
  setProp(target, key, value);
}

function formulaMarker(text: string): DvRec {
  const out: DvRec = {};
  out['='] = text;
  return out;
}

function lowerValue(ctx: LowerCtx, expr: AstNode, line: number, scalarOnly: boolean = false, itemIds: boolean = false): LvResult {
  const literal = literalValue(expr);
  if (literal.ok) {
    return checkLiteralKeys(ctx, expr, line) ? LvResult.ok(literal.value) : LvResult.skip();
  }
  if (expr.k === 'Ref') {
    const terminal = resolveTerminal(ctx, expr.n, line);
    if (terminal === undefined) {
      if (ctx.bindings.has(expr.n) || MATH_CONSTANTS.has(expr.n)) {
        return scalarOnly ? notScalar(ctx, line) : LvResult.ok(formulaMarker(expr.n));
      }
      return unresolvedRef(ctx, expr.n, line);
    }
    const kind = classify(terminal.expr);
    if (kind === 'literal') {
      if (!checkLiteralKeys(ctx, terminal.expr, line)) {
        return LvResult.skip();
      }
      return LvResult.ok(literalValue(terminal.expr).value);
    }
    if (kind === 'formula') {
      ctx.referenced.add(terminal.id);
      return scalarOnly ? notScalar(ctx, line) : LvResult.ok(formulaMarker(terminal.id));
    }
    if (kind === 'component') {
      const call = terminal.expr;
      const signature = DSL_COMPONENTS.get(call.name);
      const type = signature === undefined ? undefined : (signature as DslSig).type;
      if (isIdComponent(ctx, call)) {
        const explicit = explicitIdOf(ctx, call);
        return scalarOnly ? notScalar(ctx, line) : LvResult.ok(formulaMarker(explicit !== undefined ? explicit : terminal.id));
      }
      if (type === 'badge') {
        if (scalarOnly) {
          return notScalar(ctx, line);
        }
        if (!claim(ctx, terminal.id, line)) {
          return LvResult.skip();
        }
        const lowered = lowerComponent(ctx, call, terminal.line, terminal.id, []);
        release(ctx, terminal.id);
        return lowered;
      }
      problem(ctx, line, `"${expr.n}" is a component; it cannot be used as a value`);
      return LvResult.skip();
    }
    if (kind === 'item') {
      if (itemIds) {
        return lowerNodeId(ctx, expr, line);
      }
      problem(ctx, line, `"${expr.n}" is an item; it belongs in a list`);
      return LvResult.skip();
    }
    if (!enter(ctx, terminal.id, line)) {
      return LvResult.skip();
    }
    const lowered = lowerValue(ctx, terminal.expr, terminal.line, scalarOnly, itemIds);
    release(ctx, terminal.id);
    return lowered;
  }
  if (expr.k === 'Arr') {
    const out: (Object | null)[] = [];
    for (let i = 0; i < expr.els.length; i += 1) {
      const lowered = lowerValue(ctx, expr.els[i], line, scalarOnly, itemIds);
      if (lowered.ok) {
        out.push(lowered.value);
      }
    }
    return LvResult.ok(out);
  }
  if (expr.k === 'Obj') {
    const out: DvRec = {};
    for (let i = 0; i < expr.entries.length; i += 1) {
      const lowered = lowerValue(ctx, expr.entries[i].value, line, scalarOnly, itemIds);
      if (lowered.ok) {
        setPropL(ctx, out, expr.entries[i].key, lowered.value, line);
      }
    }
    return LvResult.ok(out);
  }
  if (expr.k === 'Comp') {
    const signature = DSL_COMPONENTS.get(expr.name);
    if (signature !== undefined && (signature as DslSig).type === 'badge') {
      if (scalarOnly) {
        return notScalar(ctx, line);
      }
      return lowerComponent(ctx, expr, line, undefined, []);
    }
    problem(ctx, line, 'a component cannot be used as a value');
    return LvResult.skip();
  }
  if (expr.k === 'Call' || expr.k === 'BinOp' || expr.k === 'UnaryOp' || expr.k === 'Ternary') {
    if (scalarOnly) {
      return notScalar(ctx, line);
    }
    const text = formulaText(ctx, expr, line);
    return text === undefined ? LvResult.skip() : LvResult.ok(formulaMarker(text));
  }
  problem(ctx, line, 'expected a value');
  return LvResult.skip();
}

function arraySource(ctx: LowerCtx, expr: AstNode, line: number): ArraySource {
  const out = new ArraySource();
  if (expr.k === 'Arr') {
    out.ok = true;
    out.els = expr.els;
    return out;
  }
  if (expr.k === 'Ref') {
    const terminal = resolveTerminal(ctx, expr.n, line);
    if (terminal === undefined) {
      unresolvedRef(ctx, expr.n, line);
      return out;
    }
    const kind = classify(terminal.expr);
    if (kind === 'component' || kind === 'item') {
      out.ok = true;
      out.els = [expr];
      return out;
    }
    if (kind !== 'literal' && kind !== 'collection') {
      problem(ctx, line, `"${expr.n}" is not a list`);
      return out;
    }
    const entered = kind === 'collection';
    if (entered && !enter(ctx, terminal.id, line)) {
      return out;
    }
    const inner = arraySource(ctx, terminal.expr, terminal.line);
    if (entered) {
      release(ctx, terminal.id);
    }
    return inner;
  }
  out.ok = true;
  out.els = [expr];
  return out;
}

function lowerNode(ctx: LowerCtx, expr: AstNode, line: number, self: string | undefined, path: number[]): LvResult {
  if (expr.k === 'Comp') {
    return lowerComponent(ctx, expr, line, self, path);
  }
  if (expr.k === 'Ref') {
    const terminal = resolveTerminal(ctx, expr.n, line);
    if (terminal === undefined) {
      return unresolvedRef(ctx, expr.n, line);
    }
    if (classify(terminal.expr) !== 'component') {
      problem(ctx, line, `"${expr.n}" is not a component`);
      return LvResult.skip();
    }
    if (!claim(ctx, terminal.id, line)) {
      return LvResult.skip();
    }
    const lowered = lowerComponent(ctx, terminal.expr, terminal.line, terminal.id, path);
    release(ctx, terminal.id);
    return lowered;
  }
  problem(ctx, line, 'expected a component');
  return LvResult.skip();
}

class PendingBox {
  value: string = '';
}

function lowerComponent(ctx: LowerCtx, call: AstNode, line: number, self: string | undefined, path: number[]): LvResult {
  const signature = DSL_COMPONENTS.get(call.name);
  if (signature === undefined) {
    problem(ctx, line, ITEMS.get(call.name) === undefined ? `unknown component ${call.name}` : `${call.name}() is an item, not a component`);
    return LvResult.skip();
  }
  const sig = signature as DslSig;
  const args = splitArgs(ctx, call.args);
  if (args.positional.length > sig.params.length) {
    const most = sig.params.length;
    problem(ctx, line, `${call.name}() takes at most ${most} argument${most === 1 ? '' : 's'}; got ${args.positional.length}`);
    return LvResult.skip();
  }
  const mark = ctx.skeletons.length;
  const node: DvRec = {};
  node['type'] = sig.type;
  const pending = new PendingBox();

  const read = (key: string, arg: AstNode): void => {
    const before = ctx.unresolved.length;
    const lowered = lowerProp(ctx, sig.type, key, arg, line, path);
    const kind = sig.type === 'chart' ? chartKindOf(ctx, call) : undefined;
    const ownList = kind === 'scatter' && (key === 'data' || key === 'xKey' || key === 'yKey');
    const requiredList = REQUIRED_PROPS.get(sig.type);
    const required = (requiredList !== undefined && requiredList.indexOf(key) >= 0) || ownList;
    if (ctx.placeholders && ctx.unresolved.length > before && required && (!lowered.ok || key !== 'children')) {
      if (pending.value === '') {
        const shape = SKELETON_SHAPES.get(sig.type);
        pending.value = shape === undefined ? 'block' : (shape as string);
      }
      return;
    }
    if (lowered.ok) {
      setPropL(ctx, node, key, lowered.value, line);
    }
  };

  for (let i = 0; i < args.positional.length; i += 1) {
    read(sig.params[i], args.positional[i]);
  }
  for (let i = 0; i < args.named.length; i += 1) {
    read(args.named[i].key, args.named[i].value);
  }
  if (pending.value !== '') {
    while (ctx.skeletons.length > mark) {
      ctx.skeletons.pop();
    }
    return LvResult.pending(pending.value);
  }
  if (self !== undefined && isIdComponent(ctx, call) && node['id'] === undefined) {
    node['id'] = self;
  }
  return LvResult.ok(node);
}

function lowerProp(ctx: LowerCtx, type: string, key: string, expr: AstNode, line: number, path: number[]): LvResult {
  if (key === 'children') {
    return lowerChildren(ctx, expr, line, path, type === 'tabs' ? 2 : 1);
  }
  if (key === 'rows') {
    return lowerRows(ctx, expr, line);
  }
  if (key === 'items') {
    return lowerItems(ctx, type === 'sources' ? 'Source' : 'Step', expr, line, undefined);
  }
  if (key === 'nodes') {
    return lowerItems(ctx, 'Node', expr, line, undefined);
  }
  if (key === 'groups') {
    return type === 'flow' ? lowerValue(ctx, expr, line, false, true) : lowerValue(ctx, expr, line);
  }
  if (key === 'edges') {
    return lowerItems(ctx, 'Edge', expr, line, undefined);
  }
  if (key === 'options') {
    return lowerItems(ctx, 'Option', expr, line, type === 'options' ? 'description' : 'value');
  }
  if (key === 'curves') {
    const lowered = lowerValue(ctx, expr, line);
    if (lowered.ok && type === 'math') {
      recordCurveRefs(ctx, lowered.value);
    }
    return lowered;
  }
  if (key === 'columns') {
    return lowerItems(ctx, 'Col', expr, line, undefined);
  }
  if (key === 'series') {
    return lowerItems(ctx, 'Series', expr, line, undefined);
  }
  if (key === 'categories') {
    return lowerScalars(ctx, expr, line);
  }
  if (key === 'let') {
    return lowerLetProp(ctx, expr, line);
  }
  if (key === 'id') {
    return lowerId(ctx, expr, line);
  }
  return lowerValue(ctx, expr, line);
}

function lowerChildren(ctx: LowerCtx, expr: AstNode, line: number, path: number[], minChildren: number = 1): LvResult {
  const source = arraySource(ctx, expr, line);
  if (!source.ok) {
    return LvResult.skip();
  }
  const mark = ctx.skeletons.length;
  const children: DvRec[] = [];
  const drawn = new PendingIndex();
  pushChildren(ctx, source.els, line, path, children, drawn);
  if (ctx.skeletons.length > mark && children.length < minChildren) {
    while (ctx.skeletons.length > mark) {
      ctx.skeletons.pop();
    }
    return LvResult.pending('block');
  }
  return LvResult.ok(children);
}

class PendingIndex {
  at: number = 0;
}

function pushChildren(ctx: LowerCtx, els: AstNode[], line: number, path: number[], out: DvRec[], drawn: PendingIndex): void {
  for (let i = 0; i < els.length; i += 1) {
    const element = els[i];
    if (element.k === 'Arr') {
      pushChildren(ctx, element.els, line, path, out, drawn);
      continue;
    }
    const childPath: number[] = [];
    for (let j = 0; j < path.length; j += 1) {
      childPath.push(path[j]);
    }
    childPath.push(out.length);
    const lowered = lowerNode(ctx, element, line, undefined, childPath);
    if (lowered.ok) {
      out.push(asRec(lowered.value));
      drawn.at += 1;
    } else if (ctx.placeholders && lowered.placeholder !== '') {
      const skeleton = new Skeleton();
      skeleton.path = path;
      skeleton.index = drawn.at;
      skeleton.shape = lowered.placeholder;
      ctx.skeletons.push(skeleton);
      drawn.at += 1;
    }
  }
}

function lowerItems(ctx: LowerCtx, itemName: string, expr: AstNode, line: number, valueKey: string | undefined): LvResult {
  const source = arraySource(ctx, expr, line);
  if (!source.ok) {
    return LvResult.skip();
  }
  const items: (Object | null)[] = [];
  for (let i = 0; i < source.els.length; i += 1) {
    const lowered = lowerItemElement(ctx, itemName, source.els[i], line, i, valueKey);
    if (lowered.ok) {
      items.push(lowered.value);
    }
  }
  return LvResult.ok(items);
}

function lowerItemElement(ctx: LowerCtx, itemName: string, element: AstNode, line: number, index: number, valueKey: string | undefined): LvResult {
  if (element.k === 'Comp') {
    if (element.name !== itemName) {
      problem(ctx, line, `expected ${itemName}() here`);
      return LvResult.skip();
    }
    return lowerItem(ctx, itemName, element, line, undefined, valueKey);
  }
  if (element.k === 'Obj') {
    const out: DvRec = {};
    for (let i = 0; i < element.entries.length; i += 1) {
      const entry = element.entries[i];
      const lowered = entry.key === 'id' ? lowerId(ctx, entry.value, line) : lowerValue(ctx, entry.value, line);
      if (lowered.ok) {
        setPropL(ctx, out, entry.key, lowered.value, line);
      }
    }
    return LvResult.ok(out);
  }
  if (element.k === 'Str' && itemName === 'Col') {
    const out: DvRec = {};
    out['key'] = `col_${index}`;
    out['label'] = element.v;
    return LvResult.ok(out);
  }
  if (element.k === 'Str' && itemName === 'Option') {
    return LvResult.ok(element.v);
  }
  if (element.k === 'Ref') {
    const terminal = resolveTerminal(ctx, element.n, line);
    if (terminal === undefined) {
      return unresolvedRef(ctx, element.n, line);
    }
    const kind = classify(terminal.expr);
    if (kind === 'literal') {
      if (!checkLiteralKeys(ctx, terminal.expr, line)) {
        return LvResult.skip();
      }
      return LvResult.ok(literalValue(terminal.expr).value);
    }
    if (kind === 'item') {
      const call = terminal.expr;
      if (call.name !== itemName) {
        problem(ctx, line, `expected ${itemName}() here`);
        return LvResult.skip();
      }
      const once = ID_ITEMS.has(itemName);
      const entered = once ? claim(ctx, terminal.id, line) : enter(ctx, terminal.id, line);
      if (!entered) {
        return LvResult.skip();
      }
      const lowered = lowerItem(ctx, itemName, call, terminal.line, terminal.id, valueKey);
      release(ctx, terminal.id);
      return lowered;
    }
    problem(ctx, line, `expected ${itemName}() where "${element.n}" is used`);
    return LvResult.skip();
  }
  return lowerValue(ctx, element, line);
}

function lowerItem(ctx: LowerCtx, itemName: string, call: AstNode, line: number, self: string | undefined, valueKey: string | undefined): LvResult {
  const params = ITEMS.get(itemName);
  if (params === undefined) {
    return LvResult.skip();
  }
  const args = splitArgs(ctx, call.args);
  if (args.positional.length > params.length) {
    const most = params.length;
    problem(ctx, line, `${itemName}() takes at most ${most} argument${most === 1 ? '' : 's'}; got ${args.positional.length}`);
    return LvResult.skip();
  }
  const item: DvRec = {};
  const read = (key: string, arg: AstNode): LvResult => {
    if (key === 'source' || key === 'target') {
      return lowerNodeId(ctx, arg, line);
    }
    if (key === 'id') {
      return lowerId(ctx, arg, line);
    }
    return lowerValue(ctx, arg, line);
  };
  for (let i = 0; i < args.positional.length; i += 1) {
    const key = params[i];
    const mapped = key === 'value' && valueKey !== undefined ? valueKey : key;
    const lowered = read(key, args.positional[i]);
    if (lowered.ok) {
      setPropL(ctx, item, mapped, lowered.value, line);
    }
  }
  for (let i = 0; i < args.named.length; i += 1) {
    const key = args.named[i].key;
    const mapped = key === 'value' && valueKey !== undefined ? valueKey : key;
    const lowered = read(key, args.named[i].value);
    if (lowered.ok) {
      setPropL(ctx, item, mapped, lowered.value, line);
    }
  }
  if (item['id'] === undefined && self !== undefined && ID_ITEMS.has(itemName)) {
    item['id'] = self;
  }
  if (ID_ITEMS.has(itemName) && item['id'] === undefined) {
    problem(ctx, line, `${itemName}() needs an id: name the statement or pass { id: "..." }`);
    return LvResult.skip();
  }
  return LvResult.ok(item);
}

function lowerNodeId(ctx: LowerCtx, expr: AstNode, line: number): LvResult {
  if (expr.k === 'Str') {
    return LvResult.ok(expr.v);
  }
  if (expr.k === 'Ref') {
    const terminal = resolveTerminal(ctx, expr.n, line);
    if (terminal === undefined) {
      return unresolvedRef(ctx, expr.n, line);
    }
    const kind = classify(terminal.expr);
    if (kind === 'literal') {
      const literal = literalValue(terminal.expr);
      if (typeof literal.value === 'string') {
        return LvResult.ok(literal.value);
      }
      problem(ctx, line, `"${expr.n}" is not a node name`);
      return LvResult.skip();
    }
    if (kind === 'item' || kind === 'component') {
      const explicit = explicitIdOf(ctx, terminal.expr);
      return LvResult.ok(explicit !== undefined ? explicit : terminal.id);
    }
    problem(ctx, line, `"${expr.n}" is not a node name`);
    return LvResult.skip();
  }
  problem(ctx, line, 'expected a node name');
  return LvResult.skip();
}

function lowerRows(ctx: LowerCtx, expr: AstNode, line: number): LvResult {
  const source = arraySource(ctx, expr, line);
  if (!source.ok) {
    return LvResult.skip();
  }
  const rows: (Object | null)[] = [];
  for (let i = 0; i < source.els.length; i += 1) {
    const row = source.els[i];
    if (row.k === 'Arr') {
      rows.push(cellsOf(ctx, row.els, line));
      continue;
    }
    if (row.k === 'Ref') {
      const terminal = resolveTerminal(ctx, row.n, line);
      if (terminal === undefined) {
        unresolvedRef(ctx, row.n, line);
        continue;
      }
      const kind = classify(terminal.expr);
      if (kind === 'literal') {
        if (!checkLiteralKeys(ctx, terminal.expr, line)) {
          continue;
        }
        const literal = literalValue(terminal.expr);
        if (Array.isArray(literal.value)) {
          rows.push(asList(literal.value));
        } else {
          problem(ctx, line, `"${row.n}" is not a row`);
        }
        continue;
      }
      if (kind === 'collection' && terminal.expr.k === 'Arr') {
        if (!enter(ctx, terminal.id, line)) {
          continue;
        }
        rows.push(cellsOf(ctx, terminal.expr.els, terminal.line));
        release(ctx, terminal.id);
        continue;
      }
    }
    problem(ctx, line, 'expected a row of cells');
  }
  return LvResult.ok(rows);
}

function cellsOf(ctx: LowerCtx, cells: AstNode[], line: number): (Object | null)[] {
  const out: (Object | null)[] = [];
  for (let i = 0; i < cells.length; i += 1) {
    const lowered = lowerValue(ctx, cells[i], line);
    if (lowered.ok) {
      out.push(lowered.value);
    }
  }
  return out;
}

function lowerScalars(ctx: LowerCtx, expr: AstNode, line: number): LvResult {
  const source = arraySource(ctx, expr, line);
  if (!source.ok) {
    return LvResult.skip();
  }
  const out: (Object | null)[] = [];
  for (let i = 0; i < source.els.length; i += 1) {
    const lowered = lowerValue(ctx, source.els[i], line, true, false);
    if (lowered.ok) {
      out.push(lowered.value);
    }
  }
  return LvResult.ok(out);
}

function recordFormulaStringRefs(ctx: LowerCtx, source: DvVal): void {
  if (typeof source !== 'string' || (source as string).trim() === '') {
    return;
  }
  const compiled = compileFormula(source as string);
  for (let i = 0; i < compiled.names.length; i += 1) {
    if (ctx.parse.statements.has(compiled.names[i])) {
      ctx.referenced.add(compiled.names[i]);
    }
  }
}

function recordCurveRefs(ctx: LowerCtx, curves: DvVal): void {
  const list: (Object | null)[] = Array.isArray(curves) ? curves as (Object | null)[] : [curves];
  for (let i = 0; i < list.length; i += 1) {
    const item = list[i];
    if (!isRec(item)) {
      continue;
    }
    const curve = asRec(item);
    recordFormulaStringRefs(ctx, curve['expression']);
    const parametric = recOf(curve, 'parametric');
    if (parametric !== undefined) {
      recordFormulaStringRefs(ctx, parametric['x']);
      recordFormulaStringRefs(ctx, parametric['y']);
    }
  }
}

function lowerLetProp(ctx: LowerCtx, expr: AstNode, line: number): LvResult {
  if (expr.k !== 'Obj') {
    problem(ctx, line, 'let expects an object of names to formulas');
    return LvResult.skip();
  }
  const out: DvRec = {};
  for (let i = 0; i < expr.entries.length; i += 1) {
    const entry = expr.entries[i];
    const literal = literalValue(entry.value);
    if (typeof literal.value === 'string' && literal.ok) {
      if (FORBIDDEN_KEYS.has(entry.key)) {
        problem(ctx, line, `"${entry.key}" cannot be a let name`);
      } else {
        out[entry.key] = literal.value;
        recordFormulaStringRefs(ctx, literal.value);
      }
      continue;
    }
    const text = formulaText(ctx, entry.value, line);
    if (text !== undefined) {
      if (FORBIDDEN_KEYS.has(entry.key)) {
        problem(ctx, line, `"${entry.key}" cannot be a let name`);
      } else {
        out[entry.key] = text;
      }
    }
  }
  return LvResult.ok(out);
}

function lowerId(ctx: LowerCtx, expr: AstNode, line: number): LvResult {
  const literal = literalOf(ctx, expr);
  if (literal.ok && typeof literal.value === 'string') {
    return LvResult.ok(literal.value);
  }
  problem(ctx, line, 'id must be a string');
  return LvResult.skip();
}

function readTitle(ctx: LowerCtx): string | undefined {
  const stmt = ctx.parse.statements.get('title');
  if (stmt === undefined) {
    return undefined;
  }
  let terminal: Terminal | undefined = undefined;
  if (stmt.expr.k === 'Ref') {
    terminal = resolveTerminal(ctx, stmt.expr.n, stmt.line);
  } else {
    const direct = new Terminal();
    direct.id = 'title';
    direct.expr = stmt.expr;
    direct.line = stmt.line;
    terminal = direct;
  }
  if (terminal === undefined) {
    return undefined;
  }
  const literal = literalValue(terminal.expr);
  if (literal.ok && typeof literal.value === 'string') {
    return literal.value as string;
  }
  problem(ctx, stmt.line, 'title must be a string');
  return undefined;
}

function collectLets(ctx: LowerCtx): Map<string, string> {
  const lets = new Map<string, string>();
  const seen = new Set<string>();
  const queue: string[] = [];
  ctx.referenced.forEach((name: string) => queue.push(name));
  while (queue.length > 0) {
    const name = queue.pop() as string;
    if (seen.has(name)) {
      continue;
    }
    seen.add(name);
    const stmt = ctx.parse.statements.get(name);
    if (stmt === undefined || stmt.expr.k === 'Ref') {
      continue;
    }
    if (classify(stmt.expr) !== 'formula') {
      continue;
    }
    const text = formulaText(ctx, stmt.expr, stmt.line);
    if (text !== undefined) {
      lets.set(name, text);
    }
    ctx.referenced.forEach((next: string) => {
      if (!seen.has(next)) {
        queue.push(next);
      }
    });
  }
  return lets;
}

function withLets(view: DvRec, lets: Map<string, string>, skeletons: Skeleton[]): DvRec {
  if (lets.size === 0) {
    return view;
  }
  const entries: DvRec = {};
  lets.forEach((value: string, key: string) => {
    entries[key] = value;
  });
  const type = view['type'];
  if (type === 'stack' || type === 'row') {
    const existing = recOf(view, 'let');
    const merged: DvRec = existing === undefined ? {} : existing;
    lets.forEach((value: string, key: string) => {
      merged[key] = value;
    });
    view['let'] = merged;
    return view;
  }
  for (let i = 0; i < skeletons.length; i += 1) {
    const shifted: number[] = [0];
    for (let j = 0; j < skeletons[i].path.length; j += 1) {
      shifted.push(skeletons[i].path[j]);
    }
    skeletons[i].path = shifted;
  }
  const wrapper: DvRec = {};
  wrapper['type'] = 'stack';
  wrapper['let'] = entries;
  const children: (Object | null)[] = [view];
  wrapper['children'] = children;
  return wrapper;
}

/** RN `lowerDeepUiLang`。 */
export function lowerDeepUiLang(parse: ParseResult, placeholders: boolean = false): Lowered {
  const ctx = new LowerCtx(parse, placeholders);
  ctx.bindings = collectBindings(ctx);
  const title = readTitle(ctx);
  let view: DvRec | undefined = undefined;
  const root = parse.statements.get('root');
  if (root !== undefined && claim(ctx, 'root', root.line)) {
    const lowered = lowerNode(ctx, root.expr, root.line, 'root', []);
    release(ctx, 'root');
    if (lowered.ok) {
      view = asRec(lowered.value);
    }
  }
  if (view !== undefined) {
    view = withLets(view, collectLets(ctx), ctx.skeletons);
  }
  const out = new Lowered();
  out.view = view;
  out.title = title;
  out.errors = ctx.errors;
  out.unresolved = [];
  const unresolvedSeen = new Set<string>();
  for (let i = 0; i < ctx.unresolved.length; i += 1) {
    if (!unresolvedSeen.has(ctx.unresolved[i])) {
      unresolvedSeen.add(ctx.unresolved[i]);
      out.unresolved.push(ctx.unresolved[i]);
    }
  }
  out.dropped = parse.dropped;
  out.incomplete = parse.incomplete;
  out.skeletons = ctx.skeletons;
  return out;
}
