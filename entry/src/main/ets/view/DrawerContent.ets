import { AppState } from '../common/AppState';
import { TeamStore } from '../data/TeamStore';
import { Space } from '../common/Theme';
import { SidebarList } from './SidebarList';
import { pendingCountOf } from '../data/Pending';

/**
 * 抽屉内容 = 桌面端侧边栏 —— 1:1 对齐 RN `nav/ShellB.tsx:43-154`（`DrawerContent`）。
 *
 * 自上而下：
 * 1. **头部**（`:94-102`）：`DS Bot` 文字 + 搜索圆钮 + 新建圆钮（36×36 描边圆）；
 * 2. **搜索框**（`:103-109`）：点搜索钮展开，高 36、圆角 10、底 `hover`；
 * 3. **需要你**（`:110-116`）：有待办时出现，行高 44，右侧 22 圆点数字徽标；
 * 4. **会话列表**（`:117-119`）：`SidebarList`，可搜索过滤；
 * 5. **底部**（`:144-151`）：齿轮圆钮 → 设置。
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
      // 头部：产品名 + 搜索 + 新建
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

      // 需要你
      if (this.pending() > 0) {
        Row() {
          Text('需要你')
            .fontSize(16)
            .fontColor(this.app.colors().accent)
            .layoutWeight(1)
          Column() {
            Text(String(this.pending()))
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(Color.White)
          }
          .constraintSize({ minWidth: 22, minHeight: 22 })
          .borderRadius(11)
          .padding({ left: 6, right: 6 })
          .backgroundColor(this.app.colors().accent)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }
        .width('auto')
        .height(44)
        .padding({ left: 12, right: 12 })
        .borderRadius(10)
        .margin({ left: 12, right: 12, bottom: 4 })
        .onClick(() => {
          this.onNeeds();
        })
        .accessibilityText('需要你')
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
