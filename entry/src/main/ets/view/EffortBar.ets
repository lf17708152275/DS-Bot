// 思考强度滑杆（RN `model-menu.tsx` 的 `EffortBar`，v0.4.15）—— Bot 详情页内联与模型面板底部共用。
//
// 美化（D-119 追加，观感优先）：
// - 轨道加粗到 20、组件高度收紧 38；
// - `showSteps` 的刻度点太小且颜色不可控，再叠一排手工停点圆点（已过段白点、未过段 sub 点，
//   `hitTestBehavior(None)` 不挡滑杆手势）；
// - 标签行右侧 = `默认`（跟随模型默认档时）+ 当前档名（accent）+ `↺` 回默认按钮。
//
// 提交互语义：拖动中只更新本地预览，**松手（SliderChangeMode.End）才提交**（RN 同）；
// 保存失败时父级把 `resetToken` +1，这里把预览打回当前值（RN `setEffortReset(n => n + 1)`）。

import { AppState } from '../common/AppState';
import { effortStops, EffortStop, Reasoning } from '../data/ModelPicker';
import { FontSize } from '../common/Theme';

@ComponentV2
export struct EffortBarView {
  @Param app: AppState = AppState.instance;
  /** 模型的档位组（`reasoning`，由调用方从 `efforts` 端点组装）。 */
  @Param reasoning: Reasoning = new Reasoning();
  /** Bot 当前生效档（`bot.effort`；空串 = 跟随模型默认）。 */
  @Param currentEffort: string = '';
  @Param readOnly: boolean = false;
  /** 保存失败时由父级 +1：预览打回当前值（RN `effortReset`）。 */
  @Param resetToken: number = 0;
  @Event onPick: (id: string) => void = (id: string): void => undefined;

  /** 本地预览档（拖动/点选后、提交前的显示值；空串 = 跟随默认）。 */
  @Local picked: string = '';
  @Local pickedSet: boolean = false;

  aboutToAppear(): void {
    this.syncPicked();
  }

  @Monitor('resetToken', 'currentEffort')
  onResync(): void {
    this.syncPicked();
  }

  private syncPicked(): void {
    this.picked = this.currentEffort;
    this.pickedSet = this.currentEffort.length > 0;
  }

  private stops(): EffortStop[] {
    return effortStops(this.reasoning);
  }

  /** RN `hasDefault`：模型点名的默认档确实在档位表里。 */
  private hasDefault(): boolean {
    if (this.reasoning.defaultEffort.length === 0) {
      return false;
    }
    for (let i = 0; i < this.reasoning.efforts.length; i += 1) {
      if (this.reasoning.efforts[i].id === this.reasoning.defaultEffort) {
        return true;
      }
    }
    return false;
  }

  private activeEffort(): string {
    return this.pickedSet ? this.picked : (this.hasDefault() ? this.reasoning.defaultEffort : '');
  }

  private activeIndex(): number {
    const stops = this.stops();
    const active = this.activeEffort();
    for (let i = 0; i < stops.length; i += 1) {
      if (stops[i].effort === active) {
        return i;
      }
    }
    return 0;
  }

  /** RN `stops[activeIndex].label`：当前档展示名。 */
  private label(): string {
    const stops = this.stops();
    if (stops.length === 0) {
      return '';
    }
    return stops[this.activeIndex()].label;
  }

  /** 提交（RN `commit`）：预览落地；与当前值相同则不发（父级还有一层幂等）。 */
  private commit(id: string): void {
    if (this.readOnly) {
      this.syncPicked();
      return;
    }
    this.picked = id;
    this.pickedSet = true;
    this.onPick(id);
  }

  build() {
    Column({ space: 6 }) {
      Row() {
        Text('思考强度')
          .fontSize(FontSize.caption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.app.colors().sub)
        Blank()
        Row({ space: 6 }) {
          if (!this.pickedSet && this.hasDefault()) {
            Text('默认')
              .fontSize(FontSize.caption)
              .fontColor(this.app.colors().sub)
          }
          Text(this.label())
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.app.colors().accent)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 180 })
          if (this.pickedSet || !this.hasDefault()) {
            Text('↺')
              .fontSize(13)
              .fontColor(this.app.colors().ink2)
              .width(28)
              .height(28)
              .textAlign(TextAlign.Center)
              .borderRadius(14)
              .backgroundColor(this.app.colors().hover)
              .opacity(this.pickedSet ? 1 : 0.35)
              .accessibilityText('默认')
              .onClick(() => {
                if (this.pickedSet) {
                  this.pickedSet = false;
                  this.picked = '';
                  this.onPick('');
                }
              })
          }
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .constraintSize({ minHeight: 28 })

      if (this.stops().length > 1) {
        Stack({ alignContent: Alignment.Center }) {
          Slider({ value: this.activeIndex(), min: 0, max: this.stops().length - 1, step: 1 })
            .selectedColor(this.app.colors().accent)
            .trackColor(this.app.colors().hover)
            .blockColor(Color.White)
            .trackThickness(20)
            .trackBorderRadius(10)
            .blockSize({ width: 22, height: 22 })
            .showSteps(true)
            .width('100%')
            .height(38)
            .enabled(!this.readOnly)
            .onChange((value: number, mode: SliderChangeMode) => {
              const stops = this.stops();
              if (stops.length === 0) {
                return;
              }
              const index = Math.max(0, Math.min(stops.length - 1, Math.round(value)));
              if (mode === SliderChangeMode.End) {
                this.commit(stops[index].effort);
              }
            })
          // 等级节点层：已过段白点（accent 上）、未过段 sub 点；不参与命中。
          Row() {
            ForEach(this.stops(), (stop: EffortStop, index: number) => {
              Row()
                .width(5)
                .height(5)
                .borderRadius(2.5)
                .backgroundColor(index <= this.activeIndex()
                  ? '#B8FFFFFF'
                  : this.app.colors().sub)
                .opacity(index <= this.activeIndex() ? 1 : 0.55)
            }, (stop: EffortStop, index: number) => 'dot:' + index + ':' + stop.effort)
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceBetween)
          .padding({ left: 11, right: 11 })
          .hitTestBehavior(HitTestMode.None)
        }
        .width('100%')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .opacity(this.readOnly ? 0.55 : 1)
  }
}
