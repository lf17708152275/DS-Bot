// T033 / J-05 对拍：只读保护与危险确认的纯真值表（`data/PermissionGuard.ets`）。
//
// 覆盖：只读→置灰判定；危险确认执行前重读只读态（失效但不关窗）；从只读切回可写后恢复。

import { describe, it, expect } from '@ohos/hypium';
import {
  controlDisabled, dangerArmedAfterTap, dangerConfirmActive, dangerShouldConfirm
} from '../../../main/ets/data/PermissionGuard';

export default function permissionGuardParityTest(): void {
  describe('PermissionGuardParity', () => {
    it('controlDisabledFollowsReadOnly', 0, () => {
      expect(controlDisabled(false)).assertFalse();
      expect(controlDisabled(true)).assertTrue();
    });

    it('dangerConfirmActiveTruthTable', 0, () => {
      // 执行前重读：静态不可用或当前只读 → 确认失效。
      expect(dangerConfirmActive(false, false)).assertTrue();
      expect(dangerConfirmActive(false, true)).assertFalse();
      expect(dangerConfirmActive(true, false)).assertFalse();
      expect(dangerConfirmActive(true, true)).assertFalse();
    });

    it('dangerArmedAfterTapKeepsWindowOpenWhenInvalid', 0, () => {
      // 未 armed → 进入确认。
      expect(dangerArmedAfterTap(false, false, false)).assertTrue();
      expect(dangerArmedAfterTap(false, true, false)).assertTrue();
      expect(dangerArmedAfterTap(true, false, false)).assertTrue();
      // 已 armed 且当前可写 → 执行后收起（armed=false）。
      expect(dangerArmedAfterTap(false, false, true)).assertFalse();
      // 已 armed 但只读在执行前打开 → 确认失效但**不关窗**（armed 保留）。
      expect(dangerArmedAfterTap(false, true, true)).assertTrue();
      expect(dangerArmedAfterTap(true, false, true)).assertTrue();
      expect(dangerArmedAfterTap(true, true, true)).assertTrue();
    });

    it('dangerShouldConfirmFullTruthTable', 0, () => {
      // (staticDisabled, readOnlyNow, armed) 全 8 组。
      expect(dangerShouldConfirm(false, false, true)).assertTrue();
      expect(dangerShouldConfirm(false, true, true)).assertFalse();
      expect(dangerShouldConfirm(true, false, true)).assertFalse();
      expect(dangerShouldConfirm(true, true, true)).assertFalse();
      expect(dangerShouldConfirm(false, false, false)).assertFalse();
      expect(dangerShouldConfirm(false, true, false)).assertFalse();
      expect(dangerShouldConfirm(true, false, false)).assertFalse();
      expect(dangerShouldConfirm(true, true, false)).assertFalse();
    });
  });
}
