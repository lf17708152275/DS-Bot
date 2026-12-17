// 云端登录待定态 —— 1:1 对齐 RN `mobile/src/screens/CloudSignInPending.tsx`（v0.4.12）：
// - 头行「正在等待 {provider} 登录…」+「取消」（cancelCloudSignIn）；
// - 有 authUrl 时给「重新打开」（拉系统浏览器）与「复制链接」（复制后短暂显示「已复制到剪贴板」）；
// - 兜底盒：手动粘贴回调链接 + 「粘贴」（剪贴板读出后能解析就自动提交）+「完成登录」；
// - 提交走 completeCloudSignInFromUrl，成功回调 onCompleted(pendingOffer)（续接意图交给宿主页面）。
//
// 与 RN 的差异（04 台账 D-060）：
// - tokens-core 新色板（H-17）未落地前按旧 Palette 就近映射：ink3→sub、main→card、
//   accentInk→card（PairPage 强调按钮同款）、hairline→0.5px line；pressed 态（p.active）
//   省略——本工程按钮无按压变色的既有做法，只保留 submitting 的 0.5/0.7 透明度。
// - RN `onError?.(null)` 的清错语义用空串哨兵（onError('')）；onCompleted 直传
//   pendingOffer（RN 包一层对象字面量）。
// - RN `submittingRef`（setState 异步的防重入镜像）并入 @Local submitting：
//   ArkTS 赋值同步生效，单变量即够，语义不变。
// - RN useEffect [authUrl, createdAt, provider] 重置输入 → @Monitor('pending')
//   （待定流是不可变值对象，父层轮询必然换引用）。
// - Linking.openURL → want + startAbility（工程 openExternal 既有做法）；
//   expo-clipboard → pasteboard。
// - RN zh 词条缺 5 个 UI 文案（Open again/Copy link/Copied to clipboard/Paste/
//   Finish sign-in——RN zh 模式回落英文）与 2 个错误文案（Sign-in was cancelled./
//   Sign-in failed.），本工程硬编码 zh 按语义补齐（详见 ERROR_ZH/内联文案）。

import { pasteboard } from '@kit.BasicServicesKit';
import { Want } from '@kit.AbilityKit';
import { Palette } from '../common/Theme';
import { Globals } from '../common/Globals';
import {
  PendingCloudSignIn,
  cancelCloudSignIn,
  clearCloudAuthError,
  completeCloudSignInFromUrl,
  parseMobileAuthCallbackUrl,
} from '../data/CloudAuth';

/** RN `PROVIDER_LABELS`：provider id → 按钮文案（RN 走 t()，三个名字 zh 无词条、原样透传）。 */
const PROVIDER_LABELS: Record<string, string> = {
  'google': 'Google',
  'github': 'GitHub',
  'zhihu': 'Zhihu',
};

/**
 * RN `t(result.error)` 的 zh 词条表（`ui/i18n.ts:366-373`）。
 * 末两条 RN zh 无词条（英文回落），按语义补齐——AccountPage / Index 复用本函数。
 */
const ERROR_ZH: Record<string, string> = {
  'That is not a DS Bot sign-in callback link.': '这不是有效的 DS Bot 登录回调链接。',
  'Sign-in could not be verified. Please try again.': '登录校验失败，请重新登录。',
  'Sign-in expired. Please try again.': '登录已过期，请重新登录。',
  'Missing authorization code.': '缺少授权码，请重试。',
  'Auth server address must use https://': '认证服务器地址必须使用 https://',
  'Could not finish signing in. Please try again.': '未能完成登录，请重试。',
  'Could not reach the sign-in server. Check your network and try again.': '无法连接登录服务器，请检查网络后重试。',
  // RN zh 无词条的两条（cloud-auth-core.ts:635/668），语义补齐：
  'Sign-in was cancelled.': '已取消登录。',
  'Sign-in failed. Please try again.': '登录失败，请重试。',
};

/** 登录错误文案（RN `t(result.error)`）：查表命中给 zh，未命中（宿主端原文）原样透传。 */
export function signInErrorText(key: string): string {
  const zh = ERROR_ZH[key];
  return zh !== undefined ? zh : key;
}

/** 拉起系统浏览器打开授权页（RN `Linking.openURL`）。 */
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

@ComponentV2
export struct CloudSignInPending {
  /** 待定登录流（宿主轮询 `loadPendingCloudSignIn` 后传入；不可变值对象）。 */
  @Param pending: PendingCloudSignIn = new PendingCloudSignIn();
  @Param palette: Palette = new Palette();
  /** 紧凑形态（RN `compact`，Pair 页云卡片内用）：无横向内边距、顶距 12。 */
  @Param compact: boolean = false;
  /** 错误回调：空串 = 清掉错误提示（RN `onError?.(null)`）。 */
  @Event onError: (message: string) => void = (message: string): void => undefined;
  /** 登录完成：`pendingOffer` 为续接意图（跳某个会话），无则 null。 */
  @Event onCompleted: (pendingOffer: string | null) => void =
    (pendingOffer: string | null): void => undefined;
  /** 手动粘贴的回调链接。 */
  @Local callbackInput: string = '';
  /** 提交/读剪贴板进行中（RN `submitting` + `submittingRef` 合一）。 */
  @Local submitting: boolean = false;
  /** 「复制链接」已复制的短暂反馈。 */
  @Local copied: boolean = false;

  /** RN useEffect [pending.authUrl, createdAt, provider]：换待定流就清手动输入与复制标记。 */
  @Monitor('pending')
  onPendingChange(): void {
    this.callbackInput = '';
    this.copied = false;
  }

  // ------------------------------------------------------------ 动作

  /** RN `submitUrl`：提交手贴的回调链接（读剪贴板自动提交也走这里）。 */
  private async submitUrl(raw: string): Promise<void> {
    const trimmed = raw.trim();
    if (this.submitting || trimmed === '') {
      return;
    }
    this.submitting = true;
    clearCloudAuthError();
    this.onError('');
    try {
      const result = await completeCloudSignInFromUrl(trimmed);
      if (result.ok) {
        this.callbackInput = '';
        this.onCompleted(result.pendingOffer);
      } else {
        this.onError(signInErrorText(result.error !== undefined ? result.error : ''));
      }
    } catch (failure) {
      this.onError(failureText(failure));
    } finally {
      this.submitting = false;
    }
  }

  /** RN `handleOpenAgain`：重新拉起浏览器。 */
  private async handleOpenAgain(): Promise<void> {
    if (this.pending.authUrl.length === 0) {
      return;
    }
    clearCloudAuthError();
    this.onError('');
    const opened = await openAuthUrl(this.pending.authUrl);
    if (!opened) {
      this.onError('无法自动打开浏览器，请复制登录链接后在浏览器中打开。');
    }
  }

  /** RN `handleCopyAuthUrl`：复制授权页链接。 */
  private async handleCopyAuthUrl(): Promise<void> {
    if (this.pending.authUrl.length === 0) {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.pending.authUrl);
      await pasteboard.getSystemPasteboard().setData(data);
      this.copied = true;
    } catch (failure) {
      this.onError(failureText(failure));
    }
  }

  /** RN `handlePaste`：读剪贴板；能解析成回调链接就自动提交。 */
  private async handlePaste(): Promise<void> {
    if (this.submitting) {
      return;
    }
    this.submitting = true;
    clearCloudAuthError();
    this.onError('');
    let autoSubmitText: string | null = null;
    try {
      const data = await pasteboard.getSystemPasteboard().getData();
      const text = data.getPrimaryText().trim();
      if (text === '') {
        this.onError('剪贴板为空，请先在浏览器里复制回调链接。');
      } else {
        this.callbackInput = text;
        if (parseMobileAuthCallbackUrl(text) !== null) {
          autoSubmitText = text;
        }
      }
    } catch (failure) {
      this.onError(failureText(failure));
    } finally {
      this.submitting = false;
    }
    if (autoSubmitText !== null) {
      await this.submitUrl(autoSubmitText);
    }
  }

  /** RN `handleCancel`：取消待定登录（不弹错，清 pending 即可）。 */
  private async handleCancel(): Promise<void> {
    if (this.submitting) {
      return;
    }
    this.onError('');
    await cancelCloudSignIn(false);
  }

  // ------------------------------------------------------------ 展示辅助

  private providerName(): string {
    const label = PROVIDER_LABELS[this.pending.provider];
    return label !== undefined ? label : this.pending.provider;
  }

  /** 输入/按钮底色：紧凑态在云卡片里（RN compact 用 p.main），普通态抬一档（p.hover）。 */
  private inputBg(): string {
    return this.compact ? this.palette.card : this.palette.hover;
  }

  build() {
    Column({ space: 10 }) {
      // headerRow：等待文案 + 取消。
      Row({ space: 8 }) {
        Text(`正在等待 ${this.providerName()} 登录…`)
          .fontSize(13)
          .fontWeight(500)
          .fontColor(this.palette.ink)
          .layoutWeight(1)
        Text('取消')
          .fontSize(13)
          .fontColor(this.palette.sub)
          .onClick(() => {
            this.handleCancel();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // actionsRow：重新打开 / 复制链接。
      Row({ space: 8 }) {
        if (this.pending.authUrl.length > 0) {
          Text('重新打开')
            .fontSize(13)
            .fontWeight(500)
            .fontColor(this.palette.accent)
            .constraintSize({ minHeight: 32 })
            .padding({ left: 12, right: 12 })
            .borderRadius(999)
            .backgroundColor(this.inputBg())
            .opacity(this.submitting ? 0.5 : 1)
            .enabled(!this.submitting)
            .onClick(() => {
              this.handleOpenAgain();
            })
        }
        if (this.pending.authUrl.length > 0) {
          Text(this.copied ? '已复制到剪贴板' : '复制链接')
            .fontSize(13)
            .fontWeight(500)
            .fontColor(this.palette.ink)
            .constraintSize({ minHeight: 32 })
            .padding({ left: 12, right: 12 })
            .borderRadius(999)
            .backgroundColor(this.inputBg())
            .opacity(this.submitting ? 0.5 : 1)
            .enabled(!this.submitting)
            .onClick(() => {
              this.handleCopyAuthUrl();
            })
        }
      }
      .width('100%')

      // fallbackBox：手动粘贴兜底。
      Column({ space: 8 }) {
        Text('没有自动回到这里？粘贴浏览器里的回调链接。')
          .fontSize(12)
          .fontColor(this.palette.ink2)

        Row({ space: 8 }) {
          TextInput({
            text: this.callbackInput,
            placeholder: 'dsbot://auth/callback?…',
          })
            .fontSize(13)
            .enterKeyType(EnterKeyType.Go)
            .fontColor(this.palette.ink)
            .placeholderColor(this.palette.sub)
            .backgroundColor(this.inputBg())
            .borderRadius(8)
            .border({ width: 0.5, color: this.palette.line })
            .padding({ left: 10, right: 10, top: 7, bottom: 7 })
            .constraintSize({ minHeight: 38 })
            .layoutWeight(1)
            .enabled(!this.submitting)
            .accessibilityText('回调链接')
            .onChange((value: string) => {
              this.callbackInput = value;
            })
            .onSubmit((enterKey: EnterKeyType) => {
              this.submitUrl(this.callbackInput);
            })

          Text('粘贴')
            .fontSize(13)
            .fontWeight(500)
            .fontColor(this.palette.ink)
            .constraintSize({ minHeight: 38 })
            .padding({ left: 14, right: 14 })
            .borderRadius(999)
            .border({ width: 0.5, color: this.palette.line })
            .backgroundColor(this.inputBg())
            .opacity(this.submitting ? 0.5 : 1)
            .enabled(!this.submitting)
            .onClick(() => {
              this.handlePaste();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // submitRow：有输入才出「完成登录」。
        if (this.callbackInput.trim().length > 0) {
          Row() {
            Text('完成登录')
              .fontSize(13)
              .fontWeight(600)
              .fontColor(this.palette.card)
              .constraintSize({ minHeight: 36 })
              .padding({ left: 16, right: 16 })
              .borderRadius(999)
              .backgroundColor(this.palette.accent)
              .opacity(this.submitting ? 0.7 : 1)
              .onClick(() => {
                this.submitUrl(this.callbackInput);
              })
          }
          .width('100%')
          .justifyContent(FlexAlign.End)
        }
      }
      .width('100%')
      .border({ width: { top: 0.5 }, color: { top: this.palette.line } })
      .padding({ top: 10 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .border({ width: { top: 0.5 }, color: { top: this.palette.line } })
    .padding(this.compact
      ? { top: 12 }
      : { left: 16, right: 16, top: 14, bottom: 14 })
  }
}
