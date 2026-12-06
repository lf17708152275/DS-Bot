// 目录浏览 / 选择（`mobile/src/screens/manage.tsx:1010-1098` 的 `Folder` 重写）。
//
// 端点（`data/api/MgmtApi.ets`）：`folders`（已知目录 + 选择器类型）· `folder-list`（列子目录）·
// 写回：`update-bot`（Bot 的工作目录）· `update-room`（群聊的工作目录）· `team-workspace`（团队工作区）。
// 三个回包都已强类型（`FoldersInfo` / `FolderList`），无需页面内解析。
//
// 两种模式（**由 `onPick` 主导，`mode` 可省**）：
//   选择模式：路由参数带 `onPick`（`'bot'` / `'room'` / `'team'`）→ 底部给「使用这个目录」，
//             确认后写回上一页要改的对象并 `pop()`。三支（`manage.tsx:1047-1052`）：
//               `'room'` → `update-room { id: roomId, workDir }`
//               `'team'` → `team-workspace { path }`
//               其他     → `update-bot { id: botId, workDir }`
//   浏览模式：三个参数都没有 → 只浏览，底部不出确认动作。
// 模式判定顺序（`applyParam`，优先级从高到低）：
//   `onPick` 命中三值 → `pick`；否则显式 `mode`；否则裸 `botId`/`roomId` → `pick`；否则 `browse`。
// 所以**调用方只要带 `onPick` 就不必再传 `mode`**（`mode` 保留仅作对外兼容，`mode:'browse'` 仍能强制浏览）。
// RN 三个调用点（`manage.tsx:268` / `manage.tsx:686` / `settings-pages.tsx:681`）：
//   `{ current, onPick:'bot', botId }` / `{ current, onPick:'room', roomId }` / `{ current, onPick:'team' }`
//   —— 最后一条没有 id，只有 `onPick:'team'`，也必须是选择模式。
//
// 电脑端只在 `folders.picker === 'browse'`（或未声明）时列出子目录；`picker === 'window'` 之类
// 表示目录要在电脑端自己的窗口里选，此时页面改为「手填完整路径 + 已知目录列表」。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { FolderCrumb, FolderEntry, FolderList, FolderListEntry } from '../../data/Models';
import { BotPatch, RoomPatch } from '../../data/api/MgmtApi';
import { FontSize, Space } from '../../common/Theme';
import { MgmtCard, MgmtDivider, MgmtHeader, MgmtRow, MgmtSectionTitle } from '../../view/MgmtUI';

@ComponentV2
export struct FolderPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  /** `pick` = 选中后写回；`browse` = 只浏览。 */
  @Local mode: string = 'browse';
  @Local botId: string = '';
  @Local roomId: string = '';
  /** 原始 `onPick` 值（`bot` / `room` / `team` / 空）：非空即选择模式。 */
  @Local pickKind: string = '';
  /** `room` / `team` / `bot`。 */
  @Local target: string = 'bot';

  @Local path: string = '';
  @Local crumbs: FolderCrumb[] = [];
  @Local entries: FolderListEntry[] = [];
  @Local truncated: boolean = false;
  @Local recent: FolderEntry[] = [];
  @Local browsable: boolean = true;
  @Local listingReady: boolean = false;
  @Local loading: boolean = true;
  @Local busy: boolean = false;
  @Local listingError: string = '';
  @Local writeError: string = '';

  private started: boolean = false;
  private requestSeq: number = 0;

  // ------------------------------------------------------------ 路由参数

  private readParamText(param: Object, key: string): string {
    const record = param as Record<string, Object>;
    const value = record[key] as Object | null;
    if (value === undefined || value === null) {
      return '';
    }
    return typeof value === 'string' ? value as string : '';
  }

  private applyParam(source: Object): void {
    this.botId = this.readParamText(source, 'botId');
    this.roomId = this.readParamText(source, 'roomId');
    this.path = this.readParamText(source, 'current');
    const onPick = this.readParamText(source, 'onPick');
    const mode = this.readParamText(source, 'mode');

    // 写回对象：`onPick` 优先；没有 `onPick` 时按 id 兜底，再兜到团队工作区。
    if (onPick === 'room' || onPick === 'team' || onPick === 'bot') {
      this.pickKind = onPick;
      this.target = onPick;
    } else {
      this.pickKind = '';
      if (this.roomId.length > 0) {
        this.target = 'room';
      } else if (this.botId.length > 0) {
        this.target = 'bot';
      } else {
        this.target = 'team';
      }
    }

    // 模式判定（优先级从高到低）：
    //   1) `onPick` 命中三值 → 一定是选择模式（调用方不必记着传 `mode`，
    //      否则 `{ current, onPick:'team' }` 会静默降级成只读，编译期/运行期都不报错）；
    //   2) 显式 `mode` 兜底（仅在 `onPick` 未命中时生效 —— 想强制纯浏览就别传 `onPick`）；
    //   3) 裸 `botId`/`roomId` 兜底（老接线）；
    //   4) 都没有 → 浏览。
    if (this.pickKind.length > 0) {
      this.mode = 'pick';
    } else if (mode.length > 0) {
      this.mode = mode === 'pick' ? 'pick' : 'browse';
    } else if (this.botId.length > 0 || this.roomId.length > 0) {
      this.mode = 'pick';
    } else {
      this.mode = 'browse';
    }
  }

  private titleText(): string {
    // RN `BackRow title={t('Working folder')}` —— 两种模式同一个标题。
    return '工作文件夹';
  }

  private canPick(): boolean {
    return this.mode === 'pick';
  }

  // ------------------------------------------------------------ 读

  private async loadInfo(): Promise<void> {
    try {
      const info = await this.store.mgmt.folders();
      this.recent = info.folders;
      // `picker` 未声明或为 `browse` 时电脑端能列目录（`manage.tsx:1023-1026`）。
      this.browsable = info.picker.length === 0 || info.picker === 'browse';
    } catch (failure) {
      // 列不了目录就退回手填路径。
      this.browsable = true;
      this.listingError = failure instanceof Error ? failure.message : '读取目录列表失败';
    }
    if (this.browsable) {
      this.loadPath(this.path);
    } else {
      this.loading = false;
    }
  }

  private async loadPath(next: string): Promise<void> {
    this.requestSeq += 1;
    const seq = this.requestSeq;
    this.path = next;
    this.loading = true;
    this.listingError = '';
    try {
      const listing = await this.store.mgmt.folderList(next);
      if (seq !== this.requestSeq) {
        return;
      }
      this.crumbs = listing.crumbs;
      this.entries = listing.entries;
      this.truncated = listing.truncated;
      this.path = listing.path.length > 0 ? listing.path : next;
      this.listingReady = true;
      this.loading = false;
    } catch (failure) {
      if (seq !== this.requestSeq) {
        return;
      }
      this.loading = false;
      this.listingError = failure instanceof Error ? failure.message : '列目录失败';
    }
  }

  // ------------------------------------------------------------ 写

  private async choose(picked: string): Promise<void> {
    if (this.busy) {
      return;
    }
    if (this.mode !== 'pick') {
      return;
    }
    this.busy = true;
    this.writeError = '';
    try {
      if (this.target === 'team') {
        await this.store.mgmt.teamWorkspace(picked);
      } else if (this.target === 'room') {
        const patch = new RoomPatch();
        patch.workDir = picked;
        await this.store.mgmt.updateRoom(this.roomId, patch);
      } else {
        const patch = new BotPatch();
        patch.workDir = picked;
        await this.store.mgmt.updateBot(this.botId, patch);
      }
      this.busy = false;
      this.nav.pop();
    } catch (failure) {
      this.busy = false;
      this.writeError = failure instanceof Error ? failure.message : '写入工作目录失败';
    }
  }

  /** `crumbs` 的倒数第二个即上级目录（`manage.tsx:1053`）。 */
  private parentPath(): string {
    if (this.crumbs.length > 1) {
      return this.crumbs[this.crumbs.length - 2].path;
    }
    return '';
  }

  private typed(): string {
    return this.path.trim();
  }

  private crumbText(): string {
    if (this.path.length === 0) {
      return '/';
    }
    return this.path;
  }

  private pickLabel(): string {
    // RN 的 CTA 文案固定为 `Use this folder`（i18n 中文：使用这个文件夹）。
    return '使用这个文件夹';
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({
          title: this.titleText(), onBack: () => {
            this.nav.pop();
          }
        })

        Scroll() {
          Column() {
            if (this.writeError.length > 0) {
              Text(this.writeError)
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().danger)
                .width('100%')
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
            }

            if (this.listingError.length > 0) {
              Text(this.listingError)
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().danger)
                .width('100%')
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
              if (this.recent.length > 0) {
                Text('请从“文件夹”中选择一个文件夹。')
                  .fontSize(FontSize.caption)
                  .fontColor(this.app.colors().ink)
                  .width('100%')
                  .padding({ left: Space.lg, right: Space.lg, bottom: Space.sm })
              }
            }

            if (this.target === 'room' && this.canPick()) {
              MgmtSectionTitle({ label: '目录' })
              MgmtCard() {
                Column() {
                  MgmtRow({
                    label: '各 Bot 自己的文件夹',
                    disabled: this.busy,
                    onTap: () => {
                      this.choose('');
                    }
                  })
                }
                .width('100%')
              }
            }

            if (this.recent.length > 0) {
              MgmtSectionTitle({ label: '文件夹' })
              MgmtCard() {
                Column() {
                  ForEach(this.recent, (folder: FolderEntry, index: number) => {
                    Column() {
                      if (index > 0) {
                        MgmtDivider()
                      }
                      MgmtRow({
                        label: folder.title.length > 0 ? folder.title : folder.path,
                        value: folder.path,
                        onTap: () => {
                          if (this.browsable) {
                            this.loadPath(folder.path);
                          } else {
                            this.path = folder.path;
                          }
                        }
                      })
                    }
                    .width('100%')
                  }, (folder: FolderEntry) => folder.path)
                }
                .width('100%')
              }
            }

            if (!this.browsable) {
              MgmtSectionTitle({ label: '文件夹路径' })
              MgmtCard() {
                Column() {
                  Row() {
                    TextInput({ text: this.path, placeholder: '文件夹完整路径' })
                      .fontSize(FontSize.body)
                      .fontColor(this.app.colors().ink)
                      .placeholderColor(this.app.colors().sub)
                      .backgroundColor(Color.Transparent)
                      .padding(0)
                      .layoutWeight(1)
                      .onChange((next: string) => {
                        this.path = next;
                      })
                  }
                  .width('100%')
                  .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
                }
                .width('100%')
              }
            } else {
              MgmtSectionTitle({ label: this.crumbText() })
              MgmtCard() {
                Column() {
                  if (this.parentPath().length > 0) {
                    MgmtRow({
                      label: '上一级', showChevron: true, onTap: () => {
                        this.loadPath(this.parentPath());
                      }
                    })
                    MgmtDivider()
                  }
                  if (!this.loading && this.entries.length === 0) {
                    MgmtRow({ label: '里面没有文件夹。', disabled: true })
                  }
                  ForEach(this.entries, (entry: FolderListEntry, index: number) => {
                    Column() {
                      if (index > 0) {
                        MgmtDivider()
                      }
                      MgmtRow({
                        label: entry.name, showChevron: true, onTap: () => {
                          this.loadPath(entry.path);
                        }
                      })
                    }
                    .width('100%')
                  }, (entry: FolderListEntry) => entry.path)
                  if (this.truncated) {
                    MgmtDivider()
                    MgmtRow({ label: '还有目录没有列出来', disabled: true })
                  }
                }
                .width('100%')
              }
            }

            if (this.canPick()) {
              Row() {
                Text(this.pickLabel())
                  .fontSize(FontSize.body)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.typed().length > 0 && !this.busy ? this.app.colors().card : this.app.colors().ink2)
                  .textAlign(TextAlign.Center)
                  .width('100%')
                  .padding({ top: Space.md, bottom: Space.md })
                  .backgroundColor(this.typed().length > 0 && !this.busy ? this.app.colors().accent : this.app.colors().hover)
                  .borderRadius(9999)
                  .onClick(() => {
                    if (this.typed().length > 0) {
                      this.choose(this.typed());
                    }
                  })
              }
              .width('100%')
              .padding({ left: Space.md, right: Space.md, top: Space.lg })
            }

            Column().height(Space.xxl)
          }
          .width('100%')
          .padding({ left: Space.md, right: Space.md, top: Space.sm })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
    }
    .title(this.titleText())
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
      if (!this.started) {
        this.started = true;
        const raw: Object | undefined = context.pathInfo.param as Object | undefined;
        if (raw !== undefined && raw !== null) {
          this.applyParam(raw);
        } else {
          this.applyParam(this.param);
        }
        this.loadInfo();
      }
    })
  }
}

/** 路由入口（`router_map.json` 的 `FolderBuilder`，名字不能改）。 */
@Builder
export function FolderBuilder(name: string, param: Object) {
  FolderPage()
}
