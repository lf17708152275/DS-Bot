import { scanBarcode, scanCore } from '@kit.ScanKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { resourceManager } from '@kit.LocalizationKit';
import { FontSize, Space } from '../common/Theme';
import { AppState } from '../common/AppState';
import { Globals } from '../common/Globals';
import { TeamStore } from '../data/TeamStore';
import { DeviceIdentity, SavedComputer } from '../data/Models';
import { loadIdentity } from '../data/Store';
import { addComputer } from '../data/Store';
import { parsePairingUri, defaultRelayEndpoint, PairingOffer, PairingError } from '../data/Pairing';
import { openLink, ConnectionError } from '../data/Connection';
import { StepRail } from '../view/StepRail';
import { SignalDot } from '../view/SignalDot';

function looksUnsupported(error: Error): boolean {
  const message = error.message.toLowerCase();
  return message.includes('not support') || message.includes('unsupported') || message.includes('801') ||
    message.includes('key agreement');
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

  aboutToAppear(): void {
    // 深链 `dsbot://pair?code=…` 带过来的配对串，直接填进输入框。
    const offer = this.app.pairOffer;
    if (offer.length > 0) {
      this.editUri = offer;
      this.uri = offer;
      this.app.pairOffer = '';
    }
    loadIdentity().then((identity: DeviceIdentity) => {
      this.identity = identity;
    }).catch((err: Error) => {
      this.message = this.resStr($r('app.string.pair_load_identity_failed'));
    });
  }

  private async scan(): Promise<void> {
    this.message = '';
    const context = Globals.context;
    if (context === undefined) {
      this.message = this.resStr($r('app.string.pair_camera_unavailable'));
      return;
    }
    const options: scanBarcode.ScanOptions = { scanTypes: [scanCore.ScanType.QR_CODE] };
    try {
      const result = await scanBarcode.startScanForResult(context, options);
      this.uri = result.originalValue;
      await this.pair();
    } catch (error) {
      this.message = this.resStr($r('app.string.pair_camera_unavailable'));
    }
  }

  private async pair(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.message = '';
    let offer: PairingOffer;
    try {
      offer = parsePairingUri(this.uri);
      this.currentOffer = offer;
      this.stepIndex = 1;
    } catch (error) {
      const tag: string = error instanceof PairingError ? error.code : 'GENERIC';
      hilog.error(0x4453, 'DSBot', 'pair stage=parse code=%{public}s msg=%{public}s', tag, String(error instanceof Error ? error.message : error).slice(0, 120));
      this.message = this.resStr(this.pairingErrorResource(tag));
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
    this.busy = true;
    this.stepIndex = 2;
    try {
      const client = await openLink(computer, identity, offer.code);
      await client.close();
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
      this.message = this.resStr(this.pairingErrorResource(tag));
      this.stepIndex = 1;
    } finally {
      this.busy = false;
    }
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
            if (this.editUri.length > 0) {
              this.uri = this.editUri;
            }
            this.pair();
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
      return getContext(this).resourceManager.getStringSync(r);
    } catch (e) {
      return '';
    }
  }

  private canPair(): boolean {
    return this.editUri.trim().length > 0 || this.uri.trim().length > 0;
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

  private pairingErrorResource(tag: string): Resource {
    if (tag === 'SERVER_UNREACHABLE') {
      return $r('app.string.error_server_unreachable');
    }
    // Link refusals (BOT_ERROR / HOST_MISMATCH) resolve to the honest rejection copy
    // error.rejected (app.string.error_rejected), never an expiry wording (R16-B1).
    if (tag === 'BOT_ERROR' || tag === 'HOST_MISMATCH') { return $r('app.string.error_rejected'); }
    if (tag === 'HOST_OFFLINE' || tag === 'NOT_PAIRED') { return $r('app.string.error_host_offline'); }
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
