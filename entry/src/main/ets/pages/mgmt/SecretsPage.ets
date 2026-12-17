// 密钥（`mobile/src/screens/manage.tsx:1192-1265` 的 `Secrets` 重写）。
//
// 端点：`secret-set`（写：新建 / 覆盖值）· `secret-delete`（写）· `secret-update`（写：只改 scope/purpose）。
//
// 三个 data 层缺口，Batch 2 收敛后已补齐：
//   1. **列表**：`team.secrets`（`TeamState.secrets: SecretView[]`，由 `Parse.parseSecretView`
//      解析、`Merge.mergeTeamState` 逐块合并），与 RN 的 `team.secrets` 同源。
//   2. **新建**：`MgmtApi.secretSet(name, value)` → payload 只有 `{ name, value }`，**不带 requestId**
//      （RN `manage.tsx:1199`）。带 `requestId` 的那条是聊天里回答请求，仍走 `UpdateApi.secretSet`。
//   3. **更新值**：电脑端的 `secret-update` 只改 `scope`/`purpose`，**忽略 value**（`secrets.js:1627`）；
//      「换值」走 `secret-set` 覆盖同名（电脑端会先 retire 旧值），并在下方注明。
//
// 门控：`common/Gate.ets`（UserAuthenticationKit）。写入与删除都在**发请求前**过一次
// `Gate.confirm`：取消/验证失败 → 中止且草稿保留、不弹第二次；设备不支持/无权限/调用失败
// → `confirm` 本身返回 `true`（放行），不因为设备没录指纹就把功能锁死。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { Bot, SECRET_SCOPE_ALL } from '../../data/Models';
import { FontSize, Space } from '../../common/Theme';
import { Gate } from '../../common/Gate';
import { MgmtCard, MgmtDivider, MgmtHeader, MgmtRow, MgmtSectionTitle } from '../../view/MgmtUI';

/** `secretView`（`ds-bot/src/host/secrets.js:1215`）里页面要用的字段。 */
class SecretLine {
  key: string = '';
  name: string = '';
  purpose: string = '';
  scopeText: string = '';
  external: boolean = false;
  updatedText: string = '';
}

// ---------------------------------------------------------------- 只读解析

@ComponentV2
export struct SecretsPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local errorText: string = '';
  @Local busy: boolean = false;

  @Local draftName: string = '';
  @Local draftValue: string = '';

  private started: boolean = false;

  // ------------------------------------------------------------ 读

  /**
   * 列表来源：`team.secrets`（`TeamState.secrets`，见文件头缺口 1）。
   * 与 RN 一致 —— 直接读轮询合并后的快照，不再自己发 `state`。
   * 在 `build` 里调用，因此对 `store.team` 的读取会登记成 V2 依赖，state 落地即重渲染。
   */
  private lines(): SecretLine[] {
    const list: SecretLine[] = [];
    const team = this.store.team;
    if (team === undefined) {
      return list;
    }
    const secrets = team.secrets;
    if (secrets === undefined) {
      return list;
    }
    for (let i = 0; i < secrets.length; i += 1) {
      const secret = secrets[i];
      const line = new SecretLine();
      line.name = secret.name;
      line.key = secret.name.length > 0 ? secret.name : 'secret-' + i.toString();
      // host 的 `purpose` 是主字段；RN 类型里叫 `description`，两者兜底。
      line.purpose = secret.purpose.length > 0 ? secret.purpose : secret.description;
      line.external = secret.kind === 'external';
      line.scopeText = this.scopeText(secret.scope);
      line.updatedText = secret.updatedAt > 0 ? this.dateText(secret.updatedAt) : '';
      list.push(line);
    }
    return list;
  }

  /** `scope` 已由 `parseSecretView` 归一成 `string[]`，`'all'` 用 `SECRET_SCOPE_ALL` 表示。 */
  private scopeText(scope: string[]): string {
    let text = '';
    for (let i = 0; i < scope.length; i += 1) {
      const id = scope[i];
      const name = id === SECRET_SCOPE_ALL ? '所有 Bot' : this.botName(id);
      text = text.length === 0 ? name : text + '、' + name;
    }
    return text;
  }

  private botName(id: string): string {
    const team = this.store.team;
    if (team !== undefined) {
      const bots: Bot[] = team.bots;
      for (let i = 0; i < bots.length; i += 1) {
        if (bots[i].id === id) {
          return bots[i].name;
        }
      }
    }
    return id;
  }

  private dateText(ms: number): string {
    const d = new Date(ms);
    const month = d.getMonth() + 1;
    const day = d.getDate();
    const hour = d.getHours() < 10 ? '0' + d.getHours().toString() : d.getHours().toString();
    const minute = d.getMinutes() < 10 ? '0' + d.getMinutes().toString() : d.getMinutes().toString();
    return month.toString() + '月' + day.toString() + '日 ' + hour + ':' + minute;
  }

  // ------------------------------------------------------------ 写

  private async save(): Promise<void> {
    const name = this.draftName.trim();
    const value = this.draftValue;
    if (name.length === 0 || value.length === 0 || this.busy) {
      this.errorText = '名称和密钥值都要填';
      return;
    }
    this.busy = true;
    this.errorText = '';
    // 顺序：先用校验挡住无效输入 → 再一次身份确认 → 最后才发请求。
    // 用户取消或验证失败就静默返回（草稿不清、不弹第二次框、不重试）。
    const confirmed: boolean = await Gate.confirm('确认写入密钥');
    if (!confirmed) {
      this.busy = false;
      return;
    }
    try {
      await this.store.mgmt.secretSet(name, value);
      this.draftValue = '';
      this.store.refresh();
    } catch (failure) {
      this.errorText = failure instanceof Error ? failure.message : '保存密钥失败';
    }
    this.busy = false;
  }

  /** RN `confirmDanger`：先问一句，再走门控发 `secret-delete`。 */
  private confirmRemove(name: string): void {
    this.getUIContext().showAlertDialog({
      title: '删除「' + name + '」？',
      message: '这个密钥会从电脑端删掉，用到它的 Bot 会失去访问权限。',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: this.app.colors().danger,
        action: () => {
          this.remove(name);
        }
      }
    });
  }

  private async remove(name: string): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    const confirmed: boolean = await Gate.confirm('确认删除密钥');
    if (!confirmed) {
      this.busy = false;
      return;
    }
    try {
      await this.store.mgmt.secretDelete(name);
      this.store.refresh();
    } catch (failure) {
      this.errorText = failure instanceof Error ? failure.message : '删除密钥失败';
    }
    this.busy = false;
  }

  private canSave(): boolean {
    return this.draftName.trim().length > 0 && this.draftValue.length > 0 && !this.busy;
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({
          title: '密钥', onBack: () => {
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

            MgmtSectionTitle({ label: '密钥' })
            MgmtCard() {
              Column() {
                if (this.store.team !== undefined && this.lines().length === 0) {
                  MgmtRow({ label: '还没有保存的内容', disabled: true })
                }
                ForEach(this.lines(), (line: SecretLine, index: number) => {
                  Column() {
                    if (index > 0) {
                      MgmtDivider()
                    }
                    Row() {
                      Column() {
                        Text(line.name)
                          .fontSize(FontSize.body)
                          .fontColor(this.app.colors().ink)
                        if (line.scopeText.length > 0) {
                          Text(line.scopeText)
                            .fontSize(FontSize.caption)
                            .fontColor(this.app.colors().sub)
                            .margin({ top: 2 })
                        }
                        if (line.purpose.length > 0) {
                          Text(line.purpose)
                            .fontSize(FontSize.caption)
                            .fontColor(this.app.colors().sub)
                            .margin({ top: 2 })
                        }
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      Text('删除')
                        .fontSize(FontSize.body)
                        .fontColor(this.app.colors().sub)
                        .padding({ left: Space.md, right: Space.sm, top: Space.xs, bottom: Space.xs })
                        .onClick(() => {
                          this.confirmRemove(line.name);
                        })
                    }
                    .width('100%')
                    .padding({ left: Space.lg, right: Space.lg, top: Space.md, bottom: Space.md })
                  }
                  .width('100%')
                }, (line: SecretLine) => line.key)
              }
              .width('100%')
            }

            MgmtSectionTitle({ label: '添加' })
            MgmtCard() {
              Column() {
                Row() {
                  TextInput({ text: this.draftName, placeholder: '名字' })
                    .fontSize(FontSize.body)
                    .fontColor(this.app.colors().ink)
                    .placeholderColor(this.app.colors().sub)
                    .backgroundColor(Color.Transparent)
                    .padding(0)
                    .layoutWeight(1)
                    .onChange((next: string) => {
                      this.draftName = next;
                    })
                }
                .width('100%')
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })

                MgmtDivider()

                Row() {
                  TextInput({ text: this.draftValue, placeholder: '粘贴或输入密钥' })
                    .fontSize(FontSize.body)
                    .fontColor(this.app.colors().ink)
                    .placeholderColor(this.app.colors().sub)
                    .backgroundColor(Color.Transparent)
                    .padding(0)
                    .layoutWeight(1)
                    .type(InputType.Password)
                    .onChange((next: string) => {
                      this.draftValue = next;
                    })
                }
                .width('100%')
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })

              }
              .width('100%')
            }

            Row() {
              Text(this.busy ? '保存中…' : '保存')
                .fontSize(FontSize.body)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.canSave() ? this.app.colors().card : this.app.colors().ink2)
                .textAlign(TextAlign.Center)
                .width('100%')
                .padding({ top: Space.md, bottom: Space.md })
                .backgroundColor(this.canSave() ? this.app.colors().accent : this.app.colors().hover)
                .borderRadius(9999)
                .opacity(this.canSave() ? 1 : 0.5)
                .onClick(() => {
                  this.save();
                })
            }
            .width('100%')
            .padding({ left: Space.lg, right: Space.lg, top: Space.md })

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
    .title('密钥')
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
      if (!this.started) {
        this.started = true;
        // 进页面立刻拉一次最新 state（列表本身由 `team.secrets` 派生，落地即刷新）。
        this.store.refresh();
      }
    })
  }
}

/** 路由入口（`router_map.json` 的 `SecretsBuilder`，名字不能改）。 */
@Builder
export function SecretsBuilder(name: string, param: Object) {
  SecretsPage()
}
