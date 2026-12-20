// 聊天窗口 LRU 缓存（B-05）—— 与上游 `mobile/src/team/chat-cache.ts` 同语义。
//
// 上游 `createChatCache(limit = 16)`：每个会话的「最新页 + older + cursor」在切走时缓存，
// 切回来直接恢复首帧，后台再补一读。本文件把同一语义落成 ArkTS 类，供 `pages/ChatPage`
// 替换旧的 8 会话 NRU 缓存（`ChatWindowCache`）。
//
// 关键语义：
// - 容量上限**默认 16**（旧实现是 8）；
// - **被访问即提升**：`get()` 命中就把该键移到队尾（最近使用）；`keep()` 写入同样落队尾。
//   注：上游 `get` 只读不提升（写入才提升）。这里按本批要求（及旧 ChatPage 行为）做真 LRU，
//   可观察差异仅限「只读不写的切换」也刷新新鲜度 —— 记录在台账 D-106。
// - **超限淘汰最久未用**：`keep()` 后若超出上限，删除队首（最久未被 get/keep 触碰的那个）；
// - `keep(chatKey, ownerKey, entry)`：`chatKey` 为空或 `ownerKey !== chatKey` 时不写（返回 false），
//   防止原地换路由参数时把上一个会话的窗口写进下一个会话的缓存（与上游守卫一致）。
//
// 同时移植上游同文件的纯函数 `roomHeadPart` / `canCarryBackfilledRoomHistory`（对拍覆盖），
// 供回补链路判断「归档的早期分块能否随最新分块一起展示」。

// ---------------------------------------------------------------- LRU 缓存

/** 泛型 LRU：上层用 `ChatCache<ChatWindow>` 之类，键是 `chatKey()`。 */
export class ChatCache<E> {
  private map: Map<string, E> = new Map<string, E>();
  private limit: number;
  /** 读取次数（诊断用）。 */
  private hits: number = 0;
  private misses: number = 0;

  constructor(limit: number = 16) {
    this.limit = limit > 0 ? limit : 16;
  }

  /** 命中则提升为最近使用并返回；未命中返回 undefined。 */
  get(key: string): E | undefined {
    const value = this.map.get(key);
    if (value === undefined) {
      this.misses += 1;
      return undefined;
    }
    this.hits += 1;
    // 提升：删掉再插回队尾（最近使用）。
    this.map.delete(key);
    this.map.set(key, value);
    return value;
  }

  has(key: string): boolean {
    return this.map.has(key);
  }

  /**
   * 写入窗口并提升为最近使用。守卫：`chatKey` 为空或 `ownerKey !== chatKey` 时不写。
   * 写入后若超出上限，淘汰队首（最久未用）。
   */
  keep(chatKey: string, ownerKey: string, entry: E): boolean {
    if (chatKey.length === 0 || ownerKey !== chatKey) {
      return false;
    }
    this.map.delete(chatKey);
    this.map.set(chatKey, entry);
    while (this.map.size > this.limit) {
      const oldest = this.map.keys().next();
      if (oldest.done === true) {
        break;
      }
      this.map.delete(oldest.value);
    }
    return true;
  }

  size(): number {
    return this.map.size;
  }

  limitOf(): number {
    return this.limit;
  }

  /** 当前键，按「最久未用 → 最近使用」顺序（对拍/诊断用）。 */
  keys(): string[] {
    const out: string[] = [];
    this.map.forEach((_value: E, key: string) => {
      out.push(key);
    });
    return out;
  }

  clear(): void {
    this.map.clear();
  }
}

// ---------------------------------------------------------------- 回补分块判定

/** `roomHeadPart` 的入参：`null`（到顶）/ 裸 part / {part, beforeSeq?}。 */
export type HistoryCursor = Object | null | undefined;

/**
 * 上游 `roomHeadPart`：把 cursor 折成「当前可见的头部 part 号」。
 * - `null`（已到顶）→ 0；
 * - 无 `part` / 非整数 → undefined；
 * - 带整数 `beforeSeq`（在头分块内部继续往前）→ `part`；
 * - 否则（裸 part）→ `part + 1`（开始上一分块）。
 */
export function roomHeadPart(cursor: HistoryCursor): number | undefined {
  if (cursor === null) {
    return 0;
  }
  if (cursor === undefined || typeof cursor !== 'object') {
    return undefined;
  }
  const record = cursor as Record<string, Object>;
  const part = record['part'];
  if (typeof part !== 'number' || !Number.isInteger(part as number)) {
    return undefined;
  }
  const head = part as number;
  const beforeSeq = record['beforeSeq'];
  if (typeof beforeSeq === 'number' && Number.isInteger(beforeSeq as number)) {
    return head;
  }
  return head + 1;
}

/** 回补页的分块提示（上游 `RoomBackfillPage.tip`）。 */
export class RoomBackfillTip {
  part?: number;
  sessionId?: string;
}

/** 回补页（上游 `RoomBackfillPage`）。 */
export class RoomBackfillPage<E> {
  items: E[] = [];
  cursor: HistoryCursor = undefined;
  tip?: RoomBackfillTip;
}

/**
 * 上游 `canCarryBackfilledRoomHistory`：当 `room-chat` 从空的「最新分块」退回展示一个
 * **归档的早期分块**（`roomHeadPart(cursor) < tip.part`），这早期分块是不可变的；当第一批
 * 消息进入**同一个最新分块**（裸上一分块 cursor、无 `beforeSeq`）时，把已展示的归档条目
 * 带进 `older`，避免它们被「加载更早」折叠掉。
 */
export function canCarryBackfilledRoomHistory<E>(prev: RoomBackfillPage<E> | null | undefined,
  next: RoomBackfillPage<E>): boolean {
  if (prev === null || prev === undefined || prev.items.length === 0 || next.items.length === 0) {
    return false;
  }
  const nextCursor = next.cursor;
  if (nextCursor === undefined || nextCursor === null || typeof nextCursor !== 'object') {
    return false;
  }
  const cursor = nextCursor as Record<string, Object>;
  const part = cursor['part'];
  if (typeof part !== 'number' || !Number.isInteger(part as number)) {
    return false;
  }
  if (cursor['beforeSeq'] !== undefined) {
    return false;
  }
  const nextHead = (part as number) + 1;
  const prevTip = prev.tip;
  const nextTip = next.tip;
  if (prevTip === undefined || nextTip === undefined) {
    return false;
  }
  if (prevTip.part !== nextHead || nextTip.part !== nextHead) {
    return false;
  }
  const prevSid = prevTip.sessionId;
  if (prevSid === undefined || prevSid.length === 0 || prevSid !== nextTip.sessionId) {
    return false;
  }
  const prevHead = roomHeadPart(prev.cursor);
  return prevHead !== undefined && prevHead <= (part as number);
}
