import { AppState } from '../common/AppState';
import { TeamStore } from '../data/TeamStore';
import { Space } from '../common/Theme';
import { accentInkOf } from '../common/ThemePalette';
import { SidebarList } from './SidebarList';
import { IconInbox } from './Icons';
import { formatInboxBadge, pendingCountOf } from '../data/Pending';

/**
 * 抽屉内容 = 桌面端侧边栏 —— 1:1 对齐 RN `nav/ShellB.tsx:94-124`（`DrawerContent`，v0.4.12）。
 *
 * 自上而下：
 * 1. **头部**（`:97-117`）：`DS Bot` 文字 + 搜索圆钮 + **收件箱圆钮（带计数徽标）** + 新建圆钮
 *    （36×36 描边圆）；v0.4.12 把原来的「需要你」文字行收进了这个圆钮（T055）；
 * 2. **搜索框**（`:126-132`）：点搜索钮展开，高 36、圆角 10、底 `hover`；
 * 3. **会话列表**：`SidebarList`，可搜索过滤；
 * 4. **底部**：齿轮圆钮 → 设置。
 *
 * 与 RN 的差异：RN 的「新建」是 `Modal`（全屏遮罩），这里由外层 `Index` 用全屏覆盖层承载，
 * 本组件只负责发出 `onNewSheet` 请求。
 */
@ComponentV2
export struct DrawerContent {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Param current: string = '';
  @Event onOpen: (kind: string, id: string, name: string) => void = (kind: string, id: string, name: string) => undefined;
  @Event onNeeds: () => void = () => undefined;
  @Event onSettings: () => void = () => undefined;
  @Event onNewSheet: () => void = () => undefined;

  @Local searching: boolean = false;
  @Local query: string = '';

  private pending(): number {
    return pendingCountOf(this.store.team);
  }

  build() {
    Column() {
      // 头部：产品名 + 搜索 + 收件箱（计数徽标）+ 新建
      Row({ space: Space.sm }) {
        Text('DS Bot')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.app.colors().ink)
          .layoutWeight(1)

        Column() {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(16)
            .fontColor([this.app.colors().ink2])
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .border({ width: 1, color: this.app.colors().hair })
        .backgroundColor(this.app.colors().card)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .accessibilityText('搜索')
        .onClick(() => {
          this.searching = !this.searching;
          if (!this.searching) {
            this.query = '';
          }
        })

        Stack({ alignContent: Alignment.TopEnd }) {
          Column() {
            IconInbox({ markSize: 16, color: this.app.colors().ink2 })
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .border({ width: 1, color: this.app.colors().hair })
          .backgroundColor(this.app.colors().card)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)

          if (this.pending() > 0) {
            Text(formatInboxBadge(this.pending()))
              .fontSize(9)
              .fontWeight(700)
              .fontColor(accentInkOf(this.app.colors().accent))
              .constraintSize({ minWidth: 16 })
              .height(16)
              .padding({ left: 3.5, right: 3.5 })
              .borderRadius(8)
              .border({ width: 1.5, color: this.app.colors().home })
              .backgroundColor(this.app.colors().accent)
              .textAlign(TextAlign.Center)
              .offset({ x: 5, y: -5 })
          }
        }
        .width(36)
        .height(36)
        .accessibilityText(this.pending() > 0
          ? '收件箱，' + this.pending() + ' 件等你处理'
          : '收件箱')
        .onClick(() => {
          this.onNeeds();
        })

        Column() {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(16)
            .fontColor([this.app.colors().ink2])
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .border({ width: 1, color: this.app.colors().hair })
        .backgroundColor(this.app.colors().card)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .accessibilityText('新建')
        .onClick(() => {
          this.onNewSheet();
        })
      }
      .width('100%')
      .padding({ left: Space.lg, right: Space.lg, top: Space.md, bottom: 10 })

      // 搜索框
      if (this.searching) {
        Row({ space: Space.sm }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(15)
            .fontColor([this.app.colors().ink2])
          TextInput({ text: this.query, placeholder: '搜索团队' })
            .layoutWeight(1)
            .backgroundColor(Color.Transparent)
            .placeholderColor(this.app.colors().sub)
            .fontColor(this.app.colors().ink)
            .fontSize(15)
            .padding(0)
            .constraintSize({ minHeight: 20 })
            .defaultFocus(true)
            .onChange((value: string) => {
              this.query = value;
            })
        }
        .width('100%')
        .height(36)
        .padding({ left: 10, right: 10 })
        .borderRadius(10)
        .backgroundColor(this.app.colors().hover)
        .margin({ left: 14, right: 14, bottom: 8 })
      }

      // 会话列表
      Column() {
        SidebarList({
          app: this.app, store: this.store,
          query: this.searching ? this.query : '',
          current: this.current,
          onOpen: (kind: string, id: string, name: string) => {
            this.onOpen(kind, id, name);
          }
        })
      }
      .layoutWeight(1)
      .width('100%')

      // 底部：设置
      Row() {
        Column() {
          SymbolGlyph($r('sys.symbol.gearshape'))
            .fontSize(18)
            .fontColor([this.app.colors().ink2])
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .border({ width: 1, color: this.app.colors().hair })
        .backgroundColor(this.app.colors().card)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .accessibilityText('设置')
        .onClick(() => {
          this.onSettings();
        })

        Blank()
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: Space.sm, bottom: Space.md })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.app.colors().home)
  }
}
