// D-103 回归：`mergeTeamState` 的 live 字段必须「整块替换」，否则 Bot 干完活后
// 会话页的「工作中」状态不会消失（旧 activity / botTails / work 键被永久保留）。
//
// 期望值由 `tools/parity/gen-merge-parity.mjs` 在 Node 24 下**直跑上游**
// `mobile/src/team/mark-state.ts:mergeTeamState` 生成，产物 `MergeParityData.ets`
// 是唯一期望值来源（请勿手改）。
import { describe, it, expect } from '@ohos/hypium';
import { mergeTeamState } from '../../../main/ets/data/Merge';
import { BotTail, TeamState, WorkBot, WorkState } from '../../../main/ets/data/Models';
import { MERGE_PARITY_JSON } from './MergeParityData';

class RawTail {
  lastAt: number = 0;
  preview: string = '';
}

class RawWorkBot {
  sessionId: string = '';
  since: number = 0;
  roomId: string = '';
}

class RawCase {
  name: string = '';
  unchanged: boolean = false;
  activityKeys: string[] = [];
  tailKeys: string[] = [];
  workBotKeys: string[] = [];
}

function recOf(value: Object | undefined): Record<string, Object> {
  return value === undefined ? {} : value as Record<string, Object>;
}

/** Map 的 key 列表（`Object.keys(Map)` 恒为空，必须走 forEach）。 */
function keysOf(value: Object | undefined): string[] {
  const out: string[] = [];
  if (value === undefined) {
    return out;
  }
  if (value instanceof Map) {
    (value as Map<string, Object>).forEach((_item: Object, key: string) => {
      out.push(key);
    });
    return out;
  }
  const keys = Object.keys(recOf(value));
  for (let i = 0; i < keys.length; i += 1) {
    out.push(keys[i]);
  }
  return out;
}

/** 由 JSON 的 `prev` 构造上一份 TeamState（只填本用例关心的三块）。 */
function prevStateOf(raw: Record<string, Object>): TeamState {
  const state = new TeamState();
  const activity = new Map<string, string>();
  const rawActivity = recOf(raw['activity']);
  const activityKeys = Object.keys(rawActivity);
  for (let i = 0; i < activityKeys.length; i += 1) {
    activity.set(activityKeys[i], String(rawActivity[activityKeys[i]]));
  }
  state.activity = activity;
  const tails = new Map<string, BotTail>();
  const rawTails = recOf(raw['botTails']);
  const tailKeys = Object.keys(rawTails);
  for (let i = 0; i < tailKeys.length; i += 1) {
    const entry = recOf(rawTails[tailKeys[i]]);
    const tail = new BotTail();
    tail.lastAt = Number(entry['lastAt']);
    tail.preview = String(entry['preview']);
    tails.set(tailKeys[i], tail);
  }
  state.botTails = tails;
  const work = new WorkState();
  const rawWork = recOf(raw['work']);
  const rawBots = recOf(rawWork['bots']);
  const botKeys = Object.keys(rawBots);
  for (let i = 0; i < botKeys.length; i += 1) {
    const entry = recOf(rawBots[botKeys[i]]);
    const item = new WorkBot();
    item.since = Number(entry['since']);
    item.roomId = entry['roomId'] === undefined ? '' : String(entry['roomId']);
    work.bots.set(botKeys[i], item);
  }
  state.work = work;
  return state;
}

/** 由 JSON 的 `next` 构造增量 TeamState（只填出现的字段）。 */
function nextStateOf(raw: Record<string, Object>): TeamState {
  const state = new TeamState();
  state.revision = Number(raw['revision']);
  state.unchanged = raw['unchanged'] === true;
  if (raw['activity'] !== undefined) {
    const activity = new Map<string, string>();
    const rawActivity = recOf(raw['activity']);
    const keys = Object.keys(rawActivity);
    for (let i = 0; i < keys.length; i += 1) {
      activity.set(keys[i], String(rawActivity[keys[i]]));
    }
    state.activity = activity;
  }
  if (raw['botTails'] !== undefined) {
    const tails = new Map<string, BotTail>();
    const rawTails = recOf(raw['botTails']);
    const keys = Object.keys(rawTails);
    for (let i = 0; i < keys.length; i += 1) {
      const entry = recOf(rawTails[keys[i]]);
      const tail = new BotTail();
      tail.lastAt = Number(entry['lastAt']);
      tail.preview = String(entry['preview']);
      tails.set(keys[i], tail);
    }
    state.botTails = tails;
  }
  if (raw['work'] !== undefined) {
    const work = new WorkState();
    const rawWork = recOf(raw['work']);
    const rawBots = recOf(rawWork['bots']);
    const keys = Object.keys(rawBots);
    for (let i = 0; i < keys.length; i += 1) {
      const entry = recOf(rawBots[keys[i]]);
      const item = new WorkBot();
      item.since = Number(entry['since']);
      item.roomId = entry['roomId'] === undefined ? '' : String(entry['roomId']);
      work.bots.set(keys[i], item);
    }
    state.work = work;
  }
  return state;
}

function casesOf(): RawCase[] {
  const parsed = JSON.parse(MERGE_PARITY_JSON) as Record<string, Object>;
  const rawCases = parsed['cases'] as Object[];
  const out: RawCase[] = [];
  for (let i = 0; i < rawCases.length; i += 1) {
    const entry = recOf(rawCases[i]);
    const item = new RawCase();
    item.name = String(entry['name']);
    const expectRec = recOf(entry['expect']);
    const activityExpected = expectRec['activityKeys'];
    if (activityExpected !== undefined) {
      item.activityKeys = activityExpected as string[];
    }
    const tailExpected = expectRec['tailKeys'];
    if (tailExpected !== undefined) {
      item.tailKeys = tailExpected as string[];
    }
    const workExpected = expectRec['workBotKeys'];
    if (workExpected !== undefined) {
      item.workBotKeys = workExpected as string[];
    }
    out.push(item);
  }
  return out;
}

function rawCases(): Record<string, Object>[] {
  const parsed = JSON.parse(MERGE_PARITY_JSON) as Record<string, Object>;
  const list = parsed['cases'] as Object[];
  const out: Record<string, Object>[] = [];
  for (let i = 0; i < list.length; i += 1) {
    out.push(recOf(list[i]));
  }
  return out;
}

export default function mergeParityTest() {
  describe('MergeParity', () => {
    it('liveFieldsReplaceWholesale', 0, () => {
      const raws = rawCases();
      const expects = casesOf();
      expect(raws.length).assertEqual(expects.length);
      for (let i = 0; i < raws.length; i += 1) {
        const raw = raws[i];
        const meta = expects[i];
        const prev = prevStateOf(recOf(raw['prev']));
        const next = nextStateOf(recOf(raw['next']));
        const merged = mergeTeamState(prev, next);
        if (meta.activityKeys.length > 0 || meta.name === 'fullReplaces') {
          expect(keysOf(merged.activity).join(',')).assertEqual(meta.activityKeys.join(','));
        }
        if (meta.tailKeys.length > 0 || meta.name === 'fullReplaces') {
          expect(keysOf(merged.botTails).join(',')).assertEqual(meta.tailKeys.join(','));
        }
        if (meta.workBotKeys.length > 0 || meta.name === 'workCleared') {
          const work = merged.work;
          const bots: Map<string, WorkBot> = work === undefined ? new Map<string, WorkBot>() : work.bots;
          expect(keysOf(bots).join(',')).assertEqual(meta.workBotKeys.join(','));
        }
      }
    });

    it('workingActivityClearsWhenWorkEnds', 0, () => {
      // 直接复现用户报的现象：live 轮询里 activity 不再含该 Bot → 合并后必须没有该键。
      const prev = new TeamState();
      const activity = new Map<string, string>();
      activity.set('chief', 'working');
      prev.activity = activity;
      const next = new TeamState();
      next.revision = 10;
      next.unchanged = true;
      const tick = new Map<string, string>();
      tick.set('dsh', 'thinking');
      next.activity = tick;
      const merged = mergeTeamState(prev, next);
      const mergedActivity = merged.activity;
      expect(mergedActivity === undefined ? 0 : mergedActivity.has('chief') ? 1 : 0).assertEqual(0);
    });
  });
}
