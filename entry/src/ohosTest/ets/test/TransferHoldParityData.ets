// 由 `tools/parity/gen-transfer-hold-parity.mjs` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 `tools/parity/transfer-hold-parity.json`。

export class TransferHoldCase {
  name: string = '';
  listeners: number = 0;
  ops: string[] = [];
  hasSeq: boolean[] = [];
  idleOrder: string[] = [];
  idleTriggers: number = 0;
}

export const TRANSFER_HOLD_CASES: TransferHoldCase[] = [
  { name: "singleHold", listeners: 1, ops: ["acquire", "hasList", "release:0", "hasList"], hasSeq: [true, false], idleOrder: ["L0"], idleTriggers: 1 },
  { name: "idempotentRelease", listeners: 1, ops: ["acquire", "release:0", "release:0", "hasList"], hasSeq: [false], idleOrder: ["L0"], idleTriggers: 1 },
  { name: "twoHolds", listeners: 1, ops: ["acquire", "acquire", "hasList", "release:0", "hasList", "release:1", "hasList"], hasSeq: [true, true, false], idleOrder: ["L0"], idleTriggers: 1 },
  { name: "concurrentMulti", listeners: 1, ops: ["acquire", "acquire", "acquire", "release:0", "hasList", "release:1", "hasList", "release:2", "hasList"], hasSeq: [true, true, false], idleOrder: ["L0"], idleTriggers: 1 },
  { name: "listenerOrder", listeners: 2, ops: ["acquire", "release:0"], hasSeq: [], idleOrder: ["L0", "L1"], idleTriggers: 1 },
  { name: "noListener", listeners: 0, ops: ["acquire", "release:0", "hasList"], hasSeq: [false], idleOrder: [], idleTriggers: 0 },
];
