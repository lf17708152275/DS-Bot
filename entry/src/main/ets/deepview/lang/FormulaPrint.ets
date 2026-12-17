// 移植自 `deep-view/lang/formula-print.js`：把公式 AST 打印回源码。
//
// 返回 `undefined` 表示该表达式不能作为公式。

import { AstNode } from './Ast';

function quote(value: string): string {
  let out = '';
  for (let i = 0; i < value.length; i += 1) {
    const ch = value.charAt(i);
    if (ch === '\\') {
      out += '\\\\';
    } else if (ch === '"') {
      out += '\\"';
    } else {
      out += ch;
    }
  }
  return `"${out}"`;
}

function wrap(text: string, root: boolean): string {
  return root ? text : `(${text})`;
}

function printNode(node: AstNode, root: boolean): string | undefined {
  if (node.k === 'Str') {
    return quote(typeof node.v === 'string' ? node.v as string : '');
  }
  if (node.k === 'Num') {
    return typeof node.v === 'number' ? String(node.v as number) : undefined;
  }
  if (node.k === 'Bool') {
    return node.v === true ? 'true' : 'false';
  }
  if (node.k === 'Ref') {
    return node.n;
  }
  if (node.k === 'Call') {
    const args: string[] = [];
    for (let i = 0; i < node.args.length; i += 1) {
      const text = printNode(node.args[i], false);
      if (text === undefined) {
        return undefined;
      }
      args.push(text);
    }
    return `${node.name}(${args.join(', ')})`;
  }
  if (node.k === 'BinOp') {
    if (node.left === undefined || node.right === undefined) {
      return undefined;
    }
    let left = printNode(node.left, false);
    const right = printNode(node.right, false);
    if (left === undefined || right === undefined) {
      return undefined;
    }
    if ((node.op === '**' || node.op === '^') && node.left.k === 'Num' && typeof node.left.v === 'number' && (node.left.v as number) < 0) {
      left = `(${left})`;
    }
    return wrap(`${left} ${node.op} ${right}`, root);
  }
  if (node.k === 'UnaryOp') {
    if (node.operand === undefined) {
      return undefined;
    }
    const operand = printNode(node.operand, false);
    if (operand === undefined) {
      return undefined;
    }
    return wrap(`${node.op}${operand}`, root);
  }
  if (node.k === 'Ternary') {
    if (node.cond === undefined || node.yes === undefined || node.no === undefined) {
      return undefined;
    }
    const cond = printNode(node.cond, false);
    const yes = printNode(node.yes, false);
    const no = printNode(node.no, false);
    if (cond === undefined || yes === undefined || no === undefined) {
      return undefined;
    }
    return wrap(`${cond} ? ${yes} : ${no}`, root);
  }
  return undefined;
}

/** RN `printFormula`。 */
export function printFormula(node: AstNode): string | undefined {
  return printNode(node, true);
}
