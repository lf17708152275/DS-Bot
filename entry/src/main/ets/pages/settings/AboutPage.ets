// 关于。
// 语义来源：`mobile/src/screens/settings-pages.tsx:762-799`（About）。
//
// 版本号有两个来源：
// 1. 电脑端 `update-check` 的 `update.current` / `dsh.current`（DS Bot 与 DSH）；
// 2. 手机 App 自身的 bundle 版本（`bundleManager`，同 `DiagnosticsPage.ets:19-30`）。
// RN 的 `AppUpdate` 页（应用内更新）已由 `pages/AppUpdatePage.ets` 实现，
// 「手机应用」一行点进去可检查更新并跳应用市场。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { Globals } from '../../common/Globals';
import { FontSize, Space } from '../../common/Theme';
import { MgmtCard, MgmtDivider, MgmtHeader, MgmtRow, MgmtSectionTitle } from '../../view/MgmtUI';
import { ReleaseNotesSheet } from '../../view/ReleaseNotesSheet';
import { cleanSemver } from '../../data/ReleaseNotes';
import { bundleManager, Want } from '@kit.AbilityKit';

const REPO_URL: string = 'https://github.com/Fei-Craft/DS-Bot';
const LICENSE_URL: string = 'https://github.com/Fei-Craft/DS-Bot/blob/main/LICENSE';

/** 打开外链：与 `view/Markdown.ets:200-210` 同一做法（want + startAbility）。 */
function openExternal(url: string): void {
  const ctx = Globals.context;
  if (ctx === undefined || url.length === 0) {
    return;
  }
  try {
    const want: Want = { action: 'ohos.want.action.viewData', uri: url };
    ctx.startAbility(want).catch((): void => undefined);
  } catch (error) {
    // 打不开就静默失败，与 Markdown 里的处理一致。
  }
}

@ComponentV2
export struct AboutPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();
  @Local appVersion: string = '';
  @Local dsVersion: string = '';
  @Local dshVersion: string = '';
  @Local error: string = '';
  /** Release Notes 手动弹层（RN `settings-pages.tsx:787`；T051）。 */
  @Local notesOpen: boolean = false;

  aboutToAppear(): void {
    this.loadAppVersion();
    this.loadVersions();
  }

  private loadAppVersion(): void {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      if (info !== undefined && info.versionName.length > 0) {
        this.appVersion = info.versionName + ' (' + info.versionCode + ')';
      }
    } catch (error) {
      this.appVersion = '';
    }
  }

  /**
   * `update-check` 是读端点，`UpdateApi.updateCheck()` 现在回完整的 `UpdateCheck`
   * （`update.current` / `dsh.current` 都在），这里只取两个版本号。
   */
  private async loadVersions(): Promise<void> {
    try {
      const check = await this.store.updates.updateCheck();
      const update = check.update;
      if (update !== undefined) {
        this.dsVersion = update.current;
      }
      const dsh = check.dsh;
      if (dsh !== undefined) {
        this.dshVersion = dsh.current;
      }
      this.error = '';
    } catch (failure) {
      this.error = failure instanceof Error ? failure.message : '读取版本失败';
    }
  }

  private dsLabel(): string {
    if (this.dsVersion.length > 0) {
      return 'DS Bot ' + this.dsVersion;
    }
    return 'DS Bot';
  }

  private dsValue(): string {
    if (this.dsVersion.length > 0) {
      return this.dsVersion;
    }
    return '—';
  }

  private computerLabel(): string {
    const name = this.store.computerName();
    if (name.length > 0) {
      return name;
    }
    return '—';
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({
          title: '关于', onBack: () => {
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

            MgmtSectionTitle({ label: '关于' })
            MgmtCard() {
              Column() {
                MgmtRow({ label: this.dsLabel(), value: this.dsValue() })
                if (this.dshVersion.length > 0) {
                  MgmtDivider()
                  MgmtRow({ label: 'DSH', value: this.dshVersion })
                }
                MgmtDivider()
                MgmtRow({
                  label: '手机 App',
                  hint: '检查更新并前往应用市场',
                  value: this.appVersion.length > 0 ? this.appVersion : '—',
                  showChevron: true,
                  onTap: () => {
                    this.nav.pushPathByName('SetAppUpdate', new Object());
                  }
                })
                MgmtDivider()
                MgmtRow({
                  label: '发布说明',
                  hint: '本版本的更新内容',
                  showChevron: true,
                  onTap: () => {
                    this.notesOpen = true;
                  }
                })
                MgmtDivider()
                MgmtRow({ label: '电脑', value: this.computerLabel() })
              }
              .width('100%')
            }

            MgmtSectionTitle({ label: '许可' })
            MgmtCard() {
              Column() {
                MgmtRow({
                  label: 'DS Bot', hint: 'Apache License 2.0', showChevron: true, onTap: () => {
                    openExternal(LICENSE_URL);
                  }
                })
                MgmtDivider()
                MgmtRow({
                  label: '仓库', hint: 'github.com/Fei-Craft/DS-Bot', showChevron: true, onTap: () => {
                    openExternal(REPO_URL);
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
    .title('关于')
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .bindContentCover(this.notesOpen, this.notesBuilder(), {
      modalTransition: ModalTransition.ALPHA,
      onDisappear: () => {
        this.notesOpen = false;
      }
    })
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
    })
  }

  /** 本机版本（`versionName (versionCode)` 取前段，`cleanSemver` 后）供 Release Notes 定位条目。 */
  private currentVersion(): string {
    const raw = this.appVersion;
    const space = raw.indexOf(' ');
    const name = space > 0 ? raw.substring(0, space) : raw;
    return cleanSemver(name);
  }

  @Builder
  notesBuilder() {
    ReleaseNotesSheet({
      app: this.app,
      version: this.currentVersion(),
      lang: this.app.lang,
      onClose: () => {
        this.notesOpen = false;
      }
    })
  }
}

@Builder
export function SetAboutBuilder(name: string, param: Object) {
  AboutPage()
}
