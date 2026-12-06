import { Palette, FontSize, Space } from '../common/Theme';

@ComponentV2
export struct StepRail {
  @Param palette: Palette = new Palette();
  @Param currentStep: number = 0;
  @Param steps: string[] = ['扫码', '中继', '握手', '完成'];

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Row()
        .height(2)
        .width('100%')
        .backgroundColor(this.palette.stepTrack)
        .margin({ top: 16, left: 0, right: 0 })

      Row() {
        ForEach(this.steps, (label: string, index: number) => {
          Column({ space: Space.xs }) {
            Column() {
              if (index < this.currentStep) {
                Text('✓')
                  .fontSize(FontSize.caption)
                  .fontColor(this.palette.card)
                  .fontWeight(700)
                  .accessibilityLevel('no')
              } else {
                Text(`${index + 1}`)
                  .fontSize(FontSize.caption)
                  .fontColor(index === this.currentStep ? this.palette.ink : this.palette.ink2)
                  .fontWeight(700)
              }
            }
            .width(32)
            .height(32)
            .borderRadius(16)
            .border({ width: 2, radius: 16 })
            .borderColor(index < this.currentStep ? this.palette.accent :
              index === this.currentStep ? this.palette.xiang : this.palette.swOffBg)
            .backgroundColor(index < this.currentStep ? this.palette.accent : this.palette.card)
            .shadow(index === this.currentStep ?
              { radius: 8, color: this.palette.xiang, offsetY: 0 } : { radius: 0, color: this.palette.bg, offsetY: 0 })
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)

            Text(label)
              .fontSize(FontSize.caption)
              .fontColor(index === this.currentStep ? this.palette.ink : this.palette.ink2)
              .fontWeight(index === this.currentStep ? 600 : 400)
          }
          .alignItems(HorizontalAlign.Center)
        }, (label: string, index: number) => `${index}:${label}`)
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)
      .padding({ left: Space.sm, right: Space.sm })
    }
    .height(64)
    .width('100%')
    .margin({ top: Space.xs, bottom: Space.xs })
  }
}