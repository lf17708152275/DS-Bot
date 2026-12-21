import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { display, window } from '@kit.ArkUI';
import { AppState } from '../common/AppState';
import { Globals } from '../common/Globals';
import { SecureStore } from '../data/SecureStore';
import { readPrefs } from '../data/Store';
import { TeamStore } from '../data/TeamStore';
import { Prefs } from '../data/Models';
import { NoticeCenter } from '../services/NoticeCenter';
import { BackgroundPolicy } from '../services/BackgroundPolicy';
import { CrashLog } from '../services/CrashLog';

const DOMAIN = 0x4453;
const TAG = 'EntryAbility';

/** ArkTS 的 `@kit.ArkUI` 未导出窗口 `SystemBarProperties` 类型，按 SDK 定义做结构兼容。 */
interface WindowBarProperties {
  statusBarColor?: string;
  isStatusBarLightIcon?: boolean;
  navigationBarColor?: string;
  isNavigationBarLightIcon?: boolean;
  enableStatusBarAnimation?: boolean;
  enableNavigationBarAnimation?: boolean;
}

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | undefined = undefined;
  /** 沉浸式后 TYPE_SYSTEM 的 topRect 会归零，先保存非沉浸式时量到的状态栏高度。 */
  private measuredStatusBar: number = 0;
  private avoidAreaHandler: (area: window.AvoidAreaOptions) => void = (area: window.AvoidAreaOptions) => {
    // 键盘高度绝不能进手动 inset：沉浸式全屏下 ArkUI 自己会做键盘避让（OFFSET），
    // 这里再把 TYPE_KEYBOARD 垫进 `safeBottom` 就是双重避让 —— 输入栏被抬高两次，
    // 和键盘之间留出一整块窗口底色的空白。只处理系统栏/手势条/Cutout。
    if (area.type === window.AvoidAreaType.TYPE_KEYBOARD) {
      return;
    }
    this.applyAvoidArea(area.area);
  };

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onCreate');
    Globals.setContext(this.context);
    SecureStore.setContext(this.context);
    // 崩溃日志采集必须最早装：上次运行遗留的崩溃事件在本次 onCreate 之后随时会回调，
    // 订阅晚了就漏了。`install()` 幂等，且异步写盘不阻塞启动。
    CrashLog.install();
    // 冷启动走深链（通知点按 / 扫码 / 浏览器云端登录回调 `dsbot://auth/callback?…`）时，
    // 把 uri 交给 `Index` 落地（RN `App.tsx:212` 的 `Linking.getInitialURL` 冷启路径）。
    EntryAbility.takeLink(want);
  }

  /**
   * 热启动：应用已在前台/后台时再收到 `dsbot://…`（配对 / 会话 / 登录回调），
   * 系统不会重建 Ability，只会回调 `onNewWant`。这里同样把 uri 交给 `Index`
   * （RN `App.tsx:239` 的 `Linking.addEventListener('url')` 热启路径）。
   */
  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onNewWant');
    EntryAbility.takeLink(want);
  }

  /**
   * 深链分发（冷/热同一条路）：`want.uri` 原样交给 `AppState.deliverLink`，
   * 由 `Index.applyDeepLink` 按 RN `App.tsx:159-193` 的顺序分流 ——
   * `dsbot://pair` → 配对预填；`dsbot://auth/callback?…` → 云端登录回调编排
   * （`parseMobileAuthCallbackUrl` + `completeCloudSignIn`）；`dsbot://open?…` → 跳会话。
   */
  private static takeLink(want: Want): void {
    const uri = want.uri;
    if (uri === undefined || uri.length === 0) {
      return;
    }
    hilog.info(DOMAIN, TAG, 'deep link: %{public}s', uri);
    AppState.instance.deliverLink(uri);
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageCreate');
    try {
      const dark = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      AppState.instance.systemDark = dark;
    } catch (error) {
      AppState.instance.systemDark = false;
    }
    readPrefs().then((prefs: Prefs) => {
      AppState.instance.applyPrefs(prefs);
    }).catch((error: Error) => {
      hilog.error(DOMAIN, TAG, 'Failed to read prefs: %{public}s', error.message);
    });

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'Succeeded in loading the content.');
      this.configureImmersiveWindow(windowStage);
      // 通知轮询必须随应用启动就起来，不能等用户进过通知设置页才开。
      // `start()` 是幂等的，通知设置页里那次调用不会重复起。
      NoticeCenter.instance.start();
    });

    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }
  }

  /**
   * 沉浸式：页面背景延伸至状态栏和底部手势区，两个系统栏本身保持可见。
   * 安全区尺寸交给 AppState，根布局统一避让，避免输入框/齿轮被手势区遮挡。
   *
   * 系统栏底色不再用透明：透明时栏下露出的是窗口背景（跟随系统深浅色），
   * 而应用内主题是用户自己切的，两者不同步就会在深色页上留下浅色带。
   * 现在统一取 `AppState.systemBarColor()`（跟随最上层页面的实色），
   * 同时根布局也画同一个颜色 —— 无论全屏模式是否让系统栏绘制生效都能融合。
   */
  private async configureImmersiveWindow(windowStage: window.WindowStage): Promise<void> {
    try {
      const win = windowStage.getMainWindowSync();
      this.mainWindow = win;
      const before = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      this.measuredStatusBar = before.visible ? this.toVp(before.topRect.height) : 0;
      await win.setWindowLayoutFullScreen(true);
      const bar: string = AppState.instance.systemBarColor();
      const properties: WindowBarProperties = {};
      properties.statusBarColor = bar;
      properties.navigationBarColor = bar;
      properties.isStatusBarLightIcon = AppState.instance.isDark();
      properties.isNavigationBarLightIcon = AppState.instance.isDark();
      properties.enableStatusBarAnimation = true;
      properties.enableNavigationBarAnimation = true;
      win.setWindowSystemBarProperties(properties);
      AppState.instance.bindSystemBars((dark: boolean) => {
        const next: WindowBarProperties = {};
        const current: string = AppState.instance.systemBarColor();
        next.statusBarColor = current;
        next.navigationBarColor = current;
        next.isStatusBarLightIcon = dark;
        next.isNavigationBarLightIcon = dark;
        win.setWindowSystemBarProperties(next);
      });
      AppState.instance.refreshSystemBars();
      this.applyAvoidArea(win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM));
      win.on('avoidAreaChange', this.avoidAreaHandler);
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'immersive window failed: %{public}s',
        error instanceof Error ? error.message : String(error));
    }
  }

  /** px → vp（全局 px2vp 已弃用；按当前显示密度等价换算）。 */
  private toVp(px: number): number {
    try {
      const d: display.Display = display.getDefaultDisplaySync();
      return px / d.densityPixels;
    } catch (error) {
      return px;
    }
  }

  private applyAvoidArea(area: window.AvoidArea): void {
    const reportedTop = area.visible ? this.toVp(area.topRect.height) : 0;
    // 沉浸式后系统返回的 topRect 为 0，但状态栏仍然显示；沿用进入沉浸式前的测量值。
    const top = reportedTop > 0 ? reportedTop : this.measuredStatusBar;
    const bottom = area.visible ? this.toVp(area.bottomRect.height) : 0;
    const left = area.visible ? this.toVp(area.leftRect.width) : 0;
    const right = area.visible ? this.toVp(area.rightRect.width) : 0;
    hilog.info(DOMAIN, TAG, 'avoid area status=%{public}d top=%{public}d bottom=%{public}d',
      Math.round(this.measuredStatusBar), Math.round(top), Math.round(bottom));
    AppState.instance.applyWindowInsets(top, bottom, left, right);
  }

  onWindowStageDestroy(): void {
    if (this.mainWindow !== undefined) {
      const win = this.mainWindow;
      this.mainWindow = undefined;
      // 窗口可能已被系统销毁（如内存回收 / 快速 stop-start 竞态）：此时 off() 抛
      // `1300002 The window is not created or destroyed`，未捕获会让整个进程 jscrash。
      // 清理失败无所谓（监听随窗口消亡），关键是别把正常退场变成崩溃。
      try {
        win.off('avoidAreaChange', this.avoidAreaHandler);
      } catch (error) {
        hilog.warn(DOMAIN, TAG, 'window off failed: %{public}s',
          error instanceof Error ? error.message : String(error));
      }
    }
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageDestroy');
  }

  /** 系统深浅色切换：跟随系统主题时，底色与图标明暗都要跟着换。 */
  onConfigurationUpdate(newConfig: Configuration): void {
    const dark = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppState.instance.systemDark = dark;
    AppState.instance.refreshSystemBars();
    hilog.info(DOMAIN, TAG, 'config colorMode dark=%{public}s', String(dark));
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onForeground');
    AppState.instance.appForeground = true;
    AppState.instance.refreshSystemBars();
    // 先通知后台策略恢复前台状态（取消短时任务、重新评估延迟同步），
    // 再让 TeamStore 探测链路 —— 顺序反了会在重连成功后又被策略当成后台。
    BackgroundPolicy.instance.onAppForeground();
    TeamStore.instance.probe();
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onBackground');
    AppState.instance.appForeground = false;
    // 鸿蒙三方应用保不住长连（进程冻结即断），策略层按 RN 的
    // `BACKGROUND_DISCONNECT_MS = 4000` 语义：先申请短时任务把手上的请求收尾，
    // 宽限期后主动断链。详见 `services/BackgroundPolicy.ets` 的能力边界注释。
    BackgroundPolicy.instance.onAppBackground();
  }
}