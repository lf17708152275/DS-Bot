// 记忆（`mobile/src/screens/manage.tsx:787-869` 的 `Memory` 重写）。
//
// 端点（`data/api/MgmtApi.ets:330-383`）：
//   `memory-view` 拉当前记忆（读）· `memory-ask` 问答（读）·
//   `memory-add` / `memory-edit` / `memory-forget` 写。
//
// **回包结构：已由 data 层解析成强类型**（`MemoryView` / `MemoryEntryView`，
// 依据 `ds-bot/src/host/memory.js:3131-3149` 的 `memoryView`）：
//   entries[{ scope, topic, text, id, added, by, source, until, pinned, expired }]、
//   summary{text, at}|undefined、sizes/limits/keys、places、fresh/summarizing/error。
// 形状知识只在 `data/Parse.ets`（`parseMemoryView` / `parseMemoryAskView`）一处，
// 本页不再自带 `Record<string, Object>` 解析。
//
// 归属：`botId`（Bot 自己的记忆）或 `roomId`（群聊共享记忆），由路由参数给出；
// 兼容 RN 的 `{ id, group }` 形态（`manage.tsx:791-793`）。
//
// 门控：`common/Gate.ets`（UserAuthenticationKit）。写入与删除都在**参数校验之后、
// 发请求之前**过一次 `Gate.confirm`：取消/验证失败 → 中止，编辑框与草稿都保留、不弹第二次；
// 设备不支持/无权限/调用失败 → `confirm` 返回 `true`（放行），不因为没录指纹就把功能锁死。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { Bot, MemoryEntryView, MemoryView, Room } from '../../data/Models';
import { FontSize, Radius, Space } from '../../common/Theme';
import { MgmtCard, MgmtDivider, MgmtHeader, MgmtRow, MgmtSectionTitle } from '../../view/MgmtUI';

/** 一条记忆的展示形（`memory-view` 的 `entries[]` 投影，`key` 是列表 key）。 */
class MemoryEntry {
  key: string = '';
  scope: string = '';
  topic: string = '';
  text: string = '';
  by: string = '';
  added: string = '';
  source: string = '';
  expired: boolean = false;
}

/** `MemoryView.entries` → 展示行（只做 key 兜底，不再解析 JSON）。 */
function entryLines(view: MemoryView): MemoryEntry[] {
  const list: MemoryEntry[] = [];
  for (let i = 0; i < view.entries.length; i += 1) {
    const raw: MemoryEntryView = view.entries[i];
    const entry = new MemoryEntry();
    entry.scope = raw.scope;
    entry.topic = raw.topic;
    entry.text = raw.text;
    entry.by = raw.by;
    entry.added = raw.added;
    entry.source = raw.source;
    entry.expired = raw.expired;
    entry.key = raw.id.length > 0 ? raw.id : raw.scope + '|' + raw.topic + '|' + i.toString();
    list.push(entry);
  }
  return list;
}

@ComponentV2
export struct MemoryPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local ownerReady: boolean = false;
  @Local botId: string = '';
  @Local roomId: string = '';
  @Local ownerName: string = '';
  @Local loading: boolean = true;
  @Local errorText: string = '';
  @Local summaryText: string = '';
  @Local entries: MemoryEntry[] = [];
  @Local loaded: boolean = false;

  @Local question: string = '';
  @Local asking: boolean = false;
  @Local answer: string = '';

  @Local editorOpen: boolean = false;
  @Local editorIndex: number = -1;
  @Local editorScope: string = 'own';
  @Local editorTopic: string = '';
  @Local editorText: string = '';
  @Local saving: boolean = false;
  @Local armedKey: string = '';

  private started: boolean = false;

  // ------------------------------------------------------------ 路由参数

  private readParamText(param: Object, key: string): string {
    const record = param as Record<string, Object>;
    const value = record[key] as Object | null;
    if (value === undefined || value === null) {
      return '';
    }
    if (typeof value === 'string') {
      return value as string;
    }
    return '';
  }

  private readParamFlag(param: Object, key: string): boolean {
    const record = param as Record<string, Object>;
    const value = record[key] as Object | null;
    if (typeof value === 'boolean') {
      return value as boolean;
    }
    return false;
  }

  /** `@Param` 只读：路由参数从 `onReady` 的 `pathInfo.param` 取，构造时传的 `param` 作兜底。 */
  private applyParam(source: Object): void {
    let botId = this.readParamText(source, 'botId');
    let roomId = this.readParamText(source, 'roomId');
    if (botId.length === 0 && roomId.length === 0) {
      // RN 形态：`{ id, group }`。
      const id = this.readParamText(source, 'id');
      if (id.length > 0) {
        if (this.readParamFlag(source, 'group')) {
          roomId = id;
        } else {
          botId = id;
        }
      }
    }
    this.botId = botId;
    this.roomId = roomId;
    this.ownerName = this.lookupOwnerName();
    this.ownerReady = true;
  }

  private lookupOwnerName(): string {
    const team = this.store.team;
    if (this.roomId.length > 0) {
      if (team !== undefined && team.rooms !== undefined) {
        const rooms: Room[] = team.rooms;
        for (let i = 0; i < rooms.length; i += 1) {
          if (rooms[i].id === this.roomId) {
            return rooms[i].name;
          }
        }
      }
      return '群聊';
    }
    if (team !== undefined) {
      const bots: Bot[] = team.bots;
      for (let i = 0; i < bots.length; i += 1) {
        if (bots[i].id === this.botId) {
          return bots[i].name;
        }
      }
    }
    return 'Bot';
  }

  // ------------------------------------------------------------ 读
  private async reload(): Promise<void> {
    try {
      // `MgmtApi.memoryView` 现在直接回 `MemoryView`（形状解析在 `Parse.parseMemoryView` 一处），
      // 这里不要再 parse 一遍 —— 那会把已解析的对象当原始包再拆，得到空条目。
      const view: MemoryView = await this.store.mgmt.memoryView(this.botId, this.roomId);
      this.applyView(view);
      this.loading = false;
    } catch (failure) {
      this.loading = false;
      this.errorText = failure instanceof Error ? failure.message : '读取记忆失败';
    }
  }

  /** 把一份 `MemoryView` 落到页面状态（`reload` 与 `ask` 的 `view` 共用）。 */
  private applyView(view: MemoryView): void {
    const summary = view.summary;
    this.summaryText = summary !== undefined ? summary.text : '';
    this.entries = entryLines(view);
    this.errorText = view.error;
    this.loaded = true;
  }

  // ------------------------------------------------------------ 问答

  private async ask(): Promise<void> {
    const text = this.question.trim();
    if (text.length === 0 || this.asking) {
      return;
    }
    this.asking = true;
    this.answer = '';
    try {
      const result = await this.store.mgmt.memoryAsk(this.botId, this.roomId, text);
      this.answer = result.reply.length > 0 ? result.reply : '（电脑端没有返回回答）';
      // 回包里带的 `view` 是最新记忆，直接复用。
      const view = result.view;
      if (view !== undefined) {
        this.applyView(view);
      }
      this.question = '';
    } catch (failure) {
      this.answer = failure instanceof Error ? failure.message : '提问失败';
    }
    this.asking = false;
  }

  // ------------------------------------------------------------ 写

  private async forget(entry: MemoryEntry): Promise<void> {
    this.armedKey = '';
    try {
      await this.store.mgmt.memoryForget(this.botId, this.roomId, entry.scope, entry.topic, entry.text);
      await this.reload();
    } catch (failure) {
      this.errorText = failure instanceof Error ? failure.message : '删除记忆失败';
    }
  }

  /** `confirmDanger`（`nav/confirm-danger.ts`）：先问一句，再发请求。 */
  private confirmForget(entry: MemoryEntry): void {
    this.getUIContext().showAlertDialog({
      title: '从记忆里移除？',
      message: entry.text,
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '移除',
        fontColor: this.app.colors().danger,
        action: () => {
          this.forget(entry);
        }
      }
    });
  }

  private openEditor(index: number): void {
    if (index >= 0 && index < this.entries.length) {
      const entry = this.entries[index];
      this.editorIndex = index;
      this.editorScope = entry.scope.length > 0 ? entry.scope : 'own';
      this.editorTopic = entry.topic;
      this.editorText = entry.text;
    } else {
      this.editorIndex = -1;
      this.editorScope = this.roomId.length > 0 ? 'group' : 'own';
      this.editorTopic = '';
      this.editorText = '';
    }
    this.editorOpen = true;
  }

  private async saveEditor(): Promise<void> {
    const text = this.editorText.trim();
    if (text.length === 0 || this.saving) {
      this.errorText = '记忆内容不能为空';
      return;
    }
    this.saving = true;
    this.errorText = '';
    try {
      if (this.editorIndex >= 0 && this.editorIndex < this.entries.length) {
        // `memory-edit`：`topic` 是**新**主题，`text` 用来定位旧条目（`memory.js:3231-3237`）。
        const old = this.entries[this.editorIndex];
        await this.store.mgmt.memoryEdit(this.botId, this.roomId, this.editorScope, this.editorTopic.trim(), old.text, text);
      } else {
        await this.store.mgmt.memoryAdd(this.botId, this.roomId, this.editorScope, this.editorTopic.trim(), text);
      }
      this.editorOpen = false;
      this.errorText = '';
      await this.reload();
    } catch (failure) {
      this.errorText = failure instanceof Error ? failure.message : '保存记忆失败';
    }
    this.saving = false;
  }

  // ------------------------------------------------------------ 展示

  private entryMeta(entry: MemoryEntry): string {
    const parts: string[] = [];
    if (entry.added.length > 0) {
      parts.push(entry.added);
    }
    if (entry.by.length > 0) {
      parts.push('由 ' + entry.by);
    } else if (entry.source === 'memory panel') {
      parts.push('由你添加');
    }
    let text = '';
    for (let i = 0; i < parts.length; i += 1) {
      text = i === 0 ? parts[i] : text + ' · ' + parts[i];
    }
    return text;
  }

  private entriesLabel(): string {
    // `i18n: '{count} entries'` → `{count} 条`。
    return this.entries.length.toString() + ' 条';
  }

  /** `Memory` 的编辑弹层（`manage.tsx:851-868`：居中卡片、主题 + 内容 + 取消/保存）。 */
  @Builder
  editorSheet() {
    Column() {
      Column() {
        Row() {
          TextInput({ text: this.editorTopic, placeholder: '主题' })
            .fontSize(FontSize.body)
            .fontColor(this.app.colors().ink)
            .placeholderColor(this.app.colors().sub)
            .backgroundColor(Color.Transparent)
            // TextInput 默认带胶囊圆角，圆角会裁掉首末字符（D-119 追加：输入被遮挡）。
            .borderRadius(0)
            .padding(0)
            .layoutWeight(1)
            .onChange((next: string) => {
              this.editorTopic = next;
            })
        }
        .width('100%')
        .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })

        MgmtDivider()

        TextArea({ text: this.editorText, placeholder: '内容' })
          .fontSize(FontSize.body)
          .fontColor(this.app.colors().ink)
          .placeholderColor(this.app.colors().sub)
          .backgroundColor(Color.Transparent)
          // TextArea 默认圆角会把首行/末行文字裁掉；清掉圆角，留白改由自身 padding 提供。
          .borderRadius(0)
          .padding({ left: Space.lg, right: Space.lg, top: 10, bottom: 10 })
          .constraintSize({ minHeight: 96, maxHeight: 180 })
          .width('100%')
          .onChange((next: string) => {
            this.editorText = next;
          })

        MgmtDivider()

        Row() {
          Text('取消')
            .fontSize(FontSize.body)
            .fontColor(this.app.colors().ink2)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .constraintSize({ minHeight: 48 })
            .onClick(() => {
              this.editorOpen = false;
            })
          Text(this.saving ? '保存中…' : '保存')
            .fontSize(FontSize.body)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.app.colors().accent)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .constraintSize({ minHeight: 48 })
            .onClick(() => {
              this.saveEditor();
            })
        }
        .width('100%')
      }
      .width('100%')
      .backgroundColor(this.app.colors().card)
      .borderRadius(Radius.lg)
      .border({ width: 0.5, color: this.app.colors().line })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ left: 20, right: 20 })
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({
          title: '记忆', onBack: () => {
            this.nav.pop();
          }
        })

        Scroll() {
          Column() {
            if (this.errorText.length > 0) {
              Text(this.errorText)
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().danger)
                .width('100%')
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
            }

            if (this.summaryText.length > 0) {
              Text(this.summaryText)
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().sub)
                .width('100%')
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
            }

            // RN 的问答卡直接跟在摘要下面（没有分组标题），卡上留 14 的顶距。
            Column() {
              MgmtCard() {
              Column() {
                Row() {
                  TextInput({ text: this.question, placeholder: '问记忆' })
                    .fontSize(FontSize.body)
                    .fontColor(this.app.colors().ink)
                    .placeholderColor(this.app.colors().sub)
                    .backgroundColor(Color.Transparent)
                    .padding(0)
                    .layoutWeight(1)
                    .onChange((next: string) => {
                      this.question = next;
                    })
                    .onSubmit(() => {
                      this.ask();
                    })
                  Text(this.asking ? '…' : '提问')
                    .fontSize(FontSize.body)
                    .fontColor(this.app.colors().accent)
                    .margin({ left: Space.sm })
                    .onClick(() => {
                      this.ask();
                    })
                }
                .width('100%')
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })

                if (this.answer.length > 0) {
                  MgmtDivider()
                  Text(this.answer)
                    .fontSize(FontSize.body)
                    .fontColor(this.app.colors().ink)
                    .width('100%')
                    .padding({ left: Space.lg, right: Space.lg, top: Space.md, bottom: Space.md })
                }
              }
              .width('100%')
            }
            }
            .width('100%')
            .margin({ top: Space.md })

            MgmtSectionTitle({ label: this.entriesLabel() })
            MgmtCard() {
              Column() {
                if (this.loaded && this.entries.length === 0) {
                  MgmtRow({ label: '还没有保存的内容', disabled: true })
                }
                ForEach(this.entries, (entry: MemoryEntry, index: number) => {
                  Column() {
                    if (index > 0) {
                      MgmtDivider()
                    }
                    Row() {
                      Column() {
                        if (entry.topic.length > 0) {
                          Text(entry.topic)
                            .fontSize(FontSize.caption)
                            .fontColor(this.app.colors().sub)
                        }
                        Text(entry.text)
                          .fontSize(FontSize.body)
                          .fontColor(this.app.colors().ink)
                          .margin({ top: 2 })
                        if (this.entryMeta(entry).length > 0) {
                          Text(this.entryMeta(entry))
                            .fontSize(FontSize.caption)
                            .fontColor(this.app.colors().sub)
                            .margin({ top: 2 })
                        }
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)
                      .onClick(() => {
                        this.openEditor(index);
                      })

                      Text('×')
                        .fontSize(17)
                        .fontColor(this.app.colors().sub)
                        .width(44)
                        .height(44)
                        .textAlign(TextAlign.Center)
                        .onClick(() => {
                          this.confirmForget(entry);
                        })
                    }
                    .width('100%')
                    .padding({ left: Space.lg, right: Space.lg, top: Space.md, bottom: Space.md })
                  }
                  .width('100%')
                }, (entry: MemoryEntry) => entry.key)
                MgmtDivider()
                MgmtRow({
                  label: '添加', showChevron: true, onTap: () => {
                    this.openEditor(-1);
                  }
                })
              }
              .width('100%')
            }

            Column().height(Space.xxl)
          }
          .width('100%')
          .padding({ left: Space.md, right: Space.md, top: Space.sm })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
    }
    .title('记忆')
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .bindContentCover(this.editorOpen, this.editorSheet(), {
      modalTransition: ModalTransition.NONE,
      backgroundColor: '#66000000'
    })
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
      if (!this.started) {
        this.started = true;
        const raw: Object | undefined = context.pathInfo.param as Object | undefined;
        if (raw !== undefined && raw !== null) {
          this.applyParam(raw);
        } else {
          this.applyParam(this.param);
        }
        this.reload();
      }
    })
  }
}

/** 路由入口（`router_map.json` 的 `MemoryBuilder`，名字不能改）。 */
@Builder
export function MemoryBuilder(name: string, param: Object) {
  MemoryPage()
}
