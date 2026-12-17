// 设置根页 —— 1:1 对齐 RN `mobile/src/screens/Settings.tsx:65-109`。
//
// 两段，与 RN 完全同序：
// - 「手机」：电脑 → DS Bot → 外观 → 语言 → 通知 → 应用更新 → 回车发送
// - 「团队」：模型 → 连接器 → 能力 → 用量 → 密钥 → 位置 → 更新与诊断 → 关于
//
// 「DS Bot」行（RN Settings.tsx:77-82）：值 = 会话用户名/邮箱或登录状态，
// 链路报账号类错误（未登录态）时值染 danger；onCloudAuthChange 订阅刷新。
//
// 形态也对齐了：RN 的 `SettingsSheet` 是一个 Sheet 里的**独立栈**，根屏自带
// `SheetHeader`（标题居中 + 右侧「完成」），往内 push 的子页有自己的返回行。
// 所以这里不再有自造的「设置 + 连接状态」标题栏，也不再挂「连接诊断」「团队设置」
// 这类 RN 没有的入口（它们按 D-024 / D-025 的回滚要求已删除）。

import { bundleManager } from '@kit.AbilityKit';
import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import {
  Prefs,
  THEME_SYSTEM,
  THEME_LIGHT,
  THEME_DARK,
  LANG_ZH,
  LANG_EN,
  ENTER_FOLLOW,
  ENTER_SEND,
  ENTER_NEWLINE
} from '../../data/Models';
import { enterMode } from '../../common/EnterKey';
import { SheetParam } from '../../common/SheetParam';
import { writePrefs } from '../../data/Store';
import { NoticeCenter, NoticePrefs, PERM_DENIED } from '../../services/NoticeCenter';
import { FontSize, Space } from '../../common/Theme';
import { SheetHeader } from '../../view/SheetHeader';
import { MgmtRow, MgmtDivider, MgmtSegmented, SegOption } from '../../view/MgmtUI';
import { StoredCloudSession, loadCloudSession, onCloudAuthChange } from '../../data/CloudAuth';

const LANG_SYSTEM: string = 'system';

/**
 * 分段行必须做成组件，不能用 `@Builder` 包一层。
 *
 * ArkUI 的 `@Builder` 基本类型参数是**按值传递**：`this.segmented(..., this.app.themeMode, ...)`
 * 里的 `value` 只在首次构建求值一次，之后 `app.themeMode` 变了也不会刷新内部 UI。
 * 实测表现就是：切外观 → 整页颜色都跟着变了，唯独选中色块还停在旧档位（D-033）。
 * 改成 `@ComponentV2` 后 `value` 是 `@Param`，父 build 直接读 `app.*` 的 `@Trace` 字段，
 * 依赖链完整，选中态与主题色一起刷新。
 */
@ComponentV2
struct SettingsSegmented {
  @Param app: AppState = AppState.instance;
  @Param label: string = '';
  @Param options: SegOption[] = [];
  @Param value: string = '';
  @Param onPick: (id: string) => void = () => undefined;

  build() {
    // RN `SettingsChoice`：整块 paddingH 16 / paddingV 12，label 与轨道间距 8。
    // 轨道自身带 top/bottom 8 的内边距，所以这里只补差值（上 12、下 4）。
    Column() {
      Text(this.label)
        .fontSize(FontSize.body)
        .fontColor(this.app.colors().ink)
        .padding({ left: Space.lg, right: Space.lg })
      MgmtSegmented({ app: this.app, options: this.options, value: this.value, onPick: this.onPick })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: Space.md, bottom: Space.xs })
  }
}

@ComponentV2
export struct SettingsHomePage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Param nav: NavPathStack = new NavPathStack();
  /** 覆盖层的「完成」：由 `Index` 通过 `SheetParam` 注入，收起整个 Sheet。 */
  @Param onClose: () => void = () => undefined;

  @Local appVersion: string = '';
  @Local notifyOn: boolean = true;
  /** 云账号会话（RN Settings.tsx:19 `cloudSession`；「DS Bot」行的值来源）。 */
  @Local cloudSession: StoredCloudSession | null = null;
  private offAccount: (() => void) | undefined = undefined;

  aboutToAppear(): void {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      if (info !== undefined && info.versionName.length > 0) {
        this.appVersion = 'v' + info.versionName;
      }
    } catch (error) {
      this.appVersion = 'v—';
    }
    NoticeCenter.instance.ensurePrefs().then((snapshot: NoticePrefs) => {
      this.notifyOn = snapshot.enabled;
    }).catch((): void => undefined);
    this.loadAccount();
    this.offAccount = onCloudAuthChange((): void => {
      this.loadAccount();
    });
  }

  aboutToDisappear(): void {
    if (this.offAccount !== undefined) {
      this.offAccount();
      this.offAccount = undefined;
    }
  }

  /** RN Settings.tsx:35 的 `loadAccount`。 */
  private loadAccount(): void {
    loadCloudSession().then((session: StoredCloudSession | null): void => {
      this.cloudSession = session;
    }, (): void => undefined);
  }

  /** 链路错误是否账号类（RN `authError`：link 只在 ACCOUNT_AUTH_* 时置位）。 */
  private isAccountAuthError(): boolean {
    const code = this.store.error;
    return code === 'ACCOUNT_AUTH_REQUIRED' || code === 'ACCOUNT_AUTH_EXPIRED' ||
      code === 'ACCOUNT_AUTH_INVALID';
  }

  /**
   * RN `Settings.tsx:51-60` 的 `notifSummary`：
   *   未开启 → 关(t('Off'))
   *   系统通知被拒 → 关（RN android 分支 permStatus==='Off' 时同样落 t('Off')）
   *   其余 → 开启(t('On'))
   *
   * 已知差异（D-086）：RN android 还有 `bgMode` 两档（instant→实时保活 / periodic→定时同步），
   * 那是 Android 后台服务语义，鸿蒙端不做后台同步（D-003），故不显示这两档，统一落到「开启」。
   */
  private notifSummary(): string {
    if (!this.notifyOn) {
      return '关';
    }
    if (NoticeCenter.instance.permission === PERM_DENIED) {
      return '关';
    }
    return '开启';
  }

  /** RN Settings.tsx:70-72 的 `accountSummary`。 */
  private accountSummary(): string {
    if (this.cloudSession !== null) {
      const user = this.cloudSession.user;
      if (user !== null && user.displayName !== null && user.displayName.length > 0) {
        return user.displayName;
      }
      if (user !== null && user.email !== null && user.email.length > 0) {
        return user.email;
      }
      return '已登录';
    }
    return this.isAccountAuthError() ? '需要登录' : '登录';
  }

  /** 写回本地偏好：`Prefs` 是整份写，未列出的字段沿用 app 现值。 */
  private persist(): void {
    const prefs = new Prefs();
    prefs.theme = this.app.themeMode;
    prefs.lang = this.app.lang;
    prefs.enterToSend = this.app.enterToSend;
    prefs.debugMode = this.app.debugMode;
    prefs.animationEnabled = this.app.animationEnabled;
    prefs.useColorNames = this.app.useColorNames;
    prefs.banners = this.app.banners;
    writePrefs(prefs);
  }

  private themeOptions(): SegOption[] {
    return [
      new SegOption(THEME_SYSTEM, '系统'),
      new SegOption(THEME_LIGHT, '浅色'),
      new SegOption(THEME_DARK, '深色')
    ];
  }

  private langOptions(): SegOption[] {
    return [
      new SegOption(LANG_SYSTEM, '跟随系统'),
      new SegOption(LANG_ZH, '简体中文'),
      new SegOption(LANG_EN, 'English')
    ];
  }

  /**
   * 回车键三档（`mobile/src/screens/chat/enter-key.ts:6`）：跟随电脑 / 总是发送 / 总是换行。
   * `follow` 时读电脑端的 `team.prefs.enterToSend`；另两档忽略电脑端。
   */
  private enterOptions(): SegOption[] {
    return [
      new SegOption(ENTER_FOLLOW, '跟随电脑'),
      new SegOption(ENTER_SEND, '总是发送'),
      new SegOption(ENTER_NEWLINE, '总是换行')
    ];
  }

  private enterValue(): string {
    return enterMode(this.app.enterToSend);
  }

  private langValue(): string {
    return this.app.lang.length === 0 ? LANG_SYSTEM : this.app.lang;
  }

  /** 分组标题：11/ink3、字距 0.6，与 RN `SettingsSection` 的 label 同规格。 */
  @Builder
  sectionTitle(label: string) {
    Text(label)
      .fontSize(11)
      .fontColor(this.app.colors().ink2)
      .letterSpacing(0.6)
      .width('100%')
      .padding({ left: Space.xs, top: Space.lg, bottom: 6 })
  }

  build() {
    Column() {
      // 覆盖层根屏的顶栏：「设置」+「完成」（RN `SettingsHome` 的 SheetHeader）。
      SheetHeader({
        app: this.app,
        title: '设置',
        rightLabel: '完成',
        strong: true,
        onRight: () => {
          this.onClose();
        }
      })

      Scroll() {
        Column() {
          // ---------------------------------------------------------- 手机
          this.sectionTitle('手机')
          Column() {
              MgmtRow({
                app: this.app,
                label: '电脑',
                value: this.store.computerName(),
                showChevron: true,
                onTap: () => {
                  // 「添加电脑」要从这个子页里收掉整个设置覆盖层，否则不透明的
                  // 全屏 sheet 会盖住切出来的配对页。把关闭回路随路由传下去。
                  const param = new SheetParam();
                  param.onClose = () => {
                    this.onClose();
                  };
                  this.nav.pushPathByName('Computers', param);
                }
              })
              MgmtDivider({ app: this.app })

              MgmtRow({
                app: this.app,
                label: 'DS Bot',
                value: this.accountSummary(),
                valueColor: this.cloudSession === null && this.isAccountAuthError()
                  ? this.app.colors().danger : '',
                showChevron: true,
                onTap: () => {
                  this.nav.pushPathByName('Account', new Object());
                }
              })
              MgmtDivider({ app: this.app })

              // 外观：RN `Settings.tsx:83-84` 的 `Choice` 只有 system/light/dark 三档（本地明暗偏好）。
              // 主题名 / accent / 自带主题表（`prefs.themes`）是**电脑端**的团队设置，手机端
              // 不设选择器、随 `team.prefs` 自动跟随（T048 多主题引擎，D-072 / T049）。
              SettingsSegmented({
                app: this.app,
                label: '外观',
                options: this.themeOptions(),
                value: this.app.themeMode,
                onPick: (id: string) => {
                  this.app.themeMode = id;
                  this.persist();
                }
              })
              MgmtDivider({ app: this.app })

              SettingsSegmented({
                app: this.app,
                label: '语言',
                options: this.langOptions(),
                value: this.langValue(),
                onPick: (id: string) => {
                  this.app.lang = id;
                  this.persist();
                }
              })
              MgmtDivider({ app: this.app })

              MgmtRow({
                app: this.app,
                label: '通知',
                value: this.notifSummary(),
                showChevron: true,
                onTap: () => {
                  this.nav.pushPathByName('SetNotices', new Object());
                }
              })
              MgmtDivider({ app: this.app })

              MgmtRow({
                app: this.app,
                label: '应用更新',
                value: this.appVersion,
                showChevron: true,
                onTap: () => {
                  this.nav.pushPathByName('SetAppUpdate', new Object());
                }
              })
              MgmtDivider({ app: this.app })

              SettingsSegmented({
                app: this.app,
                label: '回车发送消息',
                options: this.enterOptions(),
                value: this.enterValue(),
                onPick: (id: string) => {
                  this.app.enterToSend = enterMode(id);
                  this.persist();
                }
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .backgroundColor(this.app.colors().card)
          .borderRadius(12)
          .border({ width: 0.5, color: this.app.colors().line })
          .clip(true)

          // ---------------------------------------------------------- 团队
          // RN `Settings.tsx:98-107`：电脑端设置页按电脑端的顺序排在这里。
          this.sectionTitle('团队')
          Column() {
              MgmtRow({
                app: this.app, label: '模型', showChevron: true, onTap: () => {
                  this.nav.pushPathByName('SetProviders', new Object());
                }
              })
              MgmtDivider({ app: this.app })
              MgmtRow({
                app: this.app, label: '连接器', showChevron: true, onTap: () => {
                  this.nav.pushPathByName('SetConnectors', new Object());
                }
              })
              MgmtDivider({ app: this.app })
              MgmtRow({
                app: this.app, label: '能力', showChevron: true, onTap: () => {
                  this.nav.pushPathByName('SetCapabilities', new Object());
                }
              })
              MgmtDivider({ app: this.app })
              MgmtRow({
                app: this.app, label: '用量', showChevron: true, onTap: () => {
                  this.nav.pushPathByName('TeamUsage', new Object());
                }
              })
              MgmtDivider({ app: this.app })
              MgmtRow({
                app: this.app, label: '密钥', showChevron: true, onTap: () => {
                  this.nav.pushPathByName('Secrets', new Object());
                }
              })
              MgmtDivider({ app: this.app })
              MgmtRow({
                app: this.app, label: '位置', showChevron: true, onTap: () => {
                  this.nav.pushPathByName('SetLocation', new Object());
                }
              })
              MgmtDivider({ app: this.app })
              MgmtRow({
                app: this.app, label: '更新与诊断', showChevron: true, onTap: () => {
                  this.nav.pushPathByName('SetUpdates', new Object());
                }
              })
              MgmtDivider({ app: this.app })
              MgmtRow({
                app: this.app, label: '关于 DS Bot', showChevron: true, onTap: () => {
                  this.nav.pushPathByName('SetAbout', new Object());
                }
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .backgroundColor(this.app.colors().card)
          .borderRadius(12)
          .border({ width: 0.5, color: this.app.colors().line })
          .clip(true)

          Column().height(Space.xl)
        }
        .width('100%')
        .padding({ left: 14, right: 14 })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.app.colors().bg)
  }
}

/**
 * 路由壳：`router_map.json` 的 `Settings` 指向本文件的 `SettingsBuilder`。
 * 页面由 `Index` 的覆盖层 push 进来，`SheetParam` 里的 `onClose` 从这里透传下去。
 */
@ComponentV2
struct SettingsRoutePage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  build() {
    NavDestination() {
      SettingsHomePage({
        app: this.app,
        store: this.store,
        nav: this.nav,
        onClose: () => {
          this.close();
        }
      })
    }
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
    })
    // Navigation 会先于外层 Index 消费系统返回。根设置页必须自己接住：
    // 还有子页就 pop 一层，已在根页则关闭整个覆盖层；否则系统返回会把
    // 根页也弹走，留下没有路由内容的空白 Navigation。
    .onBackPressed((): boolean => {
      if (this.nav.size() > 1) {
        this.nav.pop();
      } else {
        this.close();
      }
      return true;
    })
  }

  private close(): void {
    if (this.param instanceof SheetParam) {
      (this.param as SheetParam).onClose();
    } else {
      this.nav.pop();
    }
  }
}

@Builder
export function SettingsBuilder(name: string, param: Object) {
  SettingsRoutePage({ param: param })
}
