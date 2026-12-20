// 传输保持（C-15）—— 与上游 `mobile/src/team/transfer-hold.ts` 同语义。
//
// 目的：退后台 / 断链时若有**在飞的分块下载 / 上传**，不要立刻关掉中继链路，
// 等这些传输结束或失败（持有数归零）再关；归零那一刻通知 `onTransferHoldsIdle`
// 的监听者重新执行关闭。
//
// 语义逐条对齐上游：
// - `hasActiveTransferHolds()`：当前持有数 > 0；
// - `onTransferHoldsIdle(listener)`：登记空闲回调，返回取消订阅函数（等同上游 `Set.delete`）；
// - `acquireTransferHold()`：持有 +1，返回**幂等**释放函数（重复调用只生效一次）；
//   释放把持有数归零时，按登记顺序回调所有监听者（用快照遍历，回调里增删监听者安全）。
//
// 与上游的唯一实现差异：上游用 `Set<() => void>`，这里用数组 + `indexOf/splice`
// （ArkTS 对函数当 `Set` 元素的相等性判定不如引用数组可靠），行为等价。

let activeTransferHolds: number = 0;
const transferIdleListeners: Array<() => void> = [];

/** 是否有在飞的传输持有。 */
export function hasActiveTransferHolds(): boolean {
  return activeTransferHolds > 0;
}

/** 登记「传输全部结束」的空闲回调，返回取消订阅函数。 */
export function onTransferHoldsIdle(listener: () => void): () => void {
  transferIdleListeners.push(listener);
  return (): void => {
    const index = transferIdleListeners.indexOf(listener);
    if (index >= 0) {
      transferIdleListeners.splice(index, 1);
    }
  };
}

/**
 * 获取一个传输持有，返回释放函数（幂等）。
 * 释放把持有数归零时，按登记顺序触发所有空闲回调。
 */
export function acquireTransferHold(): () => void {
  activeTransferHolds += 1;
  let released: boolean = false;
  return (): void => {
    if (released) {
      return;
    }
    released = true;
    activeTransferHolds = Math.max(0, activeTransferHolds - 1);
    if (activeTransferHolds === 0) {
      // 快照后遍历：回调里增删监听者不会打乱本次遍历（对齐上游 `[...listeners]`）。
      const snapshot: Array<() => void> = transferIdleListeners.slice();
      for (let i = 0; i < snapshot.length; i += 1) {
        snapshot[i]();
      }
    }
  };
}
