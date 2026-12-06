// 「需要你」页（`mobile/src/screens/NeedsYou.tsx` 的重写）。
//
// 分组用电脑端的三段（`inbox-text.js:INBOX_SECTIONS`）：等你决定 / 需要修复 / 建议。
// 每组带计数徽标，头部带总数徽标；点一行跳进那条待办所在的会话（群优先，其次 Bot）。
//
// 已知偏差：RN 会带 `focus`（要展开哪张 Dock 卡片）过去；ArkTS 侧 `ChatRouteParam`
// 没有该字段，这里只跳会话，由 Dock 自己选「第一条需要你」展开。见 05-batch1-report。

import { AppState } from '../common/AppState';
import { TeamStore } from '../data/TeamStore';
import { ChatRouteParam, Bot, Room } from '../data/Models';
import { AvatarView, storedShape, storedColor } from '../view/Avatar';
import { RoomAvatarView, RoomMember, membersOfRoom } from '../view/RoomAvatar';
import { lookColor, lookShape } from '../common/Characters';
import { InboxSection, PendingItem, chatTargetOf, inboxSections, pendingCountOf, pendingInGroup } from '../data/Pending';
import { Palette, FontSize, Space } from '../common/Theme';
import { SheetParam } from '../common/SheetParam';
import { SheetHeader } from '../view/SheetHeader';

class PendingGroupView {
  group: string = '';
  title: string = '';
  items: PendingItem[] = [];
}

@ComponentV2
export struct NeedsYouPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local stack: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();
  @Local groups: PendingGroupView[] = [];
  @Local total: number = 0;

  aboutToAppear(): void {
    this.rebuild();
  }

  @Monitor('store.team')
  onTeamChanged(): void {
    this.rebuild();
  }

  private rebuild(): void {
    const team = this.store.team;
    const sections: InboxSection[] = inboxSections();
    const groups: PendingGroupView[] = [];
    for (let i = 0; i < sections.length; i += 1) {
      const items = pendingInGroup(team, sections[i].group);
      if (items.length === 0) {
        continue;
      }
      const view = new PendingGroupView();
      view.group = sections[i].group;
      view.title = sections[i].title;
      view.items = items;
      groups.push(view);
    }
    this.groups = groups;
    this.total = pendingCountOf(team);
  }

  private botOf(botId: string): Bot | undefined {
    const team = this.store.team;
    if (team === undefined || botId.length === 0) {
      return undefined;
    }
    for (let i = 0; i < team.bots.length; i += 1) {
      if (team.bots[i].id === botId) {
        return team.bots[i];
      }
    }
    return undefined;
  }

  private roomOf(roomId: string): Room | undefined {
    const team = this.store.team;
    if (team === undefined || roomId.length === 0 || team.rooms === undefined) {
      return undefined;
    }
    for (let i = 0; i < team.rooms.length; i += 1) {
      if (team.rooms[i].id === roomId) {
        return team.rooms[i];
      }
    }
    return undefined;
  }

  private botShape(botId: string): string {
    const bot = this.botOf(botId);
    return bot === undefined ? '' : lookShape(bot.id, storedShape(bot.avatar));
  }

  private botColor(botId: string): string {
    const bot = this.botOf(botId);
    return bot === undefined ? '' : lookColor(bot.id, storedColor(bot.color));
  }

  private roomMembers(roomId: string): RoomMember[] {
    const team = this.store.team;
    const room = this.roomOf(roomId);
    return team === undefined || room === undefined ? [] : membersOfRoom(room, team.bots);
  }

  private rowName(item: PendingItem): string {
    const parts: string[] = [];
    const bot = this.botOf(item.botId);
    if (bot !== undefined && item.kind !== 'room-paused' && item.kind !== 'goal') {
      parts.push(bot.name);
    }
    const room = this.roomOf(item.roomId);
    if (room !== undefined) {
      parts.push(room.name);
    }
    if (parts.length === 0) {
      return '团队';
    }
    return parts.join(' · ');
  }

  private open(item: PendingItem): void {
    const target = chatTargetOf(item);
    if (target === undefined) {
      return;
    }
    const name = this.rowName(item);
    if (this.param instanceof SheetParam) {
      (this.param as SheetParam).onOpenChat(target.kind, target.id, name);
      return;
    }
    const param = new ChatRouteParam();
    param.kind = target.kind;
    param.id = target.id;
    param.name = name;
    this.stack.pushPathByName('Chat', param);
  }

  /** 覆盖层的「完成」：收起整页（RN `NeedsSheet` 的 `goBack`）。 */
  private close(): void {
    if (this.param instanceof SheetParam) {
      (this.param as SheetParam).onClose();
    } else {
      this.stack.pop();
    }
  }

  @Builder
  groupHeader(view: PendingGroupView) {
    Row({ space: Space.sm }) {
      Text(view.title)
        .fontSize(FontSize.caption)
        .fontWeight(600)
        .fontColor(this.colors().ink2)
      Row() {
        Text(String(view.items.length))
          .fontSize(FontSize.caption)
          .fontColor(this.colors().sub)
      }
      .constraintSize({ minWidth: 20, minHeight: 20 })
      .padding({ left: 6, right: 6 })
      .borderRadius(9999)
      .backgroundColor(this.colors().hover)
      .justifyContent(FlexAlign.Center)
    }
    .width('100%')
    .padding({ left: Space.lg, right: Space.lg, top: Space.md, bottom: Space.xs })
  }

  @Builder
  row(item: PendingItem) {
    Row({ space: Space.md }) {
      // RN：有 Bot 用 `Avatar`，有群用 `RoomAvatar`，都没有留 44 的空位（`NeedsYou.tsx:59-61`）。
      Stack({ alignContent: Alignment.Center }) {
        if (this.botOf(item.botId) !== undefined) {
          AvatarView({
            palette: this.colors(),
            name: this.rowName(item),
            image: '',
            avatarSize: 44,
            shape: this.botShape(item.botId),
            color: this.botColor(item.botId),
            dark: this.app.isDark()
          })
        } else if (this.roomOf(item.roomId) !== undefined) {
          RoomAvatarView({
            members: this.roomMembers(item.roomId),
            image: '',
            avatarSize: 44,
            dark: this.app.isDark(),
            ring: this.colors().bg
          })
        }
      }
      .width(44)
      .height(44)
      .accessibilityLevel('no')

      Column({ space: 2 }) {
        Text(this.rowName(item))
          .fontSize(FontSize.body)
          .fontColor(this.colors().ink)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(item.summary)
          .fontSize(FontSize.caption)
          .fontColor(this.colors().ink2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .clip(true)

      Text('›')
        .fontSize(FontSize.body)
        .fontColor(this.colors().sub)
        .accessibilityLevel('no')
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
    .accessibilityText(this.rowName(item) + ' · ' + item.summary)
    .onClick(() => {
      this.open(item);
    })
  }

  private colors(): Palette {
    return this.app.colors();
  }

  build() {
    NavDestination() {
      Column() {
        // 覆盖层顶栏：居中「需要你」+ 右侧「完成」（RN `NeedsSheet` 的 `SheetHeader`）。
        SheetHeader({
          app: this.app,
          title: '需要你',
          rightLabel: '完成',
          strong: true,
          onRight: () => {
            this.close();
          }
        })

        if (this.groups.length === 0) {
          Column() {
            Text(this.store.team === undefined ? '还没拿到电脑端的状态' : '没有需要你处理的事')
              .fontSize(FontSize.body)
              .fontColor(this.colors().ink2)
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .padding(Space.xl)
        } else {
          Scroll() {
            Column() {
              ForEach(this.groups, (view: PendingGroupView) => {
                this.groupHeader(view)
                Column() {
                  ForEach(view.items, (item: PendingItem) => {
                    this.row(item)
                  }, (item: PendingItem) => item.key)
                }
                .width('100%')
                .backgroundColor(this.colors().card)
                .borderRadius(16)
                .margin({ left: Space.lg, right: Space.lg })
                .clip(true)
              }, (view: PendingGroupView) => 'g:' + view.group)
            }
            .width('100%')
            .padding({ bottom: Space.xl })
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
    .title('需要你')
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.stack = context.pathStack;
    })
  }
}

@Builder
export function NeedsBuilder(name: string, param: Object) {
  NeedsYouPage({ param: param })
}
