// 会话底部状态行（ActionRow）与头部重连指示的纯稳定化逻辑。
// 1:1 移植 RN `mobile/src/screens/chat/activity.ts`（v0.4.12）—— 不依赖任何
// UI 框架，逻辑可在 Node 24 下直接对拍（05 台账 D-017）。
//
// ArkTS 适配（对照 RN 原版逐条）：
//   `ActivityTarget<TBot>` 泛型约束 → 直接固定 `Bot`（本工程只有一种 Bot 模型）。
//   `entry: ActivityTarget | null` → `entry: ActivityTarget | undefined`。
//   `swapAfterMs/hideAfterMs: number | null` → `number | undefined`。
//   `HeaderBannerMode` 字符串字面量联合 → 常量字符串（工程风格，见 Models.ets）。

import { Bot } from './Models';

export const ACTION_ROW_HEIGHT: number = 36;
/** 与桌面 activity-row.js 的 PHRASE_HOLD_MS 一致：快速的工具切换保持可读。 */
export const ACTIVITY_PHRASE_HOLD_MS: number = 800;
/** 桥接 `true → false → true` 的轮询间隙（多回合交接、群发言人切换、中继 RTT），
 *  不卸载 LiveMark、不闪烁这一行。 */
export const ACTIVITY_EXIT_GRACE_MS: number = 600;
export const ACTIVITY_FADE_MS: number = 150;
/** 抑制亚秒级的重连闪烁；鉴权错误立即显示。 */
export const RECONNECT_BANNER_DELAY_MS: number = 1500;

/** RN `ActivityTarget<TBot>`：跑着的那个 Bot + 它正在做什么 + 状态字。 */
export class ActivityTarget {
  bot: Bot = new Bot();
  doing: string = '';
  state: string = '';
}

/** RN `ActivitySnapshot<TBot>`：当前显示的快照。 */
export class ActivitySnapshot {
  entry: ActivityTarget | undefined = undefined;
  visible: boolean = false;
  shownAt: number = 0;
}

/** RN `ActivityTransition<TBot>`：`resolveActivityTransition` 的结果。 */
export class ActivityTransition {
  snapshot: ActivitySnapshot = new ActivitySnapshot();
  /** 延迟多少毫秒后应用一次短语切换；undefined = 无。 */
  swapAfterMs: number | undefined = undefined;
  /** target 变空后延迟多少毫秒隐藏；undefined = 无。 */
  hideAfterMs: number | undefined = undefined;
}

export function sameActivityDisplay(a: ActivityTarget, b: ActivityTarget): boolean {
  return a.bot.id === b.bot.id && a.doing === b.doing && a.state === b.state;
}

function snapshotOf(entry: ActivityTarget | undefined, visible: boolean, shownAt: number): ActivitySnapshot {
  const snapshot = new ActivitySnapshot();
  snapshot.entry = entry;
  snapshot.visible = visible;
  snapshot.shownAt = shownAt;
  return snapshot;
}

/**
 * 给定当前状态与最新 target，算出下一个可见快照：
 * - 从空闲进入 → 立即显示（发完消息不拖沓）；
 * - 同一个 Bot 上的快速短语/状态变化 → 等 ACTIVITY_PHRASE_HOLD_MS；
 * - 换了 Bot（群发言人变化）→ 立即更新；
 * - 退回空闲 → 保持 ACTIVITY_EXIT_GRACE_MS，短暂的间隙不闪。
 */
export function resolveActivityTransition(current: ActivitySnapshot, target: ActivityTarget | undefined,
  now: number, phraseHoldMs: number = ACTIVITY_PHRASE_HOLD_MS,
  exitGraceMs: number = ACTIVITY_EXIT_GRACE_MS): ActivityTransition {
  const result = new ActivityTransition();
  if (target === undefined) {
    result.snapshot = current;
    if (current.entry !== undefined && current.visible) {
      result.hideAfterMs = exitGraceMs;
    }
    return result;
  }
  if (current.entry === undefined) {
    result.snapshot = snapshotOf(target, true, now);
    return result;
  }
  if (sameActivityDisplay(current.entry, target)) {
    const needsUpdate = !current.visible || current.entry.bot !== target.bot;
    result.snapshot = needsUpdate
      ? snapshotOf(target, true, current.visible ? current.shownAt : now)
      : current;
    return result;
  }
  const botChanged = current.entry.bot.id !== target.bot.id;
  const elapsed = now - current.shownAt;
  if (!current.visible || botChanged || elapsed >= phraseHoldMs) {
    result.snapshot = snapshotOf(target, true, now);
    return result;
  }
  // 还在保持期内：先继续显示旧短语，到点再换。
  // RN 保持期分支的 `{ ...current, entry: { ...current.entry, bot: target.bot } }`：
  // 同 id 的新 Bot 对象引用也要换上（名字/头像保持新鲜），短语照旧显示。
  const held = new ActivitySnapshot();
  if (current.entry.bot !== target.bot) {
    const heldEntry = new ActivityTarget();
    heldEntry.bot = target.bot;
    heldEntry.doing = current.entry.doing;
    heldEntry.state = current.entry.state;
    held.entry = heldEntry;
  } else {
    held.entry = current.entry;
  }
  held.visible = current.visible;
  held.shownAt = current.shownAt;
  result.snapshot = held;
  result.swapAfterMs = Math.max(0, phraseHoldMs - elapsed);
  return result;
}

export function shouldShowReconnectImmediately(hasTeam: boolean, online: boolean,
  hasAuthError: boolean): boolean {
  return hasTeam && !online && hasAuthError;
}

/** RN `HeaderBannerMode`：`'none' | 'auth-inline' | 'reconnecting-float'`。 */
export const BANNER_NONE: string = 'none';
export const BANNER_AUTH_INLINE: string = 'auth-inline';
export const BANNER_RECONNECTING_FLOAT: string = 'reconnecting-float';

/**
 * 鉴权错误横幅带可点的「重新登录」，必须留在 Header 的正常文档流里；
 * 只读的「重连中…」在延迟后用非交互浮动层，短暂重连不打扰会话布局。
 */
export function resolveHeaderBannerMode(hasTeam: boolean, online: boolean, hasAuthError: boolean,
  delayedOffline: boolean): string {
  if (!hasTeam || online) {
    return BANNER_NONE;
  }
  if (hasAuthError) {
    return BANNER_AUTH_INLINE;
  }
  return delayedOffline ? BANNER_RECONNECTING_FLOAT : BANNER_NONE;
}
