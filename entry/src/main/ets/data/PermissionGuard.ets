// 只读保护与危险确认的纯判定（对齐 plan D6 与 RN `nav/confirm-danger.ts` 语义）。
//
// 语义：
//   - 只读态 → 所有可写控件 disabled（透明度 0.45 + 点击无效）；
//   - 危险确认在**执行前**重读当前只读态，只读则确认失效（弹窗/armed 保留，不自动关闭）；
//   - 弹窗打开期间从只读切回可写，则确认恢复有效。

/** 只读 → 控件置灰。 */
export function controlDisabled(readOnly: boolean): boolean {
  return readOnly;
}

/** 危险确认的「再点一次」是否应当真正执行（执行前重读只读态）。 */
export function dangerConfirmActive(staticDisabled: boolean, readOnlyNow: boolean): boolean {
  return !staticDisabled && !readOnlyNow;
}

/** 点一次后 armed 应落在什么状态：未 armed → 进入确认；armed 但失效 → 保留确认（不关窗）。 */
export function dangerArmedAfterTap(staticDisabled: boolean, readOnlyNow: boolean, armed: boolean): boolean {
  if (!armed) {
    return true;
  }
  return !dangerConfirmActive(staticDisabled, readOnlyNow);
}

/** 本次点击是否触发真正的危险动作（armed + 当前仍可写）。 */
export function dangerShouldConfirm(staticDisabled: boolean, readOnlyNow: boolean, armed: boolean): boolean {
  return armed && dangerConfirmActive(staticDisabled, readOnlyNow);
}
