// 电脑页 —— 1:1 对齐 RN `mobile/src/screens/manage.tsx:1146-1188` 的 `Computers`。
//
// 原页面是 demo 的「设备」主 tab：卡片 + 流光链路（`LinkBand`）+ 协议抽屉（`DevDrawer`）+
// 展开 rtt/心跳。RN 里只有一个普通的设置子页：
//   BackRow(Computers) → Section(Computers)：每台「名字 / 状态 · 指纹 / 切换 · 移除」，
//   末尾一行「添加电脑」。
// 按 D-022 的回滚要求，链路与调试信息在这里一并去掉。

import { AppState } from '../common/AppState';
import { TeamStore } from '../data/TeamStore';
import { SavedComputer, DeviceIdentity } from '../data/Models';
import { listComputers, setActiveComputer, removeComputer, loadIdentity } from '../data/Store';
import { sha256, utf8 } from '../link/Crypto';
import { FontSize, Space } from '../common/Theme';
import { SheetParam } from '../common/SheetParam';

/** `fingerprint(key)`：SHA-256 前 16 个十六进制字符、大写、每 4 位一组（`manage.tsx:1141`）。 */
function fingerprintOf(key: string): string {
  if (key.length === 0) {
    return '…';
  }
  try {
    const digest = sha256(utf8(key));
    let hex = '';
    for (let i = 0; i < digest.byteLength && hex.length < 16; i += 1) {
      const part = digest[i].toString(16);
      hex += part.length === 1 ? '0' + part : part;
    }
    const upper = hex.slice(0, 16).toUpperCase();
    const groups: string[] = [];
    for (let i = 0; i < upper.length; i += 4) {
      if (i + 4 <= upper.length) {
        groups.push(upper.slice(i, i + 4));
      }
    }
    return groups.length > 0 ? groups.join(' ') : upper;
  } catch (error) {
    return '…';
  }
}

@ComponentV2
export struct ComputersPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Param nav: NavPathStack = new NavPathStack();
  /** 设置页 push 进来时带 `SheetParam`，用于「添加电脑」收起整个覆盖层。 */
  @Param param: Object = new Object();

  @Local computers: SavedComputer[] = [];
  @Local activeId: string = '';

  aboutToAppear(): void {
    this.refresh();
  }

  private async refresh(): Promise<void> {
    try {
      const list = await listComputers();
      this.computers = list.computers;
      this.activeId = list.activeId ?? '';
    } catch (error) {
    }
  }

  /** 当前正在连的那台：RN 用 `computer?.hostDeviceId`，这里用保存的 activeId。 */
  private isActive(item: SavedComputer): boolean {
    return item.hostDeviceId === this.activeId;
  }

  private statusLine(item: SavedComputer): string {
    let state = '未连接';
    if (this.isActive(item)) {
      state = this.store.online ? '已连接' : '连接中…';
    }
    return state + ' · ' + fingerprintOf(item.hostKey);
  }

  private async switchTo(item: SavedComputer): Promise<void> {
    await setActiveComputer(item.hostDeviceId);
    try {
      const identity: DeviceIdentity = await loadIdentity();
      this.store.stop();
      this.store.start(item, identity);
      this.app.hasComputer = true;
    } catch (error) {
    }
    await this.refresh();
  }

  /** 移除：`confirmDanger` 的对话框等价物（RN `nav/confirm-danger.ts`）。 */
  private forget(item: SavedComputer): void {
    const name = item.name.length > 0 ? item.name : item.server;
    AlertDialog.show({
      title: '移除「' + name + '」？',
      message: '这台电脑会从列表里删掉，需要重新配对才能连上。',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '移除',
        fontColor: this.app.colors().danger,
        action: () => {
          this.doForget(item);
        }
      }
    });
  }

  private async doForget(item: SavedComputer): Promise<void> {
    try {
      const remaining = await removeComputer(item.hostDeviceId);
      this.computers = remaining;
      if (this.isActive(item)) {
        this.store.stop();
        this.app.hasComputer = remaining.length > 0;
        if (remaining.length > 0) {
          await setActiveComputer(remaining[0].hostDeviceId);
        }
      }
      await this.refresh();
    } catch (error) {
    }
  }

  /**
   * 「添加电脑」：RN 的 `actions.add` 把 Boot 切回 Pair 屏（保留现有列表）。
   *
   * 这里不能直接改 `hasComputer`：设置页是 `Index` 里**不透明的全屏覆盖层**，
   * 底下切出来的 `PairView` 会被它整个盖住，用户看到的就是「点了没反应」。
   * 正确顺序是 ① 置 `pairing` 让根内容切到配对页，② 调 `SheetParam.onClose()`
   * 收起覆盖层。配对页的「取消」由 `Index` 恢复 `pairing=false` 回到会话页。
   */
  private addComputer(): void {
    this.app.pairing = true;
    if (this.param instanceof SheetParam) {
      (this.param as SheetParam).onClose();
    }
  }

  @Builder
  backRow() {
    Row() {
      // 与侧聊页头部（`SidePage.ets` 的 `styles.head`）及 `MgmtHeader` 统一：
      // `Text('‹')` 28 号 + 固定 40×40 + `ink2`，左右边距 `Space.lg`。
      // 不要换回 `SymbolGlyph(chevron_left)` —— 它按 `FontSize.body`(17) 渲染且只有
      // `constraintSize` 下限，视觉上明显比侧聊页的小一圈、位置也更靠左。
      Text('‹')
        .fontSize(28)
        .fontColor(this.app.colors().ink2)
        .width(40)
        .height(40)
        .textAlign(TextAlign.Center)
        .accessibilityText('返回')
        .onClick(() => {
          this.nav.pop();
        })

      Text('电脑')
        .fontSize(16)
        .fontWeight(600)
        .fontColor(this.app.colors().ink)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)

      Row().width(40)
    }
    .width('100%')
    .height(52)
    .padding({ left: Space.lg, right: Space.lg })
  }

  @Builder
  divider() {
    Divider()
      .strokeWidth(0.5)
      .color(this.app.colors().line)
      .margin({ left: Space.lg })
  }

  build() {
    Column() {
      this.backRow()

      Scroll() {
        Column() {
          Text('电脑')
            .fontSize(11)
            .fontColor(this.app.colors().ink2)
            .letterSpacing(0.6)
            .width('100%')
            .padding({ left: Space.xs, top: Space.lg, bottom: 6 })

          Column() {
            ForEach(this.computers, (item: SavedComputer, index: number) => {
              if (index > 0) {
                this.divider()
              }
              Row({ space: Space.sm }) {
                Column({ space: 2 }) {
                  Text(item.name.length > 0 ? item.name : item.server)
                    .fontSize(16)
                    .fontColor(this.app.colors().ink)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text(this.statusLine(item))
                    .fontSize(13)
                    .fontColor(this.app.colors().sub)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (!this.isActive(item)) {
                  Text('切换')
                    .fontSize(16)
                    .fontColor(this.app.colors().accent)
                    .constraintSize({ minHeight: 44 })
                    .textAlign(TextAlign.Center)
                    .accessibilityText('切换到 ' + item.name)
                    .onClick(() => {
                      this.switchTo(item);
                    })
                }

                Text('移除')
                  .fontSize(16)
                  .fontColor(this.app.colors().sub)
                  .constraintSize({ minWidth: 44, minHeight: 44 })
                  .textAlign(TextAlign.End)
                  .accessibilityText('移除 ' + item.name)
                  .onClick(() => {
                    this.forget(item);
                  })
              }
              .width('100%')
              .constraintSize({ minHeight: 50 })
              .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
            }, (item: SavedComputer) => item.hostDeviceId)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .backgroundColor(this.app.colors().card)
          .borderRadius(12)
          .border({ width: 0.5, color: this.app.colors().line })
          .clip(true)

          Column() {
            Row() {
              Text('添加电脑')
                .fontSize(16)
                .fontColor(this.app.colors().ink)
                .layoutWeight(1)
              Text('›')
                .fontSize(20)
                .fontColor(this.app.colors().sub)
            }
            .width('100%')
            .constraintSize({ minHeight: 50 })
            .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
            .accessibilityText('添加电脑')
            .onClick(() => {
              this.addComputer();
            })
          }
          .width('100%')
          .backgroundColor(this.app.colors().card)
          .borderRadius(12)
          .border({ width: 0.5, color: this.app.colors().line })
          .clip(true)
          .margin({ top: Space.md })

          Column().height(Space.xl)
        }
        .width('100%')
        .padding({ left: 14, right: 14 })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.app.colors().bg)
  }
}

@ComponentV2
struct ComputersRoutePage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Param param: Object = new Object();
  @Local nav: NavPathStack = new NavPathStack();

  build() {
    NavDestination() {
      ComputersPage({ app: this.app, store: this.store, nav: this.nav, param: this.param })
    }
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
    })
  }
}

@Builder
export function ComputersBuilder(name: string, param: Object) {
  ComputersRoutePage({ param: param })
}
