// 模型供应商。
// 语义来源：`mobile/src/screens/settings-pages.tsx:89-274`（Providers）。
//
// 端点（`data/api/MgmtApi.ets`）：
// - `providers`（读，回包已强类型 `ProvidersView`，解析在 `data/Parse.ets`）
// - `provider-key`（写，`value: null` = 清除密钥）
// - `provider-add`（写，已知供应商只给 provider+key；自定义给 custom/baseURL/api/models）
// - `provider-models`（写，按 baseURL+api+key 拉模型列表，回包用 `parseProviderModelList` 解）
// - `provider-remove`（写，危险操作二次确认）
//
// 布局按 ArkUI 习惯重写：RN 的展开行（点击行展开）拆成「共享 MgmtRow 摘要 + 卡片内详情面板」。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { ProviderAddParams } from '../../data/api/MgmtApi';
import { ProviderItemView, ProviderModelView, ProviderOptionView, ProvidersView } from '../../data/Models';
import { parseProviderModelList } from '../../data/Parse';
import { FontSize, Space } from '../../common/Theme';
import {
  MgmtCard,
  MgmtDivider,
  MgmtField,
  MgmtHeader,
  MgmtRow,
  MgmtSectionTitle,
  MgmtSegmented,
  SegOption
} from '../../view/MgmtUI';

function messageOf(failure: Object): string {
  const record = failure as Record<string, Object>;
  const code = record['code'];
  if (typeof code === 'string' && (code as string) === 'unlock/canceled') {
    return '';
  }
  const message = record['message'];
  if (typeof message === 'string' && (message as string).length > 0) {
    return message as string;
  }
  if (failure instanceof Error) {
    return failure.message;
  }
  return '操作失败';
}

// ---------------------------------------------------------------- 小组件

/** 密钥输入：用 TextInput 的密码类型（`MgmtField` 是 TextArea，不适合放密钥）。 */
@ComponentV2
struct SecretField {
  @Param app: AppState = AppState.instance;
  @Param label: string = '';
  @Param value: string = '';
  @Param placeholder: string = '';
  @Param onChange: (next: string) => void = () => undefined;

  build() {
    Column() {
      Text(this.label)
        .fontSize(13)
        .fontColor(this.app.colors().ink2)
      TextInput({ text: this.value, placeholder: this.placeholder })
        .type(InputType.Password)
        .fontSize(FontSize.body)
        .fontColor(this.app.colors().ink)
        .placeholderColor(this.app.colors().sub)
        .height(40)
        .padding({ left: 12, right: 12 })
        .borderRadius(10)
        .border({ width: 1, color: this.app.colors().line })
        .backgroundColor(Color.Transparent)
        .onChange((next: string) => {
          this.onChange(next);
        })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.xs })
  }
}

/**
 * 已知供应商 / 模型胶囊。必须是组件而不是 `@Builder`：Builder 的基本类型参数按值传递，
 * `selected` 不会跟随 `draftProvider` / `picked` 刷新，点了色块也不变色（D-033 同类问题）。
 */
@ComponentV2
struct ProviderChip {
  @Param app: AppState = AppState.instance;
  @Param label: string = '';
  @Param selected: boolean = false;
  @Param onTap: () => void = () => undefined;

  build() {
    Text(this.label)
      .fontSize(FontSize.caption)
      .fontColor(this.selected ? this.app.colors().card : this.app.colors().ink2)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .padding({ left: Space.md, right: Space.md, top: 7, bottom: 7 })
      .borderRadius(9999)
      .backgroundColor(this.selected ? this.app.colors().accent : this.app.colors().hover)
      .margin({ right: Space.sm, bottom: Space.sm })
      .onClick(() => this.onTap())
  }
}

/** 文字按钮。同样要组件化，`usable` 才能跟随输入状态刷新。 */
@ComponentV2
struct TextAction {
  @Param app: AppState = AppState.instance;
  @Param label: string = '';
  @Param color: string = '';
  @Param usable: boolean = true;
  @Param action: () => void = () => undefined;

  build() {
    Text(this.label)
      .fontSize(FontSize.body)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.usable ? this.color : this.app.colors().sub)
      .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
      .onClick(() => {
        if (this.usable) {
          this.action();
        }
      })
  }
}

// ---------------------------------------------------------------- 页面

@ComponentV2
export struct ProvidersPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local view: ProvidersView | undefined = undefined;
  @Local loading: boolean = true;
  @Local loadError: string = '';
  @Local error: string = '';
  @Local openId: string = '';
  @Local keyDraft: string = '';
  @Local savedId: string = '';
  @Local confirmId: string = '';

  @Local adding: boolean = false;
  @Local mode: string = 'known';
  @Local draftProvider: string = '';
  @Local draftName: string = '';
  @Local draftBaseURL: string = '';
  @Local draftApi: string = '';
  @Local draftKey: string = '';
  @Local draftTyped: string = '';
  @Local found: ProviderModelView[] = [];
  @Local foundShown: boolean = false;
  @Local picked: string[] = [];

  aboutToAppear(): void {
    this.load();
  }

  private async load(): Promise<void> {
    this.loading = true;
    try {
      const view: ProvidersView = await this.store.mgmt.providers();
      this.view = view;
      this.loadError = '';
    } catch (failure) {
      this.loadError = messageOf(failure);
    }
    this.loading = false;
  }

  private providers(): ProviderItemView[] {
    const view = this.view;
    if (view === undefined) {
      return [];
    }
    return view.providers;
  }

  private addable(): ProviderOptionView[] {
    const view = this.view;
    if (view === undefined) {
      return [];
    }
    return view.addable;
  }

  private protocols(): string[] {
    const view = this.view;
    if (view === undefined) {
      return [];
    }
    return view.protocols;
  }

  private protocolOptions(): SegOption[] {
    const list = this.protocols();
    const options: SegOption[] = [];
    for (let i = 0; i < list.length; i += 1) {
      options.push(new SegOption(list[i], list[i]));
    }
    return options;
  }

  private effectiveApi(): string {
    if (this.draftApi.length > 0) {
      return this.draftApi;
    }
    const list = this.protocols();
    if (list.length > 0) {
      return list[0];
    }
    return '';
  }

  private keyLabel(item: ProviderItemView): string {
    if (!item.keyConfigured) {
      return '需要 API 密钥';
    }
    if (item.keyWritable) {
      return '密钥已配置';
    }
    return '密钥来自 DS Bot 之外';
  }

  private modelCountText(item: ProviderItemView): string {
    if (item.models.length === 0) {
      return '无模型';
    }
    return item.models.length + ' 个模型';
  }

  private modelSummary(item: ProviderItemView): string {
    const parts: string[] = [];
    const limit = item.models.length > 4 ? 4 : item.models.length;
    for (let i = 0; i < limit; i += 1) {
      const model = item.models[i];
      parts.push(model.name.length > 0 ? model.name : model.id);
    }
    let text = parts.join(' · ');
    if (item.models.length > 4) {
      text = text + ' 以及另外 ' + (item.models.length - 4) + ' 个';
    }
    return text;
  }

  /** 逗号/空白分隔的模型 ID（不用正则，ArkTS 里逐字符扫更稳）。 */
  private typedIds(): string[] {
    const text = this.draftTyped;
    const pieces: string[] = [];
    let buffer = '';
    for (let i = 0; i < text.length; i += 1) {
      const ch = text.charAt(i);
      if (ch === ',' || ch === '，' || ch === ' ' || ch === '\n' || ch === '\t') {
        if (buffer.length > 0) {
          pieces.push(buffer);
          buffer = '';
        }
      } else {
        buffer += ch;
      }
    }
    if (buffer.length > 0) {
      pieces.push(buffer);
    }
    const list: string[] = [];
    for (let i = 0; i < pieces.length; i += 1) {
      const piece = pieces[i].trim();
      if (piece.length > 0 && list.indexOf(piece) < 0) {
        list.push(piece);
      }
    }
    return list;
  }

  private customModels(): string[] {
    const list: string[] = [];
    for (let i = 0; i < this.picked.length; i += 1) {
      list.push(this.picked[i]);
    }
    const typed = this.typedIds();
    for (let i = 0; i < typed.length; i += 1) {
      if (list.indexOf(typed[i]) < 0) {
        list.push(typed[i]);
      }
    }
    return list;
  }

  private customReady(): boolean {
    return this.draftProvider.trim().length > 0 && this.draftBaseURL.trim().length > 0 &&
      this.customModels().length > 0;
  }

  private toggleOpen(item: ProviderItemView): void {
    if (this.openId === item.id) {
      this.openId = '';
    } else {
      this.openId = item.id;
    }
    this.keyDraft = '';
    this.savedId = '';
    this.confirmId = '';
  }

  private async saveKey(id: string): Promise<void> {
    const next = this.keyDraft.trim();
    if (next.length === 0) {
      return;
    }
    try {
      await this.store.mgmt.providerKey(id, next);
      this.keyDraft = '';
      this.savedId = id;
      this.error = '';
      await this.load();
    } catch (failure) {
      const message = messageOf(failure);
      if (message.length > 0) {
        this.error = message;
      }
    }
  }

  private async removeKey(id: string): Promise<void> {
    try {
      await this.store.mgmt.providerKey(id, null);
      this.error = '';
      await this.load();
    } catch (failure) {
      const message = messageOf(failure);
      if (message.length > 0) {
        this.error = message;
      }
    }
  }

  private async removeProvider(id: string): Promise<void> {
    try {
      await this.store.mgmt.providerRemove(id);
      this.openId = '';
      this.confirmId = '';
      this.error = '';
      await this.load();
    } catch (failure) {
      const message = messageOf(failure);
      if (message.length > 0) {
        this.error = message;
      }
    }
  }

  private async addKnown(): Promise<void> {
    if (this.draftProvider.trim().length === 0) {
      return;
    }
    const params = new ProviderAddParams();
    params.provider = this.draftProvider.trim();
    params.key = this.draftKey;
    try {
      await this.store.mgmt.providerAdd(params);
      this.adding = false;
      this.draftProvider = '';
      this.draftKey = '';
      this.error = '';
      await this.load();
    } catch (failure) {
      const message = messageOf(failure);
      if (message.length > 0) {
        this.error = message;
      }
    }
  }

  private async addCustom(): Promise<void> {
    if (!this.customReady()) {
      return;
    }
    const params = new ProviderAddParams();
    params.custom = true;
    params.provider = this.draftProvider.trim();
    params.name = this.draftName.trim();
    params.baseURL = this.draftBaseURL.trim();
    params.api = this.effectiveApi();
    params.key = this.draftKey;
    params.models = this.customModels();
    try {
      await this.store.mgmt.providerAdd(params);
      this.adding = false;
      this.found = [];
      this.foundShown = false;
      this.picked = [];
      this.draftProvider = '';
      this.draftName = '';
      this.draftBaseURL = '';
      this.draftApi = '';
      this.draftKey = '';
      this.draftTyped = '';
      this.error = '';
      await this.load();
    } catch (failure) {
      const message = messageOf(failure);
      if (message.length > 0) {
        this.error = message;
      }
    }
  }

  private async discover(): Promise<void> {
    if (this.draftBaseURL.trim().length === 0) {
      return;
    }
    try {
      const raw: Object = await this.store.mgmt.providerModels(this.draftBaseURL.trim(), this.effectiveApi(),
        this.draftKey);
      const list: ProviderModelView[] = parseProviderModelList(raw);
      this.found = list;
      this.foundShown = true;
      const picked: string[] = [];
      for (let i = 0; i < list.length; i += 1) {
        picked.push(list[i].id);
      }
      this.picked = picked;
      this.error = '';
    } catch (failure) {
      const message = messageOf(failure);
      if (message.length > 0) {
        this.error = message;
      }
    }
  }

  private togglePicked(id: string): void {
    const next: string[] = [];
    let removed = false;
    for (let i = 0; i < this.picked.length; i += 1) {
      if (this.picked[i] === id) {
        removed = true;
      } else {
        next.push(this.picked[i]);
      }
    }
    if (!removed) {
      next.push(id);
    }
    this.picked = next;
  }

  private resetAddForm(): void {
    this.adding = false;
    this.draftProvider = '';
    this.draftName = '';
    this.draftBaseURL = '';
    this.draftApi = '';
    this.draftKey = '';
    this.draftTyped = '';
    this.found = [];
    this.foundShown = false;
    this.picked = [];
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({
          title: '模型', onBack: () => {
            this.nav.pop();
          }
        })

        Scroll() {
          Column() {
            if (this.view !== undefined && !this.view.available) {
              Text('这台电脑不支持在手机上设置模型供应商。')
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().ink2)
                .width('100%')
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
            }

            if (this.error.length > 0) {
              Text(this.error)
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().danger)
                .width('100%')
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
            }

            if (this.view === undefined && this.loadError.length > 0) {
              Column() {
                Text(this.loadError)
                  .fontSize(FontSize.caption)
                  .fontColor(this.app.colors().danger)
                  .width('100%')
                Text('重试')
                  .fontSize(FontSize.body)
                  .fontColor(this.app.colors().accent)
                  .padding({ top: Space.sm })
                  .onClick(() => {
                    this.load();
                  })
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding({ left: Space.lg, right: Space.lg, top: Space.lg })
            } else if (this.view === undefined) {
              MgmtSectionTitle({ label: '模型供应商' })
              MgmtCard() {
                Column() {
                  MgmtRow({ label: '读取中…', disabled: true })
                }
                .width('100%')
              }
            } else {
              // ------------------------------------------------ 供应商列表
              MgmtSectionTitle({ label: '模型供应商 · ' + this.providers().length })
              MgmtCard() {
                Column() {
                  if (this.providers().length === 0) {
                    MgmtRow({ label: '还没有配置模型供应商', hint: '在下方添加一个' })
                  }
                  ForEach(this.providers(), (item: ProviderItemView, index: number) => {
                    Column() {
                      if (index > 0) {
                        MgmtDivider()
                      }
                      MgmtRow({
                        label: item.name,
                        hint: this.keyLabel(item),
                        value: this.modelCountText(item),
                        showChevron: true,
                        onTap: () => {
                          this.toggleOpen(item);
                        }
                      })

                      if (this.openId === item.id) {
                        Column() {
                          if (item.error.length > 0) {
                            Text(item.error)
                              .fontSize(FontSize.caption)
                              .fontColor(this.app.colors().danger)
                              .width('100%')
                              .padding({ left: Space.lg, right: Space.lg, top: Space.sm })
                          }

                          if (item.keyWritable) {
                            SecretField({
                              label: item.keyConfigured ? '替换 API 密钥' : 'API 密钥',
                              value: this.keyDraft,
                              placeholder: item.name + ' API 密钥',
                              onChange: (next: string) => {
                                this.keyDraft = next;
                                this.savedId = '';
                              }
                            })
                            Row() {
                              Blank()
                              if (item.keyConfigured) {
                                TextAction({
                                  app: this.app, label: '移除密钥', color: this.app.colors().danger,
                                  usable: true, action: () => {
                                    this.removeKey(item.id);
                                  }
                                })
                              }
                              TextAction({
                                app: this.app, label: '保存', color: this.app.colors().accent,
                                usable: this.keyDraft.trim().length > 0, action: () => {
                                  this.saveKey(item.id);
                                }
                              })
                            }
                            .width('100%')
                            .padding({ left: Space.md, right: Space.md, bottom: Space.sm })

                            if (this.savedId === item.id) {
                              Text('已保存')
                                .fontSize(FontSize.caption)
                                .fontColor(this.app.colors().accent)
                                .padding({ left: Space.lg, right: Space.lg, bottom: Space.sm })
                            }
                          } else if (item.hasKey) {
                            Text('这个密钥来自 DS Bot 之外（例如环境变量），不能在这里修改。')
                              .fontSize(FontSize.caption)
                              .fontColor(this.app.colors().ink2)
                              .width('100%')
                              .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
                          }

                          if (item.models.length > 0) {
                            Text('模型')
                              .fontSize(FontSize.caption)
                              .fontColor(this.app.colors().ink2)
                              .padding({ left: Space.lg, right: Space.lg, top: Space.sm })
                            Text(this.modelSummary(item))
                              .fontSize(FontSize.caption)
                              .fontColor(this.app.colors().ink2)
                              .width('100%')
                              .padding({ left: Space.lg, right: Space.lg, top: 2, bottom: Space.sm })
                          }

                          if (item.removable) {
                            if (this.confirmId === item.id) {
                              Row() {
                                Text('移除 ' + item.name + '？使用它模型的 Bot 需要换一个模型。')
                                  .fontSize(FontSize.caption)
                                  .fontColor(this.app.colors().ink2)
                                  .layoutWeight(1)
                                TextAction({
                                  app: this.app, label: '保留', color: this.app.colors().ink2,
                                  usable: true, action: () => {
                                    this.confirmId = '';
                                  }
                                })
                                TextAction({
                                  app: this.app, label: '移除', color: this.app.colors().danger,
                                  usable: true, action: () => {
                                    this.removeProvider(item.id);
                                  }
                                })
                              }
                              .width('100%')
                              .padding({ left: Space.lg, right: Space.md, top: Space.sm, bottom: Space.sm })
                            } else {
                              MgmtRow({
                                label: '移除供应商', showChevron: true, onTap: () => {
                                  this.confirmId = item.id;
                                }
                              })
                            }
                          }
                        }
                        .width('100%')
                        .alignItems(HorizontalAlign.Start)
                        .border({ width: { top: 0.5 }, color: { top: this.app.colors().line } })
                      }
                    }
                    .width('100%')
                  }, (item: ProviderItemView) => item.id)
                }
                .width('100%')
              }

              // ------------------------------------------------ 添加供应商
              if (!this.adding) {
                Column() {
                  MgmtCard() {
                    Column() {
                      MgmtRow({
                        label: '添加供应商', showChevron: true, onTap: () => {
                          this.adding = true;
                        }
                      })
                    }
                    .width('100%')
                  }
                }
                .width('100%')
                .margin({ top: Space.md })
              } else {
                MgmtSectionTitle({ label: '添加供应商' })
                MgmtCard() {
                  Column() {
                    MgmtSegmented({
                      options: [new SegOption('known', '已知供应商'), new SegOption('custom', '自定义 API')],
                      value: this.mode,
                      onPick: (id: string) => {
                        this.mode = id;
                      }
                    })

                    if (this.mode === 'known') {
                      Flex({ wrap: FlexWrap.Wrap }) {
                        ForEach(this.addable(), (option: ProviderOptionView) => {
                          ProviderChip({
                            app: this.app, label: option.name,
                            selected: this.draftProvider === option.id,
                            onTap: () => {
                              this.draftProvider = option.id;
                            }
                          })
                        }, (option: ProviderOptionView) => option.id)
                      }
                      .width('100%')
                      .padding({ left: Space.lg, right: Space.lg, top: Space.sm })

                      if (this.addable().length === 0) {
                        Text('这台电脑没有可添加的已知供应商，试试自定义 API。')
                          .fontSize(FontSize.caption)
                          .fontColor(this.app.colors().ink2)
                          .padding({ left: Space.lg, right: Space.lg, top: Space.sm })
                      }

                      SecretField({
                        label: 'API 密钥',
                        value: this.draftKey,
                        placeholder: 'API 密钥',
                        onChange: (next: string) => {
                          this.draftKey = next;
                        }
                      })

                      Row() {
                        Blank()
                        TextAction({
                          app: this.app, label: '取消', color: this.app.colors().ink2,
                          usable: true, action: () => {
                            this.resetAddForm();
                          }
                        })
                        TextAction({
                          app: this.app, label: '添加', color: this.app.colors().accent,
                          usable: this.draftProvider.trim().length > 0, action: () => {
                            this.addKnown();
                          }
                        })
                      }
                      .width('100%')
                      .padding({ left: Space.md, right: Space.md, bottom: Space.sm })
                    } else {
                      MgmtField({
                        label: '供应商名称', value: this.draftName, placeholder: '供应商名称',
                        onSave: (next: string) => {
                          this.draftName = next;
                        }
                      })
                      MgmtField({
                        label: 'API 基础地址', value: this.draftBaseURL, placeholder: 'https://api.example.com/v1',
                        onSave: (next: string) => {
                          this.draftBaseURL = next;
                        }
                      })
                      MgmtField({
                        label: '供应商 ID', value: this.draftProvider, placeholder: 'provider-id',
                        onSave: (next: string) => {
                          this.draftProvider = next;
                        }
                      })

                      if (this.protocolOptions().length > 1) {
                        Text('协议')
                          .fontSize(FontSize.caption)
                          .fontColor(this.app.colors().ink2)
                          .padding({ left: Space.lg, right: Space.lg, top: Space.sm })
                        MgmtSegmented({
                          options: this.protocolOptions(),
                          value: this.effectiveApi(),
                          onPick: (id: string) => {
                            this.draftApi = id;
                          }
                        })
                      }

                      SecretField({
                        label: 'API 密钥',
                        value: this.draftKey,
                        placeholder: 'API 密钥',
                        onChange: (next: string) => {
                          this.draftKey = next;
                        }
                      })

                      Row() {
                        Blank()
                        TextAction({
                          app: this.app, label: '拉取模型', color: this.app.colors().ink,
                          usable: this.draftBaseURL.trim().length > 0, action: () => {
                            this.discover();
                          }
                        })
                      }
                      .width('100%')
                      .padding({ left: Space.md, right: Space.md })

                      if (this.foundShown) {
                        if (this.found.length === 0) {
                          Text('没有拉到模型，可以直接在下面手写模型 ID。')
                            .fontSize(FontSize.caption)
                            .fontColor(this.app.colors().ink2)
                            .padding({ left: Space.lg, right: Space.lg, top: Space.sm })
                        } else {
                          Flex({ wrap: FlexWrap.Wrap }) {
                            ForEach(this.found, (model: ProviderModelView) => {
                              ProviderChip({
                                app: this.app, label: model.name.length > 0 ? model.name : model.id,
                                selected: this.picked.indexOf(model.id) >= 0,
                                onTap: () => {
                                  this.togglePicked(model.id);
                                }
                              })
                            }, (model: ProviderModelView) => model.id)
                          }
                          .width('100%')
                          .padding({ left: Space.lg, right: Space.lg, top: Space.sm })
                        }
                      }

                      MgmtField({
                        label: '或手写模型 ID（逗号分隔）', value: this.draftTyped,
                        placeholder: 'gpt-4o, claude-3-5-sonnet',
                        onSave: (next: string) => {
                          this.draftTyped = next;
                        }
                      })

                      Row() {
                        Blank()
                        TextAction({
                          app: this.app, label: '取消', color: this.app.colors().ink2,
                          usable: true, action: () => {
                            this.resetAddForm();
                          }
                        })
                        TextAction({
                          app: this.app, label: '添加', color: this.app.colors().accent,
                          usable: this.customReady(), action: () => {
                            this.addCustom();
                          }
                        })
                      }
                      .width('100%')
                      .padding({ left: Space.md, right: Space.md, bottom: Space.sm })
                    }
                  }
                  .width('100%')
                }
              }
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
    .title('模型')
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
    })
  }
}

@Builder
export function SetProvidersBuilder(name: string, param: Object) {
  ProvidersPage()
}
