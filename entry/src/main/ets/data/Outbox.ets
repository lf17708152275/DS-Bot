// 发件箱：手机发出、会话还没回显的消息。1:1 移植 RN v0.4.12 的
//   `mobile/src/screens/chat/rows.ts`        —— keysOf / outboxWindow / userRows /
//                                             sendBaseline / reconcileOutbox /
//                                             sameMessage / createOutboxHistory；
//   `mobile/src/team/chat-cache.ts:12-19`    —— roomHeadPart；
//   `mobile/src/screens/Chat.tsx:133-144`    —— 模块级 outbox Map + 订阅
//                                             （离开会话页发送仍在继续、行仍可见）。
//
// ArkTS 适配（对照原版逐条）：
//   `cursor: unknown`（string 或 `{part, beforeSeq?}` 对象）→ `Object | undefined`；
//   host 的 `null` 游标在 Parse 里已折叠成 undefined（RN `roomHeadPart(null) → 0`
//   的差异见 04 台账）。
//   `Head = string | number | null | undefined` → `string | number | undefined`。
//   `entry.attempt?: sendBaseline(...)` 的裸对象 → `SendBaseline` 类。
//   `local: 'sending' | 'failed'` → `ChatItem.local: boolean` + `failed: boolean`
//   （sending = local && !failed）。
//   `cleanupSettled`（附件清理钩子，RN `Chat.tsx:146-154`）在 outbox 模块级实现：
//   回显退休的行由调用方在 setOutbox 后触发 `att.item.cleanup()`（T032 接线）。
//   `steps: true` 的读参未启用（steps 行渲染属 T023），keysOf 仍保留 steps 分支。

import { ChatItem, ChatPage } from './Models';
import { DraftAttachment } from '../common/FilePick';

// ------------------------------------------------------------ chat-cache.ts

/**
 * 群游标 → 群首页序号。`beforeSeq` 游标仍停留在 head part 内；
 * 裸 part 游标指向 part+1（`chat-cache.ts:12-19`）。
 * 我们的 cursor 里 null 已折叠成 undefined：RN `roomHeadPart(null) → 0`
 * 这里返回 undefined（04 台账登记的差异）。
 */
export function roomHeadPart(cursor: Object | undefined): number | undefined {
  if (cursor === undefined || Array.isArray(cursor) || typeof cursor !== 'object') {
    return undefined;
  }
  const record = cursor as Record<string, Object>;
  const part = record['part'];
  if (typeof part !== 'number' || !Number.isInteger(part)) {
    return undefined;
  }
  const beforeSeq = record['beforeSeq'];
  return typeof beforeSeq === 'number' && Number.isInteger(beforeSeq)
    ? part : (part as number) + 1;
}

// ------------------------------------------------------------ 行键（rows.ts:8-20）

/**
 * 行键：老页从上面加载、新行从下面到达时保持不变，列表移动行而不是重建行。
 * 一行由它的序号或时间命名；同名的按出现顺序编号（`#count` 去重）。
 */
export function keysOf(items: ChatItem[]): string[] {
  const seen = new Map<string, number>();
  const keys: string[] = [];
  for (let i = 0; i < items.length; i += 1) {
    const item = items[i];
    let base: string;
    if (item.localId !== undefined) {
      base = `local-${item.localId}`;
    } else if (item.kind === 'view' && (item.id !== undefined || item.callId !== undefined)) {
      base = `view-${item.id !== undefined ? item.id : item.callId}`;
    } else {
      const tail = item.kind === 'steps' ? `t${item.turn !== undefined ? item.turn : ''}` : '';
      const stamp = item.seq !== undefined ? `${item.seq}`
        : item.time !== undefined ? `${item.time}` : tail;
      base = `${item.kind}-${stamp}`;
    }
    const count = seen.get(base) !== undefined ? seen.get(base) as number : 0;
    seen.set(base, count + 1);
    keys.push(count === 0 ? base : `${base}#${count}`);
  }
  return keys;
}

// ------------------------------------------------------------ 行身份 / 去重（D-112）

/**
 * 服务端行身份：**同一行**在不同页里出现时身份相同，用于折叠「older 与最新页重叠」
 * 或「同一行被追加两次」造成的重复气泡。
 *
 * 优先用有身份意义的字段（本机 id → view id/callId → seq），只有都没有时才退回
 * 「kind + 时间 + 正文」：这样同一条消息真的发了两遍（服务端两条独立记录、seq 不同）
 * 仍然各渲染一次，不会被误折叠。
 */
export function chatRowIdentity(item: ChatItem): string {
  if (item.localId !== undefined && item.localId.length > 0) {
    return `local-${item.localId}`;
  }
  if (item.kind === 'view' && item.id !== undefined && item.id.length > 0) {
    return `view-${item.id}`;
  }
  if (item.kind === 'view' && item.callId !== undefined && item.callId.length > 0) {
    return `view-${item.callId}`;
  }
  if (item.id !== undefined && item.id.length > 0) {
    return `id-${item.kind}-${item.id}`;
  }
  if (item.seq !== undefined) {
    return `seq-${item.kind}-${item.seq}`;
  }
  if (item.kind === 'steps' && item.turn !== undefined) {
    return `steps-t${item.turn}`;
  }
  const time = item.time !== undefined ? `${item.time}` : '';
  const event = item.event !== undefined ? item.event : '';
  const text = item.text !== undefined ? item.text : event;
  return `body-${item.kind}-${time}-${text}`;
}

/** 按行身份去重，保留首次出现（`older` 在前，故保留更早的那份）。 */
export function dedupeChatItems(items: ChatItem[]): ChatItem[] {
  const seen = new Set<string>();
  const out: ChatItem[] = [];
  for (let i = 0; i < items.length; i += 1) {
    const identity = chatRowIdentity(items[i]);
    if (seen.has(identity)) {
      continue;
    }
    seen.add(identity);
    out.push(items[i]);
  }
  return out;
}

// ------------------------------------------------------------ 发送窗口

/** rows.ts:23 的 `OutboxWindow`。 */
export class OutboxWindow {
  /** Bot/Agent：sessionId；群：roomHeadPart（数字）。 */
  head: string | number | undefined = undefined;
  read: number = 0;
  part: number | undefined = undefined;
  beforeSeq: number | undefined = undefined;
  singleSession: boolean = false;
}

export function outboxWindow(head: string | number | undefined, read: number,
  cursor: Object | undefined, singleSession: boolean = false): OutboxWindow {
  const window = new OutboxWindow();
  window.head = head;
  window.read = read;
  window.part = roomHeadPart(cursor);
  window.singleSession = singleSession;
  if (cursor !== undefined && !Array.isArray(cursor) && typeof cursor === 'object') {
    const beforeSeq = (cursor as Record<string, Object>)['beforeSeq'];
    if (typeof beforeSeq === 'number') {
      window.beforeSeq = beforeSeq;
    }
  }
  return window;
}

/** RN `Chat.tsx:93-99`：一页的发送窗口。 */
export function historyHead(kind: string, page: ChatPage): string | number | undefined {
  if (kind === 'room') {
    return roomHeadPart(page.cursor);
  }
  return page.sessionId;
}

export function pageWindowOf(kind: string, page: ChatPage): OutboxWindow {
  return outboxWindow(historyHead(kind, page), page.read, page.cursor, kind === 'agent');
}

/** 一次发送尝试的基线：当时的页与已知行（`rows.ts:57-65`）。 */
export class SendBaseline {
  head: string | number | undefined = undefined;
  part: number | undefined = undefined;
  read: number = 0;
  lastSeq: number = -1;
  known: Set<string> = new Set<string>();
}

export class UserRow {
  item: ChatItem = new ChatItem();
  key: string = '';
}

/**
 * 回声的键身份带上拥有它的 part（与列表行键不同；`rows.ts:32-49`）。
 * 群账本行自带 session、序号放在 id 里；`via`（IM 中转）行不参与对账。
 */
function userRows(items: ChatItem[], window: OutboxWindow): UserRow[] {
  const rows: UserRow[] = [];
  const counts = new Map<string, number>();
  // 没有 part 身份的空游标：两个不同的会话都可能只回一页。正的 part 下标也标识
  // 「回包带最新 sessionId」的归档页。独立 Agent 永远用它的 sessionId。
  const part = window.singleSession || window.part === undefined ? window.head : window.part;
  for (let i = 0; i < items.length; i += 1) {
    const item = items[i];
    if (item.kind !== 'user' || (item.via !== undefined && item.via.length > 0)) {
      continue;
    }
    const source = typeof window.head === 'number'
      ? (item.sessionId !== undefined ? item.sessionId : part)
      : part;
    const stamp = item.seq !== undefined ? item.seq
      : item.id !== undefined ? item.id
        : item.time;
    const base = JSON.stringify([source, stamp]);
    const count = counts.get(base) !== undefined ? counts.get(base) as number : 0;
    counts.set(base, count + 1);
    const row = new UserRow();
    row.item = item;
    row.key = count === 0 ? base : `${base}#${count}`;
    rows.push(row);
  }
  return rows;
}

/** 只有群 user 行用账本序号当显示 id（`rows.ts:51-55`）。 */
function journalSeq(item: ChatItem, head: string | number | undefined): number {
  if (item.seq !== undefined) {
    return item.seq;
  }
  return typeof head === 'number' && item.kind === 'user' ? Number(item.id) : NaN;
}

export function sendBaseline(items: ChatItem[], window: OutboxWindow): SendBaseline {
  let lastSeq = window.beforeSeq !== undefined ? window.beforeSeq : -1;
  for (let i = 0; i < items.length; i += 1) {
    const seq = journalSeq(items[i], window.head);
    if (Number.isSafeInteger(seq)) {
      lastSeq = Math.max(lastSeq, seq);
    }
  }
  const baseline = new SendBaseline();
  baseline.head = window.head;
  baseline.part = window.part;
  baseline.read = window.read;
  baseline.lastSeq = lastSeq;
  const rows = userRows(items, window);
  for (let i = 0; i < rows.length; i += 1) {
    baseline.known.add(rows[i].key);
  }
  return baseline;
}

// ------------------------------------------------------------ 发送中（Outgoing）

/** RN `Outgoing`（`rows.ts:67-74`）。 */
export class Outgoing {
  item: ChatItem = new ChatItem();
  /** 预暂存草稿（RN `DraftAttachment[]`）：Composer 移交的条目带 stagedId/promise 句柄。 */
  attachments: DraftAttachment[] = [];
  sessionId: string = '';
  /** Agent 会话的落点；`''` = 非 Agent 发送。 */
  agentId: string = '';
  attempt: SendBaseline | undefined = undefined;
  confirmedAfter: number | undefined = undefined;
}

/**
 * 退休的发送行清理附件草稿（RN `Chat.tsx:146-154` 的 `cleanupSettled`）：
 * 回显吃掉的行（不在 next 里）把 `att.item.cleanup()` 跑一遍 —— 图片预暂存的
 * 沙箱 JPEG、预览临时文件随行退休释放。调用点：refresh 漏页扫描与 visiblePending
 * 对账两处 `setOutbox`（T032 接线）。
 */
export function cleanupSettled(prev: Outgoing[], next: Outgoing[]): void {
  if (next === prev) {
    return;
  }
  const kept = new Set<string>();
  for (let i = 0; i < next.length; i += 1) {
    if (next[i].item.localId !== undefined) {
      kept.add(next[i].item.localId as string);
    }
  }
  for (let i = 0; i < prev.length; i += 1) {
    const localId = prev[i].item.localId;
    if (localId !== undefined && !kept.has(localId)) {
      const attachments = prev[i].attachments;
      for (let j = 0; j < attachments.length; j += 1) {
        const cleanup = attachments[j].item.cleanup;
        if (cleanup !== undefined) {
          cleanup();
        }
      }
    }
  }
}

/**
 * 历史里省掉了 send 的 requestId。丢失确认后，另一台设备发出的一条同样的
 * 未标记消息也可能长得像手机的回声（`rows.ts:78-85`）。
 * ArkTS 适配：RN 的 `imageRefs/localImages` 数量比较 → 我们的 `photos` 数量
 * （乐观行本地图与回显附件 id 都解析进 `photos`）。
 */
function sameMessage(item: ChatItem, sent: ChatItem): boolean {
  const files = item.files !== undefined ? item.files : [];
  const sentFiles = sent.files !== undefined ? sent.files : [];
  if ((item.text !== undefined ? item.text : '').trim() !== (sent.text !== undefined ? sent.text : '').trim()) {
    return false;
  }
  const itemPhotos = item.photos !== undefined ? item.photos.length : 0;
  const sentPhotos = sent.photos !== undefined ? sent.photos.length : 0;
  if (itemPhotos !== sentPhotos) {
    return false;
  }
  if (files.length !== sentFiles.length) {
    return false;
  }
  for (let i = 0; i < files.length; i += 1) {
    const name = sentFiles[i] !== undefined ? sentFiles[i].name : undefined;
    if (files[i].name !== name) {
      return false;
    }
  }
  return true;
}

function cloneWithKnown(entry: Outgoing, consumed: string[]): Outgoing {
  const next = new Outgoing();
  next.item = entry.item;
  next.attachments = entry.attachments;
  next.sessionId = entry.sessionId;
  next.agentId = entry.agentId;
  next.confirmedAfter = entry.confirmedAfter;
  const merged = new SendBaseline();
  const from = entry.attempt as SendBaseline;
  merged.head = from.head;
  merged.part = from.part;
  merged.read = from.read;
  merged.lastSeq = from.lastSeq;
  merged.known = new Set<string>(from.known);
  for (let i = 0; i < consumed.length; i += 1) {
    merged.known.add(consumed[i]);
  }
  next.attempt = merged;
  return next;
}

/**
 * 回声对账：页里的 user 行按序吃掉 pending 里同文本的发送（`rows.ts:87-126`）。
 * 慢读可以带回更晚的 part：host 标出 part 时用账本序，标不出时用读序。
 * `archived = true` 是 createOutboxHistory 扫出来的归档页路径。
 */
export function reconcileOutbox(pending: Outgoing[], items: ChatItem[], window: OutboxWindow,
  archived: boolean = false): Outgoing[] {
  const rows = userRows(items, window);
  const remaining = new Set<Outgoing>(pending);
  const consumed: string[] = [];
  const candidates: Outgoing[] = [];
  remaining.forEach((entry: Outgoing) => {
    candidates.push(entry);
  });
  for (let r = 0; r < rows.length; r += 1) {
    const item = rows[r].item;
    const key = rows[r].key;
    const seq = journalSeq(item, window.head);
    let match: Outgoing | undefined = undefined;
    for (let c = 0; c < candidates.length; c += 1) {
      const entry = candidates[c];
      if (!remaining.has(entry)) {
        continue;
      }
      const from = entry.attempt;
      if (from === undefined || from.known.has(key) || !sameMessage(item, entry.item)) {
        continue;
      }
      if (archived) {
        if (entry.confirmedAfter === undefined || window.read <= entry.confirmedAfter
          || from.part === undefined || window.part === undefined || (window.part as number) < (from.part as number)) {
          continue;
        }
        // 只有账本序能给归档行在发送 part 内排序。
        if (window.part === from.part && (window.head !== from.head
          || !Number.isSafeInteger(seq) || seq <= from.lastSeq)) {
          continue;
        }
      }
      // 慢读可能带回更晚的 part：host 标识 part 时按 part 序，否则按读序。
      if (!window.singleSession && window.part !== undefined && from.part !== undefined
        && window.part !== from.part) {
        if ((window.part as number) < (from.part as number)) {
          continue;
        }
      } else {
        const samePart = archived ? window.part === from.part : window.head === from.head;
        const comparable = samePart && Number.isSafeInteger(seq);
        if (comparable ? seq <= from.lastSeq : window.read <= from.read) {
          continue;
        }
      }
      if (match === undefined) {
        match = entry;
      }
      // 优先正在发送的：失败的若只是丢了确认也仍可能回显。
      if (entry.item.failed !== true) {
        match = entry;
        break;
      }
    }
    if (match !== undefined) {
      remaining.delete(match);
      consumed.push(key);
    }
  }
  if (consumed.length === 0) {
    return pending;
  }
  // 一次陈旧读里没对上的行仍可能在新鲜读里确认一条发送。
  const out: Outgoing[] = [];
  remaining.forEach((entry: Outgoing) => {
    out.push(entry.attempt === undefined ? entry : cloneWithKnown(entry, consumed));
  });
  return out;
}

// ------------------------------------------------------------ 漏页扫描（rows.ts:128-184）

/** 裸 part 游标指向它的末端；host 按降序回更早的页。 */
export class HistoryCursor {
  part: number = 0;
  beforeSeq: number | undefined = undefined;
}

function historyCursor(cursor: Object | undefined): HistoryCursor | undefined {
  if (cursor === undefined || Array.isArray(cursor) || typeof cursor !== 'object') {
    return undefined;
  }
  const record = cursor as Record<string, Object>;
  const part = record['part'];
  if (typeof part !== 'number' || !Number.isSafeInteger(part) || (part as number) < 0) {
    return undefined;
  }
  const beforeSeq = record['beforeSeq'];
  if (beforeSeq === undefined || beforeSeq === null) {
    const cursorOut = new HistoryCursor();
    cursorOut.part = part as number;
    return cursorOut;
  }
  if (typeof beforeSeq === 'number' && Number.isSafeInteger(beforeSeq) && (beforeSeq as number) >= 0) {
    const cursorOut = new HistoryCursor();
    cursorOut.part = part as number;
    cursorOut.beforeSeq = beforeSeq;
    return cursorOut;
  }
  return undefined;
}

function later(a: HistoryCursor, b: HistoryCursor): boolean {
  return a.part === b.part
    ? (a.beforeSeq !== undefined ? a.beforeSeq : Infinity) > (b.beforeSeq !== undefined ? b.beforeSeq : Infinity)
    : a.part > b.part;
}

/** `load(probe)` 的回页（或 undefined = 读失败）。 */
export class HistoryPage {
  items: ChatItem[] = [];
  cursor: Object | undefined = undefined;
}

/** `checkOutboxHistory` 的命中：一页归档行 + 它的窗口。 */
export class MissedPage {
  items: ChatItem[] = [];
  window: OutboxWindow = new OutboxWindow();
}

class ScanState {
  next: HistoryCursor = new HistoryCursor();
  floor: HistoryCursor = new HistoryCursor();
}

/**
 * 一次确认可能只意味着「已排队」。最新页没看到回声时，每次 refresh 最多检查
 * 一页更早的，直到到达发送基线；绝不只凭一段空档就退休（`rows.ts:144-184`）。
 */
export class OutboxHistory {
  private batch: string | undefined = undefined;
  private top: HistoryCursor | undefined = undefined;
  private scan: ScanState | undefined = undefined;

  async check(pending: Outgoing[], window: OutboxWindow, cursor: Object | undefined,
    load: (cursor: HistoryCursor) => Promise<HistoryPage | undefined>): Promise<MissedPage | undefined> {
    const tip = historyCursor(cursor);
    if (tip === undefined) {
      return undefined;
    }
    let start = tip;
    const ids: string[] = [];
    for (let i = 0; i < pending.length; i += 1) {
      const entry = pending[i];
      const from = entry.attempt;
      if (from === undefined || from.part === undefined || entry.confirmedAfter === undefined
        || window.read <= entry.confirmedAfter) {
        continue;
      }
      if (window.singleSession && window.head !== from.head) {
        continue;
      }
      const baseline = new HistoryCursor();
      baseline.part = from.part as number;
      baseline.beforeSeq = from.lastSeq + 1;
      if (later(start, baseline)) {
        start = baseline;
      }
      if (entry.item.localId !== undefined) {
        ids.push(entry.item.localId);
      }
    }
    if (ids.length === 0) {
      return undefined;
    }
    const key = JSON.stringify(ids);
    if (key !== this.batch) {
      this.batch = key;
      this.top = undefined;
      this.scan = undefined;
    }
    if (this.scan === undefined) {
      const floor = this.top !== undefined ? this.top : start;
      if (!later(tip, floor)) {
        return undefined;
      }
      const scan = new ScanState();
      scan.next = tip;
      scan.floor = floor;
      this.scan = scan;
      this.top = tip;
    }
    const probe = this.scan.next;
    const page = await load(probe);
    if (page === undefined) {
      return undefined;
    }
    const previous = historyCursor(page.cursor);
    if (previous !== undefined && later(probe, previous) && later(previous, this.scan.floor)) {
      this.scan.next = previous;
    } else {
      this.scan = undefined;
    }
    let from: SendBaseline | undefined = undefined;
    for (let i = 0; i < pending.length; i += 1) {
      const attempt = pending[i].attempt;
      if (attempt !== undefined && attempt.part === probe.part) {
        from = attempt;
        break;
      }
    }
    const head = typeof window.head === 'number' ? probe.part
      : (probe.part === window.part ? window.head : from !== undefined ? from.head : undefined);
    const missed = new MissedPage();
    missed.items = page.items;
    missed.window = outboxWindow(head, window.read, page.cursor, window.singleSession);
    missed.window.part = probe.part;
    // RN 是 `{ ...window, head, part: probe.part }`：beforeSeq 沿用当前窗口的，
    // 不读回页游标（reconcile 的归档路径不读 beforeSeq，此处是语义对齐）。
    missed.window.beforeSeq = window.beforeSeq;
    return missed;
  }
}

// ------------------------------------------------------------ 模块级发件箱（Chat.tsx:133-144）

// 手机发出、会话还没回显的消息，按会话分桶。放在页面外，切会话时发送继续、行还在。
const outbox = new Map<string, Outgoing[]>();
const outboxListeners = new Set<() => void>();
const EMPTY: Outgoing[] = [];

export function outboxOf(key: string): Outgoing[] {
  const list = outbox.get(key);
  return list !== undefined ? list : EMPTY;
}

export function setOutbox(key: string, update: (list: Outgoing[]) => Outgoing[]): void {
  const prev = outboxOf(key);
  const next = update(prev);
  if (next === prev) {
    return;
  }
  if (next.length === 0) {
    outbox.delete(key);
  } else {
    outbox.set(key, next);
  }
  outboxListeners.forEach((listener: () => void) => {
    listener();
  });
}

export function subscribeOutbox(listener: () => void): () => void {
  outboxListeners.add(listener);
  return () => {
    outboxListeners.delete(listener);
  };
}

/** RN `Chat.tsx:693`：本机发送行的幂等 id。 */
export function nextLocalId(): string {
  return `${Date.now()}-${Math.random().toString(36).slice(2)}`;
}
