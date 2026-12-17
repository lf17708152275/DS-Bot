import { hilog } from '@kit.PerformanceAnalysisKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { resourceManager } from '@kit.LocalizationKit';
import { LengthMetrics } from '@kit.ArkUI';
import { Want } from '@kit.AbilityKit';
import { FontSize, Radius, Space } from '../common/Theme';
import { AppState } from '../common/AppState';
import { Globals } from '../common/Globals';
import { scanQrCode } from '../common/Scanner';
import { TeamStore } from '../data/TeamStore';
import { DeviceIdentity, SavedComputer } from '../data/Models';
import { loadIdentity } from '../data/Store';
import { addComputer } from '../data/Store';
import { parsePairingUri, defaultRelayEndpoint, PairingOffer, PairingError } from '../data/Pairing';
import { openLink, ConnectionError } from '../data/Connection';
import {
  BeginCloudSignInOptions,
  CLOUD_AUTH_PROVIDERS,
  CloudAuthProviderEntry,
  DEFAULT_CLOUD_AUTH_ISSUER,
  PendingCloudSignIn,
  RelayAuthInfo,
  StoredCloudSession,
  beginCloudSignIn,
  fetchCloudAuthProviders,
  fetchRelayAuthInfo,
  getLastCloudAuthError,
  isAccountAuthError,
  loadCloudSession,
  loadPendingCloudSignIn,
  onCloudAuthUiChange,
  signOutCloudAuth,
} from '../data/CloudAuth';
import { StepRail } from '../view/StepRail';
import { SignalDot } from '../view/SignalDot';
import { CloudSignInPending, signInErrorText } from '../view/CloudSignInPending';
import { CloudProviderIcon } from '../view/Icons';

function looksUnsupported(error: Error): boolean {
  const message = error.message.toLowerCase();
  return message.includes('not support') || message.includes('unsupported') || message.includes('801') ||
    message.includes('key agreement');
}

/** RN `PROVIDER_LABELS`：provider id → 按钮文案（与 AccountPage 同源，三个名字原样透传）。 */
const PROVIDER_LABELS: Record<string, string> = {
  'google': 'Google',
  'github': 'GitHub',
  'zhihu': 'Zhihu',
};

/**
 * 链路账号错误的 zh 文案（RN `link.ts:718-720` 的 `errorText`，i18n.ts:358-360 原词；
 * 与 AccountPage 的 ACCOUNT_AUTH_TEXT_ZH 同源）。
 */
const ACCOUNT_AUTH_TEXT_ZH: Record<string, string> = {
  'ACCOUNT_AUTH_REQUIRED': '请先登录 DS Bot 账号以使用此中转服务器。',
  'ACCOUNT_AUTH_EXPIRED': '你的 DS Bot 登录已过期，请重新登录。',
  'ACCOUNT_AUTH_INVALID': '你的 DS Bot 登录已失效，请重新登录。',
};

/** 拉起系统浏览器打开授权页（RN `Linking.openURL`；与 AccountPage 同一做法）。 */
function openAuthUrl(url: string): Promise<boolean> {
  const ctx = Globals.context;
  if (ctx === undefined) {
    return Promise.resolve(false);
  }
  const want: Want = { action: 'ohos.want.action.viewData', uri: url };
  return ctx.startAbility(want).then((): boolean => true, (): boolean => false);
}

/** RN `errorText(failure)` 的收尾分支：非编码错误按 message 展示。 */
function failureText(failure: Object): string {
  return failure instanceof Error ? failure.message : String(failure);
}

/** RN `providers` 初值（Pair.tsx:32-34）：官方三件套映射为 {id, label}。 */
function initialProviders(): CloudAuthProviderEntry[] {
  const list: CloudAuthProviderEntry[] = [];
  for (let i = 0; i < CLOUD_AUTH_PROVIDERS.length; i += 1) {
    const entry = new CloudAuthProviderEntry();
    entry.id = CLOUD_AUTH_PROVIDERS[i];
    const label = PROVIDER_LABELS[entry.id];
    entry.label = label !== undefined ? label : entry.id;
    list.push(entry);
  }
  return list;
}

const STEPS: string[] = ['扫码', '中继', '握手', '完成'];

@ComponentV2
export struct PairView {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  /** 已配过电脑时（「添加电脑」进来）给一条退路，与 RN `Pair` 的 `onCancel` 同义。 */
  @Param canCancel: boolean = false;
  @Event onPaired: () => void = () => undefined;
  @Event onCancel: () => void = () => undefined;
  @Local uri: string = '';
  @Local busy: boolean = false;
  @Local message: string = '';
  @Local identity: DeviceIdentity | undefined = undefined;
  @Local stepIndex: number = 0;
  @Local editUri: string = '';
  @Local currentOffer: PairingOffer | undefined = undefined;
  /** 云登录卡（RN Pair.tsx:25-33）：needsSignIn 时亮出（pair 撞上账号错误）。 */
  @Local needsSignIn: boolean = false;
  @Local authIssuer: string = DEFAULT_CLOUD_AUTH_ISSUER;
  @Local providers: CloudAuthProviderEntry[] = initialProviders();
  @Local cloudSession: StoredCloudSession | null = null;
  @Local pendingSignIn: PendingCloudSignIn | null = null;
  @Local startingSignIn: boolean = false;
  /** 最近一次成功解析的配对串（RN `lastOfferRef`）：登录完成后据此续接配对。 */
  private lastOffer: string | null = null;
  private reloadSeq: number = 0;
  private disposed: boolean = false;
  private offUiChange: (() => void) | undefined = undefined;

  aboutToAppear(): void {
    // 深链 `dsbot://pair?code=…` 带过来的配对串，直接填进输入框。
    const offer = this.app.pairOffer;
    if (offer.length > 0) {
      this.editUri = offer;
      this.uri = offer;
      // RN Pair.tsx useEffect#3：`lastOfferRef.current = offer`。
      this.lastOffer = offer;
      this.app.pairOffer = '';
    }
    loadIdentity().then((identity: DeviceIdentity) => {
      this.identity = identity;
    }).catch((err: Error) => {
      this.message = this.resStr($r('app.string.pair_load_identity_failed'));
    });
    // RN Pair.tsx useEffect#1：挂载即 reload，并订阅云登录 UI 变化。
    this.reload();
    this.offUiChange = onCloudAuthUiChange((): void => {
      this.reload();
    });
  }

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.offUiChange !== undefined) {
      this.offUiChange();
      this.offUiChange = undefined;
    }
  }

  /**
   * 相机扫码入口（RN `PairCamera` 的 `onScan` 对位，走 `common/Scanner.ets`
   * 门面，D-067/D-069）：busy 时不触发（RN 把 `onBarcodeScanned` 置
   * undefined 同语义）；权限被拒/相机不可用给提示后回退手输/粘贴；
   * 用户取消/空结果静默返回（RN 页内预览无「取消」概念，不提示）。
   */
  private async scan(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.message = '';
    const outcome = await scanQrCode();
    if (outcome.uri.length > 0) {
      this.uri = outcome.uri;
      await this.pair(outcome.uri);
      return;
    }
    if (outcome.denied || outcome.failed) {
      this.message = this.resStr($r('app.string.pair_camera_unavailable'));
    }
  }

  /**
   * RN `pair(uri)`（Pair.tsx:43-67）：单个 try 包住 parse + openLink + addComputer；
   * 成功清 needsSignIn；catch 里账号错误 → 记 offer、亮云登录卡、探测 issuer。
   */
  private async pair(uri: string): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.message = '';
    let parsedServer = '';
    try {
      let offer: PairingOffer;
      try {
        offer = parsePairingUri(uri);
        parsedServer = offer.server;
        this.lastOffer = uri;
        this.currentOffer = offer;
        this.stepIndex = 1;
      } catch (error) {
        const tag: string = error instanceof PairingError ? error.code : 'GENERIC';
        hilog.error(0x4453, 'DSBot', 'pair stage=parse code=%{public}s msg=%{public}s', tag, String(error instanceof Error ? error.message : error).slice(0, 120));
        this.message = this.pairingErrorText(tag);
        return;
      }
      const identity = this.identity ?? await loadIdentity();
      this.identity = identity;
      const computer = new SavedComputer();
      computer.server = offer.server;
      computer.hostDeviceId = offer.hostDeviceId;
      computer.hostKey = offer.hostKey;
      computer.name = offer.name;
      computer.addedAt = Date.now();
      computer.pairingCode = offer.code;
      this.stepIndex = 2;
      const client = await openLink(computer, identity, offer.code);
      await client.close();
      this.needsSignIn = false;
      computer.pairingCode = '';
      const saved = await addComputer(computer);
      this.store.start(saved, identity);
      this.app.hasComputer = true;
      this.message = '';
      this.stepIndex = 3;
      this.onPaired();
    } catch (failure) {
      const error = failure instanceof Error ? failure : new Error('pair failed');
      const tag = failure instanceof ConnectionError ? failure.code : (looksUnsupported(error) ? 'UNSUPPORTED' : 'GENERIC');
      hilog.error(0x4453, 'DSBot', 'pair stage=connect code=%{public}s msg=%{public}s', tag, String(error.message).slice(0, 120));
      if (isAccountAuthError(failure)) {
        // RN Pair.tsx:51-60：账号错误 → 记 offer、需要时回填输入框、
        // 亮出云登录卡，并按解析出的 server 探测认证 issuer。
        this.lastOffer = uri;
        if (this.editUri.trim().length === 0) {
          this.editUri = uri;
        }
        this.needsSignIn = true;
        void this.discover();
        if (parsedServer.length > 0) {
          const server = parsedServer;
          void fetchRelayAuthInfo(server).then((info: RelayAuthInfo): void => {
            if (this.disposed) {
              return;
            }
            if (info.authIssuer !== undefined) {
              this.authIssuer = info.authIssuer;
            }
            void this.discover();
          });
        }
      }
      this.message = this.pairingErrorText(tag);
      this.stepIndex = 1;
    } finally {
      this.busy = false;
    }
  }
  /** RN useEffect#1 的 `reload`：云会话 + 待定流（RN Promise.all，两读端点不 reject）。 */
  private async reload(): Promise<void> {
    this.reloadSeq += 1;
    const seq = this.reloadSeq;
    const nextSession = await loadCloudSession();
    const nextPending = await loadPendingCloudSignIn(false);
    if (this.disposed || seq !== this.reloadSeq) {
      return;
    }
    this.cloudSession = nextSession;
    this.pendingSignIn = nextSession !== null ? null : nextPending;
    if (nextSession === null && nextPending !== null) {
      this.authIssuer = nextPending.issuer;
      if (nextPending.pendingOffer !== null && this.lastOffer === null) {
        this.lastOffer = nextPending.pendingOffer;
      }
    }
    const authErr = getLastCloudAuthError();
    if (authErr !== null) {
      this.message = signInErrorText(authErr);
    } else if (nextSession !== null && this.needsSignIn) {
      // 登录落定后自动续接原配对（RN Pair.tsx:95-101）。
      this.needsSignIn = false;
      this.message = '';
      const pendingUri = this.editUri.trim().length > 0 ? this.editUri.trim() :
        (this.lastOffer !== null ? this.lastOffer : '');
      if (pendingUri.length > 0) {
        void this.pair(pendingUri);
      }
    }
    void this.discover();
  }

  /** RN useEffect#2：needsSignIn 或有待定流时，按 authIssuer 发现可用 providers。 */
  private async discover(): Promise<void> {
    if (!this.needsSignIn && this.pendingSignIn === null) {
      return;
    }
    const issuer = this.authIssuer;
    const discovered = await fetchCloudAuthProviders(issuer);
    if (this.disposed || issuer !== this.authIssuer) {
      return;
    }
    this.providers = discovered.providers;
  }

  /** RN `startSignIn`（Pair.tsx:121-146）：beginCloudSignIn → 拉起系统浏览器。 */
  private async startSignIn(provider: string): Promise<void> {
    if (this.startingSignIn) {
      return;
    }
    this.startingSignIn = true;
    this.message = '';
    try {
      // RN `resolvedOffer`：link || lastOffer || pending.pendingOffer || offer。
      // 本页深链 offer 在 aboutToAppear 已进 editUri/lastOffer，链尾已覆盖。
      let resolvedOffer = this.editUri.trim();
      if (resolvedOffer.length === 0 && this.lastOffer !== null) {
        resolvedOffer = this.lastOffer;
      }
      if (resolvedOffer.length === 0 && this.pendingSignIn !== null &&
        this.pendingSignIn.pendingOffer !== null) {
        resolvedOffer = this.pendingSignIn.pendingOffer;
      }
      const options = new BeginCloudSignInOptions();
      options.provider = provider;
      options.issuer = this.authIssuer;
      options.isWeb = false;
      if (resolvedOffer.length > 0) {
        options.pendingOffer = resolvedOffer;
      }
      const url = await beginCloudSignIn(options);
      const opened = await openAuthUrl(url);
      if (!opened) {
        this.message = '无法自动打开浏览器，请复制登录链接后在浏览器中打开。';
      }
    } catch (failure) {
      this.message = signInErrorText(failureText(failure));
    } finally {
      this.startingSignIn = false;
    }
  }

  /** RN `handlePendingCompleted`：登录完成后续接原配对意图。 */
  private handlePendingCompleted(pendingOffer: string | null): void {
    this.needsSignIn = false;
    let target = pendingOffer !== null ? pendingOffer : '';
    if (target.length === 0) {
      target = this.editUri.trim();
    }
    if (target.length === 0 && this.lastOffer !== null) {
      target = this.lastOffer;
    }
    if (target.length > 0) {
      this.editUri = target;
      void this.pair(target);
    }
  }

  /** 卡片上的退出登录（RN Pair.tsx:198：直接 `void signOutCloudAuth()`）。 */
  private signOut(): void {
    signOutCloudAuth().catch((): void => undefined);
  }

  build() {
    Column() {
      Row() {
        Text($r('app.string.pair_title'))
          .fontSize(FontSize.title)
          .fontWeight(700)
          .fontColor(this.app.colors().ink)
        Blank()
        if (this.stepIndex === 0) {
          Row({ space: Space.xs }) {
            SignalDot({ palette: this.app.colors(), colorName: 'moxi', dotSize: 8 })
            Text($r('app.string.pair_idle_badge'))
              .fontSize(FontSize.caption)
              .fontColor(this.app.colors().ink2)
              .fontWeight(500)
          }
          .padding({ left: Space.sm, right: Space.sm, top: Space.xs, bottom: Space.xs })
          .borderRadius(9999)
          .border({ width: 1, color: this.app.colors().hair, radius: 9999 })
          .backgroundColor(this.app.colors().card)
        } else if (this.stepIndex < 3) {
          Row({ space: Space.xs }) {
            SignalDot({ palette: this.app.colors(), colorName: 'xiang', showRing: true, dotSize: 8 })
            Text(this.stepBadge())
              .fontSize(FontSize.caption)
              .fontColor(this.app.colors().xiangd)
              .fontWeight(500)
          }
          .padding({ left: Space.sm, right: Space.sm, top: Space.xs, bottom: Space.xs })
          .borderRadius(9999)
          .border({ width: 1, color: this.app.colors().xiang, radius: 9999 })
          .backgroundColor(this.app.colors().card)
          .shadow({ radius: 3, color: this.app.colors().sub, offsetY: 1 })
        } else {
          Row({ space: Space.xs }) {
            SignalDot({ palette: this.app.colors(), colorName: 'qing', dotSize: 8 })
            Text($r('app.string.pair_ready'))
              .fontSize(FontSize.caption)
              .fontColor(this.app.colors().qingd)
              .fontWeight(500)
          }
          .padding({ left: Space.sm, right: Space.sm, top: Space.xs, bottom: Space.xs })
          .borderRadius(9999)
          .border({ width: 1, color: this.app.colors().qing, radius: 9999 })
          .backgroundColor(this.app.colors().card)
          .shadow({ radius: 3, color: this.app.colors().sub, offsetY: 1 })
        }
      }
      .width('100%')
      .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
      .backgroundColor(this.app.colors().navbarBg)
      .border({ width: { bottom: 1 }, color: { bottom: this.app.colors().hair } })

      Column({ space: Space.sm }) {
        StepRail({ palette: this.app.colors(), currentStep: this.stepIndex, steps: STEPS })

        Text(this.stepDescription())
          .fontSize(FontSize.caption)
          .fontColor(this.app.colors().ink2)
          .textAlign(TextAlign.Center)
          .width('100%')
          .constraintSize({ minHeight: 40 })
          .lineHeight(20)
          .margin({ top: -2, bottom: Space.sm })

        Column() {
              Column() {
                Text($r('app.string.pair_scan_guide_step1'))
                  .fontSize(FontSize.caption)
                  .fontColor(this.app.colors().ink)
                  .fontWeight(600)
                  .width('100%')
                  .textAlign(TextAlign.Start)
                  .margin({ bottom: Space.xs })
                Text($r('app.string.pair_scan_guide_step2'))
                  .fontSize(FontSize.caption)
                  .fontColor(this.app.colors().ink2)
                  .width('100%')
                  .textAlign(TextAlign.Start)
                  .margin({ bottom: Space.xs })
                Text($r('app.string.pair_scan_guide_step3'))
                  .fontSize(FontSize.caption)
                  .fontColor(this.app.colors().ink2)
                  .width('100%')
                  .textAlign(TextAlign.Start)
              }
              .width('100%')
              .padding(Space.lg)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)

            Row({ space: Space.sm }) {
              Button($r('app.string.pair_scan_qr'))
                .backgroundColor(this.app.colors().card)
                .fontColor(this.app.colors().ink)
                .fontSize(FontSize.caption)
                .fontWeight(500)
                .border({ width: 1, color: this.app.colors().hair, radius: 12 })
                .constraintSize({ minHeight: 48 })
                .layoutWeight(1)
                .accessibilityText($r('app.string.pair_scan_qr_acc'))
                .onClick(() => {
                  this.scan();
                })

              Button($r('app.string.pair_paste'))
                .backgroundColor(this.app.colors().card)
                .fontColor(this.app.colors().ink2)
                .fontSize(FontSize.caption)
                .fontWeight(500)
                .border({ width: 1, color: this.app.colors().hair, radius: 12 })
                .constraintSize({ minHeight: 48 })
                .layoutWeight(1)
                .accessibilityText($r('app.string.pair_paste_acc'))
                .onClick(() => {
                  const sysPasteboard = pasteboard.getSystemPasteboard();
                  sysPasteboard.getData().then((data: pasteboard.PasteData) => {
                    const text: string = data.getPrimaryText();
                    if (text.length > 0) {
                      this.uri = text;
                      if (this.editUri.length === 0) {
                        this.editUri = text;
                      }
                    }
                  }).catch((err: Error) => {
                    if (this.editUri.length > 0) {
                      this.uri = this.editUri;
                    }
                  });
                })
            }
            .width('100%')
            .margin({ bottom: 8 })

            Row() {
              TextInput({ text: this.editUri, placeholder: $r('app.string.pair_manual_entry') })
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().ink)
                .placeholderColor(this.app.colors().sub)
                .backgroundColor(Color.Transparent)
                .constraintSize({ minHeight: 48 })
                .layoutWeight(1)
                .onChange((value: string) => {
                  this.editUri = value;
                  this.uri = value;
                })
            }
            .width('100%')
            .padding({ left: Space.md, right: Space.md })
            .backgroundColor(this.app.colors().card)
            .border({ width: 1, color: this.app.colors().hair, radius: 14 })
            .margin({ top: Space.sm })

        Button(this.busy ? $r('app.string.pairing_progress') : $r('app.string.pair_start'))
          .width('100%')
          .height(48)
          .backgroundColor(this.busy || !this.canPair() ? this.app.colors().hair : this.app.colors().accent)
          .fontColor(this.busy || !this.canPair() ? this.app.colors().ink2 : this.app.colors().card)
          .fontWeight(600)
          .fontSize(FontSize.body)
          .borderRadius(14)
          .enabled(!this.busy && this.canPair())
          .margin({ top: Space.md })
          .onClick(() => {
            const value = this.editUri.trim().length > 0 ? this.editUri : this.uri;
            void this.pair(value);
          })

        if (this.message.length > 0) {
          Text(this.message)
            .fontSize(FontSize.body)
            .fontColor(this.app.colors().danger)
            .width('100%')
            .textAlign(TextAlign.Center)
            .constraintSize({ minHeight: 48 })
            .accessibilityText(this.message)
        }

        // 云端登录卡（RN Pair.tsx:174-215：needsSignIn || 已登录 || 有待定流时出现；
        // hover 底、radius.card 圆角、padding 12、间距 10）。
        if (this.needsSignIn || this.cloudSession !== null || this.pendingSignIn !== null) {
          Column({ space: 10 }) {
            Text('DS Bot')
              .fontSize(13)
              .fontWeight(600)
              .fontColor(this.app.colors().ink2)
              .width('100%')
            if (this.cloudSession !== null) {
              Row({ space: Space.sm }) {
                Text(this.sessionLabel())
                  .fontSize(FontSize.body)
                  .fontColor(this.app.colors().ink)
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text('退出登录')
                  .fontSize(13)
                  .fontColor(this.app.colors().ink)
                  .constraintSize({ minHeight: 36 })
                  .padding({ left: 14, right: 14 })
                  .borderRadius(Radius.full)
                  .backgroundColor(this.app.colors().bg)
                  .alignSelf(ItemAlign.Center)
                  .onClick(() => {
                    this.signOut();
                  })
              }
              .width('100%')
            } else {
              Flex({
                wrap: FlexWrap.Wrap,
                space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) }
              }) {
                ForEach(this.providers, (entry: CloudAuthProviderEntry) => {
                  Row({ space: 6 }) {
                    CloudProviderIcon({
                      provider: entry.id,
                      markSize: 15,
                      color: this.app.colors().ink,
                      dark: this.app.isDark()
                    })
                    Text(this.providerLabel(entry))
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.app.colors().ink)
                  }
                  .constraintSize({ minHeight: 36 })
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                  .borderRadius(Radius.full)
                  .backgroundColor(this.app.colors().bg)
                  .alignItems(VerticalAlign.Center)
                  .justifyContent(FlexAlign.Center)
                  .opacity(this.startingSignIn ? 0.5 : 1)
                  .enabled(!this.startingSignIn)
                  .onClick(() => {
                    this.startSignIn(entry.id);
                  })
                }, (entry: CloudAuthProviderEntry) => entry.id)
              }
              .width('100%')

              if (this.pendingSignIn !== null) {
                CloudSignInPending({
                  palette: this.app.colors(),
                  pending: this.pendingValue(),
                  compact: true,
                  onError: (message: string): void => {
                    this.message = message;
                  },
                  onCompleted: (pendingOffer: string | null): void => {
                    this.handlePendingCompleted(pendingOffer);
                  }
                })
              }
            }
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.lg)
          .backgroundColor(this.app.colors().card)
          .margin({ top: Space.lg })
        }

        Text($r('app.string.pair_footnote_complete'))
          .fontSize(FontSize.caption)
          .fontColor(this.app.colors().ink2)
          .textAlign(TextAlign.Center)
          .width('100%')
          .margin({ top: Space.md })
          .lineHeight(20)

        if (this.canCancel) {
          Text('取消')
            .fontSize(FontSize.body)
            .fontColor(this.app.colors().ink2)
            .width('100%')
            .textAlign(TextAlign.Center)
            .constraintSize({ minHeight: 44 })
            .margin({ top: Space.sm })
            .accessibilityText('取消配对')
            .onClick(() => {
              this.onCancel();
            })
        }
      }
      .padding({ left: Space.lg, right: Space.lg, top: 0, bottom: Space.sm })
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.app.colors().bg)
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

  private canPair(): boolean {
    return this.editUri.trim().length > 0 || this.uri.trim().length > 0;
  }

  /** RN 已登录主行：`displayName || email || t('Signed in')`。 */
  private sessionLabel(): string {
    const user = this.cloudSession !== null ? this.cloudSession.user : null;
    if (user !== null && user.displayName !== null && user.displayName.length > 0) {
      return user.displayName;
    }
    if (user !== null && user.email !== null && user.email.length > 0) {
      return user.email;
    }
    return '已登录';
  }

  /** provider 按钮文案：RN `t(PROVIDER_LABELS[entry.id] ?? entry.label)`。 */
  private providerLabel(entry: CloudAuthProviderEntry): string {
    const label = PROVIDER_LABELS[entry.id];
    return label !== undefined ? label : entry.label;
  }

  /** 待定流的非空值（CloudSignInPending 的 @Param 不收 null）。 */
  private pendingValue(): PendingCloudSignIn {
    return this.pendingSignIn !== null ? this.pendingSignIn : new PendingCloudSignIn();
  }

  private stepBadge(): string {
    const badge = this.resStr($r('app.string.pair_step_badge'));
    return badge.replace('{n}', String(this.stepIndex + 1));
  }

  private stepDescription(): string {
    const offer = this.currentOffer;
    const ttlDesc = this.resStr($r('app.string.pair_ttl_desc'));
    if (this.stepIndex <= 0) {
      if (offer !== undefined) {
        const readCode = this.resStr($r('app.string.pair_read_code'));
        return readCode.replace('{name}', offer.name) + '\n' + ttlDesc;
      }
      const waitScan = this.resStr($r('app.string.pair_wait_scan'));
      return waitScan + '\n' + ttlDesc;
    }
    if (this.stepIndex === 1) {
      const serverHost = offer !== undefined ? offer.server.replace('wss://', '').split('/')[0] : defaultRelayEndpoint().replace('wss://', '').split('/')[0];
      const connected = this.resStr($r('app.string.pair_connected_host'));
      return connected.replace('{host}', serverHost);
    }
    if (this.stepIndex === 2) {
      const fp = offer !== undefined ? this.formatFingerprint(offer.hostKey) : '—';
      const handshake = this.resStr($r('app.string.pair_handshake_fp'));
      return handshake.replace('{fp}', fp);
    }
    return this.resStr($r('app.string.pair_linked_ready')).replace('{name}', this.store.computerName());
  }

  /**
   * RN `errorText(failure)`（link.ts:715-722）：账号类三码给 zh 文案
   * （i18n.ts:358-360 原词），其余走 tag → 资源映射。
   */
  private pairingErrorText(tag: string): string {
    const authText = ACCOUNT_AUTH_TEXT_ZH[tag];
    if (authText !== undefined) {
      return authText;
    }
    return this.resStr(this.pairingErrorResource(tag));
  }

  private pairingErrorResource(tag: string): Resource {
    if (tag === 'SERVER_UNREACHABLE') {
      return $r('app.string.error_server_unreachable');
    }
    // 终端性拒绝（RN `rejected()`：NOT_PAIRED/PAIRING_REJECTED）与链路拒绝
    // （BOT_ERROR / HOST_MISMATCH）一律用 error_rejected 的诚实文案，
    // 不用到期措辞（R16-B1）；账号类三码在 pairingErrorText 里已先行拦截。
    if (tag === 'BOT_ERROR' || tag === 'HOST_MISMATCH' || tag === 'NOT_PAIRED' ||
      tag === 'PAIRING_REJECTED') { return $r('app.string.error_rejected'); }
    if (tag === 'HOST_OFFLINE') { return $r('app.string.error_host_offline'); }
    if (tag === 'CLIENT_CLOSED' || tag === 'TRANSPORT_CLOSED' || tag === 'link/offline') { return $r('app.string.error_offline'); }
    if (tag === 'update-required' || tag === 'bot/not-found') { return $r('app.string.status_update_required'); }
    if (tag === 'UNSUPPORTED') {
      return $r('app.string.pair_unsupported');
    }
    if (tag === 'NOT_DSBOT_PAIR' || tag === 'MISSING_FIELD' || tag === 'INVALID_SERVER') {
      return $r('app.string.error_invalid_format');
    }
    return $r('app.string.error_generic');
  }

  private formatFingerprint(key: string): string {
    if (key.length === 0) {
      return '—';
    }
    if (key.length <= 8) {
      return key;
    }
    return key.substring(0, 4) + '…' + key.substring(key.length - 4);
  }
}

@ComponentV2
export struct PairPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local stack: NavPathStack = new NavPathStack();

  build() {
    NavDestination() {
      PairView({ app: this.app, store: this.store, onPaired: () => {
        this.stack.pop();
      } })
    }
    .title($r('app.string.pair_title'))
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.stack = context.pathStack;
    })
  }
}

@Builder
export function PairBuilder(name: string, param: Object) {
  PairPage()
}
