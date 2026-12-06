import { Palette, Space } from '../common/Theme';
import { AttachDraft, pickAttachments } from '../common/FilePick';
import { common } from '@kit.AbilityKit';

/**
 * 输入卡片 —— 1:1 对齐 RN `mobile/src/screens/chat/composer.tsx:70-124`：
 * - 整条是**一张卡**（min 高 44、圆角 22，多行时 18、0.5 描边、level-1 阴影、内边距 7.5）；
 * - 输入框在卡内透明无边框，16/22 字号，最多 130 高；
 * - 发送是 **36×36 的圆形**，强调色，草稿为空时透明度 0.35 且不可点；
 * - 卡内最左是 **36×36 的「＋」**（选附件），照片条浮在卡片上方（64 见方、圆角 12、
 *   右上角 20 的删除钮），与 RN 的 `photos` / `photo` / `unpick` / `attach` 同规格。
 *
 * 与 RN 的差异（用户 12-06 指定）：RN 的「＋」只拉**相册**（`expo-image-picker`），
 * 这里拉的是**系统文件管理器**（`DocumentViewPicker`）—— 能发任意文件，图片自动走图片链路。
 * 记在 `docs/migration/04-divergence-log.md D-026`。
 */
@ComponentV2
export struct Composer {
  @Param palette: Palette = new Palette();
  /**
   * 回车是否直接发送。由调用方用 `EnterKey.sendsOnEnter` 算好后传入
   * （原来是 `enterToSend: boolean`，本地偏好改成三态后由 `ChatPage` 负责解析）。
   * 缺省 `false` = 移动端默认「换行」（`enter-key.ts:11`）。
   */
  @Param sendsOnEnter: boolean = false;
  @Param disabled: boolean = false;
  @Param placeholder: string = 'Message…';
  /** 是否允许选附件（Agent 会话没有 `stage-image` / `stage-file`，置 false）。 */
  @Param canAttach: boolean = true;
  @Event onSend: (text: string, attaches: AttachDraft[]) => void =
    (text: string, attaches: AttachDraft[]) => undefined;
  @Local value: string = '';
  @Local attaches: AttachDraft[] = [];
  @Local picking: boolean = false;
  /** 选文件失败的提示（RN `composer.tsx:75` 的那行红字，留在卡片上方）。 */
  @Local pickError: string = '';

  private ready(): boolean {
    const hasText = this.value.trim().length > 0;
    return (hasText || this.attaches.length > 0) && !this.disabled && !this.picking;
  }

  /** RN 用 `multi` 切换圆角：一旦换行（或带附件）就从 22 收到 18。 */
  private multi(): boolean {
    return this.value.indexOf('\n') >= 0 || this.attaches.length > 0;
  }

  private submit(): void {
    if (!this.ready()) {
      return;
    }
    const text = this.value.trim();
    const attaches = this.attaches;
    this.onSend(text, attaches);
    this.value = '';
    this.attaches = [];
  }

  private async attach(): Promise<void> {
    if (this.disabled || this.picking) {
      return;
    }
    this.pickError = '';
    this.picking = true;
    try {
      const picked = await pickAttachments(getContext(this) as common.Context, 9);
      if (picked.length > 0) {
        this.attaches = this.attaches.concat(picked);
      }
    } catch (failure) {
      this.pickError = failure instanceof Error ? failure.message : '打不开文件选择器';
    } finally {
      this.picking = false;
    }
  }

  private removeAt(index: number): void {
    const next: AttachDraft[] = [];
    for (let i = 0; i < this.attaches.length; i += 1) {
      if (i !== index) {
        next.push(this.attaches[i]);
      }
    }
    this.attaches = next;
  }

  /** 文件名的展示长度：64 宽的方块里一行只放得下 8 个字符左右。 */
  private shortName(name: string): string {
    if (name.length <= 10) {
      return name;
    }
    return name.substring(0, 9) + '…';
  }

  @Builder
  attachStrip() {
    Scroll() {
      Row({ space: 8 }) {
        ForEach(this.attaches, (draft: AttachDraft, index: number) => {
          Stack({ alignContent: Alignment.TopEnd }) {
            if (draft.isImage) {
              Image(draft.uri)
                .width(64)
                .height(64)
                .borderRadius(12)
                .objectFit(ImageFit.Cover)
                .backgroundColor(this.palette.hover)
            } else {
              Column() {
                SymbolGlyph($r('sys.symbol.doc_text'))
                  .fontSize(20)
                  .fontColor([this.palette.ink2])
                Text(this.shortName(draft.name))
                  .fontSize(9)
                  .fontColor(this.palette.ink2)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .padding({ left: 5, right: 5 })
                  .margin({ top: 4 })
              }
              .width(64)
              .height(64)
              .borderRadius(12)
              .backgroundColor(this.palette.hover)
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
            }

            Row() {
              Text('×')
                .fontSize(12)
                .fontColor(this.palette.card)
            }
            .width(20)
            .height(20)
            .borderRadius(10)
            .backgroundColor(this.palette.ink2)
            .justifyContent(FlexAlign.Center)
            .offset({ x: 5, y: -5 })
            .accessibilityText('移除附件')
            .onClick(() => {
              this.removeAt(index);
            })
          }
        }, (draft: AttachDraft, index: number) => `attach:${index}:${draft.name}:${draft.base64.length}`)

        if (this.picking) {
          Row() {
            LoadingProgress()
              .width(22)
              .height(22)
              .color(this.palette.ink2)
          }
          .width(64)
          .height(64)
          .borderRadius(12)
          .backgroundColor(this.palette.hover)
          .justifyContent(FlexAlign.Center)
        }
      }
      .padding({ left: 6, right: 12, top: 6, bottom: 8 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .align(Alignment.TopStart)
    .width('100%')
    .scrollBar(BarState.Off)
  }

  build() {
    Column() {
      if (this.pickError.length > 0) {
        Text(this.pickError)
          .fontSize(12)
          .fontColor(this.palette.danger)
          .textAlign(TextAlign.Center)
          .width('100%')
          .maxLines(2)
          .margin({ bottom: 4 })
      }

      if (this.attaches.length > 0 || this.picking) {
        this.attachStrip()
      }

      Row({ space: Space.xs }) {
        if (this.canAttach) {
          Row() {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(18)
              .fontColor([this.palette.ink2])
          }
          .width(36)
          .height(36)
          .justifyContent(FlexAlign.Center)
          .opacity(this.disabled ? 0.35 : 1)
          .accessibilityText('添加附件')
          .onClick(() => {
            this.attach();
          })
        }

        TextArea({ text: this.value, placeholder: this.placeholder })
          .layoutWeight(1)
          .maxLines(5)
          .fontSize(16)
          .fontColor(this.palette.ink)
          .placeholderColor(this.palette.sub)
          .backgroundColor(Color.Transparent)
          .padding({ left: this.canAttach ? 2 : 6, right: 6, top: 7, bottom: 7 })
          .borderRadius(0)
          .constraintSize({ minHeight: 30, maxHeight: 130 })
          .onChange((value: string) => {
            this.value = value;
          })
          .onSubmit((enterKey: EnterKeyType) => {
            if (this.sendsOnEnter) {
              this.submit();
            }
          })

        // 发送/忙线图标走系统符号（原先用 `Button('↑')`，靠字符渲染，
        // 系统字体里这个字形画不出来就只剩一个空白圆）。
        Stack() {
          SymbolGlyph(this.disabled ? $r('sys.symbol.ellipsis_message') : $r('sys.symbol.arrow_up'))
            .fontSize(18)
            .fontColor([this.palette.card])
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .backgroundColor(this.palette.accent)
        .opacity(this.ready() ? 1 : 0.35)
        .margin({ bottom: 2 })
        .onClick(() => {
          this.submit();
        })
        .accessibilityText(this.disabled ? '忙线中' : '发送消息')
      }
      .width('100%')
      .constraintSize({ minHeight: 44 })
      .alignItems(VerticalAlign.Bottom)
      .padding(7.5)
      .backgroundColor(this.palette.card)
      .borderRadius(this.multi() ? 18 : 22)
      .border({ width: 0.5, color: this.palette.line })
      .shadow({ radius: 8, color: this.palette.sub, offsetY: 2 })
      // 外层 `ChatPage` 给内容区加了左右 16；RN 的输入卡片是左右 12，所以这里回退 4。
      .margin({ left: -4, right: -4, top: Space.sm, bottom: Space.sm })
    }
    .width('100%')
  }
}
