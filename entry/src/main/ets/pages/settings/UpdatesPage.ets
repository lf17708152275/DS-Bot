// 更新与诊断。
// 语义来源：`mobile/src/screens/settings-pages.tsx:689-760`（Updates）。
//
// 端点：
// - `update-check`（读）→ DS Bot 更新 + DSH 更新两条（`UpdateApi.updateCheck()`，回 `UpdateCheck`）；
// - `update-install` / `dsh-update-install`（写）→ 让电脑端自己更新；
// - `diagnostics`（读，已强类型 `DiagnosticsView`）/ `diagnostics-log`（读，回文本）/
//   `diagnostics-clear`（写，危险操作，二次确认）。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { DiagnosticsView, UpdateInfo } from '../../data/Models';
import { FontSize, Space } from '../../common/Theme';
import {
  MgmtCard,
  MgmtDangerRow,
  MgmtDivider,
  MgmtHeader,
  MgmtRow,
  MgmtSectionTitle
} from '../../view/MgmtUI';
import { pasteboard } from '@kit.BasicServicesKit';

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

@ComponentV2
export struct UpdatesPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();
  @Local update: UpdateInfo | undefined = undefined;
  @Local dsh: UpdateInfo | undefined = undefined;
  @Local diag: DiagnosticsView | undefined = undefined;
  @Local log: string[] = [];
  @Local logShown: boolean = false;
  @Local copied: boolean = false;
  @Local busy: boolean = false;
  @Local error: string = '';

  aboutToAppear(): void {
    this.check();
    this.loadDiagnostics();
  }

  private async check(): Promise<void> {
    this.busy = true;
    try {
      const result = await this.store.updates.updateCheck();
      this.update = result.update;
      this.dsh = result.dsh;
      this.error = '';
    } catch (failure) {
      this.error = messageOf(failure);
    }
    this.busy = false;
  }

  private async loadDiagnostics(): Promise<void> {
    try {
      this.diag = await this.store.mgmt.diagnostics();
    } catch (failure) {
      this.error = messageOf(failure);
    }
  }

  private async installUpdate(): Promise<void> {
    try {
      await this.store.updates.updateInstall();
      this.error = '';
      await this.check();
    } catch (failure) {
      this.error = messageOf(failure);
    }
  }

  private async installDsh(): Promise<void> {
    try {
      await this.store.updates.dshUpdateInstall();
      this.error = '';
      await this.check();
    } catch (failure) {
      this.error = messageOf(failure);
    }
  }

  private async toggleLog(): Promise<void> {
    if (this.logShown) {
      this.logShown = false;
      this.log = [];
      return;
    }
    try {
      const text = await this.store.mgmt.diagnosticsLog();
      this.log = text.length > 0 ? text.split('\n') : [];
      this.logShown = true;
      this.error = '';
    } catch (failure) {
      this.error = messageOf(failure);
    }
  }

  private async clearDiagnostics(): Promise<void> {
    try {
      await this.store.mgmt.diagnosticsClear();
      this.error = '';
      this.logShown = false;
      this.log = [];
      await this.loadDiagnostics();
    } catch (failure) {
      this.error = messageOf(failure);
    }
  }

  private copyLog(): void {
    const text = this.log.join('\n');
    if (text.length === 0) {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        this.copied = true;
      }).catch((): void => undefined);
    } catch (error) {
      // 剪贴板不可用时静默失败，不阻断页面。
    }
  }

  private updateLabel(): string {
    const update = this.update;
    if (update === undefined) {
      return 'DS Bot';
    }
    if (update.current.length > 0) {
      return 'DS Bot ' + update.current;
    }
    return 'DS Bot';
  }

  private dshLabel(): string {
    const dsh = this.dsh;
    if (dsh === undefined) {
      return 'DSH';
    }
    if (dsh.current.length > 0) {
      return 'DSH ' + dsh.current;
    }
    return 'DSH';
  }

  private updateText(): string {
    const u = this.update;
    if (u === undefined) {
      return '—';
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
      return '有可用版本 DS Bot ' + u.latest;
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

  private dshText(): string {
    const d = this.dsh;
    if (d === undefined) {
      return '—';
    }
    if (d.phase === 'installing') {
      return '正在更新 DSH…';
    }
    if (d.phase === 'installed') {
      return '重启 DSH 后生效：DSH ' + dshInstalledVersion(d);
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

  private diagTotal(): string {
    const diag = this.diag;
    if (diag === undefined) {
      return '—';
    }
    return String(diag.total);
  }

  private lastEntryText(): string {
    const diag = this.diag;
    if (diag === undefined || diag.entries.length === 0) {
      return '';
    }
    return diag.entries[diag.entries.length - 1].text;
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({
          title: '更新与诊断', onBack: () => {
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

            MgmtSectionTitle({ label: 'DS Bot' })
            MgmtCard() {
              Column() {
                MgmtRow({ label: this.updateLabel(), value: this.updateText() })
                if (this.update !== undefined && this.update.notes.length > 0) {
                  MgmtDivider()
                  MgmtRow({ label: '更新内容', value: this.update.notes })
                }
                if (this.update !== undefined && this.update.available) {
                  MgmtDivider()
                  MgmtRow({
                    label: '安装更新', showChevron: true, onTap: () => {
                      this.installUpdate();
                    }
                  })
                }
                MgmtDivider()
                if (this.busy) {
                  MgmtRow({ label: '正在检查更新…', disabled: true })
                } else {
                  MgmtRow({
                    label: '检查更新', showChevron: true, onTap: () => {
                      this.check();
                    }
                  })
                }
              }
              .width('100%')
            }

            MgmtSectionTitle({ label: 'DSH' })
            MgmtCard() {
              Column() {
                MgmtRow({ label: this.dshLabel(), value: this.dshText() })
                if (this.dsh !== undefined && this.dsh.available) {
                  MgmtDivider()
                  MgmtRow({
                    label: '安装 DSH 更新', showChevron: true, onTap: () => {
                      this.installDsh();
                    }
                  })
                }
              }
              .width('100%')
            }

            MgmtSectionTitle({ label: '诊断' })
            MgmtCard() {
              Column() {
                MgmtRow({ label: '日志条数', value: this.diagTotal() })
                if (this.lastEntryText().length > 0) {
                  MgmtDivider()
                  MgmtRow({ label: '最后一条', value: this.lastEntryText() })
                }
                MgmtDivider()
                if (this.logShown) {
                  MgmtRow({
                    label: '收起日志', showChevron: true, onTap: () => {
                      this.toggleLog();
                    }
                  })
                } else {
                  MgmtRow({
                    label: '诊断日志', showChevron: true, onTap: () => {
                      this.toggleLog();
                    }
                  })
                }

                if (this.logShown) {
                  Column() {
                    Scroll() {
                      Column() {
                        ForEach(this.log, (line: string, index: number) => {
                          Text(line)
                            .fontSize(FontSize.caption)
                            .fontColor(this.app.colors().ink2)
                            .fontFamily('HarmonyOS Sans')
                            .width('100%')
                            .textAlign(TextAlign.Start)
                        }, (line: string, index: number) => String(index) + ':' + line)
                      }
                      .width('100%')
                      .alignItems(HorizontalAlign.Start)
                    }
                    .width('100%')
                    .height(200)
                    .scrollBar(BarState.Auto)

                    if (this.log.length === 0) {
                      Text('日志为空')
                        .fontSize(FontSize.caption)
                        .fontColor(this.app.colors().ink2)
                        .width('100%')
                        .padding({ top: Space.sm })
                    }

                    Text(this.copied ? '已复制' : '复制全部')
                      .fontSize(FontSize.caption)
                      .fontColor(this.app.colors().accent)
                      .padding({ top: Space.sm, bottom: Space.sm })
                      .onClick(() => {
                        this.copyLog();
                      })
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                  .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
                  .border({ width: { top: 0.5 }, color: { top: this.app.colors().line } })
                }

                MgmtDivider()
                MgmtDangerRow({
                  label: '清空诊断', onConfirm: () => {
                    this.clearDiagnostics();
                  }
                })
              }
              .width('100%')
            }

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
    .title('更新与诊断')
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
    })
  }
}

function installedVersion(state: UpdateInfo): string {
  if (state.installed.length > 0) {
    return state.installed;
  }
  return state.latest;
}

function dshInstalledVersion(state: UpdateInfo): string {
  if (state.installed.length > 0) {
    return state.installed;
  }
  return state.verified;
}

@Builder
export function SetUpdatesBuilder(name: string, param: Object) {
  UpdatesPage()
}
