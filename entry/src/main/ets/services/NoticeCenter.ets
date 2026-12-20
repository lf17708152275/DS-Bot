// 通知中心：把「团队状态变化」变成「系统通知」。
//
// 语义来源：
// - `mobile/src/nav/ShellB.tsx:330-360`：前台/后台分支、`banners` 开关、当前会话抑制；
// - `mobile/src/team/notifications.ts:11-100`：`NotifyPrefs` 结构、通知分类、去重键。
//
// **传输层是可替换的**（硬要求）：`NoticeTransport` 只有 `start/stop/onNotice` 三个成员。
// 现在有两条实现，由 `RoutingTransport` 选路：
//   - `CursorTransport`：电脑端 `hello.capabilities` 带 `notices` 时走这条 —— 按
//     `{boot, since}` 拉回补、推进并持久化游标（与 RN `link.ts` 同源，D-015 的另一半）；
//   - `PollingTransport`：旧电脑端 / 回补连续失败时退回，轮询 `TeamStore` 的
//     online / inbox / 聊天尾巴自产条目。
// 以后接 Push Kit 时，只需再写一个 `implements NoticeTransport` 的实现并换掉选路条件，
// 上层的去重 / 抑制 / 权限降级逻辑一行都不用改。
//
// 与 RN 的差异（本批没有 UnifiedPush 等价物）：
// - RN 由电脑端推 `notice` 事件 + UnifiedPush 后台推送；鸿蒙这边用 `notices` 回补（主）
//   与状态轮询（兜底）；
// - RN 用 `banners` 只挡应用内横幅，系统通知另有一套 `notifyEnabled` 判定；
//   这里按本批要求：`AppState.banners === false` 时**完全静默**（不弹不发），但轮询照旧；
// - 「当前会话」精确匹配：`AppState.activeChatId`（`ChatPage` 写入，格式 `bot:<id>` / `room:<id>`）
//   与条目目标比较，只有「正在看的那条会话」才抑制，与 RN `ShellB.tsx:353` 语义一致。

import { AppState } from '../common/AppState';
import { Globals } from '../common/Globals';
import { InboxItem, NoticeEntry, NoticesPage, TeamState } from '../data/Models';
import { SecureStore } from '../data/SecureStore';
import { TeamStore } from '../data/TeamStore';
import { ApplicationStateChangeCallback, wantAgent, WantAgent } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { NoticeBuffer } from '../data/NoticeBuffer';

const DOMAIN: number = 0x4453;
const TAG: string = 'NoticeCenter';
/** 通知偏好的落盘键（与 `dsbot.prefs` 分开，避免动 data 层的 `Prefs`）。 */
const NOTICE_PREFS_KEY: string = 'dsbot.notice.prefs';
/** 轮询周期。链路本身 15s 轮询一次，这里更密一点以便及时看到 `inbox` 变化。 */
const POLL_MS: number = 5000;
/** 已读水位（`seen` / 基线 / 是否已播种）的落盘键。重启后靠它不重复弹通知。 */
const SEEN_KEY: string = 'dsbot.notice.seen';
/** `notices` 游标（按电脑分开存，`notice-cursor-store.ts` 的单机简化）。 */
const CURSOR_KEY: string = 'dsbot.notice.cursor';
/** 去重集合上限：inbox 条目本来就不多，留够余量即可。 */
const MAX_SEEN: number = 200;
/** 落盘节流：轮询 5s 一次，但不必每次都写盘。 */
const SEEN_WRITE_MS: number = 3000;
/** `notices` 连续失败多少次后判定这条链路不可用，退回状态轮询。 */
const CURSOR_FAIL_LIMIT: number = 3;
/** 选路周期：链路上下线 / 电脑端能力变化都在这个粒度内切换。 */
const ROUTE_MS: number = 3000;

export const CATEGORY_NEEDS_YOU: string = 'needs_you';
export const CATEGORY_REPLIES: string = 'replies';
export const CATEGORY_GROUPS: string = 'groups';

export const PERM_GRANTED: string = 'granted';
export const PERM_DENIED: string = 'denied';
export const PERM_UNKNOWN: string = 'unknown';

/** `notifications.ts:47-63` 的 kind 分组。 */
const NEEDS_YOU_KINDS: string[] = [
  'approval', 'question', 'view', 'secret', 'connector', 'handoff', 'learning',
  'mail', 'computer', 'goal', 'blocked', 'paused', 'alert'
];
const REPLY_KINDS: string[] = ['message', 'done'];
const GROUP_KINDS: string[] = ['group'];

// ---------------------------------------------------------------- 传输层抽象

/** 一条待投递的通知（与传输方式无关）。 */
export class NoticeItem {
  /** 去重键：`inbox:<id>` / `chat:<kind>:<id>:<lastAt>`。 */
  key: string = '';
  /** `needs_you` / `replies` / `groups`。 */
  category: string = CATEGORY_REPLIES;
  title: string = '';
  body: string = '';
  /** `bot` / `room`。 */
  targetKind: string = 'bot';
  targetId: string = '';
  at: number = 0;
}

/**
 * 通知传输层。轮询是本批唯一实现；Push Kit 以后加一个实现即可，上层不动。
 */
export interface NoticeTransport {
  start(): void;
  stop(): void;
  /** 返回取消订阅函数。 */
  onNotice(listener: (item: NoticeItem) => void): () => void;
}

/** 轮询实现：每 `intervalMs` 读一次 `TeamStore` 快照，比对出新增条目。 */
export class PollingTransport implements NoticeTransport {
  private store: TeamStore;
  private intervalMs: number;
  private timer: number = -1;
  private listeners: Array<(item: NoticeItem) => void> = [];
  /** 已见过的 inbox 条目（`inbox:<id>`）。 */
  private seenInbox: Set<string> = new Set<string>();
  /** 各 Bot / 群最后一条消息时间，用于判断「有新消息」。 */
  private botAt: Map<string, number> = new Map<string, number>();
  private roomAt: Map<string, number> = new Map<string, number>();
  /** 首轮只播种基线，不产出条目（否则一进应用就刷一串通知）。 */
  private seeded: boolean = false;
  /** 最近一次落盘时间（节流用）。 */
  private lastWrite: number = 0;
  /** 水位是否已从盘上恢复（恢复前不落盘，免得把空状态盖掉存档）。 */
  private restored: boolean = false;
  /** E-11：补拉窗口开/关通知（`NoticeCenter` 据此缓冲 live 通知）。 */
  private catchUpHook: (active: boolean) => void = (): void => undefined;

  setCatchUpHook(hook: (active: boolean) => void): void {
    this.catchUpHook = hook;
  }

  constructor(store: TeamStore, intervalMs: number) {
    this.store = store;
    this.intervalMs = intervalMs;
  }

  start(): void {
    if (this.timer !== -1) {
      return;
    }
    // 先把上次的水位读回来，再开始播种 —— 否则冷启动会把历史消息全当新的。
    SecureStore.getString(SEEN_KEY, '').then((raw: string) => {
      this.applySnapshot(raw);
      this.restored = true;
      this.beginPolling();
    }).catch(() => {
      this.restored = true;
      this.beginPolling();
    });
  }

  stop(): void {
    if (this.timer !== -1) {
      clearInterval(this.timer);
      this.timer = -1;
    }
    this.persist(true);
  }

  private beginPolling(): void {
    this.tick();
    if (this.timer === -1) {
      this.timer = setInterval(() => {
        this.tick();
      }, this.intervalMs);
    }
  }

  /** 读回水位：`{seeded, inbox:[], bots:{id:lastAt}, rooms:{id:lastAt}}`。 */
  private applySnapshot(raw: string): void {
    if (raw.length === 0) {
      return;
    }
    try {
      const obj = JSON.parse(raw) as Record<string, Object>;
      if (obj['seeded'] === true) {
        this.seeded = true;
      }
      const inbox = obj['inbox'];
      if (Array.isArray(inbox)) {
        const list = inbox as Object[];
        for (let i = 0; i < list.length; i += 1) {
          if (typeof list[i] === 'string') {
            this.seenInbox.add(list[i] as string);
          }
        }
      }
      this.readAtMap(obj['bots'], this.botAt);
      this.readAtMap(obj['rooms'], this.roomAt);
      hilog.info(DOMAIN, TAG, 'seen state restored: inbox=%{public}d bots=%{public}d rooms=%{public}d',
        this.seenInbox.size, this.botAt.size, this.roomAt.size);
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'seen state unreadable, starting fresh');
    }
  }

  private readAtMap(value: Object | undefined, target: Map<string, number>): void {
    if (value === undefined || value === null || typeof value !== 'object') {
      return;
    }
    const record = value as Record<string, Object>;
    const keys = Object.keys(record);
    for (let i = 0; i < keys.length; i += 1) {
      const at = record[keys[i]];
      if (typeof at === 'number') {
        target.set(keys[i], at as number);
      }
    }
  }

  /** 写回水位。`force` 用于 `stop()`，绕过节流。 */
  private persist(force: boolean): void {
    if (!this.restored) {
      return;
    }
    const now = Date.now();
    if (!force && now - this.lastWrite < SEEN_WRITE_MS) {
      return;
    }
    this.lastWrite = now;
    const inbox: string[] = [];
    this.seenInbox.forEach((key: string) => {
      if (inbox.length < MAX_SEEN) {
        inbox.push(key);
      }
    });
    const bots: Record<string, number> = {};
    this.botAt.forEach((at: number, id: string) => {
      bots[id] = at;
    });
    const rooms: Record<string, number> = {};
    this.roomAt.forEach((at: number, id: string) => {
      rooms[id] = at;
    });
    const snapshot: Record<string, Object> = {
      'seeded': this.seeded,
      'inbox': inbox,
      'bots': bots,
      'rooms': rooms
    };
    SecureStore.putString(SEEN_KEY, JSON.stringify(snapshot)).catch(() => undefined);
  }

  onNotice(listener: (item: NoticeItem) => void): () => void {
    this.listeners.push(listener);
    return () => {
      const next: Array<(item: NoticeItem) => void> = [];
      for (let i = 0; i < this.listeners.length; i += 1) {
        if (this.listeners[i] !== listener) {
          next.push(this.listeners[i]);
        }
      }
      this.listeners = next;
    };
  }

  private emit(item: NoticeItem): void {
    for (let i = 0; i < this.listeners.length; i += 1) {
      this.listeners[i](item);
    }
  }

  private tick(): void {
    if (!this.store.online) {
      // 离线不产出，但保留基线：恢复后不会把离线期间的一堆旧条目当新消息。
      return;
    }
    const team = this.store.team;
    if (team === undefined) {
      return;
    }
    // E-11：补拉窗口开启 —— 窗口内产出的条目先入队，结束后按到达顺序 drain。
    this.catchUpHook(true);
    this.collectInbox(team);
    this.collectBots(team);
    this.collectRooms(team);
    if (!this.seeded) {
      this.seeded = true;
      hilog.info(DOMAIN, TAG, 'polling transport seeded');
    }
    // 水位变了就落盘（节流 3s）；冷启动后的第一轮一定要写，把 seeded 记下来。
    this.persist(false);
    this.catchUpHook(false);
  }

  private collectInbox(team: TeamState): void {
    const inbox = team.inbox;
    if (inbox === undefined) {
      return;
    }
    for (let i = 0; i < inbox.items.length; i += 1) {
      const item = inbox.items[i];
      const key = 'inbox:' + item.id;
      if (this.seenInbox.has(key)) {
        continue;
      }
      this.seenInbox.add(key);
      if (!this.seeded) {
        continue;
      }
      const category = categoryOfKind(item.kind);
      if (category.length === 0) {
        continue;
      }
      const notice = new NoticeItem();
      notice.key = key;
      notice.category = category;
      notice.title = senderNameOf(team, item);
      notice.body = item.text.length > 0 ? item.text : labelOfKind(item.kind);
      const roomId = item.roomId !== undefined ? item.roomId : '';
      notice.targetKind = roomId.length > 0 ? 'room' : 'bot';
      notice.targetId = roomId.length > 0 ? roomId : (item.botId !== undefined ? item.botId : '');
      notice.at = item.at;
      if (notice.targetId.length > 0) {
        this.emit(notice);
      }
    }
  }

  private collectBots(team: TeamState): void {
    for (let i = 0; i < team.bots.length; i += 1) {
      const bot = team.bots[i];
      if (bot.hidden) {
        continue;
      }
      const lastAt = bot.lastAt !== undefined ? bot.lastAt : 0;
      if (lastAt <= 0) {
        continue;
      }
      const prev = this.botAt.get(bot.id);
      this.botAt.set(bot.id, lastAt);
      if (prev === undefined || lastAt <= prev || !this.seeded) {
        continue;
      }
      const notice = new NoticeItem();
      notice.key = 'chat:bot:' + bot.id + ':' + lastAt;
      notice.category = CATEGORY_REPLIES;
      notice.title = bot.name;
      notice.body = bot.preview !== undefined && bot.preview.length > 0 ? bot.preview : '有新回复';
      notice.targetKind = 'bot';
      notice.targetId = bot.id;
      notice.at = lastAt;
      this.emit(notice);
    }
  }

  private collectRooms(team: TeamState): void {
    const rooms = team.rooms;
    if (rooms === undefined) {
      return;
    }
    for (let i = 0; i < rooms.length; i += 1) {
      const room = rooms[i];
      if (room.hidden) {
        continue;
      }
      const lastAt = room.lastAt !== undefined ? room.lastAt : 0;
      if (lastAt <= 0) {
        continue;
      }
      const prev = this.roomAt.get(room.id);
      this.roomAt.set(room.id, lastAt);
      if (prev === undefined || lastAt <= prev || !this.seeded) {
        continue;
      }
      const notice = new NoticeItem();
      notice.key = 'chat:room:' + room.id + ':' + lastAt;
      notice.category = CATEGORY_GROUPS;
      notice.title = room.name.length > 0 ? room.name : '群聊';
      notice.body = room.preview !== undefined && room.preview.length > 0 ? room.preview : '有新消息';
      notice.targetKind = 'room';
      notice.targetId = room.id;
      notice.at = lastAt;
      this.emit(notice);
    }
  }
}

// ---------------------------------------------------------------- notices 回补（D-015）

/** 一台电脑的已读游标。`seq` = 已经处理过的最大 `notice.seq`。 */
class CursorEntry {
  boot: string = '';
  seq: number = 0;
  updatedAt: number = 0;
}

/** 落盘形状：`{ hosts: { '<hostDeviceId>': { boot, seq, updatedAt } } }`。 */
function decodeCursors(raw: string): Map<string, CursorEntry> {
  const map: Map<string, CursorEntry> = new Map<string, CursorEntry>();
  if (raw.length === 0) {
    return map;
  }
  try {
    const root = JSON.parse(raw) as Record<string, Object>;
    const hosts = root['hosts'];
    if (hosts === undefined || hosts === null || typeof hosts !== 'object') {
      return map;
    }
    const record = hosts as Record<string, Object>;
    const keys = Object.keys(record);
    for (let i = 0; i < keys.length; i += 1) {
      const value = record[keys[i]] as Record<string, Object>;
      if (value === undefined || value === null) {
        continue;
      }
      const entry = new CursorEntry();
      const boot = value['boot'];
      const seq = value['seq'];
      const at = value['updatedAt'];
      entry.boot = typeof boot === 'string' ? boot as string : '';
      entry.seq = typeof seq === 'number' ? seq as number : 0;
      entry.updatedAt = typeof at === 'number' ? at as number : 0;
      map.set(keys[i], entry);
    }
  } catch (error) {
    hilog.warn(DOMAIN, TAG, 'notice cursor unreadable');
  }
  return map;
}

function encodeCursors(map: Map<string, CursorEntry>): string {
  const hosts: Record<string, Object> = {};
  map.forEach((entry: CursorEntry, hostId: string) => {
    const item: Record<string, Object> = {
      'boot': entry.boot,
      'seq': entry.seq,
      'updatedAt': entry.updatedAt
    };
    hosts[hostId] = item;
  });
  const root: Record<string, Object> = { 'hosts': hosts };
  return JSON.stringify(root);
}

/**
 * `notices` 传输（RN `link.ts:341-390` 的等价）：每次连上（或每个轮询周期）按
 * `{ boot, since }` 问电脑端要「还没处理过的通知」，按 `reset` / 换 `boot` 处理回放，
 * 然后推进并落盘游标。
 *
 * 与 RN 的两处简化（都不影响可观察行为，记在台账 D-015）：
 *   1. 只持久化 `boot + seq`，不保留 `seenBoots` 多轮次表 —— 鸿蒙侧不消费 live `notice`
 *      事件（`FeedListener` 只传事件名），不存在「旧 boot 的延迟推送回滚游标」这种竞态；
 *   2. 首次连接按 `hello.seq` 播种（历史不回放），与 RN `link.ts:346-350` 同口径。
 */
class CursorTransport implements NoticeTransport {
  private store: TeamStore;
  private intervalMs: number;
  private timer: number = -1;
  private listeners: Array<(item: NoticeItem) => void> = [];
  private cursors: Map<string, CursorEntry> = new Map<string, CursorEntry>();
  private hostId: string = '';
  private boot: string = '';
  private seq: number = 0;
  private hadCursor: boolean = false;
  private loading: boolean = false;
  private reading: boolean = false;
  private failures: number = 0;
  private helloBoot: string = '';
  private lastWrite: number = 0;
  /** E-11：回补窗口开/关通知（`NoticeCenter` 据此缓冲 live 通知）。 */
  private catchUpHook: (active: boolean) => void = (): void => undefined;

  setCatchUpHook(hook: (active: boolean) => void): void {
    this.catchUpHook = hook;
  }

  constructor(store: TeamStore, intervalMs: number) {
    this.store = store;
    this.intervalMs = intervalMs;
  }

  start(): void {
    if (this.timer !== -1 || this.loading) {
      return;
    }
    const hostId = this.store.hostDeviceId();
    if (hostId.length === 0) {
      // 还没选电脑：挂一个计时器，等 `hostDeviceId()` 有值再装载（`tick` 里判断）。
      this.beginTimer();
      return;
    }
    if (hostId === this.hostId && this.hadCursor) {
      // 断线重连：内存里的游标比盘上新（有 3s 节流），不要回读磁盘，免得回退水位。
      this.beginTimer();
      this.tick();
      return;
    }
    this.loadHost(hostId);
  }

  /** 电脑端换了一轮时给回补链路重新试的机会（`RoutingTransport` 调）。 */
  resetFailures(): void {
    this.failures = 0;
  }

  stop(): void {
    if (this.timer !== -1) {
      clearInterval(this.timer);
      this.timer = -1;
    }
    this.persist(true);
  }

  onNotice(listener: (item: NoticeItem) => void): () => void {
    this.listeners.push(listener);
    return () => {
      const next: Array<(item: NoticeItem) => void> = [];
      for (let i = 0; i < this.listeners.length; i += 1) {
        if (this.listeners[i] !== listener) {
          next.push(this.listeners[i]);
        }
      }
      this.listeners = next;
    };
  }

  /** 连续失败到阈值：交给选路层退回状态轮询（下一次换 `boot` 时清零重试）。 */
  failed(): boolean {
    return this.failures >= CURSOR_FAIL_LIMIT;
  }

  private emit(item: NoticeItem): void {
    for (let i = 0; i < this.listeners.length; i += 1) {
      this.listeners[i](item);
    }
  }

  private beginTimer(): void {
    if (this.timer !== -1) {
      return;
    }
    this.timer = setInterval(() => {
      this.tick();
    }, this.intervalMs);
  }

  /** 读该电脑的游标，读完开始跑。切电脑时也走这里。 */
  private loadHost(hostId: string): void {
    this.hostId = hostId;
    this.boot = '';
    this.seq = 0;
    this.hadCursor = false;
    this.loading = true;
    SecureStore.getString(CURSOR_KEY, '').then((raw: string) => {
      this.cursors = decodeCursors(raw);
      const entry = this.cursors.get(hostId);
      if (entry !== undefined && entry.boot.length > 0) {
        this.boot = entry.boot;
        this.seq = entry.seq;
        this.hadCursor = true;
      }
      this.loading = false;
      hilog.info(DOMAIN, TAG, 'notices cursor for host: boot=%{public}s seq=%{public}d',
        this.boot, this.seq);
      this.beginTimer();
      this.tick();
    }).catch(() => {
      this.loading = false;
      this.beginTimer();
    });
  }

  private persist(force: boolean): void {
    if (this.hostId.length === 0 || !this.hadCursor) {
      return;
    }
    const now = Date.now();
    if (!force && now - this.lastWrite < SEEN_WRITE_MS) {
      return;
    }
    this.lastWrite = now;
    const entry = new CursorEntry();
    entry.boot = this.boot;
    entry.seq = this.seq;
    entry.updatedAt = now;
    this.cursors.set(this.hostId, entry);
    SecureStore.putString(CURSOR_KEY, encodeCursors(this.cursors)).catch(() => undefined);
  }

  private tick(): void {
    if (this.reading || this.loading) {
      return;
    }
    if (!this.store.online) {
      return;
    }
    const hello = this.store.hello;
    if (hello === undefined) {
      return;
    }
    const hostId = this.store.hostDeviceId();
    if (hostId.length === 0) {
      return;
    }
    if (hostId !== this.hostId) {
      this.loadHost(hostId);
      return;
    }
    if (hello.boot !== this.helloBoot) {
      // 电脑端换了一轮（重启 / 重连到另一台）：失败计数清零，重新给这条链路机会。
      this.helloBoot = hello.boot;
      this.failures = 0;
    }
    if (!this.hadCursor) {
      // 首次：以 `hello` 的水位播种，历史通知不回放（`link.ts:346-350`）。
      this.boot = hello.boot;
      this.seq = hello.seq;
      this.hadCursor = true;
      this.persist(true);
      return;
    }
    const queryBoot = this.boot;
    const querySince = this.seq;
    this.reading = true;
    // E-11：回补窗口开启（异步读期间到达的 live 通知先入队，读完后按序 drain）。
    this.catchUpHook(true);
    this.store.notices.notices(queryBoot, querySince).then((page: NoticesPage) => {
      this.reading = false;
      this.failures = 0;
      this.applyPage(queryBoot, page);
      this.catchUpHook(false);
    }).catch((failure: Error) => {
      this.reading = false;
      this.failures += 1;
      hilog.warn(DOMAIN, TAG, 'notices catch-up failed (%{public}d): %{public}s',
        this.failures, failure.message);
      this.catchUpHook(false);
    });
  }

  /**
   * 回包判定（`notices.ts:acceptCatchUp` + `link.ts:359-387`）：
   * - boot 变了 → 电脑端重启过；**有历史游标**才回放它这一轮保留的条目；
   * - 同 boot 但 `reset` → 落后超过保留区（最多 200 条），同样「有游标才回放」；
   * - 否则只投 `seq > 本地游标` 的条目。
   */
  private applyPage(queryBoot: string, page: NoticesPage): void {
    const nextBoot = page.boot.length > 0 ? page.boot : queryBoot;
    const fresh = nextBoot !== queryBoot;
    const toEmit: NoticeEntry[] = [];
    if (fresh) {
      if (this.hadCursor) {
        for (let i = 0; i < page.notices.length; i += 1) {
          toEmit.push(page.notices[i]);
        }
      }
      this.boot = nextBoot;
      this.seq = page.seq;
    } else if (page.reset) {
      if (this.hadCursor) {
        for (let i = 0; i < page.notices.length; i += 1) {
          toEmit.push(page.notices[i]);
        }
      }
      if (page.seq > this.seq) {
        this.seq = page.seq;
      }
    } else {
      for (let i = 0; i < page.notices.length; i += 1) {
        const entry = page.notices[i];
        if (entry.seq > this.seq) {
          this.seq = entry.seq;
          toEmit.push(entry);
        }
      }
      if (page.seq > this.seq) {
        this.seq = page.seq;
      }
    }
    this.persist(toEmit.length > 0);
    for (let i = 0; i < toEmit.length; i += 1) {
      this.emitEntry(nextBoot, toEmit[i]);
    }
    if ((fresh || page.reset) && toEmit.length > 0) {
      // 与 RN `link.ts:369` 同：出现 reset 时重读一次团队快照，让「需要你」列表立刻对齐。
      this.store.refresh();
    }
  }

  /** `notifications.ts:classifyNotice` + `noticeTarget`：只投已知 kind、有目标的条目。 */
  private emitEntry(boot: string, entry: NoticeEntry): void {
    const category = categoryOfKind(entry.kind);
    if (category.length === 0) {
      return;
    }
    const targetKind = entry.roomId.length > 0 ? 'room' : 'bot';
    const targetId = entry.roomId.length > 0 ? entry.roomId : entry.botId;
    if (targetId.length === 0) {
      return;
    }
    const item = new NoticeItem();
    item.key = 'notice:' + boot + ':' + entry.seq.toString();
    item.category = category;
    item.title = entry.title.length > 0 ? entry.title : (entry.name.length > 0 ? entry.name : 'DS Bot');
    const text = entry.text.trim();
    item.body = text.length > 0 ? text : labelOfKind(entry.kind);
    item.targetKind = targetKind;
    item.targetId = targetId;
    item.at = entry.time;
    this.emit(item);
  }
}

/**
 * 选路层：电脑端 `hello.capabilities` 带 `notices` 就走**回补链路**（与 RN 同源），
 * 否则（旧电脑端 / 回补连续失败）退回状态轮询。两者的投递目标相同，切换时只启一个，
 * 所以不会出现「一条消息两条通知」。
 */
class RoutingTransport implements NoticeTransport {
  private store: TeamStore;
  private cursor: CursorTransport;
  private polling: PollingTransport;
  private listeners: Array<(item: NoticeItem) => void> = [];
  private active: NoticeTransport | undefined = undefined;
  private activeName: string = '';
  private timer: number = -1;
  private lastHelloBoot: string = '';

  constructor(store: TeamStore, intervalMs: number) {
    this.store = store;
    this.cursor = new CursorTransport(store, intervalMs);
    this.polling = new PollingTransport(store, intervalMs);
    this.cursor.onNotice((item: NoticeItem) => this.emit(item));
    this.polling.onNotice((item: NoticeItem) => this.emit(item));
  }

  /** E-11：把补拉窗口回调同时挂到两条传输上（`NoticeCenter` 用）。 */
  setCatchUpHook(hook: (active: boolean) => void): void {
    this.cursor.setCatchUpHook(hook);
    this.polling.setCatchUpHook(hook);
  }

  start(): void {
    if (this.timer !== -1) {
      return;
    }
    this.choose();
    this.timer = setInterval(() => {
      this.choose();
    }, ROUTE_MS);
  }

  stop(): void {
    if (this.timer !== -1) {
      clearInterval(this.timer);
      this.timer = -1;
    }
    this.use('');
  }

  onNotice(listener: (item: NoticeItem) => void): () => void {
    this.listeners.push(listener);
    return () => {
      const next: Array<(item: NoticeItem) => void> = [];
      for (let i = 0; i < this.listeners.length; i += 1) {
        if (this.listeners[i] !== listener) {
          next.push(this.listeners[i]);
        }
      }
      this.listeners = next;
    };
  }

  private emit(item: NoticeItem): void {
    for (let i = 0; i < this.listeners.length; i += 1) {
      this.listeners[i](item);
    }
  }

  private choose(): void {
    const hello = this.store.hello;
    if (!this.store.online || hello === undefined || this.store.hostDeviceId().length === 0) {
      this.use('');
      return;
    }
    if (hello.boot !== this.lastHelloBoot) {
      this.lastHelloBoot = hello.boot;
      this.cursor.resetFailures();
    }
    const supported = hello.capabilities.indexOf('notices') >= 0 && !this.cursor.failed();
    this.use(supported ? 'cursor' : 'poll');
  }

  private use(name: string): void {
    if (this.activeName === name) {
      return;
    }
    if (this.active !== undefined) {
      this.active.stop();
    }
    this.activeName = name;
    this.active = undefined;
    if (name === 'cursor') {
      this.active = this.cursor;
      this.cursor.start();
      hilog.info(DOMAIN, TAG, 'notice transport: notices catch-up');
    } else if (name === 'poll') {
      this.active = this.polling;
      this.polling.start();
      hilog.info(DOMAIN, TAG, 'notice transport: state polling (no notices capability)');
    }
  }
}

// ---------------------------------------------------------------- 分类与文案

function categoryOfKind(kind: string): string {
  if (NEEDS_YOU_KINDS.indexOf(kind) >= 0) {
    return CATEGORY_NEEDS_YOU;
  }
  if (REPLY_KINDS.indexOf(kind) >= 0) {
    return CATEGORY_REPLIES;
  }
  if (GROUP_KINDS.indexOf(kind) >= 0) {
    return CATEGORY_GROUPS;
  }
  return '';
}

function labelOfKind(kind: string): string {
  if (kind === 'approval') {
    return '有一个操作等待你批准';
  }
  if (kind === 'question') {
    return 'Bot 有问题要问你';
  }
  if (kind === 'view') {
    return '有一张卡片等你填写';
  }
  if (kind === 'secret') {
    return 'Bot 需要一个密钥';
  }
  if (kind === 'connector') {
    return 'Bot 想使用一个连接器';
  }
  if (kind === 'handoff') {
    return 'Bot 要把浏览器交给你';
  }
  if (kind === 'learning') {
    return '有一条记忆修改建议';
  }
  if (kind === 'mail') {
    return '有一封邮件等待确认';
  }
  if (kind === 'computer') {
    return 'Bot 想操作你的电脑';
  }
  if (kind === 'message') {
    return '有新消息';
  }
  if (kind === 'done') {
    return '任务已完成';
  }
  if (kind === 'group') {
    return '群里有新消息';
  }
  return '需要你看一下';
}

function senderNameOf(team: TeamState, item: InboxItem): string {
  const roomId = item.roomId !== undefined ? item.roomId : '';
  if (roomId.length > 0) {
    const rooms = team.rooms;
    if (rooms !== undefined) {
      for (let i = 0; i < rooms.length; i += 1) {
        if (rooms[i].id === roomId && rooms[i].name.length > 0) {
          return rooms[i].name;
        }
      }
    }
    return '群聊';
  }
  const botId = item.botId !== undefined ? item.botId : '';
  for (let i = 0; i < team.bots.length; i += 1) {
    if (team.bots[i].id === botId && team.bots[i].name.length > 0) {
      return team.bots[i].name;
    }
  }
  return 'DS Bot';
}

// ---------------------------------------------------------------- 通知偏好

/**
 * RN `NotifyPrefs`（`notifications.ts:27-35`）里属于「手机本地提醒」的那部分。
 * `banners` 不在这里：它落在 `Prefs.banners` / `AppState.banners`（lead 已接）。
 */
export class NoticePrefs {
  enabled: boolean = true;
  needsYou: boolean = true;
  replies: boolean = true;
  groups: boolean = true;
  preview: boolean = true;
  /** v0.4.14：实况窗总开关（上游 `NotifyPrefs.liveActivity`）。 */
  liveActivity: boolean = true;
}

class StoredNoticePrefs {
  enabled?: boolean;
  needsYou?: boolean;
  replies?: boolean;
  groups?: boolean;
  preview?: boolean;
  liveActivity?: boolean;
}

/** `StoredNoticePrefs` 的读法：字段缺失时沿用默认值。 */
function boolOr(value: Object | undefined, fallback: boolean): boolean {
  if (typeof value === 'boolean') {
    return value as boolean;
  }
  return fallback;
}

// ---------------------------------------------------------------- 前台监听

/**
 * 前台/后台监听。`ApplicationStateChangeCallback` 在 SDK 里是 **class**，
 * ArkTS 不允许 `implements` 一个类（`arkts-implements-only-iface`），所以用 `extends`。
 */
class ForegroundWatcher extends ApplicationStateChangeCallback {
  private onChange: (foreground: boolean) => void = () => undefined;

  constructor(onChange: (foreground: boolean) => void) {
    super();
    this.onChange = onChange;
  }

  onApplicationForeground(): void {
    this.onChange(true);
  }

  onApplicationBackground(): void {
    this.onChange(false);
  }
}

// ---------------------------------------------------------------- 中心

@ObservedV2
export class NoticeCenter {
  private static _instance: NoticeCenter | undefined = undefined;

  static get instance(): NoticeCenter {
    if (NoticeCenter._instance === undefined) {
      NoticeCenter._instance = new NoticeCenter();
    }
    return NoticeCenter._instance;
  }

  /** `granted` / `denied` / `unknown`（`unknown` = 还没查或查询失败）。 */
  @Trace permission: string = PERM_UNKNOWN;
  @Trace started: boolean = false;
  /** 本次运行已投递的系统通知条数（页面显示用）。 */
  @Trace delivered: number = 0;

  private store: TeamStore = TeamStore.instance;
  private app: AppState = AppState.instance;
  private transport: NoticeTransport | undefined = undefined;
  private routing: RoutingTransport | undefined = undefined;
  /** E-11：回补窗口缓冲（窗口内 live 通知先入队，回补完成后按序 drain）。 */
  private buffer: NoticeBuffer<NoticeItem> = new NoticeBuffer<NoticeItem>();
  private unsubscribe: (() => void) | undefined = undefined;
  private watcher: ForegroundWatcher | undefined = undefined;
  private foreground: boolean = true;
  private prefs: NoticePrefs = new NoticePrefs();
  private prefsPromise: Promise<void> | undefined = undefined;
  private deliveredKeys: Set<string> = new Set<string>();
  private nextId: number = 1000;
  /**
   * 实况驱动钩子（由 `BackgroundPolicy` 注册）。通知中心**不自己**归约实况：
   * 状态只有 `data/LiveActivity` 一处归约、`BackgroundPolicy` 一处 800ms 节流，
   * 这里只在偏好变化时通知它刷新/清除，避免通知与实况各算一遍（双源）。
   */
  private liveRefreshHook: (() => void) | undefined = undefined;
  private liveClearHook: (() => void) | undefined = undefined;

  /** 注册实况刷新/清除入口（`BackgroundPolicy` 构造时调用一次）。 */
  setLiveHooks(refresh: () => void, clear: () => void): void {
    this.liveRefreshHook = refresh;
    this.liveClearHook = clear;
  }

  /**
   * 幂等启动。**需要在应用启动时调一次**（本批只能由设置页调，见交付报告：
   * 要全应用生效，需在 `EntryAbility.onWindowStageCreate` 里加一行 `NoticeCenter.instance.start()`）。
   */
  start(): void {
    if (this.started) {
      return;
    }
    this.started = true;
    this.loadPrefs();
    this.refreshPermission();
    this.watchForeground();
    const routing = new RoutingTransport(this.store, POLL_MS);
    const transport: NoticeTransport = routing;
    this.transport = transport;
    this.routing = routing;
    // E-11：回补窗口开/关 → 缓冲 live 通知并在结束后按序 drain。
    routing.setCatchUpHook((active: boolean) => {
      if (active) {
        this.beginCatchUp();
      } else {
        this.endCatchUp();
      }
    });
    this.unsubscribe = transport.onNotice((item: NoticeItem) => {
      this.handle(item);
    });
    transport.start();
    hilog.info(DOMAIN, TAG, 'notice center started');
  }

  stop(): void {
    if (this.unsubscribe !== undefined) {
      this.unsubscribe();
      this.unsubscribe = undefined;
    }
    if (this.transport !== undefined) {
      this.transport.stop();
      this.transport = undefined;
    }
    this.routing = undefined;
    this.buffer.clear();
    this.unwatchForeground();
    this.started = false;
    // 通知中心停下时实况也不该继续挂着（回前台/登出路径同样走这里）。
    const clear = this.liveClearHook;
    if (clear !== undefined) {
      clear();
    }
  }

  // ------------------------------------------------------------ 偏好

  /** 同步快照：页面初始化时用。 */
  snapshot(): NoticePrefs {
    const copy = new NoticePrefs();
    copy.enabled = this.prefs.enabled;
    copy.needsYou = this.prefs.needsYou;
    copy.replies = this.prefs.replies;
    copy.groups = this.prefs.groups;
    copy.preview = this.prefs.preview;
    copy.liveActivity = this.prefs.liveActivity;
    return copy;
  }

  /** `key` 取 `enabled` / `needsYou` / `replies` / `groups` / `preview` / `liveActivity`。 */
  setPref(key: string, value: boolean): void {
    if (key === 'enabled') {
      this.prefs.enabled = value;
    } else if (key === 'needsYou') {
      this.prefs.needsYou = value;
    } else if (key === 'replies') {
      this.prefs.replies = value;
    } else if (key === 'groups') {
      this.prefs.groups = value;
    } else if (key === 'preview') {
      this.prefs.preview = value;
    } else if (key === 'liveActivity') {
      this.prefs.liveActivity = value;
    } else {
      return;
    }
    this.savePrefs();
    this.syncLiveAfterPrefChange(key);
  }

  /**
   * 与实况共用一个开关来源：总开关或「实况窗」关掉即刻清除；否则请求一次刷新
   * （刷新本身走 `BackgroundPolicy` 的 800ms 去抖 + 1s 最小间隔）。
   */
  private syncLiveAfterPrefChange(key: string): void {
    if (key !== 'enabled' && key !== 'liveActivity' && key !== 'preview') {
      return;
    }
    if (!this.prefs.enabled || !this.prefs.liveActivity) {
      const clear = this.liveClearHook;
      if (clear !== undefined) {
        clear();
      }
      return;
    }
    const refresh = this.liveRefreshHook;
    if (refresh !== undefined) {
      refresh();
    }
  }

  /** 等偏好读完再返回快照（页面初始化用，避免先渲染成默认值）。 */
  async ensurePrefs(): Promise<NoticePrefs> {
    await this.loadPrefs();
    return this.snapshot();
  }

  /** 只读一次：并发调用共享同一个 Promise，页面 `await` 拿到的一定是落盘后的值。 */
  private loadPrefs(): Promise<void> {
    const existing = this.prefsPromise;
    if (existing !== undefined) {
      return existing;
    }
    const started = this.readPrefsFile();
    this.prefsPromise = started;
    return started;
  }

  private async readPrefsFile(): Promise<void> {
    try {
      const text = await SecureStore.getString(NOTICE_PREFS_KEY, '');
      if (text.length === 0) {
        return;
      }
      const raw = JSON.parse(text) as Object;
      if (raw === null || typeof raw !== 'object') {
        return;
      }
      const stored = raw as Record<string, Object>;
      this.prefs.enabled = boolOr(stored['enabled'], this.prefs.enabled);
      this.prefs.needsYou = boolOr(stored['needsYou'], this.prefs.needsYou);
      this.prefs.replies = boolOr(stored['replies'], this.prefs.replies);
      this.prefs.groups = boolOr(stored['groups'], this.prefs.groups);
      this.prefs.preview = boolOr(stored['preview'], this.prefs.preview);
      this.prefs.liveActivity = boolOr(stored['liveActivity'], this.prefs.liveActivity);
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'load notice prefs failed');
    }
  }

  private savePrefs(): void {
    const stored = new StoredNoticePrefs();
    stored.enabled = this.prefs.enabled;
    stored.needsYou = this.prefs.needsYou;
    stored.replies = this.prefs.replies;
    stored.groups = this.prefs.groups;
    stored.preview = this.prefs.preview;
    stored.liveActivity = this.prefs.liveActivity;
    SecureStore.putString(NOTICE_PREFS_KEY, JSON.stringify(stored)).catch((): void => {
      hilog.warn(DOMAIN, TAG, 'save notice prefs failed');
    });
  }

  // ------------------------------------------------------------ 权限

  async refreshPermission(): Promise<void> {
    try {
      const enabled = await notificationManager.isNotificationEnabled();
      this.permission = enabled ? PERM_GRANTED : PERM_DENIED;
    } catch (error) {
      this.permission = PERM_UNKNOWN;
    }
  }

  /**
   * 申请系统通知授权。被拒**不抛错**：只把 `permission` 置 `denied`，
   * 页面据此显示「系统通知权限未开启」，其余功能照常（降级要求）。
   */
  async requestPermission(): Promise<boolean> {
    const context = Globals.context;
    if (context === undefined) {
      this.permission = PERM_UNKNOWN;
      return false;
    }
    try {
      await notificationManager.requestEnableNotification(context);
      this.permission = PERM_GRANTED;
      return true;
    } catch (error) {
      this.permission = PERM_DENIED;
      hilog.info(DOMAIN, TAG, 'notification permission denied');
      return false;
    }
  }

  // ------------------------------------------------------------ 投递

  private watchForeground(): void {
    const context = Globals.context;
    if (context === undefined) {
      return;
    }
    try {
      const watcher = new ForegroundWatcher((foreground: boolean) => {
        this.foreground = foreground;
      });
      context.getApplicationContext().on('applicationStateChange', watcher);
      this.watcher = watcher;
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'watch foreground failed');
    }
  }

  private unwatchForeground(): void {
    const context = Globals.context;
    const watcher = this.watcher;
    this.watcher = undefined;
    if (context === undefined || watcher === undefined) {
      return;
    }
    try {
      context.getApplicationContext().off('applicationStateChange', watcher);
    } catch (error) {
      // 解绑失败不影响后续。
    }
  }

  private categoryAllowed(category: string): boolean {
    if (category === CATEGORY_NEEDS_YOU) {
      return this.prefs.needsYou;
    }
    if (category === CATEGORY_REPLIES) {
      return this.prefs.replies;
    }
    if (category === CATEGORY_GROUPS) {
      return this.prefs.groups;
    }
    return false;
  }

  /**
   * 当前会话是否正在屏幕上（`ShellB.tsx:353` 的「同一个会话才不弹」）。
   * `AppState.activeChatId` 的格式是 `bot:<id>` / `room:<id>`（由 `ChatPage` 写入），
   * 这里用 `targetKind + ':' + targetId` 比较，**不**拿通知 key 里的 `:lastAt` 后缀拼。
   */
  private isChatOnScreen(item: NoticeItem): boolean {
    const active = this.app.activeChatId;
    if (active.length === 0) {
      return false;
    }
    if (item.targetId.length === 0) {
      return false;
    }
    return active === item.targetKind + ':' + item.targetId;
  }

  /**
   * E-11：进入回补窗口 —— 期间的通知先入队，不即时投递（对齐上游 `catchingUp` 期间
   * `bufferedLiveNotices.push`）。
   */
  private beginCatchUp(): void {
    this.buffer.openWindow();
  }

  /**
   * E-11：回补结束 —— 关闭窗口，按到达顺序 drain（同键只留一次），再逐条走投递闸门。
   * 与上游「先投回补条目、再 drain 缓冲」同序：回补条目本身在窗口内产出，先入队，
   * 因此 drain 出来的顺序就是「回补条目 → 期间 live」。
   */
  private endCatchUp(): void {
    this.buffer.closeWindow();
    const drained = this.buffer.drain((item: NoticeItem): string => item.key);
    for (let i = 0; i < drained.length; i += 1) {
      this.handle(drained[i]);
    }
  }

  /**
   * 投递闸门（顺序即 RN 的顺序）：横幅关 → 全静默；提醒总开关关 → 静默；
   * 分类关 → 静默；已投递过 → 丢弃；前台且该会话就在屏幕上 → 抑制。
   */
  private handle(item: NoticeItem): void {
    // E-11：回补窗口内先入队，窗口结束后由 `endCatchUp` 统一 drain（不即时投递）。
    if (this.buffer.admit(item)) {
      return;
    }
    if (!this.app.banners) {
      return;
    }
    if (!this.prefs.enabled) {
      return;
    }
    if (!this.categoryAllowed(item.category)) {
      return;
    }
    if (this.deliveredKeys.has(item.key)) {
      return;
    }
    // 会话页现在是 `Chat` 路由页：进页面时写 `activeChatId`，`pop` 时
    // `aboutToDisappear` 清空，所以 `isChatOnScreen` 本身就是"正在看这个会话"的
    // 充分条件，不必再叠 `tabIndex` 判断（旧的 tab 内嵌方式靠 `visibility` 隐藏，
    // 组件不销毁、`activeChatId` 不会自己清，当时才需要 tabIndex 兜底）。
    if (this.foreground && this.isChatOnScreen(item)) {
      // 正在看 A 时 A 的新消息不打扰；B 的消息照常提醒。
      return;
    }
    this.deliveredKeys.add(item.key);
    this.publish(item);
  }

  /** 点通知要打开的深链：优先跳到目标会话，没有目标才回「需要你」。 */
  private linkOf(item: NoticeItem): string {
    if (item.targetKind.length === 0 || item.targetId.length === 0) {
      return 'dsbot://open?kind=needs';
    }
    return 'dsbot://open?kind=' + item.targetKind + '&id=' + encodeURIComponent(item.targetId);
  }

  /** 点按拉起应用的 WantAgent（带 uri，`EntryAbility.onNewWant` 会接住）。 */
  private agentFor(item: NoticeItem): Promise<WantAgent | undefined> {
    const ctx = Globals.context;
    if (ctx === undefined) {
      return Promise.resolve(undefined);
    }
    const info: wantAgent.WantAgentInfo = {
      wants: [{
        bundleName: ctx.applicationInfo.name,
        abilityName: 'EntryAbility',
        uri: this.linkOf(item)
      }],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: this.nextId,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    try {
      return wantAgent.getWantAgent(info);
    } catch (error) {
      return Promise.resolve(undefined);
    }
  }

  private publish(item: NoticeItem): void {
    const fallback = '你有一条新提醒';
    const body = this.prefs.preview && item.body.length > 0 ? item.body : fallback;
    this.nextId += 1;
    const request: notificationManager.NotificationRequest = {
      id: this.nextId,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: item.title.length > 0 ? item.title : 'DS Bot',
          text: body
        }
      },
      notificationSlotType: item.category === CATEGORY_NEEDS_YOU
        ? notificationManager.SlotType.SOCIAL_COMMUNICATION
        : notificationManager.SlotType.SERVICE_INFORMATION
    };
    this.agentFor(item).then((agent: WantAgent | undefined) => {
      if (agent !== undefined) {
        request.wantAgent = agent;
      }
      return notificationManager.publish(request);
    }).then(() => {
      this.delivered += 1;
      this.permission = PERM_GRANTED;
      hilog.info(DOMAIN, TAG, 'notice published %{public}s', item.category);
    }).catch((failure: Error) => {
      // 没有授权 / 用户关掉了通知 → 只降级，不抛错。
      this.permission = PERM_DENIED;
      hilog.warn(DOMAIN, TAG, 'notice publish failed: %{public}s', failure.message);
    });
  }
}
