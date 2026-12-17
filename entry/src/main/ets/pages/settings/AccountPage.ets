// DS Bot 账号（云账号登录页）—— 1:1 对齐 RN `mobile/src/screens/Account.tsx`（v0.4.12，205 行）。
//
// 结构：
// - 已登录：「账号」段 —— 主行（displayName/email/「已登录」+ 右值 email 或 provider 汇总）
//   + 可选「已登录 | provider 汇总」行 + 「退出登录」行（signOutCloudAuth）；
// - 未登录：「登录」段 —— provider 按钮区（fetchCloudAuthProviders；加载中/空态/按钮三形态）
//   + 待定登录流嵌入 CloudSignInPending（非 compact，错误冒泡到本页横幅）；
// - 错误横幅：页面 error，否则链路错误是三条 ACCOUNT_AUTH_* code 之一时给对应 zh 文案。
//
// 数据流（同 RN）：
// - reload = loadCloudSession + loadPendingCloudSignIn(false)，挂载时跑 + 订阅
//   onCloudAuthUiChange（T034 的 notifySession 也会级联 notifyUi，退出登录后同样触发）；
//   staleness 用 reloadSeq 守卫（RN reloadSeqRef）；
// - discover = 电脑 server（非 demo）→ fetchRelayAuthInfo → authIssuer → fetchCloudAuthProviders
//   （两个读端点都不 reject，RN 也无 catch）；
// - provider 按钮 → beginCloudSignIn → want + startAbility 拉浏览器，打不开给复制链接提示。
//
// 与 RN 的差异（04 台账 D-061）：
// - RN useTeam().{authError, error: linkError} 在本工程是 TeamStore.error 单字段（存 code）：
//   横幅的 `error ?? (authError && linkError)` 落为「页面 error 非空，否则 store.error 是
//   ACCOUNT_AUTH_* 三条之一时给对应 zh 文案」，非账号类链路错误不在此横幅显示（同 RN 条件）；
// - RN CloudProviderIcon 由 `view/Icons.ets` 的自绘 Path 复刻（T055：Google/GitHub/知乎）；
// - RN reload 的 Promise.all 在这里顺序 await（两个读端点不 reject，语义等价）；
// - RN discover 依赖 computer?.server 变化重跑 —— 本页生命周期内电脑不会切换，
//   挂载时跑一次即可（RN 页面存活期内 computer 事实上也不变）。

import { LengthMetrics } from '@kit.ArkUI';
import { Want } from '@kit.AbilityKit';
import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { FontSize, Space } from '../../common/Theme';
import { Globals } from '../../common/Globals';
import { MgmtCard, MgmtDivider, MgmtHeader, MgmtRow, MgmtSectionTitle } from '../../view/MgmtUI';
import { CloudProviderIcon } from '../../view/Icons';
import { CloudSignInPending, signInErrorText } from '../../view/CloudSignInPending';
import {
  BeginCloudSignInOptions,
  CloudAuthProviderEntry,
  DEFAULT_CLOUD_AUTH_ISSUER,
  PendingCloudSignIn,
  StoredCloudSession,
  beginCloudSignIn,
  fetchCloudAuthProviders,
  fetchRelayAuthInfo,
  getLastCloudAuthError,
  loadCloudSession,
  loadPendingCloudSignIn,
  onCloudAuthUiChange,
  signOutCloudAuth,
} from '../../data/CloudAuth';

/** RN `PROVIDER_LABELS`：provider id → 按钮文案（三个名字 zh 无词条、原样透传）。 */
const PROVIDER_LABELS: Record<string, string> = {
  'google': 'Google',
  'github': 'GitHub',
  'zhihu': 'Zhihu',
};

/**
 * 链路账号错误的 zh 文案（RN `link.ts:718-720` 的 `errorText`，i18n.ts:358-360 原词）。
 * TeamStore.error 存的是 code，这里负责 code → 文案。
 */
const ACCOUNT_AUTH_TEXT_ZH: Record<string, string> = {
  'ACCOUNT_AUTH_REQUIRED': '请先登录 DS Bot 账号以使用此中转服务器。',
  'ACCOUNT_AUTH_EXPIRED': '你的 DS Bot 登录已过期，请重新登录。',
  'ACCOUNT_AUTH_INVALID': '你的 DS Bot 登录已失效，请重新登录。',
};

/** 拉起系统浏览器打开授权页（RN `Linking.openURL`；与 CloudSignInPending.ets 同一做法）。 */
function openAuthUrl(url: string): Promise<boolean> {
  const ctx = Globals.context;
  if (ctx === undefined) {
    return Promise.resolve(false);
  }
  const want: Want = { action: 'ohos.want.action.viewData', uri: url };
  try {
    return ctx.startAbility(want).then((): boolean => true, (): boolean => false);
  } catch (error) {
    return Promise.resolve(false);
  }
}

/** RN `errorText(failure)` 的收尾分支：非编码错误按 message 展示。 */
function failureText(failure: Object): string {
  return failure instanceof Error ? failure.message : String(failure);
}

@ComponentV2
export struct AccountPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  /** 云会话（null = 未登录；RN `session`）。 */
  @Local session: StoredCloudSession | null = null;
  /** 待定登录流（RN `pending`；有会话时恒为 null）。 */
  @Local pending: PendingCloudSignIn | null = null;
  /** 探测出的认证 issuer（RN `issuer`）。 */
  @Local issuer: string = DEFAULT_CLOUD_AUTH_ISSUER;
  /** provider 列表（null = 还在加载；RN `providers`）。 */
  @Local providers: CloudAuthProviderEntry[] | null = null;
  @Local busy: boolean = false;
  @Local error: string = '';

  /** reload 的时序守卫（RN `reloadSeqRef`）。 */
  private reloadSeq: number = 0;
  /** discover 的时序守卫。 */
  private discoverSeq: number = 0;
  private disposed: boolean = false;
  private offUiChange: (() => void) | undefined = undefined;

  aboutToAppear(): void {
    this.reload();
    this.offUiChange = onCloudAuthUiChange((): void => {
      this.reload();
    });
    this.discover();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.offUiChange !== undefined) {
      this.offUiChange();
      this.offUiChange = undefined;
    }
  }

  // ------------------------------------------------------------ 动作

  /**
   * RN useEffect#1 的 `reload`：读会话 + 待定流，应用时校验时序。
   * 有会话时清掉 pending（RN `setPending(nextSession ? null : nextPending)`）。
   */
  private async reload(): Promise<void> {
    this.reloadSeq += 1;
    const seq = this.reloadSeq;
    try {
      const nextSession = await loadCloudSession();
      const nextPending = await loadPendingCloudSignIn(false);
      if (this.disposed || seq !== this.reloadSeq) {
        return;
      }
      this.session = nextSession;
      this.pending = nextSession !== null ? null : nextPending;
      const authErr = getLastCloudAuthError();
      if (authErr !== null) {
        this.error = signInErrorText(authErr);
      } else if (nextSession !== null) {
        this.error = '';
      }
    } catch (failure) {
      // RN Promise.all 无 catch（两个读端点不 reject）；这里兜底吞掉，保持现状态。
    }
  }

  /** RN useEffect#2 的 `discover`：电脑 server（非 demo）→ auth-info → providers。 */
  private async discover(): Promise<void> {
    this.discoverSeq += 1;
    const seq = this.discoverSeq;
    let targetIssuer = DEFAULT_CLOUD_AUTH_ISSUER;
    const server = this.store.computerServer();
    if (server.length > 0 && server !== 'demo') {
      const info = await fetchRelayAuthInfo(server);
      if (this.disposed || seq !== this.discoverSeq) {
        return;
      }
      if (info.authIssuer !== undefined) {
        targetIssuer = info.authIssuer;
      }
    }
    if (this.disposed || seq !== this.discoverSeq) {
      return;
    }
    this.issuer = targetIssuer;
    const discovered = await fetchCloudAuthProviders(targetIssuer);
    if (this.disposed || seq !== this.discoverSeq) {
      return;
    }
    this.providers = discovered.providers;
  }

  /** RN `startSignIn`：beginCloudSignIn → 拉起浏览器。 */
  private async startSignIn(provider: string): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.error = '';
    try {
      const options = new BeginCloudSignInOptions();
      options.provider = provider;
      options.issuer = this.issuer;
      options.isWeb = false;
      const url = await beginCloudSignIn(options);
      const opened = await openAuthUrl(url);
      if (!opened) {
        this.error = '无法自动打开浏览器，请复制登录链接后在浏览器中打开。';
      }
    } catch (failure) {
      this.error = signInErrorText(failureText(failure));
    } finally {
      this.busy = false;
    }
  }

  /** RN `handleSignOut`。 */
  private async handleSignOut(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.error = '';
    try {
      await signOutCloudAuth();
    } catch (failure) {
      this.error = signInErrorText(failureText(failure));
    } finally {
      this.busy = false;
    }
  }

  // ------------------------------------------------------------ 展示辅助

  /** 非空 provider 列表（build 里 ForEach 的窄化入口）。 */
  private providerList(): CloudAuthProviderEntry[] {
    return this.providers !== null ? this.providers : [];
  }

  /** provider 按钮文案：RN `t(PROVIDER_LABELS[entry.id] ?? entry.label)`。 */
  private providerLabel(entry: CloudAuthProviderEntry): string {
    const label = PROVIDER_LABELS[entry.id];
    return label !== undefined ? label : entry.label;
  }

  /** 待定流的非空值（CloudSignInPending 的 @Param 不收 null）。 */
  private pendingValue(): PendingCloudSignIn {
    return this.pending !== null ? this.pending : new PendingCloudSignIn();
  }

  /** RN `providerSummary`：user.providers join '，'（RN join ', '）。 */
  private providerSummary(): string {
    const user = this.session !== null ? this.session.user : null;
    if (user === null || user.providers === undefined || user.providers.length === 0) {
      return '';
    }
    const parts: string[] = [];
    for (let i = 0; i < user.providers.length; i += 1) {
      const id = user.providers[i];
      const label = PROVIDER_LABELS[id];
      parts.push(label !== undefined ? label : id);
    }
    return parts.join(', ');
  }

  /** RN 已登录主行 label：`displayName || email || t('Signed in')`。 */
  private accountLabel(): string {
    const user = this.session !== null ? this.session.user : null;
    if (user !== null && user.displayName !== null && user.displayName.length > 0) {
      return user.displayName;
    }
    if (user !== null && user.email !== null && user.email.length > 0) {
      return user.email;
    }
    return '已登录';
  }

  /** RN 已登录主行 value：姓名+邮箱齐全给 email，否则给 providerSummary。 */
  private accountValue(): string {
    const user = this.session !== null ? this.session.user : null;
    if (user !== null && user.displayName !== null && user.email !== null &&
      user.displayName.length > 0 && user.email.length > 0) {
      return user.email;
    }
    return this.providerSummary();
  }

  /** RN「已登录 | providerSummary」行的出现条件。 */
  private showProviderRow(): boolean {
    const user = this.session !== null ? this.session.user : null;
    if (user === null || user.displayName === null || user.email === null ||
      user.displayName.length === 0 || user.email.length === 0) {
      return false;
    }
    return this.providerSummary().length > 0;
  }

  /**
   * 错误横幅文案：RN `error ?? (authError && linkError)`。
   * 页面 error 优先；否则链路错误（store.error 存 code）是账号类时给 zh 文案。
   */
  private bannerText(): string {
    if (this.error.length > 0) {
      return this.error;
    }
    const text = ACCOUNT_AUTH_TEXT_ZH[this.store.error];
    return text !== undefined ? text : '';
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({
          title: 'DS Bot', onBack: () => {
            this.nav.pop();
          }
        })

        Scroll() {
          Column() {
            if (this.session !== null) {
              // -------------------------------------------------- 已登录
              MgmtSectionTitle({ label: '账户' })
              MgmtCard() {
                Column() {
                  MgmtRow({ label: this.accountLabel(), value: this.accountValue() })
                  if (this.showProviderRow()) {
                    MgmtDivider()
                    MgmtRow({ label: '已登录', value: this.providerSummary() })
                  }
                  // RN actionRow：居中的「退出登录」，busy 时半透明禁用。
                  Row() {
                    Text('退出登录')
                      .fontSize(FontSize.body)
                      .fontColor(this.app.colors().danger)
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 50 })
                  .padding({ left: Space.lg, right: Space.lg, top: 12, bottom: 12 })
                  .justifyContent(FlexAlign.Center)
                  .opacity(this.busy ? 0.5 : 1)
                  .enabled(!this.busy)
                  .onClick(() => {
                    this.handleSignOut();
                  })
                }
                .width('100%')
              }
            } else {
              // -------------------------------------------------- 未登录
              MgmtSectionTitle({ label: '登录' })
              MgmtCard() {
                Column() {
                  if (this.providers === null) {
                    // 加载中（RN loadingRow）。
                    Row({ space: 8 }) {
                      LoadingProgress()
                        .width(16)
                        .height(16)
                        .color(this.app.colors().sub)
                      Text('加载中…')
                        .fontSize(13)
                        .fontColor(this.app.colors().sub)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                    .padding({ left: Space.lg, right: Space.lg, top: 14, bottom: 14 })
                  } else if (this.providerList().length === 0) {
                    // 空态：服务器没配任何登录方式。
                    Row() {
                      Text('当前服务器尚未配置可用的登录方式。')
                        .fontSize(13)
                        .fontColor(this.app.colors().ink2)
                    }
                    .width('100%')
                    .padding({ left: Space.lg, right: Space.lg, top: 14, bottom: 14 })
                  } else {
                    // provider 按钮（RN providersWrap：wrap + gap 8 + padding 14）。
                    Flex({
                      wrap: FlexWrap.Wrap,
                      space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) }
                    }) {
                      ForEach(this.providerList(), (entry: CloudAuthProviderEntry) => {
                        Row({ space: 8 }) {
                          CloudProviderIcon({
                            provider: entry.id,
                            markSize: 16,
                            color: this.app.colors().ink,
                            dark: this.app.isDark()
                          })
                          Text(this.providerLabel(entry))
                            .fontSize(FontSize.body)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.app.colors().ink)
                        }
                        .constraintSize({ minHeight: 40 })
                        .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                        .borderRadius(999)
                        .backgroundColor(this.app.colors().hover)
                        .alignItems(VerticalAlign.Center)
                        .justifyContent(FlexAlign.Center)
                        .opacity(this.busy ? 0.5 : 1)
                        .enabled(!this.busy)
                        .onClick(() => {
                          this.startSignIn(entry.id);
                        })
                      }, (entry: CloudAuthProviderEntry) => entry.id)
                    }
                    .width('100%')
                    .padding(14)
                  }
                  // 待定登录流（RN `!isWeb && pending`；错误冒泡到本页横幅）。
                  if (this.pending !== null) {
                    MgmtDivider()
                    CloudSignInPending({
                      palette: this.app.colors(),
                      pending: this.pendingValue(),
                      onError: (message: string): void => {
                        this.error = message;
                      }
                    })
                  }
                }
                .width('100%')
              }
            }

            // 错误横幅（RN `error ?? (authError && linkError)`，danger 小字）。
            if (this.bannerText().length > 0) {
              Text(this.bannerText())
                .fontSize(13)
                .fontColor(this.app.colors().danger)
                .width('100%')
                .padding({ left: Space.md, right: Space.md, top: 12 })
            }

            Column().height(Space.xxl)
          }
          .width('100%')
          .padding({ left: Space.md, right: Space.md })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
    }
    .title('DS Bot')
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
    })
  }
}

@Builder
export function AccountBuilder(name: string, param: Object) {
  AccountPage({ param: param })
}
