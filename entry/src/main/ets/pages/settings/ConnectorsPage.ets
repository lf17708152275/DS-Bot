// 连接器。
// 语义来源：`mobile/src/screens/settings-pages.tsx:294-520`（Connectors）
// + `mobile/src/team/connectors.ts`（`connectorActionOf` / `connectorStatus`）。
//
// 端点（`data/api/MgmtApi.ets`）：`connector-connect` / `connector-disconnect` /
// `connector-retry` / `connector-cancel` / `connector-client` / `connector-sign-in-code`。
// 行数据来自 `state.connectors`（`ConnectorsView`，已由 Parse 解析）。
//
// 与 RN 的差异（见 06-batch2-settings.md）：
// - 授权页用 `want + startAbility` 打开（工程里 `view/Markdown.ets` 的既有做法）。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { ConnectorPending, ConnectorRow, ConnectorsView } from '../../data/Models';
import { connectorActionOf, isAllowlistBlocked } from '../../data/Connectors';
import { parseConnectorsView } from '../../data/Parse';
import { Globals } from '../../common/Globals';
import { FontSize, Space } from '../../common/Theme';
import {
  MgmtCard,
  MgmtDivider,
  MgmtHeader,
  MgmtRow,
  MgmtSectionTitle
} from '../../view/MgmtUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { Want } from '@kit.AbilityKit';

function openExternal(url: string): void {
  const ctx = Globals.context;
  if (ctx === undefined || url.length === 0) {
    return;
  }
  try {
    const want: Want = { action: 'ohos.want.action.viewData', uri: url };
    ctx.startAbility(want).catch((): void => undefined);
  } catch (error) {
    // 打不开就静默失败。
  }
}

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

/** 授权页域名（去掉 scheme），与 RN `verificationUri.replace(/^https?:\/\//, '')` 等价。 */
function hostOf(uri: string): string {
  if (uri.startsWith('https://')) {
    return uri.substring(8);
  }
  if (uri.startsWith('http://')) {
    return uri.substring(7);
  }
  return uri;
}

@ComponentV2
struct ConnectorSecretField {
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

@Builder
function actionText(label: string, color: string, enabled: boolean, action: () => void) {
  Text(label)
    .fontSize(FontSize.body)
    .fontWeight(FontWeight.Medium)
    .fontColor(enabled ? color : '#9AA3AF')
    .maxLines(1)
    .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
    .onClick(() => {
      if (enabled) {
        action();
      }
    })
}

@ComponentV2
export struct ConnectorsPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local error: string = '';
  @Local busyId: string = '';
  @Local formId: string = '';
  @Local formMode: string = 'token';
  @Local tokenDraft: string = '';
  @Local clientFor: string = '';
  @Local clientIdDraft: string = '';
  @Local clientSecretDraft: string = '';
  @Local pastingId: string = '';
  @Local callbackDraft: string = '';
  @Local copiedCode: string = '';

  private view(): ConnectorsView | undefined {
    const team = this.store.team;
    if (team === undefined) {
      return undefined;
    }
    return team.connectors;
  }

  private rows(): ConnectorRow[] {
    const view = this.view();
    if (view === undefined) {
      return [];
    }
    return view.connectors;
  }

  /** `connectors.ts:connectorActionOf`（v0.4.15 起在 `data/Connectors.ets`，可对拍）。 */
  private actionOf(row: ConnectorRow): string {
    return connectorActionOf(row);
  }

  /** `connectors.ts:isAllowlistBlocked`：远端 MCP 受 allowlist 限制，手机端连不了。 */
  private allowlistBlocked(row: ConnectorRow): boolean {
    return isAllowlistBlocked(row);
  }

  private statusOf(row: ConnectorRow): string {
    if (row.state === 'connecting') {
      if (row.pending !== undefined) {
        return '等待登录…';
      }
      return '连接中…';
    }
    // v0.4.15（RN `settings-pages.tsx:283`）：`Remote MCP unavailable` → 暂不支持远程连接。
    if (this.allowlistBlocked(row)) {
      return '暂不支持远程连接';
    }
    if (row.state === 'needs-sign-in') {
      return '需要重新登录';
    }
    if (row.state === 'needs-client') {
      return '这个服务需要应用 Client ID';
    }
    if (row.state === 'error') {
      return '连接失败：' + row.error;
    }
    if (row.state === 'ready') {
      let text = '已连接';
      if (row.account.length > 0) {
        text = '已连接：' + row.account;
      }
      if (row.tools > 0) {
        text = text + ' · ' + row.tools + ' 个工具';
      }
      return text;
    }
    if (row.about.length > 0) {
      return row.about;
    }
    if (row.id === 'github') {
      return '仓库、issue 与拉取请求';
    }
    return '';
  }

  private isOn(row: ConnectorRow): boolean {
    return row.state !== 'off' && row.state !== 'needs-client';
  }

  private hasPending(row: ConnectorRow): boolean {
    const pending = row.pending;
    if (pending === undefined) {
      return false;
    }
    return pending.kind === 'browser' || pending.kind === 'device';
  }

  private disconnectLabel(row: ConnectorRow): string {
    if (row.custom) {
      return '移除';
    }
    return '断开';
  }

  private findPending(raw: Object, id: string): ConnectorPending | undefined {
    const view = parseConnectorsView(raw);
    for (let i = 0; i < view.connectors.length; i += 1) {
      if (view.connectors[i].id === id) {
        return view.connectors[i].pending;
      }
    }
    return undefined;
  }

  private openPending(pending: ConnectorPending | undefined): void {
    if (pending === undefined) {
      return;
    }
    if (pending.kind === 'browser') {
      openExternal(pending.url);
      return;
    }
    if (pending.kind === 'device') {
      if (pending.userCode.length > 0) {
        this.copyText(pending.userCode);
      }
      openExternal(pending.verificationUri);
    }
  }

  private copyText(text: string): void {
    if (text.length === 0) {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        this.copiedCode = text;
      }).catch((): void => undefined);
    } catch (error) {
      // 剪贴板不可用时静默失败。
    }
  }

  private begin(row: ConnectorRow): void {
    this.busyId = row.id;
  }

  private finish(): void {
    this.busyId = '';
  }

  private reportError(failure: Object): void {
    const message = messageOf(failure);
    if (message.length > 0) {
      this.error = message;
    }
  }

  private async connectNow(row: ConnectorRow): Promise<void> {
    this.begin(row);
    try {
      const raw: Object = await this.store.mgmt.connectorConnect(row.id, '', '');
      this.error = '';
      this.openPending(this.findPending(raw, row.id));
    } catch (failure) {
      this.reportError(failure);
    }
    this.finish();
  }

  private async connectWithMaterial(row: ConnectorRow, material: string): Promise<void> {
    const key = this.formMode === 'key' ? material : '';
    const token = this.formMode === 'key' ? '' : material;
    this.begin(row);
    try {
      const raw: Object = await this.store.mgmt.connectorConnect(row.id, key, token);
      this.error = '';
      this.formId = '';
      this.tokenDraft = '';
      this.openPending(this.findPending(raw, row.id));
    } catch (failure) {
      this.reportError(failure);
    }
    this.finish();
  }

  private async disconnect(row: ConnectorRow): Promise<void> {
    this.begin(row);
    try {
      await this.store.mgmt.connectorDisconnect(row.id);
      this.error = '';
    } catch (failure) {
      this.reportError(failure);
    }
    this.finish();
  }

  private async retry(row: ConnectorRow): Promise<void> {
    this.begin(row);
    try {
      await this.store.mgmt.connectorRetry(row.id);
      this.error = '';
    } catch (failure) {
      this.reportError(failure);
    }
    this.finish();
  }

  private async cancel(row: ConnectorRow): Promise<void> {
    this.begin(row);
    try {
      await this.store.mgmt.connectorCancel(row.id);
      this.error = '';
      this.pastingId = '';
      this.callbackDraft = '';
    } catch (failure) {
      this.reportError(failure);
    }
    this.finish();
  }

  private async submitClient(row: ConnectorRow): Promise<void> {
    const clientId = this.clientIdDraft.trim();
    if (clientId.length === 0) {
      return;
    }
    this.begin(row);
    try {
      const raw: Object = await this.store.mgmt.connectorClient(row.id, clientId, this.clientSecretDraft.trim());
      this.error = '';
      this.clientIdDraft = '';
      this.clientSecretDraft = '';
      this.clientFor = '';
      this.openPending(this.findPending(raw, row.id));
    } catch (failure) {
      this.reportError(failure);
    }
    this.finish();
  }

  private async submitCallback(row: ConnectorRow): Promise<void> {
    const input = this.callbackDraft.trim();
    if (input.length === 0) {
      return;
    }
    this.begin(row);
    try {
      await this.store.mgmt.connectorSignInCode(row.id, input);
      this.error = '';
      this.callbackDraft = '';
      this.pastingId = '';
    } catch (failure) {
      this.reportError(failure);
    }
    this.finish();
  }

  private openForm(row: ConnectorRow): void {
    const action = this.actionOf(row);
    this.formId = row.id;
    this.formMode = action === 'key-form' ? 'key' : 'token';
    this.tokenDraft = '';
  }

  private startConnect(row: ConnectorRow): void {
    const action = this.actionOf(row);
    if (action === 'connect-now') {
      this.connectNow(row);
      return;
    }
    if (action === 'oauth-signin') {
      this.connectNow(row);
      return;
    }
    this.openForm(row);
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({
          title: '连接器', onBack: () => {
            this.nav.pop();
          }
        })

        Scroll() {
          Column() {
            if (this.error.length > 0) {
              Text(this.error)
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().danger)
                .width('100%')
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
            }

            MgmtSectionTitle({ label: '连接器' })
            MgmtCard() {
              Column() {
                if (this.rows().length === 0) {
                  MgmtRow({ label: '没有连接器', hint: '连接器由电脑端的 DS Bot 提供' })
                }

                ForEach(this.rows(), (row: ConnectorRow, index: number) => {
                  Column() {
                    if (index > 0) {
                      MgmtDivider()
                    }

                    // ------------------------------------------------ 摘要行 + 主操作
                    Row() {
                      Column() {
                        Text(row.name)
                          .fontSize(FontSize.body)
                          .fontColor(this.app.colors().ink)
                        Text(this.statusOf(row))
                          .fontSize(FontSize.caption)
                          .fontColor(row.state === 'error' ? this.app.colors().danger : this.app.colors().ink2)
                          .margin({ top: 2 })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      if (!this.hasPending(row) && this.formId !== row.id && this.clientFor !== row.id) {
                        if (this.allowlistBlocked(row)) {
                          // v0.4.15（RN `settings-pages.tsx:374-380`）：allowlist 阻断的远端 MCP
                          // 不给「连接 / 重新登录」；已登录过（needs-sign-in）只留断开。
                          if (row.state === 'needs-sign-in') {
                            actionText(this.disconnectLabel(row), this.app.colors().ink2, this.busyId !== row.id, () => {
                              this.disconnect(row);
                            })
                          }
                        } else if (row.state === 'needs-sign-in') {
                          actionText('重新登录', this.app.colors().accent, this.busyId !== row.id, () => {
                            this.startConnect(row);
                          })
                          actionText(this.disconnectLabel(row), this.app.colors().ink2, this.busyId !== row.id, () => {
                            this.disconnect(row);
                          })
                        } else if (row.state === 'error') {
                          actionText('重试', this.app.colors().accent, this.busyId !== row.id, () => {
                            this.retry(row);
                          })
                          actionText(this.disconnectLabel(row), this.app.colors().ink2, this.busyId !== row.id, () => {
                            this.disconnect(row);
                          })
                        } else if (this.isOn(row)) {
                          actionText(this.disconnectLabel(row), this.app.colors().ink2, this.busyId !== row.id, () => {
                            this.disconnect(row);
                          })
                        } else {
                          actionText('连接', this.app.colors().accent, this.busyId !== row.id, () => {
                            this.startConnect(row);
                          })
                        }
                      }
                    }
                    .width('100%')
                    .constraintSize({ minHeight: 52 })
                    .padding({ left: Space.lg, right: Space.sm, top: Space.sm, bottom: Space.sm })

                    // ------------------------------------------------ 浏览器授权待办
                    if (row.pending !== undefined && row.pending.kind === 'browser') {
                      Column() {
                        Text('请在浏览器里完成登录。')
                          .fontSize(FontSize.caption)
                          .fontColor(this.app.colors().ink2)
                          .width('100%')

                        Row() {
                          actionText('重新打开', this.app.colors().accent, true, () => {
                            this.openPending(row.pending);
                          })
                          actionText(this.pastingId === row.id ? '收起粘贴框' : '没回到这里？',
                            this.app.colors().accent, true, () => {
                              if (this.pastingId === row.id) {
                                this.pastingId = '';
                              } else {
                                this.pastingId = row.id;
                                this.callbackDraft = '';
                              }
                            })
                          actionText('取消', this.app.colors().ink2, this.busyId !== row.id, () => {
                            this.cancel(row);
                          })
                          Blank()
                        }
                        .width('100%')

                        if (this.pastingId === row.id) {
                          TextInput({ text: this.callbackDraft, placeholder: '粘贴最终停留的地址' })
                            .fontSize(FontSize.body)
                            .fontColor(this.app.colors().ink)
                            .placeholderColor(this.app.colors().sub)
                            .height(40)
                            .padding({ left: Space.sm, right: Space.sm })
                            .borderRadius(8)
                            .border({ width: 1, color: this.app.colors().line })
                            .backgroundColor(Color.Transparent)
                            .margin({ top: Space.sm })
                            .onChange((next: string) => {
                              this.callbackDraft = next;
                            })

                          Row() {
                            Blank()
                            actionText('完成登录', this.app.colors().accent,
                              this.callbackDraft.trim().length > 0 && this.busyId !== row.id, () => {
                                this.submitCallback(row);
                              })
                          }
                          .width('100%')
                        }
                      }
                      .width('100%')
                      .alignItems(HorizontalAlign.Start)
                      .padding({ left: Space.lg, right: Space.md, top: Space.sm, bottom: Space.sm })
                      .border({ width: { top: 0.5 }, color: { top: this.app.colors().line } })
                    }

                    // ------------------------------------------------ 设备码授权待办
                    if (row.pending !== undefined && row.pending.kind === 'device') {
                      Column() {
                        Row() {
                          Text(row.pending.userCode)
                            .fontSize(FontSize.body)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(this.app.colors().ink)
                            .fontFamily('HarmonyOS Sans')
                          if (row.pending.userCode.length > 0) {
                            actionText('复制', this.app.colors().ink, true, () => {
                              this.copyText(row.pending !== undefined ? row.pending.userCode : '');
                            })
                          }
                          if (this.copiedCode.length > 0 && row.pending.userCode === this.copiedCode) {
                            Text('已复制到剪贴板')
                              .fontSize(FontSize.caption)
                              .fontColor(this.app.colors().accent)
                          }
                          Blank()
                        }
                        .width('100%')

                        if (row.pending.verificationUri.length > 0) {
                          Text('在 ' + hostOf(row.pending.verificationUri) + ' 粘贴验证码并授权。')
                            .fontSize(FontSize.caption)
                            .fontColor(this.app.colors().ink2)
                            .width('100%')
                            .margin({ top: 2 })
                        }

                        Row() {
                          actionText('重新打开', this.app.colors().accent, true, () => {
                            this.openPending(row.pending);
                          })
                          if (row.auth.token) {
                            actionText('改用 token', this.app.colors().accent, this.busyId !== row.id, () => {
                              this.formId = row.id;
                              this.formMode = 'token';
                              this.tokenDraft = '';
                            })
                          }
                          actionText('取消', this.app.colors().ink2, this.busyId !== row.id, () => {
                            this.cancel(row);
                          })
                          Blank()
                        }
                        .width('100%')
                      }
                      .width('100%')
                      .alignItems(HorizontalAlign.Start)
                      .padding({ left: Space.lg, right: Space.md, top: Space.sm, bottom: Space.sm })
                      .border({ width: { top: 0.5 }, color: { top: this.app.colors().line } })
                    }

                    // ------------------------------------------------ 需要 Client ID
                    if (row.state === 'needs-client' && !this.hasPending(row)) {
                      Column() {
                        Text('Client ID')
                          .fontSize(13)
                          .fontColor(this.app.colors().ink2)
                        TextInput({ text: this.clientFor === row.id ? this.clientIdDraft : '', placeholder: 'Client ID' })
                          .fontSize(FontSize.body)
                          .fontColor(this.app.colors().ink)
                          .placeholderColor(this.app.colors().sub)
                          .height(40)
                          .padding({ left: Space.sm, right: Space.sm })
                          .borderRadius(8)
                          .border({ width: 1, color: this.app.colors().line })
                          .backgroundColor(Color.Transparent)
                          .onChange((next: string) => {
                            this.clientFor = row.id;
                            this.clientIdDraft = next;
                          })

                        ConnectorSecretField({
                          label: 'Client Secret（可选）',
                          value: this.clientFor === row.id ? this.clientSecretDraft : '',
                          placeholder: 'Client Secret（可选）',
                          onChange: (next: string) => {
                            this.clientFor = row.id;
                            this.clientSecretDraft = next;
                          }
                        })

                        Row() {
                          Blank()
                          actionText('取消', this.app.colors().ink2, this.busyId !== row.id, () => {
                            this.cancel(row);
                          })
                          actionText('继续', this.app.colors().accent,
                            this.clientFor === row.id && this.clientIdDraft.trim().length > 0 && this.busyId !== row.id,
                            () => {
                              this.submitClient(row);
                            })
                        }
                        .width('100%')
                        .padding({ right: Space.sm })
                      }
                      .width('100%')
                      .alignItems(HorizontalAlign.Start)
                      .padding({ left: Space.lg, right: Space.md, top: Space.sm, bottom: Space.sm })
                      .border({ width: { top: 0.5 }, color: { top: this.app.colors().line } })
                    }

                    // ------------------------------------------------ key / token 表单
                    if (this.formId === row.id) {
                      Column() {
                        ConnectorSecretField({
                          label: this.formMode === 'key' ? row.name + ' 密钥' : row.name + ' token',
                          value: this.tokenDraft,
                          placeholder: this.formMode === 'key' ? row.name + ' 密钥' : row.name + ' token',
                          onChange: (next: string) => {
                            this.tokenDraft = next;
                          }
                        })

                        if (row.id === 'github') {
                          Text('在 GitHub 上创建 token')
                            .fontSize(FontSize.caption)
                            .fontColor(this.app.colors().accent)
                            .padding({ left: Space.lg, top: Space.xs, bottom: Space.xs })
                            .onClick(() => {
                              openExternal('https://github.com/settings/personal-access-tokens/new');
                            })
                        } else if (row.auth.keyUrl.length > 0) {
                          Text('获取密钥')
                            .fontSize(FontSize.caption)
                            .fontColor(this.app.colors().accent)
                            .padding({ left: Space.lg, top: Space.xs, bottom: Space.xs })
                            .onClick(() => {
                              openExternal(row.auth.keyUrl);
                            })
                        }

                        Row() {
                          Blank()
                          actionText('取消', this.app.colors().ink2, true, () => {
                            this.formId = '';
                            this.tokenDraft = '';
                          })
                          actionText(this.busyId === row.id ? '连接中…' : '连接', this.app.colors().accent,
                            this.tokenDraft.trim().length > 0 && this.busyId !== row.id, () => {
                              this.connectWithMaterial(row, this.tokenDraft.trim());
                            })
                        }
                        .width('100%')
                        .padding({ right: Space.sm })
                      }
                      .width('100%')
                      .alignItems(HorizontalAlign.Start)
                      .padding({ left: Space.sm, right: Space.sm, top: Space.xs, bottom: Space.sm })
                      .border({ width: { top: 0.5 }, color: { top: this.app.colors().line } })
                    }
                  }
                  .width('100%')
                }, (row: ConnectorRow) => row.id)
              }
              .width('100%')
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
    .title('连接器')
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
    })
  }
}

@Builder
export function SetConnectorsBuilder(name: string, param: Object) {
  ConnectorsPage()
}
