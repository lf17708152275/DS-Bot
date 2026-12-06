// 应用更新。
// 语义来源：`mobile/src/screens/AppUpdate.tsx`（应用自更新）+ `settings-pages.tsx:762-799`（About 的版本块）。
//
// 与 Android 的**平台差异**（不是没做完）：
// RN 版会下载 APK、校验 sha256、调系统安装器自更新。鸿蒙不允许三方应用自装 HAP，
// 所以「前往更新」只能跳应用市场（`services/UpdateService.ets` 里有完整说明与降级链）。
//
// 数据来源分工（刻意分开，别混）：
// - 本机 App 版本：`bundleManager`（`versionName (versionCode)`）；
// - DS Bot 应用版本：`update-check` 的 `update` 段，由电脑端上报；
// - 电脑端 DSH 版本：`update-check` 的 `dsh` 段，是电脑上的运行环境，跟本页「手机应用」无关。
// 电脑端自己的安装/更新动作在「更新与诊断」页（`SetUpdates`），本页不做安装。

import { AppState } from '../common/AppState';
import { TeamStore } from '../data/TeamStore';
import { UpdateInfo } from '../data/Models';
import { FontSize, Space } from '../common/Theme';
import { MgmtCard, MgmtDivider, MgmtHeader, MgmtRow, MgmtSectionTitle } from '../view/MgmtUI';
import { UpdateService } from '../services/UpdateService';

function messageOf(failure: Object): string {
  const record = failure as Record<string, Object>;
  const message = record['message'];
  if (typeof message === 'string' && (message as string).length > 0) {
    return message as string;
  }
  if (failure instanceof Error) {
    return failure.message;
  }
  return '操作失败';
}

function installedVersion(info: UpdateInfo): string {
  if (info.installed.length > 0) {
    return info.installed;
  }
  return info.latest;
}

@ComponentV2
export struct AppUpdatePage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();
  @Local appVersion: string = '';
  @Local update: UpdateInfo | undefined = undefined;
  @Local dsh: UpdateInfo | undefined = undefined;
  @Local busy: boolean = false;
  @Local error: string = '';
  @Local storeBusy: boolean = false;
  @Local storeError: string = '';
  private service: UpdateService = new UpdateService(TeamStore.instance);

  aboutToAppear(): void {
    this.service = new UpdateService(this.store);
    this.appVersion = this.service.selfVersion();
    this.check();
  }

  private async check(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const result = await this.service.check();
      this.update = result.update;
      this.dsh = result.dsh;
      this.error = '';
    } catch (failure) {
      this.error = messageOf(failure);
    }
    this.busy = false;
  }

  /** 「前往更新」：已上架跳市场，未上架/失败退浏览器。返回 false 才算真的打不开。 */
  private async goStore(): Promise<void> {
    if (this.storeBusy) {
      return;
    }
    this.storeBusy = true;
    this.storeError = '';
    const info = this.update !== undefined ? this.update : new UpdateInfo();
    try {
      const launched = await this.service.openStore(info);
      if (!launched) {
        this.storeError = '打不开应用市场或浏览器，请手动在应用市场搜索 DS Bot';
      }
    } catch (failure) {
      this.storeError = messageOf(failure);
    }
    this.storeBusy = false;
  }

  private appVersionText(): string {
    if (this.appVersion.length > 0) {
      return this.appVersion;
    }
    return '—';
  }

  /** DS Bot 段三态：检查中 / 已是最新 / 有新版，以及各阶段文案（对齐 RN `Updates.updateText`）。 */
  private checkStateText(): string {
    if (this.busy) {
      return '正在检查更新…';
    }
    const u = this.update;
    if (u === undefined) {
      if (this.error.length > 0) {
        return '检查失败';
      }
      return '未检查';
    }
    if (u.phase === 'installing') {
      return '正在更新 DS Bot…';
    }
    if (u.phase === 'installed') {
      return '重启 DSH 后生效：DS Bot ' + installedVersion(u);
    }
    if (u.phase === 'updated') {
      return 'DS Bot ' + installedVersion(u) + ' 已安装';
    }
    if (u.phase === 'failed') {
      return '更新未完成：' + u.error;
    }
    if (u.available) {
      return '有可用版本 ' + u.latest;
    }
    if (u.source === 'app') {
      return '更新随 DS Bot 应用一起发布';
    }
    if (!u.enabled) {
      return '更新检查已关闭';
    }
    if (u.source === 'path') {
      return '来自本地目录安装，请在原目录更新';
    }
    if (u.latest.length === 0) {
      return '无法检查更新';
    }
    return '已是最新';
  }

  private dshStateText(): string {
    const d = this.dsh;
    if (d === undefined) {
      if (this.busy) {
        return '正在检查更新…';
      }
      return '未检查';
    }
    if (d.phase === 'installing') {
      return '正在更新 DSH…';
    }
    if (d.phase === 'installed') {
      return '重启 DSH 后生效：DSH ' + installedVersion(d);
    }
    if (d.phase === 'failed') {
      return '更新未完成：' + d.error;
    }
    if (!d.available && d.blockedBy.length > 0) {
      return '请先把 DS Bot 更新到 ' + d.blockedBy;
    }
    if (d.available) {
      const version = d.verified.length > 0 ? d.verified : d.latest;
      return '有可用版本 DSH ' + version;
    }
    return '已是最新';
  }

  /** 检查行右侧的**短**状态词（长句一律走下面的整宽文本块）。 */
  private checkShortState(): string {
    if (this.busy) {
      return '检查中…';
    }
    const u = this.update;
    if (u === undefined) {
      if (this.error.length > 0) {
        return '检查失败';
      }
      return '未检查';
    }
    if (u.phase === 'installing') {
      return '更新中…';
    }
    if (u.phase === 'installed' || u.phase === 'updated') {
      return '已安装';
    }
    if (u.phase === 'failed') {
      return '更新失败';
    }
    if (u.available) {
      if (u.latest.length > 0) {
        return '有新版 ' + u.latest;
      }
      return '有新版';
    }
    if (u.source === 'app') {
      return '随应用发布';
    }
    if (!u.enabled) {
      return '检查已关闭';
    }
    if (u.source === 'path') {
      return '本地目录';
    }
    if (u.latest.length === 0) {
      return '无法检查';
    }
    return '已是最新';
  }

  /** 短状态词与长句一致时（如「已是最新」）不必再铺一块，避免同一句话说两遍。 */
  private showCheckStateBlock(): boolean {
    if (this.busy) {
      return false;
    }
    return this.checkStateText() !== this.checkShortState();
  }

  private checkStateColor(): string {
    const u = this.update;
    if (u === undefined) {
      return this.error.length > 0 ? this.app.colors().danger : this.app.colors().ink2;
    }
    if (u.phase === 'failed' || u.error.length > 0) {
      return this.app.colors().danger;
    }
    if (u.available) {
      return this.app.colors().accent;
    }
    return this.app.colors().ink2;
  }

  private dshStateColor(): string {
    const d = this.dsh;
    if (d === undefined) {
      return this.app.colors().ink2;
    }
    if (d.phase === 'failed' || d.error.length > 0) {
      return this.app.colors().danger;
    }
    if (d.available) {
      return this.app.colors().accent;
    }
    if (!d.available && d.blockedBy.length > 0) {
      return this.app.colors().xiangd;
    }
    return this.app.colors().ink2;
  }

  /**
   * 整宽多行文本块。错误 / 阻塞原因 / 更新内容这类长文本**不能**走 `MgmtRow.value`
   * （那边 `maxWidth: 54%` + 单行省略号，会把半句话截掉，等于没显示）。
   */
  @Builder
  blockText(label: string, text: string, color: string) {
    Column({ space: Space.xs }) {
      Text(label)
        .fontSize(13)
        .fontColor(this.app.colors().ink2)
      Text(text)
        .fontSize(FontSize.caption)
        .fontColor(color)
        .width('100%')
        .textAlign(TextAlign.Start)
        .wordBreak(WordBreak.BREAK_WORD)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({
          title: '应用更新', onBack: () => {
            this.nav.pop();
          }
        })

        Scroll() {
          Column() {
            if (this.error.length > 0) {
              Text(this.error)
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().danger)
                .width('100%')
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
            }

            MgmtSectionTitle({ label: '手机应用' })
            MgmtCard() {
              Column() {
                MgmtRow({ label: '本机版本', value: this.appVersionText() })
                MgmtDivider()
                MgmtRow({
                  label: '更新方式',
                  hint: '鸿蒙不允许第三方应用自行安装 HAP，更新由应用市场完成',
                  value: '应用市场'
                })
                MgmtDivider()
                MgmtRow({
                  label: this.storeBusy ? '正在打开…' : '前往应用市场更新',
                  showChevron: true,
                  disabled: this.storeBusy,
                  onTap: () => {
                    this.goStore();
                  }
                })
              }
              .width('100%')
            }

            if (this.storeError.length > 0) {
              Text(this.storeError)
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().danger)
                .width('100%')
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
            }

            MgmtSectionTitle({ label: 'DS Bot 应用' })
            MgmtCard() {
              Column() {
                MgmtRow({ label: '当前版本', value: this.updateCurrent() })
                MgmtDivider()
                // 该行只做「动作 + 短状态词」，长句状态放到下面的整宽文本块，避免塞进 54% 的 value 槽。
                MgmtRow({
                  label: this.busy ? '正在检查更新…' : '检查更新',
                  value: this.checkShortState(),
                  showChevron: !this.busy,
                  disabled: this.busy,
                  onTap: () => {
                    this.check();
                  }
                })
                // 短状态词已经说清的事（如「已是最新」）不再重复一遍整宽长句；
                // 只有长句带额外信息（installed/updated/failed、source=app|path、检查被关闭…）时才展开。
                if (this.showCheckStateBlock()) {
                  MgmtDivider()
                  this.blockText('状态', this.checkStateText(), this.checkStateColor())
                }
                if (this.update !== undefined && this.update.available) {
                  MgmtDivider()
                  MgmtRow({ label: '可用版本', value: this.updateLatest() })
                  if (this.update.notes.length > 0) {
                    MgmtDivider()
                    this.blockText('更新内容', this.update.notes, this.app.colors().ink2)
                  }
                  if (this.updateNotesUrl().length > 0) {
                    MgmtDivider()
                    this.blockText('发行说明', this.updateNotesUrl(), this.app.colors().ink2)
                    MgmtDivider()
                    MgmtRow({
                      label: '打开发行说明', showChevron: true, disabled: this.storeBusy, onTap: () => {
                        this.goStore();
                      }
                    })
                  }
                }
                if (this.updateError().length > 0) {
                  MgmtDivider()
                  this.blockText('错误', this.updateError(), this.app.colors().danger)
                }
                if (this.updateBlockedBy().length > 0) {
                  MgmtDivider()
                  this.blockText('需先更新', this.updateBlockedBy(), this.app.colors().xiangd)
                }
              }
              .width('100%')
            }

            MgmtSectionTitle({ label: '电脑端 DSH' })
            MgmtCard() {
              Column() {
                MgmtRow({ label: '当前版本', hint: '电脑上运行的 DSH 环境，与本机应用更新无关', value: this.dshCurrent() })
                MgmtDivider()
                this.blockText('状态', this.dshStateText(), this.dshStateColor())
                if (this.dshVerified().length > 0) {
                  MgmtDivider()
                  MgmtRow({ label: '可用校验版本', value: this.dshVerified() })
                }
                if (this.dshError().length > 0) {
                  MgmtDivider()
                  this.blockText('错误', this.dshError(), this.app.colors().danger)
                }
                if (this.dshBlockedBy().length > 0) {
                  MgmtDivider()
                  this.blockText('被阻塞于', this.dshBlockedBy(), this.app.colors().xiangd)
                }
              }
              .width('100%')
            }

            Text('DS Bot 与 DSH 的安装动作在「更新与诊断」页完成；本页只做检查与查看。')
              .fontSize(FontSize.caption)
              .fontColor(this.app.colors().ink2)
              .width('100%')
              .padding({ left: Space.lg, right: Space.lg, top: Space.md, bottom: Space.md })

            Column().height(Space.xxl)
          }
          .width('100%')
          .padding({ left: Space.md, right: Space.md })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
    }
    .title('应用更新')
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
    })
  }

  // ------------------------------------------------ 取值小工具（避免在 build 里写长表达式）

  private updateCurrent(): string {
    const u = this.update;
    if (u === undefined || u.current.length === 0) {
      return '—';
    }
    return u.current;
  }

  private updateLatest(): string {
    const u = this.update;
    if (u === undefined || u.latest.length === 0) {
      return '—';
    }
    return u.latest;
  }

  private updateNotesUrl(): string {
    const u = this.update;
    if (u === undefined) {
      return '';
    }
    return u.notesUrl;
  }

  private updateError(): string {
    const u = this.update;
    if (u === undefined) {
      return '';
    }
    return u.error;
  }

  private updateBlockedBy(): string {
    const u = this.update;
    if (u === undefined) {
      return '';
    }
    return u.blockedBy;
  }

  private dshCurrent(): string {
    const d = this.dsh;
    if (d === undefined || d.current.length === 0) {
      return '—';
    }
    return d.current;
  }

  private dshVerified(): string {
    const d = this.dsh;
    if (d === undefined) {
      return '';
    }
    return d.verified;
  }

  private dshError(): string {
    const d = this.dsh;
    if (d === undefined) {
      return '';
    }
    return d.error;
  }

  private dshBlockedBy(): string {
    const d = this.dsh;
    if (d === undefined) {
      return '';
    }
    return d.blockedBy;
  }
}

@Builder
export function SetAppUpdateBuilder(name: string, param: Object) {
  AppUpdatePage()
}
