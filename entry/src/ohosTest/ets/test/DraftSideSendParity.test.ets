// T042 / J-07 对拍：侧边发送与草稿隔离（`data/DraftState.ets` + `data/SideSend.ets`）。
//
// 覆盖四组真值表：草稿版本（写入递增 / 同值不递增 / 全局计数）、会话键隔离与 prune、
// `clearDraftTextIfUnchanged` 的文本+版本守卫、`/side` 在途锁（重入拒绝 / 迟到 release 无效 /
// 在途保活），以及 `sideSendPlan` / `sideChatGone` 的 new/ask/loading/gone 判定。
//
// 期望值全部来自 `tools/parity/gen-draft-side-send-parity.mjs` 直跑 RN v0.4.14
// `draft-text.ts` + `side-send.ts`；草稿步骤按同一顺序重放（全局版本计数对齐）。

import { describe, it, expect } from '@ohos/hypium';
import {
  SideSubmitLock, acquireSideSubmitLock, clearDraftTextIfUnchanged, draftEntryExists,
  draftTextOf, draftVersionOf, keepDraftText, resetDraftStoreForTest, sideSubmitInFlight,
  subscribeDraftText
} from '../../../main/ets/data/DraftState';
import {
  SideChatGoneInput, SideChatLike, SideSendInput, SIDE_PLAN_ASK, sideChatGone, sideSendPlan
} from '../../../main/ets/data/SideSend';
import { DRAFT_STEP_CASES, SIDE_GONE_CASES, SIDE_PLAN_CASES } from './DraftSideSendParityData';

function boolText(value: boolean): string {
  return value ? 'true' : 'false';
}

function chatsOf(csv: string): SideChatLike[] {
  const list: SideChatLike[] = [];
  if (csv.length === 0) {
    return list;
  }
  const parts = csv.split(';');
  for (let i = 0; i < parts.length; i += 1) {
    const fields = parts[i].split('~');
    const chat = new SideChatLike();
    if (fields.length > 0 && fields[0] !== '-') {
      chat.chatId = fields[0];
    }
    if (fields.length > 1 && fields[1] !== '-') {
      chat.id = fields[1];
    }
    list.push(chat);
  }
  return list;
}

function freshOf(mode: string, openId: string): Object | undefined {
  if (mode === 'none') {
    return undefined;
  }
  if (mode === 'notobject') {
    return 'nope';
  }
  if (mode === 'objectWith') {
    const one: SideChatLike = new SideChatLike();
    one.chatId = openId;
    const list: SideChatLike[] = [one];
    const record: Record<string, SideChatLike[]> = { 'b1': list };
    const holder: Record<string, Object> = { 'sideChats': record };
    return holder;
  }
  if (mode === 'objectWithoutList') {
    const empty: SideChatLike[] = [];
    const record: Record<string, SideChatLike[]> = { 'b1': empty };
    const holder: Record<string, Object> = { 'sideChats': record };
    return holder;
  }
  const one: SideChatLike = new SideChatLike();
  one.chatId = openId;
  const list: SideChatLike[] = [one];
  const record: Record<string, SideChatLike[]> = { 'b2': list };
  const holder: Record<string, Object> = { 'sideChats': record };
  return holder;
}

export default function draftSideSendParityTest(): void {
  describe('DraftSideSendParity', () => {
    it('draftVersionLockIsolationReplay', 0, () => {
      resetDraftStoreForTest();
      const locks: Map<string, SideSubmitLock[]> = new Map<string, SideSubmitLock[]>();
      const lastNotified: Map<string, string> = new Map<string, string>();
      const unsubscribes: Map<string, () => void> = new Map<string, () => void>();

      for (let c = 0; c < DRAFT_STEP_CASES.length; c += 1) {
        const testCase = DRAFT_STEP_CASES[c];
        const steps = testCase.stepsCsv.split(';');
        for (let s = 0; s < steps.length; s += 1) {
          const fields = steps[s].split('~');
          const op = fields[0];
          const key = fields[1];
          const arg = fields[2];
          const arg2 = fields[3];
          const expected = fields[4];
          const where = testCase.name + ' step ' + s + ' (' + op + ')';

          if (op === 'keep') {
            expect(keepDraftText(key, arg)).assertEqual(Number(expected));
          } else if (op === 'clear' || op === 'clearCur' || op === 'clearStale') {
            let version: number | undefined = undefined;
            if (arg2.length > 0) {
              version = Number(arg2);
            }
            expect(clearDraftTextIfUnchanged(key, arg, version)).assertEqual(expected === 'true');
          } else if (op === 'text') {
            expect(draftTextOf(key)).assertEqual(expected);
          } else if (op === 'version') {
            expect(draftVersionOf(key)).assertEqual(Number(expected));
          } else if (op === 'exists') {
            expect(draftEntryExists(key)).assertEqual(expected === 'true');
          } else if (op === 'acquire') {
            const lock = acquireSideSubmitLock(key);
            expect(lock !== undefined).assertEqual(expected === 'true');
            if (lock !== undefined) {
              let list = locks.get(key);
              if (list === undefined) {
                list = [];
                locks.set(key, list);
              }
              list.push(lock);
            }
          } else if (op === 'release') {
            const list = locks.get(key);
            if (list !== undefined && list.length > 0) {
              const lock = list.pop();
              if (lock !== undefined) {
                lock.release();
              }
            }
            expect(sideSubmitInFlight(key)).assertEqual(expected === 'true');
          } else if (op === 'inflight') {
            expect(sideSubmitInFlight(key)).assertEqual(expected === 'true');
          } else if (op === 'listenStart') {
            const capturedKey = key;
            const off = subscribeDraftText(key,
              (snapshot, expectedText: string | undefined): void => {
                lastNotified.set(capturedKey,
                  snapshot.text + '!' + snapshot.version + '!' + (expectedText === undefined ? '' : expectedText));
              });
            unsubscribes.set(key, off);
          } else if (op === 'listenStop') {
            const off = unsubscribes.get(key);
            if (off !== undefined) {
              off();
              unsubscribes.delete(key);
            }
          } else if (op === 'last') {
            const value = lastNotified.get(key);
            expect(value === undefined ? '' : value).assertEqual(expected);
          } else {
            expect(where).assertEqual('unknown-op');
          }
        }
      }
    });

    it('sideSendPlanTruthTable', 0, () => {
      for (let i = 0; i < SIDE_PLAN_CASES.length; i += 1) {
        const testCase = SIDE_PLAN_CASES[i];
        const input = new SideSendInput();
        if (testCase.openId.length > 0) {
          input.openId = testCase.openId;
        }
        input.chats = chatsOf(testCase.chatsCsv);
        input.gone = testCase.gone;
        const plan = sideSendPlan(input);
        expect(plan.kind).assertEqual(testCase.expectedKind);
        expect(plan.chatId).assertEqual(testCase.expectedChatId);
      }
      // 具名常量与上游字面量一致。
      expect(SIDE_PLAN_ASK).assertEqual('ask');
    });

    it('sideChatGoneTruthTable', 0, () => {
      for (let i = 0; i < SIDE_GONE_CASES.length; i += 1) {
        const testCase = SIDE_GONE_CASES[i];
        const input = new SideChatGoneInput();
        if (testCase.openId.length > 0) {
          input.openId = testCase.openId;
        }
        input.chats = chatsOf(testCase.chatsCsv);
        const seen: Set<string> = new Set<string>();
        if (testCase.seenCsv.length > 0) {
          const seenParts = testCase.seenCsv.split(';');
          for (let j = 0; j < seenParts.length; j += 1) {
            seen.add(seenParts[j]);
          }
        }
        input.seen = seen;
        input.botId = testCase.botId;
        input.fresh = freshOf(testCase.freshMode, testCase.openId);
        expect(sideChatGone(input)).assertEqual(testCase.expected);
      }
    });

    it('chatKeyIsolationKeepsDraftsApart', 0, () => {
      resetDraftStoreForTest();
      const mainKey = 'bot:b1';
      const sideKey = 'side:b1:new';
      keepDraftText(mainKey, '主会话草稿');
      keepDraftText(sideKey, '侧栏草稿');
      expect(draftTextOf(mainKey)).assertEqual('主会话草稿');
      expect(draftTextOf(sideKey)).assertEqual('侧栏草稿');
      // 清一侧不影响另一侧。
      clearDraftTextIfUnchanged(sideKey, '侧栏草稿', undefined);
      expect(draftTextOf(sideKey)).assertEqual('');
      expect(draftTextOf(mainKey)).assertEqual('主会话草稿');
    });
  });
}
