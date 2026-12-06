import { LengthMetrics } from '@kit.ArkUI';
import { AppState } from '../common/AppState';
import { TeamStore } from '../data/TeamStore';
import { Agent, Bot, Room, TeamState } from '../data/Models';
import { Space, Radius } from '../common/Theme';
import { AvatarView, storedShape, storedColor } from './Avatar';
import { RoomAvatarView, RoomMember, membersOfRoom } from './RoomAvatar';
import { lookColor, lookShape } from '../common/Characters';

/**
 * 抽屉里的会话列表 —— 1:1 对齐 RN `screens/TeamList.tsx`。
 *
 * 结构（`TeamList.tsx:91-133`）：
 * 1. **Main Bot 磁贴区**（`:104-116`）：`flexWrap` 居中排列，每块 104 宽，52 头像 + 名字(13/600) + role 标签；
 * 2. **Agent 行**（`:117`）：36 圆底 + 名字；
 * 3. **其余 Bot / 群 行**（`:56-65`）：按 `pinned` 优先、再按 `lastAt` 降序；行高 52，36 头像，
 *    名字(16) + 置顶图标 + 未读圆点(8)，第二行预览(14)。
 *
 * **与旧 `view/TeamList.ets` 的根本区别**：那份是 demo 的「多团队卡片 → 团队详情」两级结构，
 * 还带在线状态点、RTT 与流光链路卡；RN 侧 `TeamList` 是**单团队的扁平列表**，
 * 团队列表不展示在线状态、不分组、不套卡片，整块背景是抽屉的 sidebar 色。
 */
class SidebarEntry {
  kind: string = 'bot';
  id: string = '';
  name: string = '';
  preview: string = '';
  at: number = 0;
  pinned: boolean = false;
  bot: Bot | undefined = undefined;
  room: Room | undefined = undefined;
}

@ComponentV2
export struct SidebarList {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Param query: string = '';
  @Param current: string = '';
  @Event onOpen: (kind: string, id: string, name: string) => void = (kind: string, id: string, name: string) => undefined;

  private needle(): string {
    return this.query.trim().toLowerCase();
  }

  private matches(name: string): boolean {
    const needle = this.needle();
    if (needle.length === 0) {
      return true;
    }
    return name.toLowerCase().indexOf(needle) >= 0;
  }

  private mainIds(team: TeamState): Set<string> {
    const ids: Set<string> = new Set<string>();
    if (team.mainBotIds !== undefined) {
      for (let i = 0; i < team.mainBotIds.length; i += 1) {
        ids.add(team.mainBotIds[i]);
      }
    }
    if (team.mainBotId !== undefined && team.mainBotId !== null && team.mainBotId.length > 0) {
      ids.add(team.mainBotId);
    }
    for (let i = 0; i < team.bots.length; i += 1) {
      if (team.bots[i].main === true) {
        ids.add(team.bots[i].id);
      }
    }
    return ids;
  }

  /** Main Bot 磁贴（`TeamList.tsx:51`）。 */
  private mains(): Bot[] {
    const team = this.store.team;
    if (team === undefined) {
      return [];
    }
    const ids: Set<string> = this.mainIds(team);
    const list: Bot[] = [];
    for (let i = 0; i < team.bots.length; i += 1) {
      const bot = team.bots[i];
      if (bot.hidden === true || !ids.has(bot.id)) {
        continue;
      }
      if (this.matches(bot.name)) {
        list.push(bot);
      }
    }
    return list;
  }

  private agents(): Agent[] {
    const team = this.store.team;
    if (team === undefined || team.agents === undefined) {
      return [];
    }
    const list: Agent[] = [];
    for (let i = 0; i < team.agents.length; i += 1) {
      const agent = team.agents[i];
      const name = agent.name !== undefined && agent.name.length > 0 ? agent.name : 'DSH Agent';
      if (this.matches(name)) {
        list.push(agent);
      }
    }
    return list;
  }

  /** 其余会话行：Bot 与群合并排序（`TeamList.tsx:56-65`）。 */
  private entries(): SidebarEntry[] {
    const team = this.store.team;
    if (team === undefined) {
      return [];
    }
    const ids: Set<string> = this.mainIds(team);
    const out: SidebarEntry[] = [];
    for (let i = 0; i < team.bots.length; i += 1) {
      const bot = team.bots[i];
      if (bot.hidden === true || ids.has(bot.id) || !this.matches(bot.name)) {
        continue;
      }
      const entry = new SidebarEntry();
      entry.kind = 'bot';
      entry.id = bot.id;
      entry.name = bot.name;
      entry.preview = bot.preview !== undefined ? bot.preview : (bot.role !== undefined ? bot.role : '');
      entry.at = bot.lastAt !== undefined ? bot.lastAt : 0;
      entry.pinned = bot.pinned === true;
      entry.bot = bot;
      out.push(entry);
    }
    const rooms: Room[] = team.rooms !== undefined ? team.rooms : [];
    for (let i = 0; i < rooms.length; i += 1) {
      const room = rooms[i];
      const title: string = this.roomTitle(room);
      if (room.hidden === true || !this.matches(title)) {
        continue;
      }
      const entry = new SidebarEntry();
      entry.kind = 'room';
      entry.id = room.id;
      entry.name = title;
      entry.preview = room.preview !== undefined ? room.preview : '';
      entry.at = room.lastAt !== undefined ? room.lastAt : 0;
      entry.pinned = room.pinned === true;
      entry.room = room;
      out.push(entry);
    }
    out.sort((a: SidebarEntry, b: SidebarEntry): number => {
      if (a.pinned !== b.pinned) {
        return a.pinned ? -1 : 1;
      }
      return b.at - a.at;
    });
    return out;
  }

  private roomTitle(room: Room): string {
    if (room.named === true || (room.name !== 'You' && !room.name.startsWith('You, '))) {
      return room.name;
    }
    return '我' + room.name.substring(3);
  }

  private agentName(agent: Agent): string {
    return agent.name !== undefined && agent.name.length > 0 ? agent.name : 'DSH Agent';
  }

  private avatarImage(bot: Bot): string {
    if (bot.avatar !== undefined && bot.avatar.image !== undefined) {
      return bot.avatar.image;
    }
    return '';
  }

  /** 群成员的角色（`RoomAvatar` 的座位来源）。 */
  private roomMembers(room: Room): RoomMember[] {
    const team = this.store.team;
    if (team === undefined) {
      return [];
    }
    return membersOfRoom(room, team.bots);
  }

  private roomImage(room: Room): string {
    if (room.avatar !== undefined && room.avatar.image !== undefined) {
      return room.avatar.image;
    }
    return '';
  }

  /** 未读：Bot 最近一次发言不早于最近一条消息（`TeamList.tsx:122` 的简化口径）。 */
  private unreadOf(bot: Bot): boolean {
    if (bot.lastBotAt === undefined) {
      return false;
    }
    return bot.lastAt === undefined || bot.lastBotAt >= bot.lastAt;
  }

  private open(kind: string, id: string, name: string): void {
    this.onOpen(kind, id, name);
  }

  @Builder
  mainTile(bot: Bot) {
    Column() {
      AvatarView({
        palette: this.app.colors(), name: bot.name, image: this.avatarImage(bot), avatarSize: 52,
        shape: lookShape(bot.id, storedShape(bot.avatar)),
        color: lookColor(bot.id, storedColor(bot.color)),
        dark: this.app.isDark()
      })
      Text(bot.name)
        .fontSize(13)
        .fontColor(this.app.colors().ink)
        .fontWeight(FontWeight.Medium)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .textAlign(TextAlign.Center)
        .margin({ top: 6 })
      if (bot.role !== undefined && bot.role.length > 0) {
        Text(bot.role)
          .fontSize(11)
          .fontColor(this.app.colors().ink2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(6)
          .backgroundColor(this.app.colors().hover)
          .margin({ top: 3 })
      }
    }
    .width(104)
    .padding({ left: 6, right: 6, top: 10, bottom: 8 })
    .borderRadius(Radius.md)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(this.current === bot.id ? this.app.colors().hover : Color.Transparent)
    .accessibilityText(bot.name)
    .onClick(() => {
      this.open('bot', bot.id, bot.name);
    })
  }

  @Builder
  agentRow(agent: Agent) {
    Row({ space: Space.sm }) {
      Column() {
        Text('◈')
          .fontSize(16)
          .fontColor(this.app.colors().accent)
      }
      .width(36)
      .height(36)
      .borderRadius(18)
      .backgroundColor(this.app.colors().hover)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      Text(this.agentName(agent))
        .fontSize(16)
        .fontColor(this.app.colors().ink)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .constraintSize({ minHeight: 52 })
    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
    .borderRadius(Radius.md)
    .backgroundColor(this.current === agent.id ? this.app.colors().hover : Color.Transparent)
    .accessibilityText(this.agentName(agent))
    .onClick(() => {
      this.open('agent', agent.id, this.agentName(agent));
    })
  }

  @Builder
  entryRow(entry: SidebarEntry) {
    Row({ space: Space.sm }) {
      if (entry.kind === 'room') {
        RoomAvatarView({
          members: entry.room !== undefined ? this.roomMembers(entry.room) : [],
          image: entry.room !== undefined ? this.roomImage(entry.room) : '',
          avatarSize: 36,
          dark: this.app.isDark(),
          ring: this.app.colors().home
        })
      } else {
        AvatarView({
          palette: this.app.colors(), name: entry.name,
          image: entry.bot !== undefined ? this.avatarImage(entry.bot) : '', avatarSize: 36,
          shape: entry.bot !== undefined ? lookShape(entry.bot.id, storedShape(entry.bot.avatar)) : '',
          color: entry.bot !== undefined ? lookColor(entry.bot.id, storedColor(entry.bot.color)) : '',
          dark: this.app.isDark()
        })
      }
      Column({ space: 1 }) {
        Row({ space: 6 }) {
          Text(entry.name)
            .fontSize(16)
            .fontColor(this.app.colors().ink)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
          if (entry.pinned) {
            Text('📌')
              .fontSize(11)
              .fontColor(this.app.colors().ink2)
          }
          Blank()
          if (entry.kind === 'bot' && entry.bot !== undefined && this.unreadOf(entry.bot)) {
            Column()
              .width(8)
              .height(8)
              .borderRadius(4)
              .backgroundColor(this.app.colors().accent)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (entry.preview.length > 0) {
          Text(entry.preview)
            .fontSize(14)
            .fontColor(this.app.colors().ink2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .constraintSize({ minHeight: 52 })
    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
    .borderRadius(Radius.md)
    .backgroundColor(this.current === entry.id ? this.app.colors().hover : Color.Transparent)
    .accessibilityText(entry.name)
    .onClick(() => {
      this.open(entry.kind, entry.id, entry.name);
    })
  }

  build() {
    Scroll() {
      Column() {
        if (this.mains().length > 0) {
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
            ForEach(this.mains(), (bot: Bot) => {
              this.mainTile(bot)
            }, (bot: Bot) => 'main:' + bot.id)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 4, bottom: 10 })
        }
        ForEach(this.agents(), (agent: Agent) => {
          this.agentRow(agent)
        }, (agent: Agent) => 'agent:' + agent.id)
        ForEach(this.entries(), (entry: SidebarEntry) => {
          this.entryRow(entry)
        }, (entry: SidebarEntry) => entry.kind + ':' + entry.id)
      }
      .width('100%')
      .padding({ left: 8, right: 8 })
    }
    .width('100%')
    .layoutWeight(1)
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
  }
}
