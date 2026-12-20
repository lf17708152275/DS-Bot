// T-B05 对拍期望值生成器：聊天窗口 LRU（16 页）。
//
// 直跑上游 RN v0.4.14 `mobile/src/team/chat-cache.ts`（Node 24 原生剥类型）：
// - `createChatCache` 的 `keep` 序列 → 每个超限步被淘汰的键（淘汰顺序）+ 终态集合 + 容量；
// - `roomHeadPart` → 各种 cursor 折出的头部 part；
// - `canCarryBackfilledRoomHistory` → 归档分块能否带进 older。
//
// 注：上游 `get()` 只读不提升（写入才提升），本批鸿蒙实现 `get()` 命中即提升（真 LRU，
// 见台账 D-106）。淘汰顺序对拍只用 `keep` 序列 —— 这一档两边完全一致；命中提升在
// `ChatCacheParity.test.ets` 里用专门用例覆盖。
//
// 产出：`tools/parity/chat-cache-parity.json` + `entry/src/ohosTest/ets/test/ChatCacheParityData.ets`

import { DEFAULT_RN_ROOT, etsString, importUpstream, writeFileEnsured } from './lib/upstream.mjs';

const rnRoot = process.argv[2] ?? DEFAULT_RN_ROOT;
const jsonOut = process.argv[3] ?? 'tools/parity/chat-cache-parity.json';
const etsOut = process.argv[4] ?? 'entry/src/ohosTest/ets/test/ChatCacheParityData.ets';

const mod = await importUpstream(rnRoot, 'mobile/src/team/chat-cache.ts');
const { createChatCache, roomHeadPart, canCarryBackfilledRoomHistory } = mod;

// ---------------------------------------------------------------- LRU keep 序列

function replayKeeps(limit, keys) {
  const cache = createChatCache(limit);
  const universe = new Set(keys);
  const evicted = [];
  const present = () => {
    const out = [];
    universe.forEach(k => { if (cache.has(k)) out.push(k); });
    return out;
  };
  for (const key of keys) {
    const before = new Set(present());
    cache.keep(key, key, { page: key, older: [], cursor: null });
    const after = new Set(present());
    if (cache.size() > limit) throw new Error('upstream exceeded limit');
    for (const k of before) {
      if (!after.has(k)) { evicted.push(k); break; }
    }
  }
  return { evicted, finalPresent: present().sort(), size: cache.size() };
}

const keepSpecs = [
  { name: 'underLimitNoEvict', limit: 16, keys: ['a', 'b', 'c', 'd', 'e'] },
  { name: 'exactLimit', limit: 16, keys: Array.from({ length: 16 }, (_, i) => 'k' + i) },
  { name: 'oneOverEvictsOldest', limit: 16, keys: Array.from({ length: 17 }, (_, i) => 'k' + i) },
  { name: 'overflowSeveral', limit: 16, keys: Array.from({ length: 20 }, (_, i) => 'k' + i) },
  // 重写已存在键：删除再插回队尾，不额外淘汰。
  { name: 'rewritePromotesNoEvict', limit: 3, keys: ['a', 'b', 'c', 'a', 'd'] },
  { name: 'limitOne', limit: 1, keys: ['a', 'b', 'c'] },
  // ownerKey !== chatKey 被守卫拒绝：不写、不淘汰。
  { name: 'ownerMismatchRejected', limit: 2, skip: true, keys: ['a', 'b'] },
];

const keepCases = [];
for (const spec of keepSpecs) {
  if (spec.skip) {
    // 单独验证 keep 守卫：ownerKey 与 chatKey 不同 → 不入缓存。
    const cache = createChatCache(spec.limit);
    const okA = cache.keep('a', 'other', { page: 'a', older: [], cursor: null });
    const okB = cache.keep('b', 'b', { page: 'b', older: [], cursor: null });
    keepCases.push({
      name: spec.name, limit: spec.limit, keys: [], expectedEvicted: [],
      expectedSize: cache.size(), expectedPresent: cache.has('b') && okB ? ['b'] : [],
      expectKeepReturns: [okA, okB],
    });
    continue;
  }
  const r = replayKeeps(spec.limit, spec.keys);
  keepCases.push({
    name: spec.name, limit: spec.limit, keys: spec.keys,
    expectedEvicted: r.evicted, expectedSize: r.size, expectedPresent: r.finalPresent,
    expectKeepReturns: spec.keys.map(() => true),
  });
}

// ---------------------------------------------------------------- roomHeadPart

const headSpecs = [
  { name: 'nullTopsOut', cursor: null },
  { name: 'emptyObject', cursor: {} },
  { name: 'barePartZero', cursor: { part: 0 } },
  { name: 'barePartThree', cursor: { part: 3 } },
  { name: 'beforeSeqInsideHead', cursor: { part: 3, beforeSeq: 10 } },
  { name: 'beforeSeqNonIntFallsBack', cursor: { part: 3, beforeSeq: 'x' } },
  { name: 'partNonIntUndefined', cursor: { part: '2' } },
  { name: 'partFractionUndefined', cursor: { part: 2.5 } },
];

const headCases = headSpecs.map(spec => {
  const result = roomHeadPart(spec.cursor);
  return {
    name: spec.name,
    cursorKind: spec.cursor === null ? 'null' : 'obj',
    cursorJson: spec.cursor === null ? null : spec.cursor,
    expected: result === undefined ? -1 : result,
  };
});

// ---------------------------------------------------------------- canCarry

function carrySpecs() {
  return [
    {
      name: 'carriesArchivedIntoNewest',
      prev: { items: ['m1'], cursor: { part: 1 }, tip: { part: 3, sessionId: 's1' } },
      next: { items: ['m2'], cursor: { part: 2 }, tip: { part: 3, sessionId: 's1' } },
    },
    {
      name: 'carryFromNullCursor',
      prev: { items: ['m1'], cursor: null, tip: { part: 3, sessionId: 's1' } },
      next: { items: ['m2'], cursor: { part: 2 }, tip: { part: 3, sessionId: 's1' } },
    },
    {
      name: 'noItemsNoCarry',
      prev: { items: [], cursor: { part: 2 }, tip: { part: 3, sessionId: 's1' } },
      next: { items: ['m2'], cursor: { part: 2 }, tip: { part: 3, sessionId: 's1' } },
    },
    {
      name: 'beforeSeqPresentNoCarry',
      prev: { items: ['m1'], cursor: { part: 2 }, tip: { part: 3, sessionId: 's1' } },
      next: { items: ['m2'], cursor: { part: 2, beforeSeq: 5 }, tip: { part: 3, sessionId: 's1' } },
    },
    {
      name: 'sessionIdMismatchNoCarry',
      prev: { items: ['m1'], cursor: { part: 2 }, tip: { part: 3, sessionId: 's1' } },
      next: { items: ['m2'], cursor: { part: 2 }, tip: { part: 3, sessionId: 's2' } },
    },
    {
      name: 'tipPartMismatchNoCarry',
      prev: { items: ['m1'], cursor: { part: 2 }, tip: { part: 4, sessionId: 's1' } },
      next: { items: ['m2'], cursor: { part: 2 }, tip: { part: 3, sessionId: 's1' } },
    },
    {
      name: 'prevHeadAheadNoCarry',
      prev: { items: ['m1'], cursor: { part: 9 }, tip: { part: 3, sessionId: 's1' } },
      next: { items: ['m2'], cursor: { part: 2 }, tip: { part: 3, sessionId: 's1' } },
    },
  ];
}

const carryCases = carrySpecs().map(spec => ({
  name: spec.name,
  prevent: spec.prev,
  pnext: spec.next,
  expected: canCarryBackfilledRoomHistory(spec.prev, spec.next),
}));

// ---------------------------------------------------------------- 输出

const payload = {
  rnRoot,
  generatedBy: 'tools/parity/gen-chat-cache-parity.mjs',
  defaultLimit: 16,
  keepCases,
  headCases,
  carryCases,
};
writeFileEnsured(jsonOut, JSON.stringify(payload, null, 2) + '\n');

const q = etsString;
let ets = `// 由 \`tools/parity/gen-chat-cache-parity.mjs\` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 \`tools/parity/chat-cache-parity.json\`。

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
`;
for (const c of keepCases) {
  ets += `  { name: ${q(c.name)}, limit: ${c.limit}, keys: [${c.keys.map(q).join(', ')}], expectedEvicted: [${c.expectedEvicted.map(q).join(', ')}], expectedSize: ${c.expectedSize}, expectedPresent: [${c.expectedPresent.map(q).join(', ')}] },\n`;
}
ets += '];\n\n';

ets += 'export const ROOM_HEAD_CASES: RoomHeadCase[] = [\n';
for (const c of headCases) {
  ets += `  { name: ${q(c.name)}, cursorKind: ${q(c.cursorKind)}, cursorJson: ${q(JSON.stringify(c.cursorJson))}, expected: ${c.expected} },\n`;
}
ets += '];\n\n';

ets += 'export const CARRY_CASES: CarryCase[] = [\n';
for (const c of carryCases) {
  const p = c.prevent;
  const n = c.pnext;
  ets += `  { name: ${q(c.name)}, prevItems: ${p.items.length}, prevCursorJson: ${q(JSON.stringify(p.cursor))}, prevTipPart: ${p.tip.part}, prevTipSid: ${q(p.tip.sessionId)}, nextItems: ${n.items.length}, nextCursorJson: ${q(JSON.stringify(n.cursor))}, nextTipPart: ${n.tip.part}, nextTipSid: ${q(n.tip.sessionId)}, expected: ${c.expected} },\n`;
}
ets += '];\n';

writeFileEnsured(etsOut, ets);
process.stdout.write(`wrote ${jsonOut} and ${etsOut} (keep${keepCases.length} head${headCases.length} carry${carryCases.length})\n`);
