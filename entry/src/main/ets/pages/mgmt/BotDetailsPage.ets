// 成员详情页 —— RN `mobile/src/screens/manage.tsx:214-285` 的 `BotDetails` 重写。
//
// 这是「重写」不是转译：RN 用 ScrollView + 一组 DetailTitle/Pressable 拼的桌面端详情抽屉，
// 这里换成 ArkUI 声明式结构（Column + Scroll + MgmtUI 卡片），区块顺序与语义保持一致。
//
// 端点：`update-bot` / `set-main` / `bot-capability` / `delete-bot` / `memory-view` /
// `usage-summary` / `schedules` / `efforts`（全部走 `store.mgmt.*`，见 data/api/MgmtApi.ets）。
//
// 与 RN 的已知差异（详见 docs/migration/06-batch2-bots.md）：
//   1. `team.permissions.options` 未进鸿蒙侧 TeamState → 权限预设改用 DSH 的三个固定预设；
//   2. `run-stats` 的 `tokenUsage` 未进 `RunStats` → 用量行改读 `usage-summary` 的当日合计；
//   3. `bot-capability` 的能力库来自 `team.capabilities`；状态来自 `capabilityStatusesByBot`；
//   4. 模型选择用页内展开面板代替 RN 的底部 Sheet（ArkUI 侧没有跨页 Sheet 容器）；
//   5. 思考档位用分段控件代替 RN 的滑杆：模型没点名默认档时段首多一档「默认」，
//      选它发 `effort: null`（`roster.js:954` 的判空是 `null || ''`，发空串不算回默认）。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { ApiError } from '../../data/api/Rpc';
import {
  Bot, EffortChoice, EffortsView, MemoryView, ModelRef, SchedulesView,
  UsageSummary, UsageTotals
} from '../../data/Models';
import { FontSize, Palette, Radius, Space } from '../../common/Theme';
import { AvatarView, storedShape, storedColor } from '../../view/Avatar';
import { lookColor, lookShape } from '../../common/Characters';
import { botMarkState } from '../../data/WorkMarks';
import {
  MgmtCard, MgmtDivider, MgmtRow, MgmtSectionTitle, MgmtSegmented, SegOption
} from '../../view/MgmtUI';

/** 路由参数（ADR-5 的 `BotRouteParam{botId}`）。放本页避免为一个参数改 data 层。 */
export class BotRouteParam {
  botId: string = '';
}

/** `Memory` 路由参数（RN `manage.tsx:274`：`{ id, name, group }`）。 */
export class MemoryRouteParam {
  id: string = '';
  name: string = '';
  group: boolean = false;
}

/** `BotUsage` 路由参数（RN `manage.tsx:276`：`{ botId, name, sessionId }`）。 */
export class BotUsageRouteParam {
  botId: string = '';
  name: string = '';
  sessionId: string = '';
}

/** `Schedules` 路由参数（RN `manage.tsx:278`，字段同上）。 */
export class ScheduleRouteParam {
  botId: string = '';
  name: string = '';
  sessionId: string = '';
}

/**
 * `Folder` 路由参数（RN `manage.tsx:263`：`{ current, onPick, botId }`，群侧用 `roomId`）。
 * 是否回填由 `FolderPage` 的 `onPick` 决定（命中 `bot`/`room`/`team` 即选择模式）；
 * `mode` 在该页可省略，这里仍显式给 `pick`，避免与「裸 id 兜底」的读法歧义。
 */
export class FolderRouteParam {
  current: string = '';
  mode: string = 'pick';
  onPick: string = 'bot';
  botId: string = '';
  roomId: string = '';
}

/** `BotBrowser` 路由参数（RN `manage.tsx:253` 传整个 bot，这里只传 id，由页面自己查）。 */
export class BotBrowserRouteParam {
  botId: string = '';
}

/** DSH 的三个权限预设（RN `PRESET_LABELS`，`team.permissions.options` 未进 state）。 */
const PERMISSION_OPTIONS: SegOption[] = [
  new SegOption('read-only', '只读'),
  new SegOption('workspace-write', '工作区'),
  new SegOption('danger-full-access', '完全访问')
];

/** 模型分组的展示单元。 */
class ModelGroup {
  key: string = '';
  label: string = '';
  models: ModelRef[] = [];
}

function refProvider(ref: string): string {
  const cut = ref.indexOf('/');
  return cut > 0 ? ref.substring(0, cut) : ref;
}

function folderNameOf(path: string): string {
  if (path.length === 0) {
    return '';
  }
  let p = path;
  while (p.length > 1 && (p.charAt(p.length - 1) === '/' || p.charAt(p.length - 1) === '\\')) {
    p = p.substring(0, p.length - 1);
  }
  const slash = p.lastIndexOf('/');
  const back = p.lastIndexOf('\\');
  const cut = slash > back ? slash : back;
  const name = cut >= 0 ? p.substring(cut + 1) : p;
  return name.length > 0 ? name : p;
}

function formatTokens(count: number): string {
  if (count >= 1000000) {
    return (count / 1000000).toFixed(1) + 'M';
  }
  if (count >= 1000) {
    return (count / 1000).toFixed(1) + 'K';
  }
  return String(count);
}

@ComponentV2
export struct BotDetailsPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local botId: string = '';
  @Local errorText: string = '';
  @Local busy: boolean = false;
  @Local permissionDraft: string = '';
  @Local memoryLabel: string = '读取中…';
  @Local usageLine: string = '';
  @Local scheduleTitles: string[] = [];
  /** 「没有任务」那行的文案；`available: false` 分四成因，见 `emptyScheduleLabel()`。 */
  @Local scheduleEmptyLabel: string = '还没有计划任务，添加一个';
  @Local modelOpen: boolean = false;
  @Local efforts: EffortChoice[] = [];
  /** 模型自己点名的默认档位（`efforts.defaultEffort`）；空 = 模型没指定，哨兵档顶上。 */
  @Local defaultEffortId: string = '';
  @Local avatarImage: string = '';

  private avatarRef: string = '';

  aboutToAppear(): void {
    this.syncAvatar();
  }

  @Monitor('store.team')
  onTeamChanged(): void {
    const bot = this.botOrUndefined();
    if (bot !== undefined && this.permissionDraft.length > 0 && bot.permission === this.permissionDraft) {
      this.permissionDraft = '';
    }
    this.syncAvatar();
    if (this.modelOpen) {
      this.loadEfforts();
    }
  }

  private colors(): Palette {
    return this.app.colors();
  }

  private botOrUndefined(): Bot | undefined {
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
    const bot = this.botOrUndefined();
    return bot === undefined ? new Bot() : bot;
  }

  private isMain(bot: Bot): boolean {
    if (bot.main === true) {
      return true;
    }
    const team = this.store.team;
    if (team === undefined || team.mainBotIds === undefined) {
      return false;
    }
    return team.mainBotIds.indexOf(bot.id) >= 0;
  }

  private sessionIdOf(bot: Bot): string {
    return bot.sessionId !== undefined ? bot.sessionId : '';
  }

  private syncAvatar(): void {
    const bot = this.botOrUndefined();
    if (bot === undefined || bot.avatar === undefined) {
      this.avatarImage = '';
      return;
    }
    const image = bot.avatar.image;
    if (image !== undefined && image.length > 0) {
      this.avatarImage = image;
      return;
    }
    const ref = bot.avatar.imageRef !== undefined ? bot.avatar.imageRef : '';
    if (ref.length === 0 || ref === this.avatarRef) {
      return;
    }
    this.avatarRef = ref;
    this.store.fetchAvatar(bot.id, false, ref).then((data: string | undefined) => {
      if (data !== undefined && data.length > 0) {
        this.avatarImage = data;
      }
    }).catch(() => undefined);
  }

  /** 一次写操作：busy 期间拒绝重入，失败给可见文案，`unlock/canceled` 视为用户取消。 */
  private async runWrite(work: () => Promise<void>): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      await work();
      this.errorText = '';
    } catch (err) {
      const code = err instanceof ApiError ? (err as ApiError).code : '';
      if (code === 'unlock/canceled') {
        return;
      }
      const message = err instanceof Error ? (err as Error).message : '';
      if (message.length > 0) {
        this.errorText = message;
      } else if (code.length > 0) {
        this.errorText = code;
      } else {
        this.errorText = '操作失败，请稍后再试';
      }
    } finally {
      this.busy = false;
    }
  }

  // ------------------------------------------------------------ 摘要数据

  private async loadSummaries(): Promise<void> {
    const bot = this.botOrUndefined();
    if (bot === undefined) {
      return;
    }
    const botId = bot.id;
    try {
      // `store.mgmt.memoryView` 已返回解析好的 `MemoryView`（内部调 `parseMemoryView`）。
      // **不要再包一层 parse**：`sizes`/`limits`/`keys` 是 `Map`，二次 parse 的
      // `readNumMap`/`readStrMap` 走 `Object.keys` 拿不到 Map 的键，会静默变成空 map。
      const view: MemoryView = await this.store.mgmt.memoryView(botId, '');
      const count = view.entries.length;
      if (this.botId !== botId) {
        return;
      }
      if (count === 0) {
        this.memoryLabel = '还没有保存任何记忆';
      } else {
        this.memoryLabel = String(count) + ' 条记忆';
      }
    } catch (err) {
      if (this.botId === botId) {
        this.memoryLabel = '记忆读取失败';
      }
    }
    try {
      const summary: UsageSummary = await this.store.mgmt.usageSummary(botId);
      const day = summary.day;
      let text = '';
      if (day !== undefined) {
        const totals: UsageTotals = day;
        const input = totals.input + totals.cacheRead + totals.cacheWrite;
        const all = input + totals.output;
        if (all > 0) {
          const hit = input > 0 ? Math.round(totals.cacheRead / input * 100) : 0;
          text = formatTokens(all) + ' tok · 缓存命中 ' + String(hit) + '%';
        }
      }
      if (this.botId === botId) {
        this.usageLine = text;
      }
    } catch (err) {
      if (this.botId === botId) {
        this.usageLine = '';
      }
    }
    try {
      // 同上：`schedules` 已返回 `SchedulesView`，不再二次 parse。
      const view: SchedulesView = await this.store.mgmt.schedules();
      const titles: string[] = [];
      for (let i = 0; i < view.tasks.length; i += 1) {
        const task = view.tasks[i];
        if (task.botId !== botId || task.status !== 'active') {
          continue;
        }
        titles.push(task.title);
      }
      if (this.botId === botId) {
        this.scheduleEmptyLabel = this.emptyScheduleLabel(view);
        this.scheduleTitles = titles;
      }
    } catch (err) {
      if (this.botId === botId) {
        this.scheduleTitles = [];
      }
    }
  }

  /**
   * 本行「没有任务」时说什么。`available: false` 有四种互不相同的原因
   * （`schedules.js:376` / `:413-421`），逐句分开，顺序与 `SchedulesPage.statusHint()` 一致：
   * 需重启（`restartRequired`）> 插件报错（`error`）> 插件被关（`reason:'disabled'`）
   * > 加载中（`pending`）> 兜底。绝不能在有原因时说「还没有计划任务」——那是两句话互相打脸。
   */
  private emptyScheduleLabel(view: SchedulesView): string {
    if (view.restartRequired) {
      return '电脑端刚更新过 DSH，重启后才会恢复';
    }
    if (view.error.length > 0) {
      return '电脑端计划任务插件报错：' + view.error;
    }
    if (view.reason === 'disabled') {
      return '电脑端把「自动化任务」插件关掉了';
    }
    if (view.pending) {
      return '电脑端插件正在加载，稍后再看';
    }
    if (!view.available) {
      return '电脑端的自动化任务插件没打开';
    }
    return '还没有计划任务，添加一个';
  }

  private async loadEfforts(): Promise<void> {
    const bot = this.botOrUndefined();
    if (bot === undefined) {
      return;
    }
    const ref = this.modelRefOf(bot);
    if (ref.length === 0) {
      this.efforts = [];
      this.defaultEffortId = '';
      return;
    }
    try {
      const view: EffortsView = await this.store.mgmt.efforts(ref);
      this.efforts = view.efforts;
      this.defaultEffortId = view.defaultEffort;
    } catch (err) {
      this.efforts = [];
      this.defaultEffortId = '';
    }
  }

  // ------------------------------------------------------------ 模型 / 能力

  private modelRefOf(bot: Bot): string {
    return bot.model.length > 0 ? bot.model : bot.appliedModel;
  }

  private modelNameOf(modelRef: string): string {
    const team = this.store.team;
    if (team !== undefined && team.models !== undefined) {
      for (let i = 0; i < team.models.length; i += 1) {
        if (team.models[i].ref === modelRef) {
          return team.models[i].name;
        }
      }
    }
    const cut = modelRef.indexOf('/');
    return cut >= 0 ? modelRef.substring(cut + 1) : modelRef;
  }

  private modelProviderOf(modelRef: string): string {
    const team = this.store.team;
    if (team !== undefined && team.models !== undefined) {
      for (let i = 0; i < team.models.length; i += 1) {
        const model = team.models[i];
        if (model.ref === modelRef) {
          return model.providerName.length > 0 ? model.providerName : refProvider(modelRef);
        }
      }
    }
    return refProvider(modelRef);
  }

  private modelLabel(bot: Bot): string {
    const modelRef = this.modelRefOf(bot);
    if (modelRef.length === 0) {
      return '未选择模型';
    }
    return this.modelNameOf(modelRef) + ' · ' + this.modelProviderOf(modelRef);
  }

  private effortNameOf(id: string): string {
    for (let i = 0; i < this.efforts.length; i += 1) {
      if (this.efforts[i].id === id) {
        return this.efforts[i].name;
      }
    }
    return id;
  }

  /**
   * 档位行右侧的值（对齐 RN `model-menu.tsx` 的 `effortLabel`）：没选档时说模型默认档；
   * 模型也没点名默认档时说「默认」。
   */
  private effortLabel(bot: Bot): string {
    if (bot.effort.length > 0) {
      return this.effortNameOf(bot.effort);
    }
    if (this.defaultEffortId.length > 0) {
      return this.effortNameOf(this.defaultEffortId);
    }
    return '默认';
  }

  private modelGroups(): ModelGroup[] {
    const team = this.store.team;
    if (team === undefined || team.models === undefined) {
      return [];
    }
    const groups: ModelGroup[] = [];
    for (let i = 0; i < team.models.length; i += 1) {
      const model = team.models[i];
      const key = model.provider.length > 0 ? model.provider : refProvider(model.ref);
      let group: ModelGroup | undefined = undefined;
      for (let g = 0; g < groups.length; g += 1) {
        if (groups[g].key === key) {
          group = groups[g];
          break;
        }
      }
      if (group === undefined) {
        group = new ModelGroup();
        group.key = key;
        group.label = model.providerName.length > 0 ? model.providerName : key;
        groups.push(group);
      }
      group.models.push(model);
    }
    return groups;
  }

  /**
   * 档位选项（RN `model-menu.tsx` 的 `effortStops`）：模型**没**点名默认档时，档首多一档
   * 「默认」（id 为空串），选它就发 `effort: null` 回默认；点名了就不再插哨兵，
   * 免得把模型的默认档挤成第二档。
   */
  private effortOptions(): SegOption[] {
    const options: SegOption[] = [];
    let hasDefault = false;
    for (let i = 0; i < this.efforts.length; i += 1) {
      if (this.efforts[i].id === this.defaultEffortId && this.defaultEffortId.length > 0) {
        hasDefault = true;
      }
    }
    if (!hasDefault) {
      options.push(new SegOption('', '默认'));
    }
    for (let i = 0; i < this.efforts.length; i += 1) {
      options.push(new SegOption(this.efforts[i].id, this.efforts[i].name));
    }
    return options;
  }

  // ------------------------------------------------------------ 导航

  private openBotEdit(): void {
    const param = new BotRouteParam();
    param.botId = this.botId;
    this.nav.pushPathByName('BotEdit', param);
  }

  private openMemory(bot: Bot): void {
    const param = new MemoryRouteParam();
    param.id = bot.id;
    param.name = bot.name;
    param.group = false;
    this.nav.pushPathByName('Memory', param);
  }

  private openUsage(bot: Bot): void {
    const param = new BotUsageRouteParam();
    param.botId = bot.id;
    param.name = bot.name;
    param.sessionId = this.sessionIdOf(bot);
    this.nav.pushPathByName('BotUsage', param);
  }

  private openSchedules(bot: Bot): void {
    const param = new ScheduleRouteParam();
    param.botId = bot.id;
    param.name = bot.name;
    param.sessionId = this.sessionIdOf(bot);
    this.nav.pushPathByName('Schedules', param);
  }

  private openFolder(bot: Bot): void {
    const param = new FolderRouteParam();
    param.current = bot.workDir;
    param.mode = 'pick';
    param.onPick = 'bot';
    param.botId = bot.id;
    this.nav.pushPathByName('Folder', param);
  }

  private openBrowser(bot: Bot): void {
    const param = new BotBrowserRouteParam();
    param.botId = bot.id;
    this.nav.pushPathByName('BotBrowser', param);
  }

  // ------------------------------------------------------------ 写操作

  private pickModel(ref: string): void {
    const bot = this.botOrUndefined();
    if (bot === undefined || ref === this.modelRefOf(bot)) {
      this.modelOpen = false;
      return;
    }
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.updateBot(bot.id, { model: ref });
    });
    this.loadEfforts();
  }

  /**
   * 换思考档位。哨兵档（`id` 空串）= 回默认：必须发 `null`
   * （电脑端判空是 `effort === null || effort === ''`，`roster.js:954`；发空串也行但语义弱）。
   */
  private pickEffort(id: string): void {
    const bot = this.botOrUndefined();
    if (bot === undefined) {
      return;
    }
    const toDefault = id.length === 0;
    if (toDefault && bot.effort.length === 0) {
      return;
    }
    if (!toDefault && bot.effort === id) {
      return;
    }
    const next: string | null = toDefault ? null : id;
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.updateBot(bot.id, { effort: next });
    });
  }

  private pickPermission(value: string): void {
    const bot = this.botOrUndefined();
    if (bot === undefined) {
      return;
    }
    this.permissionDraft = value;
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.updateBot(bot.id, { permission: value });
    });
  }

  // ------------------------------------------------------------ 视图

  @Builder
  header() {
    Row() {
      Text('‹')
        .fontSize(28)
        .fontColor(this.colors().ink2)
        .width(40)
        .height(40)
        .textAlign(TextAlign.Center)
        .accessibilityText('返回')
        .onClick(() => {
          this.nav.pop();
        })

      Text(this.botOrEmpty().name)
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().ink)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .textAlign(TextAlign.Center)

      Text('编辑')
        .fontSize(FontSize.body)
        .fontColor(this.colors().accent)
        .width(52)
        .height(40)
        .textAlign(TextAlign.Center)
        .accessibilityText('编辑成员')
        .onClick(() => {
          this.openBotEdit();
        })
    }
    .width('100%')
    .height(52)
    .padding({ left: Space.sm, right: Space.sm })
  }

  @Builder
  identity(bot: Bot) {
    Column() {
      // RN `manage.tsx:247`：详情页头像有状态动效但**不戴角标**（badge={false}）。
      AvatarView({ palette: this.colors(), name: bot.name, image: this.avatarImage,
        avatarSize: 64, tint: bot.color !== undefined ? bot.color : '',
        shape: lookShape(bot.id, storedShape(bot.avatar)),
        color: lookColor(bot.id, storedColor(bot.color)),
        dark: this.app.isDark(),
        state: botMarkState(this.store.team, bot), badge: false,
        ring: this.colors().card, live: true })
      Text(bot.name)
        .fontSize(18)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().ink)
        .margin({ top: 10 })
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (bot.role !== undefined && bot.role.length > 0) {
        Text(bot.role)
          .fontSize(FontSize.caption)
          .fontColor(this.colors().ink2)
          .margin({ top: 2 })
      }
      Row({ space: Space.xs }) {
        if (this.isMain(bot)) {
          Text('主成员')
            .fontSize(11)
            .fontColor(this.colors().accent)
            .backgroundColor(this.colors().hover)
            .borderRadius(Radius.sm)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        }
        if (bot.isPrivate) {
          Text('私密')
            .fontSize(11)
            .fontColor(this.colors().ink2)
            .backgroundColor(this.colors().hover)
            .borderRadius(Radius.sm)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        }
      }
      .margin({ top: 8 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .margin({ bottom: Space.md })
  }

  @Builder
  tabs(bot: Bot) {
    Row() {
      Text('详情')
        .fontSize(FontSize.caption)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().ink)
        .textAlign(TextAlign.Center)
        .layoutWeight(1)
        .padding({ top: 6, bottom: 6 })
        .backgroundColor(this.colors().card)
        .borderRadius(Radius.sm)

      Text('浏览器')
        .fontSize(FontSize.caption)
        .fontColor(this.colors().ink2)
        .textAlign(TextAlign.Center)
        .layoutWeight(1)
        .padding({ top: 6, bottom: 6 })
        .borderRadius(Radius.sm)
        .accessibilityText('打开浏览器面板')
        .onClick(() => {
          this.openBrowser(bot);
        })
    }
    .width('100%')
    .padding(2)
    .backgroundColor(this.colors().hover)
    .borderRadius(Radius.sm + 2)
    .margin({ top: Space.sm })
  }

  @Builder
  modelSection(bot: Bot) {
    MgmtSectionTitle({ app: this.app, label: '模型' })
    MgmtCard() {
      Column() {
        MgmtRow({ app: this.app, label: '当前模型', hint: this.effortLabel(bot),
          value: this.modelLabel(bot), showChevron: true, onTap: () => {
            this.modelOpen = !this.modelOpen;
            if (this.modelOpen) {
              this.loadEfforts();
            }
          } })
        if (this.modelOpen) {
          MgmtDivider({ app: this.app })
          ForEach(this.modelGroups(), (group: ModelGroup) => {
            Text(group.label)
              .fontSize(FontSize.caption)
              .fontColor(this.colors().ink2)
              .width('100%')
              .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: 2 })
            ForEach(group.models, (model: ModelRef) => {
              Row() {
                Text(model.name)
                  .fontSize(FontSize.body)
                  .fontColor(this.colors().ink)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                if (model.ref === this.modelRefOf(bot)) {
                  Text('当前')
                    .fontSize(FontSize.caption)
                    .fontColor(this.colors().accent)
                }
              }
              .width('100%')
              .constraintSize({ minHeight: 44 })
              .padding({ left: Space.lg, right: Space.lg })
              .backgroundColor(model.ref === this.modelRefOf(bot) ? this.colors().hover : '#00000000')
              .onClick(() => {
                this.pickModel(model.ref);
              })
            }, (model: ModelRef) => 'model:' + model.ref)
          }, (group: ModelGroup) => 'provider:' + group.key)
          if (this.effortOptions().length > 0) {
            MgmtDivider({ app: this.app })
            Text('思考档位')
              .fontSize(FontSize.caption)
              .fontColor(this.colors().ink2)
              .width('100%')
              .padding({ left: Space.lg, right: Space.lg, top: Space.sm })
            MgmtSegmented({ app: this.app, options: this.effortOptions(), value: bot.effort,
              onPick: (id: string) => {
                this.pickEffort(id);
              } })
          }
          MgmtDivider({ app: this.app })
          MgmtRow({ app: this.app, label: '模型与供应商…', showChevron: true, onTap: () => {
            this.nav.pushPathByName('SetProviders', new Object());
          } })
        }
      }
      .width('100%')
    }
  }

  @Builder
  permissionSection(bot: Bot) {
    MgmtSectionTitle({ app: this.app, label: '权限' })
    MgmtCard() {
      Column() {
        MgmtSegmented({ app: this.app, options: PERMISSION_OPTIONS,
          value: this.permissionDraft.length > 0 ? this.permissionDraft : bot.permission,
          onPick: (id: string) => {
            this.pickPermission(id);
          } })
        Text('完全访问会放开文件系统与命令执行，请谨慎选择')
          .fontSize(FontSize.caption)
          .fontColor(this.colors().ink2)
          .width('100%')
          .padding({ left: Space.lg, right: Space.lg, bottom: Space.sm })
      }
      .width('100%')
    }
  }

  @Builder
  folderSection(bot: Bot) {
    MgmtSectionTitle({ app: this.app, label: '工作目录' })
    MgmtCard() {
      MgmtRow({ app: this.app, label: '工作目录',
        value: bot.workDir.length > 0 ? folderNameOf(bot.workDir) : '团队工作区',
        showChevron: true, onTap: () => {
          this.openFolder(bot);
        } })
    }
  }

  @Builder
  instructionsSection(bot: Bot) {
    if (bot.instructions.length > 0) {
      Text(bot.instructions)
        .fontSize(FontSize.caption)
        .fontColor(this.colors().ink2)
        .maxLines(5)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .margin({ top: Space.md })
    } else {
      Column() {
        MgmtCard() {
          MgmtRow({ app: this.app, label: '在成员设置里添加指令', showChevron: true, onTap: () => {
            this.openBotEdit();
          } })
        }
      }
      .width('100%')
      .margin({ top: Space.md })
    }
  }

  @Builder
  memorySection(bot: Bot) {
    MgmtSectionTitle({ app: this.app, label: '记忆' })
    MgmtCard() {
      MgmtRow({ app: this.app, label: '记忆', value: this.memoryLabel, showChevron: true, onTap: () => {
        this.openMemory(bot);
      } })
    }
  }

  @Builder
  usageSection(bot: Bot) {
    MgmtSectionTitle({ app: this.app, label: '用量' })
    MgmtCard() {
      MgmtRow({ app: this.app, label: bot.name, value: this.usageLine, showChevron: true, onTap: () => {
        this.openUsage(bot);
      } })
    }
  }

  @Builder
  scheduleSection(bot: Bot) {
    MgmtSectionTitle({ app: this.app, label: this.scheduleTitles.length === 0 ? '计划任务'
      : '计划任务 · ' + String(this.scheduleTitles.length) })
    MgmtCard() {
      Column() {
        if (this.scheduleTitles.length === 0) {
          MgmtRow({ app: this.app, label: this.scheduleEmptyLabel, showChevron: true, onTap: () => {
            this.openSchedules(bot);
          } })
        } else {
          ForEach(this.scheduleTitles, (title: string, index: number) => {
            Column() {
              if (index > 0) {
                MgmtDivider({ app: this.app })
              }
              MgmtRow({ app: this.app, label: title, showChevron: true, onTap: () => {
                this.openSchedules(bot);
              } })
            }
            .width('100%')
          }, (title: string, index: number) => 'task:' + String(index) + ':' + title)
        }
      }
      .width('100%')
    }
  }

  @Builder
  body(bot: Bot) {
    Column() {
      this.identity(bot)
      this.tabs(bot)
      if (this.errorText.length > 0) {
        Text(this.errorText)
          .fontSize(FontSize.caption)
          .fontColor(this.colors().danger)
          .width('100%')
          .margin({ top: Space.sm })
      }
      this.modelSection(bot)
      this.permissionSection(bot)
      this.folderSection(bot)
      this.instructionsSection(bot)
      if (this.store.team === undefined || this.store.team.memory !== false) {
        this.memorySection(bot)
      }
      if (this.usageLine.length > 0) {
        this.usageSection(bot)
      }
      this.scheduleSection(bot)
      Column().height(40)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    NavDestination() {
      Column() {
        this.header()
        if (this.botOrUndefined() === undefined) {
          Column() {
            Text(this.botId.length === 0 ? '没有指定成员' : '找不到这个成员，可能已被删除')
              .fontSize(FontSize.body)
              .fontColor(this.colors().ink2)
            Text('请返回列表重新进入')
              .fontSize(FontSize.caption)
              .fontColor(this.colors().ink2)
              .margin({ top: Space.xs })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Scroll() {
            Column() {
              this.body(this.botOrEmpty())
            }
            .width('100%')
            .padding({ left: Space.lg, right: Space.lg, top: Space.xs })
          }
          .layoutWeight(1)
          .width('100%')
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.colors().bg)
    }
    .title(this.botOrEmpty().name.length > 0 ? this.botOrEmpty().name : '成员')
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
      const raw: Object | undefined = context.pathInfo.param as Object | undefined;
      if (raw !== undefined && raw !== null) {
        const record = raw as Record<string, Object>;
        const id = record['botId'];
        if (typeof id === 'string') {
          this.botId = id as string;
        }
      }
      this.syncAvatar();
      this.loadSummaries();
      this.loadEfforts();
    })
  }
}

@Builder
export function BotDetailsBuilder(name: string, param: Object) {
  BotDetailsPage()
}
