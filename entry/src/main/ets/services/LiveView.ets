// 实况窗封装（Live View Kit）：把 `data/LiveActivity.ets` 的归约结果推给系统。
//
// 平台对应（04 台账 D-088）：
//   - 上游 iOS `ActivityKit` / Android 16 Live Updates / 小米 Focus 的**上层状态语义**
//     （四态 + 标题/正文 + 阶段 + 角标 + 深链）由 `LiveActivity` 统一归约；
//   - 鸿蒙用 Live View Kit 的本地实况窗承载：`liveViewManager.startLiveView` /
//     `updateLiveView` / `stopLiveView`（系统能力 `SystemCapability.LiveView.LiveViewService`，API 11+）。
//
// **降级语义（必须遵守，与 plan D1 一致）**：
//   - 设备/系统没有该能力（`canIUse` 为 false）、用户关闭了实况窗开关、或任一 SDK 调用失败
//     → **静默跳过**：不出实况，不抛给页面，不影响消息收发。
//   - 只有应用在前台才能创建实况窗（系统约束）；后台只能更新已创建的实况。
//   - 完成/失败态停留 15s 后由驱动层调用 `clear()`，这里不自己计时。
//
// 对外只暴露 `push(snapshot)` / `clear()` 两个入口（T011）。

import { liveViewManager } from '@kit.LiveViewKit';
import { wantAgent, WantAgent } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Globals } from '../common/Globals';
import { LiveKind, LivePayload } from '../data/LiveActivity';

const DOMAIN: number = 0x4453;
const TAG: string = 'LiveView';
/** 单实况：固定 id，保证「同一时刻只有一条」。 */
const LIVE_ID: number = 4101;
/** 系统场景：进度类（泛化的「正在做某事」）。 */
const LIVE_EVENT: string = 'PROGRESS';
/** 结束后的通知中心存档时长（秒），与上游 settle 15s 对齐。 */
const KEEP_TIME: number = 15;
/** 进度条节点图标（`/resources/rawfile` 下的文件名）；系统要求节点图标 2~5 个。 */
const NODE_ICON: string = 'liveview_node.png';

/**
 * 实况窗控制器。单例使用（`LiveView.instance()`），避免并发 start/update 打架。
 */
export class LiveView {
  private static shared: LiveView | undefined = undefined;
  private started: boolean = false;
  private capabilityChecked: boolean = false;
  private capable: boolean = false;
  private enabled: boolean = false;
  private sequence: number = 0;
  private lastEventId: string = '';

  static instance(): LiveView {
    if (LiveView.shared === undefined) {
      LiveView.shared = new LiveView();
    }
    return LiveView.shared;
  }

  /** 启动时判定一次能力 + 开关；不可用时所有调用直接跳过。 */
  async init(): Promise<void> {
    if (this.capabilityChecked) {
      return;
    }
    this.capabilityChecked = true;
    this.capable = this.supportsCapability();
    if (!this.capable) {
      hilog.info(DOMAIN, TAG, 'Live View capability unavailable; live activity disabled');
      return;
    }
    try {
      this.enabled = await liveViewManager.isLiveViewEnabled();
    } catch (error) {
      this.enabled = false;
      const err = error as BusinessError;
      hilog.info(DOMAIN, TAG, 'isLiveViewEnabled failed: %{public}d', err.code);
    }
  }

  /** 能力是否可用（不读用户开关）。 */
  supportsCapability(): boolean {
    try {
      return canIUse('SystemCapability.LiveView.LiveViewService');
    } catch (error) {
      return false;
    }
  }

  /** 当前是否真的会出实况（能力 + 开关）。 */
  active(): boolean {
    return this.capable && this.enabled;
  }

  /**
   * 推送一份实况快照。
   * - `snapshot.active === false` 或 `enabled === false` → 结束实况；
   * - 首次 → start，之后 → update（同一 id）；
   * - 任意失败都吞掉（静默降级）。
   */
  async push(snapshot: LivePayload): Promise<void> {
    if (!snapshot.enabled || !snapshot.active) {
      await this.clear();
      return;
    }
    await this.init();
    if (!this.active()) {
      return;
    }
    try {
      const view = await this.build(snapshot, !this.started);
      if (view === undefined) {
        return;
      }
      if (this.started) {
        await liveViewManager.updateLiveView(view);
      } else {
        await liveViewManager.startLiveView(view);
        this.started = true;
        hilog.info(DOMAIN, TAG, 'startLiveView ok id=%{public}d', LIVE_ID);
      }
      this.lastEventId = snapshot.eventId;
    } catch (error) {
      const err = error as BusinessError;
      hilog.info(DOMAIN, TAG, 'push live view failed: %{public}d %{public}s', err.code, err.message);
      // 失败不重试、不抛；下一轮状态变化再试。
    }
  }

  /** 结束并清空实况。重复调用安全。 */
  async clear(): Promise<void> {
    if (!this.started) {
      return;
    }
    this.started = false;
    if (!this.capable) {
      return;
    }
    try {
      const view = await this.build(undefined, false);
      if (view !== undefined) {
        await liveViewManager.stopLiveView(view);
      }
    } catch (error) {
      const err = error as BusinessError;
      hilog.info(DOMAIN, TAG, 'stopLiveView failed: %{public}d %{public}s', err.code, err.message);
    }
    this.lastEventId = '';
  }

  // ---------------------------------------------------------------- 构造 LiveView

  private async build(snapshot: LivePayload | undefined, forCreate: boolean): Promise<liveViewManager.LiveView | undefined> {
    // 创建时 clickAction 必填；更新/结束不必（拿不到就省略）。
    let clickAction: WantAgent | undefined = undefined;
    if (forCreate) {
      clickAction = await this.clickAction(snapshot);
      if (clickAction === undefined) {
        return undefined;
      }
    } else {
      clickAction = await this.clickAction(snapshot);
    }
    this.sequence += 1;
    const title = snapshot === undefined || snapshot.title.length === 0 ? 'DS Bot' : snapshot.title;
    const text = snapshot === undefined ? '' : snapshot.text;
    const chip = snapshot === undefined ? '' : snapshot.chip;
    const accent = snapshot === undefined || snapshot.accentHex.length === 0
      ? '#FF4D6BFE' : this.withAlpha(snapshot.accentHex);
    const status = snapshot === undefined ? 0 : 1;
    // 系统参数校验：`primary.content[].text` 与胶囊 `title`/`content` 不能为空串，
    // 缺失时回退到标题，避免 401（Parameter error）。
    const safeText = text.length === 0 ? title : text;
    const safeChip = chip.length === 0 ? title : chip;
    // `event: PROGRESS` 场景系统强制要求 `primary.layoutData`（否则 startLiveView 返回
    // 401 "The type of primary.layoutData must be LayoutData"），这里给进度型扩展区；
    // 未知进度用 0，结束态用 100。
    const layout: liveViewManager.ProgressLayout = {
      layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_PROGRESS,
      progress: status === 0 ? 100 : 0,
      color: accent,
      backgroundColor: '#33FFFFFF',
      // 系统对 `LAYOUT_TYPE_PROGRESS` 强制要求 2~5 个节点图标，缺失同样返回 401。
      nodeIcons: [NODE_ICON, NODE_ICON]
    };
    const primary: liveViewManager.PrimaryData = {
      title: title,
      content: [{ text: safeText }],
      keepTime: KEEP_TIME,
      layoutData: layout
    };
    if (clickAction !== undefined) {
      primary.clickAction = clickAction;
    }
    const capsule: liveViewManager.TextCapsule = {
      type: liveViewManager.CapsuleType.CAPSULE_TYPE_TEXT,
      status: status,
      // 系统要求胶囊必须带图标（缺失同样 401）。
      icon: NODE_ICON,
      title: safeChip,
      content: safeText,
      backgroundColor: accent
    };
    const data: liveViewManager.LiveViewData = {
      primary: primary,
      capsule: capsule
    };
    const view: liveViewManager.LiveView = {
      id: LIVE_ID,
      event: LIVE_EVENT,
      sequence: this.sequence,
      isMute: true,
      liveViewData: data
    };
    return view;
  }

  /** 点按实况拉起应用并落到对应会话；拿不到 context 时返回 undefined。 */
  private async clickAction(snapshot: LivePayload | undefined): Promise<WantAgent | undefined> {
    const ctx = Globals.context;
    if (ctx === undefined) {
      return undefined;
    }
    const uri = snapshot === undefined ? '' : snapshot.deepLink;
    const info: wantAgent.WantAgentInfo = {
      wants: [{
        bundleName: ctx.applicationInfo.name,
        abilityName: 'EntryAbility',
        uri: uri
      }],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: LIVE_ID,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    try {
      return await wantAgent.getWantAgent(info);
    } catch (error) {
      return undefined;
    }
  }

  /** `#RRGGBB` → `#AARRGGBB`（系统要求带 alpha）。 */
  private withAlpha(hex: string): string {
    if (/^#[0-9a-fA-F]{8}$/u.test(hex)) {
      return hex;
    }
    if (/^#[0-9a-fA-F]{6}$/u.test(hex)) {
      return `#FF${hex.substring(1)}`;
    }
    return '#FF4D6BFE';
  }

  /** 供测试/诊断：当前是否已 start。 */
  isStarted(): boolean {
    return this.started;
  }

  /** 完成/失败态的 kind 是否仍应展示（驱动层用）。 */
  static isSettled(kind: string): boolean {
    return kind === LiveKind.DONE || kind === LiveKind.FAILED;
  }
}
