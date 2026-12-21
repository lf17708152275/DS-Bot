import { LengthMetrics } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppState } from '../common/AppState';
import { TeamStore } from '../data/TeamStore';
import { Agent, Bot, Room, TeamState } from '../data/Models';
import { orderConversations, reorderIdList, OrderEntry, OrderItem } from '../data/SidebarOrder';
import { hasUnreadBotReply, roomHasPending } from '../data/Pending';
import { botMarkState } from '../data/WorkMarks';
import { isUnread } from '../data/Seen';
import { Space, Radius } from '../common/Theme';
import { byTier } from '../common/DeviceTier';
import { AvatarView, storedShape, storedColor } from './Avatar';
import { RoomAvatarView, RoomMember, membersOfRoom } from './RoomAvatar';
import { lookColor, lookShape } from '../common/Characters';
import { IconPin } from './Icons';

/**
 * 抽屉里的会话列表 —— 1:1 对齐 RN `screens/TeamList.tsx`（v0.4.12）。
 *
 * 结构（`TeamList.tsx:91-133`）：
 * 1. **Main Bot 磁贴区**（`:104-116`）：`flexWrap` 居中排列，每块 104 宽，52 头像 + 名字(13/600) + role 标签；
 * 2. **Agent 行**（`:117`）：36 圆底 + 名字；
 * 3. **其余 Bot / 群 行**（`entries` useMemo，`:56-65`）：`orderConversations` 排序 ——
 *    置顶在前；置顶之间按分区桶（未分组 < 各分区按 `sections` 顺序）→ `pinOrder`
 *    升序；其余按 `lastAt`（回退 `createdAt`）降序。行高 52，36 头像，
 *    名字(16) + 置顶图标 + 未读圆点(8)，第二行预览(14)。
 *
 * ## US6 拖拽重排（feat/sidebar-drag-reorder #2910 的移动端落地）
 *
 * RN 移动端 `TeamList.tsx` 只按 `orderConversations` 展示（拖拽是桌面端
 * `client/sidebar.js:885-949` 的能力）；本组件把它带到移动抽屉（spec US6），
 * 语义对齐桌面、实现走平台原生 `List` + `ForEach(...).onMove` 拖拽排序（API 12+）：
 *
 * - **手势**：系统长按浮起 + 快照浮牌跟手 + 让位回流 + 边缘自动滚动 + 落位动画，
 *   全部由框架提供；只有**置顶组**的 ForEach 挂 `onMove`，未置顶组 / Agent / 磁贴
 *   无 `onMove` → 不可拖、不可作落点（桌面只有 `pinned` 行才有 `draggable` 同款约束）；
 * - **落手映射**（`onMove(from, to)`，位置有变才触发）：splice 语义展开即桌面
 *   `onDropRow` —— `target = 拖前置顶组[to]`，`position = to > from ? 'after'
 *   : 'before'`（桌面 `dropHalf` 半行落点的序号化等价物）；
 * - **intent-based 移动**：只发 `pin-order` `{ moveId, targetId, position,
 *   sectionId, baseOrder }`（`MgmtApi.pinOrder`），**不写序号**——host 在
 *   `withSidebarLock` 里按 live 状态重算 `pinOrder` 并事务性落盘（stage/commit，
 *   失败回滚），回包 state 经 `callWrite` → `TeamStore.applyState` 落地；
 *   `reorderIdList` 预校验无效不发（桌面 `if (!next) return` 同款）；
 * - **本地预览与收敛**：`onMove` 动画契约要求同步数据源 → 置顶组维护
 *   `@Local pinnedRows`（`@Monitor` 盯 `store.revision`/`query` 重建），落手时
 *   本地 splice 只作落位预览；host 回包（revision 变化）后重建为权威序自然收敛，
 *   发送失败也仅 hilog、下一轮回包同样自愈回真实序（桌面「无乐观更新」的
 *   onMove 最小等价物）；
 * - **跨分区**：拖到别分区行上自动归入目标行所在分区（`sectionId = targetSec`，
 *   桌面同款）；**重启保留**：顺序持久化在电脑端（roster 事务保存），手机端无本地顺序。
 *
 * 与桌面的形状差异（移动端天然限制，D-070）：抽屉是平铺列表（RN 移动端不渲染
 * 分区头，分区只影响置顶排序桶），因此**分区拖拽（`section-order`）无 UI 载体**，
 * API 侧保留声明不接 UI。
 */
class EntryItem implements OrderItem {
  pinned: boolean = false;
  pinOrder?: number;
  sectionId?: string;
  createdAt?: number;
  lastAt?: number;
}

class SidebarEntry implements OrderEntry {
  kind: string = 'bot';
  id: string = '';
  name: string = '';
  preview: string = '';
  bot: Bot | undefined = undefined;
  room: Room | undefined = undefined;
  item: EntryItem = new EntryItem();
}

@ComponentV2
export struct SidebarList {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Param query: string = '';
  @Param current: string = '';
  @Event onOpen: (kind: string, id: string, name: string) => void = (kind: string, id: string, name: string) => undefined;

  // ------------------------------------------------------------ US6：置顶组（可拖拽切片）
  /** 置顶组渲染源：`onMove` 契约要求可变（落手 splice 出落位动画），host 回包后重建收敛。 */
  @Local pinnedRows: SidebarEntry[] = [];

  aboutToAppear(): void {
    this.pinnedRows = this.pinnedEntries();
  }

  /** host state 版本号（`applyState` 每次落地自增）—— 置顶组重建的最小触发源。 */
  @Computed
  get liveRevision(): number {
    return this.store.revision;
  }

  @Monitor('liveRevision')
  onLiveState(): void {
    this.pinnedRows = this.pinnedEntries();
  }

  @Monitor('query')
  onQueryChange(): void {
    this.pinnedRows = this.pinnedEntries();
  }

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

  // ------------------------------------------------------------ US6：分区 / 排序

  /** `team.sections` 的 id 序（RN `orderConversations` 的 `options.sections`）；无分区 → undefined。 */
  private sectionIds(): string[] | undefined {
    const team = this.store.team;
    if (team === undefined || team.sections === undefined) {
      return undefined;
    }
    const ids: string[] = [];
    for (let i = 0; i < team.sections.length; i += 1) {
      ids.push(team.sections[i].id);
    }
    return ids;
  }

  /** 桌面 `ownerSectionOf`：`sectionId` 指向现存分区才认，否则未分组（null）。 */
  private ownerSection(sectionId: string | undefined): string | null {
    if (typeof sectionId !== 'string' || sectionId.length === 0) {
      return null;
    }
    const ids = this.sectionIds();
    if (ids === undefined) {
      return null;
    }
    return ids.includes(sectionId) ? sectionId : null;
  }

  /** 桌面 `pinnedIdsIn`（移动端口径）：当前可见的、分区归属为 `secId` 的置顶 id 序（live，不含本地预览）。 */
  private pinnedIdsIn(secId: string | null): string[] {
    const ids: string[] = [];
    const list = this.entries();
    for (let i = 0; i < list.length; i += 1) {
      const entry = list[i];
      if (entry.item.pinned && this.ownerSection(entry.item.sectionId) === secId) {
        ids.push(entry.id);
      }
    }
    return ids;
  }

  // ------------------------------------------------------------ 列表切片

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

  /** 其余会话行：Bot 与群合并，`orderConversations` 排序（`TeamList.tsx:56-65` 的 v0.4.12 形态）。 */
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
      entry.bot = bot;
      entry.item.pinned = bot.pinned;
      entry.item.pinOrder = bot.pinOrder;
      entry.item.sectionId = bot.sectionId;
      entry.item.createdAt = bot.createdAt;
      entry.item.lastAt = bot.lastAt;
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
      entry.room = room;
      entry.item.pinned = room.pinned;
      entry.item.pinOrder = room.pinOrder;
      entry.item.sectionId = room.sectionId;
      entry.item.createdAt = room.createdAt;
      entry.item.lastAt = room.lastAt;
      out.push(entry);
    }
    const ordered = orderConversations(out, this.sectionIds());
    return ordered as SidebarEntry[];
  }

  /** 置顶组：`orderConversations` 置顶块（comparator 首键保证置顶恒排前，输出天然分区）。 */
  private pinnedEntries(): SidebarEntry[] {
    const list = this.entries();
    const out: SidebarEntry[] = [];
    for (let i = 0; i < list.length; i += 1) {
      if (!list[i].item.pinned) {
        break;
      }
      out.push(list[i]);
    }
    return out;
  }

  /** 未置顶组：置顶块之后的尾部（无 `onMove` → 不可拖）。 */
  private unpinnedEntries(): SidebarEntry[] {
    const list = this.entries();
    const out: SidebarEntry[] = [];
    let i = 0;
    while (i < list.length && list[i].item.pinned) {
      i += 1;
    }
    for (; i < list.length; i += 1) {
      out.push(list[i]);
    }
    return out;
  }

  // ------------------------------------------------------------ US6：落手 → pin-order intent

  /**
   * `ForEach.onMove(from, to)`：落手且位置有变才触发（from/to 为拖前数组索引）。
   * 映射桌面 `onDropRow`：`target = 拖前置顶组[to]`，`position = to > from
   * ? 'after' : 'before'`（splice 语义展开即桌面 `dropHalf` 落点）。
   */
  private onPinnedMove(from: number, to: number): void {
    const rows = this.pinnedRows;
    if (from === to || from < 0 || to < 0 || from >= rows.length || to >= rows.length) {
      return;
    }
    const dragged = rows[from];
    const target = rows[to];
    const position = to > from ? 'after' : 'before';
    const targetSec = this.ownerSection(target.item.sectionId);
    // baseOrder / 预校验都取 live 序（host 眼中的当前序），不掺本地预览。
    const ids = this.pinnedIdsIn(targetSec);
    if (reorderIdList(ids, dragged.id, target.id, position) === undefined) {
      return;
    }
    // 落位动画契约：同步数据源（本地预览）；host 回包后 @Monitor 重建收敛为权威序。
    this.pinnedRows.splice(from, 1);
    this.pinnedRows.splice(to, 0, dragged);
    this.sendPinOrder(dragged.id, target.id, position, targetSec, ids);
  }

  /** 发 `pin-order` intent；失败不弹层（下一轮回包按 live 序重建，自愈），仅日志（桌面 `reportError` 的移动端口径）。 */
  private async sendPinOrder(moveId: string, targetId: string, position: string,
    sectionId: string | null, baseOrder: string[]): Promise<void> {
    try {
      await this.store.mgmt.pinOrder(moveId, targetId, position, sectionId, baseOrder);
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(0x4453, 'DSBot', 'pin-order fail %{public}s', `${err.code}`);
    }
  }

  // ------------------------------------------------------------ 展示辅助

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

  /** 未读：`team/seen.ts` 的已读时间戳（`TeamList.tsx:122` 的 `isUnread`）。 */
  private unreadOf(bot: Bot): boolean {
    return isUnread(this.store.hostDeviceId(), bot.id, bot.lastAt, this.current === bot.id);
  }

  /** 头像标记态（RN `TeamList.tsx:143`：`botMarkState(team, bot, { replied })`）。 */
  private markStateOf(bot: Bot): string {
    const replied = hasUnreadBotReply(bot,
      isUnread(this.store.hostDeviceId(), bot.id, bot.lastBotAt, this.current === bot.id));
    return botMarkState(this.store.team, bot, replied);
  }

  /** 群行等待点（RN `TeamList.tsx:126` 的 `roomHasPending`）。 */
  private roomWaiting(room: Room): boolean {
    return roomHasPending(this.store.team, room);
  }

  /** 这个 Bot 是否 Main（RN `mains.has(bot.id)`）。 */
  private isMain(botId: string): boolean {
    const team = this.store.team;
    if (team === undefined) {
      return false;
    }
    return this.mainIds(team).has(botId);
  }

  /** 群行「成员在干活」绿点（RN `working={(workRooms[room.id] ?? []).length > 0}`）。 */
  private roomWorking(room: Room): boolean {
    const team = this.store.team;
    if (team === undefined || team.work === undefined) {
      return false;
    }
    const list = team.work.rooms.get(room.id);
    return list !== undefined && list.length > 0;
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
        dark: this.app.isDark(),
        state: this.markStateOf(bot), main: true, ring: this.app.colors().home, live: true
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

  /**
   * 群头像 + 等待点/工作点（RN `TeamList.tsx:177-182`）：
   * 18×18 圆、右下 -2、3px 卡片色描边；等待 = 12px accent 底 + 白「?」，
   * 否则成员在干活 = 8px 绿点。
   */
  @Builder
  roomAvatarCell(entry: SidebarEntry) {
    Stack({ alignContent: Alignment.TopStart }) {
      RoomAvatarView({
        members: entry.room !== undefined ? this.roomMembers(entry.room) : [],
        image: entry.room !== undefined ? this.roomImage(entry.room) : '',
        avatarSize: 36,
        dark: this.app.isDark(),
        ring: this.app.colors().home
      })
      if (entry.room !== undefined && this.roomWaiting(entry.room)) {
        Stack({ alignContent: Alignment.Center }) {
          Column() {
            Text('?')
              .fontSize(9)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .lineHeight(11)
              .textAlign(TextAlign.Center)
          }
          .width(12)
          .height(12)
          .borderRadius(6)
          .backgroundColor(this.app.colors().accent)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }
        .width(18)
        .height(18)
        .borderRadius(9)
        .border({ width: 3, color: this.app.colors().card })
        .position({ x: 20, y: 20 })
      } else if (entry.room !== undefined && this.roomWorking(entry.room)) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width(8)
            .height(8)
            .borderRadius(4)
            .backgroundColor('#00c972')
        }
        .width(18)
        .height(18)
        .borderRadius(9)
        .border({ width: 3, color: this.app.colors().card })
        .position({ x: 20, y: 20 })
      }
    }
    .width(36)
    .height(36)
  }

  @Builder
  entryRow(entry: SidebarEntry) {
    Row({ space: Space.sm }) {
      if (entry.kind === 'room') {
        this.roomAvatarCell(entry)
      } else {
        AvatarView({
          palette: this.app.colors(), name: entry.name,
          image: entry.bot !== undefined ? this.avatarImage(entry.bot) : '', avatarSize: 36,
          shape: entry.bot !== undefined ? lookShape(entry.bot.id, storedShape(entry.bot.avatar)) : '',
          color: entry.bot !== undefined ? lookColor(entry.bot.id, storedColor(entry.bot.color)) : '',
          dark: this.app.isDark(),
          state: entry.bot !== undefined ? this.markStateOf(entry.bot) : '',
          main: entry.kind === 'bot' && this.isMain(entry.id),
          ring: this.app.colors().home, live: true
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
          if (entry.item.pinned) {
            IconPin({ markSize: 12, color: this.app.colors().sub })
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
    List() {
      if (this.mains().length > 0) {
        ListItem() {
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
            ForEach(this.mains(), (bot: Bot) => {
              this.mainTile(bot)
            }, (bot: Bot) => 'main:' + bot.id)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 4, bottom: 10 })
        }
      }
      ForEach(this.agents(), (agent: Agent) => {
        ListItem() {
          this.agentRow(agent)
        }
      }, (agent: Agent) => 'agent:' + agent.id)
      // US6：置顶组（唯一挂 onMove 的切片）—— 长按浮起拖拽重排。
      ForEach(this.pinnedRows, (entry: SidebarEntry) => {
        ListItem() {
          this.entryRow(entry)
        }
      }, (entry: SidebarEntry) => entry.kind + ':' + entry.id)
        .onMove((from: number, to: number) => {
          this.onPinnedMove(from, to);
        })
      // 未置顶组：活动序，不参与拖拽。
      ForEach(this.unpinnedEntries(), (entry: SidebarEntry) => {
        ListItem() {
          this.entryRow(entry)
        }
      }, (entry: SidebarEntry) => entry.kind + ':' + entry.id)
    }
    .width('100%')
    // 抽屉列表的屏外预渲染行数按设备档位取（简单行：low 1 / medium 2 / high 3）。
    .cachedCount(byTier(1, 2, 3))
    .layoutWeight(1)
    .padding({ left: 8, right: 8 })
    .scrollBar(BarState.Off)
  }
}
