// 移植自 `deep-view/lang/ast.js`。
//
// JS 的 AST 节点是 `{ k: '...', ... }` 松散对象；ArkTS 落成一个具名类 `AstNode`，
// `k` 是判别字段（`'Str'|'Num'|'Bool'|'Null'|'Ref'|'Call'|'Comp'|'Arr'|'Obj'|'BinOp'|'UnaryOp'|'Ternary'`），
// 各分支用到的字段并集都放在类上，未用到的保持默认值。

import { DvRec, DvVal, asList, setProp } from '../DvTypes';

/** 对象字面量的一个 `key: value` 项（RN `[key, node]` 元组）。 */
export class AstEntry {
  key: string = '';
  value: AstNode = new AstNode();

  static of(key: string, value: AstNode): AstEntry {
    const entry = new AstEntry();
    entry.key = key;
    entry.value = value;
    return entry;
  }
}

export class AstNode {
  /** 判别字段。 */
  k: string = '';
  /** Str / Num / Bool 的字面量值。 */
  v: DvVal = null;
  /** Ref 的名字。 */
  n: string = '';
  /** Comp / Call 的名字。 */
  name: string = '';
  args: AstNode[] = [];
  els: AstNode[] = [];
  entries: AstEntry[] = [];
  left: AstNode | undefined = undefined;
  right: AstNode | undefined = undefined;
  op: string = '';
  operand: AstNode | undefined = undefined;
  cond: AstNode | undefined = undefined;
  yes: AstNode | undefined = undefined;
  no: AstNode | undefined = undefined;

  static kind(k: string): AstNode {
    const node = new AstNode();
    node.k = k;
    return node;
  }

  static ofValue(k: string, v: DvVal): AstNode {
    const node = new AstNode();
    node.k = k;
    node.v = v;
    return node;
  }

  static ref(name: string): AstNode {
    const node = new AstNode();
    node.k = 'Ref';
    node.n = name;
    return node;
  }
}

/** 字面量求值结果：`ok` = 是字面量，`value` 为其值（可为 null）。 */
export class LitResult {
  ok: boolean = false;
  value: DvVal = null;

  static none(): LitResult {
    return new LitResult();
  }

  static some(value: DvVal): LitResult {
    const result = new LitResult();
    result.ok = true;
    result.value = value;
    return result;
  }
}

/** RN `walkAST`：前序遍历（用显式栈，避免递归深度）。 */
export function walkAST(node: AstNode, visit: (current: AstNode) => void): void {
  const stack: AstNode[] = [node];
  while (stack.length > 0) {
    const current = stack.pop();
    if (current === undefined) {
      continue;
    }
    visit(current);
    if (current.k === 'Comp' || current.k === 'Call') {
      for (let i = current.args.length - 1; i >= 0; i -= 1) {
        stack.push(current.args[i]);
      }
    } else if (current.k === 'Arr') {
      for (let i = current.els.length - 1; i >= 0; i -= 1) {
        stack.push(current.els[i]);
      }
    } else if (current.k === 'Obj') {
      for (let i = current.entries.length - 1; i >= 0; i -= 1) {
        stack.push(current.entries[i].value);
      }
    } else if (current.k === 'BinOp') {
      if (current.right !== undefined) {
        stack.push(current.right);
      }
      if (current.left !== undefined) {
        stack.push(current.left);
      }
    } else if (current.k === 'UnaryOp') {
      if (current.operand !== undefined) {
        stack.push(current.operand);
      }
    } else if (current.k === 'Ternary') {
      if (current.no !== undefined) {
        stack.push(current.no);
      }
      if (current.yes !== undefined) {
        stack.push(current.yes);
      }
      if (current.cond !== undefined) {
        stack.push(current.cond);
      }
    }
  }
}

const MAX_LITERAL_DEPTH: number = 64;

/** RN `literalValue`：字面量树 → 值；任何非字面量节点返回 `LitResult.none()`。 */
export function literalValue(node: AstNode, depth: number = 0): LitResult {
  if (depth > MAX_LITERAL_DEPTH) {
    return LitResult.none();
  }
  if (node.k === 'Str' || node.k === 'Num' || node.k === 'Bool') {
    return LitResult.some(node.v);
  }
  if (node.k === 'Null') {
    return LitResult.some(null);
  }
  if (node.k === 'Arr') {
    const out: (Object | null)[] = [];
    for (let i = 0; i < node.els.length; i += 1) {
      const literal = literalValue(node.els[i], depth + 1);
      if (!literal.ok) {
        return LitResult.none();
      }
      out.push(literal.value);
    }
    return LitResult.some(out);
  }
  if (node.k === 'Obj') {
    const out: DvRec = {};
    for (let i = 0; i < node.entries.length; i += 1) {
      const entry = node.entries[i];
      const literal = literalValue(entry.value, depth + 1);
      if (!literal.ok) {
        return LitResult.none();
      }
      setProp(out, entry.key, literal.value);
    }
    return LitResult.some(out);
  }
  return LitResult.none();
}

/** 把一个数组值当作 JSON 数组（供 lower 使用）。 */
export function valueList(value: DvVal): (Object | null)[] {
  return asList(value);
}
