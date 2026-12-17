// US2（敏感内容擦除 / 活动行稳定化）对拍单测（D-017 机制，T025）。
//
// 「对拍」= 同一条输入分别喂给 RN v0.4.12 与鸿蒙侧的实现，比对输出。期望值不是
// 手写的猜测，而是在 Node 24 里**真实跑 RN v0.4.12 源码**得到的：
//
//   node --experimental-strip-types gen-us2-t025-parity.mjs
//     // 输出 us2-t025-parity.json（本表唯一来源）
//     // sensitive-wipe.ts 剥掉 React Context/hook 尾巴后直跑
//     //   （只留 SensitiveWipeRegistry + createSensitiveWipeRegistry）；
//     // activity.ts / inline-views.ts 零剥离直跑（后者 import 全为 type-only）；
//     // viewReminderLabel 传真实 zh t()（setLang('zh') 锁定）。
//
// 覆盖：sensitive-wipe 注册表规则（注册计数、按注册顺序擦除、wipeAll 不清表、
// 重复触发重复擦除、同回调 Set 去重、反注册/幂等反注册、单卡回调抛错不阻塞
// 其余、擦除中反注册走快照、擦除中再注册下轮生效）；activity 稳定化 14 向量
// （空闲进入立即显示、退出宽限、空/不可见快照遇 null target no-op、同显示
// no-op、同显示复活 shownAt=now、同显示换 Bot 引用立即换 entry、保持期短语
// 挂起（同引用 / 同 id 新引用换 bot 保短语）、保持期满立即换、群发言人切换
// 立即换、不可见立即换、自定义 phraseHoldMs/exitGraceMs）；sameActivityDisplay
// 4 向量；shouldShowReconnectImmediately 8 组合；resolveHeaderBannerMode 5 分支；
// 常量表 5 项；inline-views 拆分（D-06：splitChatViews 8 视图向量 —— inline
// 配对 / settled view 行与 answer 回执抑制 / callId 单侧配对 / 尾卡跨会话去重 /
// 双侧 id 不一致绝不回退 callId、viewReminderLabel zh 锁定 4 向量、
// viewFocusKey 3 向量）。
//
// 对拍修正记录（本表暴露后已修的实现偏差）：
// - Activity.ets 保持期分支补 RN 的 bot 引用换新：RN 在同 id 新 Bot 对象到达时
//   用 `{ ...current, entry: { ...current.entry, bot: target.bot } }` 把新引用
//   换进保持中的快照（名字/头像保持新鲜、短语照旧），我方此前保留旧引用
//   （actHoldNewBotRef 向量暴露）。
//
// 已知等价差异（RN 行为记录在案、不进断言）：RN `entry/target: null` 与
// `swapAfterMs/hideAfterMs: null` → 我方 `undefined`（T019 哨兵适配）；RN 的
// no-op 分支原引用直返 `current`（target null / 同显示无更新），我方同样直返，
// 但保持期分支我方新建等值快照（字段断言，不断言引用身份）；React Context /
// hook（SensitiveWipeProvider/useSensitiveWipe）不移植（T021：ChatPage 持实例
// + 参数下发），注册表本体语义 1:1；inline-views 哨兵口径（T023）：RN
// `ShownView.id?: string` / `item.id?: string` 的 undefined ↔ 我方 `''`
//（「带 id」= 长度 > 0），对拍向量避开空串 id（真实数据不出现）；我方
// viewReminderLabel 硬编码 zh 文案与 'Bot' 回退（RN 传 translate，gen 侧锁
// setLang('zh') 真跑 t()）。

import { describe, it, expect } from '@ohos/hypium';
import { Bot, ShownView } from '../../../main/ets/data/Models';
import { SensitiveWipeRegistry } from '../../../main/ets/data/SensitiveWipe';
import { ChatViewEntry } from '../../../main/ets/data/Pending';
import {
  splitChatViews, viewReminderLabel, viewFocusKey, SplitRow, InlineViewMatch, ViewSplit
} from '../../../main/ets/data/InlineViews';
import {
  ACTION_ROW_HEIGHT, ACTIVITY_PHRASE_HOLD_MS, ACTIVITY_EXIT_GRACE_MS, ACTIVITY_FADE_MS,
  RECONNECT_BANNER_DELAY_MS, ActivityTarget, ActivitySnapshot, ActivityTransition,
  sameActivityDisplay, resolveActivityTransition, shouldShowReconnectImmediately,
  resolveHeaderBannerMode, BANNER_NONE, BANNER_AUTH_INLINE, BANNER_RECONNECTING_FLOAT
} from '../../../main/ets/data/Activity';

// ---------------------------------------------------------------- helpers

function actBot(id: string, name: string): Bot {
  const bot = new Bot();
  bot.id = id;
  bot.name = name;
  return bot;
}

function actTarget(bot: Bot, doing: string, state: string): ActivityTarget {
  const target = new ActivityTarget();
  target.bot = bot;
  target.doing = doing;
  target.state = state;
  return target;
}

function actSnap(entry: ActivityTarget | undefined, visible: boolean, shownAt: number): ActivitySnapshot {
  const snapshot = new ActivitySnapshot();
  snapshot.entry = entry;
  snapshot.visible = visible;
  snapshot.shownAt = shownAt;
  return snapshot;
}

/** gen: `serT` → `visible|botId|botName|doing|state|shownAt|swapAfterMs|hideAfterMs`。 */
function serT(t: ActivityTransition): string {
  const e = t.snapshot.entry;
  const botId = e === undefined ? 'null' : e.bot.id;
  const botName = e === undefined ? '' : e.bot.name;
  const doing = e === undefined ? '' : e.doing;
  const state = e === undefined ? '' : e.state;
  const swap = t.swapAfterMs === undefined ? 'null' : `${t.swapAfterMs}`;
  const hide = t.hideAfterMs === undefined ? 'null' : `${t.hideAfterMs}`;
  return `${t.snapshot.visible}|${botId}|${botName}|${doing}|${state}|${t.snapshot.shownAt}|${swap}|${hide}`;
}

/** gen: `serEntry` → `sessionId|view.id|view.callId`。 */
function serViewEntry(e: ChatViewEntry): string {
  return `${e.sessionId}|${e.view.id}|${e.view.callId}`;
}

/** gen: `splitInline` 单条 → `sessionId|id|callId|rowIndex|rowKey`。 */
function serInlineMatch(m: InlineViewMatch): string {
  return `${m.sessionId}|${m.view.id}|${m.view.callId}|${m.rowIndex}|${m.rowKey}`;
}

function viewEntry(sessionId: string, id: string, callId: string): ChatViewEntry {
  const entry = new ChatViewEntry();
  entry.sessionId = sessionId;
  entry.view.id = id;
  entry.view.callId = callId;
  return entry;
}

/** 一条 transcript 行（倒序输入的一部分）。 */
function viewRow(key: string, id: string, callId: string, pending: boolean): SplitRow {
  const row = new SplitRow();
  row.key = key;
  row.item.kind = 'view';
  if (id.length > 0) {
    row.item.id = id;
  }
  if (callId.length > 0) {
    row.item.callId = callId;
  }
  row.item.pending = pending;
  return row;
}

// ---------------------------------------------------------------- 用例

export default function us2ParityTest(): void {
  describe('US2Parity', () => {
    it('sensitiveWipeMatchesRn', 0, () => {
      // 1) 基本规则：注册计数、按注册顺序擦除、wipeAll 不清表、重复触发重复擦除。
      const basic = new SensitiveWipeRegistry();
      const basicLog: string[] = [];
      expect(basic.size).assertEqual(0);
      basic.register(() => {
        basicLog.push('a');
      });
      basic.register(() => {
        basicLog.push('b');
      });
      basic.register(() => {
        basicLog.push('c');
      });
      expect(basic.size).assertEqual(3);
      basic.wipeAll();
      expect(basicLog.join(',')).assertEqual('a,b,c');
      expect(basic.size).assertEqual(3);
      basicLog.length = 0;
      basic.wipeAll();
      expect(basicLog.join(',')).assertEqual('a,b,c');

      // 2) 同一回调重复注册只占一席（Set 语义）。
      const dup = new SensitiveWipeRegistry();
      const fn = (): void => {
      };
      dup.register(fn);
      dup.register(fn);
      expect(dup.size).assertEqual(1);

      // 3) 反注册：返回的函数删掉对应回调。
      const unreg = new SensitiveWipeRegistry();
      const unregLog: string[] = [];
      const off1 = unreg.register(() => {
        unregLog.push('a');
      });
      unreg.register(() => {
        unregLog.push('b');
      });
      off1();
      expect(unreg.size).assertEqual(1);
      unreg.wipeAll();
      expect(unregLog.join(',')).assertEqual('b');

      // 4) 反注册幂等：重复调用 no-op；空表 wipeAll 不抛。
      const doubleOff = new SensitiveWipeRegistry();
      const off = doubleOff.register(() => {
      });
      off();
      expect(doubleOff.size).assertEqual(0);
      off();
      expect(doubleOff.size).assertEqual(0);
      doubleOff.wipeAll();
      expect(doubleOff.size).assertEqual(0);

      // 5) 单卡回调抛错绝不阻塞其它卡的擦除（RN try/catch per wipe）。
      const failing = new SensitiveWipeRegistry();
      const failLog: string[] = [];
      failing.register(() => {
        failLog.push('a!');
        throw new Error('boom');
      });
      failing.register(() => {
        failLog.push('b');
      });
      failing.register(() => {
        failLog.push('c!');
        throw new Error('boom');
      });
      failing.register(() => {
        failLog.push('d');
      });
      failing.wipeAll();
      expect(failLog.join(',')).assertEqual('a!,b,c!,d');

      // 6) 擦除中反注册：快照遍历保证本轮其余回调照常触发，下轮才消失。
      const during = new SensitiveWipeRegistry();
      const duringLog: string[] = [];
      during.register(() => {
        duringLog.push('s');
      });
      const offB = during.register(() => {
        duringLog.push('b');
      });
      during.register(() => {
        duringLog.push('a');
        offB();
      });
      during.register(() => {
        duringLog.push('c');
      });
      during.wipeAll();
      expect(duringLog.join(',')).assertEqual('s,b,a,c');
      expect(during.size).assertEqual(3);
      duringLog.length = 0;
      during.wipeAll();
      expect(duringLog.join(',')).assertEqual('s,a,c');

      // 7) 擦除中再注册：新回调不在本轮快照里，下轮才参与。
      const reReg = new SensitiveWipeRegistry();
      const reRegLog: string[] = [];
      const dAdded: boolean[] = [false];
      reReg.register(() => {
        reRegLog.push('a');
        if (!dAdded[0]) {
          dAdded[0] = true;
          reReg.register(() => {
            reRegLog.push('d');
          });
        }
      });
      reReg.register(() => {
        reRegLog.push('b');
      });
      reReg.wipeAll();
      expect(reRegLog.join(',')).assertEqual('a,b');
      expect(reReg.size).assertEqual(3);
      reRegLog.length = 0;
      reReg.wipeAll();
      expect(reRegLog.join(',')).assertEqual('a,b,d');
    });

    it('activityTransitionMatchesRn', 0, () => {
      const botA1 = actBot('b1', 'Alpha');
      const botA2 = actBot('b1', 'AlphaNew');
      const botB = actBot('b2', 'Beta');
      const t1 = actTarget(botA1, 'typing', 'running');

      // 8) 空闲 → target：立即显示（发完消息不拖沓）。
      expect(serT(resolveActivityTransition(actSnap(undefined, false, 0), t1, 1000)))
        .assertEqual('true|b1|Alpha|typing|running|1000|null|null');
      // 9) 可见行退回空闲：保持 exitGrace 后再藏。
      expect(serT(resolveActivityTransition(actSnap(t1, true, 1000), undefined, 1500)))
        .assertEqual('true|b1|Alpha|typing|running|1000|null|600');
      // 10) 空快照遇 null target：no-op。
      expect(serT(resolveActivityTransition(actSnap(undefined, false, 0), undefined, 1500)))
        .assertEqual('false|null||||0|null|null');
      // 11) 不可见快照遇 null target：不安排隐藏。
      expect(serT(resolveActivityTransition(actSnap(t1, false, 1000), undefined, 1500)))
        .assertEqual('false|b1|Alpha|typing|running|1000|null|null');
      // 12) 同显示（同引用）：no-op（原引用直返）。
      expect(serT(resolveActivityTransition(actSnap(t1, true, 1000), t1, 2000)))
        .assertEqual('true|b1|Alpha|typing|running|1000|null|null');
      // 13) 同显示但当前不可见 → 复活，shownAt=now。
      expect(serT(resolveActivityTransition(actSnap(t1, false, 1000),
        actTarget(botA1, 'typing', 'running'), 2000)))
        .assertEqual('true|b1|Alpha|typing|running|2000|null|null');
      // 14) 同显示（id 同）+ 新 Bot 引用 → 立即换 entry（新名字），shownAt 保留。
      expect(serT(resolveActivityTransition(actSnap(t1, true, 1000),
        actTarget(botA2, 'typing', 'running'), 2000)))
        .assertEqual('true|b1|AlphaNew|typing|running|1000|null|null');
      // 15) 同 Bot 同引用换短语、保持期内 → 快照不动，swapAfter=hold-elapsed。
      expect(serT(resolveActivityTransition(actSnap(t1, true, 1000),
        actTarget(botA1, 'thinking', 'running'), 1300)))
        .assertEqual('true|b1|Alpha|typing|running|1000|500|null');
      // 16) 同 id 新 Bot 引用换短语、保持期内 → bot 引用换新（名字新）短语照旧。
      expect(serT(resolveActivityTransition(actSnap(t1, true, 1000),
        actTarget(botA2, 'thinking', 'running'), 1300)))
        .assertEqual('true|b1|AlphaNew|typing|running|1000|500|null');
      // 17) elapsed ≥ hold → 立即换新短语。
      expect(serT(resolveActivityTransition(actSnap(t1, true, 1000),
        actTarget(botA1, 'thinking', 'running'), 1800)))
        .assertEqual('true|b1|Alpha|thinking|running|1800|null|null');
      // 18) 群发言人切换（换 Bot）→ 保持期内也立即换。
      expect(serT(resolveActivityTransition(actSnap(t1, true, 1000),
        actTarget(botB, 'typing', 'running'), 1300)))
        .assertEqual('true|b2|Beta|typing|running|1300|null|null');
      // 19) 当前不可见 + 新显示 → 立即换。
      expect(serT(resolveActivityTransition(actSnap(t1, false, 1000),
        actTarget(botA1, 'thinking', 'running'), 1300)))
        .assertEqual('true|b1|Alpha|thinking|running|1300|null|null');
      // 20) 自定义 phraseHoldMs（100）：swapAfter = 100 - 40 = 60。
      expect(serT(resolveActivityTransition(actSnap(t1, true, 1000),
        actTarget(botA1, 'thinking', 'running'), 1040, 100, 600)))
        .assertEqual('true|b1|Alpha|typing|running|1000|60|null');
      // 21) 自定义 exitGraceMs（50）。
      expect(serT(resolveActivityTransition(actSnap(t1, true, 1000), undefined, 1500, 800, 50)))
        .assertEqual('true|b1|Alpha|typing|running|1000|null|50');
    });

    it('activityHelpersMatchRn', 0, () => {
      const botA1 = actBot('b1', 'Alpha');
      const botA2 = actBot('b1', 'AlphaNew');
      const botB = actBot('b2', 'Beta');
      const t1 = actTarget(botA1, 'typing', 'running');

      // 22) sameActivityDisplay：id 同即可，引用/名字无关。
      expect(sameActivityDisplay(t1, actTarget(botA1, 'typing', 'running'))).assertTrue();
      expect(sameActivityDisplay(t1, actTarget(botA2, 'typing', 'running'))).assertTrue();
      expect(sameActivityDisplay(t1, actTarget(botA1, 'thinking', 'running'))).assertFalse();
      expect(sameActivityDisplay(t1, actTarget(botB, 'typing', 'running'))).assertFalse();

      // 23) shouldShowReconnectImmediately：hasTeam && !online && hasAuthError。
      const hasTeams: boolean[] = [false, true];
      const onlines: boolean[] = [false, true];
      const hasAuths: boolean[] = [false, true];
      const bits: string[] = [];
      for (let i = 0; i < hasTeams.length; i += 1) {
        for (let j = 0; j < onlines.length; j += 1) {
          for (let k = 0; k < hasAuths.length; k += 1) {
            bits.push(shouldShowReconnectImmediately(hasTeams[i], onlines[j], hasAuths[k]) ? '1' : '0');
          }
        }
      }
      expect(bits.join('')).assertEqual('00000100');

      // 24) resolveHeaderBannerMode 全分支。
      expect(resolveHeaderBannerMode(false, false, true, true)).assertEqual(BANNER_NONE);
      expect(resolveHeaderBannerMode(true, true, true, true)).assertEqual(BANNER_NONE);
      expect(resolveHeaderBannerMode(true, false, true, false)).assertEqual(BANNER_AUTH_INLINE);
      expect(resolveHeaderBannerMode(true, false, false, true)).assertEqual(BANNER_RECONNECTING_FLOAT);
      expect(resolveHeaderBannerMode(true, false, false, false)).assertEqual(BANNER_NONE);

      // 25) 常量表。
      expect(ACTION_ROW_HEIGHT).assertEqual(36);
      expect(ACTIVITY_PHRASE_HOLD_MS).assertEqual(800);
      expect(ACTIVITY_EXIT_GRACE_MS).assertEqual(600);
      expect(ACTIVITY_FADE_MS).assertEqual(150);
      expect(RECONNECT_BANNER_DELAY_MS).assertEqual(1500);
    });

    it('inlineViewsSplitMatchesRn', 0, () => {
      // 26) splitChatViews：pending 行 inline 配对 / settled view 行抑制 /
      //     answer 回执抑制 / 双侧无 id 的 callId 配对 / 尾卡跨会话去重 /
      //     双侧 id 不一致绝不回退 callId。
      const answer = new SplitRow();
      answer.key = 'k2';
      answer.item.kind = 'answer';
      answer.item.views = ['v3'];
      const text = new SplitRow();
      text.key = 'k4';
      text.item.kind = 'text';
      const rows: SplitRow[] = [
        viewRow('k0', 'v1', '', true),
        viewRow('k1', 'v2', '', false),
        answer,
        viewRow('k3', '', 'c9', true),
        text,
        viewRow('k5', 'v7', 'c7', true)
      ];
      const shownViews: ChatViewEntry[] = [
        viewEntry('s1', 'v1', ''),
        viewEntry('s1', 'v2', ''),
        viewEntry('s2', 'v3', ''),
        viewEntry('s2', '', 'c9'),
        viewEntry('s3', 'vX', ''),
        viewEntry('s3', 'vX', ''),
        viewEntry('s4', 'vX', ''),
        viewEntry('s5', 'vW', 'c7')
      ];
      const split: ViewSplit = splitChatViews(rows, shownViews);

      const inlineParts: string[] = [];
      for (let i = 0; i < split.inline.length; i += 1) {
        inlineParts.push(serInlineMatch(split.inline[i]));
      }
      expect(inlineParts.join(';')).assertEqual('s1|v1||0|k0;s2||c9|3|k3');

      const suppressedParts: string[] = [];
      for (let i = 0; i < split.suppressed.length; i += 1) {
        suppressedParts.push(serViewEntry(split.suppressed[i]));
      }
      expect(suppressedParts.join(';')).assertEqual('s1|v2|;s2|v3|');

      const tailParts: string[] = [];
      for (let i = 0; i < split.tail.length; i += 1) {
        tailParts.push(serViewEntry(split.tail[i]));
      }
      expect(tailParts.join(';')).assertEqual('s3|vX|;s4|vX|;s5|vW|c7');

      const mapParts: string[] = [];
      split.inlineByKey.forEach((value: ChatViewEntry, key: string) => {
        mapParts.push(`${key}=${serViewEntry(value)}`);
      });
      expect(mapParts.join(';')).assertEqual('k0=s1|v1|;k3=s2||c9');

      // 27) viewReminderLabel：zh 词典锁定（bot 名缺省回退 zh 的 'the Bot' → 'Bot'）。
      expect(viewReminderLabel('Alpha', 'Report')).assertEqual('Alpha 等你回复：Report');
      expect(viewReminderLabel('', 'Report')).assertEqual('Bot 等你回复：Report');
      expect(viewReminderLabel('  ', '')).assertEqual('Bot 等你回复');
      expect(viewReminderLabel('Alpha', '  ')).assertEqual('Alpha 等你回复');

      // 28) viewFocusKey。
      expect(viewFocusKey(viewEntry('s1', 'v1', ''))).assertEqual('view:s1:v1');
      expect(viewFocusKey(viewEntry('s2', '', 'c9'))).assertEqual('view:s2:c9');
      expect(viewFocusKey(viewEntry('s3', '', ''))).assertEqual('view:s3:');
    });
  });
}
