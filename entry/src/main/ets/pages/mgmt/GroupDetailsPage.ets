// 群详情页 —— RN `mobile/src/screens/manage.tsx:579-638` 的 `GroupDetails` 重写。
//
// 结构：群头像 · 群名 · 「N 成员 · 管理员 X」· 群公告 · 成员列表（点进成员详情）·
// 谁会回答 · 记忆入口 · 进入群会话。右上角齿轮进群设置。
// 端点：只读（`store.team.rooms` / `store.team.bots`）+ `memory` 路由；
// 唯一写操作是「什么都不写」——本页不发请求，全部跳转。
//
// 已知差异：`RoomAvatar`（多个成员头像叠成一张）还没移植，这里用群名首字母的圆头像代替。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { Bot, Room } from '../../data/Models';
import { FontSize, Palette, Radius, Space } from '../../common/Theme';
import { AvatarView, storedShape, storedColor } from '../../view/Avatar';
import { RoomAvatarView, RoomMember, membersOfRoom } from '../../view/RoomAvatar';
import { lookColor, lookShape } from '../../common/Characters';
import { MgmtCard, MgmtDivider, MgmtRow, MgmtSectionTitle } from '../../view/MgmtUI';
import { MemoryRouteParam, BotRouteParam } from './BotDetailsPage';

/** 路由参数（ADR-5 的 `GroupRouteParam{roomId}`）。放本页，避免为一个参数改 data 层。 */
export class GroupRouteParam {
  roomId: string = '';
}

/** 群一名：`named` 或有自定义名时用 `name`，否则是「你 + 成员名」（RN `ui/phrases.ts:4`）。 */
export function roomTitleOf(room: Room): string {
  if (room.named === true) {
    return room.name;
  }
  if (room.name.length === 0) {
    return '群聊';
  }
  return room.name;
}

@ComponentV2
export struct GroupDetailsPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local roomId: string = '';
  @Local avatarImage: string = '';

  private avatarRef: string = '';

  @Monitor('store.team')
  onTeamChanged(): void {
    this.syncAvatar();
  }

  private colors(): Palette {
    return this.app.colors();
  }

  private roomOrUndefined(): Room | undefined {
    const team = this.store.team;
    if (team === undefined || team.rooms === undefined) {
      return undefined;
    }
    for (let i = 0; i < team.rooms.length; i += 1) {
      if (team.rooms[i].id === this.roomId) {
        return team.rooms[i];
      }
    }
    return undefined;
  }

  private roomOrEmpty(): Room {
    const room = this.roomOrUndefined();
    return room === undefined ? new Room() : room;
  }

  private botOrUndefined(id: string): Bot | undefined {
    const team = this.store.team;
    if (team === undefined || id.length === 0) {
      return undefined;
    }
    for (let i = 0; i < team.bots.length; i += 1) {
      if (team.bots[i].id === id) {
        return team.bots[i];
      }
    }
    return undefined;
  }

  private members(room: Room): Bot[] {
    const list: Bot[] = [];
    const ids = room.members !== undefined ? room.members : [];
    for (let i = 0; i < ids.length; i += 1) {
      const bot = this.botOrUndefined(ids[i]);
      if (bot !== undefined) {
        list.push(bot);
      }
    }
    return list;
  }

  private adminName(room: Room): string {
    const admin = this.botOrUndefined(room.admin);
    return admin === undefined ? '' : admin.name;
  }

  private modeLabel(room: Room): string {
    const hasAdmin = this.botOrUndefined(room.admin) !== undefined;
    const mode = hasAdmin ? (room.mode.length > 0 ? room.mode : 'admin') : 'everyone';
    return mode === 'admin' ? '管理员主导' : '所有人';
  }

  private syncAvatar(): void {
    const room = this.roomOrUndefined();
    if (room === undefined || room.avatar === undefined) {
      this.avatarImage = '';
      return;
    }
    const data = room.avatar.image;
    if (data !== undefined && data.length > 0) {
      this.avatarImage = data;
      return;
    }
    const ref = room.avatar.imageRef !== undefined ? room.avatar.imageRef : '';
    if (ref.length === 0 || ref === this.avatarRef) {
      return;
    }
    this.avatarRef = ref;
    this.store.fetchAvatar(room.id, true, ref).then((loaded: string | undefined) => {
      if (loaded !== undefined && loaded.length > 0) {
        this.avatarImage = loaded;
      }
    }).catch(() => undefined);
  }

  private openSettings(room: Room): void {
    const target = new GroupRouteParam();
    target.roomId = room.id;
    this.nav.pushPathByName('GroupSettings', target);
  }

  private openMember(bot: Bot): void {
    const target = new BotRouteParam();
    target.botId = bot.id;
    this.nav.pushPathByName('BotDetails', target);
  }

  private openMemory(room: Room): void {
    const target = new MemoryRouteParam();
    target.id = room.id;
    target.name = roomTitleOf(room);
    target.group = true;
    this.nav.pushPathByName('Memory', target);
  }

  // ------------------------------------------------------------ 视图

  @Builder
  header(room: Room) {
    Row() {
      Text('‹')
        .fontSize(28)
        .fontColor(this.colors().ink2)
        .width(40)
        .height(40)
        .textAlign(TextAlign.Center)
        .accessibilityText('返回')
        .onClick(() => {
          this.nav.pop();
        })

      Text(roomTitleOf(room))
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().ink)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .textAlign(TextAlign.Center)

      Text('设置')
        .fontSize(FontSize.body)
        .fontColor(this.colors().accent)
        .width(52)
        .height(40)
        .textAlign(TextAlign.Center)
        .accessibilityText('群设置')
        .onClick(() => {
          this.openSettings(room);
        })
    }
    .width('100%')
    .height(52)
    .padding({ left: Space.sm, right: Space.sm })
  }

  /** 群成员角色（拼座头像的来源）。 */
  private roomMembers(room: Room): RoomMember[] {
    const team = this.store.team;
    return team === undefined ? [] : membersOfRoom(room, team.bots);
  }

  @Builder
  identity(room: Room) {
    Column() {
      RoomAvatarView({
        members: this.roomMembers(room),
        image: this.avatarImage,
        avatarSize: 56,
        dark: this.app.isDark(),
        ring: this.colors().bg
      })
      Text(roomTitleOf(room))
        .fontSize(18)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().ink)
        .margin({ top: 10 })
        .textAlign(TextAlign.Center)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(String(this.members(room).length) + ' 名成员 · '
        + (this.adminName(room).length > 0 ? '管理员 ' + this.adminName(room) : '没有管理员'))
        .fontSize(FontSize.caption)
        .fontColor(this.colors().ink2)
        .margin({ top: 2 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .margin({ bottom: Space.md })
  }

  @Builder
  noticeSection(room: Room) {
    if (room.notice.length > 0) {
      Text(room.notice)
        .fontSize(FontSize.caption)
        .fontColor(this.colors().ink2)
        .maxLines(5)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .margin({ top: Space.md })
    } else {
      // RN `manage.tsx:600-604`：没有公告时是一行居中的灰字入口，不是卡片行。
      Column() {
        Text('在群设置里添加群公告')
          .fontSize(FontSize.caption)
          .fontColor(this.colors().ink2)
          .accessibilityText('在群设置里添加群公告')
          .onClick(() => {
            this.openSettings(room);
          })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({ top: Space.md, bottom: Space.md })
    }
  }

  @Builder
  memberSection(room: Room) {
    MgmtSectionTitle({ app: this.app, label: '成员 · ' + String(this.members(room).length) })
    MgmtCard() {
      Column() {
        ForEach(this.members(room), (bot: Bot, index: number) => {
          Column() {
            if (index > 0) {
              MgmtDivider({ app: this.app })
            }
            Row({ space: Space.sm }) {
              AvatarView({ palette: this.colors(), name: bot.name, image: '',
                avatarSize: 32, tint: bot.color !== undefined ? bot.color : '',
                shape: lookShape(bot.id, storedShape(bot.avatar)),
                color: lookColor(bot.id, storedColor(bot.color)),
                dark: this.app.isDark() })
              Column() {
                Row({ space: 6 }) {
                  Text(bot.name)
                    .fontSize(FontSize.body)
                    .fontColor(this.colors().ink)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (bot.id === room.admin) {
                    Text('管理员')
                      .fontSize(11)
                      .fontColor(this.colors().accent)
                      .backgroundColor(this.colors().hover)
                      .borderRadius(Radius.sm)
                      .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                  }
                }
                if (bot.role !== undefined && bot.role.length > 0) {
                  Text(bot.role)
                    .fontSize(FontSize.caption)
                    .fontColor(this.colors().ink2)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .constraintSize({ minHeight: 52 })
            .padding({ left: Space.lg, right: Space.lg, top: Space.xs, bottom: Space.xs })
            .onClick(() => {
              this.openMember(bot);
            })
          }
          .width('100%')
        }, (bot: Bot) => 'member:' + bot.id)
      }
      .width('100%')
    }
  }

  /** RN `manage.tsx:616-617`：一节标题 + 一行纯文本，没有卡片与箭头。 */
  @Builder
  answerSection(room: Room) {
    MgmtSectionTitle({ app: this.app, label: '谁会回答' })
    Text(this.modeLabel(room))
      .fontSize(FontSize.caption)
      .fontColor(this.colors().ink)
      .width('100%')
  }

  @Builder
  memorySection(room: Room) {
    MgmtSectionTitle({ app: this.app, label: '记忆' })
    MgmtCard() {
      MgmtRow({ app: this.app, label: '记忆', value: '管理', showChevron: true, onTap: () => {
        this.openMemory(room);
      } })
    }
  }

  build() {
    NavDestination() {
      Column() {
        this.header(this.roomOrEmpty())
        if (this.roomOrUndefined() === undefined) {
          Column() {
            Text(this.roomId.length === 0 ? '没有指定群' : '找不到这个群，可能已被删除')
              .fontSize(FontSize.body)
              .fontColor(this.colors().ink2)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Scroll() {
            Column() {
              this.identity(this.roomOrEmpty())
              this.noticeSection(this.roomOrEmpty())
              this.memberSection(this.roomOrEmpty())
              this.answerSection(this.roomOrEmpty())
              if (this.store.team === undefined || this.store.team.memory !== false) {
                this.memorySection(this.roomOrEmpty())
              }
              Column().height(40)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding({ left: Space.lg, right: Space.lg, top: Space.xs })
          }
          .layoutWeight(1)
          .width('100%')
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.colors().bg)
    }
    .title(roomTitleOf(this.roomOrEmpty()))
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
      const raw: Object | undefined = context.pathInfo.param as Object | undefined;
      if (raw !== undefined && raw !== null) {
        const record = raw as Record<string, Object>;
        const id = record['roomId'];
        if (typeof id === 'string') {
          this.roomId = id as string;
        }
      }
      this.syncAvatar();
    })
  }
}

@Builder
export function GroupDetailsBuilder(name: string, param: Object) {
  GroupDetailsPage()
}
