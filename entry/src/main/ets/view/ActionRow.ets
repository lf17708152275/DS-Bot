// 「X is doing…」状态行：Bot 工作时 28px 头像 + 微闪的文本。
// 它是状态行不是卡片 —— 消息列表与输入框之间，除了排队消息行只允许它存在。
// （`mobile/src/screens/chat/action-row.tsx` v0.4.12 的移植；
// shimmer 常量与初值逻辑来自 `chat/shimmer.ts`，供对拍单测直接覆盖。）

import { Palette } from '../common/Theme';
import { Bot } from '../data/Models';
import { lookColor, lookShape } from '../common/Characters';
import { AvatarView, storedColor, storedShape } from './Avatar';

// shimmer.ts 常量，原值保留。
export const SHIMMER_MIN_OPACITY: number = 0.35;
export const SHIMMER_MAX_OPACITY: number = 1;
export const SHIMMER_STATIC_OPACITY: number = 1;
export const SHIMMER_PHASE_MS: number = 900;

/**
 * shimmer 初值：动效减弱或未激活 → 静态全不透明；否则从最小值起闪。
 * 本端未接系统「减弱动态效果」偏好（AppState 无此概念），调用方传 false；
 * 保留 `reduced` 形参与 RN 的分支语义一致。
 */
export function initialShimmerOpacity(reduced: boolean, active: boolean = true): number {
  return reduced || !active ? SHIMMER_STATIC_OPACITY : SHIMMER_MIN_OPACITY;
}

@ComponentV2
export struct ActionRow {
  @Param bot: Bot = new Bot();
  /** 「正在做什么」短语，不带省略号（RN 由组件补「…」）。 */
  @Param doing: string = '';
  /**
   * 头像活动状态（RN `state`，默认 'thinking'）。头像 live-mark 属已登记未移植的
   * L3-24 层级（见 03 台账）：本端头像保持静态，活动指示由文本 shimmer 承担；
   * 参数保留是为了与 RN 的接口与调用点一一对应。
   */
  @Param state: string = 'thinking';
  @Param palette: Palette = new Palette();
  @Param dark: boolean = false;
  /** false = 整行不参与触摸、文本静止（RN `pointerEvents:'none'` + 静态 shimmer）。 */
  @Param active: boolean = true;
  /** 整行不透明度（RN 的 `opacity` Animated.Value），由 ChatPage 的出入场动画驱动。 */
  @Param containerOpacity: number = 1;

  @Local shimmerOpacity: number = SHIMMER_STATIC_OPACITY;

  /** onAppear 之后才允许起动画（aboutToAppear 阶段拿不到稳定 UIContext）。 */
  private ready: boolean = false;

  aboutToAppear(): void {
    this.shimmerOpacity = initialShimmerOpacity(false, this.active);
  }

  @Monitor('active')
  onActiveChange(): void {
    // RN：useEffect 依赖 active，翻转即重启/停掉 shimmer 循环。
    this.applyShimmer();
  }

  /** RN `startShimmerLoop`：先瞬移到相位起点，再起 min↔max 的无限往返。 */
  private startShimmer(): void {
    this.getUIContext().animateTo({ duration: 0, curve: Curve.Linear }, () => {
      this.shimmerOpacity = SHIMMER_MIN_OPACITY;
    });
    this.getUIContext().animateTo({
      duration: SHIMMER_PHASE_MS,
      curve: Curve.Linear,
      iterations: -1,
      playMode: PlayMode.Alternate
    }, () => {
      this.shimmerOpacity = SHIMMER_MAX_OPACITY;
    });
  }

  /** RN 的静态分支：`value.setValue(SHIMMER_STATIC_OPACITY)` 后不再循环。 */
  private stopShimmer(): void {
    this.getUIContext().animateTo({ duration: 0, curve: Curve.Linear }, () => {
      this.shimmerOpacity = SHIMMER_STATIC_OPACITY;
    });
  }

  private applyShimmer(): void {
    if (!this.ready) {
      return;
    }
    if (this.active) {
      this.startShimmer();
    } else {
      this.stopShimmer();
    }
  }

  private botImage(): string {
    if (this.bot.avatar !== undefined && this.bot.avatar.image !== undefined) {
      return this.bot.avatar.image;
    }
    return '';
  }

  build() {
    Row() {
      // RN：<Avatar bot size={28} ring={p.main} badge={false} state live pokeable />。
      // badge=false 已接（三种角标都不画，D-077/D-080）；live-mark 动画引擎仍未移植。
      AvatarView({
        palette: this.palette,
        name: this.bot.name,
        image: this.botImage(),
        shape: lookShape(this.bot.id, storedShape(this.bot.avatar)),
        color: lookColor(this.bot.id, storedColor(this.bot.color)),
        avatarSize: 28,
        dark: this.dark,
        state: this.state, badge: false, ring: this.palette.card, live: true
      })
      // type.rowPreview：fontSize 14 / lineHeight 20 / weight 400。
      Text(this.doing + '…')
        .fontSize(14)
        .lineHeight(20)
        .fontColor(this.palette.ink2)
        .margin({ left: 8 })
        .flexGrow(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .opacity(this.shimmerOpacity)
    }
    .width('100%')
    .height(36)
    .margin({ left: 12, right: 12 })
    .alignItems(VerticalAlign.Center)
    .opacity(this.containerOpacity)
    // RN active → pointerEvents 'box-none'（自身不是触摸目标、下层仍可命中），
    // 非 active → 'none'。本端子节点无手势，Transparent ≈ box-none。
    .hitTestBehavior(this.active ? HitTestMode.Transparent : HitTestMode.None)
    .onAppear(() => {
      this.ready = true;
      this.applyShimmer();
    })
  }
}
