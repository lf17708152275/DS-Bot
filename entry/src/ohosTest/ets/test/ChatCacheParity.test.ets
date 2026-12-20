// B-05 对拍：`data/ChatCache.ets` 的 16 页 LRU（淘汰顺序 / 容量边界 / 命中提升 / 守卫）。
//
// 期望值由 `tools/parity/gen-chat-cache-parity.mjs` 直跑上游 v0.4.14
// `team/chat-cache.ts` 生成（`ChatCacheParityData.ets` 是唯一期望来源）。
import { describe, it, expect } from '@ohos/hypium';
import {
  ChatCache, RoomBackfillPage, RoomBackfillTip, roomHeadPart, canCarryBackfilledRoomHistory, HistoryCursor
} from '../../../main/ets/data/ChatCache';
import {
  CHAT_CACHE_DEFAULT_LIMIT, CARRY_CASES, CHAT_CACHE_KEEP_CASES, ROOM_HEAD_CASES
} from './ChatCacheParityData';

function presentOf(cache: ChatCache<number>, universe: string[]): string[] {
  const out: string[] = [];
  for (let i = 0; i < universe.length; i += 1) {
    if (cache.has(universe[i])) {
      out.push(universe[i]);
    }
  }
  out.sort();
  return out;
}

/** 去掉重复键（如「重写已存在键」序列里同一键出现多次），保留顺序。 */
function uniqueOf(keys: string[]): string[] {
  const seen: Set<string> = new Set<string>();
  const out: string[] = [];
  for (let i = 0; i < keys.length; i += 1) {
    if (!seen.has(keys[i])) {
      seen.add(keys[i]);
      out.push(keys[i]);
    }
  }
  return out;
}

function cursorOf(cursorJson: string): HistoryCursor {
  if (cursorJson === 'null') {
    return null;
  }
  const raw: Object = JSON.parse(cursorJson);
  return raw;
}

function pageOf(items: number, cursorJson: string, tipPart: number, tipSid: string): RoomBackfillPage<number> {
  const page = new RoomBackfillPage<number>();
  for (let i = 0; i < items; i += 1) {
    page.items.push(i);
  }
  page.cursor = cursorOf(cursorJson);
  if (tipPart >= 0) {
    const tip = new RoomBackfillTip();
    tip.part = tipPart;
    tip.sessionId = tipSid;
    page.tip = tip;
  }
  return page;
}

export default function chatCacheParityTest(): void {
  describe('ChatCacheParity', () => {
    it('defaultLimitIsSixteen', 0, () => {
      expect(CHAT_CACHE_DEFAULT_LIMIT).assertEqual(16);
      const cache = new ChatCache<number>();
      expect(cache.limitOf()).assertEqual(16);
    });

    it('keepSequenceEvictsLeastRecentlyUsed', 0, () => {
      for (let i = 0; i < CHAT_CACHE_KEEP_CASES.length; i += 1) {
        const testCase = CHAT_CACHE_KEEP_CASES[i];
        if (testCase.keys.length === 0) {
          // ownerMismatchRejected 单独在下一个用例里验证。
          continue;
        }
        const cache = new ChatCache<number>(testCase.limit);
        const universe = uniqueOf(testCase.keys);
        const evicted: string[] = [];
        for (let s = 0; s < testCase.keys.length; s += 1) {
          const before = presentOf(cache, universe);
          cache.keep(testCase.keys[s], testCase.keys[s], s);
          const after = presentOf(cache, universe);
          for (let b = 0; b < before.length; b += 1) {
            if (after.indexOf(before[b]) < 0) {
              evicted.push(before[b]);
              break;
            }
          }
        }
        expect(cache.size()).assertEqual(testCase.expectedSize);
        expect(evicted.join(',')).assertEqual(testCase.expectedEvicted.join(','));
        expect(presentOf(cache, universe).join(',')).assertEqual(testCase.expectedPresent.join(','));
      }
    });

    it('keepRejectsEmptyOrMismatchedOwner', 0, () => {
      const cache = new ChatCache<number>(4);
      expect(cache.keep('a', 'other', 1)).assertFalse();
      expect(cache.keep('', '', 1)).assertFalse();
      expect(cache.has('a')).assertFalse();
      expect(cache.size()).assertEqual(0);
      expect(cache.keep('b', 'b', 2)).assertTrue();
      expect(cache.size()).assertEqual(1);
    });

    it('getPromotesHitToMostRecent', 0, () => {
      // 命中提升：仅存在鸿蒙侧（真 LRU），用一个命中后淘汰顺序变化的序列验证。
      const cache = new ChatCache<number>(2);
      cache.keep('a', 'a', 1);
      cache.keep('b', 'b', 2);
      expect(cache.get('a')).assertEqual(1); // 触碰 a → 最近使用
      cache.keep('c', 'c', 3); // 超限 → 淘汰最久未用的 b
      expect(cache.has('a')).assertTrue();
      expect(cache.has('b')).assertFalse();
      expect(cache.has('c')).assertTrue();
    });

    it('roomHeadPartFoldsCursor', 0, () => {
      for (let i = 0; i < ROOM_HEAD_CASES.length; i += 1) {
        const testCase = ROOM_HEAD_CASES[i];
        const cursor: HistoryCursor = testCase.cursorKind === 'null' ? null : cursorOf(testCase.cursorJson);
        const result = roomHeadPart(cursor);
        if (testCase.expected === -1) {
          expect(result === undefined).assertTrue();
        } else {
          expect(result).assertEqual(testCase.expected);
        }
      }
    });

    it('canCarryBackfilledRoomHistory', 0, () => {
      for (let i = 0; i < CARRY_CASES.length; i += 1) {
        const testCase = CARRY_CASES[i];
        const prev = pageOf(testCase.prevItems, testCase.prevCursorJson, testCase.prevTipPart, testCase.prevTipSid);
        const next = pageOf(testCase.nextItems, testCase.nextCursorJson, testCase.nextTipPart, testCase.nextTipSid);
        expect(canCarryBackfilledRoomHistory<number>(prev, next)).assertEqual(testCase.expected);
      }
    });
  });
}
