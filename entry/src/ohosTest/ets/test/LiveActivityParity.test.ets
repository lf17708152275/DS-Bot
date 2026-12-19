// J-01 / T014 对拍：锁屏实况归约 `data/LiveActivity.ets` ↔ RN v0.4.14 `team/live-activity.ts`。
//
// 期望值由 `tools/parity/gen-live-activity-parity.mjs` 在 Node 24 里**真实跑上游源码**
// 生成（`tools/parity/live-activity-parity.json` → `LiveActivityParityData.ets`），
// 本文件只负责把同一份场景还原成 ArkTS `TeamState` 并逐字段比对：
//   四态、settle 15s、单实况（badge / 只保留一条）、等待分组、steps≤4 / 同阶段去重、
//   切发言人不清零 roundSince、activity 兜底、前台不弹自己的结算。

import { describe, it, expect } from '@ohos/hypium';
import {
  AvatarInfo, Bot, BotBlocked, BotTask, Inbox, InboxItem, Room, TeamState,
  WorkBot, WorkRoom, WorkState
} from '../../../main/ets/data/Models';
import {
  emptyLiveSnapshot, LiveChatTarget, LiveKind, LiveOptions, LivePayload, LivePrefs,
  LiveResult, LiveSettle, LiveSnapshot, LiveTarget, LIVE_SETTLE_MS, LiveStage,
  reduceLiveActivity
} from '../../../main/ets/data/LiveActivity';
import {
  LIVE_EXPECTS, LIVE_SCENES, LIVE_SETTLE_MS_EXPECTED, LiveExpect, LiveScene,
  LiveSceneBot, LiveSceneInbox, LiveSceneMember, LiveScenePrev, LiveSceneRoom,
  LiveSceneRoomWork, LiveSceneTask, LiveSceneTurn, LiveSceneWorkBot
} from './LiveActivityParityData';

function botOf(seed: LiveSceneBot, tasks: LiveSceneTask[]): Bot {
  const bot = new Bot();
  bot.id = seed.id;
  bot.name = seed.name;
  if (seed.color.length > 0) {
    bot.color = seed.color;
  }
  if (seed.shape.length > 0) {
    const avatar = new AvatarInfo();
    avatar.shape = seed.shape;
    bot.avatar = avatar;
  }
  if (seed.sessionId.length > 0) {
    bot.sessionId = seed.sessionId;
  }
  if (seed.latestTurn >= 0) {
    bot.latestTurn = seed.latestTurn;
  }
  if (seed.preview.length > 0) {
    bot.preview = seed.preview;
  }
  if (seed.blockedCode.length > 0 || seed.blockedRoomId.length > 0) {
    const blocked = new BotBlocked();
    blocked.code = seed.blockedCode;
    if (seed.blockedRoomId.length > 0) {
      blocked.roomId = seed.blockedRoomId;
    }
    bot.blocked = blocked;
  }
  for (let i = 0; i < tasks.length; i += 1) {
    const task = tasks[i];
    if (task.botId !== seed.id) {
      continue;
    }
    const entry = new BotTask();
    entry.id = task.id;
    entry.status = task.status;
    entry.title = task.title;
    entry.error = task.error;
    entry.startedAt = task.startedAt;
    entry.updatedAt = task.updatedAt;
    entry.endedAt = task.endedAt;
    if (task.roomId.length > 0) {
      entry.roomId = task.roomId;
    }
    entry.sessionId = task.sessionId;
    bot.tasks.push(entry);
  }
  return bot;
}

function roomOf(seed: LiveSceneRoom): Room {
  const room = new Room();
  room.id = seed.id;
  room.name = seed.name;
  room.named = seed.named;
  if (seed.sessionId.length > 0) {
    room.sessionId = seed.sessionId;
  }
  if (seed.preview.length > 0) {
    room.preview = seed.preview;
  }
  return room;
}

function workBotOf(seed: LiveSceneWorkBot): WorkBot {
  const work = new WorkBot();
  work.roomId = seed.roomId;
  work.since = seed.since;
  work.tool = seed.tool;
  work.said = seed.said;
  work.switching = seed.switching;
  return work;
}

function workRoomOf(seed: LiveSceneMember): WorkRoom {
  const work = new WorkRoom();
  work.botId = seed.botId;
  work.since = seed.since;
  work.speaking = seed.speaking;
  work.tool = seed.tool;
  work.said = seed.said;
  return work;
}

function inboxItemOf(seed: LiveSceneInbox): InboxItem {
  const item = new InboxItem();
  item.id = seed.id;
  item.kind = seed.kind;
  item.group = seed.group;
  item.at = seed.at;
  if (seed.botId.length > 0) {
    item.botId = seed.botId;
  }
  if (seed.roomId.length > 0) {
    item.roomId = seed.roomId;
  }
  if (seed.sessionId.length > 0) {
    item.sessionId = seed.sessionId;
  }
  return item;
}

function targetOf(seed: LiveScenePrev): LiveTarget {
  const target = new LiveTarget();
  target.key = seed.key;
  target.targetKind = seed.targetKind;
  target.targetId = seed.targetId;
  target.name = seed.name;
  target.character = seed.character;
  target.sinceMs = seed.sinceMs;
  if (seed.roundSinceMs >= 0) {
    target.roundSinceMs = seed.roundSinceMs;
  }
  target.stage = seed.stage;
  target.steps = seed.stepsCsv.length === 0 ? [] : seed.stepsCsv.split(',');
  return target;
}

function teamOf(scene: LiveScene): TeamState | undefined {
  if (scene.noTeam) {
    return undefined;
  }
  const team = new TeamState();
  for (let i = 0; i < scene.bots.length; i += 1) {
    team.bots.push(botOf(scene.bots[i], scene.tasks));
  }
  const rooms: Room[] = [];
  for (let i = 0; i < scene.rooms.length; i += 1) {
    rooms.push(roomOf(scene.rooms[i]));
  }
  team.rooms = rooms;

  const work = new WorkState();
  for (let i = 0; i < scene.workBots.length; i += 1) {
    work.bots.set(scene.workBots[i].botId, workBotOf(scene.workBots[i]));
  }
  for (let i = 0; i < scene.roomWorks.length; i += 1) {
    const seed: LiveSceneRoomWork = scene.roomWorks[i];
    const list: WorkRoom[] = [];
    for (let j = 0; j < seed.members.length; j += 1) {
      list.push(workRoomOf(seed.members[j]));
    }
    work.rooms.set(seed.roomId, list);
  }
  for (let i = 0; i < scene.turns.length; i += 1) {
    const turn: LiveSceneTurn = scene.turns[i];
    work.turns.set(turn.key, turn.at);
  }
  team.work = work;

  if (scene.activities.length > 0) {
    const activity = new Map<string, string>();
    for (let i = 0; i < scene.activities.length; i += 1) {
      activity.set(scene.activities[i].botId, scene.activities[i].word);
    }
    team.activity = activity;
  }
  // 必须始终带 inbox 块（哪怕为空），与生成器 `toUpstreamTeam` 的
  // `inbox: { items: scene.inbox }` 一致：上游 `pendingItemsOf` 只要看到 inbox
  // 就听 host（空即空），不会再走 `fromTeam` 的旧 host 拼装；否则 blocked Bot
  // 会经 `fromTeam` 变成 fix 待办，把 settle-failed 误判成 waiting（X1 修复）。
  const inbox = new Inbox();
  for (let i = 0; i < scene.inbox.length; i += 1) {
    inbox.items.push(inboxItemOf(scene.inbox[i]));
  }
  team.inbox = inbox;
  return team;
}

function prevOf(scene: LiveScene): LiveSnapshot {
  const snapshot = new LiveSnapshot();
  for (let i = 0; i < scene.prev.length; i += 1) {
    snapshot.tracked.push(targetOf(scene.prev[i]));
  }
  if (scene.hasSettle) {
    const settle = new LiveSettle();
    settle.kind = scene.settle.kind;
    settle.targetKey = scene.settle.targetKey;
    settle.targetKind = scene.settle.targetKind;
    settle.targetId = scene.settle.targetId;
    settle.title = scene.settle.title;
    settle.character = scene.settle.character;
    settle.detailText = scene.settle.detailText;
    settle.publicText = scene.settle.publicText;
    settle.untilMs = scene.settle.untilMs;
    snapshot.settle = settle;
  }
  return snapshot;
}

function optionsOf(scene: LiveScene): LiveOptions {
  const options = new LiveOptions();
  options.hostId = scene.hostId;
  const prefs = new LivePrefs();
  prefs.enabled = scene.enabled;
  prefs.liveActivity = scene.liveActivity;
  prefs.preview = scene.preview;
  options.prefs = prefs;
  options.locale = scene.locale;
  options.isForeground = scene.isForeground;
  if (scene.activeChatKind.length > 0) {
    const chat = new LiveChatTarget();
    chat.kind = scene.activeChatKind;
    chat.id = scene.activeChatId;
    options.activeChat = chat;
  }
  options.prev = prevOf(scene);
  options.nowMs = scene.nowMs;
  return options;
}

function csvSteps(payload: LivePayload): string {
  return payload.steps.join(',');
}

function csvWaitKinds(payload: LivePayload): string {
  const parts: string[] = [];
  for (let i = 0; i < payload.waitGroups.length; i += 1) {
    parts.push(payload.waitGroups[i].kind);
  }
  return parts.join(',');
}

function csvWaitCounts(payload: LivePayload): string {
  const parts: string[] = [];
  for (let i = 0; i < payload.waitGroups.length; i += 1) {
    parts.push(`${payload.waitGroups[i].count}`);
  }
  return parts.join(',');
}

function assertResult(scene: LiveScene, expected: LiveExpect): void {
  const result: LiveResult = reduceLiveActivity(teamOf(scene), optionsOf(scene));
  const payload = result.payload;
  expect(payload.active).assertEqual(expected.active);
  expect(payload.enabled).assertEqual(expected.enabled);
  expect(payload.kind).assertEqual(expected.kind);
  expect(payload.title).assertEqual(expected.title);
  expect(payload.badgeCount).assertEqual(expected.badgeCount);
  expect(payload.stage).assertEqual(expected.stage);
  expect(csvSteps(payload)).assertEqual(expected.stepsCsv);
  expect(csvWaitKinds(payload)).assertEqual(expected.waitKindsCsv);
  expect(csvWaitCounts(payload)).assertEqual(expected.waitCountsCsv);
  expect(result.settleDelayMs).assertEqual(expected.settleDelayMs);
  expect(payload.text).assertEqual(expected.text);
  const settleKind = result.snapshot.settle === undefined ? '' : result.snapshot.settle.kind;
  expect(settleKind).assertEqual(expected.settleKind);
}

export default function liveActivityParityTest(): void {
  describe('LiveActivityParity', () => {
    it('settleWindowIsFifteenSeconds', 0, () => {
      expect(LIVE_SETTLE_MS).assertEqual(15000);
      expect(LIVE_SETTLE_MS_EXPECTED).assertEqual(15000);
    });

    it('scenesMatchRn', 0, () => {
      expect(LIVE_SCENES.length).assertEqual(LIVE_EXPECTS.length);
      for (let i = 0; i < LIVE_SCENES.length; i += 1) {
        assertResult(LIVE_SCENES[i], LIVE_EXPECTS[i]);
      }
    });

    it('oneLiveActivityAtATime', 0, () => {
      // 「只保留一条实况」：呈现层只有一条（payload 单一对象）；snapshot.tracked 可以有多条
      // （上游 `nextSnapshot.tracked = activeEntries.map(...)`，用于下一回合 steps 追踪），
      // 也可能为空（等待态只出 payload、不产生 tracked）。唯一硬约束：结算态与追踪态互斥。
      for (let i = 0; i < LIVE_SCENES.length; i += 1) {
        const result = reduceLiveActivity(teamOf(LIVE_SCENES[i]), optionsOf(LIVE_SCENES[i]));
        const hasSettle = result.snapshot.settle !== undefined;
        const hasTracked = result.snapshot.tracked.length > 0;
        expect(hasSettle && hasTracked).assertFalse();
      }
    });

    it('prefsOffProducesNothing', 0, () => {
      const options = new LiveOptions();
      options.prefs.enabled = false;
      options.nowMs = 1000;
      const result = reduceLiveActivity(undefined, options);
      expect(result.payload.enabled).assertFalse();
      expect(result.payload.active).assertFalse();
      expect(result.snapshot.tracked.length).assertEqual(0);
    });

    it('snapshotCoreHelpers', 0, () => {
      const empty = emptyLiveSnapshot();
      expect(empty.tracked.length).assertEqual(0);
      expect(empty.settle === undefined).assertTrue();
      // 常量与阶段名与上游字面量一致。
      expect(LiveKind.RUNNING).assertEqual('running');
      expect(LiveKind.WAITING).assertEqual('waiting');
      expect(LiveStage.COMMAND).assertEqual('command');
    });
  });
}
