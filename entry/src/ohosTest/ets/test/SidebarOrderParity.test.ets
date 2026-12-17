// US6（侧栏拖拽排序）对拍单测（D-070 机制，T046）。
//
// 对拍对象：RN v0.4.12 `ds-bot/src/shared/conversation-order.js`
// （feat/sidebar-drag-reorder，#2910），鸿蒙侧 1:1 移植在
// `data/SidebarOrder.ets`。
//
// 期望值来源（不是手写猜测，是 RN 仓对同一实现的真实断言）：
// - `mobile/src/team/conversation-order.test.ts`（RN 移动端自己的测试）：
//   10 条目 × 2 分区的完整排序向量；
// - `ds-bot/test/sections.test.js:363`（桌面端测试）：无分区的 pinOrder
//   排序向量 + `reorderIdList` 的 7 组同表/跨表移动断言。
//
// 形状差异（两侧实现语言不同，语义等价）：
// - RN `reorderIdList` 的 `null` → 鸿蒙 `undefined`（本工程「没值」哨兵约定）；
// - RN 测试用 `{ kind, item }` 对象字面量 → 这里用实现同款 `OrderEntry` 结构
//   （`kind` 字段排序器不读，只为与 RN 向量可对照保留）。

import { describe, it, expect } from '@ohos/hypium';
import {
  activityTime, comparePinOrder, orderConversations, reorderIdList,
  OrderEntry, OrderItem
} from '../../../main/ets/data/SidebarOrder';

/** RN 测试向量的一行：`{ kind, item: {...} }`。 */
class VecItem implements OrderItem {
  pinned: boolean = false;
  pinOrder?: number;
  sectionId?: string;
  createdAt?: number;
  lastAt?: number;
}

class VecEntry implements OrderEntry {
  id: string = '';
  kind: string = 'bot';
  item: VecItem = new VecItem();
}

function vec(id: string, kind: string, item: VecItem): VecEntry {
  const entry = new VecEntry();
  entry.id = id;
  entry.kind = kind;
  entry.item = item;
  return entry;
}

function itemOf(pinned: boolean, lastAt?: number, pinOrder?: number,
  sectionId?: string, createdAt?: number): VecItem {
  const item = new VecItem();
  item.pinned = pinned;
  if (lastAt !== undefined) {
    item.lastAt = lastAt;
  }
  if (pinOrder !== undefined) {
    item.pinOrder = pinOrder;
  }
  if (sectionId !== undefined) {
    item.sectionId = sectionId;
  }
  if (createdAt !== undefined) {
    item.createdAt = createdAt;
  }
  return item;
}

function idsOf(list: OrderEntry[]): string[] {
  const out: string[] = [];
  for (let i = 0; i < list.length; i += 1) {
    const entry = list[i] as VecEntry;
    out.push(entry.id);
  }
  return out;
}

function join(list: string[]): string {
  return list.join(',');
}

export default function sidebarOrderParityTest() {
  describe('SidebarOrderParity', () => {
    // RN mobile/src/team/conversation-order.test.ts 的原向量（含 NaN / 0 / undefined 边界）。
    it('orderConversations_mobile_drawer_vector', 0, () => {
      const entries: VecEntry[] = [
        vec('empty', 'bot', itemOf(false, 0, undefined, undefined, 300)),
        vec('untimed', 'room', itemOf(false, Number.NaN)),
        vec('active', 'room', itemOf(false, 600, undefined, undefined, 100)),
        vec('sec2-p0', 'bot', itemOf(true, 999, 0, 'sec-2')),
        vec('sec1-p1', 'bot', itemOf(true, 900, 1, 'sec-1')),
        vec('sec1-p0', 'bot', itemOf(true, 10, 0, 'sec-1')),
        vec('pinned-old', 'bot', itemOf(true, undefined, undefined, undefined, 10)),
        vec('pinned-second', 'bot', itemOf(true, 900, 1)),
        vec('pinned-first', 'room', itemOf(true, 50, 0)),
        vec('tied', 'bot', itemOf(false, 300))
      ];
      const ordered = orderConversations(entries, ['sec-1', 'sec-2']);
      expect(join(idsOf(ordered))).assertEqual(
        'pinned-first,pinned-second,pinned-old,sec1-p0,sec1-p1,sec2-p0,active,empty,tied,untimed');
    });

    // RN ds-bot/test/sections.test.js:363 的无分区向量。
    it('orderConversations_pin_order_without_sections', 0, () => {
      const entries: VecEntry[] = [
        vec('u1', 'bot', itemOf(false, 500)),
        vec('p-unranked-old', 'bot', itemOf(true, 100)),
        vec('p-unranked-new', 'bot', itemOf(true, 400)),
        vec('p-1', 'room', itemOf(true, 900, 1)),
        vec('p-0', 'bot', itemOf(true, 50, 0)),
        vec('u2', 'room', itemOf(false, 700))
      ];
      const ordered = orderConversations(entries, undefined);
      expect(join(idsOf(ordered))).assertEqual('p-0,p-1,p-unranked-new,p-unranked-old,u2,u1');
    });

    // sections.test.js:363 的 reorderIdList 全套断言（null → undefined）。
    it('reorderIdList_same_and_cross_list_moves', 0, () => {
      expect(join(reorderIdList(['a', 'b', 'c'], 'c', 'a', 'before') ?? ['<undefined>'])).assertEqual('c,a,b');
      expect(join(reorderIdList(['a', 'b', 'c'], 'a', 'b', 'after') ?? ['<undefined>'])).assertEqual('b,a,c');
      expect(reorderIdList(['a', 'b', 'c'], 'a', 'b', 'before')).assertUndefined();
      expect(reorderIdList(['a', 'b', 'c'], 'b', 'a', 'after')).assertUndefined();
      expect(reorderIdList(['a', 'b', 'c'], 'a', 'a', 'before')).assertUndefined();
      expect(join(reorderIdList(['x', 'y'], 'a', 'y', 'before') ?? ['<undefined>'])).assertEqual('x,a,y');
      expect(join(reorderIdList(['x', 'y'], 'a', 'y', 'after') ?? ['<undefined>'])).assertEqual('x,y,a');
    });

    // comparePinOrder / activityTime 的边界（RN 实现语义的直测）。
    it('comparePinOrder_and_activityTime_edges', 0, () => {
      expect(comparePinOrder(0, 1)).assertEqual(-1);
      expect(comparePinOrder(2, 1)).assertEqual(1);
      expect(comparePinOrder(1, 1)).assertEqual(0);
      expect(comparePinOrder(undefined, 0)).assertEqual(1);
      expect(comparePinOrder(0, undefined)).assertEqual(-1);
      expect(comparePinOrder(undefined, undefined)).assertEqual(0);
      expect(activityTime(500)).assertEqual(500);
      expect(activityTime(0)).assertEqual(0);
      expect(activityTime(-3)).assertEqual(0);
      expect(activityTime(Number.NaN)).assertEqual(0);
      expect(activityTime(undefined)).assertEqual(0);
    });
  });
}
