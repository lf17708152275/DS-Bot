// 由 `tools/parity/gen-notice-buffer-parity.mjs` 生成。
// **不要手改**：唯一来源是 `tools/parity/notice-buffer-parity.json`。
// 参考模型逐语句对照上游 `team/link.ts` 的 catchingUp / bufferedLiveNotices 逻辑。

export class NoticeBufferCase {
  name: string = '';
  ops: string[] = [];
  expected: string[] = [];
}

export const NOTICE_BUFFER_CASES: NoticeBufferCase[] = [
  { name: "windowOrder", ops: ["open", "admit:a", "admit:b", "admit:c", "drain"], expected: ["a", "b", "c"] },
  { name: "dedupInWindow", ops: ["open", "admit:a", "admit:b", "admit:a", "admit:c", "drain"], expected: ["a", "b", "c"] },
  { name: "passThroughClosed", ops: ["admit:x", "admit:y"], expected: ["x", "y"] },
  { name: "mixed", ops: ["admit:a", "open", "admit:b", "admit:c", "admit:b", "drain"], expected: ["a", "b", "c"] },
  { name: "crossWindowDedup", ops: ["open", "admit:a", "drain", "open", "admit:a", "drain"], expected: ["a"] },
  { name: "drainTwiceEmpty", ops: ["open", "admit:a", "drain", "drain"], expected: ["a"] },
  { name: "twoWindowsSeparate", ops: ["open", "admit:a", "close", "admit:b", "open", "admit:c", "drain", "drain"], expected: ["b", "a", "c"] },
];
