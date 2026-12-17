// 移植自 `deep-view/lang/expressions.js`。
//
// JS 用闭包 + 嵌套函数写递归下降；ArkTS 禁嵌套函数声明，改成一个私有类
// `ExprParser`（字段 tokens/pos/problem/depth），方法一一对应原函数。

import { AstEntry, AstNode } from './Ast';
import { EOF_TOKEN, T, Token } from './Tokens';

const PREC_TERNARY: number = 1;
const PREC_OR: number = 2;
const PREC_AND: number = 3;
const PREC_EQ: number = 4;
const PREC_CMP: number = 5;
const PREC_ADD: number = 6;
const PREC_MUL: number = 7;
const MAX_EXPR_DEPTH: number = 64;

/** RN `parseExpressionChecked` 的结果：`problem` 为空串表示无错。 */
export class ExprResult {
  node: AstNode = new AstNode();
  problem: string = '';
}

function punctOf(t: number): string {
  if (t === T.LParen) {
    return '"("';
  }
  if (t === T.RParen) {
    return '")"';
  }
  if (t === T.LBrack) {
    return '"["';
  }
  if (t === T.RBrack) {
    return '"]"';
  }
  if (t === T.LBrace) {
    return '"{"';
  }
  if (t === T.RBrace) {
    return '"}"';
  }
  if (t === T.Comma) {
    return '","';
  }
  if (t === T.Colon) {
    return '":"';
  }
  if (t === T.Equals) {
    return '"="';
  }
  if (t === T.Dot) {
    return '"."';
  }
  if (t === T.Plus) {
    return '"+"';
  }
  if (t === T.Minus) {
    return '"-"';
  }
  if (t === T.Star) {
    return '"*"';
  }
  if (t === T.Slash) {
    return '"/"';
  }
  if (t === T.Percent) {
    return '"%"';
  }
  if (t === T.EqEq) {
    return '"=="';
  }
  if (t === T.NotEq) {
    return '"!="';
  }
  if (t === T.Greater) {
    return '">"';
  }
  if (t === T.Less) {
    return '"<"';
  }
  if (t === T.GreaterEq) {
    return '">="';
  }
  if (t === T.LessEq) {
    return '"<="';
  }
  if (t === T.And) {
    return '"&&"';
  }
  if (t === T.Or) {
    return '"||"';
  }
  if (t === T.Not) {
    return '"!"';
  }
  if (t === T.Question) {
    return '"?"';
  }
  if (t === T.Pow) {
    return '"**"';
  }
  if (t === T.Caret) {
    return '"^"';
  }
  return 'token';
}

/** RN `tokenText`。 */
function tokenText(tok: Token): string {
  if (tok.t === T.Newline || tok.t === T.EOF) {
    return 'end of line';
  }
  if (tok.t === T.Str) {
    return JSON.stringify(tok.text);
  }
  if (tok.t === T.Num) {
    return String(tok.num);
  }
  if (tok.t === T.Ident || tok.t === T.Type) {
    return tok.text;
  }
  if (tok.t === T.True) {
    return 'true';
  }
  if (tok.t === T.False) {
    return 'false';
  }
  if (tok.t === T.Null) {
    return 'null';
  }
  return punctOf(tok.t);
}

function isPower(tok: Token): boolean {
  return tok.t === T.Pow || tok.t === T.Caret;
}

class ExprParser {
  private tokens: Token[];
  private pos: number = 0;
  private problem: string = '';
  private depth: number = 0;

  constructor(tokens: Token[]) {
    this.tokens = tokens;
  }

  private fail(message: string): void {
    if (this.problem === '') {
      this.problem = message;
    }
  }

  private cur(): Token {
    return this.pos < this.tokens.length ? this.tokens[this.pos] : EOF_TOKEN;
  }

  private next(): Token {
    return this.pos + 1 < this.tokens.length ? this.tokens[this.pos + 1] : EOF_TOKEN;
  }

  private adv(): Token {
    const tok = this.cur();
    this.pos += 1;
    return tok;
  }

  private getInfixPrec(tok: Token): number {
    switch (tok.t) {
      case T.Question:
        return PREC_TERNARY;
      case T.Or:
        return PREC_OR;
      case T.And:
        return PREC_AND;
      case T.EqEq:
      case T.NotEq:
        return PREC_EQ;
      case T.Greater:
      case T.Less:
      case T.GreaterEq:
      case T.LessEq:
        return PREC_CMP;
      case T.Plus:
      case T.Minus:
        return PREC_ADD;
      case T.Star:
      case T.Slash:
      case T.Percent:
        return PREC_MUL;
      default:
        return 0;
    }
  }

  run(): ExprResult {
    const node = this.parseExpr(0);
    if (this.problem === '' && this.pos < this.tokens.length) {
      this.fail(`unexpected ${tokenText(this.cur())}`);
    }
    const result = new ExprResult();
    result.node = node;
    result.problem = this.problem;
    return result;
  }

  private parseExpr(minPrec: number): AstNode {
    if (this.depth >= MAX_EXPR_DEPTH) {
      this.fail(`expression nesting exceeds limit of ${MAX_EXPR_DEPTH}`);
      this.pos = this.tokens.length;
      return AstNode.kind('Null');
    }
    this.depth += 1;
    let left = this.parsePrefix();
    while (this.getInfixPrec(this.cur()) > minPrec) {
      left = this.parseInfix(left);
    }
    this.depth -= 1;
    return left;
  }

  private parsePrefix(): AstNode {
    return this.parseUnary();
  }

  private parseUnary(): AstNode {
    if (this.depth >= MAX_EXPR_DEPTH) {
      this.fail(`expression nesting exceeds limit of ${MAX_EXPR_DEPTH}`);
      this.pos = this.tokens.length;
      return AstNode.kind('Null');
    }
    const tok = this.cur();
    if (tok.t === T.Not || tok.t === T.Minus || tok.t === T.Plus) {
      const op = tok.t === T.Not ? '!' : (tok.t === T.Minus ? '-' : '+');
      this.adv();
      this.depth += 1;
      const node = AstNode.kind('UnaryOp');
      node.op = op;
      node.operand = this.parseUnary();
      this.depth -= 1;
      return node;
    }
    if (tok.t === T.Num && tok.num < 0 && isPower(this.next())) {
      const base = this.adv();
      const op = this.adv();
      const power = AstNode.kind('BinOp');
      power.op = op.t === T.Pow ? '**' : '^';
      power.left = AstNode.ofValue('Num', -base.num);
      power.right = this.parseUnary();
      const node = AstNode.kind('UnaryOp');
      node.op = '-';
      node.operand = power;
      return node;
    }
    return this.parsePower();
  }

  private parsePower(): AstNode {
    const left = this.parsePrimary();
    const tok = this.cur();
    if (tok.t === T.Pow || tok.t === T.Caret) {
      this.adv();
      const node = AstNode.kind('BinOp');
      node.op = tok.t === T.Pow ? '**' : '^';
      node.left = left;
      node.right = this.parseUnary();
      return node;
    }
    return left;
  }

  private parsePrimary(): AstNode {
    const tok = this.cur();
    if (tok.t === T.Str) {
      this.adv();
      return AstNode.ofValue('Str', tok.text);
    }
    if (tok.t === T.Num) {
      this.adv();
      return AstNode.ofValue('Num', tok.num);
    }
    if (tok.t === T.True) {
      this.adv();
      return AstNode.ofValue('Bool', true);
    }
    if (tok.t === T.False) {
      this.adv();
      return AstNode.ofValue('Bool', false);
    }
    if (tok.t === T.Null) {
      this.adv();
      return AstNode.kind('Null');
    }
    if (tok.t === T.LBrack) {
      return this.parseArr();
    }
    if (tok.t === T.LBrace) {
      return this.parseObj();
    }
    if (tok.t === T.Type) {
      if (this.next().t === T.LParen) {
        return this.parseCall('Comp');
      }
      this.adv();
      return AstNode.ref(tok.text);
    }
    if (tok.t === T.Ident) {
      if (this.next().t === T.LParen) {
        return this.parseCall('Call');
      }
      this.adv();
      return AstNode.ref(tok.text);
    }
    if (tok.t === T.LParen) {
      this.adv();
      const inner = this.parseExpr(0);
      if (this.cur().t === T.RParen) {
        this.adv();
      } else {
        this.fail('unclosed "("');
      }
      return inner;
    }
    this.fail(`unexpected ${tokenText(tok)}`);
    this.adv();
    return AstNode.kind('Null');
  }

  private parseInfix(left: AstNode): AstNode {
    const tok = this.cur();
    if (tok.t === T.Plus) {
      this.adv();
      return this.binOp('+', left, this.parseExpr(PREC_ADD));
    }
    if (tok.t === T.Minus) {
      this.adv();
      return this.binOp('-', left, this.parseExpr(PREC_ADD));
    }
    if (tok.t === T.Star) {
      this.adv();
      return this.binOp('*', left, this.parseExpr(PREC_MUL));
    }
    if (tok.t === T.Slash) {
      this.adv();
      return this.binOp('/', left, this.parseExpr(PREC_MUL));
    }
    if (tok.t === T.Percent) {
      this.adv();
      return this.binOp('%', left, this.parseExpr(PREC_MUL));
    }
    if (tok.t === T.EqEq) {
      this.adv();
      return this.binOp('==', left, this.parseExpr(PREC_EQ));
    }
    if (tok.t === T.NotEq) {
      this.adv();
      return this.binOp('!=', left, this.parseExpr(PREC_EQ));
    }
    if (tok.t === T.Greater) {
      this.adv();
      return this.binOp('>', left, this.parseExpr(PREC_CMP));
    }
    if (tok.t === T.Less) {
      this.adv();
      return this.binOp('<', left, this.parseExpr(PREC_CMP));
    }
    if (tok.t === T.GreaterEq) {
      this.adv();
      return this.binOp('>=', left, this.parseExpr(PREC_CMP));
    }
    if (tok.t === T.LessEq) {
      this.adv();
      return this.binOp('<=', left, this.parseExpr(PREC_CMP));
    }
    if (tok.t === T.And) {
      this.adv();
      return this.binOp('&&', left, this.parseExpr(PREC_AND));
    }
    if (tok.t === T.Or) {
      this.adv();
      return this.binOp('||', left, this.parseExpr(PREC_OR));
    }
    if (tok.t === T.Question) {
      this.adv();
      const yes = this.parseExpr(0);
      if (this.cur().t === T.Colon) {
        this.adv();
      } else {
        this.fail('expected ":" in the conditional expression');
      }
      const no = this.parseExpr(0);
      const node = AstNode.kind('Ternary');
      node.cond = left;
      node.yes = yes;
      node.no = no;
      return node;
    }
    return left;
  }

  private binOp(op: string, left: AstNode, right: AstNode): AstNode {
    const node = AstNode.kind('BinOp');
    node.op = op;
    node.left = left;
    node.right = right;
    return node;
  }

  private parseCall(kind: string): AstNode {
    const nameTok = this.cur();
    const name = nameTok.text;
    this.adv();
    const args: AstNode[] = [];
    if (this.cur().t !== T.LParen) {
      this.fail(`expected "(" after ${name}`);
      return this.callNode(kind, name, args);
    }
    this.adv();
    while (this.cur().t !== T.RParen && this.cur().t !== T.EOF) {
      args.push(this.parseExpr(0));
      if (this.cur().t === T.Comma) {
        this.adv();
        continue;
      }
      if (this.cur().t !== T.RParen) {
        this.fail(`unexpected ${tokenText(this.cur())}`);
        break;
      }
    }
    if (this.cur().t === T.RParen) {
      this.adv();
    } else {
      this.fail('unclosed "("');
    }
    return this.callNode(kind, name, args);
  }

  private callNode(kind: string, name: string, args: AstNode[]): AstNode {
    const node = AstNode.kind(kind);
    node.name = name;
    node.args = args;
    return node;
  }

  private parseArr(): AstNode {
    this.adv();
    const els: AstNode[] = [];
    while (this.cur().t !== T.RBrack && this.cur().t !== T.EOF) {
      els.push(this.parseExpr(0));
      if (this.cur().t === T.Comma) {
        this.adv();
        continue;
      }
      if (this.cur().t !== T.RBrack) {
        this.fail(`unexpected ${tokenText(this.cur())}`);
        break;
      }
    }
    if (this.cur().t === T.RBrack) {
      this.adv();
    } else {
      this.fail('unclosed "["');
    }
    const node = AstNode.kind('Arr');
    node.els = els;
    return node;
  }

  private keyText(tok: Token): string {
    if (tok.t === T.Num) {
      return String(tok.num);
    }
    return tok.text;
  }

  private parseObj(): AstNode {
    this.adv();
    const entries: AstEntry[] = [];
    while (this.cur().t !== T.RBrace && this.cur().t !== T.EOF) {
      const kt = this.cur();
      if (kt.t === T.Ident || kt.t === T.Str || kt.t === T.Type || kt.t === T.Num) {
        this.adv();
        const key = this.keyText(kt);
        if (this.cur().t === T.Colon) {
          this.adv();
        } else {
          this.fail(`expected ":" after ${key}`);
        }
        entries.push(AstEntry.of(key, this.parseExpr(0)));
      } else {
        this.fail(`unexpected ${tokenText(kt)} where an object key belongs`);
        this.adv();
        break;
      }
      if (this.cur().t === T.Comma) {
        this.adv();
        continue;
      }
      if (this.cur().t !== T.RBrace) {
        this.fail(`unexpected ${tokenText(this.cur())}`);
        break;
      }
    }
    if (this.cur().t === T.RBrace) {
      this.adv();
    } else {
      this.fail('unclosed "{"');
    }
    const node = AstNode.kind('Obj');
    node.entries = entries;
    return node;
  }
}

/** RN `parseExpressionChecked`。 */
export function parseExpressionChecked(tokens: Token[]): ExprResult {
  return new ExprParser(tokens).run();
}

/** RN `parseExpression`。 */
export function parseExpression(tokens: Token[]): AstNode {
  return parseExpressionChecked(tokens).node;
}
