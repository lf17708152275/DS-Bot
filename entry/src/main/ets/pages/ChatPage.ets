// 会话页（RN `mobile/src/screens/Chat.tsx` v0.4.12 的移植，T019）。
//
// 结构对照：
//   Chat.tsx:46        POLL_MS 15s 轮询      → startChat 的 pollTimer 链
//   Chat.tsx:56-68     keepSame              → 本文件 keepSame（行键复用旧对象）
//   Chat.tsx:101-107   lastRead / readChat   → 模块级 lastRead + readChat
//   Chat.tsx:133-144   outbox Map + 订阅     → data/Outbox.ets（模块级）
//   Chat.tsx:214-299   refresh（generation/reading/again + checkOutboxHistory）
//   Chat.tsx:343-363   loadMore              → loadOlder（older 与页分开存）
//   Chat.tsx:412-438   activityTarget        → @Computed computedActivityTarget
//   Chat.tsx:1210-1283 useStableActivity     → ActivityStabilizer（本文件）
//   Chat.tsx:544-548   online 翻转立即补读   → @Computed isOnline + @Monitor
//   Chat.tsx:551-582   feed 订阅（流式 + message/room）
//   Chat.tsx:146-154   cleanupSettled        → Outbox.cleanupSettled（回显退休的行清附件）
//   Chat.tsx:602-715   deliver / send        → outbox 发送链：附件复用 Composer 的
//                                          预暂存 staged id（在途就等它，没有就全新
//                                          uploadAttachment）；带附件按主机串行
//                                          （data/StagedSend.ets 的 queueStagedSend）
//   Chat.tsx:744-756   visiblePending 对账   → syncPending
//   Chat.tsx:862-868   keepDrafts            → keepChatDrafts（@Computed sig 驱动）
//   Chat.tsx:373-395   drafts / wipeRegistry → drafts Map + SensitiveWipeRegistry
//                                          （五路 wipeAll：换会话/卸载/掉线/退后台/hello）
//   Chat.tsx:741-762   messageRows（倒序）    → @Computed viewSplit（items+outbox 反转）
//   Chat.tsx:764-781   splitChatViews        → data/InlineViews.ets（inline/tail/suppressed）
//   Chat.tsx:785-825   tailSpecs             → @Computed tailCards（buildTailCards）
//   Chat.tsx:847-860   尾卡滚动决策           → @Computed tailKeysSig + @Monitor
//   Chat.tsx:901-904   handleViewSettled     → store.refresh() + refresh(gen)
//   Chat.tsx:935-962   renderRow             → List 内 LazyForEach + 尾卡 ForEach
//                                          （PendingTailCard，T023 起替代 Dock）
//
// ArkTS / 平台适配（详见 docs/migration/04 台账）：
//   cursor 原样 Object（string 或 {part, beforeSeq?}），null 已在解析层折叠 undefined。
//   RN 的 `older` 与最新页分开保存（refresh 不冲掉已加载的更早页）—— 本文件同样
//   拆成 `older` + `pageItems`，渲染时合成 `items`。
//   RN 靠 react 重渲染消费 team 变化；这里用 @Computed + @Monitor 盯住
//   @Trace 的 store.team，活动行与卡片草稿随 team 落地即时更新。
//   `chatKey` 不含 computerId（本工程单电脑连接），偏离登记 04 台账。
//   流式气泡仍单独渲染（T022 rows 重构收编），outbox 行作为额外 ListItem 追加。
//   列表是正向 List（非 RN 倒置 FlatList）：视觉序 = 消息 → outbox → 流式 → 尾卡，
//   与 RN 倒序数据（尾卡在 index 0）同构；`buildChatRows` 留作 T020 的对拍语义模型，
//   渲染不经过它（保 LazyForEach 虚拟化，04 台账 D-056）。

import { AppState } from '../common/AppState';
import { TeamStore } from '../data/TeamStore';
import { Bot, Room, TeamState, WorkBot, WorkRoom, ChatItem, ChatImageRef, ChatFileRef,
  ChatPage as ChatPageModel, ChatRouteParam, ChatItemDataSource, Approval, BtwCard,
  ConnectorRequest, MailRequest, SecretRequest, Hello } from '../data/Models';
import { parseChatItem, at, asRecord } from '../data/Parse';
import { ChatBubble, FailureCard } from '../view/ChatItems';
import { MarkdownView } from '../view/Markdown';
import { fileTargetOf } from '../data/LongFile';
import { display } from '@kit.ArkUI';
import { common, Want } from '@kit.AbilityKit';
import { ATTACHMENT_KIND_FILE, ATTACHMENT_KIND_IMAGE, FileDownloadParams,
  StageUploadAbortParams, UploadOptions } from '../data/api/FileApi';
import { FileFetcher, FetchProgress } from '../services/FileFetcher';
import { isDocxName, readDocxMarkdown } from '../services/DocxPreview';
import { ChatCache } from '../data/ChatCache';
import { DocumentView, escapeBodyText } from '../view/DocumentView';
import { Composer, ComposerCommand, DEFAULT_MAX_FILE_BYTES, DEFAULT_MAX_IMAGE_BYTES,
  commandKept, commandNone, commandRun } from '../view/Composer';
import { NewPartRequest, newPartCommand, newPartRefusalText, pageArchived, sendPart,
  SendPartInput } from '../data/NewPart';
import { canCallEndpoint } from '../common/Permissions';
import { ModelMenu } from '../view/ModelMenu';
import { errorText } from '../common/Errors';
import { Globals } from '../common/Globals';
import { markSeen } from '../data/Seen';
import { TailCard, TailInput, TailBlocked, TailComputerHoldInput, TailBrowserHandoff,
  TailJumpRow, buildTailCards, tailScrollDecision } from '../data/TailModel';
import { PendingTailCard } from '../view/PendingCards';
import { SensitiveWipeRegistry } from '../data/SensitiveWipe';
import { splitChatViews, viewReminderLabel, PendingViewRef, SplitRow, ViewSplit } from '../data/InlineViews';
import { ActionRow } from '../view/ActionRow';
import { AvatarView, storedShape, storedColor } from '../view/Avatar';
import { lookColor, lookShape } from '../common/Characters';
import { pendingCountOf, questionsForChat, viewsForChat, computerAsksForChat,
  isComputerHandoff } from '../data/Pending';
import { enterMode, sendsOnEnter } from '../common/EnterKey';
import { byTier } from '../common/DeviceTier';
import { SideRouteParam } from './SidePage';
import { MemoryRouteParam, ScheduleRouteParam } from './mgmt/BotDetailsPage';
import { ComposerContext, LocalSlashAction } from '../data/ComposerPicker';
import { FontSize, Space } from '../common/Theme';
import { DraftAttachment } from '../common/FilePick';
import { keysOf, pageWindowOf, sendBaseline, reconcileOutbox, cleanupSettled, outboxOf,
  setOutbox, subscribeOutbox, nextLocalId, Outgoing, OutboxHistory, HistoryCursor, HistoryPage,
  historyHead, dedupeChatItems } from '../data/Outbox';
import { queueStagedSend } from '../data/StagedSend';
import { LinkAbortSignal } from '../link/Abort';
import { ActivityTarget, ActivitySnapshot, resolveActivityTransition, ACTIVITY_FADE_MS } from '../data/Activity';
import { botMarkState, ownWorkOf, workPhrase, workMarkState } from '../data/WorkMarks';
import { keepDrafts } from '../data/DraftState';
import { StreamingStore, streamingStoreFor, feedStreamingStores, streamingFrameOf } from '../data/StreamingStore';
import { ApiError } from '../data/api/Rpc';
import { BackgroundPolicy } from '../services/BackgroundPolicy';
import {
  ChatFailure, currentChatFailure, failureCardActions, failureText
} from '../data/FailureCopy';
import { cardFailureReasonText } from '../data/FailureReasonText';
/** RN `Chat.tsx:46`：feed 事件驱动刷新，轮询只兜底丢掉的事件。 */
const POLL_MS: number = 15000;
/** 流式气泡增长时的贴底节流（RN `autoscrollToTopThreshold` 的滚动是逐帧的，这里按 80ms 合并）。 */
const STREAM_FOLLOW_MS: number = 80;

/**
 * 回车键最终语义：手机偏好（三态 `app.enterToSend`）+ 电脑端偏好
 * （`team.prefs.enterToSend`，布尔；缺失按 `true`，见 `enter-key.ts:17`）。
 */
function composerSendsOnEnter(app: AppState, store: TeamStore): boolean {
  const team = store.team;
  const teamPrefs = team !== undefined ? team.prefs : undefined;
  const computerEnterToSend = teamPrefs !== undefined ? teamPrefs.enterToSend : true;
  return sendsOnEnter(enterMode(app.enterToSend), computerEnterToSend);
}

function findBot(team: TeamState | undefined, id: string): Bot | undefined {
  if (team === undefined) {
    return undefined;
  }
  for (let i = 0; i < team.bots.length; i += 1) {
    if (team.bots[i].id === id) {
      return team.bots[i];
    }
  }
  return undefined;
}

function findRoom(team: TeamState | undefined, id: string): Room | undefined {
  const rooms = team !== undefined && team.rooms !== undefined ? team.rooms : undefined;
  if (rooms === undefined) {
    return undefined;
  }
  for (let i = 0; i < rooms.length; i += 1) {
    if (rooms[i].id === id) {
      return rooms[i];
    }
  }
  return undefined;
}

/**
 * RN `Chat.tsx:592-596` 的能力位查表：hello 未到（掉线/未连）时一律 false，
 * 同 RN 的 `hello?.capabilities?.includes(…) === true`。
 */
function capHas(hello: Hello | undefined, cap: string): boolean {
  return hello !== undefined && hello.capabilities.indexOf(cap) >= 0;
}

/**
 * RN `Chat.tsx:56-68` 的 `keepSame`：刷新页复用没变的 item 对象，让惰性行保持
 * 身份、只有新增或变化的行重绘。行键与 RN 的 `keysOf` 同源（data/Outbox.ets）。
 */
function keepSame(prev: ChatItem[], next: ChatItem[]): ChatItem[] {
  const prevKeys = keysOf(prev);
  const known = new Map<string, ChatItem>();
  for (let i = 0; i < prev.length; i += 1) {
    known.set(prevKeys[i], prev[i]);
  }
  const nextKeys = keysOf(next);
  let same = prev.length === next.length;
  const merged: ChatItem[] = [];
  for (let i = 0; i < next.length; i += 1) {
    const old = known.get(nextKeys[i]);
    if (old !== undefined && JSON.stringify(old) === JSON.stringify(next[i])) {
      if (prev[i] !== old) {
        same = false;
      }
      merged.push(old);
    } else {
      same = false;
      merged.push(next[i]);
    }
  }
  return same ? prev : merged;
}

/**
 * T023 / RN `Chat.tsx:340-343` 的 `pages.keep(chatKey, …)`：每个会话的已加载窗口
 * （older + 最新页 + cursor）在切走时缓存，切回来直接恢复，不重新从最新一页开始。
 *
 * B-05：容量改由 `data/ChatCache` 的 `ChatCache<ChatWindowCache>` 承载 —— 与上游
 * `chat-cache.ts` 同语义，**16 页上限、被访问即提升、超限淘汰最久未用**。存取字段不变。
 */
class ChatWindowCache {
  older: ChatItem[] = [];
  pageItems: ChatItem[] = [];
  cursor: Object | undefined = undefined;
  /** 翻页游标（RN history.cursor）：与最新页的 cursor 分开存（D-112）。 */
  olderCursor: Object | undefined = undefined;
  /** 已取回但未露出的更早消息（D-119 分页加载）：随窗口一起缓存，切回来不丢批。 */
  olderQueue: ChatItem[] = [];
  /** 是否已翻到最顶上（D-119）：随窗口缓存，切回来不再重新落章游标。 */
  olderExhausted: boolean = false;
  /** 历史 epoch 的 head（RN history.head）：变了就把 older 清空（D-112）。 */
  historyEpoch: string | number | undefined = undefined;
  sessionId: string = '';
  pageRead: number = 0;
  pageLoaded: boolean = false;
}

/** B-05：会话窗口 LRU，容量按设备档位（low 4 / medium 8 / high 16，高档 = 上游 `createChatCache(16)`）。 */
const CHAT_CACHE: ChatCache<ChatWindowCache> = new ChatCache<ChatWindowCache>(byTier(4, 8, 16));

/**
 * 后台窗口（切走过的会话）里 `older` 的行数上限，按设备档位取值。
 *
 * 超出就**整段丢掉** `older` 并把翻页游标退回最新页游标 —— 等价于「这次缓存没命中」，
 * 用户往上翻会重新分页，宁可多一次读取也不能出现「中间少了一截」的空洞：
 * 半截裁剪会留下无法再读取的空档（`olderCursor` 只能往前走）。
 */
const WINDOW_OLDER_ROWS: number = byTier(80, 160, 400);

/**
 * D-119：每次上滑露出的更早消息条数。host 一页可能是一整个 part，整页一次铺进
 * LazyForEach 会重排几十上百行、主线程卡顿；按批露既保住手感，也让「上滑慢慢往前翻」
 * 的节奏和 RN 的窗口化渲染（windowSize 11 / maxToRenderPerBatch 10）一致。
 */
const OLDER_CHUNK: number = 12;

/** 一次「加载更早」最多连读几个空段（换段留下的空 part 会一页一页往后退）。 */
const OLDER_HOP_LIMIT: number = 8;

/** 游标是否原地不动（host 对同一个游标回了同一个游标 = 再读也没有新内容）。 */
function sameCursor(a: Object | undefined, b: Object | undefined): boolean {
  if (a === undefined || b === undefined) {
    return a === b;
  }
  try {
    return JSON.stringify(a) === JSON.stringify(b);
  } catch (error) {
    return false;
  }
}

function loadChatWindow(key: string): ChatWindowCache | undefined {
  // 命中即提升为最近使用（LRU）。
  return CHAT_CACHE.get(key);
}

function saveChatWindow(key: string, window: ChatWindowCache): void {
  // ownerKey 与 chatKey 相同：原地换路由参数时不把旧会话窗口写进新会话缓存。
  CHAT_CACHE.keep(key, key, window);
}

/** 翻转 failed 标记时克隆行（保持其余字段与数组引用不变）。 */
function cloneChatItem(item: ChatItem, failed: boolean): ChatItem {
  const clone = new ChatItem();
  clone.id = item.id;
  clone.kind = item.kind;
  clone.text = item.text;
  clone.time = item.time;
  clone.seq = item.seq;
  clone.role = item.role;
  clone.event = item.event;
  clone.local = item.local;
  clone.failed = failed;
  clone.localId = item.localId;
  clone.via = item.via;
  clone.callId = item.callId;
  clone.pending = item.pending;
  clone.views = item.views;
  clone.turn = item.turn;
  clone.sessionId = item.sessionId;
  clone.files = item.files;
  clone.photos = item.photos;
  clone.file = item.file;
  clone.wholeFile = item.wholeFile;
  return clone;
}

/**
 * RN `useStableActivity`（`Chat.tsx:1210-1283`）的类形态：
 * - 换会话 → 立即重置；
 * - 同 Bot 的快速短语/状态切换 → 保持 ACTIVITY_PHRASE_HOLD_MS 再换字；
 * - 退回空闲 → 保持 ACTIVITY_EXIT_GRACE_MS 才隐藏，之后淡出、卸载。
 * 定时器链（swap → 换字；hide → 隐藏 → fade+20ms → 卸载）在 update 开头清空，
 * 对应 RN effect 的 cleanup。
 */
class ActivityStabilizer {
  private snapshot: ActivitySnapshot = new ActivitySnapshot();
  private target: ActivityTarget | undefined = undefined;
  private chatKey: string = '';
  private swapTimer: number = -1;
  private hideTimer: number = -1;
  private unmountTimer: number = -1;

  dispose(): void {
    this.clearTimers();
  }

  private clearTimers(): void {
    if (this.swapTimer >= 0) {
      clearTimeout(this.swapTimer);
      this.swapTimer = -1;
    }
    if (this.hideTimer >= 0) {
      clearTimeout(this.hideTimer);
      this.hideTimer = -1;
    }
    if (this.unmountTimer >= 0) {
      clearTimeout(this.unmountTimer);
      this.unmountTimer = -1;
    }
  }

  update(target: ActivityTarget | undefined, chatKey: string,
    apply: (snapshot: ActivitySnapshot) => void): void {
    this.clearTimers();
    const now = Date.now();
    if (this.chatKey !== chatKey) {
      this.chatKey = chatKey;
      this.target = target;
      const reset = new ActivitySnapshot();
      if (target !== undefined) {
        reset.entry = target;
        reset.visible = true;
        reset.shownAt = now;
      }
      this.snapshot = reset;
      apply(reset);
      return;
    }
    this.target = target;
    const transition = resolveActivityTransition(this.snapshot, target, now);
    if (transition.snapshot !== this.snapshot) {
      this.snapshot = transition.snapshot;
      apply(transition.snapshot);
    }
    if (transition.swapAfterMs !== undefined) {
      this.swapTimer = setTimeout(() => {
        const latest = this.target;
        if (latest === undefined) {
          return;
        }
        const next = new ActivitySnapshot();
        next.entry = latest;
        next.visible = true;
        next.shownAt = Date.now();
        this.snapshot = next;
        apply(next);
      }, transition.swapAfterMs);
    } else if (transition.hideAfterMs !== undefined) {
      this.hideTimer = setTimeout(() => {
        if (this.target !== undefined) {
          return;
        }
        const hiding = new ActivitySnapshot();
        hiding.entry = this.snapshot.entry;
        hiding.visible = false;
        hiding.shownAt = this.snapshot.shownAt;
        this.snapshot = hiding;
        apply(hiding);
        this.unmountTimer = setTimeout(() => {
          if (this.target !== undefined) {
            return;
          }
          const cleared = new ActivitySnapshot();
          this.snapshot = cleared;
          apply(cleared);
        }, ACTIVITY_FADE_MS + 20);
      }, transition.hideAfterMs);
    } else if (target === undefined && this.snapshot.entry !== undefined && !this.snapshot.visible) {
      this.unmountTimer = setTimeout(() => {
        if (this.target !== undefined) {
          return;
        }
        const cleared = new ActivitySnapshot();
        this.snapshot = cleared;
        apply(cleared);
      }, ACTIVITY_FADE_MS + 20);
    }
  }
}

/**
 * 路由参数：`BotDetails` 在 `onReady` 里只读扁平字段 `botId`，
 * `GroupDetails` 只读 `roomId`。这里各用一个本地 class 承载，
 * 不用动态属性（ArkTS 严格模式禁止）。
 */
class BotDetailArg {
  botId: string = '';
}

class GroupDetailArg {
  roomId: string = '';
}

/** `resume` 端点入参（RN `pending-cards.tsx` 的 `${`{botId,sessionId}`}`）。 */
class ResumeParams {
  botId: string = '';
  sessionId: string = '';
}

@ComponentV2
export struct ChatPageInternal {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Param nav: NavPathStack = new NavPathStack();
  @Param kind: string = 'bot';
  @Param chatId: string = '';
  @Param name: string = '';
  /**
   * 返回动作。会话页现在是路由页（`Chat`），返回 = `pop`，由外层 `ChatPage` 壳注入；
   * 不再走"切回团队 tab"那套旧的 tab 语义（RN 没有底部 tab，见 `ShellB.tsx`）。
   */
  @Event onBack: () => void = () => undefined;
  /**
   * 头部左上按钮：打开会话列表抽屉。对齐 RN `ShellB.tsx:177-180`（`onMenu`）——
   * 会话是栈底，左上永远是抽屉按钮，不是返回箭头。
   */
  @Event onMenu: () => void = () => undefined;
  /** 渲染行 = older（往上翻出来的更早页）+ 最新页（RN 的 `items = [...older, ...page.items]`）。 */
  @Local items: ChatItem[] = [];
  /** 行键（RN `keysOf`）：LazyForEach 用它保持行身份，移动而不是重建。 */
  @Local rowKeys: string[] = [];
  /** 最新页的游标，原样保留 host 的值（string 或 {part, beforeSeq?}）。 */
  @Local cursor: Object | undefined = undefined;
  /**
   * 翻页游标（RN `history.cursor`，D-112）：`loadOlder` 只认它，刷新**不复位**。
   *
   * 上游 `refreshChatHistory` 只在没记过游标时落章；这里的 `cursor` 是「最新页的游标」，
   * 每轮刷新都会更新。两者混用会让上翻永远从「最新页之前」重新读同一段，
   * 于是同一批行被反复插进 `older` —— 表现为同一条消息渲染两遍。
   */
  private olderCursor: Object | undefined = undefined;
  /**
   * 是否已经翻到最顶上（D-119）。上游用 `cursor: null` 表示「读到底」，而 `undefined` 表示
   * 「还没记过游标」；我们的 Parse 把 null 折叠成 undefined（ArkTS 的 `Object` 不收 null），
   * 两种状态就混了 —— 刷新会把「已到底」重新落章成最新页游标，「加载更早」于是又开始循环
   * 重读同一页。这里单独记一个「到底」的标记，刷新不再落章。
   */
  private olderExhausted: boolean = false;
  /**
   * 已从 host 取回、但还没露出的更早消息（D-119 分页加载）。
   *
   * host 一页可能是一整个 part（几十上百条），一次全铺进列表会卡住主线程 —— 走查反馈
   * 「点了加载更早，消息出来很慢」。这里把整页先排队，每次上滑只露最近的一批
   * （`OLDER_CHUNK`），露完再露更早的；队列空了才回落到「再发一次 RPC」。
   * 顺序与时间一致（旧 → 新），露出时从**队尾**取（离当前可见消息最近的那批先露）。
   */
  @Local olderQueue: ChatItem[] = [];
  /** 视口最上面那条 **消息行** 的下标（`onScrollIndex` 回填，露出更早消息时锚住视口用）。 */
  private firstVisibleIndex: number = -1;
  /** 列表屏外预渲染行数（按设备档位，见 `common/DeviceTier`）。 */
  private listCacheCount: number = byTier(1, 2, 3);
  /** 历史 epoch 的 head（RN `history.head`）：变了说明窗口作废，`older` 必须清空。 */
  private historyEpoch: string | number | undefined = undefined;
  @Local sessionId: string = '';
  @Local loading: boolean = true;
  /** 首次读页是否完成（RN 的 `page === null` 对应 `!pageLoaded`）。 */
  @Local pageLoaded: boolean = false;
  @Local errorCode: string = '';
  @Local loadingOlder: boolean = false;
  /** 附件动作 / 发送失败的一行提示（RN `fileError`，贴在输入框上方）。 */
  @Local fileError: string = '';
  /**
   * 指令错误的一行提示（v0.4.15，RN `Chat.tsx:766` 的 `commandError`）：`/new-part` 被拒
   * 或 host 拒绝换段时的文案。`commandErrorKey` 记会话键 —— 只在发生它的那条会话里显示。
   */
  @Local commandError: string = '';
  private commandErrorKey: string = '';
  /** 本会话刚换出的段（RN `Chat.tsx:706` 的 `startedPart`）：`key` 空 = 没有。 */
  private startedPartKey: string = '';
  private startedPartSid: string = '';
  /** 换段请求在途的会话键（RN `Chat.tsx:764` 的 `startingPart`），同会话只发一次。 */
  private startingPart: Set<string> = new Set<string>();
  /** 上次刷新时「当前页是否已是被归档的旧段」（RN `Chat.tsx:553` 的 `archived` 边沿）。 */
  private pageArchivedFlag: boolean = false;
  /** outbox 里还没被回显的本机发送行（RN 的 `pending`）。 */
  @Local pendingItems: Outgoing[] = [];
  /** 流式通道（RN 的 `streamActive` + `StreamingRow` 的文本订阅）。 */
  @Local streamText: string = '';
  @Local streamActive: boolean = false;
  /** 活动行（RN 的 `activity` 快照 + 透明度动画）。 */
  @Local activityEntry: ActivityTarget | undefined = undefined;
  @Local activityVisible: boolean = false;
  @Local activityOpacity: number = 0;
  /** 整页阅读器（RN `Chat.tsx:325-326` 的 `readerTitle` / `readerText`）。 */
  @Local readerOpen: boolean = false;
  @Local readerText: string = '';
  @Local readerTitle: string = '';
  @Local readerBusy: boolean = false;
  /** 正文是 Markdown（docx 预览生成的那种）：交给 `MarkdownView` 排版。 */
  @Local readerMarkdown: boolean = false;
  /** C-12：正文走 `DocumentView`（ArkWeb）渲染（非文本、非 docx 的其它格式，如 pdf/office/zip）。 */
  @Local readerDocument: boolean = false;
  /** 模型菜单（T028）：`bindContentCover` 的全屏面板开关。 */
  @Local modelMenuOpen: boolean = false;
  @Local dataSource: ChatItemDataSource = new ChatItemDataSource();
  /** 最新页（不含 older）；对账基线只看它（RN `visiblePending` 同口径）。 */
  private pageItems: ChatItem[] = [];
  /** 往上翻加载的更早页；refresh 不冲掉它。 */
  private older: ChatItem[] = [];
  /** 最新页归属的 sessionId（keepSame 只在同会话内做）。 */
  private pageSid: string | undefined = undefined;
  /** 读戳（RN `Chat.tsx:101`）：对账时防止晚到的旧页退休一条已确认的发送。 */
  @Local pageRead: number = 0;
  private scroller: Scroller = new Scroller();
  /**
   * 进入会话后的「贴底窗口」（D-104）。
   *
   * 上游是**倒置列表**（`inverted` FlatList，index 0 就在底部），进会话天然是最新消息。
   * 鸿蒙这边是普通 `List` + `scrollEdge(Edge.Bottom)`，而 `LazyForEach` 的行是懒测量的：
   * 只滚一次会停在「已测量的那段底部」——长历史/多图会话就表现为「进去停在中间，要自己滑到底」。
   * 这里在进入/切会话/发消息后的一小段时间内多次贴底，等测量稳定后交还控制权。
   */
  private stickBottom: boolean = true;
  private stickTimers: number[] = [];
  /** 每个轮询循环持有一代号；换会话自增，旧循环和过期刷新停止写入（RN generation）。 */
  private generation: number = 0;
  private reading: boolean = false;
  private again: boolean = false;
  private pollTimer: number = -1;
  private checkOutboxHistory: OutboxHistory = new OutboxHistory();
  private stabilizer: ActivityStabilizer = new ActivityStabilizer();
  /** 上次喂给稳定器的目标签名：没变不打断定时器链（RN 靠 memo 身份跳过）。 */
  private activitySig: string = '';
  /**
   * 敏感草稿擦除器（T023，RN `Chat.tsx:373-380` 的 `wipeRegistry`）：
   * 问题草稿、视图草稿、密钥/连接器/邮件请求的明文输入都登记在这里，
   * 五路触发 `wipeAll()`（换会话/卸载/掉线/退后台/feed hello）。
   */
  private wipeRegistry: SensitiveWipeRegistry = new SensitiveWipeRegistry();
  /** 上一次尾卡键集（RN `Chat.tsx:850` 的 `prevTailKeysRef`）：检测卡片增删。 */
  private prevTailKeys: Set<string> | null = null;
  /**
   * 已按视图 id 触发过补读的集合（RN `Chat.tsx:770-781` 的 `fetchedViewIds`）：
   * team 状态先带来 pending 视图、会话页还没读到它的工具调用行时，每个视图 id
   * 只补读一次，让它能回到调用点内联。
   */
  private fetchedViewIds: Set<string> = new Set<string>();
  /** 列表是否已滚到底部附近（RN `isNearEnd`，offset<=80；此处 onScrollIndex 近似）。 */
  private nearEnd: boolean = true;
  private lastOpacityChatKey: string = '';
  /** 掉线→恢复的边沿检测（RN `Chat.tsx:544` 的 `wasOnline` ref；online 是全局态，不随换会话重置）。 */
  private wasOnline: boolean = false;
  /** 会话内交互卡片（问题/视图输入）的草稿；换会话重建（RN `useMemo([chatKey])`）。 */
  private drafts: Map<string, Object> = new Map<string, Object>();
  private streamStore: StreamingStore | undefined = undefined;
  private streamStoreSid: string = '\u0000';
  private unsubscribeFeed: (() => void) | undefined = undefined;
  private unsubscribeOutbox: (() => void) | undefined = undefined;
  private unsubscribeStreamText: (() => void) | undefined = undefined;
  private unsubscribeStreamActive: (() => void) | undefined = undefined;
  /** 流式跟随：这段流开始时用户在底部附近，且之后没有往上翻（见 `followStream`）。 */
  private streamPinned: boolean = false;
  /** 流式跟随的节流定时器（-1 = 没有挂起的滚动）。 */
  private streamFollowTimer: number = -1;

  aboutToAppear(): void {
    this.wasOnline = this.store.online;
    this.startChat();
    if (this.unsubscribeFeed === undefined) {
      this.unsubscribeFeed = this.store.onFeed((event: string, data: Object) => {
        this.onFeedEvent(event, data);
      });
    }
    if (this.unsubscribeOutbox === undefined) {
      this.unsubscribeOutbox = subscribeOutbox(() => {
        this.pendingItems = outboxOf(this.chatKey()).slice();
      });
    }
    // US1：页面存活时把工作/等待状态喂给实况归约（去抖在 BackgroundPolicy 内）。
    BackgroundPolicy.instance.requestLiveRefresh();
  }

  aboutToDisappear(): void {
    // T023：离开页面前保留已加载窗口，回来直接恢复。
    this.saveWindow();
    this.clearStickTimers();
    this.stickBottom = false;
    this.generation += 1;
    if (this.pollTimer >= 0) {
      clearTimeout(this.pollTimer);
      this.pollTimer = -1;
    }
    if (this.unsubscribeFeed !== undefined) {
      this.unsubscribeFeed();
      this.unsubscribeFeed = undefined;
    }
    if (this.unsubscribeOutbox !== undefined) {
      this.unsubscribeOutbox();
      this.unsubscribeOutbox = undefined;
    }
    if (this.unsubscribeStreamText !== undefined) {
      this.unsubscribeStreamText();
      this.unsubscribeStreamText = undefined;
    }
    if (this.unsubscribeStreamActive !== undefined) {
      this.unsubscribeStreamActive();
      this.unsubscribeStreamActive = undefined;
    }
    this.clearStreamFollow();
    this.stabilizer.dispose();
    // T023：卸载擦净敏感草稿（RN `Chat.tsx:380-383` 的 cleanup wipeAll）。
    this.wipeRegistry.wipeAll();
    AppState.instance.activeChatId = '';
  }

  /** 撤掉挂起的流式跟随滚动（卸载 / 换会话）。 */
  private clearStreamFollow(): void {
    if (this.streamFollowTimer >= 0) {
      clearTimeout(this.streamFollowTimer);
      this.streamFollowTimer = -1;
    }
    this.streamPinned = false;
  }

  @Monitor('kind', 'chatId')
  onChatChange(): void {
    this.startChat();
    // 切会话：归约保持「单实况」，这里只触发一次重算，不叠加。
    BackgroundPolicy.instance.requestLiveRefresh();
  }

  /**
   * 掉线恢复的那一刻立即补读漏掉的消息（RN `Chat.tsx:544-548`：`online` 翻转 effect），
   * 不等 15s 轮询。RN 同时 `refreshTeam?.()`，这里由 TeamStore 自身的链路事件覆盖。
   */
  @Computed
  get isOnline(): boolean {
    return this.store.online;
  }

  @Monitor('isOnline')
  onOnlineChange(): void {
    // T023：掉线即擦净敏感草稿（RN `Chat.tsx:386-389` 的 `!online && wipeAll()`）。
    if (!this.isOnline) {
      this.wipeRegistry.wipeAll();
    }
    if (this.isOnline && !this.wasOnline) {
      void this.refresh(this.generation);
    }
    this.wasOnline = this.isOnline;
  }

  /**
   * 换段发生在别处（Bot 详情「换到新的一段」/ 电脑端）：页面还停在旧段时**立即**补读，
   * 不等 15s 轮询（RN 靠 `Chat.tsx:553-557` 的 `archived` effect 立刻 `latest()`，D-119）。
   * 没有这条，点完「换到新的一段」返回后要等下一次轮询才清空，表现为「清得很缓慢」。
   */
  @Monitor('store.team')
  onTeamSessionChanged(): void {
    if (this.kind !== 'bot' || this.chatId.length === 0 || this.sessionId.length === 0) {
      return;
    }
    const bot = findBot(this.store.team, this.chatId);
    if (bot === undefined) {
      return;
    }
    const botSid = bot.sessionId !== undefined ? bot.sessionId : '';
    if (botSid.length === 0 || botSid === this.sessionId) {
      return;
    }
    if (pageArchived(this.sessionId, botSid, bot.parts)) {
      void this.refresh(this.generation);
    }
  }

  /**
   * 打开 / 切换会话（RN `Chat.tsx:301-325` 的挂载 effect）：
   * 重置页面状态、重建 per-chat 的扫描器与稳定器、启动 15s 轮询链。
   */
  private startChat(): void {
    this.syncActiveChat();
    this.generation += 1;
    const gen = this.generation;
    this.reading = false;
    this.again = false;
    // T023：切回已加载过的会话 → 恢复 older/最新页/cursor，不重置窗口。
    const cached = loadChatWindow(this.chatKey());
    this.older = cached !== undefined ? cached.older.slice() : [];
    this.pageItems = cached !== undefined ? cached.pageItems.slice() : [];
    this.pageSid = cached !== undefined ? cached.sessionId : undefined;
    this.setPageItems(this.pageItems);
    this.cursor = cached !== undefined ? cached.cursor : undefined;
    // 翻页游标/epoch 随窗口缓存一起恢复（D-112）；旧缓存没有这两个字段时退回
    // 「最新页游标」，行为与修复前一致（下一轮刷新会重新落章）。
    this.olderCursor = cached !== undefined
      ? (cached.olderCursor !== undefined ? cached.olderCursor : cached.cursor)
      : undefined;
    this.olderQueue = cached !== undefined && cached.olderQueue !== undefined
      ? cached.olderQueue.slice()
      : [];
    this.olderExhausted = cached !== undefined && cached.olderExhausted === true;
    this.firstVisibleIndex = -1;
    this.historyEpoch = cached !== undefined ? cached.historyEpoch : undefined;
    this.pageRead = cached !== undefined ? cached.pageRead : 0;
    this.sessionId = cached !== undefined ? cached.sessionId : '';
    this.loading = cached === undefined;
    this.pageLoaded = cached !== undefined && cached.pageLoaded;
    this.errorCode = '';
    this.fileError = '';
    this.commandError = '';
    this.commandErrorKey = '';
    this.startedPartKey = '';
    this.startedPartSid = '';
    this.pageArchivedFlag = false;
    this.loadingOlder = false;
    this.drafts = new Map<string, Object>();
    this.clearStreamFollow();
    // T023：换会话先擦净敏感草稿再重建登记器（RN `Chat.tsx:376-380` 的
    // `useMemo([chatKey])` 前置 wipe + 重建）。
    this.wipeRegistry.wipeAll();
    this.wipeRegistry = new SensitiveWipeRegistry();
    this.prevTailKeys = null;
    this.fetchedViewIds = new Set<string>();
    this.nearEnd = true;
    this.checkOutboxHistory = new OutboxHistory();
    // D-104：换会话（含从窗口缓存恢复）后必须贴底 —— 恢复缓存会让 List 从顶部重建，
    // 不贴底就会停在中间段。与 `wasLoaded` 无关，这里无条件触发。
    this.scrollToBottom();
    this.stabilizer.dispose();
    this.stabilizer = new ActivityStabilizer();
    this.activityEntry = undefined;
    this.activityVisible = false;
    this.lastOpacityChatKey = '';
    this.activitySig = '';
    this.pendingItems = outboxOf(this.chatKey()).slice();
    this.ensureStreamStore();
    // @Monitor 不回报初值：手动喂一次初始目标（RN useState 的初始化路径）。
    this.onActivityTargetChange();
    if (this.pollTimer >= 0) {
      clearTimeout(this.pollTimer);
      this.pollTimer = -1;
    }
    const loop = async (): Promise<void> => {
      await this.refresh(gen);
      if (this.generation === gen) {
        this.pollTimer = setTimeout(() => {
          this.pollTimer = -1;
          void loop();
        }, POLL_MS);
      }
    };
    void loop();
  }

  /**
   * 把「当前正在看的会话」暴露给 `AppState`，供 `NoticeCenter` 精确做前台抑制：
   * RN 只在**同一条会话**可见时不弹（`ShellB.tsx:353`）。键格式与通知侧一致。
   */
  private syncActiveChat(): void {
    if (this.chatId.length === 0) {
      AppState.instance.activeChatId = '';
      return;
    }
    AppState.instance.activeChatId = this.kind + ':' + this.chatId;
  }

  private chatKey(): string {
    return `${this.kind}:${this.chatId}`;
  }

  /**
   * 这条会话的消息定位 id（RN `Chat.tsx:365`）：页 sessionId 优先，Bot 回退
   * `bot.sessionId`，群回退 `roomId`，Agent 回退最新 session。
   */
  private sessionIdOf(): string {
    if (this.sessionId.length > 0) {
      return this.sessionId;
    }
    if (this.kind === 'room') {
      return this.chatId;
    }
    if (this.kind === 'bot') {
      const bot = findBot(this.store.team, this.chatId);
      return bot !== undefined && bot.sessionId !== undefined ? bot.sessionId : '';
    }
    if (this.kind === 'agent') {
      const team = this.store.team;
      const agents = team !== undefined && team.agents !== undefined ? team.agents : [];
      for (let i = 0; i < agents.length; i += 1) {
        if (agents[i].id === this.chatId && agents[i].sessions.length > 0) {
          return agents[i].sessions[agents[i].sessions.length - 1];
        }
      }
    }
    return '';
  }

  /**
   * 新消息发到哪一段（RN `Chat.tsx:706-712` 的 `sendSessionId`）：语义在
   * `data/NewPart.ets:sendPart`。本会话刚换出的段先作废判定（换聊 / 页面已显示 / 已被归档），
   * 然后把 started / 页面段 / Bot 当前段交进去算落点。
   */
  private sendSessionId(): string {
    const key = this.chatKey();
    const bot = this.kind === 'bot' ? findBot(this.store.team, this.chatId) : undefined;
    const botSid = bot !== undefined ? bot.sessionId : undefined;
    const parts = bot !== undefined ? bot.parts : undefined;
    if (this.startedPartKey.length > 0 && (this.startedPartKey !== key
      || this.sessionId === this.startedPartSid
      || pageArchived(this.startedPartSid, botSid, parts))) {
      this.startedPartKey = '';
      this.startedPartSid = '';
    }
    const input = new SendPartInput();
    input.started = this.startedPartKey.length > 0 ? this.startedPartSid : undefined;
    input.shown = this.sessionId.length > 0 ? this.sessionId : undefined;
    input.current = botSid;
    input.parts = parts;
    input.fallback = this.sessionIdOf();
    return sendPart(input);
  }

  /**
   * `/new-part` 指令（v0.4.15，RN `Chat.tsx:765-791` 的 `command`）：
   * 先由 `data/NewPart.ets:newPartCommand` 判定（群聊 / 附件 / 参数 / 浏览器 → 拒绝并保留草稿）；
   * `run` 时向 host 发 `new-part`，成功后记下新段并立刻补读。
   */
  private command(text: string, attachments: number): ComposerCommand {
    const request = new NewPartRequest();
    request.chat = this.kind === 'room' ? 'group' : (this.kind === 'agent' ? 'agent' : 'bot');
    request.attachments = attachments;
    request.allowed = canCallEndpoint('new-part', 'harmony');
    const parsed = newPartCommand(text, request);
    if (parsed.kind === 'none') {
      return commandNone();
    }
    const key = this.chatKey();
    if (parsed.kind === 'refuse') {
      this.commandError = newPartRefusalText(parsed.message);
      this.commandErrorKey = key;
      return commandKept();
    }
    const bot = this.kind === 'bot' ? findBot(this.store.team, this.chatId) : undefined;
    if (bot === undefined || this.startingPart.has(key)) {
      return commandKept();
    }
    this.startingPart.add(key);
    this.commandError = '';
    this.commandErrorKey = '';
    const current = this.sendSessionId();
    return commandRun(this.runNewPart(key, bot.id, current));
  }

  /** `new-part` 请求（RN `Chat.tsx:776-789`）：成功记新段、补读团队与页面；失败给可见文案。 */
  private async runNewPart(key: string, botId: string, current: string): Promise<boolean> {
    try {
      const started = await this.store.chat.newPart(botId, current);
      if (started.length > 0 && key === this.chatKey()) {
        this.startedPartKey = key;
        this.startedPartSid = started;
      }
      this.store.refresh();
      if (key === this.chatKey()) {
        void this.refresh(this.generation);
      }
      return true;
    } catch (failure) {
      const code = failure instanceof ApiError ? failure.code : '';
      if (code !== 'unlock/canceled' && key === this.chatKey()) {
        this.commandError = failure instanceof Error ? failure.message : '换段失败';
        this.commandErrorKey = key;
      }
      return false;
    } finally {
      this.startingPart.delete(key);
    }
  }

  /** RN `Chat.tsx:101-107`：读戳在读**开始**时落章，缓存页与晚到页都不能退休已确认的发送。 */
  private async readChat(kind: string, id: string, cursor: Object | undefined): Promise<ChatPageModel> {
    const read = ++lastRead;
    const page = await this.store.loadChat(kind, id, cursor);
    page.read = read;
    return page;
  }

  /**
   * RN `Chat.tsx:214-297` 的 `refresh`：一次一代号、一读一缓冲；读到的页与旧页
   * 行键合并（keepSame），再对 outbox 做漏页扫描（checkOutboxHistory）与渲染对账。
   */
  private async refresh(gen: number): Promise<void> {
    if (this.chatId.length === 0 || this.generation !== gen) {
      return;
    }
    if (this.reading) {
      this.again = true;
      return;
    }
    this.reading = true;
    try {
      const next = await this.readChat(this.kind, this.chatId, undefined);
      if (this.generation === gen) {
        // D-112：历史 epoch（RN `Chat.tsx:241-252` 的 createChatHistory/refreshChatHistory）。
        // head 变了 = 已加载的窗口作废（换 session / 群翻到新的 part）：`older` 必须清空，
        // 翻页游标也要跟着换。否则老行会和新页里的同一行一起渲染（消息重复）。
        const nextHead = historyHead(this.kind, next);
        const headChanged = this.historyEpoch !== undefined && nextHead !== undefined
          && this.historyEpoch !== nextHead;
        if (headChanged) {
          this.older = [];
          this.olderQueue = [];
          this.loadingOlder = false;
          this.olderCursor = next.cursor;
          this.olderExhausted = false;
        } else if (this.olderCursor === undefined && !this.olderExhausted) {
          // RN `refreshChatHistory` 只在没记过游标时落章：刷新不能覆盖翻页游标。
          this.olderCursor = next.cursor;
        }
        this.historyEpoch = nextHead;
        let merged = next.items;
        if (this.pageLoaded && this.pageSid === next.sessionId) {
          merged = keepSame(this.pageItems, next.items);
          // T023：尾部必达——一次空/短页不能把已显示的尾巴吞掉（分页边界/缓存回退）。
          if (next.items.length === 0 && this.pageItems.length > 0) {
            merged = this.pageItems;
          }
        }
        this.pageSid = next.sessionId;
        const wasLoaded = this.pageLoaded;
        this.setPageItems(merged);
        this.cursor = next.cursor;
        this.pageRead = next.read;
        if (next.sessionId !== undefined) {
          this.sessionId = next.sessionId;
        }
        // v0.4.15（RN `Chat.tsx:553-557`）：这一页是「已被归档的旧段」（Bot 已在别处换段，
        // 例如 Bot 详情 / 抽屉 / 电脑端）时立刻补读一次，把页面切到新段。只在边沿触发。
        const bot = this.kind === 'bot' ? findBot(this.store.team, this.chatId) : undefined;
        const archivedNow = pageArchived(next.sessionId, bot !== undefined ? bot.sessionId : undefined,
          bot !== undefined ? bot.parts : undefined);
        if (archivedNow !== this.pageArchivedFlag) {
          this.pageArchivedFlag = archivedNow;
          if (archivedNow) {
            this.again = true;
          }
        }
        this.ensureStreamStore();
        this.errorCode = '';
        this.loading = false;
        this.pageLoaded = true;
        this.saveWindow();
        if (!wasLoaded) {
          this.scrollToBottom();
        }
        // 漏页扫描：一次确认可能只意味着「已排队」，逐页回看直到发送基线
        //（RN `Chat.tsx:269-284`）。
        const key = this.chatKey();
        const pending = outboxOf(key);
        if (pending.length > 0) {
          const window = pageWindowOf(this.kind, this.pageModel());
          const missed = await this.checkOutboxHistory.check(pending, window, next.cursor,
            async (probe: HistoryCursor): Promise<HistoryPage | undefined> => {
              try {
                const olderPage = await this.readChat(this.kind, this.chatId, probe as Object);
                if (this.generation !== gen || olderPage.sessionId !== next.sessionId) {
                  return undefined;
                }
                const page = new HistoryPage();
                page.items = olderPage.items;
                page.cursor = olderPage.cursor;
                return page;
              } catch (error) {
                return undefined;
              }
            });
          if (missed !== undefined && this.generation === gen) {
            const missedItems = missed.items;
            const missedWindow = missed.window;
            setOutbox(key, (list: Outgoing[]): Outgoing[] => {
              const next = reconcileOutbox(list, missedItems, missedWindow, true);
              // 回显退休的行顺带清附件（RN `Chat.tsx:280` 的 `cleanupSettled`）。
              cleanupSettled(list, next);
              return next;
            });
          }
        }
        // 渲染路径对账：最新页吃掉的发送立刻下岗（RN `visiblePending`）。
        this.syncPending();
        this.keepChatDrafts();
      }
    } catch (failure) {
      if (this.generation !== gen) {
        return;
      }
      const code = failure instanceof ApiError ? failure.code : '';
      // 掉线是链路状态，不是这条会话的；重连后的轮询会补读。
      if (code !== 'link/offline') {
        const message = failure instanceof Error ? failure.message : 'error';
        if (!this.pageLoaded) {
          this.errorCode = message;
        } else {
          this.fileError = message;
        }
      }
    } finally {
      this.reading = false;
      this.loading = false;
      if (this.again) {
        this.again = false;
        this.refresh(this.generation);
      }
    }
  }

  /** 页面状态 → 对账用的页模型（`pageWindowOf` 读 head/read/cursor）。 */
  private pageModel(): ChatPageModel {
    const page = new ChatPageModel();
    page.sessionId = this.sessionId;
    page.items = this.pageItems;
    page.cursor = this.cursor;
    page.read = this.pageRead;
    return page;
  }

  private setPageItems(list: ChatItem[]): void {
    this.pageItems = list;
    this.rebuildItems();
  }

  /** T023：把当前会话的已加载窗口写进缓存（切走再回来不丢 older/cursor）。 */
  private saveWindow(): void {
    const key = this.chatKey();
    if (key.length === 0) {
      return;
    }
    const window = new ChatWindowCache();
    if (this.older.length > WINDOW_OLDER_ROWS) {
      // 后台窗口的翻页历史超预算：整段丢掉，游标退回最新页（当作缓存未命中）。
      // 见 `WINDOW_OLDER_ROWS`：半截裁剪会留下再也读不到的空洞。
      window.older = [];
      window.olderQueue = [];
      window.olderCursor = this.cursor;
      window.olderExhausted = false;
    } else {
      window.older = this.older;
      window.olderCursor = this.olderCursor;
      window.olderQueue = this.olderQueue;
      window.olderExhausted = this.olderExhausted;
    }
    window.pageItems = this.pageItems;
    window.cursor = this.cursor;
    window.historyEpoch = this.historyEpoch;
    window.sessionId = this.sessionId;
    window.pageRead = this.pageRead;
    window.pageLoaded = this.pageLoaded;
    saveChatWindow(key, window);
  }

  private rebuildItems(): void {
    // D-112：按「服务端行身份」去重。older 与最新页在分页边界上可能重叠，loadOlder 也可能
    // 重复读到同一段；折叠掉重复行，避免同一条消息渲染两遍（同一条消息真的发了两遍时
    // seq/id 不同，仍然各渲染一次）。
    this.items = dedupeChatItems(this.older.concat(this.pageItems));
    this.rowKeys = keysOf(this.items);
    this.dataSource.setItems(this.items);
    this.markChatSeen();
  }

  /**
   * RN `Chat.tsx:532-541`：会话在焦点且有新消息时把「已读时间」推进到最新一条。
   * 上游是 `markSeen(hostId, id, latestAt)`，未读判定在 `data/Seen.ets`。
   * ArkTS 无导航焦点 API：页面存活即视为打开（离开页面时由 aboutToDisappear 收尾）。
   */
  private markChatSeen(): void {
    const hostId = this.store.hostDeviceId();
    if (hostId.length === 0 || this.chatId.length === 0) {
      return;
    }
    let latest = 0;
    const team = this.store.team;
    if (team !== undefined) {
      if (this.kind === 'room') {
        const rooms = team.rooms === undefined ? [] : team.rooms;
        for (let i = 0; i < rooms.length; i += 1) {
          const lastAt = rooms[i].lastAt;
          if (rooms[i].id === this.chatId && lastAt !== undefined && lastAt > latest) {
            latest = lastAt;
          }
        }
      } else {
        for (let i = 0; i < team.bots.length; i += 1) {
          const lastAt = team.bots[i].lastAt;
          if (team.bots[i].id === this.chatId && lastAt !== undefined && lastAt > latest) {
            latest = lastAt;
          }
        }
      }
    }
    for (let i = 0; i < this.items.length; i += 1) {
      const time = this.items[i].time;
      if (time !== undefined && time > latest) {
        latest = time;
      }
    }
    if (latest > 0) {
      void markSeen(hostId, this.chatId, latest);
    }
  }

  /**
   * RN `Chat.tsx:744-756`：最新页回显吃掉的发送立刻从 outbox 退休；
   * 对账只在最新页上做（不含 older），与 RN 的 `visiblePending` 同口径。
   */
  private syncPending(): void {
    if (!this.pageLoaded) {
      return;
    }
    const key = this.chatKey();
    const pending = outboxOf(key);
    if (pending.length === 0) {
      return;
    }
    const visible = reconcileOutbox(pending, this.pageItems, pageWindowOf(this.kind, this.pageModel()));
    if (visible !== pending) {
      // 退休的行清附件（RN `Chat.tsx:748-756` 的 `cleanupSettled` effect）：沙箱
      // 预览图随行退休释放；中途别家已改 list 就不动（RN 的 `list !== pending` 守卫）。
      setOutbox(key, (list: Outgoing[]): Outgoing[] => {
        if (list !== pending) {
          return list;
        }
        cleanupSettled(list, visible);
        return visible;
      });
    }
  }

  /**
   * RN `Chat.tsx:343-363` 的 `loadMore`：向上翻到头再读一页更早的；
   * `older` 与最新页分开存，refresh 不冲掉它。
   *
   * D-119 分页加载（走查反馈「点了加载更早，消息出来很慢」）：host 一页往往是一整个
   * part，一次全铺进 List 会让 LazyForEach 重排几十上百行、主线程卡住。所以：
   * 1. 队列里还有已取回未露出的 → **只露一批**，不发 RPC（近即时）；
   * 2. 队列空了才发一次 RPC，取回后**先露最近的一批**（紧挨当前可见内容的那批），
   *    其余继续排队，用户继续上滑再露更早的；
   * 3. 队列空且游标也空（`hasOlder()` 为假）→ 顶部「加载更早」消失，到此为止。
   */
  private async loadOlder(force: boolean = false): Promise<void> {
    if (this.loadingOlder || this.chatId.length === 0) {
      return;
    }
    // v0.4.15（RN `Chat.tsx:1121`）：空的新段保持为空，自动滚到顶不把上一段填进来 ——
    // 要点顶部「加载更早」才读（`loadEarlierBar`，传 force=true）。
    if (!force && this.pageItems.length === 0 && this.older.length === 0) {
      return;
    }
    // 1. 队列先露一批：不发 RPC，出图即时。
    if (this.olderQueue.length > 0) {
      this.revealOlderChunk();
      return;
    }
    if (this.olderCursor === undefined || this.olderExhausted) {
      return;
    }
    this.loadingOlder = true;
    const chat = this.chatId;
    try {
      // D-112：只认翻页游标（`olderCursor`），它由 `loadOlder` 自己推进，
      // 刷新不会把它复位 —— 否则每轮都重读同一段，`older` 里叠出重复行。
      //
      // 空段（换段后还没说话的 part）在 host 那边是一页空数组 + 游标退一段
      // （`parts.js:partPage` 的 `index > 0 ? {part: index - 1} : null`）。只读一次会
      // 「点了没反应」，得连点好几下才见到消息 —— 这里连着读到有内容或到顶为止
      // （`OLDER_HOP_LIMIT` 兜底，避免病态数据下一直空转到超时）。
      let hops = 0;
      while (this.olderQueue.length === 0 && this.olderCursor !== undefined
        && hops < OLDER_HOP_LIMIT && this.chatId === chat) {
        const requested: Object | undefined = this.olderCursor;
        const page: ChatPageModel = await this.readChat(this.kind, this.chatId, requested);
        hops += 1;
        this.olderCursor = page.cursor;
        if (page.items.length > 0) {
          // 取回的一页按时间序（旧 → 新）整页入队；露出从队尾取。
          this.olderQueue = page.items.concat(this.olderQueue);
          break;
        }
        if (this.olderCursor === undefined || sameCursor(requested, this.olderCursor)) {
          break;
        }
      }
      this.loadingOlder = false;
      if (this.chatId !== chat) {
        return;
      }
      if (this.olderQueue.length > 0) {
        this.revealOlderChunk();
      } else {
        // 读到顶（或游标原地打转）：记「到底」，`hasOlder()` 随即为假、按钮消失；
        // 刷新也不再把它落章回最新页游标（否则「加载更早」会反复冒出来）。
        this.olderExhausted = true;
        this.saveWindow();
      }
    } catch (failure) {
      // H-14：上翻失败不再静默吞掉，转成输入框上方的一行提示（行内兜底，不白屏）。
      this.fileError = failure instanceof Error ? failure.message : '加载更早消息失败';
      this.loadingOlder = false;
    }
  }

  /**
   * 从 `olderQueue` 队尾取一批（离当前可见消息最近的更早消息）插到 `older` 前面，
   * 重建列表并把视口锚回原来那条消息（RN `maintainVisibleContentPosition`）。
   */
  private revealOlderChunk(): void {
    const total = this.olderQueue.length;
    if (total === 0) {
      return;
    }
    const take = total > OLDER_CHUNK ? OLDER_CHUNK : total;
    const from = total - take;
    const chunk = this.olderQueue.slice(from);
    this.olderQueue = this.olderQueue.slice(0, from);
    const anchor = this.topVisibleKey();
    this.older = chunk.concat(this.older);
    this.rebuildItems();
    this.saveWindow();
    this.restoreAnchor(anchor);
    // 内容还不足一屏（露完仍在列表底部）：接着露，别让用户对着半屏空白往上拖。
    setTimeout(() => {
      if (this.olderQueue.length > 0 && this.scroller.isAtEnd()) {
        this.revealOlderChunk();
      }
    }, 48);
  }

  /** 当前视口最上面那条消息的行键（露出更早消息前后用来锚住视口）。 */
  private topVisibleKey(): string {
    const index = this.firstVisibleIndex;
    const item = index >= 0 && index < this.rowKeys.length ? this.rowKeys[index] : '';
    return item;
  }

  /**
   * 把视口锚回 `key` 那一条（露出更早消息后内容整体下移，不锚会「跳」到老消息）。
   * LazyForEach 的新数据要下一帧才就位，所以延一帧再滚。
   */
  private restoreAnchor(key: string): void {
    if (key.length === 0) {
      return;
    }
    setTimeout(() => {
      const index = this.rowKeys.indexOf(key);
      if (index < 0) {
        return;
      }
      try {
        this.scroller.scrollToIndex(index + this.topRowCount(), false, ScrollAlign.START);
      } catch (error) {
        // 行还在懒加载窗口外：这次不锚，用户继续上滑时再对。
      }
    }, 16);
  }

  private clearStickTimers(): void {
    for (let i = 0; i < this.stickTimers.length; i += 1) {
      clearTimeout(this.stickTimers[i]);
    }
    this.stickTimers = [];
  }

  /**
   * 贴底（D-104）：进入窗口内多次 `scrollEdge(Bottom)`。
   *
   * 只滚一次不够 —— `LazyForEach` 的行是边滚边测量的，第一次滚到的「底部」只是当时已测量
   * 部分的底部；连续几次才能覆盖「长历史 + 图片/markdown 逐行撑高」的加载过程。
   * 约 0.9s 后停止，把滚动控制权交还用户。
   */
  private scrollToBottom(): void {
    this.stickBottom = true;
    this.clearStickTimers();
    const delays: number[] = [0, 50, 150, 300, 600];
    for (let i = 0; i < delays.length; i += 1) {
      this.stickTimers.push(setTimeout(() => {
        if (!this.stickBottom) {
          return;
        }
        this.scroller.scrollEdge(Edge.Bottom);
      }, delays[i]));
    }
    this.stickTimers.push(setTimeout(() => {
      this.stickBottom = false;
      this.clearStickTimers();
    }, 900));
  }

  // ------------------------------------------------------------ feed（Chat.tsx:551-582）

  private onFeedEvent(event: string, data: Object): void {
    // 流式通道全事件先喂（'stream' 累积、'hello' 清空），与页面无关。
    feedStreamingStores(event, streamingFrameOf(data));
    // T023：feed hello = 电脑端重连/换机——本地敏感草稿全部作废
    // （RN `Chat.tsx:391-395` 的 `wipeAll()`）。
    if (event === 'hello') {
      this.wipeRegistry.wipeAll();
    }
    if (event === 'revision' || event === 'live') {
      // TeamStore 收到这两个事件会自行 poll；team 是 @Trace，
      // computedActivityTarget / chatCardsSig 会随之重算——不需要读会话。
      return;
    }
    if (event === 'room') {
      if (this.kind === 'room') {
        const roomId = at(asRecord(data), 'roomId');
        if (typeof roomId === 'string' && roomId === this.chatId) {
          this.refresh(this.generation);
        }
      }
      return;
    }
    if (event === 'message') {
      this.onFeedMessage(data);
    }
  }

  /**
   * RN `Chat.tsx:564-580`：落盘消息先按 seq 去重追加（发送挂着时不吃 user 回声，
   * 回声随 refresh 与发送基线对齐），随后 refresh 兜底。
   */
  private onFeedMessage(data: Object): void {
    const sid = this.sessionIdOf();
    if (sid.length === 0) {
      return;
    }
    const payload = asRecord(data);
    const sessionId = at(payload, 'sessionId');
    if (typeof sessionId !== 'string' || sessionId !== sid) {
      return;
    }
    const rawItem = at(payload, 'item');
    if (rawItem !== undefined) {
      const item = parseChatItem(rawItem);
      if (item.kind !== 'user' || outboxOf(this.chatKey()).length === 0) {
        let exists = false;
        if (item.seq !== undefined) {
          for (let i = 0; i < this.pageItems.length; i += 1) {
            if (this.pageItems[i].seq !== undefined && this.pageItems[i].seq === item.seq) {
              exists = true;
              break;
            }
          }
        }
        if (!exists) {
          this.setPageItems(this.pageItems.concat([item]));
          this.scrollToBottom();
        }
      }
    }
    this.refresh(this.generation);
  }

  // ------------------------------------------------------------ 流式通道（Chat.tsx:367-371）

  /** 订阅当前会话的流式 store；切会话 / sessionId 更新时换绑。 */
  private ensureStreamStore(): void {
    const sid = this.sessionIdOf();
    if (sid === this.streamStoreSid) {
      return;
    }
    if (this.unsubscribeStreamText !== undefined) {
      this.unsubscribeStreamText();
      this.unsubscribeStreamText = undefined;
    }
    if (this.unsubscribeStreamActive !== undefined) {
      this.unsubscribeStreamActive();
      this.unsubscribeStreamActive = undefined;
    }
    this.streamStoreSid = sid;
    if (sid.length === 0) {
      this.streamStore = undefined;
      this.streamText = '';
      this.streamActive = false;
      return;
    }
    const store = streamingStoreFor(sid);
    this.streamStore = store;
    this.streamText = store.getSnapshot();
    this.streamActive = store.getActive();
    this.streamPinned = false;
    this.unsubscribeStreamText = store.subscribeText(() => {
      if (this.streamStore !== undefined) {
        this.streamText = this.streamStore.getSnapshot();
        // 流式气泡在长高：钉在底部时跟着滚（RN `autoscrollToTopThreshold`）。
        this.followStream();
      }
    });
    this.unsubscribeStreamActive = store.subscribeActive(() => {
      if (this.streamStore !== undefined) {
        const active = this.streamStore.getActive();
        if (active && !this.streamActive) {
          // 新的一段流开始：此刻用户在底部附近才跟随，上翻阅读时不打扰。
          this.streamPinned = this.nearEnd || this.stickBottom;
        }
        this.streamActive = active;
        // 流结束时 store 只通知 active 通道、文本通道不响（RN 靠行被移除兜底）：
        // 这里把文本快照一起同步，否则上一段的流式气泡会一直挂着，和落盘行叠成两份。
        this.streamText = this.streamStore.getSnapshot();
        if (!active) {
          this.streamPinned = false;
        }
      }
    });
  }

  /** 流式行是否渲染（RN `buildChatRows(…, streamActive)` + `StreamingRow` 的 `text === '' → null`）。 */
  private streamRowVisible(): boolean {
    return this.streamActive && this.streamText.length > 0;
  }

  /**
   * 流式气泡增长时把列表钉在底部（RN `maintainVisibleContentPosition.autoscrollToTopThreshold: 60`）：
   * 只在 `streamPinned`（流开始时用户就在底部，且之后没往上翻）时跟随；
   * 80ms 节流 —— token 速率可能很高，不必每个 token 都滚一次。
   */
  private followStream(): void {
    if (this.streamFollowTimer >= 0) {
      return;
    }
    this.streamFollowTimer = setTimeout(() => {
      this.streamFollowTimer = -1;
      if (this.streamRowVisible() && this.streamPinned) {
        this.scroller.scrollEdge(Edge.Bottom);
      }
    }, STREAM_FOLLOW_MS);
  }

  /** 流式打字气泡的临时行（RN `StreamingRow` 的 `{ kind: 'bot', text }`）。 */
  private streamBubble(): ChatItem {
    const bubble = new ChatItem();
    bubble.kind = 'bot';
    bubble.text = this.streamText;
    return bubble;
  }

  // ------------------------------------------------------------ 能力位与上限（Chat.tsx:592-596）

  /** `send-images`：能发图片。 */
  @Computed
  get canAttachImages(): boolean {
    return capHas(this.store.hello, 'send-images');
  }

  /** `stage-file` / `send-files` / `stage-upload-chunks` 任一即可发文件。 */
  @Computed
  get canAttachFiles(): boolean {
    return capHas(this.store.hello, 'stage-file') || capHas(this.store.hello, 'send-files')
      || capHas(this.store.hello, 'stage-upload-chunks');
  }

  /** `stage-upload-chunks`：预暂存走分块二进制 RPC，否则旧主机整段 base64。 */
  @Computed
  get canChunkUpload(): boolean {
    return capHas(this.store.hello, 'stage-upload-chunks');
  }

  /** host 给的图片上限（`team.imageLimits`）；没给回退 Composer 的 16 MB 默认。 */
  @Computed
  get maxImageBytes(): number {
    const team = this.store.team;
    const limits = team !== undefined ? team.imageLimits : undefined;
    return limits !== undefined && limits.maxImageBytes !== undefined
      ? limits.maxImageBytes : DEFAULT_MAX_IMAGE_BYTES;
  }

  /** host 给的文件上限；没给回退 64 MB 默认。 */
  @Computed
  get maxFileBytes(): number {
    const team = this.store.team;
    const limits = team !== undefined ? team.imageLimits : undefined;
    return limits !== undefined && limits.maxFileBytes !== undefined
      ? limits.maxFileBytes : DEFAULT_MAX_FILE_BYTES;
  }

  // ------------------------------------------------------------ 发送链（Chat.tsx:602-734）

  /**
   * 发送（RN `Chat.tsx:692-715`）：乐观行立刻上屏（outbox），附件是 Composer 移交的
   * 预暂存草稿（`DraftAttachment`：staged id 已有或在途，deliver 复用/等它/续传）；
   * 行留在 outbox 直到会话回显它。
   */
  private send(text: string, attachments: DraftAttachment[]): void {
    const key = this.chatKey();
    const localId = nextLocalId();
    const optimistic = new ChatItem();
    optimistic.kind = 'user';
    optimistic.text = text;
    optimistic.local = true;
    optimistic.failed = false;
    optimistic.localId = localId;
    optimistic.time = Date.now();
    // 乐观行只放本机立刻可显示的（RN `localImages` / `fileRefs`）：图片给本地预览
    // URI（staged id 此时还查不到 `image` 端点），文件给惰性 chip（name + bytes）；
    // 真正的附件引用在 deliver 里换成 staged id，等回显行带正式附件落地。
    const photos: ChatImageRef[] = [];
    const files: ChatFileRef[] = [];
    for (let i = 0; i < attachments.length; i += 1) {
      const att = attachments[i];
      if (att.item.kind === ATTACHMENT_KIND_IMAGE && att.item.previewUri.length > 0) {
        const ref = new ChatImageRef();
        ref.name = att.item.name;
        ref.mime = att.item.mediaType;
        ref.local = att.item.previewUri;
        photos.push(ref);
      } else if (att.item.kind === ATTACHMENT_KIND_FILE) {
        const ref = new ChatFileRef();
        ref.name = att.item.name;
        ref.bytes = att.item.size;
        files.push(ref);
      }
    }
    if (photos.length > 0) {
      optimistic.photos = photos;
    }
    if (files.length > 0) {
      optimistic.files = files;
    }
    const entry = new Outgoing();
    entry.item = optimistic;
    entry.attachments = attachments;
    // v0.4.15（RN `Chat.tsx:737`）：落点由 `sendPart` 算 —— 刚换出的新段 / Bot 当前段 / 页面段。
    entry.sessionId = this.sendSessionId();
    this.commandError = '';
    this.commandErrorKey = '';
    if (this.kind === 'agent') {
      entry.agentId = this.chatId;
    }
    setOutbox(key, (list: Outgoing[]): Outgoing[] => list.concat([entry]));
    // 新行排好后把最新消息带进视野（RN `Chat.tsx:713`）。
    this.scrollToBottom();
    this.deliver(key, entry);
  }

  /**
   * 投递（RN `Chat.tsx:602-689`）：附件先复用 Composer 预暂存的 staged id（在途就
   * 等它，两者都没有就全新 `uploadAttachment`）→（Agent 落点）→ 首试记基线 →
   * `send`（requestId = localId 幂等）→ 确认戳 confirmedAfter = lastRead。
   * 带附件的发送按主机串行（`queueStagedSend`）：host 对同主机的并发上传没有隔离
   * 保证，两条消息同时传可能踩 `bot/conflict` 的续传偏移。
   * 失败：行还在 outbox 才标 failed；`bot/stale` 顺带清 staged 句柄（重试走全新上传）。
   */
  private async deliver(key: string, entry: Outgoing): Promise<void> {
    const localId = entry.item.localId !== undefined ? entry.item.localId : '';
    if (localId.length === 0) {
      return;
    }
    this.markOutbox(key, localId, false);
    const sendMessage = async (): Promise<void> => {
      const images: string[] = [];
      const files: string[] = [];
      for (let i = 0; i < entry.attachments.length; i += 1) {
        const att = entry.attachments[i];
        const handle = att.handle;
        let stagedId = handle.stagedId !== undefined ? handle.stagedId : att.stagedId;
        const inflight = handle.promise !== undefined ? handle.promise : att.promise;
        if (stagedId === undefined && inflight !== undefined) {
          try {
            const staged = await inflight;
            stagedId = staged.id;
            handle.stagedId = stagedId;
            att.stagedId = stagedId;
          } catch (error) {
            // 在途预传已失败：落到下面的全新上传。
          }
        }
        if (stagedId === undefined) {
          const abort = new LinkAbortSignal();
          handle.abort = abort;
          handle.uploadId = undefined;
          const options = new UploadOptions();
          options.canChunkUpload = this.canChunkUpload;
          options.signal = abort;
          options.onUploadId = (uploadId: string): void => {
            handle.uploadId = uploadId;
            att.uploadId = uploadId;
          };
          const uploaded = await this.store.files.uploadAttachment(att.item, options);
          stagedId = uploaded.id;
          handle.stagedId = stagedId;
          handle.uploadId = undefined;
          att.stagedId = stagedId;
          att.uploadId = undefined;
        }
        if (att.item.kind === ATTACHMENT_KIND_IMAGE) {
          images.push(stagedId);
        } else {
          files.push(stagedId);
        }
      }
      // Agent 落点：entry 自带 sessionId 优先，没有就新建一个会话（RN `Chat.tsx:645`）。
      let target = entry.sessionId;
      if (target.length === 0 && entry.agentId.length > 0) {
        target = await this.agentSession();
      }
      // 轮询可能在 send 返回前就带回 host 的副本：首次尝试的基线跨重试保留
      //（RN `Chat.tsx:647-652`）。
      if (entry.attempt === undefined) {
        const before = await this.readChat(this.kind, this.chatId, undefined);
        entry.attempt = sendBaseline(before.items, pageWindowOf(this.kind, before));
      }
      if (this.kind === 'agent') {
        await this.store.sendAgentText(target, entry.item.text ?? '', localId);
      } else {
        await this.store.sendText(this.kind, this.chatId, entry.item.text ?? '', images, files, localId, target);
      }
      this.confirmOutbox(key, localId, lastRead);
      if (this.chatKey() === key) {
        this.refresh(this.generation);
      }
    };
    try {
      if (entry.attachments.length > 0) {
        // 带附件 → 按主机串行；排到的时刻行可能已被回显吃掉，先查再发。
        await queueStagedSend(this.store.hostDeviceId(), async (): Promise<void> => {
          if (!this.outboxHas(key, localId)) {
            return;
          }
          await sendMessage();
        });
      } else {
        await sendMessage();
      }
    } catch (failure) {
      if (!this.outboxHas(key, localId)) {
        return;
      }
      // `bot/stale`：host 侧会话已翻页，staged 产物作废，重试必须全新上传。
      const code = failure instanceof ApiError ? failure.code : '';
      if (code === 'bot/stale') {
        for (let i = 0; i < entry.attachments.length; i += 1) {
          const att = entry.attachments[i];
          att.stagedId = undefined;
          att.promise = undefined;
          att.handle.stagedId = undefined;
          att.handle.promise = undefined;
        }
      }
      this.markOutbox(key, localId, true);
      if (this.chatKey() === key) {
        this.fileError = failure instanceof Error ? failure.message : '发送失败';
      }
    }
  }

  /** Agent 会话的落点（RN `agentSession`：最新 session，没有就新建一个）。 */
  private async agentSession(): Promise<string> {
    if (this.sessionId.length > 0) {
      return this.sessionId;
    }
    const sid = await this.store.createAgentSession(this.chatId);
    this.sessionId = sid;
    return sid;
  }

  private outboxHas(key: string, localId: string): boolean {
    const list = outboxOf(key);
    for (let i = 0; i < list.length; i += 1) {
      if (list[i].item.localId === localId) {
        return true;
      }
    }
    return false;
  }

  private markOutbox(key: string, localId: string, failed: boolean): void {
    setOutbox(key, (list: Outgoing[]): Outgoing[] => {
      let changed = false;
      const next: Outgoing[] = [];
      for (let i = 0; i < list.length; i += 1) {
        const entry = list[i];
        if (entry.item.localId === localId && entry.item.failed !== failed) {
          const clone = new Outgoing();
          clone.item = cloneChatItem(entry.item, failed);
          clone.attachments = entry.attachments;
          clone.sessionId = entry.sessionId;
          clone.agentId = entry.agentId;
          clone.attempt = entry.attempt;
          clone.confirmedAfter = entry.confirmedAfter;
          next.push(clone);
          changed = true;
        } else {
          next.push(entry);
        }
      }
      return changed ? next : list;
    });
  }

  private confirmOutbox(key: string, localId: string, stamp: number): void {
    setOutbox(key, (list: Outgoing[]): Outgoing[] => {
      let changed = false;
      const next: Outgoing[] = [];
      for (let i = 0; i < list.length; i += 1) {
        const entry = list[i];
        if (entry.item.localId === localId && entry.confirmedAfter !== stamp) {
          const clone = new Outgoing();
          clone.item = entry.item;
          clone.attachments = entry.attachments;
          clone.sessionId = entry.sessionId;
          clone.agentId = entry.agentId;
          clone.attempt = entry.attempt;
          clone.confirmedAfter = stamp;
          next.push(clone);
          changed = true;
        } else {
          next.push(entry);
        }
      }
      return changed ? next : list;
    });
  }

  /**
   * 点失败行（RN `Chat.tsx:716-734`）：默认按 localId 找回 entry 重投；
   * `discard = true`（「删除」钮）中止在途上传、`stage-upload-abort` 清 host 侧
   * 暂存、本地清理后把整行从 outbox 移除。
   */
  private retry(item: ChatItem, discard: boolean): void {
    const localId = item.localId;
    if (localId === undefined) {
      return;
    }
    const key = this.chatKey();
    const list = outboxOf(key);
    let entry: Outgoing | undefined = undefined;
    for (let i = 0; i < list.length; i += 1) {
      if (list[i].item.localId === localId) {
        entry = list[i];
        break;
      }
    }
    if (entry === undefined) {
      return;
    }
    if (discard) {
      for (let i = 0; i < entry.attachments.length; i += 1) {
        const att = entry.attachments[i];
        const abort = att.handle.abort !== undefined ? att.handle.abort : att.abort;
        if (abort !== undefined) {
          abort.abort();
        }
        const uploadId = att.handle.uploadId !== undefined ? att.handle.uploadId : att.uploadId;
        const stagedId = att.handle.stagedId !== undefined ? att.handle.stagedId : att.stagedId;
        if (uploadId !== undefined || stagedId !== undefined) {
          const target = new StageUploadAbortParams();
          target.uploadId = uploadId;
          target.id = stagedId;
          void this.store.files.abortStagedAttachment(target);
        }
        const cleanup = att.item.cleanup;
        if (cleanup !== undefined) {
          cleanup();
        }
      }
      setOutbox(key, (entries: Outgoing[]): Outgoing[] => {
        const next: Outgoing[] = [];
        for (let i = 0; i < entries.length; i += 1) {
          if (entries[i] !== entry) {
            next.push(entries[i]);
          }
        }
        return next;
      });
      return;
    }
    this.errorCode = '';
    this.deliver(key, entry);
  }

  // ------------------------------------------------------------ 活动行（Chat.tsx:412-459, 1210-1283）

  /**
   * RN `Chat.tsx:412-438` 的 `activityTarget`：跑着的 Bot + 它在做什么 + 状态字。
   * @Computed 盯住 @Trace 的 store.team，team 落地即重算——等价 RN 的 useMemo 链。
   */
  @Computed
  get computedActivityTarget(): ActivityTarget | undefined {
    const team = this.store.team;
    let doing: WorkBot | string | undefined = undefined;
    let roomWork: WorkRoom[] = [];
    let agentWork: WorkBot | undefined = undefined;
    if (this.kind === 'bot') {
      doing = ownWorkOf(team, this.chatId);
    } else if (this.kind === 'room') {
      const work = team !== undefined && team.work !== undefined ? team.work.rooms.get(this.chatId) : undefined;
      roomWork = work !== undefined ? work : [];
    } else {
      agentWork = team !== undefined && team.work !== undefined ? team.work.agents.get(this.chatId) : undefined;
    }
    const running = doing !== undefined || roomWork.length > 0 || agentWork !== undefined;
    let doingBot: Bot | undefined = undefined;
    if (this.kind === 'bot') {
      doingBot = findBot(team, this.chatId);
    } else if (roomWork.length > 0) {
      doingBot = findBot(team, roomWork[0].botId);
    }
    if (!running || doingBot === undefined) {
      return undefined;
    }
    let doingText = '';
    let doingState = '';
    if (doing !== undefined) {
      doingText = workPhrase(doing);
      doingState = workMarkState(doing);
    } else if (roomWork.length > 0) {
      doingText = `${doingBot.name} · ${workPhrase(roomWork[0])}`;
      doingState = workMarkState(roomWork[0]);
    }
    const target = new ActivityTarget();
    target.bot = doingBot;
    target.doing = doingText;
    target.state = doingState;
    return target;
  }

  /** 目标变了才喂稳定器（签名没变不打断定时器链，对应 RN 的 memo 身份判断）。 */
  @Monitor('computedActivityTarget')
  onActivityTargetChange(): void {
    const target = this.computedActivityTarget;
    const sig = target === undefined ? '' : `${target.bot.id}\u0001${target.doing}\u0001${target.state}`;
    if (sig === this.activitySig) {
      return;
    }
    this.activitySig = sig;
    this.stabilizer.update(target, this.chatKey(), (snapshot: ActivitySnapshot) => {
      this.applyActivity(snapshot);
    });
  }

  /**
   * 稳定器快照 → 页面状态；可见性翻转时透明度做 ACTIVITY_FADE_MS 的过渡
   *（RN `Chat.tsx:443-459` 的 Animated.timing；换会话直接跳变）。
   */
  private applyActivity(snapshot: ActivitySnapshot): void {
    const targetOpacity = snapshot.visible ? 1 : 0;
    const key = this.chatKey();
    if (this.lastOpacityChatKey !== key) {
      this.lastOpacityChatKey = key;
      this.activityOpacity = targetOpacity;
    } else if (this.activityOpacity !== targetOpacity) {
      this.getUIContext().animateTo({ duration: ACTIVITY_FADE_MS }, () => {
        this.activityOpacity = targetOpacity;
      });
    }
    this.activityEntry = snapshot.entry;
    this.activityVisible = snapshot.visible;
  }

  // ------------------------------------------------------------ 卡片草稿（Chat.tsx:862-868）

  /** 会话内问题/视图的签名：team 或 sessionId 变了就重算，驱动草稿清理与流式换绑。 */
  @Computed
  get chatCardsSig(): string {
    const team = this.store.team;
    const room = this.kind === 'room' ? findRoom(team, this.chatId) : undefined;
    const sid = this.sessionIdOf();
    const questions = questionsForChat(team, room, sid);
    const views = viewsForChat(team, room, sid);
    let qSig = '';
    for (let i = 0; i < questions.length; i += 1) {
      qSig += `${questions[i].sessionId}:${questions[i].question.id},`;
    }
    let vSig = '';
    for (let i = 0; i < views.length; i += 1) {
      vSig += `${views[i].sessionId}:${views[i].view.id},`;
    }
    return `${this.chatKey()}\u0001${sid}\u0001${qSig}\u0001${vSig}`;
  }

  @Monitor('chatCardsSig')
  onChatCardsChange(): void {
    this.ensureStreamStore();
    this.keepChatDrafts();
  }

  /** 答过 / 撤走的卡片把草稿带走，还开着的留下（RN `Chat.tsx:865-868`）。 */
  private keepChatDrafts(): void {
    const team = this.store.team;
    const room = this.kind === 'room' ? findRoom(team, this.chatId) : undefined;
    const sid = this.sessionIdOf();
    const questions = questionsForChat(team, room, sid);
    const views = viewsForChat(team, room, sid);
    const qKeys: string[] = [];
    for (let i = 0; i < questions.length; i += 1) {
      qKeys.push(`question:${questions[i].sessionId}:${questions[i].question.id}`);
    }
    keepDrafts(this.drafts, 'question:', qKeys);
    const vKeys: string[] = [];
    for (let i = 0; i < views.length; i += 1) {
      vKeys.push(`view:${views[i].sessionId}:${views[i].view.id}`);
    }
    keepDrafts(this.drafts, 'view:', vKeys);
  }

  // ------------------------------------------------------------ 尾部待办卡（Chat.tsx:757-860, 901-904）

  /** 退后台即擦净敏感草稿（RN `Chat.tsx:382-395` 的 AppState/visibility 监听）。 */
  @Computed
  get appForeground(): boolean {
    return this.app.appForeground;
  }

  @Monitor('appForeground')
  onAppForegroundChange(): void {
    if (!this.appForeground) {
      this.wipeRegistry.wipeAll();
    }
    BackgroundPolicy.instance.requestLiveRefresh();
  }

  /**
   * 实况信号：工作/等待/activity/inbox 任一变化都会改变这个串。
   * 归约本身是纯函数，这里只负责「何时重算」（800ms 去抖在 service 里）。
   */
  @Computed
  get liveSignal(): string {
    const team = this.store.team;
    const revision = this.store.revision;
    if (team === undefined) {
      return `n|${revision}`;
    }
    const work = team.work;
    const bots = work !== undefined ? work.bots.size : 0;
    const rooms = work !== undefined ? work.rooms.size : 0;
    const agents = work !== undefined ? work.agents.size : 0;
    const inbox = team.inbox !== undefined ? team.inbox.items.length : 0;
    const activity = team.activity !== undefined ? team.activity.size : 0;
    return `${revision}|${bots}|${rooms}|${agents}|${inbox}|${activity}|${this.chatId}`;
  }

  @Monitor('liveSignal')
  onLiveSignalChange(): void {
    BackgroundPolicy.instance.requestLiveRefresh();
  }

  /**
   * team 状态里的 pending 视图拆分（RN `Chat.tsx:757-767`）：行 = 已载消息 +
   * outbox 本机行，倒序（index 0 = 最新，RN 倒置列表口径）后交给 `splitChatViews`
   * 配对出 inline / suppressed / tail 三组。
   */
  @Computed
  get viewSplit(): ViewSplit {
    const all: ChatItem[] = [];
    for (let i = 0; i < this.items.length; i += 1) {
      all.push(this.items[i]);
    }
    for (let i = 0; i < this.pendingItems.length; i += 1) {
      all.push(this.pendingItems[i].item);
    }
    const keys = keysOf(all);
    const rows: SplitRow[] = [];
    for (let i = all.length - 1; i >= 0; i -= 1) {
      const row = new SplitRow();
      row.item = all[i];
      row.key = keys[i];
      rows.push(row);
    }
    const team = this.store.team;
    const room = this.kind === 'room' ? findRoom(team, this.chatId) : undefined;
    return splitChatViews(rows, viewsForChat(team, room, this.sessionIdOf()));
  }

  /**
   * 尾部待办卡（RN `Chat.tsx:785-825` 的 `tailSpecs`）。RN 把 questions/secrets/
   * connectorRequests/mailRequests/learning/btw/browserHold 各写成一段 useMemo
   * （`Chat.tsx:397-428`），这里在同一个 @Computed 里就地重算——盯住 @Trace 的
   * team，同一帧内取值一致。
   */
  @Computed
  get tailCards(): TailCard[] {
    const team = this.store.team;
    const room = this.kind === 'room' ? findRoom(team, this.chatId) : undefined;
    const bot = this.kind === 'bot' ? findBot(team, this.chatId) : undefined;
    const sid = this.sessionIdOf();
    const input = new TailInput();
    input.sessionId = sid;
    if (bot !== undefined) {
      input.botName = bot.name;
      // blocked：直连被卡（未绑 room）才在会话里拦（`mark-state.ts:68` 的
      // `directChatBlock`）；providerName 从 team.models 按 ref 前缀对上。
      if (bot.blocked !== undefined && bot.blocked.roomId === undefined) {
        const blocked = new TailBlocked();
        blocked.bot = bot;
        const models = team !== undefined && team.models !== undefined ? team.models : [];
        for (let i = 0; i < models.length; i += 1) {
          const ref = models[i].ref;
          const slash = ref.indexOf('/');
          const prefix = slash >= 0 ? ref.substring(0, slash) : ref;
          if (prefix === bot.blocked.provider && models[i].providerName.length > 0) {
            blocked.providerName = models[i].providerName;
            break;
          }
        }
        input.blocked = blocked;
      }
      // computerHold：电脑接管（RN `Chat.tsx:789-795`）。
      const holds = team !== undefined && team.computerLive !== undefined
        ? team.computerLive.holds : undefined;
      const rawHold = holds !== undefined ? holds.get(bot.id) : undefined;
      if (rawHold !== undefined && isComputerHandoff(rawHold)) {
        const holdInput = new TailComputerHoldInput();
        holdInput.hold.reason = rawHold.reason;
        holdInput.hold.note = rawHold.note;
        holdInput.botId = bot.id;
        input.computerHold = holdInput;
      }
      // learning：当前会话 Bot 的学习提案（`learning.ts:15` 的 `learningForChat`）。
      if (team !== undefined && team.learning !== undefined) {
        const current = bot.sessionId !== undefined ? bot.sessionId : bot.id;
        if (current === sid) {
          const proposals = team.learning.get(bot.id);
          if (proposals !== undefined) {
            input.learning = proposals;
          }
        }
      }
      if (team !== undefined) {
        // 密钥（#2925：群发的只在私有 Inbox 处理，这里限直连）/
        // 连接器 / 邮件：本 Bot 的 pending 项（RN `Chat.tsx:414-419`）。
        if (team.secretRequests !== undefined) {
          const secrets = team.secretRequests.get(bot.id);
          if (secrets !== undefined) {
            const list: SecretRequest[] = [];
            for (let i = 0; i < secrets.length; i += 1) {
              if (secrets[i].status === 'pending' && secrets[i].roomId === undefined) {
                list.push(secrets[i]);
              }
            }
            input.secrets = list;
          }
        }
        if (team.connectorRequests !== undefined) {
          const requests = team.connectorRequests.get(bot.id);
          if (requests !== undefined) {
            const list: ConnectorRequest[] = [];
            for (let i = 0; i < requests.length; i += 1) {
              if (requests[i].status === 'pending') {
                list.push(requests[i]);
              }
            }
            input.connectorRequests = list;
          }
        }
        if (team.mailRequests !== undefined) {
          const requests = team.mailRequests.get(bot.id);
          if (requests !== undefined) {
            const list: MailRequest[] = [];
            for (let i = 0; i < requests.length; i += 1) {
              if (requests[i].status === 'pending') {
                list.push(requests[i]);
              }
            }
            input.mailRequests = list;
          }
        }
        // 浏览器交接（RN `Chat.tsx:420-424`：带 callId 的 hold 才算）。
        if (team.browserHolds !== undefined) {
          const hold = team.browserHolds.get(bot.id);
          if (hold !== undefined && hold.callId.length > 0) {
            const handoff = new TailBrowserHandoff();
            handoff.callId = hold.callId;
            handoff.reason = hold.reason;
            handoff.note = hold.note;
            input.handoff = handoff;
            input.handoffBotId = bot.id;
          }
        }
        // btw 卡：全局的 + 本会话 part 的（RN `Chat.tsx:425-428`；partId '' = 全局）。
        if (team.btwCards !== undefined) {
          const cards = team.btwCards.get(bot.id);
          if (cards !== undefined) {
            const list: BtwCard[] = [];
            for (let i = 0; i < cards.length; i += 1) {
              if (cards[i].partId === '' || cards[i].partId === sid) {
                list.push(cards[i]);
              }
            }
            input.btw = list;
          }
        }
      }
    }
    // 审批：本会话的 + 本群的（RN `Chat.tsx:405-411`）。
    const approvals = team !== undefined && team.work !== undefined ? team.work.approvals : [];
    const chatApprovals: Approval[] = [];
    for (let i = 0; i < approvals.length; i += 1) {
      const approval = approvals[i];
      if (approval.sessionId === sid ||
        (approval.roomId !== undefined && room !== undefined && approval.roomId === room.id)) {
        chatApprovals.push(approval);
      }
    }
    input.approvals = chatApprovals;
    input.computerAsks = computerAsksForChat(team, bot, room);
    input.questions = questionsForChat(team, room, sid);
    const split = this.viewSplit;
    input.views = split.tail;
    // 跳转提醒：内联视图不贴最新一行时才提醒（RN `Chat.tsx:798-803`）。
    const jumpRows: TailJumpRow[] = [];
    const botName = bot !== undefined ? bot.name : '';
    for (let i = 0; i < split.inline.length; i += 1) {
      const entry = split.inline[i];
      if (entry.rowIndex <= 0) {
        continue;
      }
      const jump = new TailJumpRow();
      jump.rowKey = `msg:${entry.rowKey}`;
      jump.label = viewReminderLabel(botName, entry.view.title);
      jump.viewId = entry.view.id.length > 0 ? entry.view.id : entry.view.callId;
      jump.sessionId = entry.sessionId;
      jumpRows.push(jump);
    }
    input.jumpRows = jumpRows;
    return buildTailCards(input);
  }

  /** 内联配对签名（RN `Chat.tsx:925` 的 `inlineViewSig`）：变了才整体重发行。 */
  @Computed
  get inlineSig(): string {
    const inline = this.viewSplit.inline;
    let sig = '';
    for (let i = 0; i < inline.length; i += 1) {
      sig += `${inline[i].rowKey}:${inline[i].view.id}`;
      if (i < inline.length - 1) {
        sig += '|';
      }
    }
    return sig;
  }

  @Monitor('inlineSig')
  onInlineSigChange(): void {
    // 配对结果变了：整体重发数据源，让对应气泡拿到新的 pendingView 参数
    //（RN 靠 `listExtraData` 里的 inlineViewSig 触发 FlatList 行重绘）。
    this.dataSource.setItems(this.items);
  }

  /** 尾部视图签名：驱动「每个视图 id 只补读一次」（RN `Chat.tsx:770-781`）。 */
  @Computed
  get tailViewsSig(): string {
    const tail = this.viewSplit.tail;
    let sig = '';
    for (let i = 0; i < tail.length; i += 1) {
      const vid = tail[i].view.id.length > 0 ? tail[i].view.id : tail[i].view.callId;
      sig += `${tail[i].sessionId}:${vid},`;
    }
    return sig;
  }

  @Monitor('tailViewsSig')
  onTailViewsChange(): void {
    // team 状态先带来 pending 视图、会话页还没读到它的工具调用行时，每个视图
    // id 只补读一次，让它能回到调用点内联。
    if (!this.pageLoaded || this.viewSplit.tail.length === 0) {
      return;
    }
    let missing = false;
    const tail = this.viewSplit.tail;
    for (let i = 0; i < tail.length; i += 1) {
      const vid = tail[i].view.id.length > 0 ? tail[i].view.id : tail[i].view.callId;
      const key = `${tail[i].sessionId}:${vid}`;
      if (!this.fetchedViewIds.has(key)) {
        this.fetchedViewIds.add(key);
        missing = true;
      }
    }
    if (missing) {
      this.refresh(this.generation);
    }
  }

  /** 尾卡键签名（RN `Chat.tsx:853-860` 的 `prevTailKeysRef` effect 输入）。 */
  @Computed
  get tailKeysSig(): string {
    const cards = this.tailCards;
    let sig = '';
    for (let i = 0; i < cards.length; i += 1) {
      sig += `tail:${cards[i].id}\u0001`;
    }
    return sig;
  }

  @Monitor('tailKeysSig')
  onTailKeysChange(): void {
    const cards = this.tailCards;
    const keys: string[] = [];
    for (let i = 0; i < cards.length; i += 1) {
      keys.push(`tail:${cards[i].id}`);
    }
    // 只有真正新增的尾卡才拉底；offset 贴底按 0（RN offsetRef ≤ 80 才滚），
    // 离开底部给远超阈值的 10000（04 台账：onScrollIndex 近似的换算）。
    const decision = tailScrollDecision(this.prevTailKeys, keys, this.nearEnd ? 0 : 10000, false);
    this.prevTailKeys = decision.next;
    if (!decision.scroll) {
      return;
    }
    setTimeout(() => {
      this.scroller.scrollEdge(Edge.Bottom);
    }, 80);
  }

  /** LazyForEach 第 index 行配对的 pending 视图（RN `inlineByKey.get(row.rawKey)`）。 */
  private pendingViewAt(index: number): PendingViewRef | undefined {
    if (index < 0 || index >= this.rowKeys.length) {
      return undefined;
    }
    const entry = this.viewSplit.inlineByKey.get(this.rowKeys[index]);
    if (entry === undefined) {
      return undefined;
    }
    const ref = new PendingViewRef();
    ref.sessionId = entry.sessionId;
    ref.view = entry.view;
    return ref;
  }

  /**
   * RN `Chat.tsx:1134` 的 `hasOlder`：还能往上读就不显示「已到顶」。
   *
   * D-119 分页：队列里还有已取回未露出的，或翻页游标还没走到底 —— 两者都算「有更早」。
   * 上游把 `pageState.cursor` 换成翻页游标（`loadMore` 里 `cursor: next.cursor`），
   * 所以「读到底」= 游标为 null；我们的翻页游标就是 `olderCursor`。
   */
  private hasOlder(): boolean {
    if (this.olderQueue.length > 0) {
      return true;
    }
    return this.olderCursor !== undefined && !this.olderExhausted;
  }

  /** 顶部「加载更早」行（RN `ListFooterComponent` 的 Pressable）：有更早且不在加载中才显示。 */
  private showLoadEarlier(): boolean {
    return !this.loadingOlder && this.hasOlder();
  }

  /** 列表顶部非消息行（加载中占位 / 加载更早按钮）的行数：跳转与近底判定的偏移。 */
  private topRowCount(): number {
    return (this.loadingOlder ? 1 : 0) + (this.showLoadEarlier() ? 1 : 0);
  }

  /** 输入框上方那行提示（RN `ChatAlertToast` 的 `text`）：文件错误优先，其次指令错误。 */
  private toastText(): string {
    if (this.fileError.length > 0) {
      return this.fileError;
    }
    if (this.commandError.length > 0 && this.commandErrorKey === this.chatKey()) {
      return this.commandError;
    }
    return '';
  }

  /** 列表子项总数（`onScrollIndex` 的近底判定用）。 */
  private listChildCount(): number {
    return this.items.length + this.pendingItems.length + this.tailCards.length +
      this.topRowCount() + (this.streamRowVisible() ? 1 : 0);
  }

  /** 内联视图卡提交 / 关闭成功（RN `Chat.tsx:901-904`）：补读团队与会话。 */
  private handleViewSettled(): void {
    this.store.refresh();
    this.refresh(this.generation);
  }

  /**
   * 跳到某条消息行（RN `Chat.tsx:888-900` 的 `jumpToRowKey`，view-jump 卡携带
   * `msg:` 前缀行键）。本页列表是正向的：剥前缀后在本页行键里定位，再补上顶部
   * `loadingOlder` 占位行的偏移；ArkUI 无 RN 的落点保持/重试链，跳失败静默。
   */
  private jumpToRow(rowKey: string): void {
    if (!rowKey.startsWith('msg:')) {
      return;
    }
    const index = this.rowKeys.indexOf(rowKey.substring(4));
    if (index < 0) {
      return;
    }
    try {
      this.scroller.scrollToIndex(index + this.topRowCount(), true, ScrollAlign.CENTER);
    } catch (error) {
      // 目标行在懒加载窗口外暂不可达：忽略本次跳转，下次 team 刷新再试。
    }
  }

  // ------------------------------------------------------------ 尾卡回调（Chat.tsx:935-947）

  /**
   * 连接器卡「去连接」：mail 不支持手机端连接（`connectors.ts:54`），其余进
   * 连接器设置（RN 还带 `focusId`，路由参数随 D-056 暂不传）。
   */
  private openConnector(connectorId: string): void {
    if (connectorId === 'mail') {
      return;
    }
    this.nav.pushPathByName('SetConnectors', new Object());
  }

  /** blocked 卡的「模型设置」。 */
  private openProviders(): void {
    this.nav.pushPathByName('SetProviders', new Object());
  }

  /** 尾卡上的 Bot 详情入口（RN `onOpenBotDetails`）。 */
  private openBotDetailsFromCard(): void {
    const bot = this.kind === 'bot' ? findBot(this.store.team, this.chatId) : undefined;
    if (bot === undefined) {
      return;
    }
    const arg = new BotDetailArg();
    arg.botId = bot.id;
    this.nav.pushPathByName('BotDetails', arg);
  }

  /** 余额不足的「充值」：拉起系统浏览器开 DeepSeek 充值页（RN `Linking.openURL`）。 */
  private openTopUp(): void {    const ctx = Globals.context;
    if (ctx === undefined) {
      return;
    }
    try {
      const want: Want = { action: 'ohos.want.action.viewData',
        uri: 'https://platform.deepseek.com/top_up' };
      ctx.startAbility(want).catch((): void => undefined);
    } catch (error) {
      // 没有可拉起的应用：静默失败（RN Linking 同样只吞错）。
    }
  }

  // ------------------------------------------------------------ 模型菜单（T028）

  private isReadOnly(): boolean {
    return this.store.hello !== undefined && this.store.hello.readOnly;
  }

  @Builder
  modelMenuOverlay() {
    Column() {
      ModelMenu({
        app: this.app,
        store: this.store,
        botId: this.chatId,
        readOnly: this.isReadOnly(),
        onClose: () => {
          this.modelMenuOpen = false;
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.app.colors().bg)
  }

  // ------------------------------------------------------------ 失败卡（T037）

  /** 当前段未被取代的失败（`currentChatFailure`）：直连 Bot 才出卡，避开 `bot.blocked` 已报的那次。 */
  private chatFailure(): ChatFailure | undefined {
    if (this.kind !== 'bot') {
      return undefined;
    }
    const bot = findBot(this.store.team, this.chatId);
    if (bot === undefined) {
      return undefined;
    }
    const blocked = bot.blocked !== undefined && bot.blocked.roomId === undefined ? bot.blocked : undefined;
    let latestTurn = bot.latestTurn;
    const team = this.store.team;
    if (team !== undefined && team.botTails !== undefined) {
      const tail = team.botTails.get(bot.id);
      if (tail !== undefined && tail.latestTurn !== undefined) {
        latestTurn = tail.latestTurn;
      }
    }
    return currentChatFailure(bot.failures, this.sessionIdOf(), latestTurn, blocked, bot.sessionId);
  }

  private failureProvider(failure: ChatFailure): string {
    const team = this.store.team;
    if (failure.provider.length > 0 && team !== undefined && team.models !== undefined) {
      for (let i = 0; i < team.models.length; i += 1) {
        const ref = team.models[i].ref;
        const slash = ref.indexOf('/');
        const prefix = slash >= 0 ? ref.substring(0, slash) : ref;
        if (prefix === failure.provider && team.models[i].providerName.length > 0) {
          return team.models[i].providerName;
        }
      }
    }
    return failure.provider;
  }

  private failureTitle(failure: ChatFailure): string {
    const bot = findBot(this.store.team, this.chatId);
    const name = bot === undefined ? '' : bot.name;
    const actions = failureCardActions(failure.code, 'harmony');
    return failureText(failure.code, name, this.failureProvider(failure),
      failure.hasStatus ? failure.status : undefined, actions.resume);
  }

  /** 卡片原因行（`cardFailureReasonText`）：仅当上游允许补充原因时非空，已按 180 字截断。 */
  private failureReason(failure: ChatFailure): string {
    return cardFailureReasonText(failure.message, failure.code,
      failure.hasStatus ? failure.status : undefined, this.app.lang);
  }

  private async resumeTurn(): Promise<void> {
    const bot = findBot(this.store.team, this.chatId);
    if (bot === undefined) {
      return;
    }
    const params = new ResumeParams();
    params.botId = bot.id;
    params.sessionId = bot.sessionId !== undefined && bot.sessionId.length > 0 ? bot.sessionId : this.sessionIdOf();
    try {
      await this.store.call<Object>('resume', params);
      this.store.refresh();
    } catch (err) {
      this.fileError = err instanceof Error ? (err as Error).message : '继续失败';
    }
  }

  // ------------------------------------------------------------ 文件（阅读器 / 长文）

  /**
   * 「读取全文」（RN `Chat.tsx:354-360` 的 `readLongMessage` + `openFile`）：
   * - `.docx` → 走 `DocxPreview`（下载整份 → 解压 → 转 Markdown，RN 是 `readFilePreview`）；
   * - 其余 → `file-text` 拿整份正文。
   * 成功才升起阅读器；失败只在输入框上方留一行原因。
   */
  private async readLong(file: ChatFileRef): Promise<void> {
    if (this.readerOpen) {
      return;
    }
    this.readerTitle = file.name;
    this.readerText = '';
    this.readerMarkdown = false;
    this.readerDocument = false;
    this.readerBusy = true;
    this.readerOpen = true;
    this.fileError = '';
    try {
      if (isDocxName(file.name)) {
        const markdown = await this.docxMarkdown(file);
        this.readerMarkdown = true;
        this.readerText = markdown;
      } else {
        const read = await this.store.files.fileText(fileTargetOf(file, this.sessionIdOf()));
        this.readerText = read.text;
        // C-12：非文本（md/markdown/txt）、非 docx 的格式（pdf / office / zip 等）
        // 走 DocumentView（ArkWeb）渲染，而不是纯文本阅读器（与上游 html 文档视图同目的）。
        this.readerDocument = !this.readerIsPlainText(file.name);
      }
      this.readerBusy = false;
    } catch (failure) {
      this.readerOpen = false;
      this.readerBusy = false;
      this.readerText = '';
      this.fileError = failure instanceof Error
        ? (failure as Error).message
        : '这个文件无法在这里读出来';
    }
  }

  /** docx：先按分块协议把整份文件落盘，再解压取正文。 */
  private async docxMarkdown(file: ChatFileRef): Promise<string> {
    const host = this.getUIContext().getHostContext();
    if (host === undefined) {
      throw new Error('缺少应用上下文，读不到附件目录');
    }
    const context: common.Context = host;
    const target = fileTargetOf(file, this.sessionIdOf());
    const params = new FileDownloadParams();
    if (target.sessionId !== undefined) {
      params.sessionId = target.sessionId;
    }
    if (target.attachmentId !== undefined) {
      params.attachmentId = target.attachmentId;
    } else if (target.seq !== undefined) {
      params.seq = target.seq;
      params.index = target.index;
    } else {
      throw new Error('这个附件没有可用的定位信息，没法读取');
    }
    const fetched = await FileFetcher.of(this.store.files, context.filesDir)
      .fetchFile(params, (progress: FetchProgress) => undefined);
    return readDocxMarkdown(fetched.path, context.filesDir);
  }

  /** RN 只在 `.md/.markdown/.txt` 用正文字体，其余按等宽（`Chat.tsx:703`）。 */
  private readerMonospace(): boolean {
    if (this.readerTitle.length === 0) {
      return false;
    }
    return !this.readerIsPlainText(this.readerTitle);
  }

  /** C-12：文本格式（`.md/.markdown/.txt`）走纯文本阅读器；其余非 docx 格式走 DocumentView。 */
  private readerIsPlainText(name: string): boolean {
    return /(\.md|\.markdown|\.txt)$/i.test(name);
  }

  /** 阅读器正文可用宽度：整屏宽 - 左右各 20 的内边距。 */
  private readerWidth(): number {
    let width = 360;
    try {
      const d: display.Display = display.getDefaultDisplaySync();
      width = d.width / d.densityPixels;
    } catch (error) {
      width = 360;
    }
    return Math.max(200, Math.floor(width - 40));
  }

  // ------------------------------------------------------------ 杂项

  private formatTime(ts: number | undefined): string {
    if (ts === undefined) {
      return '';
    }
    const d = new Date(ts);
    const h = String(d.getHours()).padStart(2, '0');
    const m = String(d.getMinutes()).padStart(2, '0');
    return h + ':' + m;
  }

  private formatDate(ts: number | undefined): string {
    if (ts === undefined) {
      return '';
    }
    const d = new Date(ts);
    return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
  }

  private needDateSeparator(index: number): boolean {
    if (index === 0) {
      return true;
    }
    const prev = this.items[index - 1];
    const curr = this.items[index];
    // `LazyForEach` 的 index 来自数据源，而 `this.items` 在切会话时会被立刻换成新数组
    //（`startChat` 里 `setPageItems([])`），两者之间存在一帧不同步窗口：
    // 这一帧里按旧 index 取 `this.items[index]` 会越界拿到 undefined，直接读 `.time`
    // 会抛 TypeError 把进程带崩（切到没有消息的新会话时必现）。这里必须先判空。
    if (prev === undefined || curr === undefined) {
      return false;
    }
    if (prev.time === undefined || curr.time === undefined) {
      return false;
    }
    const prevDay = Math.floor(prev.time / 86400000);
    const currDay = Math.floor(curr.time / 86400000);
    return prevDay !== currDay;
  }

  private heartbeatDisplay(): string {
    const ms = this.store.heartbeatIntervalMs();
    return Math.floor(ms / 1000) + 's';
  }

  /** 侧聊：只读已有进展，不执行任何操作。 */
  private openSide(): void {
    const param = new SideRouteParam();
    param.botId = this.chatId;
    param.sessionId = this.sessionIdOf();
    this.nav.pushPathByName('Side', param);
  }

  /**
   * 会话页标题 → 详情页：对应 RN `ShellB.tsx:227` 的头部胶囊 `onPill`
   *（`navigate('BotDetails', {botId})` / `navigate('GroupDetails', {roomId})`）。
   * Agent 会话（`kind === 'agent'`）在原版里 `onPill` 为 undefined，这里同样不跳。
   */
  private canOpenDetail(): boolean {
    if (this.chatId.length === 0) {
      return false;
    }
    return this.kind === 'bot' || this.kind === 'room';
  }

  private openDetail(): void {
    if (!this.canOpenDetail()) {
      return;
    }
    if (this.kind === 'bot') {
      const arg = new BotDetailArg();
      arg.botId = this.chatId;
      this.nav.pushPathByName('BotDetails', arg);
      return;
    }
    const arg = new GroupDetailArg();
    arg.roomId = this.chatId;
    this.nav.pushPathByName('GroupDetails', arg);
  }

  private resStr(r: Resource): string {
    try {
      const host = this.getUIContext().getHostContext();
      if (host === undefined) {
        return '';
      }
      return host.resourceManager.getStringSync(r.id);
    } catch (e) {
      return '';
    }
  }

  /** 会话对象头像（Pill 里的 24px 圆标）：Bot 取 `bot.avatar`，群取 `room.avatar`。 */
  private pillImage(): string {
    const team = this.store.team;
    if (team === undefined) {
      return '';
    }
    if (this.kind === 'bot') {
      for (let i = 0; i < team.bots.length; i += 1) {
        if (team.bots[i].id === this.chatId) {
          const avatar = team.bots[i].avatar;
          return avatar !== undefined && avatar.image !== undefined ? avatar.image : '';
        }
      }
      return '';
    }
    const rooms = team.rooms !== undefined ? team.rooms : [];
    for (let i = 0; i < rooms.length; i += 1) {
      if (rooms[i].id === this.chatId) {
        const avatar = rooms[i].avatar;
        return avatar !== undefined && avatar.image !== undefined ? avatar.image : '';
      }
    }
    return '';
  }

  /** 会话胶囊里 24px 头像用的角色形状与墨色（`lookOf` 同口径）。 */
  private pillShape(): string {
    const team = this.store.team;
    if (team === undefined) {
      return '';
    }
    if (this.kind === 'bot') {
      for (let i = 0; i < team.bots.length; i += 1) {
        if (team.bots[i].id === this.chatId) {
          return lookShape(team.bots[i].id, storedShape(team.bots[i].avatar));
        }
      }
      return '';
    }
    const rooms = team.rooms !== undefined ? team.rooms : [];
    for (let i = 0; i < rooms.length; i += 1) {
      if (rooms[i].id === this.chatId) {
        return lookShape(rooms[i].id, storedShape(rooms[i].avatar));
      }
    }
    return '';
  }

  private pillColor(): string {
    const team = this.store.team;
    if (team === undefined) {
      return '';
    }
    if (this.kind === 'bot') {
      for (let i = 0; i < team.bots.length; i += 1) {
        if (team.bots[i].id === this.chatId) {
          return lookColor(team.bots[i].id, storedColor(team.bots[i].color));
        }
      }
      return '';
    }
    const rooms = team.rooms !== undefined ? team.rooms : [];
    for (let i = 0; i < rooms.length; i += 1) {
      if (rooms[i].id === this.chatId) {
        return lookColor(rooms[i].id, '');
      }
    }
    return '';
  }

  /** 胶囊头像的标记态（`ShellB.tsx:172`：`botMarkState(team, bot)`，不传 replied）。 */
  private pillMarkState(): string {
    const team = this.store.team;
    if (team === undefined || this.kind !== 'bot') {
      return '';
    }
    for (let i = 0; i < team.bots.length; i += 1) {
      if (team.bots[i].id === this.chatId) {
        return botMarkState(team, team.bots[i]);
      }
    }
    return '';
  }

  /** 抽屉按钮上的待办红点（`ShellB.tsx:179`）。 */
  private hasPending(): boolean {
    return pendingCountOf(this.store.team) > 0;
  }

  /** 侧聊入口只在 Bot 会话、且该 Bot 有 sessionId 时出现（`ShellB.tsx:227`）。 */
  private canOpenSide(): boolean {
    if (this.kind !== 'bot' || this.chatId.length === 0 || this.sessionIdOf().length === 0) {
      return false;
    }
    return true;
  }

  // ------------------------------------------------------------ 输入选择器（@ /）

  /**
   * `Composer` 的候选上下文（RN `Chat.tsx:753-756` 的 canSide/canSchedules/canDetails/canMemory）：
   * Agent 会话不加载 Bot 能力，能力位在上下文层再判一次。
   */
  @Computed
  get composerCtx(): ComposerContext {
    const ctx = new ComposerContext();
    const team = this.store.team;
    ctx.chatKind = this.kind;
    ctx.botId = this.kind === 'bot' ? this.chatId : '';
    ctx.roomId = this.kind === 'room' ? this.chatId : '';
    ctx.bots = team !== undefined ? team.bots : [];
    ctx.capabilities = team !== undefined && team.capabilities !== undefined ? team.capabilities : [];
    const bot = this.kind === 'bot' ? findBot(team, this.chatId) : undefined;
    const room = this.kind === 'room' ? findRoom(team, this.chatId) : undefined;
    if (room !== undefined && room.members !== undefined) {
      ctx.roomMembers = room.members;
    }
    const hasSession = this.sessionIdOf().length > 0;
    ctx.canSide = this.kind === 'bot' && bot !== undefined && hasSession;
    ctx.canSchedules = this.kind === 'bot' && bot !== undefined;
    ctx.canDetails = (this.kind === 'bot' && bot !== undefined) || (this.kind === 'room' && room !== undefined);
    const memoryOn = team !== undefined ? team.memory : true;
    ctx.canMemory = memoryOn !== false
      && ((this.kind === 'bot' && bot !== undefined) || (this.kind === 'room' && room !== undefined));
    return ctx;
  }

  /** 本地 `/` 指令执行（RN `Chat.tsx:727-748` 的 handleSlashAction）。 */
  private async onSlashAction(action: LocalSlashAction): Promise<void> {
    if (action.kind === 'schedules') {
      const bot = findBot(this.store.team, this.chatId);
      if (bot !== undefined) {
        const param = new ScheduleRouteParam();
        param.botId = bot.id;
        param.name = bot.name;
        param.sessionId = this.sessionIdOf();
        this.nav.pushPathByName('Schedules', param);
      }
      return;
    }
    if (action.kind === 'details') {
      this.openDetail();
      return;
    }
    if (action.kind === 'memory') {
      const team = this.store.team;
      if (this.kind === 'bot') {
        const bot = findBot(team, this.chatId);
        if (bot !== undefined) {
          const param = new MemoryRouteParam();
          param.id = bot.id;
          param.name = bot.name;
          param.group = false;
          this.nav.pushPathByName('Memory', param);
        }
      } else if (this.kind === 'room') {
        const room = findRoom(team, this.chatId);
        if (room !== undefined) {
          const param = new MemoryRouteParam();
          param.id = room.id;
          param.name = room.name;
          param.group = true;
          this.nav.pushPathByName('Memory', param);
        }
      }
      return;
    }
    if (action.kind === 'side') {
      await this.runSideQuestion(action.text);
    }
  }

  /**
   * `/side`：先 `side-ask`（不带 chatId，由 host 归入当前会话的旁聊），
   * 仍停留在同一会话时自动打开侧栏（RN `shouldOpenSideAfterSubmit`）。
   */
  private async runSideQuestion(question: string): Promise<void> {
    const sessionId = this.sessionIdOf();
    if (this.kind !== 'bot' || this.chatId.length === 0 || sessionId.length === 0) {
      return;
    }
    const key = this.chatKey();
    try {
      const chatId = await this.store.chat.sideAskRecent(sessionId, question);
      if (this.chatKey() !== key) {
        return;
      }
      const param = new SideRouteParam();
      param.botId = this.chatId;
      param.sessionId = sessionId;
      param.chatId = chatId;
      this.nav.pushPathByName('Side', param);
    } catch (failure) {
      if (this.chatKey() === key) {
        this.fileError = failure instanceof Error ? failure.message : '/side 失败';
      }
    }
  }

  // ------------------------------------------------------------ UI

  /**
   * 整页阅读器（RN `Chat.tsx:699-707`）：顶部一行文件名，正文可选中，
   * 底部悬浮「完成」按钮。用 `bindContentCover` 承载 —— 等价于 RN 的
   * `presentationStyle="pageSheet"` 模态。
   */
  @Builder
  readerOverlay() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.readerDocument && !this.readerBusy) {
        // C-12：非文本、非 docx 的文档格式 → ArkWeb 文档视图（本地拼接 HTML，禁联网）。
        Column() {
          DocumentView({
            contentHtml: '<pre>' + escapeBodyText(this.readerText) + '</pre>',
            pageBackground: this.app.colors().bg,
            inkColor: this.app.colors().ink
          })
            .width('100%')
            .height('100%')
        }
        .width('100%')
        .height('100%')
        .padding({ top: 24, bottom: 96 })
      } else {
        Scroll() {
          Column({ space: Space.sm }) {
            if (this.readerTitle.length > 0) {
              Text(this.readerTitle)
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().sub)
                .width('100%')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            if (this.readerBusy) {
              LoadingProgress()
                .width(28)
                .height(28)
                .color(this.app.colors().accent)
            } else if (this.readerMarkdown) {
              // docx 预览：RN 用 WebView 渲染 HTML 版式，这里换成同目的的 Markdown 排版。
              MarkdownView({
                text: this.readerText,
                palette: this.app.colors(),
                mdMax: this.readerWidth(),
                sessionId: this.sessionIdOf()
              })
            } else {
              Text(this.readerText)
                .fontSize(FontSize.body)
                .fontColor(this.app.colors().ink)
                .fontFamily(this.readerMonospace() ? 'monospace' : 'HarmonyOS Sans')
                .width('100%')
                .copyOption(CopyOptions.LocalDevice)
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 20, right: 20, top: 24, bottom: 100 })
        }
        .width('100%')
        .height('100%')
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }

      Text('完成')
        .fontSize(FontSize.body)
        .fontColor(this.app.colors().accent)
        .textAlign(TextAlign.Center)
        .constraintSize({ minWidth: 96, minHeight: 44 })
        .padding({ left: 24, right: 24 })
        .borderRadius(22)
        .backgroundColor(this.app.colors().card)
        .border({ width: 0.5, color: this.app.colors().hair })
        .margin({ bottom: 24 })
        .accessibilityText('完成')
        .onClick(() => {
          this.readerOpen = false;
        })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.app.colors().bg)
  }

  /**
   * 会话页头部 —— 1:1 对齐 RN `ShellB.tsx:167-201`（`Header`）：
   * 左 44×44 抽屉按钮（有待办时右上 8dp 红点）、中间居中的会话胶囊（24 头像 + 14/500 标题、
   * 高 40、圆角 20、0.5 描边）、右侧 44 宽的侧聊按钮；链路断开时下方居中一行「重连中…」。
   */
  @Builder
  headerBar() {
    Row() {
      Column() {
        Stack({ alignContent: Alignment.TopEnd }) {
          Stack({ alignContent: Alignment.Center }) {
            Row()
              .width(16)
              .height(13)
              .border({ width: 1.5, color: this.app.colors().ink2 })
              .borderRadius(3)
            Column()
              .width(1.5)
              .height(13)
              .backgroundColor(this.app.colors().ink2)
              .offset({ x: -2.5 })
          }
          .width(20)
          .height(20)

          if (this.hasPending()) {
            Column()
              .width(8)
              .height(8)
              .borderRadius(4)
              .backgroundColor(this.app.colors().accent)
          }
        }
      }
      .width(44)
      .height(44)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .accessibilityText('打开会话列表')
      .onClick(() => {
        this.onMenu();
      })

      Row() {
        if (this.name.length > 0) {
          Row({ space: Space.sm }) {
            if (this.kind !== 'agent') {
              AvatarView({
                palette: this.app.colors(), name: this.name, image: this.pillImage(), avatarSize: 24,
                shape: this.pillShape(), color: this.pillColor(), dark: this.app.isDark(),
                state: this.pillMarkState(), badge: false, ring: this.app.colors().card, live: true
              })
            }
            Text(this.name)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.app.colors().ink)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)
          }
          .constraintSize({ maxWidth: '100%', minHeight: 40 })
          .padding({ left: 14, right: 14 })
          .borderRadius(20)
          .border({ width: 0.5, color: this.app.colors().hair })
          .backgroundColor(this.app.colors().card)
          .shadow({ radius: 8, color: this.app.colors().sub, offsetY: 2 })
          .accessibilityText(this.name)
          .onClick(() => {
            this.openDetail();
          })
        }
        // 上游头部没有模型入口（模型选择在 Bot 详情触发卡 / 侧栏），这里不放 chip。
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)

      if (this.canOpenSide()) {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(15)
            .height(13)
            .border({ width: 1.5, color: this.app.colors().ink2 })
            .borderRadius(5)
          Text('×')
            .fontSize(11)
            .fontColor(this.app.colors().ink2)
            .fontWeight(FontWeight.Medium)
        }
        .width(44)
        .height(44)
        .accessibilityText('侧聊')
        .onClick(() => {
          this.openSide();
        })
      } else {
        Column()
          .width(44)
      }
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: Space.xs, bottom: Space.sm })
    .backgroundColor(this.app.colors().bg)
    // v0.4.15：模型面板统一为半模态 sheet（与 Bot 详情页一致），不再全屏覆盖。
    .bindSheet(this.modelMenuOpen, this.modelMenuOverlay(), {
      height: SheetSize.MEDIUM,
      dragBar: true,
      // 关掉系统自带的「×」：面板自己右上角已有「完成」，两者会重叠（D-119 追加）。
      showClose: false,
      backgroundColor: this.app.colors().bg,
      onDisappear: () => {
        this.modelMenuOpen = false;
      }
    })

    if (this.store.team !== undefined && !this.store.online) {
      Row({ space: 6 }) {
        LoadingProgress().width(16).height(16).color(this.app.colors().ink2)
        Text('重连中…')
          .fontSize(12)
          .fontColor(this.app.colors().ink2)
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ bottom: 6 })
    }
  }

  build() {
    Column() {
      this.headerBar()

      Column() {
        if (this.app.debugMode) {
          Row() {
            Text(this.items.length + ' 条消息 · 心跳 ' + this.heartbeatDisplay() + ' · 上下文 —')
              .fontSize(FontSize.caption)
              .fontColor(this.app.colors().ink2)
              .fontFamily('HarmonyOS Sans')
          }
          .width('100%')
          .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
          .backgroundColor(this.app.colors().card)
          .border({ width: 1, color: this.app.colors().hair, radius: 14 })
          .shadow({ radius: 3, color: this.app.colors().sub, offsetY: 1 })
          // 容器不再给水平留白（List 要贴边），调试条自己补回 lg 外边距。
          .margin({ top: Space.sm, bottom: Space.sm, left: Space.lg, right: Space.lg })
        }

        if (this.loading) {
          Column() {
            LoadingProgress().width(36).height(36).color(this.app.colors().accent)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.errorCode.length > 0 && this.items.length === 0) {
          Column({ space: Space.md }) {
            Text(errorText(this.errorCode, this.errorCode, this.app.lang))
              .fontSize(FontSize.body)
              .fontColor(this.app.colors().ink2)
              .textAlign(TextAlign.Center)
            Button('重试')
              .backgroundColor(this.app.colors().buttonBg)
              .fontColor(this.app.colors().ink)
              .border({ width: 1, color: this.app.colors().hair, radius: 12 })
              .constraintSize({ minHeight: 48 })
              .onClick(() => {
                this.startChat();
              })
            Text('恢复失败不会删除这段会话的原始数据；可稍后重试或换个网络再试。')
              .fontSize(FontSize.caption)
              .fontColor(this.app.colors().ink2)
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .padding(24)
        } else if (this.items.length === 0 && this.pendingItems.length === 0 &&
          !this.streamActive && this.tailCards.length === 0 && !this.hasOlder()) {
          // 真正的空会话（没有任何历史可翻）：整块空态。
          // 注意：**新的一段**（`cursor` 非空）不能走这里 —— 否则「加载更早」入口被吞掉，
          // 用户无法回看上一段（D-119 走查反馈）。
          Column({ space: Space.sm }) {
            Text($r('app.string.chat_empty'))
              .fontSize(FontSize.body)
              .fontColor(this.app.colors().ink2)
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ scroller: this.scroller, space: 0 }) {
            if (this.loadingOlder) {
              ListItem() {
                Row() {
                  LoadingProgress().width(20).height(20).color(this.app.colors().sub)
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding(8)
              }
            }
            // v0.4.15（RN `Chat.tsx:1146-1150` 的 ListFooterComponent）：有更早消息时，
            // 顶部给一个「加载更早」—— 空的新段不会自动把上一段填进来（见 loadOlder 守卫）。
            if (this.showLoadEarlier()) {
              ListItem() {
                Row() {
                  Text('加载更早')
                    .fontSize(FontSize.small)
                    .fontColor(this.app.colors().accent)
                }
                .width('100%')
                .constraintSize({ minHeight: 44 })
                .justifyContent(FlexAlign.Center)
                .padding({ left: 12, right: 12 })
                .accessibilityText('加载更早')
                .onClick(() => {
                  this.loadOlder(true);
                })
              }
            }
            // 新的一段还没有消息：列表照常渲染（保住顶部「加载更早」），这里给一条空态提示
            // —— RN 是绝对定位的 EmptyChat 叠在列表上，两者同时可见。
            if (this.items.length === 0 && this.pendingItems.length === 0 && !this.streamActive
              && this.tailCards.length === 0 && this.chatFailure() === undefined) {
              ListItem() {
                Column({ space: Space.xs }) {
                  Text($r('app.string.chat_empty'))
                    .fontSize(FontSize.body)
                    .fontColor(this.app.colors().ink2)
                    .textAlign(TextAlign.Center)
                  Text('这是一段新的开始；往上翻可以继续看之前的内容')
                    .fontSize(FontSize.caption)
                    .fontColor(this.app.colors().sub)
                    .textAlign(TextAlign.Center)
                }
                .width('100%')
                .padding({ left: 24, right: 24, top: 56, bottom: 24 })
                .justifyContent(FlexAlign.Center)
              }
            }
            LazyForEach(this.dataSource, (item: ChatItem, index: number) => {
              ListItem() {
                ChatBubble({ item: item, palette: this.app.colors(), lang: this.app.lang,
                  sessionId: this.sessionIdOf(), drafts: this.drafts,
                  timestamp: this.formatTime(item.time),
                  showDateSep: this.needDateSeparator(index),
                  dateLabel: this.needDateSeparator(index) ? this.formatDate(item.time) : '',
                  peerName: this.name,
                  pendingView: this.pendingViewAt(index),
                  onRetry: (target: ChatItem, discard: boolean) => {
                    this.retry(target, discard);
                  },
                  onReadLong: (file: ChatFileRef) => {
                    this.readLong(file);
                  },
                  onViewSettled: () => {
                    this.handleViewSettled();
                  } })
              }
            }, (item: ChatItem, index: number) => this.rowKeys[index] ?? `${index}`)
            // 发件箱行：本机已发、会话还没回显的消息（RN `visiblePending`，
            // 失败行可点重试）。
            ForEach(this.pendingItems, (entry: Outgoing) => {
              ListItem() {
                ChatBubble({ item: entry.item, palette: this.app.colors(), lang: this.app.lang,
                  sessionId: this.sessionIdOf(),
                  timestamp: this.formatTime(entry.item.time),
                  peerName: this.name,
                  onRetry: (target: ChatItem, discard: boolean) => {
                    this.retry(target, discard);
                  },
                  onReadLong: (file: ChatFileRef) => {
                    this.readLong(file);
                  } })
              }
            }, (entry: Outgoing) => entry.item.localId ?? `${entry.item.time ?? 0}`)
            // 流式打字气泡：接缝行（RN `StreamingRow`），只在流进行中渲染；
            // 正式消息落盘后由真实气泡顶替（流结束即撤，不会和落盘行叠成两份）。
            if (this.streamRowVisible()) {
              ListItem() {
                ChatBubble({ item: this.streamBubble(), palette: this.app.colors(), lang: this.app.lang,
                  sessionId: this.sessionIdOf(),
                  showDateSep: false,
                  peerName: this.name })
              }
            }
            // 尾部待办卡（RN 倒置列表里排在最新消息之下的 tail 行，T023 起替代
            // Dock）：问题 / 视图 / 审批 / 密钥 / 连接器 / 邮件 / 交接 / 学习 / btw。
            ForEach(this.tailCards, (card: TailCard) => {
              ListItem() {
                PendingTailCard({ spec: card, indent: this.kind === 'room',
                  palette: this.app.colors(), drafts: this.drafts, wipe: this.wipeRegistry,
                  connectable: true, viewable: false,
                  onOpenConnector: (connectorId: string) => {
                    this.openConnector(connectorId);
                  },
                  onViewSettled: () => {
                    this.handleViewSettled();
                  },
                  onJumpToRow: (rowKey: string) => {
                    this.jumpToRow(rowKey);
                  },
                  onOpenProviders: () => {
                    this.openProviders();
                  },
                  onOpenBotDetails: () => {
                    this.openBotDetailsFromCard();
                  },
                  onTopUp: () => {
                    this.openTopUp();
                  } })
              }
            }, (card: TailCard) => card.id)
            // 失败卡（T036/T037）：当前段未被取代的失败，带「换模型 / 继续」。
            if (this.chatFailure() !== undefined) {
              ListItem() {
                FailureCard({
                  palette: this.app.colors(),
                  title: this.failureTitle(this.chatFailure() as ChatFailure),
                  reason: this.failureReason(this.chatFailure() as ChatFailure),
                  modelFix: failureCardActions((this.chatFailure() as ChatFailure).code, 'harmony').modelFix,
                  resume: failureCardActions((this.chatFailure() as ChatFailure).code, 'harmony').resume,
                  busy: false,
                  onModelFix: () => {
                    this.modelMenuOpen = true;
                  },
                  onResume: () => {
                    this.resumeTurn();
                  }
                })
              }
            }
          }
          // 屏外预渲染行数按设备档位取（原来硬编码 5）：聊天行是带 Markdown/图的复杂行，
          // 5 行常驻在低端机上是白占的堆；低档留 1 行只为回滚时不闪白。
          .cachedCount(this.listCacheCount)
          .layoutWeight(1)
          .width('100%')
          .clip(true)
          .edgeEffect(EdgeEffect.Spring)
          .onReachStart(() => {
            this.loadOlder();
          })
          // 用户往上翻（内容向下移动）就停止流式跟随；程序自己的贴底滚动是正向偏移，不会误停。
          .onScroll((_xOffset: number, yOffset: number) => {
            if (yOffset < -12) {
              this.streamPinned = false;
            }
          })
          .onScrollIndex((first: number, last: number) => {
            // 近底判定（RN `isNearEnd`：offset ≤ 80；onScrollIndex 近似，
            // 04 台账）：最后一行落在列表总长倒数第二行以内即视为贴底。
            this.nearEnd = last >= this.listChildCount() - 2;
            // D-119：记下视口最上面那条消息行 —— 露出更早消息后靠它把视口锚回去。
            const itemIndex = first - this.topRowCount();
            this.firstVisibleIndex = itemIndex >= 0 && itemIndex < this.rowKeys.length ? itemIndex : -1;
          })
        }

        // 活动行（RN `Chat.tsx:1058`）：列表与输入框之间；换短语有保持期，
        // 退场有宽限期 + 淡出（ActivityStabilizer）。
        if (this.activityEntry !== undefined) {
          ActionRow({ bot: this.activityEntry.bot, doing: this.activityEntry.doing,
            state: this.activityEntry.state, palette: this.app.colors(), dark: this.app.isDark(),
            active: this.activityVisible, containerOpacity: this.activityOpacity })
            .padding({ left: Space.lg, right: Space.lg })
        }

        // 附件动作 / 发送失败 / 指令错误：输入框上方一行红字
        //（RN `Chat.tsx:1151-1156` 的 `ChatAlertToast` 链：fileError → commandError → loadError）。
        if (this.toastText().length > 0) {
          Text(this.toastText())
            .fontSize(FontSize.caption)
            .fontColor(this.app.colors().danger)
            .textAlign(TextAlign.Center)
            .width('100%')
            .maxLines(3)
            .padding({ bottom: Space.xs, left: Space.lg, right: Space.lg })
        }

        // 输入卡（RN `Chat.tsx:1070-1073` 的 composer）：能力位/上限由本页算好传入，
        // 草稿附件在卡内即选即预暂存，onSend 把 `DraftAttachment[]` 移交给发送链。
        Composer({ palette: this.app.colors(), store: this.store, chatKey: this.chatKey(),
          sendsOnEnter: composerSendsOnEnter(this.app, this.store),
          canAttachImages: this.canAttachImages,
          canAttachFiles: this.canAttachFiles,
          canChunkUpload: this.canChunkUpload,
          maxImageBytes: this.maxImageBytes,
          maxFileBytes: this.maxFileBytes,
          pickerCtx: this.composerCtx,
          dark: this.app.isDark(),
          placeholder: this.name.length > 0 ? '发消息给 ' + this.name : this.resStr($r('app.string.chat_say_something')), onSend: (text: string, drafts: DraftAttachment[]) => {
            this.send(text, drafts);
          }, onCommand: (text: string, attachments: number): ComposerCommand => {
            return this.command(text, attachments);
          }, onSlashAction: (action: LocalSlashAction) => {
            return this.onSlashAction(action);
          } })
          // 容器不再给水平留白（List 要贴边），输入栏自己补回 lg，保持原位。
          .padding({ left: Space.lg, right: Space.lg })
      }
      .padding({ top: 0 })
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.app.colors().bg)
    .bindContentCover(this.readerOpen, this.readerOverlay(), {
      modalTransition: ModalTransition.DEFAULT,
      backgroundColor: this.app.colors().bg,
      onDisappear: () => {
        this.readerOpen = false;
      }
    })
  }
}

/**
 * RN `Chat.tsx:101`：全局读戳。读在**开始**时落章；`deliver` 成功后把
 * `confirmedAfter` 记成当时的最新戳，晚到的旧页（read 更小）不能退休它。
 */
let lastRead: number = 0;

@ComponentV2
export struct ChatPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local param: ChatRouteParam = new ChatRouteParam();
  @Local stack: NavPathStack = new NavPathStack();
  @Local ready: boolean = false;

  /**
   * 会话页的路由入口。只做三件事：读路由参数、提供 `pop`、把 `ChatPageInternal`
   * 装进 `NavDestination`。
   *
   * 为什么不在这里再写一遍 UI：同一个会话原先有两套实现 —— tab 内嵌的
   * `ChatPageInternal`（有自定义头部、在线点、心跳、标题进详情、`syncActiveChat`）
   * 与路由版 `ChatPage`（只有系统标题栏，缺上面这些）。而 Bot 详情 / 群详情 /
   * NeedsYou 等 6 处入口早就在 push `Chat` 路由，导致"同一个会话因入口不同、
   * 长相与行为不同"。这里统一收口到能力完整的那一份。
   *
   * `hideTitleBar(true)`：`ChatPageInternal` 自带自定义头部，再叠系统标题栏会双头。
   */
  build() {
    NavDestination() {
      if (this.ready) {
        ChatPageInternal({
          app: this.app,
          store: this.store,
          nav: this.stack,
          kind: this.param.kind,
          chatId: this.param.id,
          name: this.param.name,
          onBack: () => {
            this.stack.pop();
          }
        })
      }
    }
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.stack = context.pathStack;
      const raw: Object | undefined = context.pathInfo.param as Object | undefined;
      if (raw !== undefined && raw !== null) {
        this.param = raw as ChatRouteParam;
      }
      this.ready = true;
    })
  }
}

@Builder
export function ChatBuilder(name: string, param: Object) {
  ChatPage()
}
