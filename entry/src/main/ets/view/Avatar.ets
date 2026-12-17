import { Palette } from '../common/Theme';
import { AvatarInfo } from '../data/Models';
import { badgeOf } from '../data/WorkMarks';
import { CharacterMark } from './CharacterMark';
import { MainStarIcon } from './Icons';

/**
 * 头像 —— 对应 RN `ui/marks.tsx` 的 `Avatar`。
 *
 * 三个档次与 RN 同序：自定义图片（`avatar.image`，data: URI）→ 角色图形
 * （`avatar.shape` / 由 id 推导）→ 首字母色块兜底（Agent 之类没有角色的对象）。
 *
 * 注意角色图形**没有圆形底色**：RN 的画法就是剪影直接落在页面上，眼睛是挖空的。
 */

function channelLin(v: number): number {
  return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
}

function luminanceOf(hex: string): number {
  const h = hex.replace('#', '');
  if (h.length < 6) {
    return 0;
  }
  const r = parseInt(h.substring(0, 2), 16) / 255;
  const g = parseInt(h.substring(2, 4), 16) / 255;
  const b = parseInt(h.substring(4, 6), 16) / 255;
  return 0.2126 * channelLin(r) + 0.7152 * channelLin(g) + 0.0722 * channelLin(b);
}

@ComponentV2
export struct AvatarView {
  @Param palette: Palette = new Palette();
  @Param name: string = '';
  @Param image: string = '';
  /** 角色形状 id；留空则退回首字母色块。 */
  @Param shape: string = '';
  /** 角色墨色；空 = 由 `shape` 的宿主补默认值。 */
  @Param color: string = '';
  @Param avatarSize: number = 44;
  /** 首字母兜底时用的底色。 */
  @Param tint: string = '';
  @Param dark: boolean = false;

  // ---- 状态角标（RN `marks.tsx:103-131` Avatar 的 badge 段）----
  /**
   * Bot 的标记态（`data/WorkMarks.botMarkState` 的产物）。空串 = RN 的
   * `undefined`：按 `waiting`/`working` 推导。
   */
  @Param state: string = '';
  @Param working: boolean = false;
  @Param waiting: boolean = false;
  /** Main Bot：没有 alert/working 时戴星标。 */
  @Param main: boolean = false;
  /** `false` 时三种角标全部不画（RN：头部胶囊/详情页的 `badge={false}`）。 */
  @Param badge: boolean = true;
  /** 角标/星标描边色，用容器底色把角标从头像上隔开（RN 的 `ring`）。空 = 卡片色。 */
  @Param ring: string = '';
  /**
   * RN 的活体动效开关。鸿蒙侧尚未移植 avatar/LiveMark 动画引擎（D-077），
   * 这里保留接口、绘制仍是静态角色图；调用点按 RN 传 `live` 不改视觉。
   */
  @Param live: boolean = false;

  /** RN `badgeOf`：`state ?? (waiting ? 'alert' : working ? 'working' : 'idle')`。 */
  private doing(): string {
    if (this.state.length > 0) {
      return this.state;
    }
    if (this.waiting) {
      return 'alert';
    }
    if (this.working) {
      return 'working';
    }
    return 'idle';
  }

  /** RN `avatarBadge` + `badgeOf`：等回复 > 工作中 > 星标；`admin` 在手机上不画。 */
  private badgeKind(): string {
    return badgeOf(this.doing(), false, false, this.main, this.badge);
  }

  private ringColor(): string {
    return this.ring.length > 0 ? this.ring : this.palette.card;
  }

  /** RN `Math.round(Math.min(22, Math.max(14, size * 0.36)))`。 */
  private starSize(): number {
    return Math.round(Math.min(22, Math.max(14, this.avatarSize * 0.36)));
  }

  /** RN `Math.round(size * 0.27)`。 */
  private dotSize(): number {
    return Math.round(this.avatarSize * 0.27);
  }

  @Builder
  alertBadge() {
    // 外圈 = ring 底 + `dot+4`，右下 -2；内芯 `dot` px 蓝点 #4d6bfe，白色「?」。
    Stack({ alignContent: Alignment.Center }) {
      Stack({ alignContent: Alignment.Center }) {
        Text('?')
          .fontSize(this.dotSize() * 0.66)
          .fontColor('#FFFFFF')
          .fontWeight(FontWeight.Bold)
          .textAlign(TextAlign.Center)
      }
      .width(this.dotSize())
      .height(this.dotSize())
      .borderRadius(this.dotSize() / 2)
      .backgroundColor('#4d6bfe')
    }
    .width(this.dotSize() + 4)
    .height(this.dotSize() + 4)
    .borderRadius((this.dotSize() + 4) / 2)
    .backgroundColor(this.ringColor())
    .position({ x: this.avatarSize - this.dotSize() - 4 + 2, y: this.avatarSize - this.dotSize() - 4 + 2 })
  }

  @Builder
  workingBadge() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width(this.dotSize() * 0.67)
        .height(this.dotSize() * 0.67)
        .borderRadius(this.dotSize())
        .backgroundColor('#00c972')
    }
    .width(this.dotSize() + 4)
    .height(this.dotSize() + 4)
    .borderRadius((this.dotSize() + 4) / 2)
    .backgroundColor(this.ringColor())
    .position({ x: this.avatarSize - this.dotSize() - 4, y: this.avatarSize - this.dotSize() - 4 })
  }

  @Builder
  mainBadge() {
    Stack({ alignContent: Alignment.Center }) {
      MainStarIcon({ markSize: this.starSize(), rim: this.ringColor(), color: '#ff9800' })
    }
    .width(this.starSize() + 3)
    .height(this.starSize() + 3)
    .position({ x: this.avatarSize - this.starSize() - 3 + 2, y: this.avatarSize - this.starSize() - 3 + 2 })
  }

  private initial(): string {
    if (this.name.length === 0) {
      return '?';
    }
    return this.name.substring(0, 1).toUpperCase();
  }

  private hasImage(): boolean {
    return this.image.startsWith('data:') || this.image.startsWith('http');
  }

  private hasCharacter(): boolean {
    return this.shape.length > 0;
  }

  private tintOf(): string {
    return this.tint.length > 0 ? this.tint : this.palette.accent;
  }

  private initialColor(): string {
    return luminanceOf(this.tintOf()) > 0.32 ? this.palette.avatarInk : this.palette.avatarText;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.hasImage()) {
        Image(this.image)
          .width(this.avatarSize)
          .height(this.avatarSize)
          .borderRadius(this.avatarSize / 2)
          .objectFit(ImageFit.Cover)
      } else if (this.hasCharacter()) {
        CharacterMark({
          shape: this.shape,
          color: this.color.length > 0 ? this.color : 'gray',
          markSize: this.avatarSize,
          dark: this.dark
        })
      } else {
        Column() {
          Text(this.initial())
            .fontSize(this.avatarSize * 0.42)
            .fontColor(this.initialColor())
            .fontWeight(FontWeight.Bold)
        }
        .width(this.avatarSize)
        .height(this.avatarSize)
        .borderRadius(this.avatarSize / 2)
        .backgroundColor(this.tintOf())
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      }

      if (this.badgeKind() === 'alert') {
        this.alertBadge()
      } else if (this.badgeKind() === 'working') {
        this.workingBadge()
      } else if (this.badgeKind() === 'main') {
        this.mainBadge()
      }
    }
    .width(this.avatarSize)
    .height(this.avatarSize)
    .accessibilityLevel('no')
  }
}

/** 从 `avatar` 里取存的形状（没有就是空串，交给 id 推导）。 */
export function storedShape(avatar: AvatarInfo | undefined): string {
  if (avatar === undefined || avatar.shape === undefined) {
    return '';
  }
  return avatar.shape;
}

/** 从 `color` 字段取存的墨色。 */
export function storedColor(color: string | undefined): string {
  return color === undefined ? '' : color;
}
