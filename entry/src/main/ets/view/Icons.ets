// 通用线条图标（RN `mobile/src/ui/icons.tsx` v0.4.12 的鸿蒙映射，T055）。
//
// ## 为什么不用 `Shape` + `viewPort`
//
// 最初按「`Shape().viewPort(viewBox)` 把 SVG 坐标映射到目标尺寸」实现，实测在 ArkUI 上
// 完全不成立（D-087，2026-12-18 真机复现「收件箱图标变成一个小实心色块」）：
//   1. `Path.commands` 的坐标单位是 **px**，不是 vp —— 直接照抄 viewBox 数字，
//      20 单位的路径在 3.5 密度屏上只有约 4.6vp，看起来就是个色点；
//   2. 没有显式尺寸的 `Path` 不吃 `Shape.viewPort` 的缩放；
//   3. `Path` 默认黑色填充，`.fill(Color.Transparent)` 在该组合下没有生效，
//      描边图标因此退化成实心块。
//
// ## 现在的做法
//
// 代码里把 viewBox 坐标直接换算成 **px**（`vp2px(目标尺寸) / viewBox`），`Path` 按自然
// 尺寸绘制：尺寸确定、不依赖视口缩放的实现差异；填充/描边各自显式设置。
// 多子路径合并到同一条 `commands` 里，保证相对位置不因各自按外接框居中而错位。
//
// RN 的 ImageIcon 只用于 iOS 的 composer 内联附件菜单（android 走 Alert.alert，
// 鸿蒙走 ActionSheet），本工程没有调用点，故不建（D-077）。

/**
 * 把 SVG path 指令按 `k` 等比缩放（用于 viewBox 单位 → px）。
 *
 * Arc 命令 `A rx ry rot largeArc sweep x y` 里 `rot` 与两个 flag 不参与缩放。
 */
export function scalePathCommands(cmds: string, k: number): string {
  const re = new RegExp('[a-zA-Z]|-?(?:\\d+\\.?\\d*|\\.\\d+)', 'g');
  const out: string[] = [];
  let cmd = '';
  let index = 0;
  let match = re.exec(cmds);
  while (match !== null) {
    const token = match[0];
    const isLetter = token.length === 1 && token.toLowerCase() !== token.toUpperCase();
    if (isLetter) {
      cmd = token;
      index = 0;
      out.push(token);
    } else {
      const arc = cmd === 'A' || cmd === 'a';
      const slot = index % 7;
      const keep = arc && (slot === 2 || slot === 3 || slot === 4);
      const value = Number(token);
      out.push(keep ? String(value) : String(Math.round(value * k * 1000) / 1000));
      index += 1;
    }
    match = re.exec(cmds);
  }
  return out.join(' ');
}

/** 描边图标的公共实现：viewBox 坐标 → px，`fill` 关掉、圆头圆角描边。 */
@ComponentV2
struct StrokeIcon {
  @Param cmds: string = '';
  @Param markSize: number = 16;
  @Param color: string = '#586071';
  @Param viewBox: number = 20;
  /** RN 的 `strokeWidth`（viewBox 用户单位）。 */
  @Param strokeUnits: number = 1.6;

  build() {
    Path({
      commands: scalePathCommands(this.cmds, this.getUIContext().vp2px(this.markSize) / this.viewBox)
    })
      .fill(Color.Transparent)
      .stroke(this.color)
      .strokeWidth(this.markSize * this.strokeUnits / this.viewBox)
      .strokeLineCap(LineCapStyle.Round)
      .strokeLineJoin(LineJoinStyle.Round)
  }
}

/** 实心图标的公共实现。 */
@ComponentV2
struct FillIcon {
  @Param cmds: string = '';
  @Param markSize: number = 16;
  @Param color: string = '#3A3F49';
  @Param viewBox: number = 16;

  build() {
    Path({
      commands: scalePathCommands(this.cmds, this.getUIContext().vp2px(this.markSize) / this.viewBox)
    })
      .fill(this.color)
      // ArkUI 的 Path 默认带一条黑色描边，实心图标必须显式关掉，否则会有一圈黑边。
      .strokeWidth(0)
  }
}

/** RN `InboxIcon` 的两条 path（20×20 视野，描边 1.6）。 */
const INBOX_PATHS: string =
  'M3.5 11.5L5.2 4.8A1.5 1.5 0 0 1 6.65 3.7h6.7a1.5 1.5 0 0 1 1.45 1.1l1.7 6.7 ' +
    'M3.5 11.5h3.6l1.1 2h3.6l1.1-2h3.6v3.3a1.5 1.5 0 0 1-1.5 1.5H5a1.5 1.5 0 0 1-1.5-1.5v-3.3z';

/** 托盘（RN `InboxIcon`）：抽屉头部「收件箱」圆钮与「需要你」空态共用。 */
@ComponentV2
export struct IconInbox {
  @Param markSize: number = 16;
  @Param color: string = '#586071';

  build() {
    StrokeIcon({ cmds: INBOX_PATHS, markSize: this.markSize, color: this.color, viewBox: 20, strokeUnits: 1.6 })
  }
}

/** 文件（RN `FileIcon`）：附件菜单「文件」与文件条。 */
const FILE_PATHS: string =
  'M6 3h5.5L15.5 7v10a1.5 1.5 0 0 1-1.5 1.5H6A1.5 1.5 0 0 1 4.5 17V4.5A1.5 1.5 0 0 1 6 3Z ' +
    'M11.5 3v4h4';

@ComponentV2
export struct IconFile {
  @Param markSize: number = 18;
  @Param color: string = '#586071';

  build() {
    StrokeIcon({ cmds: FILE_PATHS, markSize: this.markSize, color: this.color, viewBox: 20, strokeUnits: 1.6 })
  }
}

/** 关闭叉（RN `CloseIcon`）：Release Notes 弹层、附件移除钮。 */
const CLOSE_PATH: string = 'M5 5l10 10M15 5L5 15';

@ComponentV2
export struct IconClose {
  @Param markSize: number = 18;
  @Param color: string = '#586071';

  build() {
    StrokeIcon({ cmds: CLOSE_PATH, markSize: this.markSize, color: this.color, viewBox: 20, strokeUnits: 1.6 })
  }
}

/** 置顶图钉（RN `PinMarkIcon`，实心、整体顺时针 45°）。 */
const PIN_PATHS: string =
  'M8 2.5h4a.9.9 0 0 1 0 1.8h-.4v4.1c0 1.4 1.1 2.6 2.6 3.1l.7.3v1.5H5.1v-1.5l.7-.3' +
    'c1.5-.5 2.6-1.7 2.6-3.1V4.3H8a.9.9 0 0 1 0-1.8z M9.35 13.3h1.3v3.6L10 18l-.65-1.1z';

@ComponentV2
export struct IconPin {
  @Param markSize: number = 12;
  @Param color: string = '#586071';

  build() {
    Stack() {
      FillIcon({ cmds: PIN_PATHS, markSize: this.markSize, color: this.color, viewBox: 20 })
    }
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
    // RN 是**单条 path**：`fill` 主色 + `stroke` 描一圈不透明底色把星从头像上「托」出来
    // （strokeWidth 2.6@20，round join）。拆成两条 path 会因为 `fill` 关不掉而多出黑边。
    Path({
      commands: scalePathCommands(MAIN_STAR_PATH, this.getUIContext().vp2px(this.markSize) / 20)
    })
      .fill(this.color)
      .stroke(this.rim.length > 0 ? this.rim : '#00000000')
      .strokeWidth(this.rim.length > 0 ? this.markSize * 2.6 / 20 : 0)
      .strokeLineJoin(LineJoinStyle.Round)
  }
}

/** Google 四色徽标（RN `GoogleIcon`，18×18）。 */
const GOOGLE_PATHS: string[] = [
  'M17.64 9.205c0-.639-.057-1.252-.164-1.841H9v3.481h4.844a4.14 4.14 0 0 1-1.796 2.716v2.259h2.908c1.702-1.567 2.684-3.875 2.684-6.615z',
  'M9 18c2.43 0 4.467-.806 5.956-2.18l-2.908-2.259c-.806.54-1.837.86-3.048.86-2.344 0-4.328-1.584-5.036-3.711H.957v2.332A8.997 8.997 0 0 0 9 18z',
  'M3.964 10.71A5.41 5.41 0 0 1 3.682 9c0-.593.102-1.17.282-1.71V4.958H.957A8.996 8.996 0 0 0 0 9c0 1.452.348 2.827.957 4.042l3.007-2.332z',
  'M9 3.58c1.321 0 2.508.454 3.44 1.345l2.582-2.58C13.463.891 11.426 0 9 0A8.997 8.997 0 0 0 .957 4.958L3.964 7.29C4.672 5.163 6.656 3.58 9 3.58z'
];
const GOOGLE_COLORS: string[] = ['#4285F4', '#34A853', '#FBBC05', '#EA4335'];

@ComponentV2
export struct IconGoogle {
  @Param markSize: number = 16;

  build() {
    Stack() {
      ForEach(GOOGLE_PATHS, (cmds: string, index: number) => {
        Path({
          commands: scalePathCommands(cmds, this.getUIContext().vp2px(this.markSize) / 18)
        })
          .fill(GOOGLE_COLORS[index])
          .strokeWidth(0)
      }, (cmds: string) => cmds)
    }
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
    FillIcon({ cmds: GITHUB_MARK, markSize: this.markSize, color: this.color, viewBox: 16 })
  }
}

/** 知乎徽标（RN `ZhihuIcon`，16×16 描边，暗色用亮蓝）。 */
const ZHIHU_PATH: string =
  'M3.5 2.5 2.4 6M2.8 4.6h4.4M2 8.2h5.4M5 4.6c-.1 3.6-1 6.3-3 8.5M5.2 9.3l2.2 2.4' +
    'M9.2 4.2h4.4v7.6H9.2z';

@ComponentV2
export struct IconZhihu {
  @Param markSize: number = 16;
  @Param color: string = '#0066FF';

  build() {
    StrokeIcon({ cmds: ZHIHU_PATH, markSize: this.markSize, color: this.color, viewBox: 16, strokeUnits: 1.5 })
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
