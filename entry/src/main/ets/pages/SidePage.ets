// 侧聊页（`mobile/src/screens/side.tsx` 的重写）。
//
// 侧聊 = 在不打断主回合的前提下问「到目前为止的进展」，电脑端只读上下文、不执行工具。
// 端点：`side-new` / `side-ask` / `side-cancel` / `side-close`（`data/api/ChatApi.ets`）。
//
// 结构：没有打开某个侧聊时列历史侧聊（最后一句 + 条数）；打开后显示问答对。
// 有 `answering` 条目时每 1.5s 催一次 state（RN 同频），离开页面即停。

import { AppState } from '../common/AppState';
import { TeamStore } from '../data/TeamStore';
import { AvatarInfo, Bot, BtwEntry, SideChat } from '../data/Models';
import { Palette, FontSize, Space } from '../common/Theme';
import { MarkdownView } from '../view/Markdown';
import { AvatarView, storedColor, storedShape } from '../view/Avatar';
import { lookColor, lookShape } from '../common/Characters';

/** 路由参数（ADR-5 的 `SideRouteParam`）。放在本页，避免为一个参数改 data 层。 */
export class SideRouteParam {
  botId: string = '';
  sessionId: string = '';
}

const POLL_MS: number = 1500;

@ComponentV2
export struct SidePage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local stack: NavPathStack = new NavPathStack();
  @Local param: SideRouteParam = new SideRouteParam();
  @Local openId: string = '';
  @Local draft: string = '';
  @Local busy: boolean = false;
  @Local errorText: string = '';
  @Local chats: SideChat[] = [];
  @Local entries: BtwEntry[] = [];
  private timer: number = -1;
  private initialized: boolean = false;

  aboutToDisappear(): void {
    this.stopTimer();
  }

  @Monitor('store.team')
  onTeamChanged(): void {
    this.refresh();
    this.syncTimer();
  }

  private colors(): Palette {
    return this.app.colors();
  }

  private botNameText(): string {
    const bot = this.bot();
    if (bot === undefined || bot.name.length === 0) {
      return '侧聊';
    }
    return bot.name;
  }

  private bot(): Bot | undefined {
    const team = this.store.team;
    if (team === undefined) {
      return undefined;
    }
    for (let i = 0; i < team.bots.length; i += 1) {
      if (team.bots[i].id === this.param.botId) {
        return team.bots[i];
      }
    }
    return undefined;
  }

  /** 头像要用的三个字段；Bot 取不到时退回首字母色块。 */
  private botIdText(): string {
    const bot = this.bot();
    return bot === undefined ? this.param.botId : bot.id;
  }

  private botAvatar(): AvatarInfo | undefined {
    const bot = this.bot();
    return bot === undefined ? undefined : bot.avatar;
  }

  private botTint(): string | undefined {
    const bot = this.bot();
    return bot === undefined ? undefined : bot.color;
  }

  private refresh(): void {
    const team = this.store.team;
    const chats: SideChat[] = [];
    if (team !== undefined && team.sideChats !== undefined) {
      const list = team.sideChats.get(this.param.botId);
      if (list !== undefined) {
        for (let i = 0; i < list.length; i += 1) {
          chats.push(list[i]);
        }
      }
    }
    this.chats = chats;
    let open: SideChat | undefined = undefined;
    for (let i = 0; i < chats.length; i += 1) {
      if (chats[i].chatId === this.openId) {
        open = chats[i];
      }
    }
    this.entries = open === undefined ? [] : open.entries;
  }

  private running(): boolean {
    for (let i = 0; i < this.entries.length; i += 1) {
      if (this.entries[i].status === 'answering') {
        return true;
      }
    }
    return false;
  }

  private syncTimer(): void {
    if (this.running() && this.timer < 0) {
      this.timer = setInterval(() => {
        this.store.refresh();
      }, POLL_MS);
      return;
    }
    if (!this.running()) {
      this.stopTimer();
    }
  }

  private stopTimer(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  private async send(): Promise<void> {
    const text = this.draft.trim();
    if (text.length === 0 || this.busy) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      let chatId = this.openId;
      if (chatId.length === 0) {
        chatId = await this.store.chat.sideNew(this.param.sessionId);
        if (chatId.length === 0) {
          throw new Error('电脑端没有给出侧聊 id');
        }
        this.openId = chatId;
      }
      await this.store.chat.sideAsk(chatId, this.param.sessionId, text);
      this.draft = '';
      this.store.refresh();
    } catch (failure) {
      this.errorText = failure instanceof Error ? failure.message : '发送失败';
    }
    this.busy = false;
  }

  private cancelEntry(entry: BtwEntry): void {
    if (this.openId.length === 0) {
      return;
    }
    this.store.chat.sideCancel(this.openId, entry.id)
      .catch((): void => undefined)
      .then(() => {
        this.store.refresh();
      });
  }

  private closeChat(): void {
    if (this.openId.length === 0) {
      return;
    }
    const chatId = this.openId;
    this.store.chat.sideClose(chatId)
      .catch((): void => undefined)
      .then(() => {
        this.openId = '';
        this.entries = [];
        this.store.refresh();
      });
  }

  private lastQuestion(chat: SideChat): string {
    if (chat.entries.length === 0) {
      return '新侧聊';
    }
    const last = chat.entries[chat.entries.length - 1];
    return last.question.length > 0 ? last.question : '新侧聊';
  }

  @Builder
  chatList() {
    Column({ space: Space.sm }) {
      ForEach(this.chats, (chat: SideChat) => {
        Column({ space: Space.xs }) {
          Text(this.lastQuestion(chat))
            .fontSize(FontSize.body)
            .fontColor(this.colors().ink)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(String(chat.entries.length) + ' 个问题')
            .fontSize(FontSize.caption)
            .fontColor(this.colors().sub)
            .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(Space.lg)
        .borderRadius(16)
        .backgroundColor(this.colors().card)
        .border({ width: 1, color: this.colors().line, radius: 16 })
        .onClick(() => {
          this.openId = chat.chatId;
          this.refresh();
          this.syncTimer();
        })
      }, (chat: SideChat) => 'side:' + chat.chatId)
      if (this.chats.length === 0) {
        Text('问一句「现在做到哪了」，答案只来自已有进展，不会执行任何操作。')
          .fontSize(FontSize.caption)
          .fontColor(this.colors().sub)
          .textAlign(TextAlign.Center)
          .width('100%')
          .margin({ top: Space.xl })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(Space.lg)
  }

  @Builder
  entryList() {
    Column({ space: Space.md }) {
      ForEach(this.entries, (entry: BtwEntry) => {
        Column({ space: Space.xs }) {
          Row() {
            Text(entry.question)
              .fontSize(FontSize.body)
              .fontColor(this.colors().ink)
              .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
              .borderRadius(14)
              .backgroundColor(this.colors().hover)
              .constraintSize({ maxWidth: '85%' })
          }
          .width('100%')
          .justifyContent(FlexAlign.End)
          if (entry.status === 'answering') {
            Row({ space: Space.md }) {
              Text('正在回答…')
                .fontSize(FontSize.caption)
                .fontColor(this.colors().sub)
              Text('取消这个问题')
                .fontSize(FontSize.caption)
                .fontColor(this.colors().ink2)
                .padding({ top: Space.xs, bottom: Space.xs })
                .onClick(() => {
                  this.cancelEntry(entry);
                })
            }
          } else {
            Column({ space: Space.xs }) {
              if (entry.status === 'cancelled') {
                Text('已取消')
                  .fontSize(FontSize.caption)
                  .fontColor(this.colors().sub)
              }
              if (entry.status === 'failed') {
                Text(entry.failure.length > 0 ? entry.failure : '这次侧问失败了。')
                  .fontSize(FontSize.caption)
                  .fontColor(this.colors().danger)
              }
              if (entry.answer.length > 0) {
                MarkdownView({ text: entry.answer, palette: this.colors(), mdMax: 300 })
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }, (entry: BtwEntry) => 'entry:' + entry.id)
      Text('答案只来自已有进展，没有执行任何操作')
        .fontSize(FontSize.caption)
        .fontColor(this.colors().sub)
        .width('100%')
        .margin({ top: Space.xs })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(Space.lg)
  }

  build() {
    NavDestination() {
      Column() {
        // 头部照 RN `side.tsx:53-64` 的 `styles.head`：返回箭头（ink2，40×40）+ 头像 + 名称/副标题 + 右侧关闭位。
        // 不要再叠 `.title('侧聊')` —— NavDestination 原生标题栏不跟应用主题，深色下标题文字与背景同为
        // `#101115` 级别，等于一条看不见的暗字（D-039）。
        Row({ space: Space.md }) {
          Text('‹')
            .fontSize(28)
            .fontColor(this.colors().ink2)
            .width(40)
            .height(40)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.stack.pop();
            })
            .accessibilityText('返回')

          AvatarView({
            palette: this.colors(),
            name: this.botNameText(),
            avatarSize: 28,
            shape: lookShape(this.botIdText(), storedShape(this.botAvatar())),
            color: lookColor(this.botIdText(), storedColor(this.botTint())),
            dark: this.app.isDark()
          })

          Column() {
            Text(this.botNameText())
              .fontSize(FontSize.body)
              .fontWeight(600)
              .fontColor(this.colors().ink)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('侧聊')
              .fontSize(FontSize.caption)
              .fontColor(this.colors().sub)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          if (this.openId.length > 0) {
            Text('关闭')
              .fontSize(FontSize.caption)
              .fontColor(this.colors().ink2)
              .constraintSize({ minWidth: 44, minHeight: 44 })
              .textAlign(TextAlign.Center)
              .onClick(() => {
                this.closeChat();
              })
              .accessibilityText('关闭这个侧聊')
          }
        }
        .width('100%')
        .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
        .backgroundColor(this.colors().navbarBg)
        .border({ width: { bottom: 1 }, color: { bottom: this.colors().hair } })

        Scroll() {
          if (this.openId.length === 0) {
            this.chatList()
          } else {
            this.entryList()
          }
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(FontSize.caption)
            .fontColor(this.colors().danger)
            .width('100%')
            .padding({ left: Space.lg, right: Space.lg })
        }

        Row({ space: Space.sm }) {
          TextArea({ text: this.draft, placeholder: '问问现在的进展…' })
            .layoutWeight(1)
            .maxLines(4)
            .constraintSize({ minHeight: 48 })
            .backgroundColor(this.colors().card)
            .fontColor(this.colors().ink)
            .placeholderColor(this.colors().sub)
            .borderRadius(20)
            .border({ width: 1, color: this.colors().hair, radius: 20 })
            .padding({ left: Space.lg, right: Space.lg, top: Space.md, bottom: Space.md })
            .onChange((value: string) => {
              this.draft = value;
            })
          Text(this.busy ? '…' : '↑')
            .fontSize(20)
            .fontWeight(600)
            .fontColor(this.draft.trim().length > 0 && !this.busy ? this.colors().card : this.colors().ink2)
            .width(48)
            .height(48)
            .textAlign(TextAlign.Center)
            .borderRadius(24)
            .backgroundColor(this.draft.trim().length > 0 && !this.busy ? this.colors().accent : this.colors().line)
            .onClick(() => {
              this.send();
            })
            .accessibilityText('发送侧问')
        }
        .width('100%')
        .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
        .border({ width: { top: 1 }, color: { top: this.colors().hair } })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.colors().bg)
    }
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.stack = context.pathStack;
      const raw: Object | undefined = context.pathInfo.param as Object | undefined;
      if (raw !== undefined && raw !== null) {
        this.param = raw as SideRouteParam;
      }
      if (!this.initialized) {
        this.initialized = true;
        this.refresh();
        this.syncTimer();
      }
    })
  }
}

@Builder
export function SideBuilder(name: string, param: Object) {
  SidePage()
}
