import { AppState } from '../common/AppState';
import { TeamStore } from '../data/TeamStore';
import { ChatItem, ChatImageRef, ChatPage as ChatPageModel, ChatRouteParam, ChatItemDataSource } from '../data/Models';
import { ChatFileRef } from '../data/Models';
import { parseChatItem, at, asRecord } from '../data/Parse';
import { ChatBubble, EDGE_PAD } from '../view/ChatItems';
import { MarkdownView } from '../view/Markdown';
import { fileTargetOf } from '../data/LongFile';
import { display } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { FileDownloadParams } from '../data/api/FileApi';
import { FileFetcher, FetchProgress } from '../services/FileFetcher';
import { isDocxName, readDocxMarkdown } from '../services/DocxPreview';
import { Composer } from '../view/Composer';
import { errorText } from '../common/Errors';
import { Dock } from '../view/Dock';
import { AvatarView, storedShape, storedColor } from '../view/Avatar';
import { lookColor, lookShape } from '../common/Characters';
import { pendingCountOf } from '../data/Pending';
import { enterMode, sendsOnEnter } from '../common/EnterKey';
import { SideRouteParam } from './SidePage';
import { FontSize, Space } from '../common/Theme';
import { AttachDraft } from '../common/FilePick';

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
  @Local items: ChatItem[] = [];
  @Local cursor: string = '';
  @Local sessionId: string = '';
  @Local loading: boolean = true;
  @Local errorCode: string = '';
  @Local loadingOlder: boolean = false;
  /** 附件动作失败的一行提示（RN `Chat.tsx:692` 的 `fileError`，贴在输入框上方）。 */
  @Local fileError: string = '';
  /** 整页阅读器（RN `Chat.tsx:325-326` 的 `readerTitle` / `readerText`）。 */
  @Local readerOpen: boolean = false;
  @Local readerTitle: string = '';
  @Local readerText: string = '';
  @Local readerBusy: boolean = false;
  /** 正文是 Markdown（docx 预览生成的那种）：交给 `MarkdownView` 排版。 */
  @Local readerMarkdown: boolean = false;
  @Local dataSource: ChatItemDataSource = new ChatItemDataSource();
  /**
   * 流式打字气泡（RN `Chat.tsx` 的 `Streaming`）：模型正在输出时显示的临时
   * bot 气泡，正式消息随 `message` 事件落盘后由真实消息顶替。
   * 每次累积变化都**整体重建**对象 —— `ChatItem` 不是 @ObservedV2，
   * 原地改 `.text` 不会触发重渲染。
   */
  @Local streamItem: ChatItem | undefined = undefined;
  /** 一次回合可能有多个并发尝试（工具调用分段输出），按 attemptId 各自累积。 */
  private streamAttempts: Map<string, string> = new Map<string, string>();
  private scroller: Scroller = new Scroller();
  private unsubscribeFeed: (() => void) | undefined = undefined;
  private lastKind: string = '';
  private lastId: string = '';

  aboutToDisappear(): void {
    if (this.unsubscribeFeed !== undefined) {
      this.unsubscribeFeed();
      this.unsubscribeFeed = undefined;
    }
    AppState.instance.activeChatId = '';
  }

  aboutToAppear(): void {
    this.syncActiveChat();
    if (this.kind !== this.lastKind || this.chatId !== this.lastId) {
      this.lastKind = this.kind;
      this.lastId = this.chatId;
      this.items = [];
      this.dataSource.setItems(this.items);
      this.loadInitial();
    }
  }

  /**
   * 把「当前正在看的会话」暴露给 `AppState`，供 `NoticeCenter` 精确做前台抑制：
   * RN 只在**同一条会话**可见时不弹（`ShellB.tsx:353`），若只按"会话页可见"判断，
   * 正在看 A 时会漏掉 B 的消息提醒。键格式与通知侧一致：`bot:<id>` / `room:<id>`。
   */
  private syncActiveChat(): void {
    if (this.chatId.length === 0) {
      AppState.instance.activeChatId = '';
      return;
    }
    AppState.instance.activeChatId = this.kind + ':' + this.chatId;
  }

  @Monitor('kind')
  onKindChange(): void {
    this.items = [];
    // 立刻同步数据源，不等 `@Monitor('items')` 的异步回调 —— 否则 LazyForEach 会拿着
    // 旧数据的 index 去渲染一帧，而 `this.items` 已经是空数组。
    this.dataSource.setItems(this.items);
    this.clearStream();
    this.syncActiveChat();
    this.loadInitial();
  }

  @Monitor('chatId')
  onIdChange(): void {
    this.items = [];
    this.dataSource.setItems(this.items);
    this.clearStream();
    this.syncActiveChat();
    this.loadInitial();
  }

  @Monitor('items')
  onItemsChange(): void {
    this.dataSource.setItems(this.items);
  }

  private async loadInitial(): Promise<void> {
    if (this.kind.length === 0 || this.chatId.length === 0) {
      this.loading = false;
      return;
    }
    this.loading = true;
    this.errorCode = '';
    try {
      const page: ChatPageModel = await this.store.loadChat(this.kind, this.chatId, '');
      this.items = page.items;
      this.cursor = page.cursor;
      if (page.sessionId !== undefined) {
        this.sessionId = page.sessionId;
      }
      this.loading = false;
      this.scrollToBottom();
    } catch (failure) {
      this.errorCode = failure instanceof Error ? failure.message : 'error';
      this.loading = false;
    }
    if (this.unsubscribeFeed === undefined) {
      this.unsubscribeFeed = this.store.onFeed((event: string, data: Object) => {
        if (event === 'revision' || event === 'live') {
          this.reloadLatest();
        } else if (event === 'message') {
          this.onFeedMessage(data);
        } else if (event === 'stream') {
          this.onFeedStream(data);
        }
      });
    }
  }

  private async reloadLatest(): Promise<void> {
    if (this.loading) {
      return;
    }
    try {
      const page: ChatPageModel = await this.store.loadChat(this.kind, this.chatId, '');
      if (page.items.length > 0) {
        this.items = page.items;
      }
      this.cursor = page.cursor;
      if (page.sessionId !== undefined) {
        this.sessionId = page.sessionId;
      }
    } catch (failure) {
    }
  }

  /**
   * 电脑端推来一条落盘消息（`feed.js` 会话事件 → `publish('message', { botId, sessionId, item })`，
   * 经 `phone.js` 的 feedTap 原样转发到手机）。
   *
   * RN `Chat.tsx:421` 的对齐实现：sessionId 匹配当前会话时把 item 追加进列表（按 seq
   * 去重），随后 refresh 兜底。这是回复实时上屏的**主通道** —— 电脑端的 `revision`
   * 只在团队存档时发、`live` 只在 agent 状态变化时节流发，光靠它们，回复要等很久
   * 甚至不出现（「杀掉 App 重进才能看到回复」的根因就是没处理 `message` 事件）。
   */
  private onFeedMessage(data: Object): void {
    if (this.sessionId.length === 0 || this.kind.length === 0 || this.chatId.length === 0) {
      return;
    }
    const payload = asRecord(data);
    const sid = at(payload, 'sessionId');
    if (sid === undefined || (sid as string) !== this.sessionId) {
      return;
    }
    const rawItem = at(payload, 'item');
    if (rawItem === undefined) {
      return;
    }
    const item = parseChatItem(rawItem);
    if (item.seq !== undefined) {
      for (let i = 0; i < this.items.length; i += 1) {
        if (this.items[i].seq !== undefined && this.items[i].seq === item.seq) {
          // 已在列表里（如本机发出的消息回声）：不重复追加，但 refresh 兜底。
          this.reloadLatest();
          return;
        }
      }
      // 本机乐观行没有 seq：自己消息的回声匹配不到上面的 seq 去重，会先短暂
      // 重复一条、等 reloadLatest 才收敛（肉眼看是双气泡闪一下）。回声到达时
      // 直接顶掉同文本的本地乐观行。
      if (item.kind === 'user') {
        const localIdx = this.items.findIndex((existing: ChatItem) =>
          existing.local === true && (existing.text ?? '') === (item.text ?? ''));
        if (localIdx >= 0) {
          const next = this.items.slice();
          next[localIdx] = item;
          this.items = next;
          this.scrollToBottom();
          this.reloadLatest();
          return;
        }
      }
    }
    this.items = this.items.concat([item]);
    this.scrollToBottom();
    this.reloadLatest();
  }

  /**
   * 流式输出（RN `Chat.tsx` 的 `Streaming` 组件）：`{ botId, sessionId, attemptId,
   * phase?: 'start'|'end', text?: 增量token }`。每个 attemptId 是一段独立回复，
   * 空段不显示；正式消息落盘（`message` 事件）后由真实气泡顶替。
   */
  private onFeedStream(data: Object): void {
    if (this.sessionId.length === 0) {
      return;
    }
    const payload = asRecord(data);
    const sid = at(payload, 'sessionId');
    if (sid === undefined || (sid as string) !== this.sessionId) {
      return;
    }
    const attemptId = at(payload, 'attemptId');
    if (attemptId === undefined) {
      return;
    }
    const key = attemptId as string;
    const phase = at(payload, 'phase');
    if (phase !== undefined && (phase as string) === 'start') {
      this.streamAttempts.set(key, '');
    } else if (phase !== undefined && (phase as string) === 'end') {
      this.streamAttempts.delete(key);
    } else {
      const chunk = at(payload, 'text');
      if (chunk !== undefined) {
        const prev = this.streamAttempts.has(key) ? this.streamAttempts.get(key) as string : '';
        this.streamAttempts.set(key, prev + (chunk as string));
      }
    }
    const parts: string[] = [];
    this.streamAttempts.forEach((value: string) => {
      if (value.length > 0) {
        parts.push(value);
      }
    });
    if (parts.length === 0) {
      this.streamItem = undefined;
      return;
    }
    const bubble = new ChatItem();
    bubble.kind = 'bot';
    bubble.text = parts.join('\n\n');
    this.streamItem = bubble;
  }

  /** 切会话/断开时清掉打字气泡（RN 靠 `hello` 事件清，这里按会话切换清）。 */
  private clearStream(): void {
    this.streamAttempts.clear();
    this.streamItem = undefined;
  }

  private async loadOlder(): Promise<void> {
    if (this.loadingOlder || this.cursor.length === 0) {
      return;
    }
    this.loadingOlder = true;
    try {
      const page: ChatPageModel = await this.store.loadChat(this.kind, this.chatId, this.cursor);
      if (page.items.length > 0) {
        this.items = page.items.concat(this.items);
      }
      this.cursor = page.cursor;
    } catch (failure) {
      this.loadingOlder = false;
      return;
    }
    this.loadingOlder = false;
  }

  private scrollToBottom(): void {
    setTimeout(() => {
      this.scroller.scrollEdge(Edge.Bottom);
    }, 60);
  }

  /**
   * 发送。附件逐个预传换 staged id，再在 `send` 的 `images` / `files` 里引用
   * （`Chat.tsx:56-62` 的顺序）：图片走 `stage-image`，其余走 `stage-file`。
   * Agent 会话没有这两条链路，附件会被忽略。
   */
  private async send(text: string, attaches: AttachDraft[]): Promise<void> {
    const images: string[] = [];
    const files: string[] = [];
    if (attaches.length > 0 && this.kind !== 'agent') {
      try {
        for (let i = 0; i < attaches.length; i += 1) {
          const draft = attaches[i];
          if (draft.isImage) {
            const staged = await this.store.chat.stageImage(draft.mime, draft.base64, draft.name);
            if (staged.length > 0) {
              images.push(staged);
            }
          } else {
            const staged = await this.store.chat.stageFile(draft.name, draft.base64, draft.mime);
            if (staged.length > 0) {
              files.push(staged);
            }
          }
        }
      } catch (failure) {
        this.errorCode = failure instanceof Error ? failure.message : 'stage failed';
        return;
      }
    }

    const optimistic = new ChatItem();
    optimistic.kind = 'user';
    optimistic.text = text;
    optimistic.local = true;
    // 乐观行也要带时间：否则 formatTime 返回空串，时间戳不渲染；且 LazyForEach
    // 的 key 不含 time，重载后组件复用旧实例，这条气泡会一直没有时间。
    optimistic.time = Date.now();
    if (images.length > 0) {
      const refs: ChatImageRef[] = [];
      for (let i = 0; i < images.length; i += 1) {
        const ref = new ChatImageRef();
        ref.attachmentId = images[i];
        ref.mime = 'image/jpeg';
        const draft = this.imageAt(attaches, i);
        if (draft !== undefined) {
          ref.name = draft.name;
          // 乐观行直接显示本机图：staged id 还查不到 `image` 端点。
          ref.local = draft.uri;
        }
        refs.push(ref);
      }
      optimistic.photos = refs;
    }
    if (files.length > 0) {
      // 乐观行只做展示：`attachmentId` 是 staged id，不是真正的附件 id，
      // 点开必然失败 —— 所以不给它，`ChatItems` 会提示「没有可用的定位信息」。
      optimistic.files = this.fileRefsOf(attaches, files.length);
    }
    this.items = this.items.concat([optimistic]);
    this.scrollToBottom();
    try {
      if (this.kind === 'agent') {
        let sid = this.sessionId;
        if (sid.length === 0) {
          sid = await this.store.createAgentSession(this.chatId);
          this.sessionId = sid;
        }
        await this.store.sendAgentText(sid, text);
      } else {
        await this.store.sendText(this.kind, this.chatId, text, images, files);
      }
    } catch (failure) {
      this.markFailed(optimistic);
      return;
    }
    this.reloadLatest();
  }

  /** 第 `index` 张**图片**附件（乐观行显示本地图用）。 */
  private imageAt(attaches: AttachDraft[], index: number): AttachDraft | undefined {
    let seen = 0;
    for (let i = 0; i < attaches.length; i += 1) {
      if (!attaches[i].isImage) {
        continue;
      }
      if (seen === index) {
        return attaches[i];
      }
      seen += 1;
    }
    return undefined;
  }

  /** 乐观行的文件引用：按顺序把**非图片**附件配上名字/类型/大小（图片不进 `files`）。 */
  private fileRefsOf(attaches: AttachDraft[], count: number): ChatFileRef[] {
    const refs: ChatFileRef[] = [];
    for (let i = 0; i < attaches.length; i += 1) {
      if (attaches[i].isImage || refs.length >= count) {
        continue;
      }
      const ref = new ChatFileRef();
      ref.name = attaches[i].name;
      ref.mime = attaches[i].mime;
      ref.bytes = attaches[i].bytes;
      refs.push(ref);
    }
    return refs;
  }

  private markFailed(target: ChatItem): void {
    const next: ChatItem[] = [];
    for (let i = 0; i < this.items.length; i += 1) {
      const item = this.items[i];
      if (item === target) {
        const failed = new ChatItem();
        failed.kind = item.kind;
        failed.text = item.text;
        failed.failed = true;
        next.push(failed);
      } else {
        next.push(item);
      }
    }
    this.items = next;
  }

  private retry(item: ChatItem): void {
    if (item.text === undefined) {
      return;
    }
    const text = item.text;
    const remaining: ChatItem[] = [];
    for (let i = 0; i < this.items.length; i += 1) {
      if (this.items[i] !== item) {
        remaining.push(this.items[i]);
      }
    }
    this.items = remaining;
    this.send(text, []);
  }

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
    this.readerBusy = true;
    this.readerOpen = true;
    this.fileError = '';
    try {
      if (isDocxName(file.name)) {
        const markdown = await this.docxMarkdown(file);
        this.readerMarkdown = true;
        this.readerText = markdown;
      } else {
        const read = await this.store.files.fileText(fileTargetOf(file, this.sessionId));
        this.readerText = read.text;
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
    const context = getContext(this) as common.Context;
    const target = fileTargetOf(file, this.sessionId);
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
    return !/(\.md|\.markdown|\.txt)$/i.test(this.readerTitle);
  }

  /** 阅读器正文可用宽度：整屏宽 - 左右各 20 的内边距。 */
  private readerWidth(): number {
    let width = 360;
    try {
      width = px2vp(display.getDefaultDisplaySync().width);
    } catch (error) {
      width = 360;
    }
    return Math.max(200, Math.floor(width - 40));
  }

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
    // （`onIdChange` / `onKindChange` 里 `this.items = []`），两者之间存在一帧不同步窗口：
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
    param.sessionId = this.sessionId;
    this.nav.pushPathByName('Side', param);
  }

  /**
   * 会话页标题 → 详情页：对应 RN `ShellB.tsx:227` 的头部胶囊 `onPill`
   * （`navigate('BotDetails', {botId})` / `navigate('GroupDetails', {roomId})`）。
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
      return getContext(this).resourceManager.getStringSync(r);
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

  /** 抽屉按钮上的待办红点（`ShellB.tsx:179`）。 */
  private hasPending(): boolean {
    return pendingCountOf(this.store.team) > 0;
  }

  /** 侧聊入口只在 Bot 会话、且该 Bot 有 sessionId 时出现（`ShellB.tsx:227`）。 */
  private canOpenSide(): boolean {
    if (this.kind !== 'bot' || this.chatId.length === 0 || this.sessionId.length === 0) {
      return false;
    }
    return true;
  }

  /**
   * 会话页头部 —— 1:1 对齐 RN `ShellB.tsx:167-201`（`Header`）：
   * 左 44×44 抽屉按钮（有待办时右上 8dp 红点）、中间居中的会话胶囊（24 头像 + 14/500 标题、
   * 高 40、圆角 20、0.5 描边）、右侧 44 宽的侧聊按钮；链路断开时下方居中一行「重连中…」。
   */
  /**
   * 整页阅读器（RN `Chat.tsx:699-707`）：顶部一行文件名，正文可选中，
   * 底部悬浮「完成」按钮。用 `bindContentCover` 承载 —— 等价于 RN 的
   * `presentationStyle="pageSheet"` 模态。
   */
  @Builder
  readerOverlay() {
    Stack({ alignContent: Alignment.Bottom }) {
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
              sessionId: this.sessionId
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
                shape: this.pillShape(), color: this.pillColor(), dark: this.app.isDark()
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
                this.loadInitial();
              })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .padding(24)
        } else if (this.items.length === 0 && this.streamItem === undefined) {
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
            LazyForEach(this.dataSource, (item: ChatItem, index: number) => {
              ListItem() {
                ChatBubble({ item: item, palette: this.app.colors(), lang: this.app.lang,
                  sessionId: this.sessionId,
                  timestamp: this.formatTime(item.time),
                  showDateSep: this.needDateSeparator(index),
                  dateLabel: this.needDateSeparator(index) ? this.formatDate(item.time) : '',
                  peerName: this.name,
                  onRetry: (target: ChatItem) => {
                    this.retry(target);
                  },
                  onReadLong: (file: ChatFileRef) => {
                    this.readLong(file);
                  } })
              }
            }, (item: ChatItem, index: number) => `${index}:${item.id ?? ''}:${item.text ?? ''}`)
            // 流式打字气泡：不在数据源里（不进历史），随 `streamItem` 变化独立刷新。
            if (this.streamItem !== undefined) {
              ListItem() {
                ChatBubble({ item: this.streamItem, palette: this.app.colors(), lang: this.app.lang,
                  sessionId: this.sessionId,
                  showDateSep: false })
              }
            }
          }
          .cachedCount(5)
          .layoutWeight(1)
          .width('100%')
          .clip(true)
          .edgeEffect(EdgeEffect.Spring)
          .onReachStart(() => {
            this.loadOlder();
          })
        }

        Dock({ store: this.store, palette: this.app.colors(), kind: this.kind,
          chatId: this.chatId, sessionId: this.sessionId })
          // 容器不再给水平留白（List 要贴边），Dock 自己补回 lg，保持原位。
          .padding({ left: Space.lg, right: Space.lg })

        // 附件动作失败：输入框上方一行红字（RN `Chat.tsx:692`）。
        if (this.fileError.length > 0) {
          Text(this.fileError)
            .fontSize(FontSize.caption)
            .fontColor(this.app.colors().danger)
            .textAlign(TextAlign.Center)
            .width('100%')
            .maxLines(3)
            .padding({ bottom: Space.xs, left: Space.lg, right: Space.lg })
        }

        Composer({ palette: this.app.colors(), sendsOnEnter: composerSendsOnEnter(this.app, this.store),
          canAttach: this.kind !== 'agent',
          placeholder: this.name.length > 0 ? '发消息给 ' + this.name : this.resStr($r('app.string.chat_say_something')), onSend: (text: string, attaches: AttachDraft[]) => {
            this.send(text, attaches);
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
