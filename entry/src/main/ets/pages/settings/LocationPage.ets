// 位置 / 工作区。
// 语义来源：`mobile/src/screens/settings-pages.tsx:669-688`（Location）。
//
// RN 在 focus 时重新读一次 `folders`，这样在文件夹选择器里改完回来能立刻看到新值；
// 这里用 `NavDestination.onShown` 做同一件事。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { FoldersInfo } from '../../data/Models';
import { FontSize, Space } from '../../common/Theme';
import { MgmtCard, MgmtDivider, MgmtHeader, MgmtRow, MgmtSectionTitle } from '../../view/MgmtUI';

/**
 * `Folder` 路由参数。RN 传 `{ current, onPick: 'team' }`（`settings-pages.tsx:681`）；
 * `onPick: 'team'` 让文件夹页在选中后调 `team-workspace { path }` 再返回。
 * `mode: 'pick'` 与 `onPick` 同义冗余写一份：`FolderPage` 现在「有 onPick 即选择模式」，
 * 带上它让参数自解释，也兼容只看 `mode` 的老实现。
 */
class FolderPickParam {
  mode: string = 'pick';
  current: string = '';
  onPick: string = 'team';
}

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
export struct LocationPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();
  @Local workspace: string = '';
  @Local loading: boolean = true;
  @Local error: string = '';

  aboutToAppear(): void {
    this.load();
  }

  private async load(): Promise<void> {
    this.loading = true;
    try {
      const info: FoldersInfo = await this.store.mgmt.folders();
      this.workspace = info.team;
      this.error = '';
    } catch (failure) {
      this.error = messageOf(failure);
    }
    this.loading = false;
  }

  private dataPath(): string {
    const team = this.store.team;
    if (team === undefined || team.dataPath === undefined) {
      return '';
    }
    return team.dataPath;
  }

  private openPicker(): void {
    const param = new FolderPickParam();
    param.current = this.workspace;
    this.nav.pushPathByName('Folder', param);
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({
          title: '位置', onBack: () => {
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

            MgmtSectionTitle({ label: '位置' })
            MgmtCard() {
              Column() {
                if (this.workspace.length > 0) {
                  MgmtRow({
                    label: '团队工作区',
                    hint: 'Bot 默认在这个目录里工作',
                    value: this.workspace,
                    showChevron: true,
                    onTap: () => {
                      this.openPicker();
                    }
                  })
                } else {
                  MgmtRow({
                    label: '团队工作区',
                    hint: '尚未选择工作区，点这里在电脑上选一个目录',
                    value: '未设置',
                    showChevron: true,
                    onTap: () => {
                      this.openPicker();
                    }
                  })
                }
                if (this.dataPath().length > 0) {
                  MgmtDivider()
                  MgmtRow({ label: '数据位置', hint: 'DS Bot 的配置与会话数据', value: this.dataPath() })
                }
                if (this.loading) {
                  MgmtDivider()
                  MgmtRow({ label: '读取中…', disabled: true })
                }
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
    .title('位置')
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
    })
    .onShown(() => {
      this.load();
    })
  }
}

@Builder
export function SetLocationBuilder(name: string, param: Object) {
  LocationPage()
}
