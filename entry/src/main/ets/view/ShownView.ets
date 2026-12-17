// 蓝图（`ShownView`）渲染器 —— ADR-3 阶段 1 + 阶段 2 的合并实现。
//
// 来源：`mobile/src/screens/chat/view.tsx`（`ViewCard` + `Node` 的 switch）。
// 这是**重写**：组件按 ArkUI 声明式重新组织，交互语义与信息层级对齐 RN，
// 但不承诺像素级还原。
//
// 三件事必须与 RN 一致：
//   1. `let` 节点建作用域（`collectLets`）；
//   2. `inputs` 收集 slider/number/choice/toggle 的当前值，提交时原样带进 `view-reply`
//      （`view.tsx:58` 的 `inputs` 字段）；
//   3. `{ '=': expr }` 走公式求值；**求值失败渲染原文占位**（弱色、不可点、无障碍说明
//      「需桌面端计算」），绝不显示空白或 0。
//
// 已知偏差（写进 05-batch1-report）：`BlueprintNode.lets` 永远为空 —— Batch 0 的
// `Parse.ets:885` 读的键是 `lets`，而电脑端发的是 `let`（`view.tsx:96`）。
// 本文件直接读 `node.raw['let']`，不改 data 层。

import { BlueprintNode } from '../data/Models';
import { Palette, FontSize, Space } from '../common/Theme';
import {
  FormulaNode,
  FormulaScope,
  FormulaValue,
  compileFormula,
  createScope,
  evaluate,
  formulaSource,
  isFormula,
  literalOf,
  show
} from '../common/Formula';
import { MarkdownView } from './Markdown';
import { IconMore } from './Icons';
import { TeamStore } from '../data/TeamStore';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { display } from '@kit.ArkUI';
import {
  applyChoiceCustomDraft,
  applyCustomOptionText,
  effectiveOptionSelection,
  initialChoiceCustomDraft,
  toggleOptionSelection,
  OptionToggleOptions,
  OptionMultiOptions,
  OptionPatch
} from '../data/InlineViews';
import { clearDrafts, draftKeyOf } from '../data/DraftState';

// ---------------------------------------------------------------- 原始字段读取
//
// `BlueprintNode` 只建模了 type/id/value/text/children/options/lets，其余字段
// （label/min/max/step/unit/columns/rows/series/…）都在 `raw` 里。这里统一读 raw。

function isRecordValue(value: Object | undefined): boolean {
  return value !== undefined && value !== null && !Array.isArray(value) && typeof value === 'object';
}

function rawOf(node: BlueprintNode, key: string): Object | undefined {
  const record = node.raw;
  const value = record[key];
  if (value === undefined || value === null) {
    return undefined;
  }
  return value as Object;
}

function rawStr(node: BlueprintNode, key: string): string {
  const value = rawOf(node, key);
  return typeof value === 'string' ? value as string : '';
}

function rawNum(node: BlueprintNode, key: string, fallback: number): number {
  const value = rawOf(node, key);
  return typeof value === 'number' ? value as number : fallback;
}

function rawBool(node: BlueprintNode, key: string, fallback: boolean): boolean {
  const value = rawOf(node, key);
  return typeof value === 'boolean' ? value as boolean : fallback;
}

function rawList(node: BlueprintNode, key: string): Object[] {
  const value = rawOf(node, key);
  if (value === undefined || !Array.isArray(value)) {
    return [];
  }
  return value as Object[];
}

// ---------------------------------------------------------------- 输入收集

/**
 * 一张卡片里所有输入控件的当前值。`@ObservedV2` + `@Trace rev` 让「改了 slider →
 * 引用它的公式重算」这条链在 ArkUI 里成立（ArkTS 不会深观察 Map）。
 */
@ObservedV2
export class ViewInputs {
  @Trace rev: number = 0;
  private values: Map<string, FormulaValue> = new Map<string, FormulaValue>();
  /** 多选控件（choice multi）的选中列表；`view-reply` 里作数组原样带出。 */
  private lists: Map<string, string[]> = new Map<string, string[]>();
  /** 每次值变化后回调（卡片据此把 `inputs` 写穿到 drafts）。 */
  onChange: (() => void) | undefined = undefined;

  /** 读 `rev` 是刻意的：让调用方在 build 期间建立对输入变化的依赖。
   *  （方法名不能叫 `valueOf`：与 `Object.prototype.valueOf` 冲突，ArkTS 会报错。） */
  read(id: string): FormulaValue | undefined {
    if (this.rev >= 0) {
      return this.values.get(id);
    }
    return undefined;
  }

  set(id: string, value: FormulaValue): void {
    this.values.set(id, value);
    this.lists.delete(id);
    this.rev += 1;
    if (this.onChange !== undefined) {
      this.onChange();
    }
  }

  /** 多选控件的列表值（T047 choice multi）。 */
  readList(id: string): string[] {
    if (this.rev >= 0) {
      const list = this.lists.get(id);
      return list === undefined ? [] : list;
    }
    return [];
  }

  setList(id: string, values: string[]): void {
    this.values.delete(id);
    this.lists.set(id, values);
    this.rev += 1;
    if (this.onChange !== undefined) {
      this.onChange();
    }
  }

  has(id: string): boolean {
    return this.values.has(id) || this.lists.has(id);
  }

  count(): number {
    return this.values.size + this.lists.size;
  }

  /** 给作用域用：读 `rev` 建立依赖后返回活 Map（不拷贝）。 */
  mapForScope(): Map<string, FormulaValue> {
    if (this.rev >= 0) {
      return this.values;
    }
    return new Map<string, FormulaValue>();
  }

  /** 给 `view-reply` 用：`{ id: 原始值 }`（多选为字符串数组）。 */
  toRecord(): Record<string, Object> {
    const out: Record<string, Object> = {};
    this.values.forEach((value: FormulaValue, key: string) => {
      if (value.kind === 'num') {
        out[key] = value.num;
      } else if (value.kind === 'bool') {
        out[key] = value.flag;
      } else {
        out[key] = value.text;
      }
    });
    this.lists.forEach((list: string[], key: string) => {
      out[key] = list;
    });
    return out;
  }
}

/** 一张卡片的作用域上下文：inputs（可变）+ lets（编译后的树，静态）。 */
export class ViewCtx {
  inputs: ViewInputs = new ViewInputs();
  lets: Map<string, FormulaNode> = new Map<string, FormulaNode>();
  readOnly: boolean = false;
  /** 本卡的草稿 store（RN `useDrafts`）与键（`view:${sessionId}:${identity}`）。 */
  drafts: Map<string, Object> | undefined = undefined;
  draftKey: string = '';
}

class ChartSeries {
  name: string = '';
  values: number[] = [];
}

// ---------------------------------------------------------------- 面板宽度

let panelWidthCache: number = 0;

/** 卡片正文可用宽度（vp）：窗口宽 - 页面留白 - 卡片内边距。 */
export function panelInnerWidth(): number {
  if (panelWidthCache > 0) {
    return panelWidthCache;
  }
  let width = 360;
  try {
    const d: display.Display = display.getDefaultDisplaySync();
    width = d.width / d.densityPixels;
  } catch (error) {
    width = 360;
  }
  panelWidthCache = Math.floor(width - Space.lg * 2 - Space.md * 2 - 28);
  return panelWidthCache;
}

// ---------------------------------------------------------------- 卡片

/**
 * 一张「电脑端画的卡片」。`bare === true` 时不自带外框（嵌在 DeepViewCard
 * 帧 / PendingTailCard 尾卡里用）。
 * 提交：`view-reply`，`values` = 组件自己给的值 + `inputs`（有则带）。
 */
@ComponentV2
export struct ShownViewCard {
  @Param store: TeamStore = TeamStore.instance;
  @Param sessionId: string = '';
  @Param viewId: string = '';
  @Param title: string = '';
  @Param root: BlueprintNode | undefined = undefined;
  @Param palette: Palette = new Palette();
  @Param bare: boolean = false;
  @Param readOnly: boolean = false;
  /** 会话的草稿 store（ChatPage/NeedsYou 的 `drafts` Map，RN `useDrafts`）。 */
  @Param drafts: Map<string, Object> = new Map<string, Object>();
  /** 没有 view id 的卡片（transcript 里的历史视图）用它在草稿键里占位（RN `draftId`）。 */
  @Param draftId: string = '';
  @Event onSettled: () => void = () => undefined;
  @Local ctx: ViewCtx = new ViewCtx();
  @Local busy: boolean = false;
  @Local done: string = '';
  @Local failed: string = '';

  aboutToAppear(): void {
    this.rebuildScope();
  }

  @Monitor('root')
  onRootChanged(): void {
    this.rebuildScope();
  }

  private rebuildScope(): void {
    const ctx = new ViewCtx();
    ctx.readOnly = this.readOnly;
    ctx.lets = this.collectLets(this.root);
    ctx.drafts = this.drafts;
    const identity = this.viewId.length > 0 ? this.viewId : this.draftId;
    ctx.draftKey = draftKeyOf('view', this.sessionId, identity);
    this.ctx = ctx;
    this.seedInputs(ctx);
    ctx.inputs.onChange = (): void => {
      this.saveInputs();
    };
  }

  /** 从 drafts 读回上一轮的 `inputs`（RN `usePersistentState` 的「读初值」）。 */
  private seedInputs(ctx: ViewCtx): void {
    if (ctx.draftKey.length === 0) {
      return;
    }
    const stored = ctx.drafts !== undefined ? ctx.drafts.get(ctx.draftKey) : undefined;
    if (stored === undefined || Array.isArray(stored) || typeof stored !== 'object') {
      return;
    }
    const record = stored as Record<string, Object>;
    const keys = Object.keys(record);
    for (let i = 0; i < keys.length; i += 1) {
      const value = record[keys[i]];
      if (Array.isArray(value)) {
        const list: string[] = [];
        const items = value as Object[];
        for (let j = 0; j < items.length; j += 1) {
          if (typeof items[j] === 'string') {
            list.push(items[j] as string);
          }
        }
        ctx.inputs.setList(keys[i], list);
      } else if (typeof value === 'number') {
        ctx.inputs.set(keys[i], FormulaValue.ofNumber(value as number));
      } else if (typeof value === 'boolean') {
        ctx.inputs.set(keys[i], FormulaValue.ofBool(value as boolean));
      } else if (typeof value === 'string') {
        ctx.inputs.set(keys[i], FormulaValue.ofText(value as string));
      }
    }
  }

  /** 值变化 → 写穿到 drafts（RN `usePersistentState` 的 set 分支）。 */
  private saveInputs(): void {
    const key = this.ctx.draftKey;
    const drafts = this.ctx.drafts;
    if (key.length === 0 || drafts === undefined) {
      return;
    }
    drafts.set(key, this.ctx.inputs.toRecord());
  }

  /** 提交/关闭成功 → 清本卡全部草稿（RN `clearDrafts(drafts, draftKey)`）。 */
  private clearCardDrafts(): void {
    clearDrafts(this.drafts, this.ctx.draftKey);
  }

  private collectLets(root: BlueprintNode | undefined): Map<string, FormulaNode> {
    const out: Map<string, FormulaNode> = new Map<string, FormulaNode>();
    if (root === undefined) {
      return out;
    }
    const pending: BlueprintNode[] = [root];
    while (pending.length > 0) {
      const node = pending.pop();
      if (node === undefined) {
        continue;
      }
      for (let i = 0; i < node.children.length; i += 1) {
        pending.push(node.children[i]);
      }
      for (let i = 0; i < node.options.length; i += 1) {
        pending.push(node.options[i]);
      }
      const lets = this.letMapOf(node);
      lets.forEach((value: Object, key: string) => {
        const source = isFormula(value) ? formulaSource(value) : (typeof value === 'string' ? value as string : '');
        const compiled = compileFormula(source);
        if (compiled.ok && compiled.root !== undefined && !out.has(key)) {
          out.set(key, compiled.root);
        }
      });
    }
    return out;
  }

  /** `let` 是电脑端的键名（`view.tsx:96`）；`lets` 是 Batch 0 的误读，两个都读。 */
  private letMapOf(node: BlueprintNode): Map<string, Object> {
    if (node.lets.size > 0) {
      return node.lets;
    }
    const out: Map<string, Object> = new Map<string, Object>();
    const raw = rawOf(node, 'let');
    if (raw === undefined || !isRecordValue(raw)) {
      return out;
    }
    const record = raw as Record<string, Object>;
    const keys = Object.keys(record);
    for (let i = 0; i < keys.length; i += 1) {
      const value = record[keys[i]];
      if (value !== undefined && value !== null) {
        out.set(keys[i], value as Object);
      }
    }
    return out;
  }

  private async answer(action: string, values: Record<string, Object>): Promise<void> {
    if (this.readOnly || this.busy || this.done.length > 0) {
      return;
    }
    this.busy = true;
    this.failed = '';
    const sent: Record<string, Object> = values;
    if (this.ctx.inputs.count() > 0) {
      sent['inputs'] = this.ctx.inputs.toRecord();
    }
    try {
      await this.store.updates.viewReply(this.sessionId, this.viewId, action, sent);
      this.clearCardDrafts();
      this.done = action;
      this.onSettled();
    } catch (failure) {
      this.failed = failure instanceof Error ? failure.message : '提交失败';
    }
    this.busy = false;
  }

  private async dismiss(): Promise<void> {
    if (this.readOnly || this.busy || this.done.length > 0) {
      return;
    }
    this.busy = true;
    this.failed = '';
    try {
      await this.store.updates.dismissView(this.sessionId);
      this.clearCardDrafts();
      this.done = 'dismiss';
      this.onSettled();
    } catch (failure) {
      this.failed = failure instanceof Error ? failure.message : '关闭失败';
    }
    this.busy = false;
  }

  @Builder
  body() {
    if (this.root === undefined) {
      Text('这张卡片没有内容')
        .fontSize(FontSize.caption)
        .fontColor(this.palette.ink2)
    } else {
      ShownNode({ node: this.root, ctx: this.ctx, palette: this.palette,
        onAnswer: (action: string, values: Record<string, Object>) => {
          this.answer(action, values);
        } })
    }
  }

  build() {
    Column({ space: Space.sm }) {
      if (!this.bare && this.title.length > 0) {
        Text(this.title)
          .fontSize(FontSize.body)
          .fontWeight(600)
          .fontColor(this.palette.ink)
          .width('100%')
      }
      this.body()
      if (this.done.length === 0 && !this.readOnly) {
        Row() {
          Text(this.busy ? '提交中…' : '关闭卡片')
            .fontSize(FontSize.caption)
            .fontColor(this.palette.sub)
            .padding({ top: Space.sm, bottom: Space.sm, left: Space.md, right: Space.md })
            .borderRadius(9999)
            .backgroundColor(this.palette.hover)
            .onClick(() => {
              this.dismiss();
            })
            .accessibilityText('关闭卡片')
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
      }
      if (this.done.length > 0 && this.done !== 'dismiss') {
        Text('已提交')
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ok)
      }
      if (this.failed.length > 0) {
        Text(this.failed)
          .fontSize(FontSize.caption)
          .fontColor(this.palette.danger)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(this.bare ? 0 : Space.lg)
    .backgroundColor(this.bare ? Color.Transparent : this.palette.card)
    .borderRadius(this.bare ? 0 : 16)
    .border(this.bare ? { width: 0 } : { width: 1, color: this.palette.line, radius: 16 })
  }
}

// ---------------------------------------------------------------- 节点

@ComponentV2
export struct ShownNode {
  @Param node: BlueprintNode = new BlueprintNode();
  @Param ctx: ViewCtx = new ViewCtx();
  @Param palette: Palette = new Palette();
  @Event onAnswer: (action: string, values: Record<string, Object>) => void =
    (action: string, values: Record<string, Object>) => undefined;

  // ------------------------------------------------ 求值

  private scopeOf(): FormulaScope {
    return createScope(this.ctx.inputs.mapForScope(), this.ctx.lets);
  }

  private resolveValue(value: Object | undefined): FormulaValue | undefined {
    if (value === undefined) {
      return undefined;
    }
    if (isFormula(value)) {
      const compiled = compileFormula(formulaSource(value));
      if (!compiled.ok) {
        return undefined;
      }
      return evaluate(compiled.root, this.scopeOf());
    }
    return literalOf(value);
  }

  private textOf(value: Object | undefined): string {
    const resolved = this.resolveValue(value);
    return resolved === undefined ? '' : show(resolved);
  }

  private isUnresolved(value: Object | undefined): boolean {
    return isFormula(value) && this.resolveValue(value) === undefined;
  }

  private labelOf(): string {
    return this.textOf(rawOf(this.node, 'label'));
  }

  private unitOf(): string {
    const unit = this.textOf(rawOf(this.node, 'unit'));
    return unit.length > 0 ? ' ' + unit : '';
  }

  private inputOf(id: string): FormulaValue | undefined {
    return this.ctx.inputs.read(id);
  }

  private optionLabel(option: BlueprintNode): string {
    const label = this.textOf(rawOf(option, 'label'));
    if (label.length > 0) {
      return label;
    }
    if (option.text.length > 0) {
      return option.text;
    }
    return this.textOf(option.value);
  }

  private optionValue(option: BlueprintNode): string {
    const value = this.textOf(option.value);
    return value.length > 0 ? value : this.optionLabel(option);
  }

  private nodeKey(child: BlueprintNode, index: number): string {
    if (child.id.length > 0) {
      return 'n:' + child.id;
    }
    // 蓝图子节点多数没有 id；结构与顺序由电脑端固定，故用 type+序号兜底。
    return 'n:' + child.type + '@' + index;
  }

  private optionKey(child: BlueprintNode, index: number): string {
    if (child.id.length > 0) {
      return 'o:' + child.id;
    }
    return 'o:' + this.optionLabel(child) + '@' + index;
  }

  // ------------------------------------------------ 通用块

  @Builder
  placeholder(source: string) {
    Text(source.length > 0 ? '= ' + source : '= ?')
      .fontSize(FontSize.caption)
      .fontColor(this.palette.sub)
      .fontStyle(FontStyle.Italic)
      .maxLines(3)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .accessibilityText('需桌面端计算')
      .accessibilityDescription('公式需在电脑端求值，这里只显示原文')
  }

  @Builder
  childrenColumn() {
    Column({ space: 10 }) {
      ForEach(this.node.children, (child: BlueprintNode, index: number) => {
        ShownNode({ node: child, ctx: this.ctx, palette: this.palette,
          onAnswer: (action: string, values: Record<string, Object>) => {
            this.onAnswer(action, values);
          } })
      }, (child: BlueprintNode, index: number) => this.nodeKey(child, index))
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  rawFallback() {
    Column({ space: Space.xs }) {
      Text('不支持的卡片元素 · ' + this.node.type)
        .fontSize(FontSize.caption)
        .fontColor(this.palette.ink2)
      Text(JSON.stringify(this.node.raw))
        .fontSize(FontSize.caption)
        .fontFamily('monospace')
        .fontColor(this.palette.sub)
        .maxLines(6)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(Space.sm)
    .borderRadius(10)
    .backgroundColor(this.palette.hover)
  }

  // ------------------------------------------------ 具体类型

  @Builder
  textNode() {
    if (this.isUnresolved(rawOf(this.node, 'text'))) {
      this.placeholder(formulaSource(rawOf(this.node, 'text')))
    } else {
      MarkdownView({ text: this.textOf(rawOf(this.node, 'text')),
        palette: this.palette, mdMax: panelInnerWidth() })
    }
  }

  @Builder
  metricNode() {
    Column({ space: Space.xs }) {
      Text(this.labelOf())
        .fontSize(FontSize.caption)
        .fontColor(this.palette.sub)
      if (this.isUnresolved(this.node.value)) {
        this.placeholder(formulaSource(this.node.value))
      } else {
        Text(this.textOf(this.node.value))
          .fontSize(28)
          .fontWeight(700)
          .fontColor(this.palette.ink)
      }
      if (rawOf(this.node, 'caption') !== undefined) {
        Text(this.textOf(rawOf(this.node, 'caption')))
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  @Builder
  tableNode() {
    BlueprintTable({ node: this.node, ctx: this.ctx, palette: this.palette })
  }

  @Builder
  progressNode() {
    Column({ space: Space.xs }) {
      Row() {
        Text(this.labelOf())
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .layoutWeight(1)
        Text(this.progressText())
          .fontSize(FontSize.caption)
          .fontColor(this.palette.sub)
      }
      .width('100%')
      Row() {
        Row()
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.palette.accent)
          .width(this.progressPercent() + '%')
      }
      .width('100%')
      .height(6)
      .borderRadius(3)
      .backgroundColor(this.palette.hover)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private progressPercent(): number {
    const percent = this.resolveValue(rawOf(this.node, 'percent'));
    if (percent !== undefined) {
      const n = percent.asNumber();
      return n !== n ? 0 : Math.min(100, Math.max(0, n));
    }
    const value = this.resolveValue(this.node.value);
    const max = this.resolveValue(rawOf(this.node, 'max'));
    const v = value === undefined ? 0 : value.asNumber();
    const m = max === undefined ? 1 : max.asNumber();
    const ratio = m === 0 ? 0 : v / m * 100;
    return Math.min(100, Math.max(0, ratio !== ratio ? 0 : ratio));
  }

  private progressText(): string {
    const label = rawOf(this.node, 'valueLabel');
    if (label !== undefined && !this.isUnresolved(label)) {
      return this.textOf(label);
    }
    return String(Math.round(this.progressPercent())) + '%';
  }

  @Builder
  calloutNode() {
    Row() {
      Column()
        .width(3)
        .height('100%')
        .backgroundColor(this.calloutColor())
        .borderRadius(2)
      Column() {
        MarkdownView({ text: this.textOf(rawOf(this.node, 'text')),
          palette: this.palette, mdMax: panelInnerWidth() - 20 })
      }
      .layoutWeight(1)
      .padding({ left: Space.sm })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding(Space.sm)
    .borderRadius(10)
    .backgroundColor(this.palette.hover)
  }

  private calloutColor(): string {
    const tone = rawStr(this.node, 'tone');
    if (tone === 'good') {
      return this.palette.ok;
    }
    if (tone === 'warn') {
      return this.palette.xiang;
    }
    if (tone === 'bad') {
      return this.palette.danger;
    }
    return this.palette.accent;
  }

  @Builder
  sourcesNode() {
    Column({ space: Space.xs }) {
      ForEach(rawList(this.node, 'items'), (item: Object, index: number) => {
        Text(this.sourceLabel(item))
          .fontSize(FontSize.caption)
          .fontColor(this.palette.accent)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }, (item: Object, index: number) => 'src:' + index)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private sourceLabel(item: Object): string {
    if (!isRecordValue(item)) {
      return this.textOf(item);
    }
    const record = item as Record<string, Object>;
    const label = record['label'] !== undefined ? record['label'] : record['title'];
    if (label !== undefined) {
      const text = this.textOf(label as Object);
      if (text.length > 0) {
        return text;
      }
    }
    const url = record['url'];
    return typeof url === 'string' ? url as string : '';
  }

  @Builder
  htmlNode() {
    Column({ space: Space.xs }) {
      if (rawOf(this.node, 'summary') !== undefined) {
        MarkdownView({ text: this.textOf(rawOf(this.node, 'summary')),
          palette: this.palette, mdMax: panelInnerWidth() })
      }
      Text('这段 HTML 请在电脑端打开')
        .fontSize(FontSize.caption)
        .fontColor(this.palette.sub)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  sliderNode() {
    Column({ space: 2 }) {
      Row() {
        Text(this.labelOf())
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .layoutWeight(1)
        Text(this.sliderValueText())
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink)
      }
      .width('100%')
      Slider({
        value: this.sliderValue(),
        min: rawNum(this.node, 'min', 0),
        max: rawNum(this.node, 'max', 100),
        step: rawNum(this.node, 'step', 1),
        style: SliderStyle.OutSet
      })
        .width('100%')
        .selectedColor(this.palette.accent)
        .trackColor(this.palette.hover)
        .enabled(!this.ctx.readOnly)
        .onChange((value: number, mode: SliderChangeMode) => {
          if (this.ctx.readOnly) {
            return;
          }
          this.ctx.inputs.set(this.node.id, FormulaValue.ofNumber(value));
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private sliderValue(): number {
    const seeded = this.inputOf(this.node.id);
    if (seeded !== undefined) {
      return seeded.asNumber();
    }
    const declared = this.resolveValue(this.node.value);
    if (declared !== undefined) {
      return declared.asNumber();
    }
    return rawNum(this.node, 'min', 0);
  }

  private sliderValueText(): string {
    return show(FormulaValue.ofNumber(this.sliderValue())) + this.unitOf();
  }

  @Builder
  numberNode() {
    Row() {
      Text(this.labelOf())
        .fontSize(FontSize.caption)
        .fontColor(this.palette.ink2)
        .layoutWeight(1)
      Row({ space: Space.sm }) {
        Text('−')
          .fontSize(18)
          .fontColor(this.palette.ink)
          .width(32)
          .height(32)
          .textAlign(TextAlign.Center)
          .borderRadius(16)
          .border({ width: 1, color: this.palette.line })
          .onClick(() => {
            this.bumpNumber(-1);
          })
          .accessibilityText('减少')
        Text(show(FormulaValue.ofNumber(this.numberValue())) + this.unitOf())
          .fontSize(FontSize.body)
          .fontColor(this.palette.ink)
          .constraintSize({ minWidth: 40 })
          .textAlign(TextAlign.Center)
        Text('+')
          .fontSize(18)
          .fontColor(this.palette.ink)
          .width(32)
          .height(32)
          .textAlign(TextAlign.Center)
          .borderRadius(16)
          .border({ width: 1, color: this.palette.line })
          .onClick(() => {
            this.bumpNumber(1);
          })
          .accessibilityText('增加')
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  private numberValue(): number {
    const seeded = this.inputOf(this.node.id);
    if (seeded !== undefined) {
      return seeded.asNumber();
    }
    const declared = this.resolveValue(this.node.value);
    return declared === undefined ? 0 : declared.asNumber();
  }

  private bumpNumber(direction: number): void {
    if (this.ctx.readOnly) {
      return;
    }
    const min = rawNum(this.node, 'min', -Infinity);
    const max = rawNum(this.node, 'max', Infinity);
    const step = rawNum(this.node, 'step', 1);
    let next = this.numberValue() + direction * step;
    if (next < min) {
      next = min;
    }
    if (next > max) {
      next = max;
    }
    this.ctx.inputs.set(this.node.id, FormulaValue.ofNumber(next));
  }

  @Builder
  choiceNode() {
    Column({ space: Space.xs }) {
      if (rawOf(this.node, 'label') !== undefined) {
        Text(this.labelOf())
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
      }
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.node.options, (option: BlueprintNode, index: number) => {
          Text(this.optionLabel(option))
            .fontSize(FontSize.caption)
            .fontColor(this.optionValue(option) === this.choiceCurrent() ? this.palette.accent : this.palette.ink2)
            .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
            .borderRadius(10)
            .border({
              width: 1,
              color: this.optionValue(option) === this.choiceCurrent() ? this.palette.accent : this.palette.line
            })
            .backgroundColor(this.optionValue(option) === this.choiceCurrent() ? this.palette.hover : Color.Transparent)
            .margin({ right: Space.sm, bottom: Space.sm })
            .onClick(() => {
              if (this.ctx.readOnly) {
                return;
              }
              this.ctx.inputs.set(this.node.id, FormulaValue.ofText(this.optionValue(option)));
            })
        }, (option: BlueprintNode, index: number) => this.optionKey(option, index))
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private choiceCurrent(): string {
    const seeded = this.inputOf(this.node.id);
    if (seeded !== undefined) {
      return seeded.asText();
    }
    const declared = this.resolveValue(this.node.value);
    return declared === undefined ? '' : declared.asText();
  }

  @Builder
  toggleNode() {
    Row() {
      Text(this.labelOf())
        .fontSize(FontSize.caption)
        .fontColor(this.palette.ink2)
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.toggleValue() })
        .selectedColor(this.palette.accent)
        .enabled(!this.ctx.readOnly)
        .onChange((isOn: boolean) => {
          if (this.ctx.readOnly) {
            return;
          }
          this.ctx.inputs.set(this.node.id, FormulaValue.ofBool(isOn));
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  private toggleValue(): boolean {
    const seeded = this.inputOf(this.node.id);
    if (seeded !== undefined) {
      return seeded.truthy();
    }
    const declared = this.resolveValue(this.node.value);
    return declared === undefined ? false : declared.truthy();
  }

  @Builder
  confirmNode() {
    Row({ space: Space.sm }) {
      Text(this.confirmLabel(false))
        .fontSize(FontSize.body)
        .fontColor(this.palette.ink2)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
        .constraintSize({ minHeight: 44 })
        .borderRadius(9999)
        .backgroundColor(this.palette.hover)
        .onClick(() => {
          this.answerConfirm(false);
        })
      Text(this.confirmLabel(true))
        .fontSize(FontSize.body)
        .fontWeight(600)
        .fontColor(this.palette.card)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
        .constraintSize({ minHeight: 44 })
        .borderRadius(9999)
        .backgroundColor(this.palette.accent)
        .onClick(() => {
          this.answerConfirm(true);
        })
    }
    .width('100%')
  }

  private confirmLabel(confirmed: boolean): string {
    const key = confirmed ? 'confirmLabel' : 'cancelLabel';
    const declared = this.textOf(rawOf(this.node, key));
    if (declared.length > 0) {
      return declared;
    }
    return confirmed ? '确认' : '取消';
  }

  private answerConfirm(confirmed: boolean): void {
    const values: Record<string, Object> = {};
    values['confirmed'] = confirmed;
    this.onAnswer(this.node.id, values);
  }

  @Builder
  submitNode() {
    Text(this.submitLabel())
      .fontSize(FontSize.body)
      .fontColor(this.palette.card)
      .width('100%')
      .textAlign(TextAlign.Center)
      .constraintSize({ minHeight: 44 })
      .borderRadius(9999)
      .backgroundColor(this.palette.accent)
      .onClick(() => {
        const values: Record<string, Object> = {};
        this.onAnswer(this.node.id, values);
      })
  }

  private submitLabel(): string {
    const declared = this.textOf(rawOf(this.node, 'label'));
    return declared.length > 0 ? declared : '提交';
  }

  @Builder
  listNode() {
    Column() {
      ForEach(this.node.children, (child: BlueprintNode, index: number) => {
        Column() {
          ShownNode({ node: child, ctx: this.ctx, palette: this.palette,
            onAnswer: (action: string, values: Record<string, Object>) => {
              this.onAnswer(action, values);
            } })
        }
        .width('100%')
        .padding({ top: Space.sm, bottom: Space.sm })
        .border({ width: { bottom: index === this.node.children.length - 1 ? 0 : 1 },
          color: { bottom: this.palette.line } })
      }, (child: BlueprintNode, index: number) => this.nodeKey(child, index))
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  buttonNode() {
    Text(this.buttonLabel())
      .fontSize(FontSize.body)
      .fontColor(this.palette.accent)
      .width('100%')
      .textAlign(TextAlign.Center)
      .constraintSize({ minHeight: 44 })
      .borderRadius(9999)
      .border({ width: 1, color: this.palette.accent })
      .onClick(() => {
        const values: Record<string, Object> = {};
        const declared = this.resolveValue(this.node.value);
        if (declared !== undefined) {
          values['value'] = declared.asText();
        }
        this.onAnswer(this.node.id, values);
      })
  }

  private buttonLabel(): string {
    const declared = this.textOf(rawOf(this.node, 'label'));
    if (declared.length > 0) {
      return declared;
    }
    return this.textOf(rawOf(this.node, 'text'));
  }

  // ------------------------------------------------ T047 新增节点（对齐 RN view.tsx）

  /** `badge`（`view.tsx:155`）：自左贴齐的胶囊，色随 tone。 */
  @Builder
  badgeNode() {
    Text(this.textOf(rawOf(this.node, 'text')))
      .fontSize(FontSize.caption)
      .fontWeight(500)
      .fontColor(this.badgeColor())
      .padding({ left: 8, right: 8, top: 2, bottom: 2 })
      .borderRadius(999)
      .backgroundColor(this.palette.hover)
      .alignSelf(ItemAlign.Start)
  }

  private badgeColor(): string {
    const tone = this.textOf(rawOf(this.node, 'tone'));
    if (tone === 'good') {
      return this.palette.ok;
    }
    if (tone === 'warn') {
      return this.palette.xiang;
    }
    if (tone === 'bad') {
      return this.palette.danger;
    }
    if (tone === 'accent') {
      return this.palette.accent;
    }
    return this.palette.ink2;
  }

  /** `image`（`view.tsx:165`）：https 图直接显示，否则回退 alt / 「在电脑上查看」。 */
  @Builder
  imageNode() {
    Column({ space: Space.xs }) {
      if (this.imageIsRemote()) {
        Image(rawStr(this.node, 'src'))
          .width('100%')
          .height(180)
          .objectFit(ImageFit.Contain)
          .borderRadius(10)
          .backgroundColor(this.palette.hover)
          .alt(this.imageAlt())
      } else {
        Text(this.imageAlt().length > 0 ? this.imageAlt() : '在电脑上查看')
          .fontSize(FontSize.caption)
          .fontColor(this.palette.sub)
      }
      if (rawOf(this.node, 'caption') !== undefined) {
        Text(this.textOf(rawOf(this.node, 'caption')))
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private imageIsRemote(): boolean {
    return /^https:\/\//i.test(rawStr(this.node, 'src'));
  }

  private imageAlt(): string {
    return rawStr(this.node, 'alt');
  }

  /** `steps`（`view.tsx:178`）：状态点 + 标签 · 时间 + 明细。 */
  @Builder
  stepsNode() {
    Column({ space: Space.sm }) {
      ForEach(rawList(this.node, 'items'), (item: Object, index: number) => {
        Row({ space: Space.sm }) {
          Column()
            .width(9)
            .height(9)
            .borderRadius(5)
            .margin({ top: 5 })
            .backgroundColor(this.stepDotColor(item))
          Column({ space: 2 }) {
            Text(this.stepLabel(item))
              .fontSize(13)
              .fontColor(this.stepTextColor(item))
              .fontWeight(this.stepStatus(item) === 'active' ? 600 : 500)
            if (this.stepDetail(item).length > 0) {
              Text(this.stepDetail(item))
                .fontSize(FontSize.caption)
                .fontColor(this.palette.ink2)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }, (item: Object, index: number) => 'step:' + index)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private stepStatus(item: Object): string {
    if (!isRecordValue(item)) {
      return 'pending';
    }
    const record = item as Record<string, Object>;
    const status = record['status'] !== undefined ? this.textOf(record['status']) : '';
    return status.length > 0 ? status : 'pending';
  }

  private stepField(item: Object, key: string): string {
    if (!isRecordValue(item)) {
      return '';
    }
    const record = item as Record<string, Object>;
    return record[key] !== undefined ? this.textOf(record[key]) : '';
  }

  private stepLabel(item: Object): string {
    const label = this.stepField(item, 'label');
    const time = this.stepField(item, 'time');
    return time.length > 0 ? label + ' · ' + time : label;
  }

  private stepDetail(item: Object): string {
    return this.stepField(item, 'detail');
  }

  private stepDotColor(item: Object): string {
    const status = this.stepStatus(item);
    if (status === 'done') {
      return this.palette.ok;
    }
    if (status === 'active') {
      return this.palette.accent;
    }
    if (status === 'blocked') {
      return this.palette.danger;
    }
    return this.palette.hair;
  }

  private stepTextColor(item: Object): string {
    const status = this.stepStatus(item);
    if (status === 'blocked') {
      return this.palette.danger;
    }
    if (status === 'pending') {
      return this.palette.ink2;
    }
    return this.palette.ink;
  }

  /** `flow` / `math` / `map`（`view.tsx:343`）：摘要 callout，不在此渲染图形。 */
  @Builder
  summaryNode() {
    Column({ space: 2 }) {
      if (this.summaryCaption().length > 0) {
        Text(this.summaryCaption())
          .fontSize(13)
          .fontWeight(500)
          .fontColor(this.palette.ink)
      }
      Text(this.node.type.toUpperCase() + ' (' + this.summaryCount() + ')')
        .fontSize(FontSize.caption)
        .fontColor(this.palette.ink2)
      Text('在电脑上查看')
        .fontSize(FontSize.caption)
        .fontColor(this.palette.sub)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(Space.sm)
    .border({ width: { left: 3 }, color: { left: this.palette.accent } })
    .borderRadius(10)
    .backgroundColor(this.palette.hover)
  }

  private summaryCaption(): string {
    if (rawOf(this.node, 'caption') !== undefined) {
      return this.textOf(rawOf(this.node, 'caption'));
    }
    return this.labelOf();
  }

  private summaryCount(): string {
    if (this.node.type === 'flow') {
      return (rawList(this.node, 'nodes').length).toString() + ' 个节点 · ' +
        (rawList(this.node, 'edges').length).toString() + ' 条连线';
    }
    if (this.node.type === 'math') {
      return (rawList(this.node, 'curves').length).toString() + ' 条曲线';
    }
    return (rawList(this.node, 'locations').length).toString() + ' 个地点';
  }

  /** `input`（`view.tsx:323`）：单行/多行文本域，值进 inputs。 */
  @Builder
  inputNode() {
    Column({ space: Space.xs }) {
      if (rawOf(this.node, 'label') !== undefined) {
        Text(this.labelOf())
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
      }
      TextInput({ text: this.inputText(), placeholder: this.inputPlaceholder() })
        .width('100%')
        .backgroundColor(this.palette.hover)
        .fontColor(this.palette.ink)
        .placeholderColor(this.palette.sub)
        .borderRadius(10)
        .padding({ left: Space.sm, right: Space.sm, top: 8, bottom: 8 })
        .constraintSize({ minHeight: this.inputMultiline() ? 72 : 40 })
        .maxLength(this.inputMaxLength())
        .enabled(!this.ctx.readOnly && !rawBool(this.node, 'readOnly', false))
        .onChange((value: string) => {
          if (this.ctx.readOnly || rawBool(this.node, 'readOnly', false)) {
            return;
          }
          this.ctx.inputs.set(this.node.id, FormulaValue.ofText(value));
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private inputText(): string {
    const seeded = this.inputOf(this.node.id);
    if (seeded !== undefined) {
      return seeded.asText();
    }
    const declared = this.resolveValue(this.node.value);
    return declared === undefined ? '' : declared.asText();
  }

  private inputPlaceholder(): string {
    const placeholder = rawOf(this.node, 'placeholder');
    return placeholder === undefined ? '' : this.textOf(placeholder);
  }

  private inputMultiline(): boolean {
    return rawBool(this.node, 'multiline', false);
  }

  private inputMaxLength(): number {
    const value = rawOf(this.node, 'maxLength');
    return typeof value === 'number' ? value as number : -1;
  }

  build() {
    Column() {
      if (this.node.type === 'stack') {
        this.childrenColumn()
      } else if (this.node.type === 'row') {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.node.children, (child: BlueprintNode, index: number) => {
            Column() {
              ShownNode({ node: child, ctx: this.ctx, palette: this.palette,
                onAnswer: (action: string, values: Record<string, Object>) => {
                  this.onAnswer(action, values);
                } })
            }
            .constraintSize({ minWidth: 150 })
            .flexGrow(1)
            .flexBasis(0)
            .padding(Space.xs)
          }, (child: BlueprintNode, index: number) => this.nodeKey(child, index))
        }
        .width('100%')
      } else if (this.node.type === 'text' || this.node.type === 'markdown') {
        this.textNode()
      } else if (this.node.type === 'metric') {
        this.metricNode()
      } else if (this.node.type === 'table') {
        this.tableNode()
      } else if (this.node.type === 'chart' || this.node.type === 'donut') {
        BlueprintChart({ node: this.node, ctx: this.ctx, palette: this.palette })
      } else if (this.node.type === 'progress') {
        this.progressNode()
      } else if (this.node.type === 'callout') {
        this.calloutNode()
      } else if (this.node.type === 'sources') {
        this.sourcesNode()
      } else if (this.node.type === 'html') {
        this.htmlNode()
      } else if (this.node.type === 'slider') {
        this.sliderNode()
      } else if (this.node.type === 'number') {
        this.numberNode()
      } else if (this.node.type === 'choice') {
        BlueprintChoice({ node: this.node, ctx: this.ctx, palette: this.palette })
      } else if (this.node.type === 'toggle') {
        this.toggleNode()
      } else if (this.node.type === 'options') {
        BlueprintOptions({ node: this.node, ctx: this.ctx, palette: this.palette,
          onAnswer: (action: string, values: Record<string, Object>) => {
            this.onAnswer(action, values);
          } })
      } else if (this.node.type === 'confirm') {
        this.confirmNode()
      } else if (this.node.type === 'form') {
        BlueprintForm({ node: this.node, ctx: this.ctx, palette: this.palette,
          onAnswer: (action: string, values: Record<string, Object>) => {
            this.onAnswer(action, values);
          } })
      } else if (this.node.type === 'submit') {
        this.submitNode()
      } else if (this.node.type === 'list') {
        this.listNode()
      } else if (this.node.type === 'button') {
        this.buttonNode()
      } else if (this.node.type === 'badge') {
        this.badgeNode()
      } else if (this.node.type === 'image') {
        this.imageNode()
      } else if (this.node.type === 'steps') {
        this.stepsNode()
      } else if (this.node.type === 'tabs') {
        BlueprintTabs({ node: this.node, ctx: this.ctx, palette: this.palette,
          onAnswer: (action: string, values: Record<string, Object>) => {
            this.onAnswer(action, values);
          } })
      } else if (this.node.type === 'input') {
        this.inputNode()
      } else if (this.node.type === 'flow' || this.node.type === 'math' || this.node.type === 'map') {
        this.summaryNode()
      } else {
        this.rawFallback()
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

// ---------------------------------------------------------------- 表格

@ComponentV2
struct BlueprintTable {
  @Param node: BlueprintNode = new BlueprintNode();
  @Param ctx: ViewCtx = new ViewCtx();
  @Param palette: Palette = new Palette();
  @Local headers: string[] = [];
  @Local rows: string[][] = [];

  aboutToAppear(): void {
    this.rebuild();
  }

  private scopeOf(): FormulaScope {
    return createScope(this.ctx.inputs.mapForScope(), this.ctx.lets);
  }

  private cellText(value: Object | undefined): string {
    if (value === undefined) {
      return '';
    }
    if (isFormula(value)) {
      const compiled = compileFormula(formulaSource(value));
      if (!compiled.ok) {
        return '…';
      }
      const resolved = evaluate(compiled.root, this.scopeOf());
      return resolved === undefined ? '…' : show(resolved);
    }
    const literal = literalOf(value);
    return literal === undefined ? '' : show(literal);
  }

  private rebuild(): void {
    const headers: string[] = [];
    const columns = rawList(this.node, 'columns');
    for (let i = 0; i < columns.length; i += 1) {
      const column = columns[i];
      if (isRecordValue(column)) {
        const record = column as Record<string, Object>;
        const label = record['label'] !== undefined ? this.cellText(record['label'] as Object) : '';
        if (label.length > 0) {
          headers.push(label);
        } else {
          const key = record['key'];
          headers.push(typeof key === 'string' ? key as string : '');
        }
      } else {
        headers.push(this.cellText(column));
      }
    }
    const rows: string[][] = [];
    const rawRows = rawList(this.node, 'rows');
    for (let i = 0; i < rawRows.length; i += 1) {
      const row = rawRows[i];
      if (!Array.isArray(row)) {
        rows.push([]);
        continue;
      }
      const cells = row as Object[];
      const line: string[] = [];
      for (let j = 0; j < cells.length; j += 1) {
        line.push(this.cellText(cells[j]));
      }
      rows.push(line);
    }
    this.headers = headers;
    this.rows = rows;
  }

  build() {
    Scroll() {
      Column() {
        Row() {
          ForEach(this.headers, (header: string, index: number) => {
            Text(header)
              .fontSize(FontSize.caption)
              .fontColor(this.palette.ink2)
              .fontWeight(500)
              .width(96)
              .padding({ left: Space.sm, right: Space.sm, top: 6, bottom: 6 })
              .border({ width: { left: index === 0 ? 0 : 1 }, color: { left: this.palette.line } })
          }, (header: string, index: number) => 'h:' + index)
        }
        .backgroundColor(this.palette.hover)
        ForEach(this.rows, (row: string[], rowIndex: number) => {
          Row() {
            ForEach(row, (cell: string, cellIndex: number) => {
              Text(cell)
                .fontSize(FontSize.caption)
                .fontColor(this.palette.ink)
                .width(96)
                .padding({ left: Space.sm, right: Space.sm, top: 6, bottom: 6 })
                .border({ width: { left: cellIndex === 0 ? 0 : 1 }, color: { left: this.palette.line } })
            }, (cell: string, cellIndex: number) => 'c:' + rowIndex + ':' + cellIndex)
          }
          .border({ width: { top: 1 }, color: { top: this.palette.line } })
        }, (row: string[], rowIndex: number) => 'r:' + rowIndex)
      }
      .alignItems(HorizontalAlign.Start)
    }
    .scrollable(ScrollDirection.Horizontal)
    .width('100%')
    .borderRadius(10)
    .border({ width: 1, color: this.palette.line })
  }
}

// ---------------------------------------------------------------- 标签页

/**
 * `tabs`（`view.tsx:449` TabsNode）：横向可滚的标签条 + 当前标签的内容。
 * 标签文案取子节点的 `label`（缺省用序号）。
 */
@ComponentV2
struct BlueprintTabs {
  @Param node: BlueprintNode = new BlueprintNode();
  @Param ctx: ViewCtx = new ViewCtx();
  @Param palette: Palette = new Palette();
  @Event onAnswer: (action: string, values: Record<string, Object>) => void =
    (action: string, values: Record<string, Object>) => undefined;
  @Local active: number = 0;

  private activeIndex(): number {
    const max = this.node.children.length - 1;
    return this.active > max ? (max < 0 ? 0 : max) : this.active;
  }

  private tabLabel(child: BlueprintNode, index: number): string {
    const label = rawOf(child, 'label');
    if (label !== undefined && typeof label === 'string' && (label as string).length > 0) {
      return label as string;
    }
    return String(index + 1);
  }

  build() {
    if (this.node.children.length > 0) {
      Column({ space: Space.sm }) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.node.children, (child: BlueprintNode, index: number) => {
              Text(this.tabLabel(child, index))
                .fontSize(FontSize.caption)
                .fontColor(index === this.activeIndex() ? this.palette.accent : this.palette.ink2)
                .fontWeight(index === this.activeIndex() ? 600 : 400)
                .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                .borderRadius(8)
                .border({ width: 1,
                  color: index === this.activeIndex() ? this.palette.accent : this.palette.line })
                .backgroundColor(index === this.activeIndex() ? this.palette.hover : Color.Transparent)
                .onClick(() => {
                  this.active = index;
                })
            }, (child: BlueprintNode, index: number) => 'tab:' + index)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        ShownNode({ node: this.node.children[this.activeIndex()], ctx: this.ctx, palette: this.palette,
          onAnswer: (action: string, values: Record<string, Object>) => {
            this.onAnswer(action, values);
          } })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }
}

// ---------------------------------------------------------------- 选择（choice）

/**
 * `choice`（`view.tsx:391` ChoiceNode）：单选/多选 + allowCustom 自定义。
 * 值进 `inputs`（单选 `set`、多选 `setList`），随 `view-reply` 的 `inputs` 带出。
 */
@ComponentV2
struct BlueprintChoice {
  @Param node: BlueprintNode = new BlueprintNode();
  @Param ctx: ViewCtx = new ViewCtx();
  @Param palette: Palette = new Palette();
  @Local picked: string[] = [];
  @Local customDraft: string = '';

  aboutToAppear(): void {
    const declared = this.declaredValues();
    if (this.multi()) {
      const seeded: string[] = [];
      const current = this.currentList();
      for (let i = 0; i < current.length; i += 1) {
        seeded.push(current[i]);
      }
      this.picked = seeded;
      if (seeded.length > 0 && this.ctx.inputs.readList(this.node.id).length === 0) {
        this.ctx.inputs.setList(this.node.id, seeded);
      }
      this.customDraft = initialChoiceCustomDraft(current, declared, true);
    } else {
      this.customDraft = initialChoiceCustomDraft([this.currentSingle()], declared, false);
    }
  }

  private multi(): boolean {
    return rawBool(this.node, 'multi', false);
  }

  private allowCustom(): boolean {
    return rawBool(this.node, 'allowCustom', false);
  }

  private declaredValues(): Set<string> {
    const out: Set<string> = new Set<string>();
    for (let i = 0; i < this.node.options.length; i += 1) {
      out.add(this.optionValue(this.node.options[i]));
    }
    return out;
  }

  private optionLabel(option: BlueprintNode): string {
    const label = rawOf(option, 'label');
    if (label !== undefined) {
      const text = this.textOf(label);
      if (text.length > 0) {
        return text;
      }
    }
    if (option.text.length > 0) {
      return option.text;
    }
    return this.optionValue(option);
  }

  private optionValue(option: BlueprintNode): string {
    const text = this.textOf(option.value);
    if (text.length > 0) {
      return text;
    }
    return this.optionLabel(option);
  }

  private textOf(value: Object | undefined): string {
    if (value === undefined) {
      return '';
    }
    if (isFormula(value)) {
      const compiled = compileFormula(formulaSource(value));
      if (!compiled.ok) {
        return '';
      }
      const resolved = evaluate(compiled.root, createScope(this.ctx.inputs.mapForScope(), this.ctx.lets));
      return resolved === undefined ? '' : show(resolved);
    }
    const literal = literalOf(value);
    return literal === undefined ? '' : show(literal);
  }

  private currentSingle(): string {
    const seeded = this.ctx.inputs.read(this.node.id);
    if (seeded !== undefined) {
      return seeded.asText();
    }
    return this.textOf(this.node.value);
  }

  private currentList(): string[] {
    const seeded = this.ctx.inputs.readList(this.node.id);
    if (seeded.length > 0) {
      return seeded;
    }
    const value = this.node.value;
    if (Array.isArray(value)) {
      const out: string[] = [];
      const items = value as Object[];
      for (let i = 0; i < items.length; i += 1) {
        out.push(this.textOf(items[i]));
      }
      return out;
    }
    return [];
  }

  private isOn(value: string): boolean {
    if (this.multi()) {
      for (let i = 0; i < this.ctx.inputs.readList(this.node.id).length; i += 1) {
        if (this.ctx.inputs.readList(this.node.id)[i] === value) {
          return true;
        }
      }
      for (let i = 0; i < this.picked.length; i += 1) {
        if (this.picked[i] === value) {
          return true;
        }
      }
      return false;
    }
    return value === this.currentSingle();
  }

  private shortLayout(): boolean {
    if (this.multi() || this.allowCustom()) {
      return false;
    }
    for (let i = 0; i < this.node.options.length; i += 1) {
      if (this.optionValue(this.node.options[i]).length > 12) {
        return false;
      }
    }
    return true;
  }

  private pick(value: string): void {
    if (this.ctx.readOnly) {
      return;
    }
    if (this.multi()) {
      const current: string[] = [];
      for (let i = 0; i < this.picked.length; i += 1) {
        current.push(this.picked[i]);
      }
      const next: string[] = [];
      let found = false;
      for (let i = 0; i < current.length; i += 1) {
        if (current[i] === value) {
          found = true;
        } else {
          next.push(current[i]);
        }
      }
      if (!found) {
        next.push(value);
      }
      this.picked = next;
      this.ctx.inputs.setList(this.node.id, next);
    } else {
      if (this.customDraft.length > 0) {
        this.customDraft = '';
      }
      this.ctx.inputs.set(this.node.id, FormulaValue.ofText(value));
    }
  }

  private updateCustom(raw: string): void {
    if (this.ctx.readOnly) {
      return;
    }
    const declared = this.declaredValues();
    if (this.multi()) {
      const patch = applyChoiceCustomDraft(this.currentList(), raw, declared, '', true);
      this.customDraft = patch.draft;
      this.picked = patch.nextList;
      this.ctx.inputs.setList(this.node.id, patch.nextList);
    } else {
      const patch = applyChoiceCustomDraft([this.currentSingle()], raw, declared, '', false);
      this.customDraft = patch.draft;
      this.ctx.inputs.set(this.node.id, FormulaValue.ofText(patch.nextValue));
    }
  }

  @Builder
  optionChip(option: BlueprintNode, index: number) {
    Text(this.optionLabel(option))
      .fontSize(FontSize.caption)
      .fontColor(this.isOn(this.optionValue(option)) ? this.palette.accent : this.palette.ink2)
      .textAlign(TextAlign.Center)
      .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
      .constraintSize({ minHeight: 44 })
      .borderRadius(8)
      .border({ width: 1,
        color: this.isOn(this.optionValue(option)) ? this.palette.accent : this.palette.line })
      .backgroundColor(this.isOn(this.optionValue(option)) ? this.palette.hover : Color.Transparent)
      .onClick(() => {
        this.pick(this.optionValue(option));
      })
  }

  build() {
    Column({ space: Space.xs }) {
      if (rawOf(this.node, 'label') !== undefined) {
        Text(this.textOf(rawOf(this.node, 'label')))
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
      }
      if (this.shortLayout() && this.node.options.length <= 4) {
        Row({ space: Space.xs }) {
          ForEach(this.node.options, (option: BlueprintNode, index: number) => {
            Column() {
              this.optionChip(option, index)
            }
            .layoutWeight(1)
          }, (option: BlueprintNode, index: number) => 'ch:' + index)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      } else {
        Column({ space: Space.xs }) {
          ForEach(this.node.options, (option: BlueprintNode, index: number) => {
            this.optionChip(option, index)
          }, (option: BlueprintNode, index: number) => 'ch:' + index)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      if (this.allowCustom()) {
        TextInput({ text: this.customDraft, placeholder: this.customPlaceholder() })
          .width('100%')
          .backgroundColor(this.palette.hover)
          .fontColor(this.palette.ink)
          .placeholderColor(this.palette.sub)
          .borderRadius(10)
          .padding({ left: Space.sm, right: Space.sm, top: 8, bottom: 8 })
          .enabled(!this.ctx.readOnly)
          .onChange((value: string) => {
            this.updateCustom(value);
          })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private customPlaceholder(): string {
    const placeholder = rawOf(this.node, 'customPlaceholder');
    return typeof placeholder === 'string' ? placeholder as string : '输入自己的回答…';
  }
}

// ---------------------------------------------------------------- 选项

@ComponentV2
struct BlueprintOptions {
  @Param node: BlueprintNode = new BlueprintNode();
  @Param ctx: ViewCtx = new ViewCtx();
  @Param palette: Palette = new Palette();
  @Event onAnswer: (action: string, values: Record<string, Object>) => void =
    (action: string, values: Record<string, Object>) => undefined;
  @Local picked: string[] = [];
  /** allowCustom 的自定义文本框（RN `customText`）。 */
  @Local customText: string = '';

  aboutToAppear(): void {
    // RN `OptionsNode`：`${draftKey}/picked` 与 `${draftKey}/custom` 两个草稿。
    if (this.ctx.draftKey.length === 0 || this.ctx.drafts === undefined) {
      return;
    }
    const picked = this.ctx.drafts.get(this.ctx.draftKey + '/picked');
    if (Array.isArray(picked)) {
      const list: string[] = [];
      const items = picked as Object[];
      for (let i = 0; i < items.length; i += 1) {
        if (typeof items[i] === 'string') {
          list.push(items[i] as string);
        }
      }
      this.picked = list;
    }
    const custom = this.ctx.drafts.get(this.ctx.draftKey + '/custom');
    if (typeof custom === 'string') {
      this.customText = custom as string;
    }
  }

  private saveOptions(): void {
    const drafts = this.ctx.drafts;
    if (this.ctx.draftKey.length === 0 || drafts === undefined) {
      return;
    }
    drafts.set(this.ctx.draftKey + '/picked', this.picked);
    drafts.set(this.ctx.draftKey + '/custom', this.customText);
  }

  private multi(): boolean {
    return rawBool(this.node, 'multi', false);
  }

  private allowCustom(): boolean {
    return rawBool(this.node, 'allowCustom', false);
  }

  private scopeOf(): FormulaScope {
    return createScope(this.ctx.inputs.mapForScope(), this.ctx.lets);
  }

  private labelOf(option: BlueprintNode): string {
    if (option.text.length > 0) {
      return option.text;
    }
    const label = rawOf(option, 'label');
    if (label !== undefined) {
      const compiled = isFormula(label) ? compileFormula(formulaSource(label)) : undefined;
      if (compiled !== undefined && compiled.ok) {
        const resolved = evaluate(compiled.root, this.scopeOf());
        if (resolved !== undefined) {
          return show(resolved);
        }
      } else if (typeof label === 'string') {
        return label as string;
      }
    }
    const value = rawOf(option, 'value');
    if (value !== undefined && typeof value === 'string') {
      return value as string;
    }
    return '';
  }

  private pickedSet(): Set<string> {
    const out: Set<string> = new Set<string>();
    for (let i = 0; i < this.picked.length; i += 1) {
      out.add(this.picked[i]);
    }
    return out;
  }

  private fromSet(set: Set<string>): string[] {
    const out: string[] = [];
    set.forEach((value: string) => {
      out.push(value);
    });
    return out;
  }

  private toggleOptions(): OptionToggleOptions {
    const opts = new OptionToggleOptions();
    opts.multi = this.multi();
    opts.allowCustom = this.allowCustom();
    return opts;
  }

  private submit(selected: string[]): void {
    const values: Record<string, Object> = {};
    const list: string[] = selected;
    values['selected'] = list;
    this.onAnswer(this.node.id, values);
  }

  private toggle(label: string): void {
    if (this.ctx.readOnly) {
      return;
    }
    if (!this.multi() && !this.allowCustom()) {
      this.submit([label]);
      return;
    }
    const patch: OptionPatch = toggleOptionSelection(this.pickedSet(), this.customText, label, this.toggleOptions());
    this.picked = this.fromSet(patch.picked);
    if (patch.customText !== this.customText) {
      this.customText = patch.customText;
    }
    this.saveOptions();
  }

  private onChangeCustom(text: string): void {
    if (this.ctx.readOnly) {
      return;
    }
    const multiOpts = new OptionMultiOptions();
    multiOpts.multi = this.multi();
    const patch: OptionPatch = applyCustomOptionText(this.pickedSet(), text, multiOpts);
    this.customText = patch.customText;
    if (patch.picked.size !== this.picked.length) {
      this.picked = this.fromSet(patch.picked);
    }
    this.saveOptions();
  }

  private effective(): string[] {
    return effectiveOptionSelection(this.pickedSet(), this.customText, this.toggleOptions());
  }

  build() {
    Column({ space: 6 }) {
      ForEach(this.node.options, (option: BlueprintNode, index: number) => {
        Text(this.labelOf(option))
          .fontSize(FontSize.body)
          .fontColor(this.palette.ink)
          .width('100%')
          .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
          .constraintSize({ minHeight: 44 })
          .borderRadius(12)
          .border({
            width: 1,
            color: this.picked.indexOf(this.labelOf(option)) >= 0 ? this.palette.accent : this.palette.line
          })
          .backgroundColor(this.picked.indexOf(this.labelOf(option)) >= 0 ? this.palette.hover : Color.Transparent)
          .onClick(() => {
            this.toggle(this.labelOf(option));
          })
      }, (option: BlueprintNode, index: number) => 'opt:' + index + ':' + this.labelOf(option))
      if (this.allowCustom()) {
        TextInput({ text: this.customText, placeholder: this.customPlaceholderText() })
          .width('100%')
          .backgroundColor(this.palette.hover)
          .fontColor(this.palette.ink)
          .placeholderColor(this.palette.sub)
          .borderRadius(10)
          .padding({ left: Space.sm, right: Space.sm, top: 8, bottom: 8 })
          .enabled(!this.ctx.readOnly)
          .onChange((value: string) => {
            this.onChangeCustom(value);
          })
      }
      if (this.multi() || this.allowCustom()) {
        Text('提交')
          .fontSize(FontSize.body)
          .fontColor(this.effective().length === 0 ? this.palette.sub : this.palette.card)
          .width('100%')
          .textAlign(TextAlign.Center)
          .constraintSize({ minHeight: 44 })
          .borderRadius(9999)
          .backgroundColor(this.effective().length === 0 ? this.palette.hover : this.palette.accent)
          .onClick(() => {
            const selected = this.effective();
            if (selected.length === 0) {
              return;
            }
            this.submit(selected);
          })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private customPlaceholderText(): string {
    const placeholder = rawOf(this.node, 'customPlaceholder');
    return typeof placeholder === 'string' ? placeholder as string : '输入自己的回答…';
  }
}

// ---------------------------------------------------------------- 表单

class FormField {
  key: string = '';
  label: string = '';
  placeholder: string = '';
  multiline: boolean = false;
  value: string = '';
}

@ComponentV2
struct BlueprintForm {
  @Param node: BlueprintNode = new BlueprintNode();
  @Param ctx: ViewCtx = new ViewCtx();
  @Param palette: Palette = new Palette();
  @Event onAnswer: (action: string, values: Record<string, Object>) => void =
    (action: string, values: Record<string, Object>) => undefined;
  @Local fields: FormField[] = [];
  @Local version: number = 0;

  aboutToAppear(): void {
    const list: FormField[] = [];
    const rawFields = rawList(this.node, 'fields');
    for (let i = 0; i < rawFields.length; i += 1) {
      const item = rawFields[i];
      const field = new FormField();
      field.key = String(i);
      if (isRecordValue(item)) {
        const record = item as Record<string, Object>;
        const id = record['id'];
        if (typeof id === 'string' && (id as string).length > 0) {
          field.key = id as string;
        }
        const label = record['label'];
        if (typeof label === 'string') {
          field.label = label as string;
        }
        const placeholder = record['placeholder'];
        if (typeof placeholder === 'string') {
          field.placeholder = placeholder as string;
        }
        field.multiline = record['kind'] === 'multiline';
      }
      list.push(field);
    }
    // RN `FormNode`：`${draftKey}/form` 存 `Record<string, string>`。
    if (this.ctx.draftKey.length > 0 && this.ctx.drafts !== undefined) {
      const stored = this.ctx.drafts.get(this.ctx.draftKey + '/form');
      if (stored !== undefined && !Array.isArray(stored) && typeof stored === 'object') {
        const record = stored as Record<string, Object>;
        for (let i = 0; i < list.length; i += 1) {
          const value = record[list[i].key];
          if (typeof value === 'string') {
            list[i].value = value as string;
          }
        }
      }
    }
    this.fields = list;
  }

  private saveForm(): void {
    const drafts = this.ctx.drafts;
    if (this.ctx.draftKey.length === 0 || drafts === undefined) {
      return;
    }
    const record: Record<string, Object> = {};
    for (let i = 0; i < this.fields.length; i += 1) {
      record[this.fields[i].key] = this.fields[i].value;
    }
    drafts.set(this.ctx.draftKey + '/form', record);
  }

  private submitLabel(): string {
    const declared = rawOf(this.node, 'submitLabel');
    if (declared !== undefined && typeof declared === 'string' && (declared as string).length > 0) {
      return declared as string;
    }
    return '提交';
  }

  private update(index: number, value: string): void {
    const next: FormField[] = [];
    for (let i = 0; i < this.fields.length; i += 1) {
      const field = new FormField();
      field.key = this.fields[i].key;
      field.label = this.fields[i].label;
      field.placeholder = this.fields[i].placeholder;
      field.multiline = this.fields[i].multiline;
      field.value = i === index ? value : this.fields[i].value;
      next.push(field);
    }
    this.fields = next;
    this.version += 1;
    this.saveForm();
  }

  build() {
    Column({ space: Space.sm }) {
      ForEach(this.fields, (field: FormField, index: number) => {
        Column({ space: Space.xs }) {
          if (field.label.length > 0) {
            Text(field.label)
              .fontSize(FontSize.caption)
              .fontColor(this.palette.ink2)
          }
          TextInput({ text: field.value, placeholder: field.placeholder })
            .width('100%')
            .backgroundColor(this.palette.hover)
            .fontColor(this.palette.ink)
            .placeholderColor(this.palette.sub)
            .borderRadius(10)
            .enabled(!this.ctx.readOnly)
            .onChange((value: string) => {
              this.update(index, value);
            })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }, (field: FormField, index: number) => 'f:' + field.key)
      Text(this.submitLabel())
        .fontSize(FontSize.body)
        .fontColor(this.palette.card)
        .width('100%')
        .textAlign(TextAlign.Center)
        .constraintSize({ minHeight: 44 })
        .borderRadius(9999)
        .backgroundColor(this.palette.accent)
        .onClick(() => {
          const fields: Record<string, Object> = {};
          for (let i = 0; i < this.fields.length; i += 1) {
            fields[this.fields[i].key] = this.fields[i].value;
          }
          const values: Record<string, Object> = {};
          values['fields'] = fields;
          this.onAnswer(this.node.id, values);
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

// ---------------------------------------------------------------- 图表

/**
 * 柱 / 横条 / 折线 / 面积 / 环形 / 散点。用 Canvas 画（ArkUI 原生 `Canvas` + 2D 上下文），
 * 类别标签、图例、表格视图用常规组件叠在下面。
 * `pinned`：点类别固定显示该列数值并淡化其余（`view.tsx:573-627`）；「…」菜单
 * 提供「View as table / 复制为 CSV」（`view.tsx:628-644`）。
 * 散点：RN 不画散点图，而是把前 20 行元组画成表格（`view.tsx:233-242`）。
 */
@ComponentV2
struct BlueprintChart {
  @Param node: BlueprintNode = new BlueprintNode();
  @Param ctx: ViewCtx = new ViewCtx();
  @Param palette: Palette = new Palette();
  @Local hidden: number[] = [];
  @Local asTable: boolean = false;
  /** 固定的类别下标；-1 = 未固定（RN `pinned`）。 */
  @Local pinned: number = -1;
  /** 「…」菜单展开（RN `menu`）。 */
  @Local menu: boolean = false;
  @Local categories: string[] = [];
  @Local series: ChartSeries[] = [];
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx2d: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private chartHeight: number = 160;

  aboutToAppear(): void {
    this.rebuild();
  }

  private scopeOf(): FormulaScope {
    return createScope(this.ctx.inputs.mapForScope(), this.ctx.lets);
  }

  private chartKind(): string {
    const declared = rawOf(this.node, 'kind');
    let kind = this.node.type === 'donut' ? 'donut' : 'bar';
    if (declared !== undefined && typeof declared === 'string' && (declared as string).length > 0) {
      kind = declared as string;
    }
    // RN `view.tsx:246`：sparkline 当折线，histogram/waterfall 当柱状。
    if (kind === 'sparkline') {
      return 'line';
    }
    if (kind === 'histogram' || kind === 'waterfall') {
      return 'bar';
    }
    return kind;
  }

  /** RN `view.tsx:233-242`：散点 = 前 20 行 `[colorKey?, xKey, yKey]` 的字符串表。 */
  private scatterColumns(): string[] {
    const xKey = rawStr(this.node, 'xKey').length > 0 ? rawStr(this.node, 'xKey') : 'x';
    const yKey = rawStr(this.node, 'yKey').length > 0 ? rawStr(this.node, 'yKey') : 'y';
    const colorKey = rawStr(this.node, 'colorKey');
    return colorKey.length > 0 ? [colorKey, xKey, yKey] : [xKey, yKey];
  }

  private scatterRows(columns: string[]): string[][] {
    const out: string[][] = [];
    const data = rawList(this.node, 'data');
    for (let i = 0; i < data.length && i < 20; i += 1) {
      const item = data[i];
      const row: string[] = [];
      for (let c = 0; c < columns.length; c += 1) {
        let cell = '';
        if (isRecordValue(item)) {
          const record = item as Record<string, Object>;
          const value = record[columns[c]];
          if (value !== undefined && value !== null) {
            cell = typeof value === 'string' ? value as string : String(value);
          }
        }
        row.push(cell);
      }
      out.push(row);
    }
    return out;
  }

  private pick(index: number): void {
    this.pinned = this.pinned === index ? -1 : index;
  }

  /** 表格/CSV 都用的列与行（RN `table`）。 */
  private tableColumns(): string[] {
    if (this.chartKind() === 'donut') {
      const name = this.series.length > 0 ? this.series[0].name : '';
      return ['', name];
    }
    const columns: string[] = [''];
    for (let i = 0; i < this.series.length; i += 1) {
      columns.push(this.series[i].name);
    }
    return columns;
  }

  private tableRow(categoryIndex: number): string[] {
    const row: string[] = [];
    row.push(this.categories.length > categoryIndex ? this.categories[categoryIndex] : '');
    if (this.chartKind() === 'donut') {
      row.push(String(this.donutValue(categoryIndex)));
      return row;
    }
    for (let i = 0; i < this.series.length; i += 1) {
      const values = this.series[i].values;
      row.push(values.length > categoryIndex ? String(values[categoryIndex]) : '');
    }
    return row;
  }

  private copyCsv(): void {
    const columns = this.tableColumns();
    const lines: string[] = [columns.join(',')];
    for (let i = 0; i < this.categories.length; i += 1) {
      lines.push(this.tableRow(i).join(','));
    }
    const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, lines.join('\n'));
    pasteboard.getSystemPasteboard().setData(data).catch((error: BusinessError) => undefined);
    this.menu = false;
  }

  private numberAt(value: Object | undefined): number {
    if (value === undefined) {
      return 0;
    }
    if (isFormula(value)) {
      const compiled = compileFormula(formulaSource(value));
      if (!compiled.ok) {
        return 0;
      }
      const resolved = evaluate(compiled.root, this.scopeOf());
      return resolved === undefined ? 0 : resolved.asNumber();
    }
    const literal = literalOf(value);
    if (literal === undefined) {
      return 0;
    }
    const n = literal.asNumber();
    return n !== n ? 0 : n;
  }

  private rebuild(): void {
    const categories: string[] = [];
    const rawCategories = rawList(this.node, 'categories');
    for (let i = 0; i < rawCategories.length; i += 1) {
      const item = rawCategories[i];
      if (typeof item === 'string') {
        categories.push(item as string);
      } else if (isRecordValue(item)) {
        const record = item as Record<string, Object>;
        const label = record['label'] !== undefined ? record['label'] : record['name'];
        categories.push(typeof label === 'string' ? label as string : String(i + 1));
      } else {
        categories.push(String(i + 1));
      }
    }
    const series: ChartSeries[] = [];
    const rawSeries = rawList(this.node, 'series');
    for (let i = 0; i < rawSeries.length; i += 1) {
      const item = rawSeries[i];
      const entry = new ChartSeries();
      entry.name = String(i + 1);
      const values: number[] = [];
      if (isRecordValue(item)) {
        const record = item as Record<string, Object>;
        const name = record['name'];
        if (typeof name === 'string' && (name as string).length > 0) {
          entry.name = name as string;
        }
        const list = record['values'] !== undefined ? record['values'] : record['data'];
        if (list !== undefined && Array.isArray(list)) {
          const items = list as Object[];
          for (let j = 0; j < items.length; j += 1) {
            values.push(this.numberAt(items[j]));
          }
        }
      }
      entry.values = values;
      series.push(entry);
    }
    this.categories = categories;
    this.series = series;
  }

  private colors(): string[] {
    return [this.palette.accent, this.palette.qing, this.palette.xiang, this.palette.danger,
      this.palette.qingd, this.palette.xiangd];
  }

  private colorAt(index: number): string {
    const list = this.colors();
    return list[index % list.length];
  }

  private isHidden(index: number): boolean {
    return this.hidden.indexOf(index) >= 0;
  }

  private toggleSeries(index: number): void {
    const next: number[] = [];
    let found = false;
    for (let i = 0; i < this.hidden.length; i += 1) {
      if (this.hidden[i] === index) {
        found = true;
      } else {
        next.push(this.hidden[i]);
      }
    }
    if (!found) {
      next.push(index);
    }
    this.hidden = next;
  }

  private maxValue(): number {
    let max = 1;
    for (let i = 0; i < this.series.length; i += 1) {
      if (this.isHidden(i)) {
        continue;
      }
      for (let j = 0; j < this.series[i].values.length; j += 1) {
        if (this.series[i].values[j] > max) {
          max = this.series[i].values[j];
        }
      }
    }
    return max;
  }

  private draw(): void {
    const width = this.ctx2d.width;
    const height = this.ctx2d.height;
    this.ctx2d.clearRect(0, 0, width, height);
    if (width <= 0 || height <= 0 || this.categories.length === 0) {
      return;
    }
    const kind = this.chartKind();
    if (kind === 'donut') {
      this.drawDonut(width, height);
      return;
    }
    if (kind === 'line' || kind === 'area') {
      this.drawLines(width, height, kind === 'area');
      return;
    }
    this.drawBars(width, height, kind === 'hbar');
  }

  private drawBars(width: number, height: number, horizontal: boolean): void {
    const pad = 6;
    const max = this.maxValue();
    const groups = Math.max(1, this.categories.length);
    const visible: number[] = [];
    for (let i = 0; i < this.series.length; i += 1) {
      if (!this.isHidden(i)) {
        visible.push(i);
      }
    }
    const lanes = Math.max(1, visible.length);
    for (let lane = 0; lane < visible.length; lane += 1) {
      const index = visible[lane];
      const values = this.series[index].values;
      this.ctx2d.fillStyle = this.colorAt(index);
      for (let i = 0; i < groups; i += 1) {
        const value = i < values.length ? values[i] : 0;
        // RN `opacity={pinned === -1 || pinned === i ? 1 : 0.25}`。
        this.ctx2d.globalAlpha = this.pinned === -1 || this.pinned === i ? 1 : 0.25;
        if (horizontal) {
          const laneHeight = (height - pad * 2) / groups;
          const barHeight = Math.max(3, laneHeight / lanes - 2);
          const y = pad + i * laneHeight + lane * (laneHeight / lanes);
          const barWidth = Math.max(1, value / max * (width - pad * 2));
          this.ctx2d.fillRect(pad, y, barWidth, barHeight);
        } else {
          const laneWidth = (width - pad * 2) / groups;
          const barWidth = Math.max(3, laneWidth / lanes - 2);
          const x = pad + i * laneWidth + lane * (laneWidth / lanes);
          const barHeight = Math.max(1, value / max * (height - pad * 2));
          this.ctx2d.fillRect(x, height - pad - barHeight, barWidth, barHeight);
        }
        this.ctx2d.globalAlpha = 1;
      }
    }
  }

  private drawLines(width: number, height: number, area: boolean): void {
    const pad = 6;
    const max = this.maxValue();
    const groups = Math.max(1, this.categories.length);
    for (let index = 0; index < this.series.length; index += 1) {
      if (this.isHidden(index)) {
        continue;
      }
      const values = this.series[index].values;
      if (values.length === 0) {
        continue;
      }
      const color = this.colorAt(index);
      const xs: number[] = [];
      const ys: number[] = [];
      for (let i = 0; i < values.length; i += 1) {
        xs.push(pad + (i + 0.5) * (width - pad * 2) / groups);
        ys.push(height - pad - (values[i] / max) * (height - pad * 2));
      }
      this.ctx2d.beginPath();
      this.ctx2d.moveTo(xs[0], ys[0]);
      for (let i = 1; i < xs.length; i += 1) {
        this.ctx2d.lineTo(xs[i], ys[i]);
      }
      this.ctx2d.strokeStyle = color;
      this.ctx2d.lineWidth = 2;
      this.ctx2d.stroke();
      if (area) {
        this.ctx2d.lineTo(xs[xs.length - 1], height - pad);
        this.ctx2d.lineTo(xs[0], height - pad);
        this.ctx2d.closePath();
        this.ctx2d.fillStyle = color;
        this.ctx2d.globalAlpha = 0.22;
        this.ctx2d.fill();
        this.ctx2d.globalAlpha = 1;
      }
    }
  }

  private drawDonut(width: number, height: number): void {
    const total = this.donutTotal();
    const cx = width / 2;
    const cy = height / 2;
    const outer = Math.min(width, height) / 2 - 6;
    if (outer <= 0) {
      return;
    }
    let from = -Math.PI / 2;
    for (let i = 0; i < this.categories.length; i += 1) {
      if (this.isHidden(i)) {
        continue;
      }
      const value = this.donutValue(i);
      const sweep = total <= 0 ? 0 : value / total * Math.PI * 2;
      if (sweep > 0) {
        this.ctx2d.beginPath();
        this.ctx2d.moveTo(cx, cy);
        this.ctx2d.arc(cx, cy, outer, from, from + sweep);
        this.ctx2d.closePath();
        this.ctx2d.fillStyle = this.colorAt(i);
        this.ctx2d.globalAlpha = this.pinned === -1 || this.pinned === i ? 1 : 0.25;
        this.ctx2d.fill();
        this.ctx2d.globalAlpha = 1;
      }
      from += sweep;
    }
    // 中心挖空（不依赖合成模式：直接盖一块卡片底色）
    this.ctx2d.beginPath();
    this.ctx2d.arc(cx, cy, outer * 0.55, 0, Math.PI * 2);
    this.ctx2d.fillStyle = this.palette.card;
    this.ctx2d.fill();
  }

  private donutValue(index: number): number {
    if (this.series.length === 0) {
      return 0;
    }
    const values = this.series[0].values;
    return index < values.length ? values[index] : 0;
  }

  private donutTotal(): number {
    let total = 0;
    for (let i = 0; i < this.categories.length; i += 1) {
      total += this.donutValue(i);
    }
    return total;
  }

  private legendName(index: number): string {
    if (this.chartKind() === 'donut') {
      return index < this.categories.length ? this.categories[index] : '';
    }
    return index < this.series.length ? this.series[index].name : '';
  }

  private legendCount(): number {
    return this.chartKind() === 'donut' ? this.categories.length : this.series.length;
  }

  private captionText(): string {
    const declared = rawOf(this.node, 'caption');
    if (declared === undefined) {
      return '';
    }
    if (isFormula(declared)) {
      const compiled = compileFormula(formulaSource(declared));
      if (!compiled.ok) {
        return '';
      }
      const resolved = evaluate(compiled.root, this.scopeOf());
      return resolved === undefined ? '' : show(resolved);
    }
    return typeof declared === 'string' ? declared as string : '';
  }

  private unitText(): string {
    const declared = rawOf(this.node, 'unit');
    return typeof declared === 'string' ? declared as string : '';
  }

  private cellValue(seriesIndex: number, categoryIndex: number): string {
    if (this.chartKind() === 'donut') {
      return String(this.donutValue(categoryIndex)) + this.unitText();
    }
    const values = seriesIndex < this.series.length ? this.series[seriesIndex].values : [];
    return (categoryIndex < values.length ? String(values[categoryIndex]) : '—') + this.unitText();
  }

  /** 固定的那一列的读数（RN `view.tsx:627`）。 */
  private pinnedText(): string {
    const index = this.pinned;
    if (index < 0 || index >= this.categories.length) {
      return '';
    }
    const unit = this.unitText();
    if (this.chartKind() === 'donut') {
      return this.categories[index] + ' ' + String(this.donutValue(index)) + unit;
    }
    const parts: string[] = [];
    for (let i = 0; i < this.series.length; i += 1) {
      if (this.isHidden(i)) {
        continue;
      }
      const values = this.series[i].values;
      const value = index < values.length ? String(values[index]) : '—';
      parts.push(this.series[i].name + ' ' + value + unit);
    }
    return this.categories[index] + ': ' + parts.join(' · ');
  }

  @Monitor('hidden')
  onHiddenChanged(): void {
    this.draw();
  }

  @Monitor('pinned')
  onPinnedChanged(): void {
    this.draw();
  }

  @Builder
  scatterView() {
    Column({ space: 6 }) {
      Column() {
        Row() {
          ForEach(this.scatterColumns(), (column: string, index: number) => {
            Text(column)
              .fontSize(FontSize.caption)
              .fontColor(this.palette.ink2)
              .fontWeight(FontWeight.Medium)
              .width(88)
              .padding({ left: Space.sm, right: Space.sm, top: 6, bottom: 6 })
              .border({ width: { left: index > 0 ? 0.5 : 0 }, color: { left: this.palette.line } })
          }, (column: string, index: number) => 'sc:' + index + ':' + column)
        }
        .backgroundColor(this.palette.hover)
        ForEach(this.scatterRows(this.scatterColumns()), (row: string[], rowIndex: number) => {
          Row() {
            ForEach(row, (cell: string, cellIndex: number) => {
              Text(cell)
                .fontSize(FontSize.caption)
                .fontColor(this.palette.ink)
                .width(88)
                .padding({ left: Space.sm, right: Space.sm, top: 6, bottom: 6 })
                .border({ width: { left: cellIndex > 0 ? 0.5 : 0 }, color: { left: this.palette.line } })
            }, (cell: string, cellIndex: number) => 'scv:' + rowIndex + ':' + cellIndex)
          }
          .border({ width: { top: 1 }, color: { top: this.palette.line } })
        }, (row: string[], rowIndex: number) => 'scr:' + rowIndex)
      }
      .border({ width: 1, color: this.palette.line, radius: 10 })
      .borderRadius(10)
      .clip(true)
      if (this.captionText().length > 0) {
        Text(this.captionText())
          .fontSize(FontSize.caption)
          .fontColor(this.palette.sub)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  tableView() {
    Column() {
      ForEach(this.categories, (category: string, categoryIndex: number) => {
        Row() {
          Text(category)
            .fontSize(FontSize.caption)
            .fontColor(this.palette.ink2)
            .width(96)
            .padding({ left: Space.sm, right: Space.sm, top: 4, bottom: 4 })
          ForEach(this.series, (entry: ChartSeries, seriesIndex: number) => {
            Text(this.cellValue(seriesIndex, categoryIndex))
              .fontSize(FontSize.caption)
              .fontColor(this.palette.ink)
              .width(88)
              .padding({ left: Space.sm, right: Space.sm, top: 4, bottom: 4 })
          }, (entry: ChartSeries, seriesIndex: number) => 'cv:' + seriesIndex)
        }
        .border({ width: { top: categoryIndex === 0 ? 0 : 1 }, color: { top: this.palette.line } })
      }, (category: string, categoryIndex: number) => 'cat:' + categoryIndex + ':' + category)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .border({ width: 1, color: this.palette.line, radius: 10 })
    .borderRadius(10)
  }

  @Builder
  chartCanvas() {
    Stack({ alignContent: Alignment.TopStart }) {
      Canvas(this.ctx2d)
        .width('100%')
        .height(this.chartHeight)
        .onReady(() => {
          this.draw();
        })
      // RN 的透明触点条：点某列即固定该列读数（图表按 280 宽等比到实际宽度）。
      Row() {
        ForEach(this.categories, (category: string, index: number) => {
          Row()
            .layoutWeight(1)
            .height('100%')
            .onClick(() => {
              this.pick(index);
            })
        }, (category: string, index: number) => 'touch:' + index)
      }
      .width('100%')
      .height(this.chartHeight)
    }
    .width('100%')
    .height(this.chartHeight)
  }

  @Builder
  legendRow() {
    Row() {
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.legendIndexes(), (index: number) => {
          Row({ space: Space.xs }) {
            Row()
              .width(8)
              .height(8)
              .borderRadius(2)
              .backgroundColor(this.colorAt(index))
            Text(this.legendName(index))
              .fontSize(FontSize.caption)
              .fontColor(this.palette.ink2)
          }
          .margin({ right: Space.md, top: Space.xs })
          .opacity(this.isHidden(index) ? 0.35 : 1)
          .onClick(() => {
            this.toggleSeries(index);
          })
        }, (index: number) => 'lg:' + index)
      }
      .layoutWeight(1)

      IconMore({ markSize: 18, color: this.palette.sub })
        .margin({ left: Space.sm, top: Space.xs })
        .accessibilityText('更多')
        .onClick(() => {
          this.menu = !this.menu;
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  build() {
    Column({ space: Space.xs }) {
      if (this.asTable) {
        this.tableView()
        Text('View as chart')
          .fontSize(FontSize.caption)
          .fontColor(this.palette.accent)
          .onClick(() => {
            this.asTable = false;
          })
      } else if (this.chartKind() === 'scatter') {
        this.scatterView()
      } else {
        this.chartCanvas()
        if (this.chartKind() !== 'donut' && this.chartKind() !== 'hbar') {
          Row() {
            ForEach(this.categories, (category: string, index: number) => {
              Text(category)
                .fontSize(FontSize.caption)
                .fontColor(this.pinned === index ? this.palette.ink : this.palette.sub)
                .layoutWeight(1)
                .maxLines(1)
                .textAlign(TextAlign.Center)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }, (category: string, index: number) => 'x:' + index + ':' + category)
          }
          .width('100%')
        }
        if (this.pinned >= 0) {
          Text(this.pinnedText())
            .fontSize(FontSize.caption)
            .fontColor(this.palette.ink)
            .width('100%')
        }
        this.legendRow()
        if (this.menu) {
          Row({ space: Space.lg }) {
            Text('View as table')
              .fontSize(FontSize.caption)
              .fontColor(this.palette.accent)
              .onClick(() => {
                this.asTable = true;
                this.menu = false;
              })
            Text('复制为 CSV')
              .fontSize(FontSize.caption)
              .fontColor(this.palette.accent)
              .onClick(() => {
                this.copyCsv();
              })
          }
          .margin({ top: 6 })
        }
        if (this.captionText().length > 0) {
          Text(this.captionText())
            .fontSize(FontSize.caption)
            .fontColor(this.palette.sub)
            .margin({ top: 2 })
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private legendIndexes(): number[] {
    const out: number[] = [];
    const count = this.legendCount();
    for (let i = 0; i < count; i += 1) {
      out.push(i);
    }
    return out;
  }
}
