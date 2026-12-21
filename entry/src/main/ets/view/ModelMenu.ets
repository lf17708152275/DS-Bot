// 模型菜单（1:1 对齐 RN v0.4.14 `mobile/src/screens/model-menu.tsx` 的 body）。
//
// 结构：Models / Local agents 两页签 · 搜索 · 可折叠分组 · 本机 agent 标识（登录点 + 刷新）·
// 思考档位选择 · 只读置灰。纯逻辑全部来自 `data/ModelPicker.ets`；这里只做渲染与接线。
// 写操作走 `store.mgmt.updateBot`（model / effort），本机 agent 走 `store.teamClient`。

import { AppState } from '../common/AppState';
import { TeamStore } from '../data/TeamStore';
import { Bot, EffortChoice, LocalAgentModel, ModelRef } from '../data/Models';
import { ApiError } from '../data/api/Rpc';
import {
  currentGroupId, effortStops, EffortStop, filterLocalAgents, filterModelGroups, groupModels,
  GroupOpenInput, groupOpen, isLocalRoute, LocalAgentEntry, LocalAgentGroup,
  mergeLocalAgents, ModelGroup, ModelItem, modelNameOf, normalizeLocalAgents,
  ReasonItem, Reasoning, routeOf, toggledGroup
} from '../data/ModelPicker';
import { FontSize, Palette, Radius, Space } from '../common/Theme';
import { MgmtSegmented, SegOption } from './MgmtUI';
import { EffortBarView } from './EffortBar';
import { IconChevronRight } from './Icons';

const MENU_TABS: SegOption[] = [new SegOption('models', '模型'), new SegOption('local', '本地 Agent')];

function lastSegment(ref: string): string {
  const slash = ref.lastIndexOf('/');
  return slash >= 0 ? ref.substring(slash + 1) : ref;
}

@ComponentV2
export struct ModelMenu {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Param botId: string = '';
  @Param readOnly: boolean = false;
  /** 「模型和服务商…」跳转（RN `onManage`）；给了才显示底部门（ChatPage 的失败卡入口不传）。 */
  @Param hasManage: boolean = false;
  @Event onManage: () => void = () => undefined;
  @Event onClose: () => void = () => undefined;

  @Local tab: string = 'models';
  @Local query: string = '';
  @Local manualProviders: Record<string, boolean> = {};
  @Local manualAgents: Record<string, boolean> = {};
  @Local agents: LocalAgentEntry[] = [];
  @Local agentsKnown: boolean = false;
  @Local scanning: boolean = false;
  @Local extraModels: ModelItem[] = [];
  @Local efforts: EffortChoice[] = [];
  @Local defaultEffortId: string = '';
  @Local busy: boolean = false;
  @Local errorText: string = '';
  @Local loadedRoutes: string[] = [];
  /** 思考强度保存失败计数 → 滑杆预览打回当前值（RN `effortReset`）。 */
  @Local effortReset: number = 0;

  aboutToAppear(): void {
    this.loadEfforts();
    this.loadLocalAgents();
  }

  private colors(): Palette {
    return this.app.colors();
  }

  private bot(): Bot | undefined {
    const team = this.store.team;
    if (team === undefined) {
      return undefined;
    }
    for (let i = 0; i < team.bots.length; i += 1) {
      if (team.bots[i].id === this.botId) {
        return team.bots[i];
      }
    }
    return undefined;
  }

  private botOrEmpty(): Bot {
    const b = this.bot();
    return b === undefined ? new Bot() : b;
  }

  private currentRef(): string {
    const b = this.bot();
    if (b === undefined) {
      return '';
    }
    return b.model.length > 0 ? b.model : b.appliedModel;
  }

  private currentEngine(): string {
    const ref = this.currentRef();
    return isLocalRoute(ref) ? routeOf(ref) : '';
  }

  /** `state.models` → `ModelItem[]`（`ModelRef` 没有 id/efforts，按 ref 段补齐）。 */
  private rosterModels(): ModelItem[] {
    const team = this.store.team;
    const out: ModelItem[] = [];
    if (team !== undefined && team.models !== undefined) {
      const list: ModelRef[] = team.models;
      for (let i = 0; i < list.length; i += 1) {
        const item = new ModelItem();
        item.ref = list[i].ref;
        item.name = list[i].name;
        item.id = lastSegment(list[i].ref);
        item.provider = list[i].provider.length > 0 ? list[i].provider : routeOf(list[i].ref);
        item.providerName = list[i].providerName;
        out.push(item);
      }
    }
    for (let i = 0; i < this.extraModels.length; i += 1) {
      out.push(this.extraModels[i]);
    }
    return out;
  }

  private async loadEfforts(): Promise<void> {
    const ref = this.currentRef();
    if (ref.length === 0) {
      this.efforts = [];
      this.defaultEffortId = '';
      return;
    }
    try {
      const view = await this.store.mgmt.efforts(ref);
      this.efforts = view.efforts;
      this.defaultEffortId = view.defaultEffort;
    } catch (err) {
      this.efforts = [];
      this.defaultEffortId = '';
    }
  }

  private async loadLocalAgents(): Promise<void> {
    this.scanning = true;
    try {
      const view = await this.store.teamClient.localAgents();
      this.agents = normalizeLocalAgents(view);
      this.agentsKnown = true;
      this.scanning = false;
      await this.probeAgentModels();
    } catch (err) {
      this.agents = [];
      this.agentsKnown = true;
      this.scanning = false;
    }
  }

  /** 为每个本机 agent 拉一次模型（对齐 RN `readAgentModels`），并入 roster。 */
  private async probeAgentModels(): Promise<void> {
    for (let i = 0; i < this.agents.length; i += 1) {
      const route = this.agents[i].route;
      if (this.loadedRoutes.indexOf(route) >= 0) {
        continue;
      }
      this.loadedRoutes.push(route);
      try {
        const models = await this.store.teamClient.localAgentModels(route);
        this.absorb(models.route.length > 0 ? models.route : route, models.models);
      } catch (err) {
        // 端点不支持 → 忽略（等价空列表）。
      }
    }
  }

  private absorb(route: string, models: LocalAgentModel[]): void {
    const next: ModelItem[] = this.extraModels.slice(0);
    for (let i = 0; i < models.length; i += 1) {
      const item = new ModelItem();
      item.ref = models[i].ref;
      item.name = models[i].name;
      item.id = models[i].id.length > 0 ? models[i].id : lastSegment(models[i].ref);
      item.provider = models[i].provider.length > 0 ? models[i].provider : (route.length > 0 ? route : routeOf(models[i].ref));
      item.providerName = models[i].providerName;
      item.needsKey = models[i].needsKey;
      next.push(item);
    }
    this.extraModels = next;
  }

  private async refreshLocal(): Promise<void> {
    if (this.scanning) {
      return;
    }
    this.scanning = true;
    this.errorText = '';
    try {
      const view = await this.store.teamClient.localAgentRefresh('');
      this.agents = normalizeLocalAgents(view);
      this.agentsKnown = true;
      this.loadedRoutes = [];
      await this.probeAgentModels();
      this.store.refresh();
    } catch (err) {
      this.errorText = this.errorOf(err);
    } finally {
      this.scanning = false;
    }
  }

  private errorOf(err: Object): string {
    if (err instanceof ApiError) {
      const code = (err as ApiError).code;
      if (code === 'unlock/canceled') {
        return '';
      }
      return code.length > 0 ? code : '操作失败';
    }
    if (err instanceof Error) {
      return (err as Error).message;
    }
    return '操作失败';
  }

  // ------------------------------------------------------------ 写操作

  private async pickModel(ref: string): Promise<void> {
    if (this.readOnly || this.busy || ref.length === 0) {
      return;
    }
    const current = this.currentRef();
    if (ref === current && this.botOrEmpty().model.length > 0) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      await this.store.mgmt.updateBot(this.botId, { model: ref });
      this.store.refresh();
      await this.loadEfforts();
      this.onClose();
    } catch (err) {
      this.errorText = this.errorOf(err);
    } finally {
      this.busy = false;
    }
  }

  private async pickEffort(stopId: string): Promise<void> {
    if (this.readOnly || this.busy) {
      return;
    }
    const b = this.bot();
    if (b === undefined) {
      return;
    }
    const toDefault = stopId.length === 0;
    if (toDefault && b.effort.length === 0) {
      return;
    }
    if (!toDefault && b.effort === stopId) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      await this.store.mgmt.updateBot(this.botId, { effort: toDefault ? null : stopId });
      this.store.refresh();
    } catch (err) {
      this.errorText = this.errorOf(err);
      // 思考强度滑杆的预览打回当前值（RN `setEffortReset(n => n + 1)`）。
      this.effortReset += 1;
    } finally {
      this.busy = false;
    }
  }

  // ------------------------------------------------------------ 视图

  private providerOpen(group: ModelGroup, index: number): boolean {
    const input = new GroupOpenInput();
    input.id = group.id;
    input.index = index;
    const currentId = this.currentGroupIdOf();
    input.currentId = currentId.length === 0 ? undefined : currentId;
    input.filtering = this.query.trim().length > 0;
    input.manual = this.manualProviders;
    return groupOpen(input);
  }

  private currentGroupIdOf(): string {
    const got = currentGroupId(groupModels(this.rosterModels()), this.currentRef());
    return got === undefined ? '' : got;
  }

  private agentOpen(route: string): boolean {
    const manual = this.manualAgents[route];
    if (manual !== undefined) {
      return manual;
    }
    if (this.query.trim().length > 0) {
      return true;
    }
    const engine = this.currentEngine();
    if (engine.length > 0) {
      return route === engine;
    }
    return this.localGroups().length === 1;
  }

  private localGroups(): LocalAgentGroup[] {
    const roster = this.rosterModels();
    const merged = mergeLocalAgents(this.agents, roster, this.currentEngine().length === 0 ? undefined : this.currentEngine());
    return filterLocalAgents(merged, roster, this.query);
  }

  private reasoningOf(): Reasoning {
    const reasoning = new Reasoning();
    for (let i = 0; i < this.efforts.length; i += 1) {
      const item = new ReasonItem();
      item.id = this.efforts[i].id;
      item.name = this.efforts[i].name;
      reasoning.efforts.push(item);
    }
    reasoning.defaultEffort = this.defaultEffortId;
    return reasoning;
  }

  @Builder
  closeButton() {
    Text('完成')
      .fontSize(FontSize.body)
      .fontColor(this.readOnly ? this.colors().ink2 : this.colors().accent)
      .width(56)
      .height(44)
      .textAlign(TextAlign.Center)
      .accessibilityText('关闭模型菜单')
      .onClick(() => this.onClose())
  }

  @Builder
  modelRow(model: ModelItem, current: string) {
    Row({ space: Space.sm }) {
      Text(modelNameOf(model))
        .fontSize(FontSize.body)
        .fontColor(this.colors().ink)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (model.ref === current) {
        Text('✓')
          .fontSize(14)
          .fontColor(this.colors().accent)
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 44 })
    .padding({ left: Space.lg, right: Space.lg })
    .backgroundColor(model.ref === current ? this.colors().hover : '#00000000')
    .opacity(this.readOnly ? 0.45 : 1)
    .onClick(() => {
      if (!this.readOnly) {
        this.pickModel(model.ref);
      }
    })
  }

  @Builder
  modelsTab() {
    ForEach(filterModelGroups(this.rosterModels(), this.query), (group: ModelGroup, index: number) => {
      Column() {
        Row() {
          Text(group.label)
            .fontSize(FontSize.caption)
            .fontColor(this.colors().ink2)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.providerOpen(group, index) ? '▾' : '▸')
            .fontSize(FontSize.caption)
            .fontColor(this.colors().ink2)
        }
        .width('100%')
        .constraintSize({ minHeight: 40 })
        .padding({ left: Space.lg, right: Space.lg, top: Space.sm })
        .onClick(() => {
          if (this.query.trim().length > 0) {
            return;
          }
          this.manualProviders = toggledGroup(this.manualProviders, group.id, this.providerOpen(group, index));
        })
        if (this.providerOpen(group, index)) {
          ForEach(group.models, (model: ModelItem) => {
            this.modelRow(model, this.currentRef())
          }, (model: ModelItem) => 'mm:' + group.id + ':' + model.ref)
        }
      }
      .width('100%')
    }, (group: ModelGroup) => 'mmg:' + group.id)
    if (filterModelGroups(this.rosterModels(), this.query).length === 0) {
      Text('没有模型')
        .fontSize(FontSize.caption)
        .fontColor(this.colors().ink2)
        .width('100%')
        .padding({ left: Space.lg, right: Space.lg, top: Space.md, bottom: Space.md })
    }
  }

  private agentDot(agent: LocalAgentEntry): string {
    if (agent.hasSignedIn && agent.signedIn === true) {
      return this.colors().ok;
    }
    if (agent.hasSignedIn && agent.signedIn === false) {
      return this.colors().xiang;
    }
    return this.colors().ink2;
  }

  @Builder
  localAgentRow(group: LocalAgentGroup) {
    Column() {
      Row({ space: Space.sm }) {
        Column()
          .width(8)
          .height(8)
          .borderRadius(4)
          .backgroundColor(this.agentDot(group.agent))
        Text(group.agent.name)
          .fontSize(FontSize.body)
          .fontColor(this.colors().ink)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (group.agent.hasSignedIn && group.agent.signedIn === false) {
          Text('未登录')
            .fontSize(11)
            .fontColor(this.colors().xiang)
        }
        Text(this.agentOpen(group.agent.route) ? '▾' : '▸')
          .fontSize(FontSize.caption)
          .fontColor(this.colors().ink2)
      }
      .width('100%')
      .constraintSize({ minHeight: 44 })
      .padding({ left: Space.lg, right: Space.lg, top: Space.sm })
      .opacity(this.readOnly ? 0.45 : 1)
      .onClick(() => {
        if (this.query.trim().length > 0) {
          return;
        }
        this.manualAgents = toggledGroup(this.manualAgents, group.agent.route, this.agentOpen(group.agent.route));
      })
      if (this.agentOpen(group.agent.route)) {
        ForEach(group.models, (model: ModelItem) => {
          this.modelRow(model, this.currentRef())
        }, (model: ModelItem) => 'lmm:' + group.agent.route + ':' + model.ref)
      }
    }
    .width('100%')
  }

  @Builder
  localTab() {
    if (!this.agentsKnown) {
      Text('正在查找 Agent CLI…')
        .fontSize(FontSize.caption)
        .fontColor(this.colors().ink2)
        .width('100%')
        .padding({ left: Space.lg, right: Space.lg, top: Space.md })
    } else if (this.localGroups().length === 0) {
      Column({ space: Space.sm }) {
        Text('没有找到 Agent CLI')
          .fontSize(FontSize.caption)
          .fontColor(this.colors().ink2)
        Row() {
          Text(this.scanning ? '刷新中…' : '刷新')
            .fontSize(FontSize.small)
            .fontColor(this.colors().ink)
        }
        .constraintSize({ minHeight: 40 })
        .padding({ left: 16, right: 16 })
        .borderRadius(20)
        .backgroundColor(this.colors().hover)
        .onClick(() => {
          if (!this.readOnly) {
            this.refreshLocal();
          }
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({ top: Space.lg, bottom: Space.md })
    } else {
      ForEach(this.localGroups(), (group: LocalAgentGroup) => {
        this.localAgentRow(group)
      }, (group: LocalAgentGroup) => 'la:' + group.agent.route)
      Row() {
        Text('刷新')
          .fontSize(FontSize.body)
          .fontColor(this.colors().ink2)
          .layoutWeight(1)
        if (this.scanning) {
          LoadingProgress().width(16).height(16).color(this.colors().ink2)
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .padding({ left: Space.lg, right: Space.lg })
      .opacity(this.readOnly ? 0.45 : 1)
      .onClick(() => {
        if (!this.readOnly) {
          this.refreshLocal();
        }
      })
    }
  }

  @Builder
  effortSection() {
    if (effortStops(this.reasoningOf()).length > 0) {
      Column() {
        EffortBarView({ app: this.app, reasoning: this.reasoningOf(),
          currentEffort: this.botOrEmpty().effort,
          readOnly: this.readOnly, resetToken: this.effortReset,
          onPick: (id: string): void => {
            this.pickEffort(id);
          } })
      }
      .width('100%')
    }
  }

  build() {
    Column() {
      Row() {
        Text('模型')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().ink)
          .layoutWeight(1)
        this.closeButton()
      }
      .width('100%')
      .height(52)
      .padding({ left: Space.lg, right: Space.sm })

      MgmtSegmented({ app: this.app, options: MENU_TABS, value: this.tab,
        onPick: (id: string) => {
          this.tab = id;
        } })

      if ((this.tab === 'local' ? this.agents.length > 0 : this.rosterModels().length > 0)) {
        TextInput({ text: this.query, placeholder: this.tab === 'local' ? '搜索本地 Agent' : '搜索模型' })
          .fontSize(FontSize.body)
          .fontColor(this.colors().ink)
          .placeholderColor(this.colors().sub)
          .backgroundColor(this.colors().hover)
          .borderRadius(10)
          .height(40)
          .margin({ left: Space.lg, right: Space.lg, top: Space.xs, bottom: Space.xs })
          .onChange((next: string) => {
            this.query = next;
          })
      }

      if (this.errorText.length > 0) {
        Text(this.errorText)
          .fontSize(FontSize.caption)
          .fontColor(this.colors().danger)
          .width('100%')
          .padding({ left: Space.lg, right: Space.lg, top: Space.xs })
      }

      Scroll() {
        Column() {
          if (this.tab === 'local') {
            this.localTab()
          } else {
            this.modelsTab()
          }
          this.effortSection()
          Column().height(24)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)

      // v0.4.15（RN sheet 底部的 onManage 行）：跳转「模型与服务商」管理页。
      if (this.hasManage && this.tab === 'models') {
        Row() {
          Text('模型和服务商…')
            .fontSize(FontSize.body)
            .fontColor(this.colors().ink)
            .layoutWeight(1)
          IconChevronRight({ markSize: 20, color: this.colors().sub })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .constraintSize({ minHeight: 48 })
        .padding({ left: Space.lg, right: Space.lg })
        .border({ width: 0.5, color: this.colors().line })
        .accessibilityText('模型和服务商')
        .onClick(() => {
          this.onManage();
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors().bg)
  }
}
