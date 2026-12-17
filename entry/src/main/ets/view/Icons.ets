// 通用线条图标（RN `mobile/src/ui/icons.tsx` v0.4.12 的鸿蒙映射，T055）。
//
// RN 用 react-native-svg 画 20×20 / 18×18 / 16×16 的 path；这里用 ArkUI
// `Shape` + `Path` 逐条照搬同一份 path 数据（`Shape.viewPort` 把 viewBox 坐标缩放
// 到目标尺寸），描边宽度按 `strokeWidth * size / viewBox` 折算，视觉与 RN 一致。
//
// 只落 RN v0.4.12 相对 v0.4.7 新增/在用且工程里缺的图标：
//   InboxIcon / FileIcon / CloseIcon / GoogleIcon / GitHubIcon / ZhihuIcon /
//   CloudProviderIcon。
// RN 的 ImageIcon 只用于 iOS 的 composer 内联附件菜单（android 走 Alert.alert，
// 鸿蒙走 ActionSheet），本工程没有调用点，故不建（D-077）。
// （marks.tsx 本版只有 import 路径从 client/ 改 shared/，图形无变化，不需要跟随。）

/** 托盘（RN `InboxIcon`）：抽屉头部「收件箱」圆钮与「需要你」空态共用。 */
@ComponentV2
export struct IconInbox {
  @Param markSize: number = 16;
  @Param color: string = '#586071';

  build() {
    Shape() {
      Path({
        commands: 'M3.5 11.5L5.2 4.8A1.5 1.5 0 0 1 6.65 3.7h6.7a1.5 1.5 0 0 1 1.45 1.1l1.7 6.7'
      })
        .fill(Color.Transparent)
        .stroke(this.color)
        .strokeWidth(this.markSize * 0.08)
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
      Path({
        commands: 'M3.5 11.5h3.6l1.1 2h3.6l1.1-2h3.6v3.3a1.5 1.5 0 0 1-1.5 1.5H5a1.5 1.5 0 0 1-1.5-1.5v-3.3z'
      })
        .fill(Color.Transparent)
        .stroke(this.color)
        .strokeWidth(this.markSize * 0.08)
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
    }
    .viewPort({ x: 0, y: 0, width: 20, height: 20 })
    .width(this.markSize)
    .height(this.markSize)
  }
}

/** 文件（RN `FileIcon`）：附件菜单「文件」与文件条。 */
@ComponentV2
export struct IconFile {
  @Param markSize: number = 18;
  @Param color: string = '#586071';

  build() {
    Shape() {
      Path({
        commands: 'M6 3h5.5L15.5 7v10a1.5 1.5 0 0 1-1.5 1.5H6A1.5 1.5 0 0 1 4.5 17V4.5A1.5 1.5 0 0 1 6 3Z'
      })
        .fill(Color.Transparent)
        .stroke(this.color)
        .strokeWidth(this.markSize * 0.08)
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
      Path({ commands: 'M11.5 3v4h4' })
        .fill(Color.Transparent)
        .stroke(this.color)
        .strokeWidth(this.markSize * 0.08)
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
    }
    .viewPort({ x: 0, y: 0, width: 20, height: 20 })
    .width(this.markSize)
    .height(this.markSize)
  }
}

/** 关闭叉（RN `CloseIcon`）：Release Notes 弹层、附件移除钮。 */
@ComponentV2
export struct IconClose {
  @Param markSize: number = 18;
  @Param color: string = '#586071';

  build() {
    Shape() {
      Path({ commands: 'M5 5l10 10M15 5L5 15' })
        .fill(Color.Transparent)
        .stroke(this.color)
        .strokeWidth(this.markSize * 0.08)
        .strokeLineCap(LineCapStyle.Round)
    }
    .viewPort({ x: 0, y: 0, width: 20, height: 20 })
    .width(this.markSize)
    .height(this.markSize)
  }
}

/** 置顶图钉（RN `PinMarkIcon`，实心、整体顺时针 45°）。 */
@ComponentV2
export struct IconPin {
  @Param markSize: number = 12;
  @Param color: string = '#586071';

  build() {
    Shape() {
      Path({
        commands: 'M8 2.5h4a.9.9 0 0 1 0 1.8h-.4v4.1c0 1.4 1.1 2.6 2.6 3.1l.7.3v1.5H5.1v-1.5l.7-.3c1.5-.5 2.6-1.7 2.6-3.1V4.3H8a.9.9 0 0 1 0-1.8z'
      })
        .fill(this.color)
      Path({ commands: 'M9.35 13.3h1.3v3.6L10 18l-.65-1.1z' })
        .fill(this.color)
    }
    .viewPort({ x: 0, y: 0, width: 20, height: 20 })
    .width(this.markSize)
    .height(this.markSize)
    .rotate({ angle: 45 })
  }
}

/** 「更多」三点（RN `view.tsx:635` 的「…」更多菜单钮；R8 禁止用字符当图标）。 */
@ComponentV2
export struct IconMore {
  @Param markSize: number = 18;
  @Param color: string = '#586071';

  build() {
    Row({ space: this.markSize * 0.12 }) {
      Row()
        .width(this.markSize * 0.14)
        .height(this.markSize * 0.14)
        .borderRadius(this.markSize * 0.07)
        .backgroundColor(this.color)
      Row()
        .width(this.markSize * 0.14)
        .height(this.markSize * 0.14)
        .borderRadius(this.markSize * 0.07)
        .backgroundColor(this.color)
      Row()
        .width(this.markSize * 0.14)
        .height(this.markSize * 0.14)
        .borderRadius(this.markSize * 0.07)
        .backgroundColor(this.color)
    }
    .width(this.markSize)
    .height(this.markSize)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
  }
}

/** Main Bot 星标（RN `MainStarIcon`，20×20 path）。`rim` 用不透明色描一圈，
 *  把星从下面的头像上「托」出来（ui-standard §8；RN 的 `strokeWidth 2.6` +
 *  `strokeLinejoin round`）。不传 `rim` 时只画实心星。 */
const MAIN_STAR_PATH: string =
  'M10 2.4l2.29 5.04 5.51.63-4.09 3.74 1.11 5.42L10 14.5l-4.82 2.73 1.11-5.42L2.2 8.07l5.51-.63z';

@ComponentV2
export struct MainStarIcon {
  @Param markSize: number = 16;
  @Param color: string = '#ff9800';
  /** 不透明描边色（头像角标传容器底色 ring）。 */
  @Param rim: string = '';

  build() {
    Shape() {
      Path({ commands: MAIN_STAR_PATH })
        .fill(this.rim.length > 0 ? this.rim : '#00000000')
        .stroke(this.rim.length > 0 ? this.rim : '#00000000')
        .strokeWidth(this.rim.length > 0 ? this.markSize * 0.13 : 0)
        .strokeLineJoin(LineJoinStyle.Round)
      Path({ commands: MAIN_STAR_PATH })
        .fill(this.color)
    }
    .viewPort({ x: 0, y: 0, width: 20, height: 20 })
    .width(this.markSize)
    .height(this.markSize)
  }
}

/** Google 四色徽标（RN `GoogleIcon`，18×18）。 */
@ComponentV2
export struct IconGoogle {
  @Param markSize: number = 16;

  build() {
    Shape() {
      Path({
        commands: 'M17.64 9.205c0-.639-.057-1.252-.164-1.841H9v3.481h4.844a4.14 4.14 0 0 1-1.796 2.716v2.259h2.908c1.702-1.567 2.684-3.875 2.684-6.615z'
      })
        .fill('#4285F4')
      Path({
        commands: 'M9 18c2.43 0 4.467-.806 5.956-2.18l-2.908-2.259c-.806.54-1.837.86-3.048.86-2.344 0-4.328-1.584-5.036-3.711H.957v2.332A8.997 8.997 0 0 0 9 18z'
      })
        .fill('#34A853')
      Path({
        commands: 'M3.964 10.71A5.41 5.41 0 0 1 3.682 9c0-.593.102-1.17.282-1.71V4.958H.957A8.996 8.996 0 0 0 0 9c0 1.452.348 2.827.957 4.042l3.007-2.332z'
      })
        .fill('#FBBC05')
      Path({
        commands: 'M9 3.58c1.321 0 2.508.454 3.44 1.345l2.582-2.58C13.463.891 11.426 0 9 0A8.997 8.997 0 0 0 .957 4.958L3.964 7.29C4.672 5.163 6.656 3.58 9 3.58z'
      })
        .fill('#EA4335')
    }
    .viewPort({ x: 0, y: 0, width: 18, height: 18 })
    .width(this.markSize)
    .height(this.markSize)
  }
}

const GITHUB_MARK: string =
  'M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 ' +
  '0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53' +
  '.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 ' +
  '0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27.68 0 1.36.09 2 .27 ' +
  '1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95' +
  '.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.013 8.013 0 0 0 16 8c0-4.42-3.58-8-8-8z';

/** GitHub 徽标（RN `GitHubIcon`，16×16 实心）。 */
@ComponentV2
export struct IconGitHub {
  @Param markSize: number = 16;
  @Param color: string = '#3A3F49';

  build() {
    Shape() {
      Path({ commands: GITHUB_MARK })
        .fill(this.color)
    }
    .viewPort({ x: 0, y: 0, width: 16, height: 16 })
    .width(this.markSize)
    .height(this.markSize)
  }
}

/** 知乎徽标（RN `ZhihuIcon`，16×16 描边，暗色用亮蓝）。 */
@ComponentV2
export struct IconZhihu {
  @Param markSize: number = 16;
  @Param color: string = '#0066FF';

  build() {
    Shape() {
      Path({
        commands: 'M3.5 2.5 2.4 6M2.8 4.6h4.4M2 8.2h5.4M5 4.6c-.1 3.6-1 6.3-3 8.5M5.2 9.3l2.2 2.4M9.2 4.2h4.4v7.6H9.2z'
      })
        .fill(Color.Transparent)
        .stroke(this.color)
        .strokeWidth(this.markSize * 0.09375)
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
    }
    .viewPort({ x: 0, y: 0, width: 16, height: 16 })
    .width(this.markSize)
    .height(this.markSize)
  }
}

/** 登录方式徽标（RN `CloudProviderIcon`）：google/github/zhihu，其余不画。 */
@ComponentV2
export struct CloudProviderIcon {
  @Param provider: string = '';
  @Param markSize: number = 16;
  @Param color: string = '#3A3F49';
  /** 暗色主题（知乎徽标颜色不同）。 */
  @Param dark: boolean = false;

  build() {
    Column() {
      if (this.provider === 'google') {
        IconGoogle({ markSize: this.markSize })
      } else if (this.provider === 'github') {
        IconGitHub({ markSize: this.markSize, color: this.color })
      } else if (this.provider === 'zhihu') {
        IconZhihu({ markSize: this.markSize, color: this.dark ? '#5b9cff' : '#0066FF' })
      }
    }
  }
}
