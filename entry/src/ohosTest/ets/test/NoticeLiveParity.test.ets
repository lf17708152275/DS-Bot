// T045 / J-01 对拍：通知与实况共用同一归约（`data/LiveActivity.liveRefreshDelay` + `reduceLiveActivity`）。
//
// 期望值由 `tools/parity/gen-notice-live-parity.mjs` 直跑 RN v0.4.14
// `team/live-activity.ts` 生成；节流窗口的 800ms 取自上游 `background-task.ts`
// 的 `BG_LIVE_DEBOUNCE_MS`（再叠 FR-003 的 1s 最小间隔）。
//
// 覆盖：节流窗口、当前会话抑制（前台同会话不结算 / 别的会话照常）、总开关与实况开关
// 关闭 → 不出实况（含已有结算也不出）、后台同会话照常结算、无团队不出实况。

import { describe, it, expect } from '@ohos/hypium';
import { Bot, Inbox, TeamState, WorkBot, WorkState } from '../../../main/ets/data/Models';
import {
  LiveChatTarget, LiveOptions, LivePrefs, LiveSnapshot, LiveTarget, LIVE_DEBOUNCE_MS,
  LIVE_MIN_INTERVAL_MS, liveRefreshDelay, reduceLiveActivity
} from '../../../main/ets/data/LiveActivity';
import {
  NOTICE_LIVE_BG_DEBOUNCE_MS, NOTICE_LIVE_CASES, NOTICE_THROTTLE_CASES
} from './NoticeLiveParityData';

function runningTeam(): TeamState {
  const team = new TeamState();
  const bot = new Bot();
  bot.id = 'b1';
  bot.name = 'Coder';
  bot.sessionId = 's1';
  team.bots.push(bot);
  const work = new WorkState();
  const entry = new WorkBot();
  entry.since = 1000;
  entry.tool = 'search';
  entry.said = '';
  entry.switching = false;
  work.bots.set('b1', entry);
  team.work = work;
  team.inbox = new Inbox();
  return team;
}

function idleTeam(): TeamState {
  const team = new TeamState();
  const bot = new Bot();
  bot.id = 'b1';
  bot.name = 'Coder';
  bot.sessionId = 's1';
  team.bots.push(bot);
  team.work = new WorkState();
  team.inbox = new Inbox();
  return team;
}

function trackedPrev(): LiveSnapshot {
  const snapshot = new LiveSnapshot();
  const target = new LiveTarget();
  target.key = 'bot:b1';
  target.targetKind = 'bot';
  target.targetId = 'b1';
  target.name = 'Coder';
  target.character = 'bot';
  target.sinceMs = 1000;
  target.stage = 'working';
  snapshot.tracked.push(target);
  return snapshot;
}

export default function noticeLiveParityTest(): void {
  describe('NoticeLiveParity', () => {
    it('throttleWindowFollowsUpstreamDebounce', 0, () => {
      // 800ms 去抖来自上游 `BG_LIVE_DEBOUNCE_MS`，1s 最小间隔来自 FR-003。
      expect(LIVE_DEBOUNCE_MS).assertEqual(NOTICE_LIVE_BG_DEBOUNCE_MS);
      expect(LIVE_DEBOUNCE_MS).assertEqual(800);
      expect(LIVE_MIN_INTERVAL_MS).assertEqual(1000);
      for (let i = 0; i < NOTICE_THROTTLE_CASES.length; i += 1) {
        const testCase = NOTICE_THROTTLE_CASES[i];
        expect(liveRefreshDelay(testCase.elapsed)).assertEqual(testCase.expected);
      }
    });

    it('notificationAndLiveShareOneReduction', 0, () => {
      for (let i = 0; i < NOTICE_LIVE_CASES.length; i += 1) {
        const testCase = NOTICE_LIVE_CASES[i];
        const prefs = new LivePrefs();
        prefs.enabled = testCase.enabledPref;
        prefs.liveActivity = testCase.livePref;
        prefs.preview = testCase.previewPref;
        const options = new LiveOptions();
        options.prefs = prefs;
        options.locale = 'zh';
        options.isForeground = testCase.isForeground;
        if (testCase.chatKind.length > 0) {
          const active = new LiveChatTarget();
          active.kind = testCase.chatKind;
          active.id = testCase.chatId;
          options.activeChat = active;
        }
        options.prev = testCase.hasPrev ? trackedPrev() : undefined;
        options.nowMs = 100000;
        const team = testCase.hasTeam ? (testCase.hasPrev ? idleTeam() : runningTeam()) : undefined;
        const result = reduceLiveActivity(team, options);
        expect(result.payload.active).assertEqual(testCase.expectedActive);
        expect(result.payload.enabled).assertEqual(testCase.expectedEnabled);
        expect(result.settleDelayMs).assertEqual(testCase.expectedSettleDelayMs);
      }
    });

    it('masterSwitchOffNeverShowsLive', 0, () => {
      // 即使有正在跑的任务、且实况开关仍开着，总开关一关就不出实况。
      const prefs = new LivePrefs();
      prefs.enabled = false;
      prefs.liveActivity = true;
      prefs.preview = true;
      const options = new LiveOptions();
      options.prefs = prefs;
      options.locale = 'zh';
      options.isForeground = false;
      options.prev = trackedPrev();
      options.nowMs = 100000;
      const result = reduceLiveActivity(runningTeam(), options);
      expect(result.payload.enabled).assertFalse();
      expect(result.payload.active).assertFalse();
    });
  });
}
