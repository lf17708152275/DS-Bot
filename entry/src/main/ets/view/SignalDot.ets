import { Palette, FontSize, Space } from '../common/Theme';

@ComponentV2
export struct SignalDot {
  @Param palette: Palette = new Palette();
  @Param colorName: string = 'qing';
  @Param showRing: boolean = false;
  @Param dotSize: number = 8;
  @Param animate: boolean = false;
  @Local opacityValue: number = 1;
  @Local scaleValue: number = 1;

  aboutToAppear(): void {
    this.startOrStop();
  }

  @Monitor('animate')
  onAnimateChange(): void {
    this.startOrStop();
  }

  private startOrStop(): void {
    if (this.animate) {
      const context = this.getUIContext();
      if (context !== undefined) {
        context.animateTo({ duration: 1200, iterations: -1, playMode: PlayMode.Alternate }, () => {
          this.opacityValue = 0.4;
          this.scaleValue = 0.6;
        });
      }
    } else {
      this.opacityValue = 1;
      this.scaleValue = 1;
    }
  }

  private colorValue(): string {
    if (this.colorName === 'qing') {
      return this.palette.qing;
    }
    if (this.colorName === 'xiang') {
      return this.palette.xiang;
    }
    return this.palette.moxi;
  }

  build() {
    Stack() {
      Column()
        .width(this.dotSize)
        .height(this.dotSize)
        .borderRadius(this.dotSize / 2)
        .backgroundColor(this.colorValue())
        .border({ width: 1, color: this.colorValue(), radius: this.dotSize / 2 })
        .opacity(this.animate ? this.opacityValue : 1)
        .scale({ x: this.animate ? this.scaleValue : 1, y: this.animate ? this.scaleValue : 1 })
    }
    .width(this.showRing ? this.dotSize + 8 : this.dotSize)
    .height(this.showRing ? this.dotSize + 8 : this.dotSize)
    .borderRadius(this.showRing ? (this.dotSize + 8) / 2 : this.dotSize / 2)
    .border({
      width: this.showRing ? 3 : 0,
      color: this.showRing ? this.palette.xiang : this.palette.bg,
      radius: this.showRing ? (this.dotSize + 8) / 2 : 0
    })
    .accessibilityLevel('no')
  }
}
