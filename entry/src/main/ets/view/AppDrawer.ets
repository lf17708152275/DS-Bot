import { AppState } from '../common/AppState';

/**
 * 左侧抽屉容器 —— 1:1 对齐 RN `nav/Drawer.tsx`。
 *
 * RN 的做法（`Drawer.tsx:17-100`）：
 * - 宽 `Math.min(屏宽 * 0.85, 340)`，面板从左侧 `translateX(-width)` 滑到 `0`；
 * - 遮罩 `rgba(0,0,0,0.32)`，透明度随位移线性变化，点击关闭；
 * - 左缘右滑打开：触点起点 `absoluteX < 20` 且 `<= 屏宽/2`，位移 ≥60 或速度 >350 即打开；
 * - 面板内左滑关闭：位移 < -width/2 或速度 < -350；
 * - 面板只在打开时挂载（`shown`），关闭动画结束后卸载。
 *
 * 与 RN 的差异只有手势阈值来源：鸿蒙用 `localX`（相对父容器），RN 用 `absoluteX`（相对屏幕）。
 * 抽屉面板贴左，两者等价。
 */
@ComponentV2
export struct AppDrawer {
  @Param app: AppState = AppState.instance;
  @Param panelWidth: number = 340;
  @Param open: boolean = false;
  @Event onOpenChange: (open: boolean) => void = (open: boolean) => undefined;
  @BuilderParam body: () => void = this.emptyBody;
  @BuilderParam content: () => void = this.emptyContent;

  /** 面板是否挂载（对应 RN 的 `shown`）。 */
  @Local rendered: boolean = false;
  /** 面板当前位移，0 = 全开，-width = 全关。 */
  @Local offsetX: number = 0;
  /** 本次手势是否从左侧边缘起手。 */
  @Local edgeActive: boolean = false;

  @Builder
  emptyBody() {
    Column()
  }

  @Builder
  emptyContent() {
    Column()
  }

  aboutToAppear(): void {
    this.offsetX = this.open ? 0 : -this.panelWidth;
    this.rendered = this.open;
  }

  @Monitor('panelWidth')
  onWidthChange(): void {
    if (!this.open) {
      this.offsetX = -this.panelWidth;
    }
  }

  @Monitor('open')
  handleOpenChange(): void {
    if (this.open) {
      this.rendered = true;
      this.getUIContext().animateTo({ duration: 280, curve: Curve.Friction }, () => {
        this.offsetX = 0;
      });
    } else {
      this.getUIContext().animateTo({
        duration: 230, curve: Curve.Friction, onFinish: () => {
          this.rendered = false;
        }
      }, () => {
        this.offsetX = -this.panelWidth;
      });
    }
  }

  private requestOpen(): void {
    if (!this.open) {
      this.onOpenChange(true);
    }
  }

  private requestClose(): void {
    if (this.open) {
      this.onOpenChange(false);
    }
  }

  /** 遮罩透明度 = 位移进度，与 RN `scrimStyle` 同式。 */
  private scrimOpacity(): number {
    if (this.panelWidth <= 0) {
      return 0;
    }
    const progress = (this.offsetX + this.panelWidth) / this.panelWidth;
    if (progress < 0) {
      return 0;
    }
    return progress > 1 ? 1 : progress;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        this.body()
      }
      .width('100%')
      .height('100%')
      .gesture(
        PanGesture({ direction: PanDirection.Horizontal, distance: 12 })
          .onActionStart((event: GestureEvent) => {
            const point: FingerInfo | undefined = event.fingerList.length > 0 ? event.fingerList[0] : undefined;
            const startX: number = point !== undefined ? point.localX : 999;
            this.edgeActive = !this.open && startX < 24;
          })
          .onActionUpdate((event: GestureEvent) => {
            if (!this.edgeActive) {
              return;
            }
            const raw: number = -this.panelWidth + event.offsetX;
            this.offsetX = raw < -this.panelWidth ? -this.panelWidth : (raw > 0 ? 0 : raw);
          })
          .onActionEnd((event: GestureEvent) => {
            if (!this.edgeActive) {
              return;
            }
            this.edgeActive = false;
            if (event.offsetX >= 60 || event.velocityX > 350) {
              this.requestOpen();
            } else {
              this.getUIContext().animateTo({ duration: 180, curve: Curve.Friction }, () => {
                this.offsetX = -this.panelWidth;
              });
            }
          })
          .onActionCancel(() => {
            this.edgeActive = false;
          })
      )

      if (this.rendered) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#52000000')
          .opacity(this.scrimOpacity())
          .onClick(() => {
            this.requestClose();
          })

        // RN `Drawer.tsx` 用 `shadowOffset.width: 6` / `elevation` 表达面板浮起。
        // 鸿蒙的 `shadow(radius)` 是**全向**高斯扩散：沉浸式下根布局把底部
        // safeBottom 让给了系统栏，向下扩散的那部分阴影就叠在手势区的实色上，
        // 形成一条横贯面板宽度、渐隐的暗带（浅色 `#F0F0F4→#D2D4D8` 尤其明显）。
        // 这里不再画全向阴影：面板与会话页之间已有 32% 遮罩区分层次，
        // 底部则由根布局与系统栏填同一个实色，保证整屏只有一种底色。
        // 见 04-divergence-log.md §D-032。
        Column() {
          this.content()
        }
        .width(this.panelWidth)
        .height('100%')
        .backgroundColor(this.app.colors().home)
        .translate({ x: this.offsetX })
        .gesture(
          PanGesture({ direction: PanDirection.Horizontal, distance: 8 })
            .onActionUpdate((event: GestureEvent) => {
              const raw: number = event.offsetX < 0 ? event.offsetX : 0;
              this.offsetX = raw < -this.panelWidth ? -this.panelWidth : raw;
            })
            .onActionEnd((event: GestureEvent) => {
              if (event.velocityX < -350 || this.offsetX < -this.panelWidth / 2) {
                this.requestClose();
              } else {
                this.getUIContext().animateTo({ duration: 200, curve: Curve.Friction }, () => {
                  this.offsetX = 0;
                });
              }
            })
        )
      }
    }
    .width('100%')
    .height('100%')
  }
}
