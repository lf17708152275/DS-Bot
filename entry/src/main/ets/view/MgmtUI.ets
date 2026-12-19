import { AppState } from '../common/AppState';
import { FontSize, Radius, Space } from '../common/Theme';
import { dangerArmedAfterTap, dangerShouldConfirm } from '../data/PermissionGuard';

/**
 * 管理页与设置页共用的表单控件。
 * 语义对齐 RN `mobile/src/screens/manage.tsx:45-172` 的 Screen/BackRow/Section/Row/Field/SwitchRow/Segmented/DangerRow。
 * 只做展示与交互回调，不持有业务状态；数据与写操作由页面自己调 `store.*`。
 */

export class SegOption {
  id: string = '';
  label: string = '';

  constructor(id: string, label: string) {
    this.id = id;
    this.label = label;
  }
}

/** 页面头部：返回箭头 + 居中标题 + 右侧可选位。 */
@ComponentV2
export struct MgmtHeader {
  @Param app: AppState = AppState.instance;
  @Param title: string = '';
  @Param onBack: () => void = () => undefined;

  build() {
    Row() {
      Text('‹')
        .fontSize(28)
        .fontColor(this.app.colors().ink2)
        .width(40)
        .height(40)
        .textAlign(TextAlign.Center)
        .onClick(() => this.onBack())

      Text(this.title)
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.app.colors().ink)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .textAlign(TextAlign.Center)

      Column().width(40).height(40)
    }
    .width('100%')
    .height(52)
    .padding({ left: Space.sm, right: Space.sm })
  }
}

/** 分组标题（小号、大写字距）。 */
@ComponentV2
export struct MgmtSectionTitle {
  @Param app: AppState = AppState.instance;
  @Param label: string = '';

  build() {
    Text(this.label)
      .fontSize(11)
      .fontColor(this.app.colors().ink2)
      .letterSpacing(0.6)
      // 撑满一行再靠左：只写 margin 的话，父容器 `alignItems(Center)` 会把它居中。
      .width('100%')
      .textAlign(TextAlign.Start)
      .margin({ left: Space.lg, top: Space.lg, bottom: Space.sm })
  }
}

/** 卡片容器：把一组行包成一张卡，行间由调用方自行插分隔线。 */
@ComponentV2
export struct MgmtCard {
  @Param app: AppState = AppState.instance;
  @BuilderParam content: () => void;

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.app.colors().card)
    .borderRadius(Radius.md)
    .border({ width: 0.5, color: this.app.colors().line })
  }
}

/** 行分隔线。 */
@ComponentV2
export struct MgmtDivider {
  @Param app: AppState = AppState.instance;

  build() {
    Divider()
      .strokeWidth(0.5)
      .color(this.app.colors().line)
      .margin({ left: Space.lg })
  }
}

/** 一行设置项：标题 + 可选副标题 + 右侧值 + 可选箭头。 */
@ComponentV2
export struct MgmtRow {
  @Param app: AppState = AppState.instance;
  @Param label: string = '';
  @Param hint: string = '';
  @Param value: string = '';
  /** 右侧值的显式着色（RN `SettingsRow.valueColor`）：空串 = 默认 ink2。 */
  @Param valueColor: string = '';
  @Param showChevron: boolean = false;
  @Param disabled: boolean = false;
  @Param onTap: () => void = () => undefined;

  build() {
    Row() {
      Column() {
        Text(this.label)
          .fontSize(FontSize.body)
          .fontColor(this.app.colors().ink)
        if (this.hint.length > 0) {
          Text(this.hint)
            .fontSize(FontSize.caption)
            .fontColor(this.app.colors().ink2)
            .margin({ top: 2 })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.value.length > 0) {
        Text(this.value)
          .fontSize(FontSize.body)
          .fontColor(this.valueColor.length > 0 ? this.valueColor : this.app.colors().ink2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: '54%' })
          .textAlign(TextAlign.End)
      }

      if (this.showChevron) {
        Text('›')
          .fontSize(20)
          .fontColor(this.app.colors().ink2)
          .margin({ left: Space.sm })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 52 })
    .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
    .opacity(this.disabled ? 0.45 : 1)
    .onClick(() => {
      if (!this.disabled) {
        this.onTap();
      }
    })
  }
}

/**
 * 可编辑字段：失焦且有变化时回调 onSave。
 * 版式对齐 RN `settings-pages.tsx:89` 的 `LabeledInput`：
 * - 空值时不重复印 label，由 placeholder 承担字段名；有值时 label 浮到输入框上方；
 * - 1px 边框 + 圆角 10 + 左右内边距 12 + 40 高；
 * - placeholder 显式取 `sub`（鸿蒙里对应 RN 的 `p.ink3`），否则系统默认色在深色模式下几乎不可见（D-036）。
 */
@ComponentV2
export struct MgmtField {
  @Param app: AppState = AppState.instance;
  @Param label: string = '';
  @Param value: string = '';
  @Param placeholder: string = '';
  @Param multiline: boolean = false;
  @Param onSave: (next: string) => void = () => undefined;
  @Local draft: string = '';
  @Local editing: boolean = false;

  private hint(): string {
    return this.placeholder.length > 0 ? this.placeholder : this.label;
  }

  build() {
    Column() {
      if ((this.editing ? this.draft : this.value).length > 0) {
        Text(this.label)
          .fontSize(FontSize.caption)
          .fontColor(this.app.colors().sub)
          .margin({ left: 2, bottom: 2 })
      }
      TextArea({ text: this.editing ? this.draft : this.value, placeholder: this.hint() })
        .fontSize(FontSize.body)
        .fontColor(this.app.colors().ink)
        .placeholderColor(this.app.colors().sub)
        .backgroundColor(Color.Transparent)
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .border({ width: 1, color: this.app.colors().line })
        .borderRadius(10)
        .constraintSize({ minHeight: this.multiline ? 90 : 40 })
        .onChange((next: string) => {
          this.draft = next;
          this.editing = true;
        })
        .onBlur(() => {
          const next = this.draft.trim();
          this.editing = false;
          if (next !== this.value) {
            this.onSave(next);
          }
        })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
  }
}

/** 开关行。 */
@ComponentV2
export struct MgmtSwitchRow {
  @Param app: AppState = AppState.instance;
  @Param label: string = '';
  @Param hint: string = '';
  @Param on: boolean = false;
  @Param disabled: boolean = false;
  @Param onChange: (next: boolean) => void = () => undefined;

  build() {
    Row() {
      Column() {
        Text(this.label)
          .fontSize(FontSize.body)
          .fontColor(this.app.colors().ink)
        if (this.hint.length > 0) {
          Text(this.hint)
            .fontSize(FontSize.caption)
            .fontColor(this.app.colors().ink2)
            .margin({ top: 2 })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Column() {
        Toggle({ type: ToggleType.Switch, isOn: this.on })
          .selectedColor(this.app.colors().accent)
          .enabled(!this.disabled)
          .onChange((next: boolean) => this.onChange(next))
      }
      .width(48)
      .height(48)
      .justifyContent(FlexAlign.Center)
    }
    .width('100%')
    .constraintSize({ minHeight: 52 })
    .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
    .opacity(this.disabled ? 0.45 : 1)
  }
}

/**
 * 少量值之间的单选（分段控件）。
 *
 * 1:1 对齐 RN `screens/settings-primitives.tsx:SettingsChoice`：
 *   轨道 = `padding 2` + `radius 10`(radius.row) + `bg hover`
 *   挡位 = `flex 1` / `minHeight 34` / `paddingV 5` / `paddingH 6` / `radius 8`(radius.input)
 *   选中 = `bg card` + `shadow(1)`（y2 / blur8 / 6% 黑）
 *   文字 = `type.small` 13/18，选中 ink + 600，未选 ink2 + 400
 */
@ComponentV2
export struct MgmtSegmented {
  @Param app: AppState = AppState.instance;
  @Param options: SegOption[] = [];
  @Param value: string = '';
  @Param disabled: boolean = false;
  @Param onPick: (id: string) => void = () => undefined;

  build() {
    // 内缩交给外层 Column 的 padding，不能用 Row 的 margin：`width('100%')` 的 100%
    // 是父内容宽，再叠左右 margin 会让总宽超出父容器，最右一档被裁到屏幕外。
    Column() {
      Row() {
        ForEach(this.options, (option: SegOption) => {
          Text(option.label)
            .fontSize(FontSize.small)
            .lineHeight(18)
            .fontColor(option.id === this.value ? this.app.colors().ink : this.app.colors().ink2)
            .fontWeight(option.id === this.value ? 600 : 400)
            .maxLines(1)
            .textAlign(TextAlign.Center)
            .height(34)
            .padding({ left: 6, right: 6 })
            .layoutWeight(1)
            .backgroundColor(option.id === this.value ? this.app.colors().card : Color.Transparent)
            .borderRadius(Radius.sm)
            .shadow(option.id === this.value
              ? { radius: 8, color: 'rgba(0,0,0,0.06)', offsetX: 0, offsetY: 2 }
              : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
            .onClick(() => {
              if (!this.disabled) {
                this.onPick(option.id);
              }
            })
        }, (option: SegOption) => option.id)
      }
      .width('100%')
      .padding(2)
      .backgroundColor(this.app.colors().hover)
      .borderRadius(10)
      .opacity(this.disabled ? 0.45 : 1)
    }
    .width('100%')
    .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
  }
}

/**
 * 危险操作行：第一次点击进入「再点一次确认」，避免误触。
 * 对齐 RN 的 confirmDanger（`mobile/src/nav/confirm-danger.ts`）。
 */
@ComponentV2
export struct MgmtDangerRow {
  @Param app: AppState = AppState.instance;
  @Param label: string = '';
  @Param busy: boolean = false;
  /** 静态只读（页面从 `TeamState.readOnly` 透传）。 */
  @Param disabled: boolean = false;
  /** 执行前重读的当前只读态（T032）：返回 true 时确认失效、不执行、弹窗保留。 */
  @Param guard: () => boolean = () => false;
  @Param onConfirm: () => void = () => undefined;
  @Local armed: boolean = false;

  build() {
    Row() {
      Text(this.armed ? '再点一次确认' : this.label)
        .fontSize(FontSize.body)
        .fontWeight(this.armed ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.app.colors().danger)
        .layoutWeight(1)

      if (this.armed) {
        Text('取消')
          .fontSize(FontSize.caption)
          .fontColor(this.app.colors().ink2)
          .padding({ left: Space.md, right: Space.md })
          .onClick(() => {
            if (!this.disabled) {
              this.armed = false;
            }
          })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 52 })
    .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
    .opacity((this.busy || this.disabled) ? 0.45 : 1)
    .onClick(() => {
      if (this.busy || this.disabled) {
        return;
      }
      const readOnlyNow = this.guard();
      if (dangerShouldConfirm(this.disabled, readOnlyNow, this.armed)) {
        this.armed = false;
        this.onConfirm();
      } else {
        // 只读在执行前被打开：确认失效但不关窗（armed 保留）。
        this.armed = dangerArmedAfterTap(this.disabled, readOnlyNow, this.armed);
      }
    })
  }
}
