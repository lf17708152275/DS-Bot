// 内联视图拆分（T023，闭 05 台账 D-06）← `mobile/src/screens/chat/inline-views.ts`
// v0.4.12 的移植。
//
// 会话里的 show_view 卡片拆成三组（对齐桌面端 WidgetCell + WidgetDock，闭合
// team 状态与 transcript 的重叠窗口）：
// - inline：transcript 里还挂着这张视图的 pending 工具调用行 —— 卡片在它的
//   调用点内联渲染（ChatBubble 的 `pendingView` 分支）；
// - suppressed：transcript 已经落了同一张视图（或带它回执的 answer 行）——
//   team 状态里的这份是陈旧幽灵：不出尾卡、不占行键、不双渲染；
// - tail：loaded transcript 里没有（隐藏回合 / 滚过的 part / 未加载的历史 /
//   老 host）—— 会话尾部兜底出整卡（PendingTailCard 的 view 行）。
//
// 哨兵约定（对拍口径）：RN 的 `id?: string` / `callId?: string` 在模型层是
// `ShownView.id/callId: string`（`''` = 未带）与 `ChatItem.id?: string`
//（`undefined` = 未带）；匹配时「长度 > 0 / 非空」视为「带 id」。两边都有 id
// 且不一致时**绝不**回退 callId（RN `matchesPendingView` 同语义）。
//
// 行序沿用 RN 的倒序语义：rows 由 ChatPage 构造成「index 0 = 最新行」。
// RN 的五个 choice 草稿 helper（`toggleOptionSelection` 等）属 D-10
// ChoiceNode 草稿，随 transcript 视图（T026+）移植，此处不带。

import { BlueprintNode, ChatItem, ShownView } from './Models';
import { ChatViewEntry } from './Pending';

/** 给视图卡带框的控件（`docs/plans/2026-10-20-widget-views.md`）：纯展示的
 * 视图无框融进会话流；带本地输入或答复动作的带轻卡框。 */
const CONTROL_TYPES: Set<string> = new Set<string>(['slider', 'number', 'choice',
  'toggle', 'input', 'options', 'confirm', 'form', 'submit']);

/** `splitChatViews` 的一行输入：transcript 行 + 行键（倒序，index 0 = 最新）。 */
export class SplitRow {
  item: ChatItem = new ChatItem();
  key: string = '';
}

/** inline 组的一项：配对的视图 + 它在倒序列表里的落点（RN `InlineViewMatch`）。 */
export class InlineViewMatch {
  sessionId: string = '';
  view: ShownView = new ShownView();
  rowIndex: number = 0;
  rowKey: string = '';
}

/** `splitChatViews` 的结果（RN 的四字段对象，ArkTS 收成类）。 */
export class ViewSplit {
  inline: InlineViewMatch[] = [];
  tail: ChatViewEntry[] = [];
  suppressed: ChatViewEntry[] = [];
  inlineByKey: Map<string, ChatViewEntry> = new Map<string, ChatViewEntry>();
}

/** ChatBubble 的 `pendingView` 参数（RN `Item` 的 `pendingView` 传值形状）。 */
export class PendingViewRef {
  sessionId: string = '';
  view: ShownView = new ShownView();
}

/** 这棵蓝图里有没有本地控件（RN `viewHasControls`）。带 id 的散点图也算控件。 */
export function viewHasControls(node: BlueprintNode | undefined): boolean {
  if (node === undefined) {
    return false;
  }
  if (CONTROL_TYPES.has(node.type)) {
    return true;
  }
  // `chart` + `kind: 'scatter'` + 非空 `id`（RN：`rec.type === 'chart' &&
  // rec.kind === 'scatter' && rec.id !== ''`）；`kind` 不在 BlueprintNode 的
  // 具名字段里，从 raw 取。
  const kind = node.raw['kind'];
  if (node.type === 'chart' && kind === 'scatter' && node.id.length > 0) {
    return true;
  }
  for (let i = 0; i < node.children.length; i += 1) {
    if (viewHasControls(node.children[i])) {
      return true;
    }
  }
  return false;
}

/**
 * 一条 pending 的 transcript 行与它的视图卡配对（RN `matchesPendingView`）：
 * id 优先；只有单侧没有 id 时才比 callId。两边都有 id 且不一致绝不回退。
 */
export function matchesPendingView(item: ChatItem, pending: ShownView): boolean {
  if (item.kind !== 'view' || item.pending !== true) {
    return false;
  }
  const itemHasId = item.id !== undefined && item.id.length > 0;
  if (pending.id.length > 0 && itemHasId) {
    return item.id === pending.id;
  }
  const itemHasCall = item.callId !== undefined && item.callId.length > 0;
  if (pending.callId.length > 0 && itemHasCall) {
    return item.callId === pending.callId;
  }
  return false;
}

/**
 * 同一身份判定，不看行的 pending 标记（RN `sameViewIdentity`）：视图已存进
 * transcript 时，team 状态里的副本不再出尾卡的重叠检查。
 */
function sameViewIdentity(item: ChatItem, view: ShownView): boolean {
  if (item.kind !== 'view') {
    return false;
  }
  const itemHasId = item.id !== undefined && item.id.length > 0;
  if (view.id.length > 0 && itemHasId) {
    return item.id === view.id;
  }
  const itemHasCall = item.callId !== undefined && item.callId.length > 0;
  if (view.callId.length > 0 && itemHasCall) {
    return item.callId === view.callId;
  }
  return false;
}

/**
 * 把会话的 pending show_view 卡拆成 inline / suppressed / tail 三组
 * （RN `splitChatViews`）。`inlineByKey` 键 = 行的 transcript key，
 * ChatPage 用它把配对卡下发给对应 ChatBubble。
 */
export function splitChatViews(rows: SplitRow[], shownViews: ChatViewEntry[]): ViewSplit {
  const out = new ViewSplit();
  const seenTail = new Set<string>();
  for (let i = 0; i < shownViews.length; i += 1) {
    const entry = shownViews[i];
    let rowIndex = -1;
    for (let r = 0; r < rows.length; r += 1) {
      if (matchesPendingView(rows[r].item, entry.view)) {
        rowIndex = r;
        break;
      }
    }
    if (rowIndex >= 0) {
      const match = new InlineViewMatch();
      match.sessionId = entry.sessionId;
      match.view = entry.view;
      match.rowIndex = rowIndex;
      match.rowKey = rows[rowIndex].key;
      out.inline.push(match);
      out.inlineByKey.set(match.rowKey, entry);
      continue;
    }
    // transcript 已展示同一张视图（settled 的 view 行，或带它回执的 answer 行）。
    let settled = false;
    for (let r = 0; r < rows.length && !settled; r += 1) {
      const item = rows[r].item;
      if (sameViewIdentity(item, entry.view)) {
        settled = true;
        break;
      }
      if (item.kind === 'answer' && entry.view.id.length > 0 && item.views !== undefined) {
        for (let v = 0; v < item.views.length; v += 1) {
          if (item.views[v] === entry.view.id) {
            settled = true;
            break;
          }
        }
      }
    }
    if (settled) {
      out.suppressed.push(entry);
      continue;
    }
    const vid = entry.view.id.length > 0 ? entry.view.id : entry.view.callId;
    const dedupe = `${entry.sessionId}:${vid}`;
    if (seenTail.has(dedupe)) {
      continue;
    }
    seenTail.add(dedupe);
    out.tail.push(entry);
  }
  return out;
}

/**
 * 内联卡不贴着最新一行时的「跳转提醒」文案（RN `viewReminderLabel`）。
 * zh 词典（`i18n.ts:217-218,325`）：`'{bot} 等你回复：{title}'` /
 * `'{bot} 等你回复'`；Bot 名缺省回退 `'Bot'`（zh 的 `'the Bot'`）。
 */
export function viewReminderLabel(botName: string, title: string): string {
  const trimmed = botName.trim();
  const bot = trimmed.length > 0 ? trimmed : 'Bot';
  const cleanTitle = title.trim();
  return cleanTitle.length > 0 ? `${bot} 等你回复：${cleanTitle}` : `${bot} 等你回复`;
}

/**
 * 一张 pending 视图应答的 focus key（RN `viewFocusKey`）：带会话段命名，
 * 群里两个成员的卡不共享 focus；与尾卡的 id（`tail-model.ts` 的 `view:` 卡）一致。
 */
export function viewFocusKey(entry: ChatViewEntry): string {
  const vid = entry.view.id.length > 0 ? entry.view.id : entry.view.callId;
  return `view:${entry.sessionId}:${vid}`;
}

// ---------------------------------------------------------------- 选择/选项草稿
//
// T047：RN `inline-views.ts:123-190` 的五个 helper，供 `ShownView` 的
// `choice`(allowCustom/multi) 与 `options`(allowCustom) 复用。语义 1:1；
// 形态差异见文件头（ArkTS 程序化 Set<string>、`null`→`undefined` 哨兵）。

/** `toggleOptionSelection` / `applyCustomOptionText` 的入参开关（RN 内联对象）。 */
export class OptionToggleOptions {
  multi: boolean = false;
  allowCustom: boolean = false;
}

/** `applyCustomOptionText` 只关心 multi。 */
export class OptionMultiOptions {
  multi: boolean = false;
}

/** `{ picked, customText }`（RN 返回值）。 */
export class OptionPatch {
  picked: Set<string> = new Set<string>();
  customText: string = '';
}

function copySet(source: Set<string>): Set<string> {
  const out: Set<string> = new Set<string>();
  source.forEach((value: string) => {
    out.add(value);
  });
  return out;
}

/**
 * RN `toggleOptionSelection`：点一个选项——已选则取消；multi 追加，单选清空只留它。
 * 单选 + allowCustom 时清掉自定义文本（选预设即弃自定义）。
 */
export function toggleOptionSelection(picked: Set<string>, customText: string, value: string,
  opts: OptionToggleOptions): OptionPatch {
  const nextPicked = copySet(picked);
  if (nextPicked.has(value)) {
    nextPicked.delete(value);
  } else if (opts.multi) {
    nextPicked.add(value);
  } else {
    nextPicked.clear();
    nextPicked.add(value);
  }
  const nextCustom = (!opts.multi && opts.allowCustom && customText !== '') ? '' : customText;
  const patch = new OptionPatch();
  patch.picked = nextPicked;
  patch.customText = nextCustom;
  return patch;
}

/**
 * RN `applyCustomOptionText`：编辑自定义文本框——单选且输入非空且已选了选项时清空选项集；
 * 否则选项集不变。
 */
export function applyCustomOptionText(picked: Set<string>, text: string,
  opts: OptionMultiOptions): OptionPatch {
  const nextPicked = (!opts.multi && text.trim() !== '' && picked.size > 0)
    ? new Set<string>() : copySet(picked);
  const patch = new OptionPatch();
  patch.picked = nextPicked;
  patch.customText = text;
  return patch;
}

/**
 * RN `effectiveOptionSelection`：提交用的最终选中列表——multi 追加去重的自定义文本，
 * 单选 allowCustom 下自定义文本非空即只用它，否则用已选。
 */
export function effectiveOptionSelection(picked: Set<string>, customText: string,
  opts: OptionToggleOptions): string[] {
  const trimmed = customText.trim();
  const out: string[] = [];
  if (opts.multi) {
    picked.forEach((value: string) => {
      out.push(value);
    });
    if (opts.allowCustom && trimmed !== '' && !picked.has(trimmed)) {
      out.push(trimmed);
    }
    return out;
  }
  if (opts.allowCustom && trimmed !== '') {
    return [trimmed];
  }
  picked.forEach((value: string) => {
    out.push(value);
  });
  return out;
}

/** `applyChoiceCustomDraft` / `initialChoiceCustomDraft` 的返回值（单选+多选合一）。 */
export class ChoiceDraftPatch {
  draft: string = '';
  /** 单选时的下一值（multi 时为空串，用 `nextList`）。 */
  nextValue: string = '';
  /** 多选时的下一列表（单选时为空）。 */
  nextList: string[] = [];
}

/**
 * RN `applyChoiceCustomDraft`：`choice` 的自定义草稿——multi 时只保留声明过的值再按需追加
 * 自定义；单选时自定义非空即用它，否则回退 `fallbackValue`。
 */
export function applyChoiceCustomDraft(current: string[], raw: string, declared: Set<string>,
  fallbackValue: string, multi: boolean): ChoiceDraftPatch {
  const patch = new ChoiceDraftPatch();
  const trimmed = raw.trim();
  if (multi) {
    const base: string[] = [];
    for (let i = 0; i < current.length; i += 1) {
      if (declared.has(current[i])) {
        base.push(current[i]);
      }
    }
    if (trimmed === '') {
      patch.draft = raw;
      patch.nextList = base;
      return patch;
    }
    if (declared.has(trimmed)) {
      patch.draft = raw;
      if (base.indexOf(trimmed) < 0) {
        base.push(trimmed);
      }
      patch.nextList = base;
      return patch;
    }
    base.push(trimmed);
    patch.draft = raw;
    patch.nextList = base;
    return patch;
  }
  patch.draft = raw;
  patch.nextValue = trimmed === '' ? fallbackValue : trimmed;
  return patch;
}

/**
 * RN `initialChoiceCustomDraft`：初值里不在声明值中的那个字符串（multi 取第一个），
 * 作为自定义草稿的起点；没有则空串。
 */
export function initialChoiceCustomDraft(current: string[], declared: Set<string>,
  multi: boolean): string {
  if (multi) {
    for (let i = 0; i < current.length; i += 1) {
      if (!declared.has(current[i])) {
        return current[i];
      }
    }
    return '';
  }
  if (current.length > 0 && !declared.has(current[0])) {
    return current[0];
  }
  return '';
}
