// 回补窗口缓冲（E-11）—— 对齐上游 `mobile/src/team/link.ts:512-684` 的
// `catchingUp` / `bufferedLiveNotices` 语义（以及 `team/notices.ts` 的游标去重口径）。
//
// 上游在 hello / notices 握手期间把 live `notice` 事件推进 `bufferedLiveNotices`；
// 回补答案到达后**先按序投递回补条目、再按到达顺序 drain 缓冲**，每条都过
// `acceptLive`（游标去重）后投递；握手失败时同样 drain 一次。窗口内不丢、不乱序、不重复。
//
// 本类把这层从 `link.ts` 闭包里抽成可测的纯结构：
// - `openWindow()` / `closeWindow()`：进入 / 离开回补窗口；
// - `admit(item)`：窗口内入队并返回 true（调用方**不要**立刻投递）；窗口外返回 false（直通）；
// - `drain(keyOf)`：按 FIFO 出队，用 `keyOf` 取去重键，**保留首次出现**、丢弃重复，
//   再清空队列。
//
// 去重键沿用现有机制（`NoticeCenter` 的 `deliveredKeys` / 上游 `acceptLive` 的 seq 水位），
// 这里只做窗口内的「先入先出 + 同键只留一次」；跨窗口的重复由 `NoticeCenter.handle` 的
// `deliveredKeys` 兜底。

export class NoticeBuffer<T> {
  private open: boolean = false;
  private queue: T[] = [];

  openWindow(): void {
    this.open = true;
  }

  closeWindow(): void {
    this.open = false;
  }

  isOpen(): boolean {
    return this.open;
  }

  /**
   * 窗口内：入队，返回 true（调用方跳过即时投递）；窗口外：返回 false（调用方直通投递）。
   */
  admit(item: T): boolean {
    if (!this.open) {
      return false;
    }
    this.queue.push(item);
    return true;
  }

  /**
   * 按到达顺序 drain；`keyOf` 取去重键，同键只保留首次出现。drain 后清空队列。
   */
  drain(keyOf: (item: T) => string): T[] {
    const out: T[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < this.queue.length; i += 1) {
      const item = this.queue[i];
      const key = keyOf(item);
      if (seen.has(key)) {
        continue;
      }
      seen.add(key);
      out.push(item);
    }
    this.queue = [];
    return out;
  }

  /** 窗口内当前待投递条目数（诊断/测试用）。 */
  pending(): number {
    return this.queue.length;
  }

  clear(): void {
    this.queue = [];
    this.open = false;
  }
}
