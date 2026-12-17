// Release Notes 弹层（T051 / US9）——`mobile/src/ui/ReleaseNotesModal.tsx` v0.4.12 的移植。
//
// 结构 1:1：半透明遮罩 + 居中卡片（maxWidth 440 / maxHeight 82% / radius 16 / 0.5px 边）
// = 标题（RN `t("What's new in v{version}")` →「v{version} 更新内容」+ 日期）+ × 关闭
// + 可滚动正文（intro / 圆点列表 / outro）+ 赞助块（标题 +「赞助」标签 + 正文 + 外链）
// + 底栏（完整更新日志 / 知道了）。
//
// 平台映射（D-074）：
//   - RN `<Modal transparent animationType="fade">` → 页面 `bindContentCover`（ALPHA 过渡）
//     包住本组件；遮罩点击关闭由这里的根 Stack 承担；
//   - 外链 `Linking.openURL` → `want + startAbility`（与 Markdown/About 同一做法）；
//   - 文案：按 RN i18n 的 zh 实际渲染取值（含 desktop 词典回退，T054 逐条核对）——
//     `What's new in v{version}`→「v{version} 更新内容」、`Release notes`→「发布说明」、
//     `No release notes for this version yet.`→「当前版本暂无更新说明。」、
//     `Sponsored`→「赞助」、`Full changelog`→「完整更新日志」、`Got it`→「知道了」；
//     正文与赞助文案来自 `data/ReleaseNotesData.ets`，与 RN 逐字一致。

import { Want } from '@kit.AbilityKit';
import { AppState } from '../common/AppState';
import { Globals } from '../common/Globals';
import { Palette } from '../common/Theme';
import {
  cleanSemver,
  getReleaseEntry,
  selectReleaseNotes
} from '../data/ReleaseNotes';
import { ReleaseNoteBlock, ReleaseNotesEntry, releaseNotesData } from '../data/ReleaseNotesData';
import { accentInkOf } from '../common/ThemePalette';
import { IconClose } from './Icons';

const CHANGELOG_URL: string = 'https://github.com/Fei-Craft/DS-Bot/releases';

function openExternal(target: string): Promise<boolean> {
  const ctx = Globals.context;
  if (ctx === undefined || target.length === 0) {
    return Promise.resolve(false);
  }
  try {
    const want: Want = { action: 'ohos.want.action.viewData', uri: target };
    return ctx.startAbility(want).then((): boolean => true).catch((): boolean => false);
  } catch (error) {
    return Promise.resolve(false);
  }
}

@ComponentV2
export struct ReleaseNotesSheet {
  @Param app: AppState = AppState.instance;
  /** 当前版本（`cleanSemver` 后的 `0.4.12` 一类）；空串 = 不知道版本。 */
  @Param version: string = '';
  /** 语言（`zh` / `en`；`AppState.lang` 的对位）。 */
  @Param lang: string = 'zh';
  @Event onClose: () => void = () => undefined;

  @Local entryVersion: string = '';
  @Local entryDate: string = '';
  @Local intro: string = '';
  @Local items: string[] = [];
  @Local outro: string = '';
  @Local sponsorTitle: string = '';
  @Local sponsorBody: string = '';
  @Local sponsorHref: string = '';
  @Local sponsorLinkLabel: string = '';
  @Local linkError: string = '';
  private releases: ReleaseNotesEntry[] = releaseNotesData();

  aboutToAppear(): void {
    this.derive();
  }

  @Monitor('version', 'lang')
  onSourceChanged(): void {
    this.derive();
  }

  private derive(): void {
    const entry = this.findEntry();
    this.entryVersion = entry === undefined ? '' : entry.version;
    this.entryDate = entry === undefined ? '' : entry.date;
    const block: ReleaseNoteBlock | undefined = selectReleaseNotes(entry, this.lang);
    this.intro = block === undefined ? '' : block.intro;
    this.items = block === undefined ? [] : block.items;
    this.outro = block === undefined ? '' : block.outro;
    const sponsor = block === undefined ? undefined : block.sponsor;
    this.sponsorTitle = sponsor === undefined ? '' : sponsor.title;
    this.sponsorBody = sponsor === undefined ? '' : sponsor.body;
    this.sponsorHref = sponsor === undefined ? '' : sponsor.url;
    if (sponsor === undefined) {
      this.sponsorLinkLabel = '';
    } else if (sponsor.ctaLabel.length > 0) {
      this.sponsorLinkLabel = sponsor.ctaLabel;
    } else if (sponsor.provider.length > 0) {
      this.sponsorLinkLabel = '获取 API Key';
    } else {
      this.sponsorLinkLabel = '了解更多';
    }
  }

  /** 当前版本对应的条目（`getReleaseEntry`：精确优先，prerelease 回退 base）。 */
  private findEntry(): ReleaseNotesEntry | undefined {
    return getReleaseEntry(this.version, this.releases);
  }

  private titleText(): string {
    if (this.version.length > 0) {
      return 'v' + this.version + ' 更新内容';
    }
    return '发布说明';
  }

  private hasEntry(): boolean {
    return this.entryVersion.length > 0 && this.items.length > 0;
  }

  private colors(): Palette {
    return this.app.colors();
  }

  private openLink(target: string): void {
    this.linkError = '';
    openExternal(target).then((ok: boolean) => {
      if (!ok) {
        this.linkError = '无法打开该链接。';
      }
    }).catch(() => {
      this.linkError = '无法打开该链接。';
    });
  }

  @Builder
  itemRow(text: string) {
    Row() {
      Column()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor(this.colors().accent)
        .margin({ top: 8 })
      Text(text)
        .fontSize(14)
        .lineHeight(22)
        .fontColor(this.colors().ink)
        .layoutWeight(1)
        .margin({ left: 10 })
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 遮罩（RN `rgba(0,0,0,0.4)`）。
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(0,0,0,0.4)')
        .onClick(() => {
          this.onClose();
        })

      Column() {
        // 头部：标题 + 日期 + ×
        Row() {
          Column() {
            Text(this.titleText())
              .fontSize(18)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().ink)
              .width('100%')
            if (this.entryDate.length > 0) {
              Text(this.entryDate)
                .fontSize(13)
                .fontColor(this.colors().sub)
                .margin({ top: 2 })
                .width('100%')
            }
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Row() {
            IconClose({ markSize: 18, color: this.colors().ink2 })
          }
          .width(32)
          .height(32)
          .borderRadius(999)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.onClose();
          })
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 18, bottom: 12 })

        Scroll() {
          Column({ space: 14 }) {
            if (this.hasEntry()) {
              Column({ space: 8 }) {
                if (this.intro.length > 0) {
                  Text(this.intro)
                    .fontSize(13)
                    .lineHeight(20)
                    .fontColor(this.colors().ink2)
                    .width('100%')
                }
                Column({ space: 10 }) {
                  ForEach(this.items, (item: string) => {
                    this.itemRow(item)
                  }, (item: string, index: number) => 'item:' + index.toString() + ':' + item)
                }
                .width('100%')
                if (this.outro.length > 0) {
                  Text(this.outro)
                    .fontSize(13)
                    .lineHeight(20)
                    .fontColor(this.colors().sub)
                    .width('100%')
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            } else {
              Text('当前版本暂无更新说明。')
                .fontSize(13)
                .fontColor(this.colors().ink2)
                .width('100%')
            }
            if (this.linkError.length > 0) {
              Text(this.linkError)
                .fontSize(13)
                .fontColor(this.colors().danger)
                .width('100%')
            }
          }
          .width('100%')
          .padding({ left: 18, right: 18, bottom: 18 })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)

        // 赞助块（RN 同位置：正文之后、底栏之前）。
        if (this.hasEntry() && this.sponsorTitle.length > 0) {
          Column({ space: 6 }) {
            Row({ space: 7 }) {
              Text(this.sponsorTitle)
                .fontSize(13)
                .lineHeight(18)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().ink)
              Text('赞助')
                .fontSize(11)
                .lineHeight(16)
                .fontColor(this.colors().sub)
                .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                .borderRadius(6)
                .backgroundColor(this.colors().hover)
            }
            .width('100%')

            Text(this.sponsorBody)
              .fontSize(12)
              .lineHeight(18)
              .fontColor(this.colors().ink2)
              .width('100%')

            if (this.sponsorHref.length > 0) {
              Text(this.sponsorLinkLabel + ' ↗')
                .fontSize(12)
                .lineHeight(16)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().accent)
                .padding({ top: 4, bottom: 4 })
                .onClick(() => {
                  this.openLink(this.sponsorHref);
                })
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 14, right: 14, top: 12, bottom: 12 })
          .margin({ left: 18, right: 18, bottom: 12 })
          .backgroundColor(this.colors().home)
          .border({ width: 0.5, color: this.colors().hair })
          .borderRadius(12)
        }

        // 底栏：完整更新日志 + 知道了
        Row() {
          Text('完整更新日志')
            .fontSize(13)
            .fontColor(this.colors().ink2)
            .padding({ left: 4, right: 4, top: 6, bottom: 6 })
            .onClick(() => {
              this.openLink(CHANGELOG_URL);
            })

          Button('知道了')
            .height(36)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(accentInkOf(this.colors().accent))
            .backgroundColor(this.colors().accent)
            .borderRadius(999)
            .padding({ left: 20, right: 20 })
            .onClick(() => {
              this.onClose();
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween)
        .alignItems(VerticalAlign.Center)
        .padding({ left: 18, right: 18, top: 12, bottom: 12 })
        .border({ width: { top: 0.5 }, color: { top: this.colors().line } })
      }
      .width('100%')
      .constraintSize({ maxWidth: 440, maxHeight: '82%' })
      .margin({ left: 16, right: 16 })
      .backgroundColor(this.colors().card)
      .border({ width: 0.5, color: this.colors().line })
      .borderRadius(16)
      .clip(true)
      .onClick(() => {
        // 吃掉卡片内的点击，避免冒泡到遮罩关闭。
      })
    }
    .width('100%')
    .height('100%')
  }
}


