// 由 `tools/parity/gen-chat-cache-parity.mjs` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 `tools/parity/chat-cache-parity.json`。

export const CHAT_CACHE_DEFAULT_LIMIT: number = 16;

export class ChatCacheKeepCase {
  name: string = '';
  limit: number = 16;
  keys: string[] = [];
  expectedEvicted: string[] = [];
  expectedSize: number = 0;
  expectedPresent: string[] = [];
}

export class RoomHeadCase {
  name: string = '';
  cursorKind: string = 'obj';
  cursorJson: string = '{}';
  expected: number = -1;
}

export class CarryCase {
  name: string = '';
  prevItems: number = 0;
  prevCursorJson: string = '{}';
  prevTipPart: number = -1;
  prevTipSid: string = '';
  nextItems: number = 0;
  nextCursorJson: string = '{}';
  nextTipPart: number = -1;
  nextTipSid: string = '';
  expected: boolean = false;
}

export const CHAT_CACHE_KEEP_CASES: ChatCacheKeepCase[] = [
  { name: "underLimitNoEvict", limit: 16, keys: ["a", "b", "c", "d", "e"], expectedEvicted: [], expectedSize: 5, expectedPresent: ["a", "b", "c", "d", "e"] },
  { name: "exactLimit", limit: 16, keys: ["k0", "k1", "k2", "k3", "k4", "k5", "k6", "k7", "k8", "k9", "k10", "k11", "k12", "k13", "k14", "k15"], expectedEvicted: [], expectedSize: 16, expectedPresent: ["k0", "k1", "k10", "k11", "k12", "k13", "k14", "k15", "k2", "k3", "k4", "k5", "k6", "k7", "k8", "k9"] },
  { name: "oneOverEvictsOldest", limit: 16, keys: ["k0", "k1", "k2", "k3", "k4", "k5", "k6", "k7", "k8", "k9", "k10", "k11", "k12", "k13", "k14", "k15", "k16"], expectedEvicted: ["k0"], expectedSize: 16, expectedPresent: ["k1", "k10", "k11", "k12", "k13", "k14", "k15", "k16", "k2", "k3", "k4", "k5", "k6", "k7", "k8", "k9"] },
  { name: "overflowSeveral", limit: 16, keys: ["k0", "k1", "k2", "k3", "k4", "k5", "k6", "k7", "k8", "k9", "k10", "k11", "k12", "k13", "k14", "k15", "k16", "k17", "k18", "k19"], expectedEvicted: ["k0", "k1", "k2", "k3"], expectedSize: 16, expectedPresent: ["k10", "k11", "k12", "k13", "k14", "k15", "k16", "k17", "k18", "k19", "k4", "k5", "k6", "k7", "k8", "k9"] },
  { name: "rewritePromotesNoEvict", limit: 3, keys: ["a", "b", "c", "a", "d"], expectedEvicted: ["b"], expectedSize: 3, expectedPresent: ["a", "c", "d"] },
  { name: "limitOne", limit: 1, keys: ["a", "b", "c"], expectedEvicted: ["a", "b"], expectedSize: 1, expectedPresent: ["c"] },
  { name: "ownerMismatchRejected", limit: 2, keys: [], expectedEvicted: [], expectedSize: 1, expectedPresent: ["b"] },
];

export const ROOM_HEAD_CASES: RoomHeadCase[] = [
  { name: "nullTopsOut", cursorKind: "null", cursorJson: "null", expected: 0 },
  { name: "emptyObject", cursorKind: "obj", cursorJson: "{}", expected: -1 },
  { name: "barePartZero", cursorKind: "obj", cursorJson: "{\"part\":0}", expected: 1 },
  { name: "barePartThree", cursorKind: "obj", cursorJson: "{\"part\":3}", expected: 4 },
  { name: "beforeSeqInsideHead", cursorKind: "obj", cursorJson: "{\"part\":3,\"beforeSeq\":10}", expected: 3 },
  { name: "beforeSeqNonIntFallsBack", cursorKind: "obj", cursorJson: "{\"part\":3,\"beforeSeq\":\"x\"}", expected: 4 },
  { name: "partNonIntUndefined", cursorKind: "obj", cursorJson: "{\"part\":\"2\"}", expected: -1 },
  { name: "partFractionUndefined", cursorKind: "obj", cursorJson: "{\"part\":2.5}", expected: -1 },
];

export const CARRY_CASES: CarryCase[] = [
  { name: "carriesArchivedIntoNewest", prevItems: 1, prevCursorJson: "{\"part\":1}", prevTipPart: 3, prevTipSid: "s1", nextItems: 1, nextCursorJson: "{\"part\":2}", nextTipPart: 3, nextTipSid: "s1", expected: true },
  { name: "carryFromNullCursor", prevItems: 1, prevCursorJson: "null", prevTipPart: 3, prevTipSid: "s1", nextItems: 1, nextCursorJson: "{\"part\":2}", nextTipPart: 3, nextTipSid: "s1", expected: true },
  { name: "noItemsNoCarry", prevItems: 0, prevCursorJson: "{\"part\":2}", prevTipPart: 3, prevTipSid: "s1", nextItems: 1, nextCursorJson: "{\"part\":2}", nextTipPart: 3, nextTipSid: "s1", expected: false },
  { name: "beforeSeqPresentNoCarry", prevItems: 1, prevCursorJson: "{\"part\":2}", prevTipPart: 3, prevTipSid: "s1", nextItems: 1, nextCursorJson: "{\"part\":2,\"beforeSeq\":5}", nextTipPart: 3, nextTipSid: "s1", expected: false },
  { name: "sessionIdMismatchNoCarry", prevItems: 1, prevCursorJson: "{\"part\":2}", prevTipPart: 3, prevTipSid: "s1", nextItems: 1, nextCursorJson: "{\"part\":2}", nextTipPart: 3, nextTipSid: "s2", expected: false },
  { name: "tipPartMismatchNoCarry", prevItems: 1, prevCursorJson: "{\"part\":2}", prevTipPart: 4, prevTipSid: "s1", nextItems: 1, nextCursorJson: "{\"part\":2}", nextTipPart: 3, nextTipSid: "s1", expected: false },
  { name: "prevHeadAheadNoCarry", prevItems: 1, prevCursorJson: "{\"part\":9}", prevTipPart: 3, prevTipSid: "s1", nextItems: 1, nextCursorJson: "{\"part\":2}", nextTipPart: 3, nextTipSid: "s1", expected: false },
];
