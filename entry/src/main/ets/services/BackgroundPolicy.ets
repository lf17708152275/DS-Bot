// 后台策略（只做一件事：退后台的断链/重连时序）。
//
// ## 为什么这里只有这一点点逻辑
//
// 鸿蒙三方应用**没有** Android 前台服务的等价能力：进程被冻结/回收后 WebSocket 必断，
// 没有任何 API 能豁免。围绕这件事有三条"绕"的路，逐条评估后**都不做**：
//
// 1. 短时任务 `requestSuspendDelay` —— **采用**。它不是保活手段，只是让"退后台那一刻
//    正在飞的 RPC"能收个尾。系统上限 3 分钟（低电量 1 分钟），够用且无副作用。
// 2. 延迟任务 `workScheduler` —— **放弃**。必须声明 `WorkSchedulerExtensionAbility`，
//    且三方周期任务的下限是 20 分钟量级。聊天场景等 20 分钟才拉一次，还不如打开应用刷新；
//    多出来的扩展进程、第二条通知路径、扩展里拿不到 `Globals.context` 都是纯负担。
// 3. 持续任务 `startBackgroundRunning` —— **放弃**。虽然 `KEEP_BACKGROUND_RUNNING` 是
//    普通级权限（`system_grant`/`normal`，安装即授予），但模式没有"聊天保链路"这一档：
//    `DATA_TRANSFER` 要求 10 分钟内更新进度否则被系统取消，`VOIP` 只给音视频通话，
//    `TASK_KEEPING` 只给杀毒类。硬凑出来的形态必然常驻一条用户可见的通知，
//    还得每 4 分钟续一次进度——代价大于收益，且随时可能被系统以"场景不符"回收。
//    （这条曾实现并实测通过，用户拍板不做后已整体移除，见 `docs/migration/10-*.md` 的决策记录。）
//
// 真正的解法是**统一推送（Push Kit）**：应用没运行也能收到消息。它需要 AGC 登记应用 +
// 电脑端改造（消息到达时调华为 Push API），跨客户端与服务端，已列为待办。
//
// ## 所以现在的行为 = 安卓原版
//
// `mobile/src/team/link.ts:20` 的 `BACKGROUND_DISCONNECT_MS = 4000`：RN 一进后台 4 秒就
// 主动断开，回前台重连，它同样不在后台维持长连。本文件按同一时序实现，两边行为一致。
//
// 以后要换方案（比如接 Push Kit 后改成"后台完全不连、只等推送唤醒"），**只改这个文件**；
// 业务代码只认 `onAppBackground() / onAppForeground()` 两个入口。

import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DeviceIdentity, SavedComputer } from '../data/Models';
import { loadActiveComputer, loadIdentity } from '../data/Store';
import { TeamStore } from '../data/TeamStore';
import {
  emptyLiveSnapshot, LiveChatTarget, LiveOptions, LivePrefs, LiveResult, LiveSnapshot,
  LIVE_DEBOUNCE_MS, LIVE_MIN_INTERVAL_MS, liveRefreshDelay, reduceLiveActivity, settleRemainingMs
} from '../data/LiveActivity';
import { NoticeCenter } from './NoticeCenter';
import { LiveView } from './LiveView';
import { AppState } from '../common/AppState';
import { hasActiveTransferHolds, onTransferHoldsIdle } from '../data/TransferHold';

const DOMAIN: number = 0x4453;
const TAG: string = 'BackgroundPolicy';

/** 与 RN `BACKGROUND_DISCONNECT_MS` 对齐：退后台 4s 后断链。 */
const BACKGROUND_GRACE_MS: number = 4000;

function errorCodeOf(failure: Object): number {
  const error = failure as BusinessError;
  if (error !== undefined && error.code !== undefined) {
    return error.code;
  }
  return -1;
}

function errorTextOf(failure: Object): string {
  const error = failure as BusinessError;
  if (error !== undefined && error.message !== undefined && error.message.length > 0) {
    return error.message;
  }
  if (failure instanceof Error) {
    return failure.message;
  }
  return 'unknown';
}

/**
 * 后台策略门面。所有方法都**不抛异常**：失败只 hilog + 返回 false/void，
 * 因为调用点在 `EntryAbility.onBackground/onForeground`，那里抛异常很难排查。
 */
export class BackgroundPolicy {
  private static _instance: BackgroundPolicy | undefined = undefined;

  static get instance(): BackgroundPolicy {
    if (BackgroundPolicy._instance === undefined) {
      BackgroundPolicy._instance = new BackgroundPolicy();
    }
    return BackgroundPolicy._instance;
  }

  private store: TeamStore = TeamStore.instance;
  private foreground: boolean = true;
  /** 当前短时任务的 requestId（`-1` = 没有）。 */
  private suspendRequestId: number = -1;
  /** 退后台宽限期的断链定时器（`-1` = 没有）。 */
  private disconnectTimer: number = -1;
  /** C-15：因在飞传输而延后关链路时，挂在「传输结束」上的取消订阅。 */
  private transferIdleUnsub: (() => void) | undefined = undefined;

  // ------------------------------------------------------------ 实况（US1）
  private live: LiveView = LiveView.instance();
  /** 上一次归约的快照（settle 停留 / steps 累积都靠它）。 */
  private liveSnapshot: LiveSnapshot = emptyLiveSnapshot();
  /** 800ms 去抖定时器。 */
  private liveTimer: number = -1;
  /** 结算到点清除的定时器。 */
  private settleTimer: number = -1;
  private lastPushAt: number = 0;
  /** 归约在途：避免并发 start/update。 */
  private pushing: boolean = false;

  private constructor() {
    // 通知偏好与实况共用同一份状态：设置页改开关时由 NoticeCenter 直接驱动这里
    // 的归约（单一来源），关闭总开关则立刻清实况，不需要第二套判定。
    NoticeCenter.instance.setLiveHooks(
      (): void => this.requestLiveRefresh(),
      (): void => this.clearLiveNow());
  }

  // ------------------------------------------------------------ 生命周期入口

  /** 由 `EntryAbility.onForeground()` 调用：取消宽限期、回收短时任务、重连、清实况。 */
  onAppForeground(): void {
    this.foreground = true;
    this.clearDisconnectTimer();
    this.clearTransferWait();
    this.cancelShortLived();
    // FR-003 / Acceptance 4：回到前台立即清掉实况（用户已能看页面）。
    this.clearLiveNow();
    hilog.info(DOMAIN, TAG, 'foreground: grace timer cleared, transient task released');
    this.reconnectIfNeeded();
    // 若仍有在跑的任务，稍后再按当前状态重建（不残留旧实况）。
    this.requestLiveRefresh();
  }

  /** 由 `EntryAbility.onBackground()` 调用：申请短时任务收尾，宽限期后断链。 */
  onAppBackground(): void {
    this.foreground = false;
    hilog.info(DOMAIN, TAG, 'background: request transient task, disconnect after grace');
    this.shortLived('ds-bot: finish in-flight requests').then((ok: boolean) => {
      if (!ok) {
        hilog.warn(DOMAIN, TAG, 'transient task unavailable, in-flight RPC may be cut');
      }
    });
    this.scheduleDisconnect();
    // 退后台后按当前状态更新实况（系统限制只能更新、不能新建）。
    this.requestLiveRefresh();
  }

  // ------------------------------------------------------------ 实况驱动

  /**
   * 状态变化时调用（ChatPage 的 `@Monitor` 与前台/后台切换都会进来）。
   * 800ms 去抖 + 1s 最小间隔，失败静默。
   */
  requestLiveRefresh(): void {
    if (this.liveTimer !== -1) {
      return;
    }
    const elapsed = Date.now() - this.lastPushAt;
    const wait = liveRefreshDelay(elapsed, LIVE_MIN_INTERVAL_MS, LIVE_DEBOUNCE_MS);
    this.liveTimer = setTimeout(() => {
      this.liveTimer = -1;
      void this.reduceAndPush();
    }, wait);
  }

  /** 主动结束实况（回前台 / 登出 / 换电脑）。 */
  clearLiveNow(): void {
    if (this.liveTimer !== -1) {
      clearTimeout(this.liveTimer);
      this.liveTimer = -1;
    }
    if (this.settleTimer !== -1) {
      clearTimeout(this.settleTimer);
      this.settleTimer = -1;
    }
    this.liveSnapshot = emptyLiveSnapshot();
    this.live.clear();
  }

  /** 当前实况快照（诊断/测试用）。 */
  snapshot(): LiveSnapshot {
    return this.liveSnapshot;
  }

  private async reduceAndPush(): Promise<void> {
    if (this.pushing) {
      return;
    }
    this.pushing = true;
    this.lastPushAt = Date.now();
    const prefs = NoticeCenter.instance.snapshot();
    const options = new LiveOptions();
    options.prefs = this.livePrefsOf(prefs.enabled, prefs.liveActivity, prefs.preview);
    options.locale = AppState.instance.lang === 'en' ? 'en' : 'zh';
    options.isForeground = this.foreground;
    options.activeChat = this.activeChatOf();
    options.prev = this.liveSnapshot;
    options.nowMs = Date.now();
    const team = this.store.team;
    try {
      const result: LiveResult = reduceLiveActivity(team, options);
      this.liveSnapshot = result.snapshot;
      await this.live.push(result.payload);
      this.armSettleTimer(result);
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'reduce live activity failed');
    } finally {
      this.pushing = false;
    }
  }

  /** 完成/失败停留到点后清除（15s；停留期内状态变化会重置）。 */
  private armSettleTimer(result: LiveResult): void {
    if (this.settleTimer !== -1) {
      clearTimeout(this.settleTimer);
      this.settleTimer = -1;
    }
    const delay = result.settleDelayMs > 0 ? result.settleDelayMs : settleRemainingMs(result.snapshot, Date.now());
    if (delay <= 0) {
      return;
    }
    const target = result.snapshot.settle;
    if (target === undefined) {
      return;
    }
    const until = target.untilMs;
    this.settleTimer = setTimeout(() => {
      this.settleTimer = -1;
      // 只有当快照仍是同一条结算（未被新状态替换）时才清。
      const current = this.liveSnapshot.settle;
      if (current !== undefined && current.untilMs === until) {
        this.liveSnapshot = emptyLiveSnapshot();
        this.live.clear().catch((): void => undefined);
      }
    }, delay);
  }

  private livePrefsOf(enabled: boolean, liveActivity: boolean, preview: boolean): LivePrefs {
    const prefs = new LivePrefs();
    prefs.enabled = enabled;
    prefs.liveActivity = liveActivity;
    prefs.preview = preview;
    return prefs;
  }

  private activeChatOf(): LiveChatTarget | undefined {
    const key = AppState.instance.activeChatId;
    const at = key.indexOf(':');
    if (at <= 0) {
      return undefined;
    }
    const target = new LiveChatTarget();
    target.kind = key.substring(0, at);
    target.id = key.substring(at + 1);
    return target;
  }


  // ------------------------------------------------------------ 短时任务

  /**
   * 申请短时任务（瞬态任务）。用途**仅限**「退到后台后把手上的请求收个尾」，
   * 不是拿它续长连：系统上限 3 分钟（低电量 1 分钟），到点会回调并在随后冻结进程。
   *
   * @returns 是否申请成功。失败（当日配额用完 9900002、参数校验失败 9900001）只记日志。
   */
  async shortLived(reason: string): Promise<boolean> {
    if (this.suspendRequestId !== -1) {
      // 已有在跑的任务：不重复申请（重复申请会占配额）。
      return true;
    }
    try {
      const info: backgroundTaskManager.DelaySuspendInfo =
        backgroundTaskManager.requestSuspendDelay(reason, () => {
          hilog.info(DOMAIN, TAG, 'transient task expiring, finishing up');
        });
      this.suspendRequestId = info.requestId;
      hilog.info(DOMAIN, TAG, 'transient task granted: id=%{public}d budget=%{public}dms',
        info.requestId, info.actualDelayTime);
      return true;
    } catch (failure) {
      hilog.warn(DOMAIN, TAG, 'requestSuspendDelay failed code=%{public}d msg=%{public}s',
        errorCodeOf(failure), errorTextOf(failure));
      this.suspendRequestId = -1;
      return false;
    }
  }

  /** 回到前台时把没到期的短时任务还回去（不还也不报错，但会占当日配额）。 */
  cancelShortLived(): void {
    const requestId = this.suspendRequestId;
    if (requestId === -1) {
      return;
    }
    this.suspendRequestId = -1;
    try {
      backgroundTaskManager.cancelSuspendDelay(requestId);
      hilog.info(DOMAIN, TAG, 'transient task released id=%{public}d', requestId);
    } catch (failure) {
      hilog.warn(DOMAIN, TAG, 'cancelSuspendDelay failed code=%{public}d', errorCodeOf(failure));
    }
  }

  // ------------------------------------------------------------ 诊断

  /** 诊断用：一行状态，页面/日志都能读。 */
  describe(): string {
    const state = this.foreground ? '前台' : '后台';
    const transient = this.suspendRequestId !== -1 ? '短时任务进行中' : '无短时任务';
    return state + ' · ' + transient + ' · 退后台 4s 断链';
  }

  // ------------------------------------------------------------ 内部

  private scheduleDisconnect(): void {
    this.clearDisconnectTimer();
    this.disconnectTimer = setTimeout(() => {
      this.disconnectTimer = -1;
      if (this.foreground) {
        return;
      }
      this.closeLinkOrDefer();
    }, BACKGROUND_GRACE_MS);
  }

  /**
   * C-15：宽限期到点后关链路 —— 但若有**在飞的分块下载/上传**（`hasActiveTransferHolds()`），
   * 先**延后**，挂到 `onTransferHoldsIdle` 上，等传输全部结束再重跑本方法关链路。
   */
  private closeLinkOrDefer(): void {
    if (this.foreground) {
      return;
    }
    if (hasActiveTransferHolds()) {
      if (this.transferIdleUnsub !== undefined) {
        // 已经在等：不重复挂监听。
        return;
      }
      hilog.info(DOMAIN, TAG, 'link close deferred: transfer holds active');
      this.transferIdleUnsub = onTransferHoldsIdle(() => {
        const unsub = this.transferIdleUnsub;
        this.transferIdleUnsub = undefined;
        if (unsub !== undefined) {
          unsub();
        }
        // 到点仍在后台才关；期间回前台则放弃（`onAppForeground` 已清定时器/监听）。
        this.closeLinkOrDefer();
      });
      return;
    }
    this.store.stop();
    hilog.info(DOMAIN, TAG, 'link closed after %{public}dms background grace', BACKGROUND_GRACE_MS);
  }

  /** 取消「等在飞传输结束」的挂单（回前台 / 主动取消时）。 */
  private clearTransferWait(): void {
    const unsub = this.transferIdleUnsub;
    this.transferIdleUnsub = undefined;
    if (unsub !== undefined) {
      unsub();
    }
  }

  private clearDisconnectTimer(): void {
    if (this.disconnectTimer !== -1) {
      clearTimeout(this.disconnectTimer);
      this.disconnectTimer = -1;
    }
  }

  /**
   * 回前台重连。`TeamStore.stop()` 会把 `stopped` 置真，此时 `probe()` 不会自己连，
   * 所以这里重新 `start(computer, identity)`（`start` 在已有连接时是幂等的）。
   */
  private async reconnectIfNeeded(): Promise<void> {
    try {
      const computer: SavedComputer | undefined = await loadActiveComputer();
      if (computer === undefined) {
        return;
      }
      const identity: DeviceIdentity = await loadIdentity();
      this.store.start(computer, identity);
      hilog.info(DOMAIN, TAG, 'foreground: link resumed for %{public}s', computer.name);
    } catch (failure) {
      hilog.warn(DOMAIN, TAG, 'reconnect failed: %{public}s', errorTextOf(failure));
    }
  }
}
