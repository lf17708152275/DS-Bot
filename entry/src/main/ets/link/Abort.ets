/**
 * 轻量 AbortSignal 替身（L1）。
 *
 * ArkTS 没有 DOM AbortSignal，v0.4.12 里三处取消原语共用这一个类：
 * - `RpcClient.rpc/rpcBinary` 的 `options.signal`（单次调用中止，RN rpc-client 的
 *   `{ signal }`）；
 * - `openLink` 的 `OpenLinkOptions.signal`（新拨号接管时立刻中止旧拨号，RN
 *   connection.ts）；
 * - Cloud 认证 fetch 的上游 signal（T034 接入时使用）。
 *
 * 语义对齐 DOM AbortSignal 的最小子集：`aborted` 只能从 false 翻 true，
 * `abort()` 后新增的 listener 不再触发。
 */

export type LinkAbortListener = () => void;

export class LinkAbortSignal {
  private readonly listeners: Set<LinkAbortListener> = new Set<LinkAbortListener>();
  aborted: boolean = false;

  addEventListener(handler: LinkAbortListener): void {
    if (this.aborted) {
      return;
    }
    this.listeners.add(handler);
  }

  removeEventListener(handler: LinkAbortListener): void {
    this.listeners.delete(handler);
  }

  abort(): void {
    if (this.aborted) {
      return;
    }
    this.aborted = true;
    const snapshot: LinkAbortListener[] = [];
    this.listeners.forEach((handler: LinkAbortListener) => {
      snapshot.push(handler);
    });
    this.listeners.clear();
    for (let i = 0; i < snapshot.length; i += 1) {
      snapshot[i]();
    }
  }
}
