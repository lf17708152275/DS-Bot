import { display } from '@kit.ArkUI';
import { AppState } from '../common/AppState';
import { TeamStore } from '../data/TeamStore';
import { Agent, Bot, DeviceIdentity, Prefs } from '../data/Models';
import { loadIdentityWithMeta, loadActiveComputer, readPrefs } from '../data/Store';
import { PairView } from './PairPage';
import { isPairLink, pairOfferOf, parseOpenChatUrl, OpenChatLink } from '../common/DeepLink';
import { CompleteCloudSignInOptions, CompleteCloudSignInResult, completeCloudSignIn, parseMobileAuthCallbackUrl } from '../data/CloudAuth';
import { ChatPageInternal } from './ChatPage';
import { AppDrawer } from '../view/AppDrawer';
import { DrawerContent } from '../view/DrawerContent';
import { FontSize, Space } from '../common/Theme';
import { SheetParam } from '../common/SheetParam';
import { checkMobileReleaseNotes, ReleaseNotesCheckResult } from '../data/ReleaseNotes';
import { selfVersionName } from '../services/AppUpdate';
import { ReleaseNotesSheet } from '../view/ReleaseNotesSheet';
import { ErrorGuard } from '../services/ErrorGuard';

/**
 * 应用外壳 —— 1:1 对齐 RN `mobile/App.tsx` + `nav/ShellB.tsx` 的顶层结构。
 *
 * 原版（`App.tsx:238-244`）：
 * - 未配对 → 全屏 `Pair`；已配对 → `Linked` → `ThemedShell` → `NavigationContainer`；
 * - `NavigationContainer` 内只有 `ShellB`，而 `ShellB`（`ShellB.tsx:457-462`）是
 *   `Drawer` 包 `Stack`：**会话 `Chat` 是栈底**，抽屉从左侧滑出覆盖它。
 *
 * 所以这里没有底部 tab：`Navigation` 的**根内容就是会话页**，
 * 团队列表在抽屉里，`BotDetails / GroupDetails / Settings / Needs …` 全部 push 覆盖。
 *
 * 旧版本是「底部 4 档 tab（团队 / 配对 / 设备 / 设置）+ 会话从列表 push」，
 * 与 RN 的导航模型不同，已按用户要求改回一对一。
 */
@Entry
@ComponentV2
struct Index {
  @Local app: AppState = AppState.instance;
  @Local store: TeamStore = TeamStore.instance;
  @Local navStack: NavPathStack = new NavPathStack();
  @Local ready: boolean = false;
  @Local identity: DeviceIdentity | undefined = undefined;
  /** 已经配过至少一台电脑时，「添加电脑」打开的配对页要能取消回来（RN `Pair` 的 `onCancel`）。 */
  @Local canCancelPair: boolean = false;

  /** 抽屉开合。 */
  @Local drawerOpen: boolean = false;
  /** 新建菜单（全屏遮罩 + 底部卡片，对应 RN `DrawerContent` 的 `Modal`）。 */
  @Local newSheetOpen: boolean = false;
  /** 「添加 DSH Agent」进行中（RN `adding`）：按钮置灰 + 右侧小转圈。 */
  @Local adding: boolean = false;
  /** 「添加 DSH Agent」失败文案（RN `addError`）：留在弹层底部，不关弹层。 */
  @Local addError: string = '';
  /** 抽屉宽度：`Math.min(屏宽 * 0.85, 340)`（`ShellB.tsx:421`）。 */
  @Local drawerWidth: number = 340;

  /**
   * 从底部升起的整页。RN `ShellB.tsx:407-412` 把这四页放进
   * `Stack.Group screenOptions={{ presentation:'modal' }}`：
   * `Settings / Needs / NewBot / NewGroup`。它们各自带自己的顶栏
   * （完成 / 完成 / 取消·创建 / 取消·创建），下面的会话保持在原位。
   *
   * 这里用一个独立 `NavPathStack` 承载：覆盖层滑入后 push 路由，
   * 设置里往内跳的子页也落在这条栈上（RN 的 `SettingsStack`）。
   */
  @Local sheetOpen: boolean = false;
  @Local sheetRoute: string = '';
  @Local sheetParam: Object = new Object();
  @Local sheetNav: NavPathStack = new NavPathStack();

  /** 当前会话（栈底那张），切会话 = 改这三个值，不 push（RN 是 `navigate('Chat', params)`）。 */
  @Local chatKind: string = 'bot';
  @Local chatId: string = '';
  @Local chatName: string = '';
  /** Release Notes 自动弹层（T051；升版后首启弹一次）。 */
  @Local notesOpen: boolean = false;
  @Local notesVersion: string = '';
  /** H-14：未捕获异常兜底状态（`pageError` 非空即渲染整页兜底）。 */
  @Local guard: ErrorGuard = ErrorGuard.instance;

  aboutToAppear(): void {
    let screenWidth: number = 360;
    try {
      const d: display.Display = display.getDefaultDisplaySync();
      screenWidth = d.width / d.densityPixels;
    } catch (error) {
      screenWidth = 360;
    }
    this.drawerWidth = Math.min(screenWidth * 0.85, 340);
    // H-14：注册未捕获异常监听（幂等），置 `pageError` 时渲染整页兜底。
    this.guard.register();
    this.bootstrap();
    // 注册深链处理器：冷启动时把 `onCreate` 留下的那条立刻消费掉，
    // 热启动时由 `onNewWant` → `deliverLink` 直接回调。
    this.app.bindLinkHandler((uri: string) => {
      this.applyDeepLink(uri);
    });
    this.syncSurface();
  }

  onPageShow(): void {
    this.app.refreshSystemBars();
    if (this.app.hasComputer) {
      this.store.probe();
    }
  }

  @Monitor('app.themeMode')
  onThemeChanged(): void {
    this.syncSurface();
  }

  @Monitor('app.systemDark')
  onSystemDarkChanged(): void {
    this.syncSurface();
  }

  /** 抽屉是全屏覆盖层，主体用 `home` 色；打开时系统栏底色也要跟着换。 */
  @Monitor('drawerOpen')
  onDrawerChanged(): void {
    this.syncSurface();
  }

  @Monitor('sheetOpen')
  onSheetChanged(): void {
    this.syncSurface();
  }

  /**
   * 状态栏 / 底部手势区的底色 = 当前最上层页面的背景色。
   * 会话、设置等用主题 `bg`，抽屉用 `home`，避免「上下两条」与中间页面差一档。
   */
  private syncSurface(): void {
    const colors = this.app.colors();
    this.app.setSurface(this.drawerOpen ? colors.home : colors.bg);
    // 主题切换时即便 surface 字符串恰好没变，图标明暗也可能需要刷新。
    this.app.refreshSystemBars();
  }

  /** 返回键：先关新建菜单，再关抽屉，否则交给系统（`drawer-back.ts` 同序）。 */
  onBackPress(): boolean {
    if (this.sheetOpen) {
      if (this.sheetNav.size() > 1) {
        this.sheetNav.pop();
      } else {
        this.closeSheet();
      }
      return true;
    }
    if (this.newSheetOpen) {
      this.newSheetOpen = false;
      return true;
    }
    if (this.drawerOpen) {
      this.drawerOpen = false;
      return true;
    }
    return false;
  }

  /** 打开覆盖层：`SheetParam` 把「关掉我 / 在覆盖层里点会话」两条回路交给页面。 */
  private openSheet(route: string): void {
    const param = new SheetParam();
    param.onClose = () => {
      this.closeSheet();
    };
    param.onOpenChat = (kind: string, id: string, name: string) => {
      this.closeSheet();
      this.openChat(kind, id, name);
    };
    this.sheetParam = param;
    this.sheetRoute = route;
    this.sheetOpen = true;
    this.drawerOpen = false;
  }

  private closeSheet(): void {
    this.sheetOpen = false;
    this.sheetRoute = '';
    this.sheetNav.clear();
  }

  private async bootstrap(): Promise<void> {
    try {
      const prefs: Prefs = await readPrefs();
      this.app.applyPrefs(prefs);
    } catch (error) {
    }
    try {
      const identityResult = await loadIdentityWithMeta();
      const identity = identityResult.identity;
      this.identity = identity;
      const computer = await loadActiveComputer();
      if (computer !== undefined) {
        this.store.start(computer, identity);
        this.app.hasComputer = true;
        this.canCancelPair = true;
      } else {
        this.app.hasComputer = false;
      }
      // T051：升版后首启弹一次 Release Notes（RN `checkMobileReleaseNotes` 语义；
      // v0.4.12 的 RN 只留了手动入口，自动 host 未接线 —— 见 D-074）。
      this.showReleaseNotesIfPending(identityResult.existed);
    } catch (error) {
      this.app.hasComputer = false;
    }
    this.ready = true;
  }

  private async showReleaseNotesIfPending(hadExistingIdentity: boolean): Promise<void> {
    try {
      const check: ReleaseNotesCheckResult =
        await checkMobileReleaseNotes(selfVersionName(), hadExistingIdentity);
      if (check.show && check.versions.length > 0) {
        this.notesVersion = check.versions[0];
        this.notesOpen = true;
      }
    } catch (error) {
      // 读不到已见版本就不弹，下次启动再试（RN 同：落盘失败保持未见）。
    }
  }

  /**
   * 深链落地（`App.tsx:159-193` 的 `applyDeepLink`，三段同序）：
   * - `dsbot://pair?code=…` → 进配对并预填；
   * - `dsbot://auth/callback?…` → 云端登录回调：`completeCloudSignIn` 完成登录，
   *   成功且带 `pendingOffer`（登录前在配对的场景）时预填并回配对页续接；
   * - `dsbot://open?kind=…` → 跳会话 / 待办。
   */

  private async applyDeepLink(uri: string): Promise<void> {
    if (isPairLink(uri)) {
      this.app.pairOffer = pairOfferOf(uri);
      // 未配对时本来就在配对页；已配对则强制进一次配对流程（RN `setAdding(true)`）。
      this.app.pairing = !this.app.hasComputer;
      return;
    }
    const authCb = parseMobileAuthCallbackUrl(uri);
    if (authCb !== null) {
      // RN App.tsx:165-173：解析命中就完成登录（失败也吞掉，`.catch(() => null)`；
      // AccountPage 经 onCloudAuthUiChange 自己刷新）。成功且带 pendingOffer
      // （登录前正在配对）时预填并强制回配对页（RN `setOffer` + `setAdding(true)`）。
      let finished: CompleteCloudSignInResult | null;
      try {
        const options = new CompleteCloudSignInOptions();
        options.isWeb = false;
        finished = await completeCloudSignIn(authCb, options);
      } catch (error) {
        finished = null;
      }
      if (finished !== null && finished.ok && finished.pendingOffer !== null &&
        finished.pendingOffer.length > 0) {
        this.app.pairOffer = finished.pendingOffer;
        this.app.pairing = true;
      }
      return;
    }
    const link: OpenChatLink | undefined = parseOpenChatUrl(uri);
    if (link === undefined) {
      return;
    }
    if (link.kind === 'needs') {
      this.openSheet('Needs');
      return;
    }
    this.openChat(link.kind, link.id, '');
  }

  /** 团队到位后落一个默认会话：主 Bot，否则第一个 Bot（`ShellB.tsx:211`）。 */
  @Monitor('store.team')
  onTeamChange(): void {
    this.applyDefaultChat();
  }

  private applyDefaultChat(): void {
    if (this.chatId.length > 0) {
      return;
    }
    const team = this.store.team;
    if (team === undefined) {
      return;
    }
    let fallback: Bot | undefined = undefined;
    for (let i = 0; i < team.bots.length; i += 1) {
      if (team.bots[i].id === team.mainBotId) {
        fallback = team.bots[i];
        break;
      }
    }
    if (fallback === undefined && team.bots.length > 0) {
      fallback = team.bots[0];
    }
    if (fallback !== undefined) {
      this.chatKind = 'bot';
      this.chatId = fallback.id;
      this.chatName = fallback.name;
    }
  }

  private openChat(kind: string, id: string, name: string): void {
    this.chatKind = kind;
    this.chatId = id;
    this.chatName = name;
    this.drawerOpen = false;
  }

  /** 新建菜单里的「加 DSH Agent」（`ShellB.tsx:56-74`）：仅当能力集含 agents 且当前没有 Agent。 */
  private canAddAgent(): boolean {
    const hello = this.store.hello;
    if (hello === undefined || hello.capabilities.indexOf('agents') < 0) {
      return false;
    }
    const team = this.store.team;
    return team === undefined || team.agents === undefined || team.agents.length === 0;
  }

  private async addAgent(): Promise<void> {
    this.adding = true;
    this.addError = '';
    try {
      const agent: Agent = await this.store.chat.addAgent();
      this.newSheetOpen = false;
      this.store.refresh();
      const name: string = agent.name !== undefined && agent.name.length > 0 ? agent.name : 'DSH Agent';
      this.openChat('agent', agent.id, name);
    } catch (error) {
      // RN 的做法（`ShellB.tsx:69-73`）：失败**不关弹层**，红字留在弹层底部。
      this.addError = error instanceof Error ? error.message : String(error);
    } finally {
      this.adding = false;
    }
  }

  @Builder
  navArea() {
    Navigation(this.navStack) {
      ChatPageInternal({
        app: this.app,
        store: this.store,
        nav: this.navStack,
        kind: this.chatKind,
        chatId: this.chatId,
        name: this.chatName,
        onMenu: () => {
          this.drawerOpen = true;
        },
        onBack: () => {
          this.drawerOpen = true;
        }
      })
    }
    .mode(NavigationMode.Stack)
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .width('100%')
    .height('100%')
  }

  @Builder
  sidebar() {
    DrawerContent({
      app: this.app,
      store: this.store,
      current: this.chatId,
      onOpen: (kind: string, id: string, name: string) => {
        this.openChat(kind, id, name);
      },
      onNeeds: () => {
        this.openSheet('Needs');
      },
      onSettings: () => {
        this.openSheet('Settings');
      },
      onNewSheet: () => {
        // v0.4.15（RN `ShellB.tsx:118`）：每次打开新建弹层都清掉上次的失败文案。
        this.addError = '';
        this.newSheetOpen = true;
      }
    })
  }

  @Builder
  newSheetRow(symbol: Resource, label: string, action: () => void, busy: boolean = false) {
    Row({ space: Space.md }) {
      Column() {
        SymbolGlyph(symbol)
          .fontSize(18)
          .fontColor([this.app.colors().ink])
      }
      .width(36)
      .height(36)
      .borderRadius(18)
      .backgroundColor(this.app.colors().hover)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      Text(label)
        .fontSize(16)
        .fontColor(this.app.colors().ink)
        .layoutWeight(1)

      // RN 在行尾放 `ActivityIndicator`（`ShellB.tsx:137`）。
      if (busy) {
        LoadingProgress()
          .width(20)
          .height(20)
          .color(this.app.colors().sub)
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .padding({ left: 14, right: 14 })
    .opacity(busy ? 0.6 : 1)
    .onClick(() => {
      action();
    })
    .accessibilityText(label)
  }

  @Builder
  newSheet() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#40000000')
        .onClick(() => {
          this.newSheetOpen = false;
          this.addError = '';
        })

      Column() {
        this.newSheetRow($r('sys.symbol.plus'), '新建 Bot', () => {
          this.newSheetOpen = false;
          this.openSheet('BotNew');
        })

        Divider()
          .strokeWidth(0.5)
          .color(this.app.colors().hair)
          .margin({ left: 64 })

        this.newSheetRow($r('sys.symbol.person_2'), '新建群聊', () => {
          this.newSheetOpen = false;
          this.openSheet('GroupNew');
        })

        if (this.canAddAgent()) {
          Divider()
            .strokeWidth(0.5)
            .color(this.app.colors().hair)
            .margin({ left: 64 })

          this.newSheetRow($r('sys.symbol.person_2'), '添加 DSH Agent', () => {
            if (!this.adding) {
              this.addAgent();
            }
          }, this.adding)
        }

        // RN `ShellB.tsx:141`：失败红字贴在弹层底部，不关弹层。
        if (this.addError.length > 0) {
          Text(this.addError)
            .fontSize(FontSize.caption)
            .fontColor(this.app.colors().danger)
            .width('100%')
            .padding({ left: 16, right: 16, bottom: 12 })
            .accessibilityText(this.addError)
        }
      }
      .width('100%')
      .borderRadius(16)
      .backgroundColor(this.app.colors().card)
      .border({ width: 0.5, color: this.app.colors().hair })
      .margin({ left: 12, right: 12, bottom: 24 })
    }
    .width('100%')
    .height('100%')
  }

  /**
   * 覆盖层：整屏从底部升起（RN `RISE = slide_from_bottom`），里面是独立的路由栈。
   * `onAppear` 时才 push —— 之前栈对象还没挂到 `Navigation` 上，先 push 会丢。
   */
  @Builder
  sheetHost() {
    Column() {
      Navigation(this.sheetNav) {
        Column()
      }
      .mode(NavigationMode.Stack)
      .hideTitleBar(true)
      .backgroundColor(this.app.colors().bg)
      .width('100%')
      .height('100%')
      .onAppear(() => {
        this.sheetNav.clear();
        this.sheetNav.pushPathByName(this.sheetRoute, this.sheetParam);
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.app.colors().bg)
    .transition(TransitionEffect.OPACITY.combine(TransitionEffect.move(TransitionEdge.BOTTOM)))
  }

  /**
   * H-14 整页兜底：对齐上游 `error-boundary.tsx` 的整页形态 —— 标题 + 可滚动的异常摘要 + 重试。
   * 重试清空 `pageError` 并重新 `bootstrap()`。
   */
  @Builder
  errorFallback() {
    Column() {
      Text('页面出错了')
        .fontSize(FontSize.title)
        .fontColor(this.app.colors().ink)
        .margin({ bottom: 8 })
      Scroll() {
        Text(this.guard.pageError)
          .fontSize(FontSize.small)
          .fontColor(this.app.colors().sub)
          .width('100%')
      }
      .constraintSize({ maxHeight: 160 })
      .width('100%')
      .margin({ bottom: 12 })
      Text('重试')
        .fontSize(FontSize.body)
        .fontColor(this.app.colors().accent)
        .textAlign(TextAlign.Center)
        .constraintSize({ minWidth: 96, minHeight: 44 })
        .padding({ left: 24, right: 24 })
        .borderRadius(22)
        .backgroundColor(this.app.colors().card)
        .border({ width: 0.5, color: this.app.colors().hair })
        .accessibilityText('重试')
        .onClick(() => {
          this.guard.clear();
          void this.bootstrap();
        })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding(24)
    .backgroundColor(this.app.colors().bg)
  }

  build() {
    // 最外层背景延伸到状态栏和底部手势区；内层统一让出安全区，
    // 因而所有页面（会话、抽屉、设置、配对）都共用同一套沉浸式避让。
    // 底色取 `systemBarColor()`：与窗口系统栏同色、且跟随当前顶层页面，
    // 这样即使系统栏的全屏绘制策略在不同机型上有差异，视觉上也无缝。
    Column() {
      Stack({ alignContent: Alignment.TopStart }) {
      if (!this.ready) {
        Column() {
          LoadingProgress()
            .width(40)
            .height(40)
            .color(this.app.colors().accent)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.app.colors().bg)
      } else if (!this.app.hasComputer || this.app.pairing) {
        PairView({
          app: this.app,
          store: this.store,
          canCancel: this.app.hasComputer || this.canCancelPair,
          onCancel: () => {
            this.app.pairing = false;
            this.app.pairOffer = '';
            this.app.hasComputer = true;
          },
          onPaired: () => {
            this.app.pairing = false;
            this.app.pairOffer = '';
            this.app.hasComputer = true;
            this.canCancelPair = true;
            this.applyDefaultChat();
          }
        })
      } else {
        AppDrawer({
          app: this.app,
          panelWidth: this.drawerWidth,
          open: this.drawerOpen,
          onOpenChange: (open: boolean) => {
            this.drawerOpen = open;
          },
          body: () => {
            this.navArea();
          },
          content: () => {
            this.sidebar();
          }
        })
      }

      if (this.sheetOpen) {
        this.sheetHost()
      }

      if (this.newSheetOpen) {
        this.newSheet()
      }

      if (this.notesOpen) {
        ReleaseNotesSheet({
          app: this.app,
          version: this.notesVersion,
          lang: this.app.lang,
          onClose: () => {
            this.notesOpen = false;
          }
        })
      }

      // H-14：整页兜底（对应上游错误边界的「整页」形态）——`pageError` 非空时全屏覆盖。
      if (this.guard.pageError.length > 0) {
        this.errorFallback()
      }
      }
      .width('100%')
      .height('100%')
      .padding({
        top: this.app.safeTop,
        bottom: this.app.safeBottom,
        left: this.app.safeLeft,
        right: this.app.safeRight
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.app.systemBarColor())
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT, SafeAreaType.KEYBOARD])
  }
}
