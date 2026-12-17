// 按主机串行化的暂存发送（RN `mobile/src/screens/chat/staged-send.ts` v0.4.12，12 行全量）。
//
// 为什么串行：`stage-upload-*` 协议对同一主机的并发上传没有隔离保证（host 按到达
// 顺序写临时文件），两条消息的附件同时上传可能互相踩 `bot/conflict` 的续传偏移。
// 发送方把「带附件的发送」按主机排成一条队列：前一条 settle（成功或失败）后一条
// 才开始，无附件的纯文本发送不受影响（RN `Chat.tsx:665-673` 的分流）。
//
// RN 的 transfer-hold（`team/transfer-hold.ts`，上传期间推迟 RN 后台 60s 断链）
// 不移植：鸿蒙链路无后台断开逻辑（T026 决策，`data/api/FileApi.ets` 头注同款记录）。

const pendingByHost = new Map<string, Promise<void>>();

/**
 * RN `queueStagedSend(hostId, send)`：同一 host 的发送排成一条链，
 * 前一条失败也不断链（`.catch(() => {})` 吞掉再接下一条）；
 * 完成时只有链尾还是自己才清位（新一轮可能已经顶上）。
 */
export async function queueStagedSend(hostId: string, send: () => Promise<void>): Promise<void> {
  const previous: Promise<void> = pendingByHost.get(hostId) !== undefined
    ? pendingByHost.get(hostId) as Promise<void>
    : Promise.resolve();
  const pending: Promise<void> = previous.catch((): void => {}).then((): Promise<void> => send());
  pendingByHost.set(hostId, pending);
  try {
    await pending;
  } finally {
    if (pendingByHost.get(hostId) === pending) {
      pendingByHost.delete(hostId);
    }
  }
}
