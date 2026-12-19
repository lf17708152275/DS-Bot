// J-08 / T020 对拍：`data/SyncGeneration.ets` ↔ RN v0.4.14 `team/link.ts` 代际判定。
//
// 期望值由 `tools/parity/gen-sync-parity.mjs` 生成（该生成器读上游 `link.ts` 并断言
// 关键谓词仍在，再按同一语义跑场景脚本）。覆盖：旧代际作废、forceFull 进入与退出、
// boot 变化/未知重建、同 boot hello 回退、revision 事件、在途写断链、写队列串行。

import { describe, it, expect } from '@ohos/hypium';
import { AskedRead, SyncGeneration, planSerialWrites } from '../../../main/ets/data/SyncGeneration';
import {
  SYNC_SCENARIOS, SYNC_SERIAL_CASES, SyncScenario, SyncStep, SyncStepExpected
} from './SyncGenerationParityData';

function runStep(model: SyncGeneration, step: SyncStep): boolean {
  if (step.op === 'apply') {
    return model.apply(step.nextRevision, step.unchanged, step.gen, step.since);
  }
  if (step.op === 'ask') {
    return false;
  }
  if (step.op === 'requireFull') {
    model.requireFull();
    return false;
  }
  if (step.op === 'rebuild') {
    model.rebuild();
    return false;
  }
  if (step.op === 'handshake') {
    return model.handshake(step.boot, step.helloRevision, step.revisionBeforeHello);
  }
  if (step.op === 'detach') {
    model.detach(step.hadWrites);
    return false;
  }
  if (step.op === 'revisionEvent') {
    return model.onRevisionEvent(step.revision);
  }
  return false;
}

export default function syncGenerationParityTest() {
  describe('SyncGenerationParity', () => {
    it('generationScenarios', 0, () => {
      for (let s = 0; s < SYNC_SCENARIOS.length; s += 1) {
        const scenario: SyncScenario = SYNC_SCENARIOS[s];
        const model = new SyncGeneration();
        for (let i = 0; i < scenario.steps.length; i += 1) {
          const step = scenario.steps[i];
          const expected: SyncStepExpected = scenario.expected[i];
          const boolResult = runStep(model, step);
          expect(boolResult).assertEqual(expected.boolResult);
          if (step.op === 'apply') {
            expect(boolResult).assertEqual(expected.applied);
          }
          if (step.op === 'ask') {
            const asked: AskedRead = model.ask();
            expect(asked.since).assertEqual(expected.since);
            expect(asked.gen).assertEqual(expected.gen);
          }
          expect(model.revision).assertEqual(expected.revision);
          expect(model.gen).assertEqual(expected.gen);
          expect(model.forceFull).assertEqual(expected.forceFull);
          expect(model.baselineGen).assertEqual(expected.baselineGen);
          expect(model.hostBoot).assertEqual(expected.hostBoot);
          expect(model.bootUnknown).assertEqual(expected.bootUnknown);
        }
      }
    });

    it('serialWritePlans', 0, () => {
      for (let i = 0; i < SYNC_SERIAL_CASES.length; i += 1) {
        const c = SYNC_SERIAL_CASES[i];
        const keys = c.keysCsv.length === 0 ? [] : c.keysCsv.split(',');
        const plan = planSerialWrites(keys);
        let csv = '';
        for (let k = 0; k < plan.startOrder.length; k += 1) {
          csv += (k === 0 ? '' : ',') + plan.startOrder[k].toString();
        }
        expect(csv).assertEqual(c.startOrderCsv);
        expect(plan.maxPerKey).assertEqual(c.maxPerKey);
      }
    });
  });
}
