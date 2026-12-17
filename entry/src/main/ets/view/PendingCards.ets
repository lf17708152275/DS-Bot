// 聊天尾部的待办卡组（`mobile/src/screens/chat/pending-cards.tsx` v0.4.12 的 1:1 移植，
// T022）。每个 body 只出内容与控件、绝不出自己的框：聊天尾卡由 `PendingTailCard` 把
// spec 组合进 `DeepViewCard` 的帧；「等你处理」页（US13）后续把同一批 body 放进自己的
// 行布局 —— 一份实现两处入口共用，谁都不带 `bare` 开关。
//
// 与 RN 的映射（差异台账 D-054）：
// - `type Call = (endpoint, payload) => Promise` 抽象不存在：body 直接持
//   `@Param store: TeamStore` 调 `store.updates.*` / `store.chat.btwDelete`；
// - `canCallEndpoint` 浏览器 allowlist 在原生恒真：`canAnswer` 收成 `true` 常量
//   （「浏览器不支持此操作」分支保留文案但不可达）；`connectorCanConnectOnMobile`
//   保留（mail 连接器不在手机上连）；
// - 文案：对拍锁定 RN `setLang('zh')` 的实际输出（Node 跑 i18n.ts 生成，见 T022 纪要）。
//   带参 t() 组合串以本地 `autospaced()` 复刻 RN 的 Han↔Latin 补空格后处理；纯模板串
//   （如 `${t('To')}: ${x}`）不走 t()，无 autospaced，半角冒号原样保留；
// - 敏感值：`SecretBody` 向 `SensitiveWipeRegistry` 注册同步擦除（value 永不进草稿存储），
//   挂载注册 / 卸载反注册；聊天每条退出路径触发 `wipeAll()`（T023 接线）；
// - 问题草稿：`QuestionBody` 的 picked/custom 双向镜像 `ChatPage.drafts`
//   （`question:${sessionId}:${question.id}/picked|custom`），成功后 `clearDrafts`。

import { LengthMetrics } from '@kit.ArkUI';
import { Palette } from '../common/Theme';
import { TeamStore } from '../data/TeamStore';
import { ApiError } from '../data/api/Rpc';
import { clearDrafts } from '../data/DraftState';
import {
  Approval,
  Bot,
  BotBlocked,
  BtwCard,
  ConnectorRequest,
  LearningProposal,
  MailRequest,
  Question,
  QuestionOption,
  SecretRequest,
} from '../data/Models';
import { agentEditRows, answerKeepsCard, lineDiff, LearningRow } from '../data/LearningModel';
import { SensitiveWipeRegistry } from '../data/SensitiveWipe';
import { TailBrowserHandoff, TailCard, TailComputerHold } from '../data/TailModel';
import {
  DeepViewButton,
  DeepViewCard,
  DeepViewMetaChip,
} from './DeepViewCard';
import { ShownViewCard } from './ShownView';

// ---------------------------------------------------------------- 文案与工具

/**
 * RN `i18n.ts:autospaced` 的 1:1 复刻：zh 的 t() 在 Han 与拉丁字母/数字间补一个
 * 空格（桌面靠 CSS text-autospace，RN 靠这里）。只用于带参组合串；静态词条的
 * 硬编码值已是 autospaced 后的最终文案。
 */
function autospaced(text: string): string {
  return text.replace(/([\u4e00-\u9fff])([A-Za-z0-9])/g, '$1 $2')
    .replace(/([A-Za-z0-9])([\u4e00-\u9fff])/g, '$1 $2');
}

/** 从任意抛出物取 host 错误码（RN `(failure as {code?: string})?.code`）。 */
function errorCodeOf(failure: Object): string {
  if (failure instanceof ApiError) {
    return failure.code;
  }
  return '';
}

/** 从任意抛出物取可展示的错误消息（RN `(failure as Error)?.message ?? String(failure)`）。 */
function errorMessageOf(failure: Object): string {
  if (failure instanceof Error && failure.message.length > 0) {
    return failure.message;
  }
  return String(failure);
}

// ---------------------------------------------------------------- 问题（ask_user）

/**
 * 问题卡（RN `QuestionBody`）：选项、多选与自定义回答；草稿镜像进聊天级 Map，
 * 滚动中被虚拟化卸载的行不丢已输入内容。单选点选项即提交；多选或无选项走
 * 「你的回答」输入 + 提交。
 */
@ComponentV2
export struct QuestionBody {
  @Param store: TeamStore = TeamStore.instance;
  @Param question: Question = new Question();
  @Param sessionId: string = '';
  @Param palette: Palette = new Palette();
  @Param drafts: Map<string, Object> = new Map<string, Object>();

  @Local picked: Set<string> = new Set<string>();
  @Local custom: string = '';
  @Local busy: boolean = false;
  @Local failed: boolean = false;

  private draftKey: string = '';

  aboutToAppear(): void {
    this.draftKey = `question:${this.sessionId}:${this.question.id}`;
    const picked = this.drafts.get(this.draftKey + '/picked');
    if (picked instanceof Set) {
      this.picked = picked as Set<string>;
    }
    const custom = this.drafts.get(this.draftKey + '/custom');
    if (typeof custom === 'string') {
      this.custom = custom as string;
    }
  }

  private async send(selected: string[]): Promise<void> {
    this.busy = true;
    this.failed = false;
    try {
      await this.store.updates.answerQuestion(this.sessionId, this.question.id,
        selected, this.custom.trim());
      clearDrafts(this.drafts, this.draftKey);
    } catch (error) {
      this.failed = true;
    } finally {
      this.busy = false;
    }
  }

  private sendPicked(): void {
    const selected: string[] = [];
    this.picked.forEach((label: string) => {
      selected.push(label);
    });
    this.send(selected);
  }

  private toggle(label: string): void {
    if (!this.question.multiSelect) {
      this.send([label]);
      return;
    }
    const next = new Set<string>();
    this.picked.forEach((kept: string) => {
      next.add(kept);
    });
    if (next.has(label)) {
      next.delete(label);
    } else {
      next.add(label);
    }
    this.picked = next;
    this.drafts.set(this.draftKey + '/picked', next);
  }

  build() {
    Column() {
      if (this.question.detail.length > 0) {
        Text(this.question.detail)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.ink2)
      }
      if (this.question.options.length > 0) {
        Column() {
          ForEach(this.question.options, (option: QuestionOption, index: number) => {
            Text(option.label)
              .fontSize(16)
              .lineHeight(22)
              .fontColor(this.picked.has(option.label) ? this.palette.accent : this.palette.ink)
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .constraintSize({ minHeight: 44 })
              .border({
                width: { top: index === 0 ? 0 : 1 },
                color: { top: this.palette.line },
              })
              .onClick(() => {
                if (!this.busy) {
                  this.toggle(option.label);
                }
              })
          }, (option: QuestionOption) => option.label)
        }
        .margin({ top: 4 })
        .borderRadius(12)
        .border({ width: 1, color: this.palette.line })
        .clip(true)
      }
      if (this.question.multiSelect || this.question.options.length === 0) {
        Flex({
          wrap: FlexWrap.Wrap,
          space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) },
          alignItems: ItemAlign.Center,
        }) {
          TextInput({ text: this.custom, placeholder: '你的回答' })
            .onChange((value: string) => {
              this.custom = value;
              this.drafts.set(this.draftKey + '/custom', value);
            })
            .fontSize(15)
            .fontColor(this.palette.ink)
            .placeholderColor(this.palette.sub)
            .backgroundColor(this.palette.hover)
            .borderRadius(8)
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .constraintSize({ minHeight: 44, minWidth: 160 })
            .layoutWeight(1)
          DeepViewButton({
            label: '提交',
            variant: 'primary',
            disabled: this.busy || (this.picked.size === 0 && this.custom.trim().length === 0),
            flex: false,
            palette: this.palette,
            onPress: () => {
              this.sendPicked();
            },
          })
        }
        .margin({ top: 12 })
      }
      if (this.failed) {
        Text('这个问题已经关闭了。')
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.danger)
          .margin({ top: 8 })
      }
    }
    .alignItems(HorizontalAlign.Start)
  }
}

// ---------------------------------------------------------------- 密钥请求

/**
 * 密钥卡（RN `SecretBody`）。已键入的值只活在组件本地，绝不进草稿存储；聊天的
 * 擦除注册表在每条退出路径上清空它。密钥名永远是等宽 chip + 用途说明，两个入口
 * 都看得见 —— 「允许」绝不盲目；没有名字的请求根本无法批准（fail-closed）。
 * `allow` = 允许 Bot 使用已有密钥；否则 = 填一个新密钥。
 */
@ComponentV2
export struct SecretBody {
  @Param store: TeamStore = TeamStore.instance;
  @Param secret: SecretRequest = new SecretRequest();
  @Param botName: string = '';
  @Param palette: Palette = new Palette();
  @Param wipe: SensitiveWipeRegistry = new SensitiveWipeRegistry();

  @Local value: string = '';
  @Local busy: boolean = false;
  @Local error: string = '';

  private busyRef: boolean = false;
  private unregister: () => void = () => {};

  aboutToAppear(): void {
    this.unregister = this.wipe.register(() => {
      this.value = '';
    });
  }

  aboutToDisappear(): void {
    this.unregister();
  }

  private isAllow(): boolean {
    return this.secret.kind === 'allow';
  }

  private trimmedName(): string {
    return this.secret.name.trim();
  }

  private scopeText(): string {
    return this.secret.scope.join(', ');
  }

  /** 明文一交出去就离手：无论答案是什么，finally 里字段已清空。 */
  private async sendAllow(): Promise<void> {
    if (this.busyRef) {
      return;
    }
    this.busyRef = true;
    this.busy = true;
    this.error = '';
    try {
      await this.store.updates.secretAllow(this.secret.id);
    } catch (failure) {
      if (errorCodeOf(failure) !== 'unlock/canceled') {
        this.error = errorMessageOf(failure);
      }
    } finally {
      this.value = '';
      this.busyRef = false;
      this.busy = false;
    }
  }

  private async sendSet(next: string): Promise<void> {
    if (this.busyRef) {
      return;
    }
    this.busyRef = true;
    this.busy = true;
    this.error = '';
    try {
      await this.store.updates.secretSet(this.secret.id, '', next);
    } catch (failure) {
      if (errorCodeOf(failure) !== 'unlock/canceled') {
        this.error = errorMessageOf(failure);
      }
    } finally {
      this.value = '';
      this.busyRef = false;
      this.busy = false;
    }
  }

  private async cancel(): Promise<void> {
    this.value = '';
    if (this.busyRef) {
      return;
    }
    this.busyRef = true;
    this.busy = true;
    this.error = '';
    try {
      await this.store.updates.secretCancel(this.secret.id);
    } catch (failure) {
      if (errorCodeOf(failure) !== 'unlock/canceled') {
        this.error = errorMessageOf(failure);
      }
    } finally {
      this.value = '';
      this.busyRef = false;
      this.busy = false;
    }
  }

  private save(): void {
    const next = this.value;
    this.value = '';
    this.sendSet(next);
  }

  build() {
    Column() {
      if (this.trimmedName().length > 0) {
        DeepViewMetaChip({ label: this.trimmedName(), palette: this.palette })
      }
      if (this.secret.purpose !== undefined && this.secret.purpose.length > 0) {
        Text(this.secret.purpose)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.ink2)
          .margin({ top: 6 })
      }
      if (this.isAllow() && this.scopeText().length > 0) {
        Text(this.scopeText())
          .fontSize(12)
          .lineHeight(16)
          .fontColor(this.palette.sub)
          .margin({ top: 4 })
      }
      if (!this.isAllow()) {
        TextInput({
          text: this.value,
          placeholder: autospaced(`${this.trimmedName()} 的值`),
        })
          .type(InputType.Password)
          .onChange((value: string) => {
            this.value = value;
          })
          .fontSize(14)
          .fontColor(this.palette.ink)
          .placeholderColor(this.palette.sub)
          .border({ width: 1, color: this.palette.line })
          .borderRadius(8)
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .constraintSize({ minHeight: 44 })
          .margin({ top: 10 })
          .width('100%')
      }
      Flex({
        wrap: FlexWrap.Wrap,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) },
        alignItems: ItemAlign.Center,
      }) {
        DeepViewButton({
          label: '取消',
          variant: 'secondary',
          disabled: this.busy,
          palette: this.palette,
          onPress: () => {
            this.cancel();
          },
        })
        if (this.isAllow()) {
          DeepViewButton({
            label: this.busy ? '允许中…' : '允许',
            variant: 'primary',
            disabled: this.busy || this.trimmedName().length === 0,
            palette: this.palette,
            onPress: () => {
              this.sendAllow();
            },
          })
        } else {
          DeepViewButton({
            label: this.busy ? '保存中…' : '保存',
            variant: 'primary',
            disabled: this.busy || this.value.trim().length === 0,
            palette: this.palette,
            onPress: () => {
              this.save();
            },
          })
        }
      }
      .margin({ top: 12 })
      if (this.error.length > 0) {
        Text(this.error)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.danger)
          .margin({ top: 8 })
      }
    }
    .alignItems(HorizontalAlign.Start)
  }
}

/**
 * 密钥卡的标题（帧与「等你处理」行共用，RN `secretTitle`）：allow 点名要交出的
 * 钥匙；填新钥匙点名要钥匙的 Bot。
 */
export function secretTitle(secret: SecretRequest, botName: string): string {
  const trimmedName = secret.name.trim();
  if (secret.kind === 'allow') {
    return trimmedName.length > 0
      ? autospaced(`允许 ${botName} 使用 ${trimmedName}？`)
      : '允许使用密钥';
  }
  return autospaced(`${botName} 需要一个密钥`);
}

// ---------------------------------------------------------------- 连接器请求

/**
 * 连接器卡（RN `ConnectorBody`）：请求连接某个连接器（如 GitHub）。mail 连接器
 * 不在手机上连（「请在电脑端设置邮箱。」）；其余连接器由父级决定是否提供连接入口。
 */
@ComponentV2
export struct ConnectorBody {
  @Param store: TeamStore = TeamStore.instance;
  @Param request: ConnectorRequest = new ConnectorRequest();
  /** 父级是否提供连接入口（RN `onConnect !== undefined`）。 */
  @Param connectable: boolean = true;
  @Param palette: Palette = new Palette();
  @Event onConnect: (connectorId: string) => void = (connectorId: string) => {};

  @Local busy: boolean = false;
  @Local failed: boolean = false;

  private mobileSupported(): boolean {
    // RN `connectors.ts:connectorCanConnectOnMobile`：mail 除外。
    return this.request.connectorId !== 'mail';
  }

  private async dismiss(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.failed = false;
    try {
      await this.store.updates.connectorRequestCancel(this.request.id);
    } catch (error) {
      this.failed = true;
    } finally {
      this.busy = false;
    }
  }

  build() {
    Column() {
      if (this.request.purpose.length > 0) {
        Text(this.request.purpose)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.ink2)
      }
      if (!(this.mobileSupported() && this.connectable)) {
        Text(this.mobileSupported() ? '在电脑上回答。' : '请在电脑端设置邮箱。')
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.ink2)
          .margin({ top: 8 })
      }
      Flex({
        wrap: FlexWrap.Wrap,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) },
        alignItems: ItemAlign.Center,
      }) {
        DeepViewButton({
          label: '关闭',
          variant: 'secondary',
          disabled: this.busy,
          palette: this.palette,
          onPress: () => {
            this.dismiss();
          },
        })
        if (this.mobileSupported() && this.connectable) {
          DeepViewButton({
            label: '连接',
            variant: 'primary',
            disabled: this.busy,
            palette: this.palette,
            onPress: () => {
              this.onConnect(this.request.connectorId);
            },
          })
        }
      }
      .margin({ top: 12 })
      if (this.failed) {
        Text('这项批准已经关闭了。')
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.danger)
          .margin({ top: 8 })
      }
    }
    .alignItems(HorizontalAlign.Start)
  }
}

// ---------------------------------------------------------------- 邮件请求

/**
 * 邮件卡（RN `MailBody`）：Bot 要代发的邮件（收件人 / 抄送 / 正文 / 附件），
 * 「丢弃 / 发送」二选一。附件行 = 名字（或路径）+ 体积后缀。
 */
@ComponentV2
export struct MailBody {
  @Param store: TeamStore = TeamStore.instance;
  @Param request: MailRequest = new MailRequest();
  @Param palette: Palette = new Palette();

  @Local busy: boolean = false;
  @Local failed: boolean = false;

  private async answer(choice: string): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.failed = false;
    try {
      await this.store.updates.mailSendAnswer(this.request.id, choice);
    } catch (error) {
      this.failed = true;
    } finally {
      this.busy = false;
    }
  }

  /** 附件展示行：有详情用详情，否则回退路径名；体积 0（= 没带）不显示后缀。 */
  private attachmentLines(): string[] {
    const raw = this.request.attachmentDetails.length > 0
      ? this.request.attachmentDetails
      : this.request.attachments;
    const out: string[] = [];
    for (let i = 0; i < raw.length; i += 1) {
      const file = raw[i];
      const label = file.name.length > 0 ? file.name : file.path;
      if (label.length === 0) {
        continue;
      }
      let size = '';
      if (file.size > 0 && Number.isFinite(file.size)) {
        size = file.size >= 1024 * 1024
          ? ` (${(file.size / (1024 * 1024)).toFixed(1)} MB)`
          : ` (${Math.max(1, Math.round(file.size / 1024))} KB)`;
      }
      out.push(label + size);
    }
    return out;
  }

  build() {
    Column() {
      if (this.request.to.length > 0) {
        // 纯模板串不走 t()：半角冒号原样（RN `${t('To')}: ${request.to}`）。
        Text('收件人: ' + this.request.to)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.ink2)
      }
      if (this.request.cc.length > 0) {
        Text('抄送: ' + this.request.cc)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.ink2)
          .margin({ top: 2 })
      }
      if (this.request.bcc.length > 0) {
        Text('密送: ' + this.request.bcc)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.ink2)
          .margin({ top: 2 })
      }
      if (this.attachmentLines().length > 0) {
        Text(this.attachmentLines().join(', '))
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.sub)
          .margin({ top: 4 })
      }
      if (this.request.body.length > 0) {
        Text(this.request.body)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.ink)
          .margin({ top: 6 })
      }
      Flex({
        wrap: FlexWrap.Wrap,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) },
        alignItems: ItemAlign.Center,
      }) {
        DeepViewButton({
          label: '丢弃',
          variant: 'secondary',
          disabled: this.busy,
          palette: this.palette,
          onPress: () => {
            this.answer('cancel');
          },
        })
        DeepViewButton({
          label: '发送',
          variant: 'primary',
          disabled: this.busy,
          palette: this.palette,
          onPress: () => {
            this.answer('send');
          },
        })
      }
      .margin({ top: 12 })
      if (this.failed) {
        Text('这项批准已经关闭了。')
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.danger)
          .margin({ top: 8 })
      }
    }
    .alignItems(HorizontalAlign.Start)
  }
}

// ---------------------------------------------------------------- 审批

/**
 * 审批卡（RN `ApprovalBody`）：工具审批的详情文本 / 原因 / 代码，加上
 * 「拒绝 / 允许一次」。`answerable !== true` 时只读（「在电脑上回答。」）。
 */
@ComponentV2
export struct ApprovalBody {
  @Param store: TeamStore = TeamStore.instance;
  @Param approval: Approval = new Approval();
  @Param palette: Palette = new Palette();

  @Local busy: boolean = false;
  @Local failed: boolean = false;

  private async answer(choice: string): Promise<void> {
    this.busy = true;
    this.failed = false;
    try {
      await this.store.updates.approvalAnswer(this.approval.id, choice);
    } catch (error) {
      this.failed = true;
    } finally {
      this.busy = false;
    }
  }

  build() {
    Column() {
      if (this.approval.detail !== undefined && this.approval.detail.text.length > 0) {
        Text(this.approval.detail.text)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.ink)
      }
      if (this.approval.reason.length > 0) {
        Text(this.approval.reason)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.ink2)
          .margin({ top: 4 })
          .maxLines(4)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (this.approval.detail !== undefined && this.approval.detail.code.length > 0) {
        Text(this.approval.detail.code)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.sub)
          .fontFamily('monospace')
          .margin({ top: 6 })
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (this.approval.answerable) {
        Flex({
          wrap: FlexWrap.Wrap,
          space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) },
          alignItems: ItemAlign.Center,
        }) {
          DeepViewButton({
            label: '拒绝',
            variant: 'secondary',
            disabled: this.busy,
            palette: this.palette,
            onPress: () => {
              this.answer('reject');
            },
          })
          DeepViewButton({
            label: '允许一次',
            variant: 'primary',
            disabled: this.busy,
            palette: this.palette,
            onPress: () => {
              this.answer('allow');
            },
          })
        }
        .margin({ top: 12 })
      } else {
        Text('在电脑上回答。')
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.ink2)
          .margin({ top: 8 })
      }
      if (this.failed) {
        Text('这项批准已经关闭了。')
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.danger)
          .margin({ top: 8 })
      }
    }
    .alignItems(HorizontalAlign.Start)
  }
}

// ---------------------------------------------------------------- 电脑使用询问

/**
 * 电脑使用询问（RN `ComputerAskBody`）：Bot 要打开某个 app，一次一卡，
 * 「拒绝 / 这一次 / 一直允许」。原生恒可答（浏览器 allowlist 分支不可达）。
 */
@ComponentV2
export struct ComputerAskBody {
  @Param store: TeamStore = TeamStore.instance;
  @Param askId: string = '';
  @Param palette: Palette = new Palette();

  @Local busy: boolean = false;
  @Local error: string = '';

  private busyRef: boolean = false;

  private async answer(outcome: string): Promise<void> {
    if (this.busyRef) {
      return;
    }
    this.busyRef = true;
    this.busy = true;
    this.error = '';
    try {
      await this.store.updates.computerAppAnswer(this.askId, outcome);
    } catch (failure) {
      this.error = errorMessageOf(failure);
    } finally {
      this.busyRef = false;
      this.busy = false;
    }
  }

  build() {
    Column() {
      Flex({
        wrap: FlexWrap.Wrap,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) },
        alignItems: ItemAlign.Center,
      }) {
        DeepViewButton({
          label: '拒绝',
          variant: 'secondary',
          disabled: this.busy,
          palette: this.palette,
          onPress: () => {
            this.answer('deny');
          },
        })
        DeepViewButton({
          label: '这一次',
          variant: 'secondary',
          disabled: this.busy,
          palette: this.palette,
          onPress: () => {
            this.answer('once');
          },
        })
        DeepViewButton({
          label: '一直允许',
          variant: 'primary',
          disabled: this.busy,
          palette: this.palette,
          onPress: () => {
            this.answer('always');
          },
        })
      }
      if (this.error.length > 0) {
        Text(this.error)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.danger)
          .margin({ top: 8 })
      }
    }
    .alignItems(HorizontalAlign.Start)
  }
}

// ---------------------------------------------------------------- 电脑接管

/**
 * 电脑接管卡（RN `ComputerHoldBody`）：Bot 把电脑交给用户，「跳过 / 我完成了」。
 * `hold.note`/`hold.reason` 是 host 给的说明文案。
 */
@ComponentV2
export struct ComputerHoldBody {
  @Param store: TeamStore = TeamStore.instance;
  @Param botId: string = '';
  @Param hold: TailComputerHold = new TailComputerHold();
  @Param palette: Palette = new Palette();

  @Local busy: boolean = false;
  @Local error: string = '';

  private busyRef: boolean = false;

  private holdText(): string {
    // RN `hold.note || hold.reason`（`''` 哨兵等价 RN 的 falsy 短路）。
    return this.hold.note.length > 0 ? this.hold.note : this.hold.reason;
  }

  private async answer(outcome: string): Promise<void> {
    if (this.busyRef) {
      return;
    }
    this.busyRef = true;
    this.busy = true;
    this.error = '';
    try {
      await this.store.updates.computerHoldAnswer(this.botId, outcome);
    } catch (failure) {
      this.error = errorMessageOf(failure);
    } finally {
      this.busyRef = false;
      this.busy = false;
    }
  }

  build() {
    Column() {
      if (this.holdText().length > 0) {
        Text(this.holdText())
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.ink2)
      }
      Flex({
        wrap: FlexWrap.Wrap,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) },
        alignItems: ItemAlign.Center,
      }) {
        DeepViewButton({
          label: '跳过',
          variant: 'secondary',
          disabled: this.busy,
          palette: this.palette,
          onPress: () => {
            this.answer('skip');
          },
        })
        DeepViewButton({
          label: '我完成了',
          variant: 'primary',
          disabled: this.busy,
          palette: this.palette,
          onPress: () => {
            this.answer('done');
          },
        })
      }
      .margin({ top: 12 })
      if (this.error.length > 0) {
        Text(this.error)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.danger)
          .margin({ top: 8 })
      }
    }
    .alignItems(HorizontalAlign.Start)
  }
}

// ---------------------------------------------------------------- 浏览器交接

/**
 * 浏览器交接卡（RN `HandoffBody`）：Bot 交回浏览器，「卡片（查看）/ 跳过 / 完成」。
 */
@ComponentV2
export struct HandoffBody {
  @Param store: TeamStore = TeamStore.instance;
  @Param handoff: TailBrowserHandoff = new TailBrowserHandoff();
  @Param botId: string = '';
  /** 父级是否提供「卡片」查看入口（RN `onView !== undefined`）。 */
  @Param viewable: boolean = true;
  @Param palette: Palette = new Palette();
  @Event onView: () => void = () => {};

  @Local busy: boolean = false;

  private handoffText(): string {
    // RN `handoff.note ?? handoff.reason`（`''` 哨兵 = nullish）。
    return this.handoff.note.length > 0 ? this.handoff.note : this.handoff.reason;
  }

  private async answer(outcome: string): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      // RN `.catch(() => {})`：交接答复失败静默，下一轮 state 收敛。
      await this.store.updates.browserGiveBack(this.botId, outcome, this.handoff.callId);
    } catch (error) {
      // 静默（RN 同款空 catch）。
    } finally {
      this.busy = false;
    }
  }

  build() {
    Column() {
      if (this.handoffText().length > 0) {
        Text(this.handoffText())
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.ink2)
      }
      Flex({
        wrap: FlexWrap.Wrap,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) },
        alignItems: ItemAlign.Center,
      }) {
        if (this.viewable) {
          DeepViewButton({
            label: '卡片',
            variant: 'secondary',
            palette: this.palette,
            onPress: () => {
              this.onView();
            },
          })
        }
        DeepViewButton({
          label: '跳过',
          variant: 'secondary',
          disabled: this.busy,
          palette: this.palette,
          onPress: () => {
            this.answer('skip');
          },
        })
        DeepViewButton({
          label: '完成',
          variant: 'primary',
          disabled: this.busy,
          palette: this.palette,
          onPress: () => {
            this.answer('done');
          },
        })
      }
      .margin({ top: 12 })
    }
    .alignItems(HorizontalAlign.Start)
  }
}

// ---------------------------------------------------------------- 学习提案

/** 超过该行数的学习 diff 折叠成「展开全部 N 行」（RN `LEARNING_COLLAPSE_ROWS`）。 */
const LEARNING_COLLAPSE_ROWS: number = 8;

/**
 * 学习卡（RN `LearningBody`）：AGENTS.md 编辑按「删旧 + 增新」逐条展开，技能
 * 文件按 LCS 行 diff；改动行等宽字体、增行铺 hover、删行危险色。stale 提案
 * （host 已定案）随下一轮 state 消失，不挂成无法回答的幽灵。
 */
@ComponentV2
export struct LearningBody {
  @Param store: TeamStore = TeamStore.instance;
  @Param proposal: LearningProposal = new LearningProposal();
  @Param palette: Palette = new Palette();

  @Local rows: LearningRow[] = [];
  @Local showAll: boolean = false;
  @Local busy: boolean = false;
  @Local error: string = '';

  private busyRef: boolean = false;

  aboutToAppear(): void {
    this.rebuildRows();
  }

  @Monitor('proposal')
  onProposalChange(): void {
    this.rebuildRows();
  }

  /** diff 是派生态：提案变了重建，不在 build 里反复跑 LCS。 */
  private rebuildRows(): void {
    const rows: LearningRow[] = [];
    if (this.proposal.kind === 'agents') {
      // RN `(proposal.edits ?? []).flatMap(agentEditRows)`。
      for (let i = 0; i < this.proposal.edits.length; i += 1) {
        const editRows = agentEditRows(this.proposal.edits[i]);
        for (let j = 0; j < editRows.length; j += 1) {
          rows.push(editRows[j]);
        }
      }
    } else {
      // RN `lineDiff(action === 'update' ? previous?.content ?? '' : '', content ?? '')`；
      // `previousContent` 是 Models 的平铺哨兵（`''` = 没带）。
      const before = this.proposal.action === 'update' ? this.proposal.previousContent : '';
      const diff = lineDiff(before, this.proposal.content);
      for (let j = 0; j < diff.length; j += 1) {
        rows.push(diff[j]);
      }
    }
    this.rows = rows;
  }

  private folds(): boolean {
    return this.rows.length > LEARNING_COLLAPSE_ROWS;
  }

  private visibleRows(): LearningRow[] {
    if (this.folds() && !this.showAll) {
      return this.rows.slice(0, LEARNING_COLLAPSE_ROWS);
    }
    return this.rows;
  }

  /** 行前缀：`+ `（U+2212 的 `− `）或两个空格（RN 同款字符）。 */
  private rowPrefix(kind: string): string {
    if (kind === 'added') {
      return '+ ';
    }
    if (kind === 'removed') {
      return '− ';
    }
    return '  ';
  }

  /** RN `agents ? edits?.map(e => e.why).filter(Boolean) : [why]`。 */
  private whys(): string[] {
    const out: string[] = [];
    if (this.proposal.kind === 'agents') {
      for (let i = 0; i < this.proposal.edits.length; i += 1) {
        if (this.proposal.edits[i].why.length > 0) {
          out.push(this.proposal.edits[i].why);
        }
      }
    } else if (this.proposal.why.length > 0) {
      out.push(this.proposal.why);
    }
    return out;
  }

  private headLabel(): string {
    return this.proposal.kind === 'agents' ? this.proposal.folder
      : `skills/${this.proposal.name}/SKILL.md`;
  }

  private async answer(approve: boolean): Promise<void> {
    if (this.busyRef) {
      return;
    }
    this.busyRef = true;
    this.busy = true;
    this.error = '';
    try {
      await this.store.updates.learningAnswer(this.proposal.id, approve);
    } catch (failure) {
      // unlock/canceled：host 已定案，卡随下一轮 state 消失；
      // bot/stale 之外的一切失败保卡可重试（learning-card-model.js）。
      const code = errorCodeOf(failure);
      if (code !== 'unlock/canceled' && answerKeepsCard(code)) {
        this.error = errorMessageOf(failure);
      }
    } finally {
      this.busyRef = false;
      this.busy = false;
    }
  }

  build() {
    Column() {
      Text(this.headLabel())
        .fontSize(13)
        .lineHeight(18)
        .fontColor(this.palette.ink)
      if (this.proposal.description.length > 0) {
        Text(this.proposal.description)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.ink2)
          .margin({ top: 6 })
      }
      Column() {
        ForEach(this.visibleRows(), (row: LearningRow, index: number) => {
          Text(this.rowPrefix(row.kind) + row.line)
            .fontSize(12)
            .lineHeight(19)
            .fontColor(row.kind === 'removed' ? this.palette.danger : this.palette.ink)
            .backgroundColor(row.kind === 'added' ? this.palette.hover : Color.Transparent)
            .fontFamily('monospace')
        }, (row: LearningRow, index: number) => String(index))
        if (this.folds()) {
          Text(this.showAll ? '收起' : `展开全部 ${this.rows.length} 行`)
            .fontSize(12)
            .lineHeight(16)
            .fontColor(this.palette.accent)
            .margin({ top: 6 })
            .padding({ top: 4, bottom: 4 })
            .alignSelf(ItemAlign.Start)
            .onClick(() => {
              this.showAll = !this.showAll;
            })
        }
      }
      .margin({ top: 8 })
      .alignItems(HorizontalAlign.Start)
      ForEach(this.whys(), (why: string, index: number) => {
        Text(why)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.ink2)
          .margin({ top: 8 })
      }, (why: string, index: number) => String(index))
      if (this.error.length > 0) {
        Text(this.error)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.danger)
          .margin({ top: 8 })
      }
      Flex({
        wrap: FlexWrap.Wrap,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) },
        alignItems: ItemAlign.Center,
      }) {
        DeepViewButton({
          label: '拒绝',
          variant: 'secondary',
          disabled: this.busy,
          palette: this.palette,
          onPress: () => {
            this.answer(false);
          },
        })
        DeepViewButton({
          label: '批准',
          variant: 'primary',
          disabled: this.busy,
          palette: this.palette,
          onPress: () => {
            this.answer(true);
          },
        })
      }
      .margin({ top: 12 })
    }
    .alignItems(HorizontalAlign.Start)
  }
}

/** 学习卡标题（RN `learningTitle`）：AGENTS.md 更新 / 技能更新 · 名 / 新技能 · 名。 */
export function learningTitle(proposal: LearningProposal): string {
  if (proposal.kind === 'agents') {
    return 'AGENTS.md 更新';
  }
  return (proposal.action === 'update' ? '技能更新' : '新技能') + ' · ' + proposal.name;
}

// ---------------------------------------------------------------- 卡死修复

/**
 * 桌面修复卡（`turn-error.js`）的手机版：按 host 失败码说明哪里坏了、怎么修。
 * `status` 用 `0` 哨兵表示「没带」（RN `undefined`）；带参词条以 `autospaced()`
 * 复刻 t() 的 Han↔Latin 补空格。
 */
export function failureText(code: string, name: string, provider: string, status: number): string {
  if (code === 'MISSING_CREDENTIAL') {
    return autospaced(`${name} 用的模型还没有 API Key。`);
  }
  if (code === 'INVALID_CREDENTIAL') {
    return '这个 API Key 的格式不对。';
  }
  if (code === 'AUTH') {
    return status !== 0
      ? autospaced(`${provider} 不接受现在的 API Key（${status}）。`)
      : autospaced(`${provider} 不接受现在的 API Key。`);
  }
  if (code === 'QUOTA') {
    return status !== 0
      ? autospaced(`${provider} 的余额或额度不够了（${status}）。`)
      : autospaced(`${provider} 的余额或额度不够了。`);
  }
  if (code === 'ACCOUNT_QUOTA') {
    return 'DeepSeek 账号余额不足。';
  }
  if (code === 'ACCOUNT_SIGN_IN_REQUIRED' || code === 'ACCOUNT_SIGNED_OUT' ||
    code === 'ACCOUNT_TOKEN_INVALID') {
    return 'DeepSeek 账号的登录失效了。';
  }
  return '这一轮运行失败了。';
}

/** `blockedActions` 的结果（RN 的内联对象，ArkTS 收成具名类）。 */
export class BlockedActions {
  key: boolean = false;
  topUp: boolean = false;
  keyLabel: string = '';
}

/**
 * 卡死卡出哪些按钮（RN `blockedActions`）。`provider` 参数保留 RN 签名
 * （实际判定用 `blocked.provider`，RN 同款）。
 */
export function blockedActions(blocked: BotBlocked, provider: string): BlockedActions {
  const out = new BlockedActions();
  out.key = blocked.code === 'MISSING_CREDENTIAL' || blocked.code === 'INVALID_CREDENTIAL' ||
    blocked.code === 'AUTH';
  out.topUp = (blocked.code === 'QUOTA' && blocked.provider === 'deepseek-official') ||
    blocked.code === 'ACCOUNT_QUOTA';
  out.keyLabel = blocked.code === 'MISSING_CREDENTIAL' ? '填入 API Key' : '重新填 Key';
  return out;
}

/**
 * 卡死卡（RN `BlockedBody`）：按失败码给出去修的入口 —— 填/换 Key、去充值、
 * 换个模型。行本身无 margin（`answerRowNoMargin`），紧贴帧内标题。
 */
@ComponentV2
export struct BlockedBody {
  @Param bot: Bot = new Bot();
  @Param palette: Palette = new Palette();
  @Event onOpenProviders: () => void = () => {};
  @Event onOpenBotDetails: () => void = () => {};
  @Event onTopUp: () => void = () => {};

  private blocked(): BotBlocked {
    return this.bot.blocked === undefined ? new BotBlocked() : this.bot.blocked;
  }

  private actions(): BlockedActions {
    return blockedActions(this.blocked(), '');
  }

  build() {
    Flex({
      wrap: FlexWrap.Wrap,
      space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) },
      alignItems: ItemAlign.Center,
    }) {
      if (this.actions().key) {
        DeepViewButton({
          label: this.actions().keyLabel,
          variant: 'primary',
          palette: this.palette,
          onPress: () => {
            this.onOpenProviders();
          },
        })
      }
      if (this.actions().topUp) {
        DeepViewButton({
          label: '去充值 ↗',
          variant: 'primary',
          palette: this.palette,
          onPress: () => {
            this.onTopUp();
          },
        })
      }
      DeepViewButton({
        label: '换个模型',
        variant: 'secondary',
        palette: this.palette,
        onPress: () => {
          this.onOpenBotDetails();
        },
      })
    }
  }
}

// ---------------------------------------------------------------- 旁注（btw）

/** 旁注正文（RN `BtwBody`）：失败（危险色）或回答（16/22 ink2）。 */
@ComponentV2
export struct BtwBody {
  @Param card: BtwCard = new BtwCard();
  @Param palette: Palette = new Palette();

  build() {
    Column() {
      if (this.card.failure.length > 0) {
        Text(this.card.failure)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.palette.danger)
      }
      if (this.card.answer.length > 0) {
        Text(this.card.answer)
          .fontSize(16)
          .lineHeight(22)
          .fontColor(this.palette.ink2)
      }
    }
    .alignItems(HorizontalAlign.Start)
  }
}

// ---------------------------------------------------------------- 跳转提醒

/**
 * 内联视图卡不在最新一行时的跳转提醒（RN `ViewJumpBody`）：一行紧凑卡 +
 * 单个「视图」按钮把卡片滚进视野（最新一行不需要，卡本身就近在眼前）。
 */
@ComponentV2
export struct ViewJumpBody {
  @Param label: string = '';
  @Param palette: Palette = new Palette();
  @Event onJump: () => void = () => {};

  build() {
    Row({ space: 8 }) {
      Text(this.label)
        .fontSize(13)
        .lineHeight(18)
        .fontColor(this.palette.ink)
        .fontWeight(500)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      DeepViewButton({
        label: '视图',
        variant: 'primary',
        flex: false,
        palette: this.palette,
        onPress: () => {
          this.onJump();
        },
      })
    }
    .alignItems(VerticalAlign.Center)
    .width('100%')
  }
}

// ---------------------------------------------------------------- 组合层

/**
 * 旁注尾卡（RN `BtwTailCard`）。旁注的删除在卡帧上（对齐桌面 44×44 的卡关闭），
 * 不在正文里放小按钮。
 */
@ComponentV2
struct BtwTailCard {
  @Param store: TeamStore = TeamStore.instance;
  @Param spec: TailCard = new TailCard();
  @Param indent: boolean = false;
  @Param palette: Palette = new Palette();

  @Local busy: boolean = false;

  private async drop(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      // RN `.catch(() => {})`：删除失败静默，下一轮 state 收敛。
      await this.store.chat.btwDelete(this.spec.sessionId, this.spec.card.id);
    } catch (error) {
      // 静默（RN 同款空 catch）。
    } finally {
      this.busy = false;
    }
  }

  build() {
    DeepViewCard({
      variant: 'active',
      indent: this.indent,
      palette: this.palette,
      title: this.spec.card.question.length > 0 ? this.spec.card.question : '旁注',
      detailText: this.spec.card.question.length > 0 ? '旁注' : '',
      detailSub: true,
      dismissible: true,
      dismissLabel: '删除旁注',
      dismissDisabled: this.busy,
      onDismiss: () => {
        this.drop();
      },
    }) {
      BtwBody({ card: this.spec.card, palette: this.palette })
    }
  }
}

/**
 * 尾卡的唯一组合层（RN `PendingTailCard`）：`DeepViewCard` 出帧、标题行和几何，
 * body 只出内容。ChatPage 的尾部行全部经这里渲染，别无二门。
 */
@ComponentV2
export struct PendingTailCard {
  @Param spec: TailCard = new TailCard();
  @Param indent: boolean = false;
  @Param palette: Palette = new Palette();
  /** 问题草稿与密钥擦除注册表由宿主页面下发（T023 接线）。 */
  @Param drafts: Map<string, Object> = new Map<string, Object>();
  @Param wipe: SensitiveWipeRegistry = new SensitiveWipeRegistry();
  /** 父级是否提供连接器连接入口（RN `onOpenConnector !== undefined`）。 */
  @Param connectable: boolean = true;
  /** 父级是否提供浏览器交接的「卡片」查看入口（RN `onViewBrowser !== undefined`）。 */
  @Param viewable: boolean = true;
  @Event onOpenConnector: (connectorId: string) => void = (connectorId: string) => {};
  @Event onViewBrowser: () => void = () => {};
  @Event onViewSettled: () => void = () => {};
  @Event onJumpToRow: (rowKey: string) => void = (rowKey: string) => {};
  @Event onOpenProviders: () => void = () => {};
  @Event onOpenBotDetails: () => void = () => {};
  @Event onTopUp: () => void = () => {};

  private blockedOf(): BotBlocked {
    return this.spec.bot.blocked === undefined ? new BotBlocked() : this.spec.bot.blocked;
  }

  /** RN `spec.providerName ?? spec.bot.blocked?.provider ?? ''`。 */
  private blockedProvider(): string {
    if (this.spec.providerName.length > 0) {
      return this.spec.providerName;
    }
    return this.blockedOf().provider;
  }

  /** RN `spec.ask.botName ?? t('the Bot')`（zh 的 'the Bot' = 'Bot'）。 */
  private askBotName(): string {
    return this.spec.ask.botName.length > 0 ? this.spec.ask.botName : 'Bot';
  }

  private questionTitle(): string {
    const question = this.spec.question.question;
    const text = question.length > 0 ? question : '追问';
    return this.spec.botName.length > 0 ? `${this.spec.botName} · ${text}` : text;
  }

  private connectorTitle(): string {
    const bot = this.spec.botName.length > 0 ? this.spec.botName : 'Bot';
    const name = this.spec.connector.name.length > 0
      ? this.spec.connector.name
      : this.spec.connector.connectorId;
    return autospaced(`${bot} 需要 ${name}`);
  }

  build() {
    if (this.spec.kind === 'blocked') {
      DeepViewCard({
        variant: 'active',
        indent: this.indent,
        tone: 'alert',
        palette: this.palette,
        title: failureText(this.blockedOf().code, this.spec.bot.name,
          this.blockedProvider(), this.blockedOf().status),
      }) {
        BlockedBody({
          bot: this.spec.bot,
          palette: this.palette,
          onOpenProviders: () => {
            this.onOpenProviders();
          },
          onOpenBotDetails: () => {
            this.onOpenBotDetails();
          },
          onTopUp: () => {
            this.onTopUp();
          },
        })
      }
    } else if (this.spec.kind === 'computer-ask') {
      DeepViewCard({
        variant: 'active',
        indent: this.indent,
        palette: this.palette,
        title: autospaced(`允许 ${this.askBotName()} 使用 ${this.spec.ask.appName} 吗？`),
      }) {
        ComputerAskBody({
          askId: this.spec.ask.id,
          palette: this.palette,
        })
      }
    } else if (this.spec.kind === 'computer-hold') {
      DeepViewCard({
        variant: 'active',
        indent: this.indent,
        palette: this.palette,
        title: '电脑交接',
      }) {
        ComputerHoldBody({
          botId: this.spec.botId,
          hold: this.spec.hold,
          palette: this.palette,
        })
      }
    } else if (this.spec.kind === 'learning') {
      DeepViewCard({
        variant: 'active',
        indent: this.indent,
        palette: this.palette,
        title: learningTitle(this.spec.proposal),
        badgeText: '等待批准',
      }) {
        LearningBody({
          proposal: this.spec.proposal,
          palette: this.palette,
        })
      }
    } else if (this.spec.kind === 'approval') {
      DeepViewCard({
        variant: 'active',
        indent: this.indent,
        palette: this.palette,
        title: this.spec.approval.tool.length > 0 ? this.spec.approval.tool : '审批',
        detailText: this.spec.approval.taskTitle,
      }) {
        ApprovalBody({
          approval: this.spec.approval,
          palette: this.palette,
        })
      }
    } else if (this.spec.kind === 'question') {
      DeepViewCard({
        variant: 'active',
        indent: this.indent,
        palette: this.palette,
        title: this.questionTitle(),
      }) {
        QuestionBody({
          question: this.spec.question,
          sessionId: this.spec.sessionId,
          palette: this.palette,
          drafts: this.drafts,
        })
      }
    } else if (this.spec.kind === 'secret') {
      DeepViewCard({
        variant: 'active',
        indent: this.indent,
        palette: this.palette,
        title: secretTitle(this.spec.secret,
          this.spec.botName.length > 0 ? this.spec.botName : 'Bot'),
      }) {
        SecretBody({
          secret: this.spec.secret,
          botName: this.spec.botName,
          palette: this.palette,
          wipe: this.wipe,
        })
      }
    } else if (this.spec.kind === 'connector') {
      DeepViewCard({
        variant: 'active',
        indent: this.indent,
        palette: this.palette,
        title: this.connectorTitle(),
      }) {
        ConnectorBody({
          request: this.spec.connector,
          connectable: this.connectable,
          palette: this.palette,
          onConnect: (connectorId: string) => {
            this.onOpenConnector(connectorId);
          },
        })
      }
    } else if (this.spec.kind === 'mail') {
      DeepViewCard({
        variant: 'active',
        indent: this.indent,
        palette: this.palette,
        title: this.spec.mail.subject.length > 0 ? this.spec.mail.subject : '发送邮件',
      }) {
        MailBody({
          request: this.spec.mail,
          palette: this.palette,
        })
      }
    } else if (this.spec.kind === 'handoff') {
      DeepViewCard({
        variant: 'active',
        indent: this.indent,
        palette: this.palette,
        title: '浏览器交接',
      }) {
        HandoffBody({
          handoff: this.spec.handoff,
          botId: this.spec.botId,
          viewable: this.viewable,
          palette: this.palette,
          onView: () => {
            this.onViewBrowser();
          },
        })
      }
    } else if (this.spec.kind === 'view') {
      // RN `view.tsx:ViewCard` = DeepViewCard(active) + ViewBlueprintBody；
      // 这里 DeepViewCard 出帧，ShownViewCard 以 bare 模式出蓝图正文。
      DeepViewCard({
        variant: 'active',
        indent: this.indent,
        palette: this.palette,
        title: this.spec.view.title,
      }) {
        ShownViewCard({
          sessionId: this.spec.sessionId,
          viewId: this.spec.view.id,
          title: this.spec.view.title,
          root: this.spec.view.view,
          palette: this.palette,
          bare: true,
          drafts: this.drafts,
          onSettled: () => {
            this.onViewSettled();
          },
        })
      }
    } else if (this.spec.kind === 'view-jump') {
      DeepViewCard({
        variant: 'settled',
        indent: this.indent,
        palette: this.palette,
      }) {
        ViewJumpBody({
          label: this.spec.label,
          palette: this.palette,
          onJump: () => {
            this.onJumpToRow(this.spec.rowKey);
          },
        })
      }
    } else if (this.spec.kind === 'btw') {
      BtwTailCard({
        spec: this.spec,
        indent: this.indent,
        palette: this.palette,
      })
    }
  }
}
