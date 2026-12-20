// C-15 对拍：`data/TransferHold.ets`（计数 / 幂等释放 / idle 单次触发 / 并发多持有 / 顺序）。
//
// 期望值由 `tools/parity/gen-transfer-hold-parity.mjs` 直跑上游 v0.4.14
// `team/transfer-hold.ts` 生成（`TransferHoldParityData.ets` 是唯一期望来源）。
import { describe, it, expect } from '@ohos/hypium';
import { acquireTransferHold, hasActiveTransferHolds, onTransferHoldsIdle } from '../../../main/ets/data/TransferHold';
import { TRANSFER_HOLD_CASES } from './TransferHoldParityData';

class RunResult {
  hasSeq: boolean[] = [];
  idleOrder: string[] = [];
  idleTriggers: number = 0;
}

function runScenario(listeners: number, ops: string[]): RunResult {
  const idleOrder: string[] = [];
  const unsubs: Array<() => void> = [];
  for (let i = 0; i < listeners; i += 1) {
    const id = 'L' + i.toString();
    unsubs.push(onTransferHoldsIdle(() => {
      idleOrder.push(id);
    }));
  }
  const handles: Array<() => void> = [];
  const hasSeq: boolean[] = [];
  for (let i = 0; i < ops.length; i += 1) {
    const op = ops[i];
    if (op === 'acquire') {
      handles.push(acquireTransferHold());
    } else if (op.startsWith('release:')) {
      const index = Number(op.substring('release:'.length));
      if (index >= 0 && index < handles.length) {
        handles[index]();
      }
    } else if (op === 'hasList') {
      hasSeq.push(hasActiveTransferHolds());
    }
  }
  const result = new RunResult();
  result.hasSeq = hasSeq;
  result.idleOrder = idleOrder.slice();
  result.idleTriggers = listeners === 0 ? 0 : Math.floor(idleOrder.length / listeners);
  // 清理：释放全部句柄 + 退订监听者，回到 0 供下一用例使用。
  for (let i = 0; i < handles.length; i += 1) {
    handles[i]();
  }
  for (let i = 0; i < unsubs.length; i += 1) {
    unsubs[i]();
  }
  return result;
}

export default function transferHoldParityTest(): void {
  describe('TransferHoldParity', () => {
    it('countingIdempotencyAndIdle', 0, () => {
      for (let i = 0; i < TRANSFER_HOLD_CASES.length; i += 1) {
        const testCase = TRANSFER_HOLD_CASES[i];
        const result = runScenario(testCase.listeners, testCase.ops);
        const expectedHas = testCase.hasSeq.map((b: boolean): string => b ? '1' : '0').join(',');
        const actualHas = result.hasSeq.map((b: boolean): string => b ? '1' : '0').join(',');
        expect(actualHas).assertEqual(expectedHas);
        expect(result.idleOrder.join(',')).assertEqual(testCase.idleOrder.join(','));
        expect(result.idleTriggers).assertEqual(testCase.idleTriggers);
      }
    });

    it('idleFiresExactlyOnceWhenCountReachesZero', 0, () => {
      let fired = 0;
      const unsub = onTransferHoldsIdle(() => {
        fired += 1;
      });
      const a = acquireTransferHold();
      const b = acquireTransferHold();
      a();
      expect(fired).assertEqual(0);
      expect(hasActiveTransferHolds()).assertTrue();
      b();
      expect(fired).assertEqual(1);
      expect(hasActiveTransferHolds()).assertFalse();
      unsub();
    });
  });
}
