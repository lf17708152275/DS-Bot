// E-11 对拍：`data/NoticeBuffer.ets` 的回补窗口缓冲（入队顺序 / drain 顺序 / 去重 / 窗口外直通）。
//
// 期望值由 `tools/parity/gen-notice-buffer-parity.mjs` 生成（参考模型逐语句对照上游
// `team/link.ts:512-684` 的 catchingUp / bufferedLiveNotices 逻辑）。
import { describe, it, expect } from '@ohos/hypium';
import { NoticeBuffer } from '../../../main/ets/data/NoticeBuffer';
import { NOTICE_BUFFER_CASES } from './NoticeBufferParityData';

function runScenario(ops: string[]): string[] {
  const buffer = new NoticeBuffer<string>();
  const deliveredKeys: Set<string> = new Set<string>();
  const delivered: string[] = [];
  const handle = (key: string): void => {
    if (deliveredKeys.has(key)) {
      return;
    }
    deliveredKeys.add(key);
    delivered.push(key);
  };
  for (let i = 0; i < ops.length; i += 1) {
    const op = ops[i];
    if (op === 'open') {
      buffer.openWindow();
    } else if (op === 'close') {
      buffer.closeWindow();
    } else if (op.startsWith('admit:')) {
      const key = op.substring('admit:'.length);
      const buffered = buffer.admit(key);
      if (!buffered) {
        handle(key);
      }
    } else if (op === 'drain') {
      const items = buffer.drain((item: string): string => item);
      for (let d = 0; d < items.length; d += 1) {
        handle(items[d]);
      }
    }
  }
  return delivered;
}

export default function noticeBufferParityTest(): void {
  describe('NoticeBufferParity', () => {
    it('windowOrderDrainDedupAndPassthrough', 0, () => {
      for (let i = 0; i < NOTICE_BUFFER_CASES.length; i += 1) {
        const testCase = NOTICE_BUFFER_CASES[i];
        const actual = runScenario(testCase.ops);
        expect(actual.join(',')).assertEqual(testCase.expected.join(','));
      }
    });

    it('admitGatesOnWindowState', 0, () => {
      const buffer = new NoticeBuffer<string>();
      expect(buffer.admit('x')).assertFalse();
      expect(buffer.pending()).assertEqual(0);
      buffer.openWindow();
      expect(buffer.admit('y')).assertTrue();
      expect(buffer.pending()).assertEqual(1);
      const drained = buffer.drain((item: string): string => item);
      expect(drained.join(',')).assertEqual('y');
      expect(buffer.pending()).assertEqual(0);
    });
  });
}
