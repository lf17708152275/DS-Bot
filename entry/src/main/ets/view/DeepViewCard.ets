// 手机端唯一的卡片载体（`mobile/src/ui/DeepViewCard.tsx` v0.4.12 的移植，T022）：
// 聊天尾部、transcript 与「等你处理」里的每张请求 / 批准 / 提问 / 学习 / 已定案卡都套
// 这层帧再渲染自己的内容 —— 没有任何业务卡自带私有外壳。帧、标题行、按钮行归这里；
// 业务 body（`view/PendingCards.ets`）只出内容。
//
// ArkUI 映射（差异台账 D-054）：
// - ReactNode `detail` / `badge` 收窄成文本参数：`detailText`（`''` = 无，`detailSub`
//   true 用 ink3）与 `badgeText`（`''` = 无）；`title` / `error` 同以 `''` 为「不带」。
// - `onDismiss` / `onLongPress` 是恒在 @Event，以 `dismissible` / `longPressable`
//   参数开关渲染分支（RN 用 `undefined` 判断）。
// - `accentInk`（主按钮文字色）按 RN `theme-palette.js:accentInk` 公式本地计算；
//   RN `ink3` → `palette.sub`、`line2`（badge 虚线边）→ `palette.line`。
// - 关闭钮：RN 负 margin 外扩 44×44 触达区，ArkUI 无负 margin，按 44×44 占位；
//   图形用 `view/Icons.ets` 的 `IconClose`（RN `CloseIcon`，T055）。

import { LengthMetrics } from '@kit.ArkUI';
import { Palette } from '../common/Theme';
import { IconClose } from './Icons';

/** 每个卡内操作按钮与行内输入共用的唯一高度（RN `DEEP_VIEW_ACTION_HEIGHT`）。 */
export const DEEP_VIEW_ACTION_HEIGHT: number = 44;

// ---------------------------------------------------------------- 文字色

const DARK_INK: string = '#141414';

function channelOf(value: number): number {
  const c = value / 255;
  return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
}

function luminanceOf(hex: string): number {
  const r = parseInt(hex.substring(1, 3), 16);
  const g = parseInt(hex.substring(3, 5), 16);
  const b = parseInt(hex.substring(5, 7), 16);
  return 0.2126 * channelOf(r) + 0.7152 * channelOf(g) + 0.0722 * channelOf(b);
}

function contrastOf(a: string, b: string): number {
  const la = luminanceOf(a);
  const lb = luminanceOf(b);
  const hi = la >= lb ? la : lb;
  const lo = la >= lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/** RN `theme-palette.js:accentInk`：白字读得清（≥4.2:1）就用白，亮主色才落近黑。 */
export function accentInkOf(accent: string): string {
  if (contrastOf('#ffffff', accent) >= 4.2) {
    return '#ffffff';
  }
  const la = luminanceOf(accent);
  return (la + 0.05) * (la + 0.05) > 1.05 * (luminanceOf(DARK_INK) + 0.05) ? DARK_INK : '#ffffff';
}

// ---------------------------------------------------------------- 按钮

/** 卡的操作项（RN `DeepViewActionItem`）。 */
export class DeepViewActionItem {
  key: string = '';
  label: string = '';
  /** `'primary' | 'secondary' | 'danger'`。 */
  variant: string = 'secondary';
  disabled: boolean = false;
  /** 默认 true：行内均分（minWidth 104）可换行；单个短按钮可收窄贴标签。 */
  flex: boolean = true;
  onPress: () => void = () => {};
  accessibilityLabel: string = '';
  accessibilityHint: string = '';
}

/**
 * 卡内按钮（RN `DeepViewButton`）。主色底 = `palette.accent`，其余 = `palette.hover`；
 * 禁用 0.35 透明度；primary 文字 600、`accentInk`，danger 文字 `palette.danger`。
 */
@ComponentV2
export struct DeepViewButton {
  @Param label: string = '';
  /** `'primary' | 'secondary' | 'danger'`。 */
  @Param variant: string = 'secondary';
  @Param disabled: boolean = false;
  @Param flex: boolean = true;
  /** 独立控件（表单提交 / 确认）占满整行；行内按钮由 flex 尺寸自己撑。 */
  @Param fullWidth: boolean = false;
  @Param palette: Palette = new Palette();
  @Event onPress: () => void = () => {};

  build() {
    Text(this.label)
      .fontSize(14)
      .lineHeight(18)
      .fontWeight(this.variant === 'primary' ? 600 : 400)
      .fontColor(this.variant === 'primary'
        ? accentInkOf(this.palette.accent)
        : this.variant === 'danger' ? this.palette.danger : this.palette.ink)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .textAlign(TextAlign.Center)
      .backgroundColor(this.variant === 'primary' ? this.palette.accent : this.palette.hover)
      .opacity(this.disabled ? 0.35 : 1)
      .borderRadius(999)
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .constraintSize({
        minHeight: DEEP_VIEW_ACTION_HEIGHT,
        minWidth: this.flex && !this.fullWidth ? 104 : 0,
      })
      .flexGrow(this.flex && !this.fullWidth ? 1 : 0)
      .alignSelf(this.fullWidth ? ItemAlign.Stretch : ItemAlign.Auto)
      .onClick(() => {
        if (!this.disabled) {
          this.onPress();
        }
      })
      .accessibilityText(this.label)
  }
}

/** 按钮行（RN `DeepViewActions`）：换行、间距 8、顶端 12。 */
@ComponentV2
export struct DeepViewActions {
  @Param items: DeepViewActionItem[] = [];
  @Param palette: Palette = new Palette();

  build() {
    Flex({
      wrap: FlexWrap.Wrap,
      space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) },
      alignItems: ItemAlign.Center,
    }) {
      ForEach(this.items, (item: DeepViewActionItem) => {
        DeepViewButton({
          label: item.label,
          variant: item.variant,
          disabled: item.disabled,
          flex: item.flex,
          palette: this.palette,
          onPress: item.onPress,
        })
      }, (item: DeepViewActionItem) => item.key)
    }
    .margin({ top: 12 })
  }
}

// ---------------------------------------------------------------- 徽标 / 密钥名 chip

/** 已定案卡的虚线胶囊（RN `DeepViewBadge`，如「等待批准」）。 */
@ComponentV2
export struct DeepViewBadge {
  @Param label: string = '';
  @Param palette: Palette = new Palette();

  build() {
    Text(this.label)
      .fontSize(12)
      .lineHeight(16)
      .fontColor(this.palette.ink2)
      .border({ width: 1, color: this.palette.line, style: BorderStyle.Dashed })
      .borderRadius(999)
      .padding({ left: 8, right: 8, top: 2, bottom: 2 })
  }
}

/** 密钥名的等宽 chip（RN `DeepViewMetaChip`）：永远看得见「允许」的是哪把钥匙。 */
@ComponentV2
export struct DeepViewMetaChip {
  @Param label: string = '';
  @Param palette: Palette = new Palette();

  build() {
    Text(this.label)
      .fontSize(13)
      .lineHeight(18)
      .fontColor(this.palette.ink)
      .fontFamily('monospace')
      .backgroundColor(this.palette.hover)
      .borderRadius(4)
      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      .alignSelf(ItemAlign.Start)
      .margin({ top: 6 })
  }
}

// ---------------------------------------------------------------- 卡片帧

/**
 * 卡片帧（RN `DeepViewCard`）。`variant`：
 * - `'active'`：待处理、可交互的带框卡（92% 宽，≤560，阴影 + 1px 描边，radius 12）；
 * - `'settled'`：transcript 里的紧凑定案卡（整列宽，radius 16）；
 * - `'unframed'`：无框展示卡（整列宽，无底色）。
 * `tone: 'alert'` = 失败卡的危险描边；`indent` = 群聊 30 缩进（外层 padding）。
 */
@ComponentV2
export struct DeepViewCard {
  /** `'active' | 'settled' | 'unframed'`。 */
  @Param variant: string = 'active';
  @Param indent: boolean = false;
  /** `'default' | 'alert'`。 */
  @Param tone: string = 'default';
  /** `''` = RN 的 undefined（不渲染标题）。 */
  @Param title: string = '';
  /** 标题下的第二行（任务名 / 「旁注」）；`''` = 无。 */
  @Param detailText: string = '';
  /** true = detail 用 ink3（btw「旁注」）；默认 ink2（approval 任务名）。 */
  @Param detailSub: boolean = false;
  /** 右上徽标文案；`''` = 无。 */
  @Param badgeText: string = '';
  @Param dismissible: boolean = false;
  @Param dismissLabel: string = '关闭';
  @Param dismissDisabled: boolean = false;
  /** `''` = 无错误行。 */
  @Param error: string = '';
  @Param actions: DeepViewActionItem[] = [];
  @Param longPressable: boolean = false;
  @Param palette: Palette = new Palette();
  @Event onDismiss: () => void = () => {};
  @Event onLongPress: () => void = () => {};
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  emptyContent() {
  }

  /** 标题行（active / settled 共用）：标题 + 第二行 + 徽标 + 关闭钮。 */
  @Builder
  headRow() {
    if (this.title.length > 0 || this.badgeText.length > 0 || this.dismissible) {
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          if (this.title.length > 0) {
            Text(this.title)
              .fontSize(this.variant === 'active' ? 16 : 13)
              .lineHeight(this.variant === 'active' ? 22 : 18)
              .fontWeight(this.variant === 'active' ? 600 : 500)
              .fontColor(this.variant === 'active'
                ? (this.tone === 'alert' ? this.palette.danger : this.palette.ink)
                : this.palette.ink2)
          }
          if (this.detailText.length > 0) {
            Text(this.detailText)
              .fontSize(12)
              .lineHeight(16)
              .fontColor(this.detailSub ? this.palette.sub : this.palette.ink2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        if (this.badgeText.length > 0) {
          DeepViewBadge({ label: this.badgeText, palette: this.palette })
        }
        if (this.dismissible) {
          Column() {
            IconClose({ markSize: 16, color: this.palette.sub })
          }
          .width(DEEP_VIEW_ACTION_HEIGHT)
          .height(DEEP_VIEW_ACTION_HEIGHT)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .opacity(this.dismissDisabled ? 0.35 : 1)
          .accessibilityText(this.dismissLabel)
          .onClick(() => {
            if (!this.dismissDisabled) {
              this.onDismiss();
            }
          })
        }
      }
      .alignItems(VerticalAlign.Top)
    }
  }

  /** 带框（active / settled）的正文次序：标题行 → 内容 → 错误 → 按钮行。 */
  @Builder
  framedBody() {
    this.headRow()
    this.content()
    if (this.error.length > 0) {
      Text(this.error)
        .fontSize(13)
        .lineHeight(18)
        .fontColor(this.palette.danger)
        .margin({ top: 8 })
    }
    if (this.actions.length > 0) {
      DeepViewActions({ items: this.actions, palette: this.palette })
    }
  }

  @Builder
  cardBody() {
    if (this.variant === 'unframed') {
      Column({ space: 10 }) {
        if (this.title.length > 0) {
          Text(this.title)
            .fontSize(13)
            .lineHeight(18)
            .fontWeight(600)
            .fontColor(this.palette.ink2)
        }
        if (this.detailText.length > 0) {
          Text(this.detailText)
            .fontSize(12)
            .lineHeight(16)
            .fontColor(this.detailSub ? this.palette.sub : this.palette.ink2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        this.content()
        if (this.error.length > 0) {
          Text(this.error)
            .fontSize(13)
            .lineHeight(18)
            .fontColor(this.palette.danger)
            .margin({ top: 4 })
        }
        if (this.actions.length > 0) {
          DeepViewActions({ items: this.actions, palette: this.palette })
        }
      }
      .width('100%')
      .margin({ top: 6, bottom: 6 })
      .gesture(LongPressGesture().onAction(() => {
        if (this.longPressable) {
          this.onLongPress();
        }
      }))
    } else if (this.variant === 'settled') {
      Column({ space: 8 }) {
        this.framedBody()
      }
      .width('100%')
      .margin({ top: 6, bottom: 6 })
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .backgroundColor(this.palette.card)
      .borderRadius(16)
      .border({ width: 1, color: this.palette.line })
      .gesture(LongPressGesture().onAction(() => {
        if (this.longPressable) {
          this.onLongPress();
        }
      }))
    } else {
      Column({ space: 10 }) {
        this.framedBody()
      }
      .alignSelf(ItemAlign.Start)
      .width('92%')
      .constraintSize({ maxWidth: 560 })
      .margin({ top: 4, bottom: 4 })
      .padding(14)
      .backgroundColor(this.palette.card)
      .borderRadius(12)
      .border({ width: 1, color: this.tone === 'alert' ? this.palette.danger : this.palette.line })
      .shadow({ radius: 8, color: 'rgba(0,0,0,0.06)', offsetX: 0, offsetY: 2 })
      .gesture(LongPressGesture().onAction(() => {
        if (this.longPressable) {
          this.onLongPress();
        }
      }))
    }
  }

  build() {
    // 群聊缩进是外层 padding，不是卡的 margin：卡自己的 92% 宽对着缩进后的空间
    // 量，右缘保持与直聊相同的留白（RN 同款约定）。
    if (this.indent) {
      Column() {
        this.cardBody()
      }
      .padding({ left: 30 })
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    } else {
      this.cardBody()
    }
  }
}
