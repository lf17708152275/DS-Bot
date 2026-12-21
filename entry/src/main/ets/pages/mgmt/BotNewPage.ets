// 新建成员页 —— RN `mobile/src/screens/manage.tsx:519-572` 的 `NewBot` 重写。
//
// RN 是一个底部 Sheet（取消 / 标题 / 创建）；ArkUI 侧做成整页（路由 `BotNew`），
// 顶部一行「取消 · 新建成员 · 创建」，其余是名称、角色形状、角色颜色、模型。
// 端点：`create-bot`（`store.mgmt.createBot`），成功后回到列表并打开新成员的会话。
//
// 已知差异：形状选择器只显示名称（鸿蒙侧还没有 `characters.js` 的 SVG 剪影）；
//   模型选择是页内展开列表（RN 是底部 Sheet）。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { ApiError } from '../../data/api/Rpc';
import { Bot, ChatRouteParam, ModelRef } from '../../data/Models';
import { FontSize, Palette, Radius, Space } from '../../common/Theme';
import { AvatarView } from '../../view/Avatar';
import { MgmtCard, MgmtSectionTitle } from '../../view/MgmtUI';
import { SheetParam } from '../../common/SheetParam';
import { PICKER_COLORS, PICKER_SHAPES } from '../../common/Characters';
import { CharacterMark } from '../../view/CharacterMark';

// 形状与颜色都取 `characters.js` 的现役清单，避免两处各写一份。
const SHAPES: string[] = PICKER_SHAPES;
const COLORS: string[] = PICKER_COLORS;

/** 选择器格子间距（RN `PickGrid` 的 `gap = 8`）。 */
const PICK_GAP: number = 6;

function shapeLabel(id: string): string {
  switch (id) {
    case 'whale':
      return '鲸鱼';
    case 'star':
      return '星星';
    case 'moon':
      return '月亮';
    case 'cloud':
      return '云朵';
    case 'spark':
      return '火花';
    case 'bear':
      return '小熊';
    case 'puppy':
      return '小狗';
    case 'kitty':
      return '小猫';
    case 'bunny':
      return '兔子';
    case 'octopus':
      return '章鱼';
    case 'sprout':
      return '嫩芽';
    case 'bloom':
      return '小花';
    case 'acorn':
      return '橡果';
    case 'squircle':
      return '方圆';
    case 'gumdrop':
      return '软糖';
    case 'peanut':
      return '花生';
    case 'saucer':
      return '飞碟';
    case 'beacon':
      return '信标';
    case 'pebbles':
      return '卵石';
    case 'plus':
      return '十字';
    default:
      return id;
  }
}

function colorLabel(id: string): string {
  switch (id) {
    case 'black':
      return '墨黑';
    case 'brown':
      return '棕';
    case 'red':
      return '红';
    case 'orange':
      return '橙';
    case 'yellow':
      return '黄';
    case 'green':
      return '绿';
    case 'cyan':
      return '青';
    case 'blue':
      return '蓝';
    case 'violet':
      return '紫';
    case 'magenta':
      return '品红';
    case 'gray':
      return '灰';
    case 'aurora':
      return '极光';
    default:
      return id;
  }
}

function colorPaint(id: string): string {
  switch (id) {
    case 'black':
      return '#3c4048';
    case 'brown':
      return '#8d6e57';
    case 'red':
      return '#e5484d';
    case 'orange':
      return '#f76b15';
    case 'yellow':
      return '#d4a017';
    case 'green':
      return '#30a46c';
    case 'cyan':
      return '#12a5b4';
    case 'blue':
      return '#4f7df3';
    case 'violet':
      return '#7d5aff';
    case 'magenta':
      return '#d3458b';
    case 'gray':
      return '#8b8f98';
    case 'aurora':
      return '#5cc8a0';
    default:
      return '#8b8f98';
  }
}

@ComponentV2
export struct BotNewPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local draftName: string = '';
  @Local shape: string = 'star';
  @Local color: string = 'blue';
  /** 形状 / 颜色格子的实测边长（vp）；0 表示还没量出来。 */
  @Local shapeCell: number = 0;
  @Local colorCell: number = 0;
  @Local modelRef: string = '';
  @Local modelOpen: boolean = false;
  @Local busy: boolean = false;
  @Local errorText: string = '';

  aboutToAppear(): void {
    this.modelRef = this.defaultModelRef();
  }

  @Monitor('store.team')
  onTeamChanged(): void {
    if (this.modelRef.length === 0) {
      this.modelRef = this.defaultModelRef();
    }
  }

  private colors(): Palette {
    return this.app.colors();
  }

  private defaultModelRef(): string {
    const team = this.store.team;
    if (team === undefined || team.models === undefined || team.models.length === 0) {
      return '';
    }
    if (team.defaultModel !== undefined && team.defaultModel.length > 0) {
      for (let i = 0; i < team.models.length; i += 1) {
        if (team.models[i].ref === team.defaultModel) {
          return team.models[i].ref;
        }
      }
    }
    return team.models[0].ref;
  }

  private finalName(): string {
    const trimmed = this.draftName.trim();
    return trimmed.length > 0 ? trimmed : '新成员';
  }

  private hasClash(): boolean {
    const team = this.store.team;
    if (team === undefined) {
      return false;
    }
    const name = this.finalName().toLowerCase();
    for (let i = 0; i < team.bots.length; i += 1) {
      if (team.bots[i].name.toLowerCase() === name) {
        return true;
      }
    }
    return false;
  }

  private models(): ModelRef[] {
    const team = this.store.team;
    if (team === undefined || team.models === undefined) {
      return [];
    }
    const list: ModelRef[] = [];
    for (let i = 0; i < team.models.length; i += 1) {
      list.push(team.models[i]);
    }
    return list;
  }

  private modelLine(): string {
    if (this.modelRef.length === 0) {
      return '选择模型';
    }
    for (let i = 0; i < this.models().length; i += 1) {
      if (this.models()[i].ref === this.modelRef) {
        return this.models()[i].name;
      }
    }
    return this.modelRef;
  }

  private async createBot(): Promise<void> {
    if (this.busy || this.hasClash() || this.finalName().length === 0) {
      return;
    }
    this.busy = true;
    try {
      const created: Bot = await this.store.mgmt.createBot(this.finalName(), this.color, this.shape, this.modelRef);
      this.errorText = '';
      this.afterCreate(created.id, created.name);
    } catch (err) {
      const code = err instanceof ApiError ? (err as ApiError).code : '';
      if (code === 'unlock/canceled') {
        this.busy = false;
        return;
      }
      const message = err instanceof Error ? (err as Error).message : '';
      this.errorText = message.length > 0 ? message : (code.length > 0 ? code : '创建失败，请稍后再试');
    } finally {
      this.busy = false;
    }
  }

  // ------------------------------------------------------------ 视图

  /** 创建成功：在覆盖层里就交给外层「收起 + 打开新会话」，否则退回整栈路由的旧语义。 */
  private afterCreate(id: string, name: string): void {
    if (this.param instanceof SheetParam) {
      (this.param as SheetParam).onOpenChat('bot', id, name);
      return;
    }
    this.nav.pop();
    const target = new ChatRouteParam();
    target.kind = 'bot';
    target.id = id;
    target.name = name;
    this.nav.pushPathByName('Chat', target);
  }

  private cancel(): void {
    if (this.param instanceof SheetParam) {
      (this.param as SheetParam).onClose();
    } else {
      this.nav.pop();
    }
  }

  @Builder
  header() {
    Row() {
      Text('取消')
        .fontSize(FontSize.body)
        .fontColor(this.colors().ink2)
        .width(64)
        .height(48)
        .textAlign(TextAlign.Center)
        .accessibilityText('取消')
        .onClick(() => {
          this.cancel();
        })

      Text('新建成员')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().ink)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)

      Text('创建')
        .fontSize(FontSize.body)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().accent)
        .width(64)
        .height(48)
        .textAlign(TextAlign.Center)
        .opacity(this.busy || this.hasClash() ? 0.45 : 1)
        .accessibilityText('创建成员')
        .onClick(() => {
          this.createBot();
        })
    }
    .width('100%')
    .height(48)
    .padding({ left: Space.sm, right: Space.sm })
    .border({ width: { bottom: 0.5 }, color: { bottom: this.colors().line } })
  }

  @Builder
  shapeGrid() {
    // RN 是 `PickGrid columns={5}`：等宽方格子、自动换行，格子里画角色本身（`size * 0.72`）。
    // Grid + 固定高度会把格子拉满整块高度，所以用 Flex 换行 + 实测宽度算格子边长。
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
      ForEach(SHAPES, (id: string) => {
        Stack() {
          if (this.shapeCell > 0) {
            CharacterMark({
              shape: id,
              color: this.color,
              markSize: this.shapeCell * 0.72,
              dark: this.app.isDark()
            })
          }
        }
        .width(this.shapeCell)
        .height(this.shapeCell)
        .alignContent(Alignment.Center)
        .backgroundColor(this.colors().card)
        .borderRadius(Radius.sm)
        .border({
          width: this.shape === id ? 2 : 1,
          color: this.shape === id ? this.colors().accent : this.colors().line,
          radius: Radius.sm
        })
        .margin({ right: PICK_GAP, bottom: PICK_GAP })
        .accessibilityText('角色形状 ' + shapeLabel(id))
        .onClick(() => {
          this.shape = id;
        })
      }, (id: string) => 'new-shape:' + id)
    }
    .width('100%')
    .padding({ left: Space.md, right: Space.md, top: Space.sm })
    .onAreaChange((oldArea: Area, newArea: Area) => {
      const box = Number.parseFloat(newArea.width.toString());
      if (Number.isNaN(box) || box <= 0) {
        return;
      }
      // 5 列 + 4 道间距；左右各留 12，再多留一格间距防换行。
      const cell = Math.floor((box - 24 - PICK_GAP * 5) / 5);
      if (cell > 0 && cell !== this.shapeCell) {
        this.shapeCell = cell;
      }
    })
  }

  @Builder
  colorGrid() {
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
      ForEach(COLORS, (id: string) => {
        Stack() {
          Column()
            .width(this.colorCell * 0.52)
            .height(this.colorCell * 0.52)
            .borderRadius(this.colorCell * 0.52)
            .backgroundColor(colorPaint(id))
        }
        .width(this.colorCell)
        .height(this.colorCell)
        .alignContent(Alignment.Center)
        .backgroundColor(this.color === id ? this.colors().hover : Color.Transparent)
        .borderRadius(Radius.sm)
        .border({
          width: this.color === id ? 2 : 1,
          color: this.color === id ? this.colors().accent : this.colors().line,
          radius: Radius.sm
        })
        .margin({ right: PICK_GAP, bottom: PICK_GAP })
        .accessibilityText('角色颜色 ' + colorLabel(id))
        .onClick(() => {
          this.color = id;
        })
      }, (id: string) => 'new-color:' + id)
    }
    .width('100%')
    .padding({ left: Space.md, right: Space.md, top: Space.sm })
    .onAreaChange((oldArea: Area, newArea: Area) => {
      const box = Number.parseFloat(newArea.width.toString());
      if (Number.isNaN(box) || box <= 0) {
        return;
      }
      // 6 列 + 5 道间距。
      const cell = Math.floor((box - 24 - PICK_GAP * 6) / 6);
      if (cell > 0 && cell !== this.colorCell) {
        this.colorCell = cell;
      }
    })
  }

  build() {
    NavDestination() {
      Column() {
        this.header()
        Scroll() {
          Column() {
            if (this.errorText.length > 0) {
              Text(this.errorText)
                .fontSize(FontSize.caption)
                .fontColor(this.colors().danger)
                .width('100%')
                .margin({ top: Space.sm })
            }

            // RN 只画头像本身（`manage.tsx:543-546`），名字在下面的输入框里。
            Column() {
              AvatarView({ palette: this.colors(), name: this.finalName(), image: '',
                avatarSize: 72, tint: colorPaint(this.color),
                shape: this.shape, color: this.color, dark: this.app.isDark() })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .padding({ top: Space.sm, bottom: Space.sm })

            MgmtSectionTitle({ app: this.app, label: '名字' })
            MgmtCard() {
              Column() {
                TextInput({ text: this.draftName, placeholder: '新成员' })
                  .fontSize(FontSize.body)
                  .fontColor(this.colors().ink)
                  .placeholderColor(this.colors().sub)
                  .backgroundColor('#00000000')
                  .padding({ left: Space.lg, right: Space.lg })
                  .height(48)
                  .onChange((next: string) => {
                    this.draftName = next;
                  })
                if (this.hasClash()) {
                  Text('已有同名成员，请换一个名字')
                    .fontSize(FontSize.caption)
                    .fontColor(this.colors().danger)
                    .width('100%')
                    .padding({ left: Space.lg, right: Space.lg, bottom: Space.sm })
                }
              }
              .width('100%')
            }

            MgmtSectionTitle({ app: this.app, label: '形象' })
            MgmtCard() {
              this.shapeGrid()
            }

            MgmtSectionTitle({ app: this.app, label: '颜色' })
            MgmtCard() {
              this.colorGrid()
            }

            MgmtSectionTitle({ app: this.app, label: '模型' })
            MgmtCard() {
              Column() {
                Row() {
                  Text(this.modelLine())
                    .fontSize(FontSize.body)
                    .fontColor(this.modelRef.length > 0 ? this.colors().ink : this.colors().sub)
                    .layoutWeight(1)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text('›')
                    .fontSize(FontSize.body)
                    .fontColor(this.colors().sub)
                }
                .width('100%')
                .constraintSize({ minHeight: 50 })
                .padding({ left: Space.lg, right: Space.lg })
                .onClick(() => {
                  this.modelOpen = !this.modelOpen;
                })
                if (this.modelOpen) {
                  ForEach(this.models(), (model: ModelRef) => {
                    Column() {
                      Divider()
                        .strokeWidth(0.5)
                        .color(this.colors().line)
                        .margin({ left: Space.lg })
                      Row() {
                        Text(model.name)
                          .fontSize(FontSize.body)
                          .fontColor(this.colors().ink)
                          .layoutWeight(1)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(model.ref === this.modelRef ? '当前' : '')
                          .fontSize(FontSize.caption)
                          .fontColor(this.colors().accent)
                      }
                      .width('100%')
                      .constraintSize({ minHeight: 44 })
                      .padding({ left: Space.lg, right: Space.lg })
                      .onClick(() => {
                        this.modelRef = model.ref;
                        this.modelOpen = false;
                      })
                    }
                    .width('100%')
                  }, (model: ModelRef) => 'new-model:' + model.ref)
                }
              }
              .width('100%')
            }

            Column().height(40)
          }
          .width('100%')
          .padding({ left: Space.lg, right: Space.lg })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.colors().bg)
    }
    .title('新建成员')
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
    })
    // Navigation 会先于外层 Index 消费系统返回（与 SettingsHomePage 同坑）：sheet 根页自己接住，
    // 否则系统返回只弹走本页、覆盖层不关，留下空白 Navigation（整页白屏）。
    .onBackPressed((): boolean => {
      this.cancel();
      return true;
    })
  }
}

@Builder
export function BotNewBuilder(name: string, param: Object) {
  BotNewPage({ param: param })
}
