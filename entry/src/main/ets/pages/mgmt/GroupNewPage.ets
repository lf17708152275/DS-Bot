// 新建群页 —— RN `mobile/src/screens/manage.tsx:727-784` 的 `NewGroup` 重写。
//
// RN 是底部 Sheet：取消 / 新建群聊 / 创建。这里做成整页（路由 `GroupNew`）：
// 一行人头 + 提示「至少选两个成员」+ 成员多选列表（选中者里第一个当管理员，可改）。
// 端点：`create-room`（`store.mgmt.createRoom`，`greet: true` 由 api 层固定）。
// 成功后回到列表并打开新群会话。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { ApiError } from '../../data/api/Rpc';
import { Bot, ChatRouteParam, Room } from '../../data/Models';
import { FontSize, Palette, Radius, Space } from '../../common/Theme';
import { AvatarView, storedShape, storedColor } from '../../view/Avatar';
import { lookColor, lookShape } from '../../common/Characters';
import { MgmtCard, MgmtDivider, MgmtSectionTitle } from '../../view/MgmtUI';
import { SheetParam } from '../../common/SheetParam';

@ComponentV2
export struct GroupNewPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local picked: string[] = [];
  @Local adminDraft: string = '';
  @Local busy: boolean = false;
  @Local errorText: string = '';

  private colors(): Palette {
    return this.app.colors();
  }

  private bots(): Bot[] {
    const team = this.store.team;
    if (team === undefined) {
      return [];
    }
    return team.bots;
  }

  private isPicked(id: string): boolean {
    return this.picked.indexOf(id) >= 0;
  }

  /** 选中的第一个当管理员，除非用户另指了一个仍在选中集合里的成员（RN 同规则）。 */
  private lead(): string {
    if (this.adminDraft.length > 0 && this.isPicked(this.adminDraft)) {
      return this.adminDraft;
    }
    return this.picked.length > 0 ? this.picked[0] : '';
  }

  private ready(): boolean {
    return this.lead().length > 0 && this.picked.length >= 2;
  }

  private togglePick(id: string): void {
    const next: string[] = [];
    let removed = false;
    for (let i = 0; i < this.picked.length; i += 1) {
      if (this.picked[i] === id) {
        removed = true;
      } else {
        next.push(this.picked[i]);
      }
    }
    if (!removed) {
      next.push(id);
    }
    this.picked = next;
    if (this.adminDraft === id && removed) {
      this.adminDraft = '';
    }
  }

  private async createGroup(): Promise<void> {
    if (this.busy || !this.ready()) {
      return;
    }
    const lead = this.lead();
    const members: string[] = [lead];
    for (let i = 0; i < this.picked.length; i += 1) {
      if (this.picked[i] !== lead) {
        members.push(this.picked[i]);
      }
    }
    this.busy = true;
    try {
      const created: Room = await this.store.mgmt.createRoom(members, lead);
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

  /** 建群成功：覆盖层里交给外层收起并打开新群，否则走旧的两步（pop + push Chat）。 */
  private afterCreate(id: string, name: string): void {
    if (this.param instanceof SheetParam) {
      (this.param as SheetParam).onOpenChat('room', id, name);
      return;
    }
    this.nav.pop();
    const target = new ChatRouteParam();
    target.kind = 'room';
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

      Text('新建群聊')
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
        .opacity(this.ready() && !this.busy ? 1 : 0.45)
        .accessibilityText('创建群')
        .onClick(() => {
          this.createGroup();
        })
    }
    .width('100%')
    .height(48)
    .padding({ left: Space.sm, right: Space.sm })
    .border({ width: { bottom: 0.5 }, color: { bottom: this.colors().line } })
  }

  @Builder
  memberSection() {
    MgmtSectionTitle({ app: this.app, label: '成员' })
    MgmtCard() {
      Column() {
        ForEach(this.bots(), (bot: Bot, index: number) => {
          Column() {
            if (index > 0) {
              MgmtDivider({ app: this.app })
            }
            Row({ space: Space.sm }) {
              Row({ space: Space.sm }) {
                AvatarView({ palette: this.colors(), name: bot.name, image: '',
                  avatarSize: 32, tint: bot.color !== undefined ? bot.color : '',
                  shape: lookShape(bot.id, storedShape(bot.avatar)),
                  color: lookColor(bot.id, storedColor(bot.color)),
                  dark: this.app.isDark() })
                Text(bot.name)
                  .fontSize(FontSize.body)
                  .fontColor(this.colors().ink)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
              }
              .layoutWeight(1)
              .onClick(() => {
                this.togglePick(bot.id);
              })

              if (this.isPicked(bot.id) && this.lead() === bot.id) {
                Text('管理员')
                  .fontSize(11)
                  .fontColor(this.colors().accent)
                  .backgroundColor(this.colors().hover)
                  .borderRadius(Radius.sm)
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              } else if (this.isPicked(bot.id) && this.picked.length > 1) {
                Text('设为管理员')
                  .fontSize(FontSize.caption)
                  .fontColor(this.colors().ink2)
                  .padding({ left: 6, right: 6, top: 4, bottom: 4 })
                  .onClick(() => {
                    this.adminDraft = bot.id;
                  })
              }

              Column() {
                if (this.isPicked(bot.id)) {
                  Text('✓')
                    .fontSize(14)
                    .fontColor(this.colors().card)
                }
              }
              .width(22)
              .height(22)
              .borderRadius(11)
              .border({ width: 1.5, color: this.isPicked(bot.id) ? this.colors().accent : this.colors().line })
              .backgroundColor(this.isPicked(bot.id) ? this.colors().accent : '#00000000')
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
              .onClick(() => {
                this.togglePick(bot.id);
              })
            }
            .width('100%')
            .constraintSize({ minHeight: 52 })
            .padding({ left: Space.lg, right: Space.lg, top: Space.xs, bottom: Space.xs })
          }
          .width('100%')
        }, (bot: Bot) => 'gn-member:' + bot.id)
      }
      .width('100%')
    }
  }

  build() {
    NavDestination() {
      Column() {
        this.header()
        Scroll() {
          Column() {
            Text('至少选两个成员，管理员主持本群；建群后管理员会先开口问这个群要做什么。')
              .fontSize(FontSize.caption)
              .fontColor(this.colors().ink2)
              .width('100%')
              .margin({ top: 14 })
            if (this.errorText.length > 0) {
              Text(this.errorText)
                .fontSize(FontSize.caption)
                .fontColor(this.colors().danger)
                .width('100%')
                .margin({ top: Space.sm })
            }
            if (this.bots().length > 0) {
              this.memberSection()
            }
            Column().height(40)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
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
    .title('新建群聊')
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
export function GroupNewBuilder(name: string, param: Object) {
  GroupNewPage({ param: param })
}
