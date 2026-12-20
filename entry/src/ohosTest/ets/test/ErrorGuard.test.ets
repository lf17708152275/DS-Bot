// H-14 最小验证：`services/ErrorGuard.ets` 的兜底状态置位 / 清空 + AppStorage 镜像。
//
// ArkUI 无组件级 catch；这里验证「模拟抛错 → pageError 置位（兜底层据此出现）→ 重试清空
// 恢复」的状态机。设备端到端（真实未捕获异常 → Index 整页兜底）在交付报告里用模拟器手测说明。
import { describe, it, expect } from '@ohos/hypium';
import { ErrorGuard } from '../../../main/ets/services/ErrorGuard';

export default function errorGuardTest(): void {
  describe('ErrorGuard', () => {
    it('captureSetsAndClearResets', 0, () => {
      const guard = ErrorGuard.instance;
      guard.clear();
      expect(guard.hasError()).assertFalse();
      expect(guard.pageError.length).assertEqual(0);

      // 模拟抛错：把异常摘要交给兜底。
      guard.capture('页面出错了：模拟异常 boom');
      expect(guard.hasError()).assertTrue();
      expect(guard.pageError.indexOf('boom') >= 0).assertTrue();
      expect(guard.pageErrorAt > 0).assertTrue();

      // AppStorage 镜像（供跨模块读取）。
      const stored = AppStorage.get<string>('pageError');
      expect(stored === '页面出错了：模拟异常 boom').assertTrue();

      // 点「重试」：清状态 → 兜底层消失。
      guard.clear();
      expect(guard.hasError()).assertFalse();
      const cleared = AppStorage.get<string>('pageError');
      expect(cleared === '').assertTrue();
    });
  });
}
