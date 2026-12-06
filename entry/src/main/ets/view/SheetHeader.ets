import { AppState } from '../common/AppState';
import { FontSize, Space } from '../common/Theme';

/**
 * 覆盖层顶部条 —— 对齐 RN `nav/sheet.tsx:26-47` 的 `SheetHeader`：
 * 左侧动作位 72 宽、标题居中 17/600、右侧动作位 72 宽，整条 52 高 + 0.5 下边框。
 *
 * 只出现在「根页」上：设置里往内 push 的页有自己的返回行（`MgmtHeader`），
 * 与 RN 的 `SettingsHome` 把 `SheetHeader` 放在根屏内、push 后被覆盖的行为一致。
 */
@ComponentV2
export struct SheetHeader {
  @Param app: AppState = AppState.instance;
  @Param title: string = '';
  @Param rightLabel: string = '';
  /** 右侧动作是否用强调色加粗（RN `strong`，设置/需要你的「完成」是加粗强调色）。 */
  @Param strong: boolean = true;
  @Param onRight: () => void = () => undefined;

  build() {
    Row() {
      Row().width(72)

      Text(this.title)
        .fontSize(FontSize.body)
        .fontWeight(600)
        .fontColor(this.app.colors().ink)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .textAlign(TextAlign.Center)

      Row() {
        if (this.rightLabel.length > 0) {
          Text(this.rightLabel)
            .fontSize(FontSize.body)
            .fontWeight(this.strong ? 600 : 400)
            .fontColor(this.strong ? this.app.colors().accent : this.app.colors().ink2)
            .constraintSize({ minHeight: 44 })
            .textAlign(TextAlign.Center)
            .accessibilityText(this.rightLabel)
            .onClick(() => {
              this.onRight();
            })
        }
      }
      .width(72)
      .justifyContent(FlexAlign.End)
    }
    .width('100%')
    .height(52)
    .padding({ left: Space.lg, right: Space.lg })
    .border({ width: { bottom: 0.5 }, color: { bottom: this.app.colors().line } })
  }
}
