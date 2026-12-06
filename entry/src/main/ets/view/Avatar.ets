import { Palette } from '../common/Theme';
import { AvatarInfo } from '../data/Models';
import { CharacterMark } from './CharacterMark';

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
  @Param avatarSize: number = 40;
  /** 首字母兜底时用的底色。 */
  @Param tint: string = '';
  @Param dark: boolean = false;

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
