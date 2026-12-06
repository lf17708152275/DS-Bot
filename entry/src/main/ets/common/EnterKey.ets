// 回车键语义（逐条对齐 `mobile/src/screens/chat/enter-key.ts:1-18`）。
//
// RN 的注释原文要点：
// - iOS/Android 原生默认是 `newline`，触摸键盘保留换行键，直到用户主动选 `send`；
// - web 默认 `follow`，即跟随电脑端 `prefs.enterToSend`（电脑端默认开）；
// - `send` / `newline` 用本机自己的答案，忽略电脑端。
//
// 鸿蒙只有移动端形态 → `enterMode` 的缺省分支必须是 `newline`（不是 web 的 `follow`）。

import { ENTER_FOLLOW, ENTER_NEWLINE, ENTER_SEND } from '../data/Models';

/**
 * 归一化手机端偏好：只认三个合法值，其余（含旧版存过的布尔、`undefined`、空串）
 * 一律落到移动端缺省 `newline`。对应 `enter-key.ts:8-12`。
 */
export function enterMode(pref: string): string {
  if (pref === ENTER_FOLLOW || pref === ENTER_SEND || pref === ENTER_NEWLINE) {
    return pref;
  }
  return ENTER_NEWLINE;
}

/**
 * 等价于 `enter-key.ts:14-18` 的 `sendsOnEnter`：
 * - `send` → true，`newline` → false，两者都不看电脑端；
 * - `follow` → 电脑端 `enterToSend !== false`。
 *
 * RN 的第二个参数是 `Record<string, unknown> | undefined`（可能整个缺失），
 * 鸿蒙侧没有 `any`，改成显式布尔：调用方拿不到 `TeamPrefs` 时传 `true`（= 缺省开）。
 */
export function sendsOnEnter(mode: string, computerEnterToSend: boolean): boolean {
  if (mode === ENTER_SEND) {
    return true;
  }
  if (mode === ENTER_NEWLINE) {
    return false;
  }
  return computerEnterToSend;
}
