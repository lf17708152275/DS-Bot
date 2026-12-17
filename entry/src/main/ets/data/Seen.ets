// 已读时间（`mobile/src/team/seen.ts` v0.4.12 的移植，T053）。
//
// 语义 1:1：
// - 按 `(hostDeviceId, bot|room id)` 记「最后读到的时间」，落 `dsbot.seenAt`（JSON）；
// - 未读 = 该会话 host 的 lastAt 更新且当前没打开这个会话（`isUnread(host,id,lastAt,false)`）；
// - `mergeHost` 只接受有限正数、只增不减；
// - `markSeen` 合并写：dirty 循环 + 单飞 flushing（并发 mark 只触发一次落盘）；
// - `version()` 单调递增，供订阅方作依赖（RN `useSyncExternalStore`）。
//
// 平台映射（D-075）：
// - RN 走 `import('../storage')` 的 SecureStore（keychain 可选项）；鸿蒙落
//   `data/SecureStore.ets`（preferences），键名一致；
// - RN 的订阅/版本号原样保留；NeedsYou 页用 `@Local seenVer` + 订阅驱动重算。

import { SecureStore } from './SecureStore';

const KEY: string = 'dsbot.seenAt';

function serialize(hosts: Map<string, Map<string, number>>): string {
  const out: Record<string, Object> = {};
  hosts.forEach((entries: Map<string, number>, hostId: string) => {
    if (entries.size > 0) {
      const row: Record<string, number> = {};
      entries.forEach((at: number, id: string) => {
        row[id] = at;
      });
      out[hostId] = row;
    }
  });
  return JSON.stringify(out);
}

export class SeenStore {
  private seen: Map<string, Map<string, number>> = new Map<string, Map<string, number>>();
  private listeners: Set<() => void> = new Set<() => void>();
  private loaded: boolean = false;
  private loadPromise: Promise<void> | undefined = undefined;
  private dirty: boolean = false;
  private pendingPersist: boolean = false;
  private flushing: Promise<void> | undefined = undefined;
  private ver: number = 0;

  private bump(): void {
    this.ver += 1;
    this.listeners.forEach((listener: () => void) => {
      listener();
    });
  }

  /** RN `mergeHost`：只收有限正数，只增不减。 */
  private mergeHost(hostId: string, entries: Object): boolean {
    if (hostId.length === 0) {
      return false;
    }
    if (Array.isArray(entries)) {
      return false;
    }
    const row = entries as Record<string, Object>;
    let changed = false;
    let map = this.seen.get(hostId);
    const keys = Object.keys(row);
    for (let i = 0; i < keys.length; i += 1) {
      const id = keys[i];
      const rawAt = row[id];
      if (id.length === 0 || typeof rawAt !== 'number' || !Number.isFinite(rawAt) || (rawAt as number) <= 0) {
        continue;
      }
      const at = rawAt as number;
      if (map === undefined) {
        map = new Map<string, number>();
        this.seen.set(hostId, map);
      }
      const prev = map.get(id) ?? 0;
      if (at > prev) {
        map.set(id, at);
        changed = true;
      }
    }
    return changed;
  }

  async loadSeen(): Promise<void> {
    if (this.loaded) {
      return;
    }
    const inFlight = this.loadPromise;
    if (inFlight !== undefined) {
      return inFlight;
    }
    this.loadPromise = this.loadFromDisk();
    return this.loadPromise;
  }

  private async loadFromDisk(): Promise<void> {
    try {
      const text = await SecureStore.getString(KEY, '');
      if (text.length > 0) {
        const parsed = JSON.parse(text) as Object;
        if (parsed !== null && typeof parsed === 'object' && !Array.isArray(parsed)) {
          const root = parsed as Record<string, Object>;
          const keys = Object.keys(root);
          let changed = false;
          for (let i = 0; i < keys.length; i += 1) {
            if (this.mergeHost(keys[i], root[keys[i]])) {
              changed = true;
            }
          }
          if (changed) {
            this.bump();
          }
        }
      }
    } catch (error) {
      // 损坏就从空开始（RN 同）。
    } finally {
      this.loaded = true;
    }
  }

  seenAt(hostId: string, id: string): number {
    if (hostId.length === 0 || id.length === 0) {
      return 0;
    }
    const map = this.seen.get(hostId);
    return map === undefined ? 0 : (map.get(id) ?? 0);
  }

  /** RN `markSeen`：记一次已读；合并写盘（单飞 + dirty 循环）。 */
  markSeen(hostId: string, id: string, at: number): Promise<void> {
    if (hostId.length === 0 || id.length === 0 || !Number.isFinite(at) || at <= 0) {
      return Promise.resolve();
    }
    let map = this.seen.get(hostId);
    if (map === undefined) {
      map = new Map<string, number>();
      this.seen.set(hostId, map);
    }
    const prev = map.get(id) ?? 0;
    if (at <= prev && !this.pendingPersist) {
      const flushing = this.flushing;
      return flushing === undefined ? Promise.resolve() : flushing;
    }
    if (at > prev) {
      map.set(id, at);
      this.bump();
    }
    this.dirty = true;
    this.pendingPersist = true;
    if (this.flushing === undefined) {
      this.flushing = this.flushLoop();
    }
    return this.flushing;
  }

  private async flushLoop(): Promise<void> {
    try {
      await this.loadSeen();
      while (this.dirty) {
        this.dirty = false;
        try {
          await SecureStore.putString(KEY, serialize(this.seen));
          if (!this.dirty) {
            this.pendingPersist = false;
          }
        } catch (error) {
          this.pendingPersist = true;
        }
      }
    } finally {
      this.flushing = undefined;
    }
  }

  /** RN `isUnread`：`!open && lastAt > seenAt`。 */
  isUnread(hostId: string, id: string, lastAt: number | undefined, open: boolean): boolean {
    return !open && lastAt !== undefined && Number.isFinite(lastAt) && lastAt > this.seenAt(hostId, id);
  }

  subscribe(listener: () => void): () => void {
    this.listeners.add(listener);
    return (): void => {
      this.listeners.delete(listener);
    };
  }

  version(): number {
    return this.ver;
  }

  /** 测试用：清空内存表（不动盘）。 */
  resetForTest(): void {
    this.seen = new Map<string, Map<string, number>>();
    this.loaded = false;
    this.loadPromise = undefined;
    this.dirty = false;
    this.pendingPersist = false;
    this.flushing = undefined;
    this.ver = 0;
  }
}

/** 模块级单例（RN `defaultStore`）。 */
const defaultStore: SeenStore = new SeenStore();

export function loadSeen(): Promise<void> {
  return defaultStore.loadSeen();
}

export function seenAt(hostId: string, id: string): number {
  return defaultStore.seenAt(hostId, id);
}

export function markSeen(hostId: string, id: string, at: number): Promise<void> {
  return defaultStore.markSeen(hostId, id, at);
}

export function isUnread(hostId: string, id: string, lastAt: number | undefined, open: boolean): boolean {
  return defaultStore.isUnread(hostId, id, lastAt, open);
}

export function subscribeSeen(listener: () => void): () => void {
  return defaultStore.subscribe(listener);
}

export function seenVersion(): number {
  return defaultStore.version();
}
