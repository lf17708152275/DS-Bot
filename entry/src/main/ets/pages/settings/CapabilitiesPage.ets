// 能力（MCP 服务器 / 技能 / 组合）。
// 语义来源：`mobile/src/screens/settings-pages.tsx:522-665`（Capabilities）
// + `mobile/src/team/capabilities.ts`（`capabilityStatusFor` / `unapprovedCapabilitiesFor`）。
//
// 数据来自 `state`：`capabilities`（`CapabilityItem[]`）、`capabilityStatusesByName`、
// `capabilityStatusesByBot`、`bots`。写操作：
// - `capability-approve`（只批准 stdio MCP server，不含 pack —— 与 host 一致）
// - `capability-save`（新增/编辑）
// - `capability-delete`（危险操作，二次确认）
//
// 布局按 ArkUI 习惯重写：RN 的展开行 = 共享 `MgmtRow` 摘要 + 卡片内详情面板。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { CapabilityItem, CapabilityStatus } from '../../data/Models';
import { CapabilitySaveParams } from '../../data/api/MgmtApi';
import { FontSize, Space } from '../../common/Theme';
import {
  MgmtCard,
  MgmtDangerRow,
  MgmtDivider,
  MgmtField,
  MgmtHeader,
  MgmtRow,
  MgmtSectionTitle,
  MgmtSegmented,
  SegOption
} from '../../view/MgmtUI';

const KIND_MCP: string = 'mcp';
const KIND_SKILL: string = 'skill';
const KIND_PACK: string = 'pack';
const TRANSPORT_STDIO: string = 'stdio';
const TRANSPORT_HTTP: string = 'streamable-http';
const STATE_NEEDS_APPROVAL: string = 'needs-approval';

/** `capabilities.ts:STATE_RANK`。 */
function stateRank(state: string): number {
  if (state === 'error') {
    return 4;
  }
  if (state === STATE_NEEDS_APPROVAL) {
    return 3;
  }
  if (state === 'connecting') {
    return 2;
  }
  if (state === 'ready') {
    return 1;
  }
  return 0;
}

/** 把 Map<string,string> 渲染成 JSON 文本（编辑框的初始值）。 */
function mapText(map: Map<string, string>): string {
  if (map.size === 0) {
    return '';
  }
  const lines: string[] = [];
  map.forEach((value: string, key: string) => {
    lines.push('  "' + key + '": "' + value + '"');
  });
  return '{\n' + lines.join(',\n') + '\n}';
}

function splitLines(text: string): string[] {
  const pieces = text.split('\n');
  const list: string[] = [];
  for (let i = 0; i < pieces.length; i += 1) {
    const piece = pieces[i].trim();
    if (piece.length > 0) {
      list.push(piece);
    }
  }
  return list;
}

@ComponentV2
export struct CapabilitiesPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local error: string = '';
  @Local openName: string = '';
  @Local editing: boolean = false;
  @Local editingOriginal: string = '';

  @Local draftName: string = '';
  @Local draftKind: string = KIND_MCP;
  @Local draftDescription: string = '';
  @Local draftTransport: string = TRANSPORT_STDIO;
  @Local draftCommand: string = '';
  @Local draftArgs: string = '';
  @Local draftEnv: string = '';
  @Local draftUrl: string = '';
  @Local draftHeaders: string = '';
  @Local draftContent: string = '';
  @Local draftItems: string[] = [];

  private items(): CapabilityItem[] {
    const team = this.store.team;
    if (team === undefined || team.capabilities === undefined) {
      return [];
    }
    return team.capabilities;
  }

  private itemByName(name: string): CapabilityItem | undefined {
    const list = this.items();
    for (let i = 0; i < list.length; i += 1) {
      if (list[i].name === name) {
        return list[i];
      }
    }
    return undefined;
  }

  private pickHigher(best: CapabilityStatus | undefined, next: CapabilityStatus | undefined): CapabilityStatus | undefined {
    if (next === undefined || next.state.length === 0) {
      return best;
    }
    if (best === undefined || best.state.length === 0) {
      return next;
    }
    return stateRank(next.state) > stateRank(best.state) ? next : best;
  }

  /** `capabilities.ts:capabilityStatusFor`（扁平表 + 按 Bot 分组表取更高者）。 */
  private statusFor(item: CapabilityItem): CapabilityStatus | undefined {
    const team = this.store.team;
    let best: CapabilityStatus | undefined = undefined;
    if (team !== undefined && item.name.length > 0) {
      const byName = team.capabilityStatusesByName;
      if (byName !== undefined) {
        best = this.pickHigher(best, byName.get(item.name));
      }
      const byBot = team.capabilityStatusesByBot;
      if (byBot !== undefined) {
        const seen: Set<string> = new Set<string>();
        const bots = team.bots;
        for (let i = 0; i < bots.length; i += 1) {
          seen.add(bots[i].id);
          const map = byBot.get(bots[i].id);
          if (map !== undefined) {
            best = this.pickHigher(best, map.get(item.name));
          }
        }
        byBot.forEach((map: Map<string, CapabilityStatus>, key: string) => {
          if (seen.has(key)) {
            return;
          }
          best = this.pickHigher(best, map.get(item.name));
        });
      }
    }
    if (best === undefined && (!item.approved || item.status === STATE_NEEDS_APPROVAL)) {
      const fallback = new CapabilityStatus();
      fallback.state = STATE_NEEDS_APPROVAL;
      return fallback;
    }
    return best;
  }

  /** `capabilities.ts:unapprovedCapabilitiesFor`：只有 stdio MCP server 能被 `capability-approve`。 */
  private approvable(item: CapabilityItem): string[] {
    const targets: string[] = [];
    if (item.kind === KIND_MCP && item.transport === TRANSPORT_STDIO) {
      const status = this.statusFor(item);
      if (status !== undefined && status.state === STATE_NEEDS_APPROVAL) {
        targets.push(item.name);
      }
      return targets;
    }
    if (item.kind !== KIND_PACK) {
      return targets;
    }
    for (let i = 0; i < item.items.length; i += 1) {
      const childName = item.items[i];
      if (targets.indexOf(childName) >= 0) {
        continue;
      }
      const child = this.itemByName(childName);
      if (child === undefined) {
        continue;
      }
      if (child.kind !== KIND_MCP || child.transport !== TRANSPORT_STDIO) {
        continue;
      }
      const status = this.statusFor(child);
      if (!child.approved || (status !== undefined && status.state === STATE_NEEDS_APPROVAL)) {
        targets.push(child.name);
      }
    }
    return targets;
  }

  private statusText(item: CapabilityItem): string {
    const status = this.statusFor(item);
    if (status === undefined) {
      return '未知';
    }
    if (status.state === 'ready') {
      return '就绪';
    }
    if (status.state === STATE_NEEDS_APPROVAL) {
      return '需要批准';
    }
    if (status.state === 'error') {
      return '连接失败：' + status.error;
    }
    return '连接中…';
  }

  private detail(item: CapabilityItem): string {
    if (item.kind === KIND_PACK) {
      if (item.items.length === 0) {
        return '组合：无成员';
      }
      return '组合：' + item.items.join(', ');
    }
    if (item.kind === KIND_MCP) {
      return item.transport === TRANSPORT_STDIO ? '本地命令' : 'HTTP 服务';
    }
    if (item.kind === KIND_SKILL) {
      return '技能';
    }
    return '';
  }

  private statusLine(item: CapabilityItem): string {
    const detail = this.detail(item);
    const status = this.statusText(item);
    if (detail.length === 0) {
      return status;
    }
    return detail + ' · ' + status;
  }

  private library(): string[] {
    const list = this.items();
    const names: string[] = [];
    for (let i = 0; i < list.length; i += 1) {
      names.push(list[i].name);
    }
    return names;
  }

  private toggleOpen(item: CapabilityItem): void {
    if (this.openName === item.name) {
      this.openName = '';
    } else {
      this.openName = item.name;
    }
  }

  private kindOptions(): SegOption[] {
    return [new SegOption(KIND_MCP, 'MCP'), new SegOption(KIND_SKILL, 'Skill'), new SegOption(KIND_PACK, '组合')];
  }

  private transportOptions(): SegOption[] {
    return [new SegOption(TRANSPORT_STDIO, '本地命令'), new SegOption(TRANSPORT_HTTP, 'HTTP 服务')];
  }

  private startNew(): void {
    this.editing = true;
    this.editingOriginal = '';
    this.draftName = '';
    this.draftKind = KIND_MCP;
    this.draftDescription = '';
    this.draftTransport = TRANSPORT_STDIO;
    this.draftCommand = '';
    this.draftArgs = '';
    this.draftEnv = '';
    this.draftUrl = '';
    this.draftHeaders = '';
    this.draftContent = '';
    this.draftItems = [];
    this.error = '';
  }

  private startEdit(item: CapabilityItem): void {
    this.editing = true;
    this.editingOriginal = item.name;
    this.draftName = item.name;
    this.draftKind = item.kind.length > 0 ? item.kind : KIND_MCP;
    this.draftDescription = item.description;
    this.draftTransport = item.transport.length > 0 ? item.transport : TRANSPORT_STDIO;
    this.draftCommand = item.command;
    this.draftArgs = item.args.join('\n');
    this.draftEnv = mapText(item.env);
    this.draftUrl = item.url;
    this.draftHeaders = mapText(item.headers);
    this.draftContent = item.content;
    const items: string[] = [];
    for (let i = 0; i < item.items.length; i += 1) {
      items.push(item.items[i]);
    }
    this.draftItems = items;
    this.error = '';
  }

  private cancelEdit(): void {
    this.editing = false;
    this.editingOriginal = '';
    this.error = '';
  }

  private toggleDraftItem(name: string): void {
    const next: string[] = [];
    let removed = false;
    for (let i = 0; i < this.draftItems.length; i += 1) {
      if (this.draftItems[i] === name) {
        removed = true;
      } else {
        next.push(this.draftItems[i]);
      }
    }
    if (!removed) {
      next.push(name);
    }
    this.draftItems = next;
  }

  /** `{}` = 空表；`undefined` = 不是 JSON 对象（调用方要报错并中止）。 */
  private mapFromText(text: string): Object | undefined {
    const trimmed = text.trim();
    if (trimmed.length === 0) {
      return new Object();
    }
    try {
      const parsed = JSON.parse(trimmed) as Object;
      if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
        return undefined;
      }
      return parsed;
    } catch (error) {
      return undefined;
    }
  }

  private async save(): Promise<void> {
    const name = this.draftName.trim();
    if (name.length === 0) {
      return;
    }
    const params = new CapabilitySaveParams();
    params.name = name;
    params.kind = this.draftKind;
    params.description = this.draftDescription;
    if (this.editingOriginal.length > 0) {
      params.originalName = this.editingOriginal;
    }
    if (this.draftKind === KIND_MCP && this.draftTransport === TRANSPORT_STDIO) {
      params.transport = TRANSPORT_STDIO;
      params.command = this.draftCommand.trim();
      params.args = splitLines(this.draftArgs);
      const env = this.mapFromText(this.draftEnv);
      if (env === undefined) {
        this.error = '环境变量必须是 JSON 对象。';
        return;
      }
      params.env = env;
    } else if (this.draftKind === KIND_MCP) {
      params.transport = TRANSPORT_HTTP;
      params.url = this.draftUrl.trim();
      const headers = this.mapFromText(this.draftHeaders);
      if (headers === undefined) {
        this.error = '请求头必须是 JSON 对象。';
        return;
      }
      params.headers = headers;
    } else if (this.draftKind === KIND_SKILL) {
      params.content = this.draftContent;
    } else {
      params.items = this.draftItems;
    }

    try {
      await this.store.mgmt.capabilitySave(params);
      this.error = '';
      this.editing = false;
      this.editingOriginal = '';
      this.openName = '';
    } catch (failure) {
      this.reportError(failure);
    }
  }

  private async approveAll(item: CapabilityItem): Promise<void> {
    const names = this.approvable(item);
    if (names.length === 0) {
      return;
    }
    try {
      for (let i = 0; i < names.length; i += 1) {
        await this.store.mgmt.capabilityApprove(names[i]);
      }
      this.error = '';
    } catch (failure) {
      this.reportError(failure);
    }
  }

  private async remove(name: string): Promise<void> {
    try {
      await this.store.mgmt.capabilityDelete(name);
      this.error = '';
      this.openName = '';
    } catch (failure) {
      this.reportError(failure);
    }
  }

  private reportError(failure: Object): void {
    const record = failure as Record<string, Object>;
    const code = record['code'];
    if (typeof code === 'string' && (code as string) === 'unlock/canceled') {
      return;
    }
    const message = record['message'];
    if (typeof message === 'string' && (message as string).length > 0) {
      this.error = message as string;
      return;
    }
    if (failure instanceof Error) {
      this.error = failure.message;
      return;
    }
    this.error = '操作失败';
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({
          title: '能力', onBack: () => {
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

            MgmtSectionTitle({ label: '能力' })
            MgmtCard() {
              Column() {
                if (this.items().length === 0) {
                  MgmtRow({ label: '先保存一个 MCP 服务器或技能', hint: '在下方「添加能力」里新建' })
                }

                ForEach(this.items(), (item: CapabilityItem, index: number) => {
                  Column() {
                    if (index > 0) {
                      MgmtDivider()
                    }
                    MgmtRow({
                      label: item.name,
                      hint: this.statusLine(item),
                      showChevron: true,
                      onTap: () => {
                        this.toggleOpen(item);
                      }
                    })

                    if (this.openName === item.name) {
                      Column() {
                        if (item.description.length > 0) {
                          Text(item.description)
                            .fontSize(FontSize.caption)
                            .fontColor(this.app.colors().ink2)
                            .width('100%')
                            .padding({ left: Space.lg, right: Space.lg, top: Space.sm })
                        }

                        if (item.content.length > 0) {
                          Scroll() {
                            Text(item.content)
                              .fontSize(FontSize.caption)
                              .fontColor(this.app.colors().ink2)
                              .width('100%')
                          }
                          .width('100%')
                          .height(140)
                          .padding({ left: Space.lg, right: Space.lg, top: Space.sm })
                          .scrollBar(BarState.Auto)
                        }

                        if (item.command.length > 0) {
                          Text(item.command + ' ' + item.args.join(' '))
                            .fontSize(FontSize.caption)
                            .fontColor(this.app.colors().ink2)
                            .width('100%')
                            .padding({ left: Space.lg, right: Space.lg, top: Space.sm })
                        }
                        if (item.url.length > 0) {
                          Text(item.url)
                            .fontSize(FontSize.caption)
                            .fontColor(this.app.colors().ink2)
                            .width('100%')
                            .padding({ left: Space.lg, right: Space.lg, top: Space.sm })
                        }

                        Row() {
                          Blank()
                          Text('编辑')
                            .fontSize(FontSize.body)
                            .fontColor(this.app.colors().ink2)
                            .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
                            .onClick(() => {
                              this.startEdit(item);
                            })
                          if (this.approvable(item).length > 0) {
                            Text('批准')
                              .fontSize(FontSize.body)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(this.app.colors().accent)
                              .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
                              .onClick(() => {
                                this.approveAll(item);
                              })
                          }
                        }
                        .width('100%')
                        .padding({ right: Space.sm })

                        MgmtDangerRow({
                          label: '删除「' + item.name + '」', onConfirm: () => {
                            this.remove(item.name);
                          }
                        })
                      }
                      .width('100%')
                      .alignItems(HorizontalAlign.Start)
                      .border({ width: { top: 0.5 }, color: { top: this.app.colors().line } })
                    }
                  }
                  .width('100%')
                }, (item: CapabilityItem) => item.name)
              }
              .width('100%')
            }

            // ------------------------------------------------ 新增 / 编辑表单
            if (!this.editing) {
              Column() {
                MgmtCard() {
                  Column() {
                    MgmtRow({
                      label: '添加能力', showChevron: true, onTap: () => {
                        this.startNew();
                      }
                    })
                  }
                  .width('100%')
                }
              }
              .width('100%')
              .margin({ top: Space.md })
            } else {
              MgmtSectionTitle({ label: this.editingOriginal.length > 0 ? '编辑能力' : '添加能力' })
              MgmtCard() {
                Column() {
                  if (this.editingOriginal.length > 0) {
                    MgmtRow({ label: '名称', value: this.editingOriginal })
                    MgmtDivider()
                    MgmtRow({ label: '类型', value: this.draftKind })
                  } else {
                    MgmtField({
                      label: '名称', value: this.draftName, placeholder: 'capability-name',
                      onSave: (next: string) => {
                        this.draftName = next;
                      }
                    })
                    MgmtDivider()
                    MgmtSegmented({
                      options: this.kindOptions(),
                      value: this.draftKind,
                      onPick: (id: string) => {
                        this.draftKind = id;
                      }
                    })
                  }

                  MgmtDivider()
                  MgmtField({
                    label: '描述', value: this.draftDescription, placeholder: '给 Bot 看的用途说明',
                    onSave: (next: string) => {
                      this.draftDescription = next;
                    }
                  })

                  if (this.draftKind === KIND_MCP) {
                    MgmtDivider()
                    MgmtSegmented({
                      options: this.transportOptions(),
                      value: this.draftTransport,
                      onPick: (id: string) => {
                        this.draftTransport = id;
                      }
                    })

                    if (this.draftTransport === TRANSPORT_STDIO) {
                      MgmtField({
                        label: '命令', value: this.draftCommand, placeholder: 'npx',
                        onSave: (next: string) => {
                          this.draftCommand = next;
                        }
                      })
                      MgmtField({
                        label: '参数（每行一个）', value: this.draftArgs, placeholder: '-y\n@modelcontextprotocol/server-filesystem',
                        multiline: true,
                        onSave: (next: string) => {
                          this.draftArgs = next;
                        }
                      })
                      MgmtField({
                        label: '环境变量（JSON）', value: this.draftEnv, placeholder: '{"API_KEY": "$DSH_SECRET_MY_KEY"}',
                        multiline: true,
                        onSave: (next: string) => {
                          this.draftEnv = next;
                        }
                      })
                    } else {
                      MgmtField({
                        label: 'URL', value: this.draftUrl, placeholder: 'https://example.com/mcp',
                        onSave: (next: string) => {
                          this.draftUrl = next;
                        }
                      })
                      MgmtField({
                        label: '请求头（JSON）', value: this.draftHeaders, placeholder: '{"API_KEY": "$DSH_SECRET_MY_KEY"}',
                        multiline: true,
                        onSave: (next: string) => {
                          this.draftHeaders = next;
                        }
                      })
                    }
                  } else if (this.draftKind === KIND_SKILL) {
                    MgmtDivider()
                    MgmtField({
                      label: '技能说明', value: this.draftContent, placeholder: '技能给 Bot 的指令',
                      multiline: true,
                      onSave: (next: string) => {
                        this.draftContent = next;
                      }
                    })
                  } else {
                    MgmtDivider()
                    if (this.library().length === 0) {
                      Text('先保存一个 MCP 服务器或技能，才能组成组合。')
                        .fontSize(FontSize.caption)
                        .fontColor(this.app.colors().ink2)
                        .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
                    } else {
                      Column() {
                        ForEach(this.library(), (name: string) => {
                          Row() {
                            Text(this.draftItems.indexOf(name) >= 0 ? '✓' : '○')
                              .fontSize(FontSize.body)
                              .fontColor(this.draftItems.indexOf(name) >= 0 ? this.app.colors().accent : this.app.colors().ink2)
                              .width(24)
                            Text(name)
                              .fontSize(FontSize.body)
                              .fontColor(this.app.colors().ink)
                              .layoutWeight(1)
                          }
                          .width('100%')
                          .constraintSize({ minHeight: 44 })
                          .onClick(() => {
                            this.toggleDraftItem(name);
                          })
                        }, (name: string) => name)
                      }
                      .width('100%')
                      .alignItems(HorizontalAlign.Start)
                      .padding({ left: Space.lg, right: Space.lg, top: Space.xs, bottom: Space.sm })
                    }
                  }

                  MgmtDivider()
                  Row() {
                    Blank()
                    Text('取消')
                      .fontSize(FontSize.body)
                      .fontColor(this.app.colors().ink2)
                      .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
                      .onClick(() => {
                        this.cancelEdit();
                      })
                    Text(this.editingOriginal.length > 0 ? '保存修改' : '添加能力')
                      .fontSize(FontSize.body)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.draftName.trim().length > 0 ? this.app.colors().accent : this.app.colors().sub)
                      .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
                      .onClick(() => {
                        if (this.draftName.trim().length > 0) {
                          this.save();
                        }
                      })
                  }
                  .width('100%')
                  .padding({ right: Space.sm })
                }
                .width('100%')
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
    .title('能力')
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
    })
  }
}

@Builder
export function SetCapabilitiesBuilder(name: string, param: Object) {
  CapabilitiesPage()
}
