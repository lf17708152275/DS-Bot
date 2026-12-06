// Dock 里的 8 张待办卡片。来源：`mobile/src/screens/chat/dock.tsx`
// （QuestionCard 168 / ApprovalCard 214 / SecretCard 252 / ConnectorRequestCard 295 /
//  MailRequestCard 334 / BtwCard 390 / HandoffCard 425 / LearningCard 124）。
//
// 这是**重写**：按钮语义与信息层级对齐 RN，布局按 ArkUI 习惯重新组织（Text 当按钮、
// 触摸区 ≥44vp），文案中文硬编码（与现有页面一致）。
//
// 每张卡片自己管 busy/failed，不弹全局提示；错误就地显示一行红字，与 RN 一致。

import {
  Approval,
  BtwCard,
  ConnectorRequest,
  LearningEdit,
  LearningProposal,
  MailAttachment,
  MailRequest,
  Question,
  QuestionOption,
  SecretRequest
} from '../data/Models';
import { Palette, FontSize, Space } from '../common/Theme';
import { TeamStore } from '../data/TeamStore';

function errorCodeOf(failure: Object): string {
  const record = failure as Record<string, Object>;
  const code = record['code'];
  return typeof code === 'string' ? code as string : '';
}

function errorMessageOf(failure: Object): string {
  return failure instanceof Error ? failure.message : '';
}

// ---------------------------------------------------------------- 通用小件

/** 主按钮：accent 底 + card 字。 */
@Builder
function primaryButton(label: string, enabled: boolean, palette: Palette, action: () => void) {
  Text(label)
    .fontSize(FontSize.body)
    .fontWeight(600)
    .fontColor(enabled ? palette.card : palette.sub)
    .textAlign(TextAlign.Center)
    .constraintSize({ minHeight: 44, minWidth: 104 })
    .padding({ left: Space.lg, right: Space.lg })
    .borderRadius(9999)
    .backgroundColor(enabled ? palette.accent : palette.hover)
    .onClick(() => {
      if (enabled) {
        action();
      }
    })
    .accessibilityText(label)
}

/** 次按钮：hover 底 + ink 字。 */
@Builder
function quietButton(label: string, enabled: boolean, palette: Palette, action: () => void) {
  Text(label)
    .fontSize(FontSize.body)
    .fontColor(enabled ? palette.ink : palette.sub)
    .textAlign(TextAlign.Center)
    .constraintSize({ minHeight: 44, minWidth: 104 })
    .padding({ left: Space.lg, right: Space.lg })
    .borderRadius(9999)
    .backgroundColor(palette.hover)
    .onClick(() => {
      if (enabled) {
        action();
      }
    })
    .accessibilityText(label)
}

@Builder
function failureLine(message: string, palette: Palette) {
  if (message.length > 0) {
    Text(message)
      .fontSize(FontSize.caption)
      .fontColor(palette.danger)
      .margin({ top: Space.sm })
      .accessibilityText(message)
  }
}

// ---------------------------------------------------------------- 提问

/** `answer-question`：单选点了就发；多选或无选项时给输入框 + 提交。 */
@ComponentV2
export struct QuestionCard {
  @Param store: TeamStore = TeamStore.instance;
  @Param palette: Palette = new Palette();
  @Param question: Question = new Question();
  @Param sessionId: string = '';
  @Param bare: boolean = false;
  @Local picked: string[] = [];
  @Local custom: string = '';
  @Local busy: boolean = false;
  @Local failed: string = '';

  private multi(): boolean {
    return this.question.multiSelect;
  }

  private async send(selected: string[]): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.failed = '';
    try {
      await this.store.updates.answerQuestion(this.sessionId, this.question.id, selected, this.custom.trim());
    } catch (failure) {
      this.failed = '这个问题已经关闭了。';
    }
    this.busy = false;
  }

  private toggle(label: string): void {
    if (this.busy) {
      return;
    }
    if (!this.multi()) {
      this.send([label]);
      return;
    }
    const next: string[] = [];
    let found = false;
    for (let i = 0; i < this.picked.length; i += 1) {
      if (this.picked[i] === label) {
        found = true;
      } else {
        next.push(this.picked[i]);
      }
    }
    if (!found) {
      next.push(label);
    }
    this.picked = next;
  }

  private pickedIndex(label: string): number {
    return this.picked.indexOf(label);
  }

  private canSubmit(): boolean {
    return !this.busy && (this.picked.length > 0 || this.custom.trim().length > 0);
  }

  build() {
    Column({ space: Space.xs }) {
      if (!this.bare) {
        Text(this.question.question.length > 0 ? this.question.question : '需要你回答')
          .fontSize(FontSize.body)
          .fontWeight(600)
          .fontColor(this.palette.ink)
          .width('100%')
      }
      if (this.question.detail.length > 0) {
        Text(this.question.detail)
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .width('100%')
      }
      Column() {
        ForEach(this.question.options, (option: QuestionOption, index: number) => {
          Text(option.label)
            .fontSize(FontSize.body)
            .fontColor(this.pickedIndex(option.label) >= 0 ? this.palette.accent : this.palette.ink)
            .width('100%')
            .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
            .constraintSize({ minHeight: 44 })
            .border({ width: { top: index === 0 ? 0 : 1 }, color: { top: this.palette.line } })
            .onClick(() => {
              this.toggle(option.label);
            })
        }, (option: QuestionOption, index: number) => 'qo:' + index + ':' + option.label)
      }
      .width('100%')
      .margin({ top: Space.sm })
      .borderRadius(12)
      .border({ width: 1, color: this.palette.line })
      if (this.multi() || this.question.options.length === 0) {
        Row({ space: Space.sm }) {
          TextInput({ text: this.custom, placeholder: '你的回答' })
            .layoutWeight(1)
            .constraintSize({ minHeight: 44 })
            .backgroundColor(this.palette.hover)
            .fontColor(this.palette.ink)
            .placeholderColor(this.palette.sub)
            .borderRadius(12)
            .onChange((value: string) => {
              this.custom = value;
            })
          primaryButton('提交', this.canSubmit(), this.palette, () => {
            this.send(this.picked);
          })
        }
        .width('100%')
        .margin({ top: Space.sm })
      }
      failureLine(this.failed, this.palette)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(this.bare ? 0 : Space.lg)
    .backgroundColor(this.bare ? Color.Transparent : this.palette.card)
    .borderRadius(this.bare ? 0 : 16)
    .border(this.bare ? { width: 0 } : { width: 1, color: this.palette.line, radius: 16 })
  }
}

// ---------------------------------------------------------------- 审批

/** `approval-answer`：`choice` 由电脑端定义（`allow` / `reject`）。 */
@ComponentV2
export struct ApprovalCard {
  @Param store: TeamStore = TeamStore.instance;
  @Param palette: Palette = new Palette();
  @Param approval: Approval = new Approval();
  @Param bare: boolean = false;
  @Local busy: boolean = false;
  @Local failed: string = '';

  private titleText(): string {
    const parts: string[] = [];
    if (this.approval.taskTitle.length > 0) {
      parts.push(this.approval.taskTitle);
    }
    parts.push(this.approval.tool.length > 0 ? this.approval.tool : '审批');
    return parts.join(' · ');
  }

  private detailText(): string {
    const detail = this.approval.detail;
    return detail === undefined ? '' : detail.text;
  }

  private detailCode(): string {
    const detail = this.approval.detail;
    return detail === undefined ? '' : detail.code;
  }

  private async answer(choice: string): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.failed = '';
    try {
      await this.store.updates.approvalAnswer(this.approval.id, choice);
    } catch (failure) {
      this.failed = '这个审批已经失效了。';
    }
    this.busy = false;
  }

  build() {
    Column({ space: Space.xs }) {
      if (!this.bare) {
        Text(this.titleText())
          .fontSize(FontSize.body)
          .fontWeight(600)
          .fontColor(this.palette.ink)
          .width('100%')
      } else if (this.approval.taskTitle.length > 0) {
        Text(this.approval.taskTitle)
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .width('100%')
      }
      if (this.detailText().length > 0) {
        Text(this.detailText())
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink)
          .width('100%')
          .margin({ top: Space.xs })
      }
      if (this.approval.reason.length > 0) {
        Text(this.approval.reason)
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .maxLines(4)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .margin({ top: Space.xs })
      }
      if (this.detailCode().length > 0) {
        Scroll() {
          Text(this.detailCode())
            .fontSize(FontSize.caption)
            .fontFamily('monospace')
            .fontColor(this.palette.sub)
        }
        .scrollable(ScrollDirection.Horizontal)
        .width('100%')
        .margin({ top: Space.sm })
      }
      if (this.approval.answerable) {
        Row({ space: Space.sm }) {
          quietButton('拒绝', !this.busy, this.palette, () => {
            this.answer('reject');
          })
          primaryButton(this.busy ? '处理中…' : '允许一次', !this.busy, this.palette, () => {
            this.answer('allow');
          })
        }
        .width('100%')
        .margin({ top: Space.md })
      } else {
        Text('请在电脑端处理这个审批。')
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .margin({ top: Space.sm })
      }
      failureLine(this.failed, this.palette)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(this.bare ? 0 : Space.lg)
    .backgroundColor(this.bare ? Color.Transparent : this.palette.card)
    .borderRadius(this.bare ? 0 : 16)
    .border(this.bare ? { width: 0 } : { width: 1, color: this.palette.line, radius: 16 })
  }
}

// ---------------------------------------------------------------- 密钥

/**
 * `secret-allow` / `secret-set` / `secret-cancel`。
 *
 * 三种操作都带 `requestId = secret.id`（RN `dock.tsx:260`）；
 * `kind === 'allow'` 区分「允许使用已有密钥」与「填一个新密钥」。
 */
@ComponentV2
export struct SecretCard {
  @Param store: TeamStore = TeamStore.instance;
  @Param palette: Palette = new Palette();
  @Param secret: SecretRequest = new SecretRequest();
  @Param bare: boolean = false;
  @Local value: string = '';
  @Local busy: boolean = false;
  @Local failed: string = '';

  private allowMode(): boolean {
    return this.secret.kind === 'allow';
  }

  private titleText(): string {
    const name = this.secret.name.length > 0 ? this.secret.name : '密钥';
    return this.allowMode() ? '允许 Bot 使用 ' + name + '？' : name + ' 需要一个密钥';
  }

  private async allow(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.failed = '';
    try {
      await this.store.updates.secretAllow(this.secret.id);
    } catch (failure) {
      this.failed = this.failureText(failure);
    }
    this.busy = false;
  }

  private async cancel(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.failed = '';
    try {
      await this.store.updates.secretCancel(this.secret.id);
    } catch (failure) {
      this.failed = this.failureText(failure);
    }
    this.busy = false;
  }

  private async save(): Promise<void> {
    if (this.busy || this.value.trim().length === 0) {
      return;
    }
    const pending = this.value;
    this.busy = true;
    this.failed = '';
    try {
      // 这是「回答挂起请求」语义：payload 严格等于 `{ requestId, value }`，
      // 不带 name（RN `dock.tsx:284`）。带 name 的形态是密钥页新建密钥用的
      // （`manage.tsx:1199`，不带 requestId），两种语义不能混发。
      await this.store.updates.secretSet(this.secret.id, '', pending);
      this.value = '';
    } catch (failure) {
      this.failed = this.failureText(failure);
    }
    this.busy = false;
  }

  private failureText(failure: Object): string {
    if (errorCodeOf(failure) === 'unlock/canceled') {
      return '';
    }
    const message = errorMessageOf(failure);
    return message.length > 0 ? message : '这个请求已经失效了。';
  }

  build() {
    Column({ space: Space.xs }) {
      Text(this.titleText())
        .fontSize(this.bare ? FontSize.caption : FontSize.body)
        .fontWeight(this.bare ? 400 : 600)
        .fontColor(this.bare ? this.palette.ink2 : this.palette.ink)
        .width('100%')
      if (this.allowMode() && this.secret.scope.length > 0) {
        Text(this.secret.scope.join('、'))
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .width('100%')
          .margin({ top: Space.xs })
      }
      if (!this.allowMode()) {
        TextInput({ text: this.value, placeholder: this.secret.name + ' 的值' })
          .type(InputType.Password)
          .width('100%')
          .constraintSize({ minHeight: 44 })
          .backgroundColor(this.palette.hover)
          .fontColor(this.palette.ink)
          .placeholderColor(this.palette.sub)
          .borderRadius(10)
          .margin({ top: Space.sm })
          .onChange((value: string) => {
            this.value = value;
          })
      }
      Row({ space: Space.sm }) {
        quietButton('取消', !this.busy, this.palette, () => {
          this.cancel();
        })
        if (this.allowMode()) {
          primaryButton(this.busy ? '授权中…' : '允许', !this.busy, this.palette, () => {
            this.allow();
          })
        } else {
          primaryButton(this.busy ? '保存中…' : '保存', !this.busy && this.value.trim().length > 0, this.palette, () => {
            this.save();
          })
        }
      }
      .width('100%')
      .margin({ top: Space.md })
      failureLine(this.failed, this.palette)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(this.bare ? 0 : Space.lg)
    .backgroundColor(this.bare ? Color.Transparent : this.palette.card)
    .borderRadius(this.bare ? 0 : 16)
    .border(this.bare ? { width: 0 } : { width: 1, color: this.palette.line, radius: 16 })
  }
}

// ---------------------------------------------------------------- 连接器

/**
 * `connector-request-cancel` + 「去连接」。连接器设置页在 Batch 2（`SetConnectors`），
 * 所以「去连接」走 `@Event onOpenConnector`，Batch 2 之前不传该回调 → 只显示说明。
 * `mail` 连接器只能在电脑端配（RN `connectorCanConnectOnMobile`）。
 */
@ComponentV2
export struct ConnectorRequestCard {
  @Param store: TeamStore = TeamStore.instance;
  @Param palette: Palette = new Palette();
  @Param request: ConnectorRequest = new ConnectorRequest();
  @Param botName: string = '';
  @Param canConnect: boolean = false;
  @Param bare: boolean = false;
  @Event onOpenConnector: (connectorId: string) => void = (connectorId: string) => undefined;
  @Local busy: boolean = false;
  @Local failed: string = '';

  private connectorName(): string {
    return this.request.name.length > 0 ? this.request.name : this.request.connectorId;
  }

  private async dismiss(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.failed = '';
    try {
      await this.store.updates.connectorRequestCancel(this.request.id);
    } catch (failure) {
      this.failed = '这个请求已经失效了。';
    }
    this.busy = false;
  }

  build() {
    Column({ space: Space.xs }) {
      if (!this.bare) {
        Text((this.botName.length > 0 ? this.botName : 'Bot') + ' 需要 ' + this.connectorName())
          .fontSize(FontSize.body)
          .fontWeight(600)
          .fontColor(this.palette.ink)
          .width('100%')
      }
      if (this.request.purpose.length > 0) {
        Text(this.request.purpose)
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .width('100%')
      }
      if (!this.canConnect) {
        Text(this.request.connectorId === 'mail' ? '邮箱请在电脑端设置。' : '请在电脑端完成连接。')
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .margin({ top: Space.sm })
      }
      Row({ space: Space.sm }) {
        quietButton('忽略', !this.busy, this.palette, () => {
          this.dismiss();
        })
        if (this.canConnect) {
          primaryButton('去连接', !this.busy, this.palette, () => {
            this.onOpenConnector(this.request.connectorId);
          })
        }
      }
      .width('100%')
      .margin({ top: Space.md })
      failureLine(this.failed, this.palette)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(this.bare ? 0 : Space.lg)
    .backgroundColor(this.bare ? Color.Transparent : this.palette.card)
    .borderRadius(this.bare ? 0 : 16)
    .border(this.bare ? { width: 0 } : { width: 1, color: this.palette.line, radius: 16 })
  }
}

// ---------------------------------------------------------------- 邮件

/** `mail-send-answer`：`choice` = `send` / `cancel`。 */
@ComponentV2
export struct MailRequestCard {
  @Param store: TeamStore = TeamStore.instance;
  @Param palette: Palette = new Palette();
  @Param request: MailRequest = new MailRequest();
  @Param bare: boolean = false;
  @Local busy: boolean = false;
  @Local failed: string = '';

  private attachments(): MailAttachment[] {
    return this.request.attachmentDetails.length > 0 ? this.request.attachmentDetails : this.request.attachments;
  }

  private attachmentText(): string {
    const list = this.attachments();
    const parts: string[] = [];
    for (let i = 0; i < list.length; i += 1) {
      const file = list[i];
      const label = file.name.length > 0 ? file.name : file.path;
      if (label.length === 0) {
        continue;
      }
      let size = '';
      if (file.size > 0) {
        if (file.size >= 1024 * 1024) {
          size = ' (' + (file.size / (1024 * 1024)).toFixed(1) + ' MB)';
        } else {
          size = ' (' + String(Math.max(1, Math.round(file.size / 1024))) + ' KB)';
        }
      }
      parts.push(label + size);
    }
    return parts.join('、');
  }

  private async answer(choice: string): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.failed = '';
    try {
      await this.store.updates.mailSendAnswer(this.request.id, choice);
    } catch (failure) {
      this.failed = '这个请求已经失效了。';
    }
    this.busy = false;
  }

  build() {
    Column({ space: Space.xs }) {
      if (!this.bare) {
        Text(this.request.subject.length > 0 ? this.request.subject : '发送邮件')
          .fontSize(FontSize.body)
          .fontWeight(600)
          .fontColor(this.palette.ink)
          .width('100%')
      }
      if (this.request.to.length > 0) {
        Text('收件人：' + this.request.to)
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .width('100%')
      }
      if (this.request.cc.length > 0) {
        Text('抄送：' + this.request.cc)
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .width('100%')
      }
      if (this.request.bcc.length > 0) {
        Text('密送：' + this.request.bcc)
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .width('100%')
      }
      if (this.attachmentText().length > 0) {
        Text(this.attachmentText())
          .fontSize(FontSize.caption)
          .fontColor(this.palette.sub)
          .width('100%')
          .margin({ top: Space.xs })
      }
      if (this.request.body.length > 0) {
        Text(this.request.body)
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink)
          .maxLines(8)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .margin({ top: Space.xs })
      }
      Row({ space: Space.sm }) {
        quietButton('丢弃', !this.busy, this.palette, () => {
          this.answer('cancel');
        })
        primaryButton(this.busy ? '发送中…' : '发送', !this.busy, this.palette, () => {
          this.answer('send');
        })
      }
      .width('100%')
      .margin({ top: Space.md })
      failureLine(this.failed, this.palette)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(this.bare ? 0 : Space.lg)
    .backgroundColor(this.bare ? Color.Transparent : this.palette.card)
    .borderRadius(this.bare ? 0 : 16)
    .border(this.bare ? { width: 0 } : { width: 1, color: this.palette.line, radius: 16 })
  }
}

// ---------------------------------------------------------------- 旁支问答

/** `btw-delete`：删掉一条旁支问答（侧问留下的卡片）。 */
@ComponentV2
export struct BtwCardView {
  @Param store: TeamStore = TeamStore.instance;
  @Param palette: Palette = new Palette();
  @Param card: BtwCard = new BtwCard();
  @Param sessionId: string = '';
  @Param bare: boolean = false;
  @Local busy: boolean = false;

  private drop(): void {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.store.chat.btwDelete(this.sessionId, this.card.id)
      .catch((): void => undefined)
      .then(() => {
        this.busy = false;
      });
  }

  build() {
    Column({ space: Space.xs }) {
      if (!this.bare) {
        Row() {
          Column({ space: 2 }) {
            Text('旁支')
              .fontSize(FontSize.caption)
              .fontColor(this.palette.sub)
            if (this.card.question.length > 0) {
              Text(this.card.question)
                .fontSize(FontSize.body)
                .fontWeight(600)
                .fontColor(this.palette.ink)
                .width('100%')
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Text('×')
            .fontSize(20)
            .fontColor(this.palette.sub)
            .width(44)
            .height(44)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.drop();
            })
            .accessibilityText('删除这条旁支')
        }
        .width('100%')
      }
      if (this.card.failure.length > 0) {
        Text(this.card.failure)
          .fontSize(FontSize.caption)
          .fontColor(this.palette.danger)
          .width('100%')
      }
      if (this.card.answer.length > 0) {
        Text(this.card.answer)
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .width('100%')
      }
      if (this.bare) {
        Row() {
          Text('删除')
            .fontSize(FontSize.caption)
            .fontColor(this.palette.ink2)
            .padding({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.xs })
            .borderRadius(9999)
            .backgroundColor(this.palette.hover)
            .onClick(() => {
              this.drop();
            })
            .accessibilityText('删除这条旁支')
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .margin({ top: Space.sm })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(this.bare ? 0 : Space.lg)
    .backgroundColor(this.bare ? Color.Transparent : this.palette.card)
    .borderRadius(this.bare ? 0 : 16)
    .border(this.bare ? { width: 0 } : { width: 1, color: this.palette.line, radius: 16 })
  }
}

// ---------------------------------------------------------------- 浏览器交接

/** `browser-give-back`：`outcome` = `skip` / `done`。 */
@ComponentV2
export struct HandoffCard {
  @Param store: TeamStore = TeamStore.instance;
  @Param palette: Palette = new Palette();
  @Param botId: string = '';
  @Param callId: string = '';
  @Param note: string = '';
  @Param reason: string = '';
  @Param canView: boolean = false;
  @Param bare: boolean = false;
  @Event onViewBrowser: () => void = () => undefined;
  @Local busy: boolean = false;

  private text(): string {
    if (this.note.length > 0) {
      return this.note;
    }
    return this.reason;
  }

  private giveBack(outcome: string): void {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.store.updates.browserGiveBack(this.botId, outcome, this.callId)
      .catch((): void => undefined)
      .then(() => {
        this.busy = false;
      });
  }

  build() {
    Column({ space: Space.xs }) {
      if (!this.bare) {
        Text('浏览器交接')
          .fontSize(FontSize.body)
          .fontWeight(600)
          .fontColor(this.palette.ink)
          .width('100%')
      }
      if (this.text().length > 0) {
        Text(this.text())
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .width('100%')
      }
      Row({ space: Space.sm }) {
        if (this.canView) {
          quietButton('看画面', !this.busy, this.palette, () => {
            this.onViewBrowser();
          })
        }
        quietButton('跳过', !this.busy, this.palette, () => {
          this.giveBack('skip');
        })
        primaryButton('完成', !this.busy, this.palette, () => {
          this.giveBack('done');
        })
      }
      .width('100%')
      .margin({ top: Space.md })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(this.bare ? 0 : Space.lg)
    .backgroundColor(this.bare ? Color.Transparent : this.palette.card)
    .borderRadius(this.bare ? 0 : 16)
    .border(this.bare ? { width: 0 } : { width: 1, color: this.palette.line, radius: 16 })
  }
}

// ---------------------------------------------------------------- 学习提案

class LearningRow {
  kind: string = 'same';
  line: string = '';
}

const LEARNING_COLLAPSE_ROWS: number = 8;
const DIFF_CELLS: number = 250000;

function fileLines(text: string): string[] {
  if (text.length === 0) {
    return [];
  }
  let body = text;
  while (body.length > 0 && body.charAt(body.length - 1) === '\n') {
    body = body.substring(0, body.length - 1);
  }
  return body.length === 0 ? [] : body.split('\n');
}

/** 移植 `learning-card-model.js:agentEditRows`。 */
function agentEditRows(edit: LearningEdit): LearningRow[] {
  const rows: LearningRow[] = [];
  if (edit.op !== 'add') {
    const old = edit.old.split('\n');
    for (let i = 0; i < old.length; i += 1) {
      const row = new LearningRow();
      row.kind = 'removed';
      row.line = old[i];
      rows.push(row);
    }
  }
  if (edit.op !== 'remove') {
    const next = edit.text.split('\n');
    for (let i = 0; i < next.length; i += 1) {
      const row = new LearningRow();
      row.kind = 'added';
      row.line = next[i];
      rows.push(row);
    }
  }
  return rows;
}

/**
 * 移植 `learning-card-model.js:lineDiff`：先裁掉公共前后缀，中间用 LCS；
 * 单元数超过 `DIFF_CELLS` 时退化成「全删 + 全增」（与 RN 同一阈值）。
 */
function lineDiff(before: string, after: string): LearningRow[] {
  const a = fileLines(before);
  const b = fileLines(after);
  const rows: LearningRow[] = [];
  let start = 0;
  while (start < a.length && start < b.length && a[start] === b[start]) {
    start += 1;
  }
  let tail = 0;
  while (tail < a.length - start && tail < b.length - start &&
    a[a.length - 1 - tail] === b[b.length - 1 - tail]) {
    tail += 1;
  }
  for (let i = 0; i < start; i += 1) {
    const row = new LearningRow();
    row.kind = 'same';
    row.line = b[i];
    rows.push(row);
  }
  const midA = a.slice(start, a.length - tail);
  const midB = b.slice(start, b.length - tail);
  if (midA.length * midB.length > DIFF_CELLS) {
    for (let i = 0; i < midA.length; i += 1) {
      const row = new LearningRow();
      row.kind = 'removed';
      row.line = midA[i];
      rows.push(row);
    }
    for (let i = 0; i < midB.length; i += 1) {
      const row = new LearningRow();
      row.kind = 'added';
      row.line = midB[i];
      rows.push(row);
    }
  } else {
    const width = midB.length + 1;
    const keep: number[] = [];
    const cells = (midA.length + 1) * width;
    for (let i = 0; i < cells; i += 1) {
      keep.push(0);
    }
    for (let i = midA.length - 1; i >= 0; i -= 1) {
      for (let j = midB.length - 1; j >= 0; j -= 1) {
        const here = i * width + j;
        if (midA[i] === midB[j]) {
          keep[here] = keep[(i + 1) * width + j + 1] + 1;
        } else {
          const down = keep[(i + 1) * width + j];
          const right = keep[i * width + j + 1];
          keep[here] = down >= right ? down : right;
        }
      }
    }
    let i = 0;
    let j = 0;
    while (i < midA.length || j < midB.length) {
      const row = new LearningRow();
      if (i < midA.length && j < midB.length && midA[i] === midB[j]) {
        row.kind = 'same';
        row.line = midB[j];
        i += 1;
        j += 1;
      } else if (i < midA.length &&
        (j === midB.length || keep[(i + 1) * width + j] >= keep[i * width + j + 1])) {
        row.kind = 'removed';
        row.line = midA[i];
        i += 1;
      } else {
        row.kind = 'added';
        row.line = midB[j];
        j += 1;
      }
      rows.push(row);
    }
  }
  for (let i = b.length - tail; i < b.length; i += 1) {
    const row = new LearningRow();
    row.kind = 'same';
    row.line = b[i];
    rows.push(row);
  }
  return rows;
}

/** `learning-answer`：`approve` = true/false。 */
@ComponentV2
export struct LearningCard {
  @Param store: TeamStore = TeamStore.instance;
  @Param palette: Palette = new Palette();
  @Param proposal: LearningProposal = new LearningProposal();
  @Param bare: boolean = false;
  @Local busy: boolean = false;
  @Local failed: string = '';
  @Local showAll: boolean = false;
  @Local rows: LearningRow[] = [];

  aboutToAppear(): void {
    this.rebuild();
  }

  @Monitor('proposal')
  onProposalChanged(): void {
    this.rebuild();
  }

  private rebuild(): void {
    const agents = this.proposal.kind === 'agents';
    const rows: LearningRow[] = [];
    if (agents) {
      for (let i = 0; i < this.proposal.edits.length; i += 1) {
        const part = agentEditRows(this.proposal.edits[i]);
        for (let j = 0; j < part.length; j += 1) {
          rows.push(part[j]);
        }
      }
    } else {
      const before = this.proposal.action === 'update' ? this.proposal.previousContent : '';
      const diff = lineDiff(before, this.proposal.content);
      for (let i = 0; i < diff.length; i += 1) {
        rows.push(diff[i]);
      }
    }
    this.rows = rows;
  }

  private targetPath(): string {
    if (this.proposal.kind === 'agents') {
      return this.proposal.folder.length > 0 ? this.proposal.folder : 'AGENTS.md';
    }
    return 'skills/' + this.proposal.name + '/SKILL.md';
  }

  private visibleRows(): LearningRow[] {
    if (this.rows.length > LEARNING_COLLAPSE_ROWS && !this.showAll) {
      return this.rows.slice(0, LEARNING_COLLAPSE_ROWS);
    }
    return this.rows;
  }

  private reasons(): string[] {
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

  private async answer(approve: boolean): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.failed = '';
    try {
      await this.store.updates.learningAnswer(this.proposal.id, approve);
    } catch (failure) {
      this.failed = errorCodeOf(failure) === 'unlock/canceled' ? '' : errorMessageOf(failure);
    }
    this.busy = false;
  }

  build() {
    Column({ space: Space.xs }) {
      Text('等待你批准')
        .fontSize(FontSize.caption)
        .fontColor(this.palette.ink2)
        .width('100%')
      Text(this.targetPath())
        .fontSize(FontSize.caption)
        .fontColor(this.palette.ink)
        .width('100%')
        .margin({ top: Space.xs })
      if (this.proposal.description.length > 0) {
        Text(this.proposal.description)
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .width('100%')
      }
      Scroll() {
        Column() {
          ForEach(this.visibleRows(), (row: LearningRow, index: number) => {
            Text((row.kind === 'added' ? '+ ' : (row.kind === 'removed' ? '− ' : '  ')) + row.line)
              .fontSize(FontSize.caption)
              .fontFamily('monospace')
              .fontColor(row.kind === 'removed' ? this.palette.danger : this.palette.ink)
              .backgroundColor(row.kind === 'added' ? this.palette.hover : Color.Transparent)
              .width('100%')
          }, (row: LearningRow, index: number) => 'lr:' + index)
        }
        .alignItems(HorizontalAlign.Start)
      }
      .scrollable(ScrollDirection.Horizontal)
      .width('100%')
      .constraintSize({ maxHeight: 260 })
      .margin({ top: Space.sm })
      if (this.rows.length > LEARNING_COLLAPSE_ROWS) {
        Text(this.showAll ? '收起' : '展开全部 ' + String(this.rows.length) + ' 行')
          .fontSize(FontSize.caption)
          .fontColor(this.palette.accent)
          .margin({ top: Space.xs })
          .onClick(() => {
            this.showAll = !this.showAll;
          })
      }
      ForEach(this.reasons(), (why: string, index: number) => {
        Text(why)
          .fontSize(FontSize.caption)
          .fontColor(this.palette.ink2)
          .width('100%')
          .margin({ top: Space.sm })
      }, (why: string, index: number) => 'why:' + index)
      Row({ space: Space.sm }) {
        quietButton('拒绝', !this.busy, this.palette, () => {
          this.answer(false);
        })
        primaryButton(this.busy ? '处理中…' : '批准', !this.busy, this.palette, () => {
          this.answer(true);
        })
      }
      .width('100%')
      .margin({ top: Space.md })
      failureLine(this.failed, this.palette)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(this.bare ? 0 : Space.lg)
    .backgroundColor(this.bare ? Color.Transparent : this.palette.card)
    .borderRadius(this.bare ? 0 : 16)
    .border(this.bare ? { width: 0 } : { width: 1, color: this.palette.line, radius: 16 })
  }
}
