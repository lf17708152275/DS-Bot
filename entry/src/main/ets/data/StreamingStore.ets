// 进行中流的文本，保存在组件状态之外的两条独立通道上（`mobile/src/screens/chat/streaming-store.ts` v0.4.12 的移植）：
//
// - 文本通道（subscribeText / getSnapshot）承载 token 流本身。只有流式气泡订阅它，
//   500 次 token 推送只重画一条气泡，不波及聊天列表和它周围的尾部卡片。store 在
//   组件之外，列表虚拟化把行卸载后重挂载时能读回全部累积文本。
// - 活动通道（subscribeActive / getActive）只有一个布尔：是否有任何一次尝试持有
//   非空文本。它只在空↔非空之间翻转，所以需要它排「流式接缝行」和空态的
//   ChatPage 每回合至多重渲染两次，与 token 速率无关。
//
// 会话在手机上互相替换，所以累积放在按会话共享的 store 里：下一个聊天页继续喂
// 每一条打开的流，回到聊天页时读回这期间收到的全部文本。重连的 `hello` 在主机
// 重放重建同一批基线之前把它们全部清空。

import { at, asRecord } from './Parse';
import { byTier } from '../common/DeviceTier';

/** 一条流事件的有效载荷（RN `StreamingFrame`）。字段缺省 = RN 的 `undefined`。 */
export class StreamingFrame {
  sessionId?: string;
  attemptId?: string;
  phase?: string;
  text?: string;
}

/**
 * 一个会话的流式累积 store（RN `createStreamingStore` 的类形态）。
 * 监听器是普通回调；ChatPage 订阅后把快照拷进 `@Local` 触发重渲染。
 */
export class StreamingStore {
  private readonly sessionId: string;
  // 每次尝试是一段独立回复；落盘消息把它们显示成独立气泡。
  private attempts: Map<string, string> = new Map<string, string>();
  private textListeners: Set<() => void> = new Set<() => void>();
  private activeListeners: Set<() => void> = new Set<() => void>();
  private text: string = '';
  private active: boolean = false;

  constructor(sessionId: string) {
    this.sessionId = sessionId;
  }

  private setActive(next: boolean): void {
    if (next === this.active) {
      return;
    }
    this.active = next;
    this.activeListeners.forEach((listener: () => void) => {
      listener();
    });
    if (next) {
      this.textListeners.forEach((listener: () => void) => {
        listener();
      });
    }
  }

  private join(): string {
    const parts: string[] = [];
    this.attempts.forEach((part: string) => {
      if (part !== '') {
        parts.push(part);
      }
    });
    return parts.join('\n\n');
  }

  feed(event: string, data?: StreamingFrame): void {
    if (event === 'hello') {
      // 重连会从头重放这条流：丢掉所有未完成的尝试。
      this.attempts.clear();
      this.text = '';
      this.setActive(false);
      return;
    }
    if (event !== 'stream' || data === undefined || data.sessionId !== this.sessionId ||
      typeof data.attemptId !== 'string') {
      return;
    }
    const attemptId = data.attemptId;
    if (data.phase === 'start') {
      this.attempts.set(attemptId, '');
    } else if (typeof data.text === 'string') {
      const prev = this.attempts.get(attemptId);
      this.attempts.set(attemptId, (prev === undefined ? '' : prev) + data.text);
    } else if (data.phase === 'end') {
      this.attempts.delete(attemptId);
    } else {
      return;
    }
    const next = this.join();
    const changed = next !== this.text;
    this.text = next;
    if (this.text !== '') {
      if (!this.active) {
        this.active = true;
        this.activeListeners.forEach((listener: () => void) => {
          listener();
        });
      }
      if (changed) {
        this.textListeners.forEach((listener: () => void) => {
          listener();
        });
      }
    } else {
      if (this.active) {
        this.active = false;
        this.activeListeners.forEach((listener: () => void) => {
          listener();
        });
      } else if (changed) {
        // 一个从未显示过文本的空流（start/end 一对）不通知任何人。
      }
    }
  }

  subscribeText(listener: () => void): () => void {
    this.textListeners.add(listener);
    return () => {
      this.textListeners.delete(listener);
    };
  }

  subscribeActive(listener: () => void): () => void {
    this.activeListeners.add(listener);
    return () => {
      this.activeListeners.delete(listener);
    };
  }

  getSnapshot(): string {
    return this.text;
  }

  getActive(): boolean {
    return this.active;
  }

  clear(): void {
    this.attempts.clear();
    this.text = '';
    this.setActive(false);
  }

  /**
   * 是否还有订阅者（会话页挂着的时候订阅）。从 `stores` 表里淘汰前必须确认没人订阅 ——
   * 否则新的 token 会喂到另一个新建实例上，页面挂着的那个永远收不到更新。
   */
  attached(): boolean {
    return this.textListeners.size > 0 || this.activeListeners.size > 0;
  }
}

// 按会话共享的 store 表（模块级，RN `stores`）。RN 只增不减，鸿蒙侧加个上限：
// 换段会给会话造新的 sessionId，长会话里每条流式回复的全文都留在表里，低端机吃不消。
const stores: Map<string, StreamingStore> = new Map<string, StreamingStore>();

/** 表容量按设备档位（low 4 / medium 6 / high 8）。 */
const STORE_LIMIT: number = byTier(4, 6, 8);

/**
 * 超出容量时淘汰最久未用的**空闲** store：文本已空（attempts 被 `end` 清空）且没人订阅。
 * 在途的流（有文本）和页面上挂着的（有订阅者）都保留 —— 淘汰它们会丢内容或喂错实例。
 */
function trimStores(keep: string): void {
  if (stores.size <= STORE_LIMIT) {
    return;
  }
  const idle: string[] = [];
  stores.forEach((store: StreamingStore, key: string) => {
    if (key !== keep && !store.attached() && store.getSnapshot() === '') {
      idle.push(key);
    }
  });
  for (let i = 0; i < idle.length; i += 1) {
    if (stores.size <= STORE_LIMIT) {
      break;
    }
    stores.delete(idle[i]);
  }
}

export function streamingStoreFor(sessionId: string): StreamingStore {
  const hit: StreamingStore | undefined = stores.get(sessionId);
  if (hit !== undefined) {
    // 命中即提升为最近使用（Map 保持插入序，删了再插回到队尾）。
    stores.delete(sessionId);
    stores.set(sessionId, hit);
    return hit;
  }
  const store: StreamingStore = new StreamingStore(sessionId);
  stores.set(sessionId, store);
  trimStores(sessionId);
  return store;
}

export function feedStreamingStores(event: string, data?: StreamingFrame): void {
  if (event === 'hello') {
    stores.forEach((store: StreamingStore) => {
      store.feed('hello');
    });
    return;
  }
  if (event !== 'stream') {
    return;
  }
  const sessionId = data === undefined ? undefined : data.sessionId;
  if (typeof sessionId !== 'string' || data === undefined ||
    typeof data.attemptId !== 'string') {
    return;
  }
  streamingStoreFor(sessionId).feed(event, data);
}

/**
 * 把 TeamStore feed 的原始负载解析成 `StreamingFrame`（RN 在 Chat.tsx 里用
 * `data as {...}` 直接断言；ArkTS 侧按字段类型收窄）。缺字段 = `undefined`。
 */
export function streamingFrameOf(data: Object | undefined): StreamingFrame | undefined {
  if (data === undefined) {
    return undefined;
  }
  const record = asRecord(data);
  const frame = new StreamingFrame();
  const sessionId = at(record, 'sessionId');
  if (typeof sessionId === 'string') {
    frame.sessionId = sessionId;
  }
  const attemptId = at(record, 'attemptId');
  if (typeof attemptId === 'string') {
    frame.attemptId = attemptId;
  }
  const phase = at(record, 'phase');
  if (typeof phase === 'string') {
    frame.phase = phase;
  }
  const text = at(record, 'text');
  if (typeof text === 'string') {
    frame.text = text;
  }
  return frame;
}
