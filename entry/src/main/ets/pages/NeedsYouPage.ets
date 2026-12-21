// 「需要你」页（T053 / US10）——`mobile/src/screens/NeedsYou.tsx` v0.4.12 的全量对齐。
//
// 结构 1:1：
//   - 顶栏：分段控件「等你处理 / 新回复」（各带计数）；
//   - 筛选药丸行（来源 > 1 时出现）：全部 + 每个 Bot/群（16 头像 + 名字）；
//   - 「等你处理」：按 decide / fix / suggest 分组的卡片流。每卡 = 头行（20 头像、名字、
//     中点、分组色标签、中点、相对时间；右侧「在聊天中查看」或「已处理」）+ 卡体；
//   - 卡体按 kind 分派到 `view/PendingCards.ets` 的同一批 body（审批/电脑使用/提问/
//     视图/密钥/连接器/邮件/交接/学习），room-paused / blocked 用 CompactAction；
//   - 离开宽限：被处理掉的条目先以 0.52 透明度留在原地 900ms（`useLeaving`），
//     期间右侧显示「已处理」；随后移除；
//   - 相对时间：有 60s 内的条目就 1s 刷一次，否则 15s（`useClock`）；
//   - 空态：圆底图标 + 文案（`EmptyState`）。
//
// 平台映射（D-075）：
//   - RN `SectionList` → Scroll + Column 分组（Inbox 条目量小，不追求虚拟化；视觉同构）；
//   - RN `useSafeAreaInsets` → `AppState.safeBottom`；`KeyboardAvoidingView` 不需要（弹层
//     由系统键盘避让处理）；
//   - RN `Haptics.selectionAsync` 不移植（鸿蒙无等价轻反馈 API 的统一封装）；
//   - `onOpenConnector` → 在覆盖层内 push `SetConnectors`（RN 是 `navigate('Settings',
//     {screen:'Connectors', params:{focusId}})`；鸿蒙 ConnectorsPage 无 focusId 参数）；
//   - 草稿/擦除：沿用 `drafts Map` + `SensitiveWipeRegistry`（RN Draft/SensitiveWipe
//     Provider），四路擦除：卸载 / 掉线 / feed hello / 退后台；
//   - 已读：`data/Seen.ets`（RN `team/seen.ts`），本页订阅其版本号驱动「新回复」重算；
//     ChatPage 打开会话时推进已读（`markSeen`）。
//
// 任务书里「groupDot/TagColor」即 `groupDotColor`/`groupTagColor`（见下）。

import { AppState } from '../common/AppState';
import { TeamStore } from '../data/TeamStore';
import {
  Bot,
  ChatRouteParam,
  ComputerAsk,
  Room,
  TeamState
} from '../data/Models';
import {
  ChatViewEntry,
  PendingItem,
  UnreadReply,
  chatTargetOf,
  cleanInboxPreview,
  filterInboxItems,
  formatInboxElapsed,
  inboxHasOwnAction,
  inboxRoomTitle,
  inboxSections,
  inboxSourcesOf,
  inboxTagText,
  inboxUnreadRepliesOf,
  isComputerHandoff,
  isInboxOnlySecret,
  pendingItemsOf,
  secretRequestOf
} from '../data/Pending';
import { keepDrafts } from '../data/DraftState';
import { isUnread, seenVersion, subscribeSeen } from '../data/Seen';
import { SensitiveWipeRegistry } from '../data/SensitiveWipe';
import { Palette } from '../common/Theme';
import { SheetParam } from '../common/SheetParam';
import { SheetHeader } from '../view/SheetHeader';
import { lookColor, lookShape } from '../common/Characters';
import { AvatarView, storedColor, storedShape } from '../view/Avatar';
import { RoomAvatarView, RoomMember, membersOfRoom } from '../view/RoomAvatar';
import {
  ApprovalBody,
  ComputerAskBody,
  ConnectorBody,
  HandoffBody,
  LearningBody,
  MailBody,
  QuestionBody,
  SecretBody,
  learningTitle,
  secretTitle
} from '../view/PendingCards';
import { ShownViewCard } from '../view/ShownView';
import { TailBrowserHandoff } from '../data/TailModel';
import { accentInkOf } from '../common/ThemePalette';
import { IconInbox } from '../view/Icons';

/** 已处理条目在原位停留的宽限（RN `GONE_MS`）。 */
const GONE_MS: number = 900;
/** 相对时间刷新节奏（RN `useClock`）：有 1 分钟内条目 → 1s，否则 15s。 */
const CLOCK_FAST_MS: number = 1000;
const CLOCK_SLOW_MS: number = 15000;

const TAB_WAIT: string = 'wait';
const TAB_REPLIES: string = 'replies';
const WHO_ALL: string = 'all';

/** 一个分组的视图模型（RN `Section`）。 */
class NeedsGroup {
  group: string = '';
  title: string = '';
  left: number = 0;
  items: PendingItem[] = [];
}

/** 分组点颜色（RN `groupDotColor`）：decide = star，fix = danger，其余 accent。 */
function groupDotColor(group: string, palette: Palette): string {
  if (group === 'decide') {
    return palette.xiang;
  }
  if (group === 'fix') {
    return palette.danger;
  }
  return palette.accent;
}

/** 标签颜色（RN `groupTagColor`）：decide 用固定的橙（暗色更亮），fix = danger，其余 accent。 */
function groupTagColor(group: string, palette: Palette, dark: boolean): string {
  if (group === 'decide') {
    return dark ? '#ffb74d' : '#b26200';
  }
  if (group === 'fix') {
    return palette.danger;
  }
  return palette.accent;
}

/** 紧凑操作行（RN `CompactAction`）：文案 + 右端胶囊按钮 + 错误行，带 busy 门控。 */
@ComponentV2
struct CompactAction {
  @Param text: string = '';
  @Param label: string = '';
  @Param palette: Palette = new Palette();
  @Param run: () => Promise<void> = (): Promise<void> => Promise.resolve();
  @Local busy: boolean = false;
  @Local error: string = '';

  private async fire(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.error = '';
    try {
      await this.run();
    } catch (failure) {
      this.error = failure instanceof Error ? failure.message : String(failure);
    } finally {
      this.busy = false;
    }
  }

  build() {
    Column({ space: 6 }) {
      Row() {
        Text(this.text)
          .fontSize(14)
          .lineHeight(20)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.ink)
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(this.label)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(accentInkOf(this.palette.accent))
          .textAlign(TextAlign.Center)
          .constraintSize({ minHeight: 34 })
          .padding({ left: 14, right: 14 })
          .borderRadius(999)
          .backgroundColor(this.palette.accent)
          .opacity(this.busy ? 0.35 : 1)
          .onClick(() => {
            this.fire().then((): void => undefined).catch((): void => undefined);
          })
      }
      .width('100%')

      if (this.error.length > 0) {
        Text(this.error)
          .fontSize(13)
          .fontColor(this.palette.danger)
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

/** 一条待办的卡体（RN `ItemBody`）：按 kind 分派到共享的 PendingCards body。 */
@ComponentV2
struct NeedsYouBody {
  @Param store: TeamStore = TeamStore.instance;
  @Param row: PendingItem = new PendingItem();
  @Param team: TeamState | undefined = undefined;
  @Param bot: Bot | undefined = undefined;
  @Param palette: Palette = new Palette();
  @Param drafts: Map<string, Object> = new Map<string, Object>();
  @Param wipe: SensitiveWipeRegistry = new SensitiveWipeRegistry();
  @Event onOpen: () => void = () => undefined;
  @Event onOpenConnector: (connectorId: string) => void = (connectorId: string) => undefined;
  @Event onSettled: () => void = () => undefined;

  private hasTarget(): boolean {
    return chatTargetOf(this.row) !== undefined;
  }

  @Builder
  fallback() {
    if (this.hasTarget()) {
      CompactAction({
        text: this.row.summary,
        label: '在聊天中查看',
        palette: this.palette,
        run: (): Promise<void> => {
          this.onOpen();
          return Promise.resolve();
        }
      })
    } else {
      Text(this.row.summary)
        .fontSize(14)
        .lineHeight(20)
        .fontColor(this.palette.ink2)
        .width('100%')
    }
  }

  @Builder
  bodyStack() {
    Column({ space: 4 }) {
      if (this.row.kind === 'approval' && this.approval() !== undefined) {
        Text(this.approvalTitle())
          .fontSize(15)
          .lineHeight(21)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.ink)
          .width('100%')
        if (this.approvalTaskTitle().length > 0) {
          Text(this.approvalTaskTitle())
            .fontSize(13)
            .fontColor(this.palette.ink2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        ApprovalBody({ store: this.store, approval: this.approval()!, palette: this.palette })
      } else if (this.row.kind === 'computer' && this.ask() !== undefined) {
        Text(this.computerTitle())
          .fontSize(15)
          .lineHeight(21)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.ink)
          .width('100%')
        ComputerAskBody({ store: this.store, askId: this.row.ref, palette: this.palette })
      } else if (this.row.kind === 'question' && this.question() !== undefined) {
        Text(this.question()!.question)
          .fontSize(15)
          .lineHeight(21)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.ink)
          .width('100%')
        QuestionBody({
          store: this.store,
          question: this.question()!,
          sessionId: this.row.sessionId,
          palette: this.palette,
          drafts: this.drafts
        })
      } else if (this.row.kind === 'view' && this.viewEntry() !== undefined) {
        if (this.viewTitle().length > 0) {
          Text(this.viewTitle())
            .fontSize(15)
            .lineHeight(21)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.ink)
            .width('100%')
        }
        ShownViewCard({
          store: this.store,
          sessionId: this.row.sessionId,
          viewId: this.viewEntry()!.view.id,
          title: '',
          root: this.viewEntry()!.view.view,
          palette: this.palette,
          bare: true,
          drafts: this.drafts,
          onSettled: () => {
            this.onSettled();
          }
        })
      } else if (this.row.kind === 'secret' && this.secret() !== undefined) {
        Text(secretTitle(this.secret()!, this.botName()))
          .fontSize(15)
          .lineHeight(21)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.ink)
          .width('100%')
        SecretBody({
          store: this.store,
          secret: this.secret()!,
          botName: this.botName(),
          palette: this.palette,
          wipe: this.wipe
        })
      } else if (this.row.kind === 'connector' && this.connectorRequest() !== undefined) {
        Text(this.botName() + ' 需要 ' + this.connectorName())
          .fontSize(15)
          .lineHeight(21)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.ink)
          .width('100%')
        ConnectorBody({
          store: this.store,
          request: this.connectorRequest()!,
          connectable: true,
          palette: this.palette,
          onConnect: (connectorId: string) => {
            this.onOpenConnector(connectorId);
          }
        })
      } else if (this.row.kind === 'mail' && this.mailRequest() !== undefined) {
        Text(this.mailSubject().length > 0 ? this.mailSubject() : '发送邮件')
          .fontSize(15)
          .lineHeight(21)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.ink)
          .width('100%')
        MailBody({ store: this.store, request: this.mailRequest()!, palette: this.palette })
      } else if (this.row.kind === 'handoff' && this.row.surface === 'computer') {
        Text('电脑交接')
          .fontSize(15)
          .lineHeight(21)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.ink)
          .width('100%')
        if (this.handoffDetail().length > 0) {
          Text(this.handoffDetail())
            .fontSize(13)
            .lineHeight(18)
            .fontColor(this.palette.ink2)
            .width('100%')
        }
        Text('在电脑上回答。')
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.sub)
          .margin({ top: 2 })
          .width('100%')
      } else if (this.row.kind === 'handoff' && this.browserHandoff() !== undefined) {
        Text('浏览器交接')
          .fontSize(15)
          .lineHeight(21)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.ink)
          .width('100%')
        HandoffBody({
          store: this.store,
          handoff: this.browserHandoff()!,
          botId: this.row.botId,
          viewable: false,
          palette: this.palette
        })
      } else if (this.row.kind === 'learning' && this.learning() !== undefined) {
        Text(learningTitle(this.learning()!))
          .fontSize(15)
          .lineHeight(21)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.ink)
          .width('100%')
        LearningBody({ store: this.store, proposal: this.learning()!, palette: this.palette })
      } else {
        this.fallback()
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  // ------------------------------------------------ 查找

  private botName(): string {
    const bot = this.bot;
    return bot !== undefined ? bot.name : 'Bot';
  }

  private approval(): import('../data/Models').Approval | undefined {
    const team = this.team;
    if (team === undefined || team.work === undefined || team.work.approvals === undefined) {
      return undefined;
    }
    const list = team.work.approvals;
    for (let i = 0; i < list.length; i += 1) {
      if (list[i].id === this.row.ref) {
        return list[i];
      }
    }
    return undefined;
  }

  private approvalTitle(): string {
    const approval = this.approval();
    if (approval === undefined) {
      return '审批';
    }
    return approval.tool.length > 0 ? approval.tool : '审批';
  }

  private approvalTaskTitle(): string {
    const approval = this.approval();
    return approval === undefined ? '' : approval.taskTitle;
  }

  private ask(): ComputerAsk | undefined {
    const team = this.team;
    if (team === undefined || team.computerLive === undefined || this.row.ref.length === 0) {
      return undefined;
    }
    return team.computerLive.asks.get(this.row.ref);
  }

  private computerTitle(): string {
    const ask = this.ask();
    const app = ask === undefined ? '' : ask.appName;
    return '允许 ' + this.botName() + ' 使用 ' + app + ' 吗？';
  }

  private question(): import('../data/Models').Question | undefined {
    const team = this.team;
    if (team === undefined || this.row.sessionId.length === 0 || team.questions === undefined) {
      return undefined;
    }
    return team.questions.get(this.row.sessionId);
  }

  private viewEntry(): ChatViewEntry | undefined {
    const team = this.team;
    if (team === undefined || this.row.sessionId.length === 0 || team.views === undefined) {
      return undefined;
    }
    const view = team.views.get(this.row.sessionId);
    if (view === undefined) {
      return undefined;
    }
    const entry = new ChatViewEntry();
    entry.sessionId = this.row.sessionId;
    entry.view = view;
    return entry;
  }

  private viewTitle(): string {
    const entry = this.viewEntry();
    if (entry === undefined) {
      return '';
    }
    const title = entry.view.title;
    return title === undefined ? '' : title;
  }

  private secret(): import('../data/Models').SecretRequest | undefined {
    return secretRequestOf(this.team, this.row.botId, this.row.ref);
  }

  private connectorRequest(): import('../data/Models').ConnectorRequest | undefined {
    const team = this.team;
    if (team === undefined || this.row.botId.length === 0 || team.connectorRequests === undefined) {
      return undefined;
    }
    const list = team.connectorRequests.get(this.row.botId);
    if (list === undefined) {
      return undefined;
    }
    for (let i = 0; i < list.length; i += 1) {
      if (list[i].id === this.row.ref) {
        return list[i];
      }
    }
    return undefined;
  }

  private connectorName(): string {
    const request = this.connectorRequest();
    if (request === undefined) {
      return '';
    }
    return request.name.length > 0 ? request.name : request.connectorId;
  }

  private mailRequest(): import('../data/Models').MailRequest | undefined {
    const team = this.team;
    if (team === undefined || this.row.botId.length === 0 || team.mailRequests === undefined) {
      return undefined;
    }
    const list = team.mailRequests.get(this.row.botId);
    if (list === undefined) {
      return undefined;
    }
    for (let i = 0; i < list.length; i += 1) {
      if (list[i].id === this.row.ref) {
        return list[i];
      }
    }
    return undefined;
  }

  private mailSubject(): string {
    const request = this.mailRequest();
    return request === undefined ? '' : request.subject;
  }

  private handoffDetail(): string {
    const team = this.team;
    if (team === undefined || team.computerLive === undefined) {
      return this.row.summary;
    }
    const hold = team.computerLive.holds.get(this.row.botId);
    if (hold === undefined || !isComputerHandoff(hold)) {
      return this.row.summary;
    }
    if (hold.note.length > 0) {
      return hold.note;
    }
    if (hold.reason.length > 0) {
      return hold.reason;
    }
    return this.row.summary;
  }

  private browserHandoff(): TailBrowserHandoff | undefined {
    const team = this.team;
    if (team === undefined || team.browserHolds === undefined) {
      return undefined;
    }
    const hold = team.browserHolds.get(this.row.botId);
    if (hold === undefined || hold.callId.length === 0) {
      return undefined;
    }
    const handoff = new TailBrowserHandoff();
    handoff.callId = hold.callId;
    handoff.reason = hold.reason;
    handoff.note = hold.note;
    return handoff;
  }

  private learning(): import('../data/Models').LearningProposal | undefined {
    const team = this.team;
    if (team === undefined || this.row.botId.length === 0 || team.learning === undefined) {
      return undefined;
    }
    const list = team.learning.get(this.row.botId);
    if (list === undefined) {
      return undefined;
    }
    for (let i = 0; i < list.length; i += 1) {
      if (list[i].id === this.row.ref) {
        return list[i];
      }
    }
    return undefined;
  }

  build() {
    if (this.team === undefined) {
      this.fallback()
    } else if (this.row.kind === 'room-paused' && this.row.roomId.length > 0) {
      CompactAction({
        text: this.row.summary,
        label: '继续',
        palette: this.palette,
        run: (): Promise<void> => this.store.updates.resumeRoomPause(this.row.roomId)
      })
    } else if (this.row.kind === 'blocked' && this.row.botId.length > 0) {
      CompactAction({
        text: this.row.summary,
        label: '重试',
        palette: this.palette,
        run: (): Promise<void> => this.store.updates.resume(this.row.botId, this.row.sessionId, this.row.roomId)
      })
    } else {
      this.bodyStack()
    }
  }
}

@ComponentV2
export struct NeedsYouPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local stack: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local tab: string = TAB_WAIT;
  @Local who: string = WHO_ALL;
  @Local groups: NeedsGroup[] = [];
  @Local sources: string[] = [];
  @Local replies: UnreadReply[] = [];
  @Local total: number = 0;
  @Local nowMs: number = Date.now();
  @Local goneItems: PendingItem[] = [];
  @Local seenVer: number = 0;

  /** 敏感值草稿（RN `Drafts` Map）：Problem/View body 直接读写。 */
  private drafts: Map<string, Object> = new Map<string, Object>();
  private wipeRegistry: SensitiveWipeRegistry = new SensitiveWipeRegistry();
  private lastItems: PendingItem[] = [];
  private timers: number[] = [];
  private clockTimer: number = -1;
  private clockFast: boolean = false;
  private unsubscribeSeen: (() => void) | undefined = undefined;
  private unsubscribeFeed: (() => void) | undefined = undefined;

  aboutToAppear(): void {
    this.unsubscribeSeen = subscribeSeen(() => {
      this.seenVer = seenVersion();
      this.rebuild();
    });
    this.seenVer = seenVersion();
    this.unsubscribeFeed = this.store.onFeed((event: string, data: Object) => {
      if (event === 'hello') {
        this.wipeRegistry.wipeAll();
      }
    });
    this.rebuild();
    this.restartClock();
    // RN `useEffect(() => refresh?.(), [refresh])`：进页先拉一次团队状态。
    this.store.refresh();
  }

  aboutToDisappear(): void {
    for (let i = 0; i < this.timers.length; i += 1) {
      clearTimeout(this.timers[i]);
    }
    this.timers = [];
    if (this.clockTimer >= 0) {
      clearInterval(this.clockTimer);
      this.clockTimer = -1;
    }
    if (this.unsubscribeSeen !== undefined) {
      this.unsubscribeSeen();
      this.unsubscribeSeen = undefined;
    }
    if (this.unsubscribeFeed !== undefined) {
      this.unsubscribeFeed();
      this.unsubscribeFeed = undefined;
    }
    // 卸载擦净敏感草稿（RN 的 cleanup `wipeAll`）。
    this.wipeRegistry.wipeAll();
  }

  @Monitor('store.team', 'store.online')
  onTeamChanged(): void {
    if (!this.store.online) {
      this.wipeRegistry.wipeAll();
    }
    this.rebuild();
    this.restartClock();
  }

  @Monitor('app.appForeground')
  onForegroundChanged(): void {
    if (!this.app.appForeground) {
      this.wipeRegistry.wipeAll();
    }
  }

  @Monitor('tab', 'who')
  onFilterChanged(): void {
    this.rebuild();
    this.restartClock();
  }

  private colors(): Palette {
    return this.app.colors();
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

  private nameOfSource(id: string): string {
    const bot = this.botOf(id);
    if (bot !== undefined) {
      return bot.name;
    }
    const room = this.roomOf(id);
    return room !== undefined ? inboxRoomTitle(room) : '';
  }

  /**
   * 重建可见列表 + 分组 + 来源 + 新回复（RN `useLeaving` + `useMemo` 链）。
   * 被移除的条目先转入 `goneItems`（900ms 后移除），期间仍在列表里以 0.52 显示。
   */
  private rebuild(): void {
    const team = this.store.team;
    const items: PendingItem[] = pendingItemsOf(team);
    const ids: Set<string> = new Set<string>();
    for (let i = 0; i < items.length; i += 1) {
      ids.add(items[i].key);
    }

    // 回来的条目从 gone 里撤掉（RN：`back` 过滤）。
    const keptGone: PendingItem[] = [];
    for (let i = 0; i < this.goneItems.length; i += 1) {
      if (!ids.has(this.goneItems[i].key)) {
        keptGone.push(this.goneItems[i]);
      }
    }
    // 新离开的条目入 gone（去重）。
    const left: PendingItem[] = [];
    const goneIds: Set<string> = new Set<string>();
    for (let i = 0; i < keptGone.length; i += 1) {
      goneIds.add(keptGone[i].key);
    }
    for (let i = 0; i < this.lastItems.length; i += 1) {
      const item = this.lastItems[i];
      if (!ids.has(item.key) && !goneIds.has(item.key)) {
        keptGone.push(item);
        goneIds.add(item.key);
        left.push(item);
      }
    }
    this.lastItems = items;
    this.goneItems = keptGone;

    if (left.length > 0) {
      this.scheduleGoneCleanup(left);
    }

    // 可见 = items + gone（去重，顺序同 RN：先 items）。
    const visible: PendingItem[] = [];
    const seenKeys: Set<string> = new Set<string>();
    for (let i = 0; i < items.length; i += 1) {
      if (!seenKeys.has(items[i].key)) {
        seenKeys.add(items[i].key);
        visible.push(items[i]);
      }
    }
    for (let i = 0; i < this.goneItems.length; i += 1) {
      if (!seenKeys.has(this.goneItems[i].key)) {
        seenKeys.add(this.goneItems[i].key);
        visible.push(this.goneItems[i]);
      }
    }

    // 来源（过滤当前不存在的来源时回落到「全部」，与 RN `activeWho` 同口径）。
    this.sources = inboxSourcesOf(visible);
    if (this.who !== WHO_ALL && this.sources.indexOf(this.who) < 0) {
      this.who = WHO_ALL;
    }

    // 草稿清理（RN `keepDrafts`）：问题/视图卡在数据层消失后清掉对应草稿。
    const questionKeys: string[] = [];
    const viewKeys: string[] = [];
    if (team !== undefined && team.questions !== undefined) {
      team.questions.forEach((q: import('../data/Models').Question, sid: string) => {
        questionKeys.push('question:' + sid + ':' + q.id);
      });
    }
    if (team !== undefined && team.views !== undefined) {
      team.views.forEach((v: import('../data/Models').ShownView, sid: string) => {
        viewKeys.push('view:' + sid + ':' + v.id);
      });
    }
    keepDrafts(this.drafts, 'question:', questionKeys);
    keepDrafts(this.drafts, 'view:', viewKeys);

    // 分组（只留非空；组内按 at 升序、key 兜底）。
    const groups: NeedsGroup[] = [];
    const sections = inboxSections();
    const shown = this.tab === TAB_WAIT ? filterInboxItems(visible, this.who) : [];
    const goneSet: Set<string> = new Set<string>();
    for (let i = 0; i < this.goneItems.length; i += 1) {
      goneSet.add(this.goneItems[i].key);
    }
    for (let s = 0; s < sections.length; s += 1) {
      const data: PendingItem[] = [];
      for (let i = 0; i < shown.length; i += 1) {
        if (shown[i].group === sections[s].group) {
          data.push(shown[i]);
        }
      }
      if (data.length === 0) {
        continue;
      }
      data.sort((a: PendingItem, b: PendingItem): number => {
        if (a.at !== b.at) {
          return a.at - b.at;
        }
        return a.key < b.key ? -1 : (a.key > b.key ? 1 : 0);
      });
      const group = new NeedsGroup();
      group.group = sections[s].group;
      group.title = sections[s].title;
      group.items = data;
      let leftCount = 0;
      for (let i = 0; i < data.length; i += 1) {
        if (!goneSet.has(data[i].key)) {
          leftCount += 1;
        }
      }
      group.left = leftCount;
      groups.push(group);
    }
    this.groups = groups;
    this.total = items.length;

    // 新回复（未读 Bot 私聊 + 群）。
    const hostId = this.store.hostDeviceId();
    this.replies = inboxUnreadRepliesOf(team, hostId, isUnread);
  }

  /** 让一批离开的条目在 GONE_MS 后从 `goneItems` 移除。 */
  private scheduleGoneCleanup(batch: PendingItem[]): void {
    const timer = setTimeout(() => {
      const remaining: PendingItem[] = [];
      for (let i = 0; i < this.goneItems.length; i += 1) {
        let drop = false;
        for (let j = 0; j < batch.length; j += 1) {
          if (this.goneItems[i].key === batch[j].key) {
            drop = true;
            break;
          }
        }
        if (!drop) {
          remaining.push(this.goneItems[i]);
        }
      }
      this.goneItems = remaining;
      this.rebuild();
    }, GONE_MS);
    this.timers.push(timer);
  }

  /** RN `useClock`：有 60s 内的条目 1s 刷一次，否则 15s。 */
  private restartClock(): void {
    let any = false;
    let recent = false;
    const stamps: number[] = [];
    if (this.tab === TAB_WAIT) {
      for (let g = 0; g < this.groups.length; g += 1) {
        for (let i = 0; i < this.groups[g].items.length; i += 1) {
          stamps.push(this.groups[g].items[i].at);
        }
      }
    } else {
      for (let i = 0; i < this.replies.length; i += 1) {
        stamps.push(this.replies[i].at);
      }
    }
    const now = Date.now();
    for (let i = 0; i < stamps.length; i += 1) {
      if (stamps[i] > 0) {
        any = true;
        if (now - stamps[i] < 60000) {
          recent = true;
        }
      }
    }
    if (!any) {
      if (this.clockTimer >= 0) {
        clearInterval(this.clockTimer);
        this.clockTimer = -1;
      }
      return;
    }
    const fast = recent;
    if (this.clockTimer >= 0 && this.clockFast === fast) {
      this.nowMs = now;
      return;
    }
    if (this.clockTimer >= 0) {
      clearInterval(this.clockTimer);
    }
    this.clockFast = fast;
    this.nowMs = now;
    this.clockTimer = setInterval(() => {
      this.nowMs = Date.now();
    }, fast ? CLOCK_FAST_MS : CLOCK_SLOW_MS);
  }

  private isGone(item: PendingItem): boolean {
    for (let i = 0; i < this.goneItems.length; i += 1) {
      if (this.goneItems[i].key === item.key) {
        return true;
      }
    }
    return false;
  }

  private elapsedOf(at: number): string {
    if (at <= 0) {
      return '';
    }
    return formatInboxElapsed(Math.max(1000, this.nowMs - at));
  }

  private whoLabelOf(item: PendingItem): string {
    const bot = this.botOf(item.botId);
    const room = this.roomOf(item.roomId);
    const botName = bot !== undefined && item.kind !== 'room-paused' && item.kind !== 'goal' ? bot.name : '';
    const roomName = room !== undefined ? inboxRoomTitle(room) : '';
    if (botName.length > 0 && roomName.length > 0) {
      return botName + ' · ' + roomName;
    }
    return botName.length > 0 ? botName : roomName;
  }

  private showBotOf(item: PendingItem): boolean {
    return item.botId.length > 0 && this.botOf(item.botId) !== undefined &&
      item.kind !== 'room-paused' && item.kind !== 'goal';
  }

  private botShapeOf(bot: Bot): string {
    return lookShape(bot.id, storedShape(bot.avatar));
  }

  private botColorOf(bot: Bot): string {
    return lookColor(bot.id, storedColor(bot.color));
  }

  private roomMembersOf(room: Room): RoomMember[] {
    const team = this.store.team;
    return team === undefined ? [] : membersOfRoom(room, team.bots);
  }

  private openTarget(item: PendingItem): void {
    const target = chatTargetOf(item);
    if (target === undefined) {
      return;
    }
    const name = this.whoLabelOf(item);
    if (this.param instanceof SheetParam) {
      (this.param as SheetParam).onOpenChat(target.kind, target.id, name);
      return;
    }
    const route = new ChatRouteParam();
    route.kind = target.kind;
    route.id = target.id;
    route.name = name;
    this.stack.pushPathByName('Chat', route);
  }

  private openReply(entry: UnreadReply): void {
    const kind = entry.kind;
    const id = entry.id;
    const name = entry.bot !== undefined ? entry.bot.name : (entry.room !== undefined ? inboxRoomTitle(entry.room) : '');
    if (this.param instanceof SheetParam) {
      (this.param as SheetParam).onOpenChat(kind, id, name);
      return;
    }
    const route = new ChatRouteParam();
    route.kind = kind;
    route.id = id;
    route.name = name;
    this.stack.pushPathByName('Chat', route);
  }

  /** 连接器入口（RN `onOpenConnector` → Settings/Connectors）。 */
  private openConnector(connectorId: string): void {
    if (connectorId.length === 0) {
      return;
    }
    this.stack.pushPathByName('SetConnectors', new Object());
  }

  private close(): void {
    if (this.param instanceof SheetParam) {
      (this.param as SheetParam).onClose();
    } else {
      this.stack.pop();
    }
  }

  // ------------------------------------------------ UI

  @Builder
  tabButton(id: string, label: string, count: number) {
    Row({ space: 6 }) {
      Text(label)
        .fontSize(13)
        .fontColor(this.tab === id ? this.colors().ink : this.colors().ink2)
        .fontWeight(this.tab === id ? FontWeight.Medium : FontWeight.Normal)
        .maxLines(1)
      if (count > 0) {
        Text(String(count))
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.tab === id ? this.colors().ink2 : this.colors().sub)
      }
    }
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .constraintSize({ minHeight: 32 })
    .padding({ left: 10, right: 10 })
    .borderRadius(8)
    .backgroundColor(this.tab === id ? this.colors().card : Color.Transparent)
    .border({ width: this.tab === id ? 0.5 : 0, color: this.colors().line })
    .onClick(() => {
      this.tab = id;
    })
  }

  @Builder
  pill(who: string, label: string) {
    Row({ space: 6 }) {
      if (who === WHO_ALL) {
        Text(label)
          .fontSize(13)
          .fontColor(this.who === who ? this.colors().ink : this.colors().ink2)
          .fontWeight(FontWeight.Medium)
      } else {
        if (this.botOf(who) !== undefined) {
          AvatarView({
            palette: this.colors(),
            name: this.nameOfSource(who),
            image: '',
            avatarSize: 16,
            shape: this.botShapeOf(this.botOf(who)!),
            color: this.botColorOf(this.botOf(who)!),
            dark: this.app.isDark()
          })
        } else if (this.roomOf(who) !== undefined) {
          RoomAvatarView({
            members: this.roomMembersOf(this.roomOf(who)!),
            image: '',
            avatarSize: 16,
            dark: this.app.isDark(),
            ring: this.colors().bg
          })
        }
        Text(label)
          .fontSize(13)
          .fontColor(this.who === who ? this.colors().ink : this.colors().ink2)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .constraintSize({ minHeight: 28 })
    .padding({ left: 10, right: 10 })
    .borderRadius(999)
    .backgroundColor(this.who === who ? this.colors().hover : Color.Transparent)
    .onClick(() => {
      if (who === WHO_ALL) {
        this.who = WHO_ALL;
      } else {
        this.who = this.who === who ? WHO_ALL : who;
      }
    })
  }

  @Builder
  sectionHeader(group: NeedsGroup) {
    Row({ space: 7 }) {
      Column()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor(groupDotColor(group.group, this.colors()))
      Text(group.title)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().ink2)
      if (group.left > 0) {
        Text(String(group.left))
          .fontSize(13)
          .fontColor(this.colors().sub)
      }
    }
    .width('100%')
    .padding({ left: 2, right: 2, top: 14, bottom: 8 })
  }

  @Builder
  card(item: PendingItem) {
    Column() {
      // 头行（RN `cardBar`）
      Row({ space: 6 }) {
        if (this.showBotOf(item) && this.botOf(item.botId) !== undefined) {
          AvatarView({
            palette: this.colors(),
            name: this.whoLabelOf(item),
            image: '',
            avatarSize: 20,
            shape: this.botShapeOf(this.botOf(item.botId)!),
            color: this.botColorOf(this.botOf(item.botId)!),
            dark: this.app.isDark()
          })
        } else if (this.roomOf(item.roomId) !== undefined) {
          RoomAvatarView({
            members: this.roomMembersOf(this.roomOf(item.roomId)!),
            image: '',
            avatarSize: 20,
            dark: this.app.isDark(),
            ring: this.colors().card
          })
        }
        if (this.whoLabelOf(item).length > 0) {
          Text(this.whoLabelOf(item))
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().ink)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text('·')
            .fontSize(13)
            .fontColor(this.colors().sub)
        }
        Text(inboxTagText(item))
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(groupTagColor(item.group, this.colors(), this.app.isDark()))
          .maxLines(1)
        if (this.elapsedOf(item.at).length > 0 && !this.isGone(item)) {
          Text('·')
            .fontSize(13)
            .fontColor(this.colors().sub)
          Text(this.elapsedOf(item.at))
            .fontSize(11)
            .fontColor(this.colors().sub)
        }
        Blank()
        if (this.isGone(item)) {
          Row({ space: 4 }) {
            Text('✓')
              .fontSize(13)
              .fontColor(this.colors().ok)
            Text('已处理')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().ok)
          }
        } else if (this.showOpenLink(item)) {
          Row({ space: 2 }) {
            Text('在聊天中查看')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().ink2)
            Text('›')
              .fontSize(13)
              .fontColor(this.colors().sub)
          }
          .padding({ left: 6, right: 6, top: 4, bottom: 4 })
          .borderRadius(8)
          .onClick(() => {
            this.openTarget(item);
          })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 38 })
      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
      .border({ width: { bottom: 0.5 }, color: { bottom: this.colors().line } })

      // 卡体
      if (this.isGone(item)) {
        Text(item.summary.length > 0 ? item.summary : this.whoLabelOf(item))
          .fontSize(13)
          .fontColor(this.colors().ink2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      } else {
        Column() {
          NeedsYouBody({
            store: this.store,
            row: item,
            team: this.store.team,
            bot: this.botOf(item.botId),
            palette: this.colors(),
            drafts: this.drafts,
            wipe: this.wipeRegistry,
            onOpen: () => {
              this.openTarget(item);
            },
            onOpenConnector: (connectorId: string) => {
              this.openConnector(connectorId);
            },
            onSettled: () => {
              this.store.refresh();
            }
          })
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      }
    }
    .width('100%')
    .margin({ bottom: 10 })
    .backgroundColor(this.colors().card)
    .border({ width: 0.5, color: this.colors().line })
    .borderRadius(16)
    .clip(true)
    .opacity(this.isGone(item) ? 0.52 : 1)
  }

  private showOpenLink(item: PendingItem): boolean {
    if (this.isGone(item) || chatTargetOf(item) === undefined) {
      return false;
    }
    if (isInboxOnlySecret(this.store.team, item)) {
      return false;
    }
    return inboxHasOwnAction(this.store.team, item, this.botOf(item.botId));
  }

  @Builder
  emptyState(text: string) {
    Column({ space: 12 }) {
      Column() {
        IconInbox({ markSize: 22, color: this.colors().sub })
      }
      .width(48)
      .height(48)
      .borderRadius(24)
      .backgroundColor(this.colors().hover)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      Text(text)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().ink2)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ left: 24, right: 24 })
    .margin({ top: 96 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  replyRow(entry: UnreadReply) {
    Row({ space: 12 }) {
      if (entry.bot !== undefined) {
        AvatarView({
          palette: this.colors(),
          name: entry.bot.name,
          image: '',
          avatarSize: 36,
          shape: this.botShapeOf(entry.bot),
          color: this.botColorOf(entry.bot),
          dark: this.app.isDark()
        })
      } else if (entry.room !== undefined) {
        RoomAvatarView({
          members: this.roomMembersOf(entry.room),
          image: '',
          avatarSize: 36,
          dark: this.app.isDark(),
          ring: this.colors().bg
        })
      } else {
        Column()
          .width(36)
          .height(36)
      }

      Column({ space: 3 }) {
        Row() {
          Row({ space: 7 }) {
            Column()
              .width(6)
              .height(6)
              .borderRadius(3)
              .backgroundColor(this.colors().accent)
            Text(this.replyTitle(entry))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().ink)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .layoutWeight(1)
          if (entry.at > 0) {
            Text(this.elapsedOf(entry.at))
              .fontSize(11)
              .fontColor(this.colors().sub)
          }
        }
        .width('100%')

        if (this.replyPreview(entry).length > 0) {
          Text(this.replyPreview(entry))
            .fontSize(13)
            .fontColor(this.colors().ink2)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text('›')
        .fontSize(16)
        .fontColor(this.colors().sub)
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 11, bottom: 11 })
    .borderRadius(12)
    .onClick(() => {
      this.openReply(entry);
    })
  }

  private replyTitle(entry: UnreadReply): string {
    if (entry.bot !== undefined) {
      return entry.bot.name;
    }
    return entry.room !== undefined ? inboxRoomTitle(entry.room) : '';
  }

  private replyPreview(entry: UnreadReply): string {
    const raw = entry.preview === undefined ? '' : entry.preview;
    if (entry.bot !== undefined) {
      return cleanInboxPreview(raw);
    }
    return raw;
  }

  build() {
    NavDestination() {
      Column() {
        SheetHeader({
          app: this.app,
          title: '收件箱',
          rightLabel: '完成',
          strong: true,
          onRight: () => {
            this.close();
          }
        })

        // 顶栏：分段控件 + 来源药丸
        Column({ space: 10 }) {
          Row({ space: 2 }) {
            this.tabButton(TAB_WAIT, '等你处理', this.total)
            this.tabButton(TAB_REPLIES, '新回复', this.replies.length)
          }
          .width('100%')
          .padding(3)
          .borderRadius(10)
          .backgroundColor(this.colors().hover)

          if (this.tab === TAB_WAIT && this.sources.length > 1) {
            Scroll() {
              Row({ space: 6 }) {
                this.pill(WHO_ALL, '全部')
                ForEach(this.sources, (id: string) => {
                  this.pill(id, this.nameOfSource(id))
                }, (id: string) => 'who:' + id)
              }
              .padding({ right: 4 })
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
          }
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 4, bottom: 10 })
        .border({ width: { bottom: 0.5 }, color: { bottom: this.colors().line } })

        if (this.tab === TAB_WAIT) {
          if (this.groups.length === 0) {
            Scroll() {
              this.emptyState('没有等你处理的事')
            }
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
            .scrollBar(BarState.Off)
          } else {
            Scroll() {
              Column() {
                ForEach(this.groups, (group: NeedsGroup) => {
                  this.sectionHeader(group)
                  ForEach(group.items, (item: PendingItem) => {
                    this.card(item)
                  }, (item: PendingItem) => item.key)
                }, (group: NeedsGroup) => 'g:' + group.group)
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 6, bottom: this.app.safeBottom + 28 })
            }
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
            .scrollBar(BarState.Off)
          }
        } else {
          if (this.replies.length === 0) {
            Scroll() {
              this.emptyState('没有新回复')
            }
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
            .scrollBar(BarState.Off)
          } else {
            Scroll() {
              Column({ space: 2 }) {
                ForEach(this.replies, (entry: UnreadReply) => {
                  this.replyRow(entry)
                }, (entry: UnreadReply) => entry.kind + '-' + entry.id)
              }
              .width('100%')
              .padding({ left: 8, right: 8, top: 8, bottom: this.app.safeBottom + 28 })
            }
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
            .scrollBar(BarState.Off)
          }
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.colors().bg)
    }
    .title('收件箱')
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.stack = context.pathStack;
    })
    // Navigation 会先于外层 Index 消费系统返回（与 SettingsHomePage 同坑）：根页必须自己接住。
    // 否则系统返回会把本页弹走，覆盖层留下一个没有路由内容的空白 Navigation —— 整页白屏。
    .onBackPressed((): boolean => {
      if (this.stack.size() > 1) {
        this.stack.pop();
      } else {
        this.close();
      }
      return true;
    })
  }
}

@Builder
export function NeedsBuilder(name: string, param: Object) {
  NeedsYouPage({ param: param })
}
