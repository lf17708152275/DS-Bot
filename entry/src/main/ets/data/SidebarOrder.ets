// 会话排序 / 置顶重排纯函数（US6）—— 1:1 移植 RN v0.4.12
// `ds-bot/src/shared/conversation-order.js`（feat/sidebar-drag-reorder，#2910）。
//
// 消费方：`view/SidebarList.ets`（抽屉排序 + 拖拽落点计算）、
// `ohosTest/ets/test/SidebarOrderParity.test.ets`（对拍单测，期望值来自 RN
// `mobile/src/team/conversation-order.test.ts` 与 `ds-bot/test/sections.test.js`
// 对同一实现的断言）。
//
// 与 RN 的形状差异（ArkTS strict 约束）：
// - `unknown` 入参收窄为 `number | undefined`（调用点只喂 `lastAt`/`createdAt`/`pinOrder`）；
// - `reorderIdList` 的 `null` 返回值摊平为 `undefined`（本工程「没值」哨兵约定）；
// - 排序对象由 `interface`（结构化）承载，`SidebarList.SidebarEntry` 用
//   `implements OrderEntry` 挂接，字段语义与 RN `entry.item.*` 一一对应。

/** RN `activityTime`：非有限正数一律视作「无活动时间」（0）。 */
export function activityTime(value: number | undefined): number {
  return typeof value === 'number' && Number.isFinite(value) && value > 0 ? value : 0;
}

/**
 * RN `comparePinOrder`：比较两个置顶项的显式 `pinOrder`。
 * 有限数字升序排前；没有显式序号的排后；都没有则交给上层比较器。
 */
export function comparePinOrder(a: number | undefined, b: number | undefined): number {
  const aHas = typeof a === 'number' && Number.isFinite(a);
  const bHas = typeof b === 'number' && Number.isFinite(b);
  if (aHas && bHas) {
    return (a as number) - (b as number);
  }
  if (aHas) {
    return -1;
  }
  if (bHas) {
    return 1;
  }
  return 0;
}

/** 排序需要的会话字段（RN `entry.item` 上读的那几个）。 */
export interface OrderItem {
  pinned: boolean;
  pinOrder?: number;
  sectionId?: string;
  createdAt?: number;
  lastAt?: number;
}

/** RN `{ kind, item }` 条目；`kind`（'bot' | 'room'）等展示字段由实现方自带。 */
export interface OrderEntry {
  item: OrderItem;
}

/**
 * RN `orderConversations`：置顶在前；置顶之间先按分区桶（未分组 < 各分区按
 * `sectionIds` 顺序）、再按 `pinOrder` 升序；其余按活动时间（`lastAt`，回退
 * `createdAt`）降序。相等时间戳保持输入顺序（稳定排序，RN 注释同款约定）。
 *
 * `sectionIds` 为 `undefined` 时（RN `options.sections` 缺省）所有条目同桶，
 * 置顶项直接按 `pinOrder` 排。
 */
export function orderConversations(entries: OrderEntry[], sectionIds: string[] | undefined): OrderEntry[] {
  const hasSections = sectionIds !== undefined && sectionIds.length > 0;
  const sectionIndex = new Map<string, number>();
  if (hasSections && sectionIds !== undefined) {
    for (let i = 0; i < sectionIds.length; i += 1) {
      sectionIndex.set(sectionIds[i], i);
    }
  }
  const bucketOf = (item: OrderItem): number => {
    if (!hasSections) {
      return 0;
    }
    const secId = item.sectionId;
    if (typeof secId === 'string') {
      const index = sectionIndex.get(secId);
      if (index !== undefined) {
        return index;
      }
    }
    return -1;
  };
  const keyed: OrderKeyed[] = [];
  for (let i = 0; i < entries.length; i += 1) {
    const entry = entries[i];
    const row = new OrderKeyed();
    row.entry = entry;
    row.at = activityTime(entry.item.lastAt) || activityTime(entry.item.createdAt);
    keyed.push(row);
  }
  keyed.sort((a: OrderKeyed, b: OrderKeyed): number => {
    const pinnedDiff = Number(b.entry.item.pinned) - Number(a.entry.item.pinned);
    if (pinnedDiff !== 0) {
      return pinnedDiff;
    }
    if (a.entry.item.pinned && b.entry.item.pinned) {
      const bucketDiff = bucketOf(a.entry.item) - bucketOf(b.entry.item);
      if (bucketDiff !== 0) {
        return bucketDiff;
      }
      const orderDiff = comparePinOrder(a.entry.item.pinOrder, b.entry.item.pinOrder);
      if (orderDiff !== 0) {
        return orderDiff;
      }
    }
    return b.at - a.at;
  });
  const out: OrderEntry[] = [];
  for (let i = 0; i < keyed.length; i += 1) {
    out.push(keyed[i].entry);
  }
  return out;
}

/** `orderConversations` 的中间行（RN 的 `{ entry, at }` map 产物）。 */
class OrderKeyed {
  entry: OrderEntry = new EmptyOrderEntry();
  at: number = 0;
}

/** `OrderEntry` 的可实例化占位（ArkTS interface 不能 `new`）。 */
class EmptyOrderEntry implements OrderEntry {
  item: OrderItem = new EmptyOrderItem();
}

class EmptyOrderItem implements OrderItem {
  pinned: boolean = false;
  pinOrder?: number;
  sectionId?: string;
  createdAt?: number;
  lastAt?: number;
}

/**
 * RN `reorderIdList`：把 `dragId` 移到 `targetId` 的 `pos`（'before' | 'after'）
 * 侧后的新 id 列表；支持同列表移动与跨列表插入（`dragId` 不在 `ids` 里）。
 * 非法或原地不动 → `undefined`（RN 的 `null`）。
 */
export function reorderIdList(ids: string[], dragId: string, targetId: string, pos: string): string[] | undefined {
  if (dragId.length === 0 || targetId.length === 0 || dragId === targetId) {
    return undefined;
  }
  if (pos !== 'before' && pos !== 'after') {
    return undefined;
  }
  if (!ids.includes(targetId)) {
    return undefined;
  }
  const without: string[] = [];
  for (let i = 0; i < ids.length; i += 1) {
    if (ids[i] !== dragId) {
      without.push(ids[i]);
    }
  }
  const insertBase = without.indexOf(targetId);
  if (insertBase < 0) {
    return undefined;
  }
  const insertAt = pos === 'after' ? insertBase + 1 : insertBase;
  const next: string[] = [];
  for (let i = 0; i < insertAt; i += 1) {
    next.push(without[i]);
  }
  next.push(dragId);
  for (let i = insertAt; i < without.length; i += 1) {
    next.push(without[i]);
  }
  if (next.length === ids.length) {
    let same = true;
    for (let i = 0; i < next.length; i += 1) {
      if (next[i] !== ids[i]) {
        same = false;
        break;
      }
    }
    if (same) {
      return undefined;
    }
  }
  return next;
}
