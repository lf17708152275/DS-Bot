import { Palette, Theme } from './Theme';
import { themedPalette } from './ThemePalette';
import { Prefs, THEME_SYSTEM, LANG_ZH, ENTER_NEWLINE } from '../data/Models';

@ObservedV2
export class AppState {
  private static _instance: AppState | undefined = undefined;
  static get instance(): AppState {
    if (AppState._instance === undefined) {
      AppState._instance = new AppState();
    }
    return AppState._instance;
  }

  @Trace themeMode: string = THEME_SYSTEM;
  @Trace lang: string = LANG_ZH;
  /** 回车键三态：`ENTER_FOLLOW` / `ENTER_SEND` / `ENTER_NEWLINE`（`enter-key.ts:6`）。 */
  @Trace enterToSend: string = ENTER_NEWLINE;
  @Trace systemDark: boolean = false;
  /** T048 多主题：电脑端团队 prefs 的主题名 / 主色 / 自带主题表（D-072）。 */
  @Trace teamTheme: string = '';
  @Trace teamAccent: string = '';
  @Trace teamThemesRev: number = 0;
  private teamThemes: Record<string, Object> = {};
  /** colors() 结果缓存（主题/明暗不变时复用，见 colors()）。 */
  private paletteCache: Palette = new Palette();
  private paletteCacheKey: string = '';
  @Trace hasComputer: boolean = false;
  /**
   * 调试模式（原 `teleShow`）。关闭时全局隐藏 RTT / 心跳 / 遥测条等诊断信息，
   * 只留产品态内容；开关在「设置 → 连接诊断」。**代码保留**，打开即恢复全部诊断展示。
   */
  @Trace debugMode: boolean = false;
  @Trace animationEnabled: boolean = true;
  @Trace useColorNames: boolean = true;
  /** 应用内横幅：RN 缺省为开（`notifications.ts:93`）。 */
  @Trace banners: boolean = true;
  /**
   * 当前正在看的会话，形如 `bot:<id>` / `room:<id>`；空串表示没在看任何会话。
   * 由 `pages/ChatPage.ets` 维护，供 `NoticeCenter` 做前台抑制 —— RN 只在
   * **同一条会话**可见时不弹（`ShellB.tsx:353`）。
   */
  @Trace activeChatId: string = '';
  /**
   * 应用在前台与否（T023）：`EntryAbility.onForeground/onBackground` 维护。
   * 会话页盯住它做敏感草稿的退后台擦除（RN `AppState.addEventListener('change')`，
   * `Chat.tsx:383`：state !== 'active' 即 wipeAll）。
   */
  @Trace appForeground: boolean = true;
  /**
   * 待处理的深链（`dsbot://pair?…` / `dsbot://open?…`）。由 `EntryAbility` 在
   * `onCreate` / `onNewWant` 写入，`Index` 消费后立刻清空。
   */
  @Trace pendingLink: string = '';
  /** 沉浸式布局下的系统安全区（vp）：背景画到栏下，内容仍避让状态栏/手势区。 */
  @Trace safeTop: number = 0;
  @Trace safeBottom: number = 0;
  @Trace safeLeft: number = 0;
  @Trace safeRight: number = 0;
  /**
   * 状态栏 / 底部手势区的底色。
   *
   * 之前两个系统栏设成透明，由根布局的 `bg` 透出来；但抽屉用的是 `home` 色、
   * 会话页用的是 `bg` 色，于是「上下两条」永远和「当前页面主体」差一档，
   * 深色下尤其明显。这里改成跟随最上层页面：抽屉开 → `home`，其余 → `bg`。
   * 空串表示尚未指定，回退到主题 `bg`。
   */
  @Trace surface: string = '';
  private systemBarsUpdater: ((dark: boolean) => void) | undefined = undefined;
  /** 已配对时收到 `dsbot://pair` 的预填串（`App.tsx:137` 的 `setOffer`）。 */
  @Trace pairOffer: string = '';
  /** 已配对时是否强制进配对流程（`setAdding(true)`）。 */
  @Trace pairing: boolean = false;
  /**
   * 深链处理器（`Index` 注册）。`EntryAbility.onNewWant` 时 `Index` 早已挂载，
   * 直接回调比靠 `@Monitor` 盯一个 @Trace 字段更可靠（实测后者在热启动时不触发）。
   */
  private linkHandler: ((uri: string) => void) | undefined = undefined;

  /** `EntryAbility` 入口：有处理器直接投递，否则先存起来等 `Index` 注册后取。 */
  deliverLink(uri: string): void {
    if (uri.length === 0) {
      return;
    }
    this.pendingLink = uri;
    this.drainLink();
  }

  /** `Index` 挂载时注册处理器，并立刻消费冷启动留下的那条。 */
  bindLinkHandler(handler: (uri: string) => void): void {
    this.linkHandler = handler;
    this.drainLink();
  }

  private drainLink(): void {
    const handler = this.linkHandler;
    const uri = this.pendingLink;
    if (handler === undefined || uri.length === 0) {
      return;
    }
    this.pendingLink = '';
    handler(uri);
  }

  /** 系统栏与根布局共用的底色：跟随顶层页面，未指定时回退到主题 `bg`。 */
  systemBarColor(): string {
    return this.surface.length > 0 ? this.surface : this.colors().bg;
  }

  /** 顶层页面切换（抽屉 / 覆盖层 / 主题）时同步系统栏底色。 */
  setSurface(color: string): void {
    if (this.surface === color) {
      return;
    }
    this.surface = color;
    this.refreshSystemBars();
  }

  /** `EntryAbility` 注入窗口系统栏刷新能力，页面切主题时不必重建 Ability。 */
  bindSystemBars(updater: (dark: boolean) => void): void {
    this.systemBarsUpdater = updater;
  }

  refreshSystemBars(): void {
    if (this.systemBarsUpdater !== undefined) {
      this.systemBarsUpdater(this.isDark());
    }
  }

  applyWindowInsets(top: number, bottom: number, left: number, right: number): void {
    this.safeTop = Math.max(0, top);
    this.safeBottom = Math.max(0, bottom);
    this.safeLeft = Math.max(0, left);
    this.safeRight = Math.max(0, right);
  }

  colors(): Palette {
    // 1:1 对齐 RN `palette(dark, prefs)`（`shared/theme-palette.js`）：**默认就是 deepseek 色板**，
    // 团队 prefs 里指定了主题名 / accent / 自带主题时覆盖（2026-12-17 取消 D-072 的灰度分支）。
    // colors() 在 build 里调用极频繁，按「明暗 + 主题名 + accent + 版本号」缓存同一实例。
    const dark = this.isDark();
    const key = (dark ? '1' : '0') + '|' + this.teamTheme + '|' + this.teamAccent + '|' +
      String(this.teamThemesRev);
    if (key !== this.paletteCacheKey) {
      this.paletteCache = themedPalette(dark, this.teamTheme, this.teamAccent, this.teamThemes);
      this.paletteCacheKey = key;
    }
    return this.paletteCache;
  }

  /** 团队 prefs 的主题设置（T048）：由 `TeamStore.applyState` 在 state 落地后下发。 */
  setTeamTheme(theme: string, accent: string, themes: Record<string, Object>): void {
    this.teamTheme = theme === 'system' ? '' : theme;
    this.teamAccent = accent;
    this.teamThemes = themes;
    this.teamThemesRev += 1;
  }

  /** 断开 / 换电脑：回到默认（deepseek）色板。 */
  clearTeamTheme(): void {
    if (this.teamTheme.length === 0 && this.teamAccent.length === 0 &&
      Object.keys(this.teamThemes).length === 0) {
      return;
    }
    this.teamTheme = '';
    this.teamAccent = '';
    this.teamThemes = {};
    this.teamThemesRev += 1;
  }

  /** 深色模式：角色墨色要取 `INKS[color][1]`（`inks.js` 的双档表）。 */
  isDark(): boolean {
    return Theme.wantsDark(this.themeMode, this.systemDark);
  }

  applyPrefs(prefs: Prefs): void {
    this.themeMode = prefs.theme;
    this.lang = prefs.lang;
    this.enterToSend = prefs.enterToSend;
    // 缺省关闭：链路已通，诊断信息默认不上屏。旧存档里的 `teleShow` 键不再读取，
    // 因此升级上来的机器也会回到「关闭」态，需要时在「连接诊断」里打开。
    this.debugMode = prefs.debugMode !== undefined ? prefs.debugMode : false;
    this.animationEnabled = prefs.animationEnabled !== undefined ? prefs.animationEnabled : true;
    this.useColorNames = prefs.useColorNames !== undefined ? prefs.useColorNames : true;
    this.banners = prefs.banners !== undefined ? prefs.banners : true;
    // 偏好可能在窗口配置完成之后才读到（冷启动竞态），补齐一次系统栏底色。
    this.refreshSystemBars();
  }
}