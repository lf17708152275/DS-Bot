// 对拍：流式累积 store（B-20，D-117）。
//
// 期望值由 `tools/parity/gen-streaming-parity.mjs` 直跑上游 v0.4.15
// `mobile/src/screens/chat/streaming-store.ts` 生成（`StreamingParityData.ets` 是唯一期望来源）。
//
// 重点覆盖「流 `end` 只通知活动通道、文本通道不响」这条语义：ChatPage 正是靠在活动通道
// 回调里同步文本快照，才不会让上一段的流式气泡与落盘行叠成两份（D-117）。
import { describe, it, expect } from '@ohos/hypium';
import { StreamingStore, StreamingFrame } from '../../../main/ets/data/StreamingStore';
import { STREAMING_CASES, STREAMING_SESSION_ID, StreamingCase, StreamingStep } from './StreamingParityData';

/** 数据文件约定：空串 = RN 的 `undefined`。 */
function opt(value: string): string | undefined {
  return value.length > 0 ? value : undefined;
}

function frameOf(step: StreamingStep): StreamingFrame | undefined {
  if (step.event !== 'stream') {
    return undefined;
  }
  // 数据文件约定：空串 = RN 的 undefined。直接赋空串会把 `attemptId: ''`
  // 变成合法字符串，绕过上游「attemptId 必须是字符串」的守卫语义。
  const frame = new StreamingFrame();
  const sid = opt(step.sessionId);
  if (sid !== undefined) {
    frame.sessionId = sid;
  }
  const attemptId = opt(step.attemptId);
  if (attemptId !== undefined) {
    frame.attemptId = attemptId;
  }
  const phase = opt(step.phase);
  if (phase !== undefined) {
    frame.phase = phase;
  }
  const text = opt(step.text);
  if (text !== undefined) {
    frame.text = text;
  }
  return frame;
}

export default function streamingParityTest(): void {
  describe('StreamingParity', () => {
    it('storeMatchesUpstreamStepByStep', 0, () => {
      for (let c = 0; c < STREAMING_CASES.length; c += 1) {
        const testCase: StreamingCase = STREAMING_CASES[c];
        const store = new StreamingStore(STREAMING_SESSION_ID);
        let textCalls: number = 0;
        let activeCalls: number = 0;
        store.subscribeText((): void => {
          textCalls += 1;
        });
        store.subscribeActive((): void => {
          activeCalls += 1;
        });
        for (let i = 0; i < testCase.steps.length; i += 1) {
          const step = testCase.steps[i];
          if (step.event === 'clear') {
            store.clear();
          } else {
            store.feed(step.event, frameOf(step));
          }
          expect(store.getSnapshot()).assertEqual(testCase.expectedText[i]);
          expect(store.getActive()).assertEqual(testCase.expectedActive[i]);
          expect(textCalls).assertEqual(testCase.expectedTextCalls[i]);
          expect(activeCalls).assertEqual(testCase.expectedActiveCalls[i]);
        }
      }
    });

    it('endClearsTextWithoutNotifyingTextChannel', 0, () => {
      // D-117 的直接断言：流结束后文本为空、活动为 false，但文本通道没有收到通知 ——
      // 所以页面必须在活动通道回调里重新读快照。
      const store = new StreamingStore('s-sync');
      let textCalls: number = 0;
      let activeCalls: number = 0;
      store.subscribeText((): void => {
        textCalls += 1;
      });
      store.subscribeActive((): void => {
        activeCalls += 1;
      });
      const start = new StreamingFrame();
      start.sessionId = 's-sync';
      start.attemptId = 'a1';
      start.phase = 'start';
      store.feed('stream', start);
      const body = new StreamingFrame();
      body.sessionId = 's-sync';
      body.attemptId = 'a1';
      body.text = 'Hello';
      store.feed('stream', body);
      const end = new StreamingFrame();
      end.sessionId = 's-sync';
      end.attemptId = 'a1';
      end.phase = 'end';
      store.feed('stream', end);
      expect(store.getSnapshot()).assertEqual('');
      expect(store.getActive()).assertFalse();
      expect(textCalls).assertEqual(1);
      expect(activeCalls).assertEqual(2);
    });
  });
}
