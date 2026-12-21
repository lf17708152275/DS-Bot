// 成员详情页 —— RN `mobile/src/screens/manage.tsx:217-307` 的 `BotDetails`（v0.4.15）1:1 重写（D-119）。
//
// 桌面端详情抽屉（details-drawer.js）的移植：头部两个圆钮（返回 / 齿轮进「编辑 Bot」），
// 内容 = 头像 → 名字/角色 → Details|Browser 页签 → 换段 → 模型（触发卡 + 内联思考档位滑杆）
// → 权限（host 目录）→ 工作文件夹 → 指令 → 记忆摘要 → 用量摘要 → 定时任务摘要。
//
// 端点：`update-bot` / `new-part` / `memory-view` / `run-stats` / `schedules` / `efforts`。
//
// 与 RN 的已知差异（详见 docs/migration/04 D-119 残留）：
//   1. RN 的模型面板是底部滑出的 Modal sheet；鸿蒙沿用既有 `ModelMenu` 全屏面板（J-04 既定适配）；
//   2. RN 触发卡对本机 CLI agent 显示 AgentMark 徽标；鸿蒙不画（本机 agent 图标库未移植）；
//   3. RN 头像 `pokeable`（戳一戳/抚摸动效）不移植 —— 依赖 LiveMark 动效能力（D-077 系）；
//   4. 思考档位滑杆用 ArkUI `Slider`（离散停点、松手提交）近似 RN 的自绘拖拽轨；
//   5. 「在成员设置里添加指令」用中文文案（上游词典无 zh 词条、Android 上是英文原文；
//      中文界面里整行英文观感突兀，按「体验优先」有意偏离，H-13 i18n 落地后收敛回词典）。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { ApiError } from '../../data/api/Rpc';
import {
  Bot, EffortChoice, EffortsView, MemoryView, ModelRef, PermissionOption,
  RunStats, SchedulesView, ScheduleTaskView
} from '../../data/Models';
import { effortStops, EffortStop, Reasoning, ReasonItem } from '../../data/ModelPicker';
import { FontSize, Palette, Space } from '../../common/Theme';
import { AvatarView, storedShape, storedColor } from '../../view/Avatar';
import { lookColor, lookShape } from '../../common/Characters';
import { botMarkState } from '../../data/WorkMarks';
import { IconChevronDown, IconChevronLeft, IconChevronRight, IconGear } from '../../view/Icons';
import { ModelMenu } from '../../view/ModelMenu';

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

function refProvider(ref: string): string {
  const cut = ref.indexOf('/');
  return cut > 0 ? ref.substring(0, cut) : ref;
}

function folderNameOf(path: string): string {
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

/** RN `manage.tsx` 的 `formatTokens`：`1.2M` / `34.5K` / 整数。 */
function formatTokens(count: number): string {
  if (count >= 1000000) {
    return (count / 1000000).toFixed(1) + 'M';
  }
  if (count >= 1000) {
    return (count / 1000).toFixed(1) + 'K';
  }
  return String(count);
}

/** RN `PRESET_LABELS`（`manage.tsx:310`）：目录项没有更好名字时的兜底译名。 */
const PRESET_LABELS: Map<string, string> = new Map<string, string>([
  ['read-only', '仅可查看'],
  ['workspace-write', '工作区内修改'],
  ['danger-full-access', '完全权限'],
  ['review', '替我审批']
]);

function presetLabel(option: PermissionOption): string {
  const known = PRESET_LABELS.get(option.value);
  return known !== undefined ? known : (option.name.length > 0 ? option.name : option.value);
}

/**
 * RN `styles.dropdown`：可点击的单行下拉卡（minHeight 48、radius.card=12、hairline 描边、
 * paddingH 14）。收成组件是因为 @Builder 的函数参数在 build 里不可调用、也不能链属性
 * （00 台账 D-037 同坑）；内容走 `@BuilderParam` 尾随闭包。
 */
@ComponentV2
struct DetailDropdown {
  @Param app: AppState = AppState.instance;
  @Param minHeight: number = 48;
  @Param vPad: number = 0;
  @Param a11y: string = '';
  @Param onCardClick: () => void = () => undefined;
  @BuilderParam content: () => void;

  build() {
    Row({ space: 8 }) {
      Column() {
        this.content()
      }
      .alignItems(HorizontalAlign.Start)
      .flexGrow(1)
      .constraintSize({ minWidth: 0 })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .constraintSize({ minHeight: this.minHeight })
    .borderRadius(12)
    .border({ width: 0.5, color: this.app.colors().line })
    .backgroundColor(this.app.colors().card)
    .padding({ left: 14, right: 14, top: this.vPad, bottom: this.vPad })
    .accessibilityText(this.a11y)
    .onClick(() => {
      this.onCardClick();
    })
  }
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
  /** 权限乐观草稿：写入后等 state 回来（`onTeamChanged` 里比对清除，沿用 J-05 手法）。 */
  @Local permissionDraft: string = '';
  /** 记忆摘要行（RN `MemorySummary`：加载中… / 还没有保存内容 / N 条）。 */
  @Local memoryLabel: string = '加载中…';
  /** 用量摘要行（RN `UsageSummary`：`{tokens} tok · 缓存命中 {hit}%`；空 = 整块隐藏）。 */
  @Local usageLine: string = '';
  /** 活跃定时任务标题（RN `ScheduleSummary` 只显示前 3 条）。 */
  @Local scheduleTitles: string[] = [];
  /** 「没有任务」那行的文案（RN：available=false → 启用提示；否则「还没有定时任务，去添加」）。 */
  @Local scheduleEmptyLabel: string = '还没有定时任务，去添加';
  @Local modelOpen: boolean = false;
  /** 模型菜单（T028）全屏面板开关。 */
  @Local menuOpen: boolean = false;
  @Local efforts: EffortChoice[] = [];
  /** 模型自己点名的默认档位（`efforts.defaultEffort`）；空 = 模型没指定。 */
  @Local defaultEffortId: string = '';
  /** 内联思考档位的预览档（RN `EffortBar.picked`；`pickedSet=false` = 跟随模型默认）。 */
  @Local effortPicked: string = '';
  @Local effortPickedSet: boolean = false;
  /** 档位保存失败后把预览打回当前值（RN `effortReset`）。 */
  @Local effortReset: number = 0;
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
    // RN 的三个摘要都挂在 `team?.revision` effect 上：team 变了就重拉（manage.tsx:373/398/427）。
    void this.loadSummaries();
  }

  private colors(): Palette {
    return this.app.colors();
  }

  private isReadOnly(): boolean {
    if (this.store.hello !== undefined && this.store.hello.readOnly) {
      return true;
    }
    const team = this.store.team;
    return team !== undefined && team.readOnly !== undefined && team.readOnly.length > 0;
  }

  @Builder
  modelMenuOverlay() {
    Column() {
      ModelMenu({
        app: this.app,
        store: this.store,
        botId: this.botId,
        readOnly: this.isReadOnly(),
        onClose: () => {
          this.menuOpen = false;
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors().bg)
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

  private sessionIdOf(bot: Bot): string {
    return bot.sessionId !== undefined ? bot.sessionId : '';
  }

  /** 当前模型条目（RN `modelOf(bot, allModels)`）：按 bot.model / appliedModel 查 team.models。 */
  private modelItemOf(bot: Bot): ModelRef | undefined {
    const ref = this.modelRefOf(bot);
    if (ref.length === 0) {
      return undefined;
    }
    const team = this.store.team;
    if (team === undefined || team.models === undefined) {
      return undefined;
    }
    for (let i = 0; i < team.models.length; i += 1) {
      if (team.models[i].ref === ref) {
        return team.models[i];
      }
    }
    return undefined;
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

  // ------------------------------------------------------------ 三个摘要（RN revision effect）

  private async loadSummaries(): Promise<void> {
    const bot = this.botOrUndefined();
    if (bot === undefined) {
      return;
    }
    const botId = bot.id;
    // 记忆（RN MemorySummary：加载中… / 还没有保存内容 / N 条；失败保持「加载中…」）。
    try {
      const view: MemoryView = await this.store.mgmt.memoryView(botId, '');
      const count = view.entries.length;
      if (this.botId !== botId) {
        return;
      }
      this.memoryLabel = count === 0 ? '还没有保存内容' : count + ' 条';
    } catch (err) {
      // RN `.catch(() => {})`：计数保持 null → 「加载中…」。
    }
    // 用量（RN UsageSummary：读 `run-stats.tokenUsage` 四桶；为 0 时整块隐藏）。
    try {
      const stats: RunStats = await this.store.mgmt.runStats(botId);
      if (this.botId !== botId) {
        return;
      }
      let text = '';
      const usage = stats.tokenUsage;
      if (usage !== undefined) {
        const input = usage.uncachedInputTokens + usage.cacheReadTokens + usage.cacheWriteTokens;
        const all = input + usage.outputTokens;
        if (all > 0) {
          const hit = input > 0 ? Math.round(usage.cacheReadTokens / input * 100) : 0;
          text = formatTokens(all) + ' tok · 缓存命中 ' + String(hit) + '%';
        }
      }
      this.usageLine = text;
    } catch (err) {
      if (this.botId === botId) {
        this.usageLine = '';
      }
    }
    // 定时任务（RN ScheduleSummary：available=false → 启用提示；否则空态文案；活跃任务取前 3 条）。
    try {
      const view: SchedulesView = await this.store.mgmt.schedules();
      if (this.botId !== botId) {
        return;
      }
      const titles: string[] = [];
      for (let i = 0; i < view.tasks.length; i += 1) {
        const task: ScheduleTaskView = view.tasks[i];
        if (task.botId !== botId || task.status !== 'active') {
          continue;
        }
        titles.push(task.title);
      }
      this.scheduleTitles = titles.slice(0, 3);
      this.scheduleEmptyLabel = view.available ? '还没有定时任务，去添加' : '在设置的插件页启用「自动化任务」。';
    } catch (err) {
      if (this.botId === botId) {
        this.scheduleTitles = [];
      }
    }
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

  // ------------------------------------------------------------ 模型

  private modelRefOf(bot: Bot): string {
    return bot.model.length > 0 ? bot.model : bot.appliedModel;
  }

  private modelNameOf(bot: Bot): string {
    const item = this.modelItemOf(bot);
    if (item !== undefined) {
      return item.name;
    }
    const ref = this.modelRefOf(bot);
    const cut = ref.indexOf('/');
    return ref.length === 0 ? '' : (cut >= 0 ? ref.substring(cut + 1) : ref);
  }

  private modelProviderOf(bot: Bot): string {
    const item = this.modelItemOf(bot);
    if (item !== undefined) {
      return item.providerName.length > 0 ? item.providerName : (item.provider.length > 0 ? item.provider : refProvider(item.ref));
    }
    const ref = this.modelRefOf(bot);
    return ref.length === 0 ? '' : refProvider(ref);
  }

  /** 触发卡的副标题（RN `[model.provider, level].filter(Boolean).join(' · ')`）。 */
  private modelCaptionOf(bot: Bot): string {
    const provider = this.modelProviderOf(bot);
    if (provider.length === 0) {
      return '';
    }
    return provider;
  }

  private reasoningOf(bot: Bot): Reasoning {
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

  private effortStopsOf(bot: Bot): EffortStop[] {
    return effortStops(this.reasoningOf(bot));
  }

  /** RN `hasDefault`：模型点名的默认档确实在档位表里。 */
  private hasNamedDefault(): boolean {
    for (let i = 0; i < this.efforts.length; i += 1) {
      if (this.efforts[i].id === this.defaultEffortId && this.defaultEffortId.length > 0) {
        return true;
      }
    }
    return false;
  }

  /** 当前档的展示名（RN `stops[activeIndex].label`）：预览档 → 模型默认档 → 哨兵「默认」。 */
  private effortStopLabelOf(bot: Bot): string {
    const stops = this.effortStopsOf(bot);
    if (stops.length === 0) {
      return '';
    }
    const activeEffort = this.effortPickedSet ? this.effortPicked
      : (this.hasNamedDefault() ? this.defaultEffortId : '');
    for (let i = 0; i < stops.length; i += 1) {
      if (stops[i].effort === activeEffort) {
        return stops[i].label;
      }
    }
    return stops[0].label;
  }

  private effortActiveIndexOf(bot: Bot): number {
    const stops = this.effortStopsOf(bot);
    const activeEffort = this.effortPickedSet ? this.effortPicked
      : (this.hasNamedDefault() ? this.defaultEffortId : '');
    for (let i = 0; i < stops.length; i += 1) {
      if (stops[i].effort === activeEffort) {
        return i;
      }
    }
    return 0;
  }

  /**
   * 换思考档位（RN `EffortBar.commit` → `saveEffort`）。哨兵空串 = 回默认：必须发 `null`
   * （电脑端判空是 `effort === null || effort === ''`，`roster.js:954`）。失败把预览打回当前值。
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
    }).then((): void => {
      // 失败（errorText 非空）→ 打回当前值并 bump reset（RN `setEffortReset(n => n + 1)`）。
      if (this.errorText.length > 0) {
        this.effortPicked = bot.effort;
        this.effortPickedSet = bot.effort.length > 0;
        this.effortReset += 1;
      }
    });
  }

  // ------------------------------------------------------------ 权限（RN PermissionPicker + pickPreset）

  private permissionSavedOf(bot: Bot): string {
    if (this.permissionDraft.length > 0) {
      return this.permissionDraft;
    }
    if (bot.permission !== undefined && bot.permission.length > 0) {
      return bot.permission;
    }
    const team = this.store.team;
    return team !== undefined && team.permissions !== undefined ? team.permissions.defaultPreset : '';
  }

  private pickPermission(value: string): void {
    const bot = this.botOrUndefined();
    if (bot === undefined || value === this.permissionSavedOf(bot)) {
      return;
    }
    if (this.isReadOnly()) {
      return;
    }
    // RN `pickPreset`：完全权限先确认（confirmDanger），其余直接写。
    if (value === 'danger-full-access') {
      this.getUIContext().showAlertDialog({
        title: '使用完全权限？',
        message: '直接修改文件并运行命令，不再询问。',
        autoCancel: true,
        alignment: DialogAlignment.Center,
        primaryButton: {
          value: '取消',
          action: () => {
          }
        },
        secondaryButton: {
          value: '完全权限',
          fontColor: this.app.colors().danger,
          action: () => {
            this.writePermission(value);
          }
        }
      });
      return;
    }
    this.writePermission(value);
  }

  private writePermission(value: string): void {
    const bot = this.botOrUndefined();
    if (bot === undefined) {
      return;
    }
    this.permissionDraft = value;
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.updateBot(bot.id, { permission: value });
    });
  }

  // ------------------------------------------------------------ 换段

  /**
   * v0.4.15（RN `manage.tsx:264-270`）：Bot 详情的「换到新的一段」—— 发 `new-part`
   * （`manual: true, clean: true`），成功后补读团队并返回列表。
   * RN 用 `canCallEndpoint('new-part', Platform.OS)` 门控：原生恒真，只有浏览器端隐藏。
   */
  private startNewPart(): void {
    const bot = this.botOrUndefined();
    if (bot === undefined) {
      return;
    }
    this.runWrite(async (): Promise<void> => {
      await this.store.chat.newPart(bot.id, this.sessionIdOf(bot));
      this.store.refresh();
      this.nav.pop();
    });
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

  // ------------------------------------------------------------ 视图（对齐 RN v0.4.15 manage.tsx:244-306）

  /** RN `RoundButton`：40×40 圆钮（hairline 描边、card 底）。 */
  @Builder
  roundButton(isBack: boolean, onTap: () => void) {
    Column() {
      if (isBack) {
        IconChevronLeft({ markSize: 20, color: this.colors().ink2 })
      } else {
        IconGear({ markSize: 18, color: this.colors().ink2 })
      }
    }
    .width(40)
    .height(40)
    .borderRadius(20)
    .border({ width: 0.5, color: this.colors().line })
    .backgroundColor(this.colors().card)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .accessibilityText(isBack ? '返回' : '编辑 Bot')
    .onClick(() => {
      onTap();
    })
  }

  /** RN `detailTop`：返回圆钮 + 弹性留白 + 齿轮圆钮（无居中标题）。 */
  @Builder
  header() {
    Row({ space: 8 }) {
      this.roundButton(true, (): void => {
        this.nav.pop();
      })
      Blank()
      this.roundButton(false, (): void => {
        this.openBotEdit();
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: 12, right: 12, top: 8, bottom: 4 })
  }

  /** RN `DetailTitle`：caption 墨二级、上 18 下 8（不是 Section 的大写小标）。 */
  @Builder
  detailTitle(label: string) {
    Text(label)
      .fontSize(FontSize.caption)
      .fontColor(this.colors().ink2)
      .width('100%')
      .textAlign(TextAlign.Start)
      .margin({ top: 18, bottom: 8 })
  }

  @Builder
  identity(bot: Bot) {
    Column() {
      // RN `manage.tsx:253`：详情页头像 64、ring=页面底色、戴状态动效但不戴角标（badge={false}）。
      AvatarView({ palette: this.colors(), name: bot.name, image: this.avatarImage,
        avatarSize: 64, tint: bot.color !== undefined ? bot.color : '',
        shape: lookShape(bot.id, storedShape(bot.avatar)),
        color: lookColor(bot.id, storedColor(bot.color)),
        dark: this.app.isDark(),
        state: botMarkState(this.store.team, bot), badge: false,
        ring: this.colors().bg, live: true })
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
          .fontColor(this.colors().sub)
          .margin({ top: 2 })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  tabs(bot: Bot) {
    // RN `styles.tabs`：alignSelf center（内容宽、整块居中）、radius 10、padding 2、marginTop 14。
    Row() {
      Row() {
        Text('详情')
          .fontSize(FontSize.small)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().ink)
          .textAlign(TextAlign.Center)
          .constraintSize({ minWidth: 64 })
          .height(32)
          .padding({ left: 12, right: 12 })
          .backgroundColor(this.colors().card)
          .borderRadius(8)

        Text('浏览器')
          .fontSize(FontSize.small)
          .fontColor(this.colors().ink2)
          .textAlign(TextAlign.Center)
          .constraintSize({ minWidth: 64 })
          .height(32)
          .padding({ left: 12, right: 12 })
          .borderRadius(8)
          .accessibilityText('打开浏览器面板')
          .onClick(() => {
            this.openBrowser(bot);
          })
      }
      .justifyContent(FlexAlign.Center)
      .borderRadius(10)
      .padding(2)
      .backgroundColor(this.colors().hover)
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .margin({ top: 14 })
  }

  /** RN 「Start a new part」：整宽按钮卡。美化（D-119 追加）：无箭头的按钮文字**水平居中**，
   *  左对齐会让右侧整片留白，观感像残缺的列表行。 */
  @Builder
  newPartCard() {
    Column() {
      Text('换到新的一段')
        .fontSize(FontSize.body)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().ink)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .constraintSize({ minHeight: 48 })
    .borderRadius(12)
    .border({ width: 0.5, color: this.colors().line })
    .backgroundColor(this.colors().card)
    .opacity(this.busy ? 0.6 : 1)
    .accessibilityText('换到新的一段')
    .onClick(() => {
      if (!this.busy) {
        this.startNewPart();
      }
    })
  }

  /** RN 模型触发卡（model-menu.tsx `styles.trigger`）：模型名 + provider·档位副标题 + 下箭头。 */
  @Builder
  modelTrigger(bot: Bot) {
    Row({ space: 10 }) {
      Column() {
        Text(this.modelNameOf(bot).length > 0 ? this.modelNameOf(bot) : '选择模型')
          .fontSize(FontSize.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().ink)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.modelRefOf(bot).length > 0) {
          Text(this.modelCaptionOf(bot))
            .fontSize(FontSize.caption)
            .fontColor(this.colors().sub)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 2 })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .flexGrow(1)
      .constraintSize({ minWidth: 0 })

      IconChevronDown({ markSize: 14, color: this.colors().sub })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .constraintSize({ minHeight: 52 })
    .borderRadius(12)
    .border({ width: 0.5, color: this.colors().line })
    .backgroundColor(this.colors().card)
    .padding({ left: 14, right: 14, top: 8, bottom: 8 })
    .accessibilityText('模型')
    .onClick(() => {
      this.menuOpen = true;
    })
  }

  /** RN `EffortBar`（inlineEffort 卡）：标题行 + 离散滑杆；松手提交、失败打回。 */
  @Builder
  effortBar(bot: Bot) {
    Column({ space: 6 }) {
      Row() {
        Text('思考强度')
          .fontSize(FontSize.caption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().sub)
        Blank()
        Row({ space: 6 }) {
          if (!this.effortPickedSet && this.hasNamedDefault()) {
            Text('默认')
              .fontSize(FontSize.caption)
              .fontColor(this.colors().sub)
          }
          Text(this.effortStopLabelOf(bot))
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors().accent)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 180 })
          if (this.effortPickedSet || !this.hasNamedDefault()) {
            Text('↺')
              .fontSize(13)
              .fontColor(this.colors().ink2)
              .width(28)
              .height(28)
              .textAlign(TextAlign.Center)
              .borderRadius(14)
              .backgroundColor(this.colors().hover)
              .opacity(this.effortPickedSet ? 1 : 0.35)
              .accessibilityText('默认')
              .onClick(() => {
                if (this.effortPickedSet) {
                  this.effortPickedSet = false;
                  this.effortPicked = '';
                  this.pickEffort('');
                }
              })
          }
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .constraintSize({ minHeight: 28 })

      if (this.effortStopsOf(bot).length > 1) {
        // 美化（D-119 追加）：Slider 组件默认带 40vp 的触摸高度，收紧到 36 让滑杆
        // 与上方标签行的间距节奏一致（RN 轨道高 20）。
        Slider({ value: this.effortActiveIndexOf(bot), min: 0, max: this.effortStopsOf(bot).length - 1, step: 1 })
          .selectedColor(this.colors().accent)
          .trackColor(this.colors().hover)
          .blockColor(Color.White)
          .trackThickness(18)
          .trackBorderRadius(9)
          .blockSize({ width: 18, height: 18 })
          .showSteps(true)
          .width('100%')
          .height(36)
          .enabled(!this.isReadOnly())
          .onChange((value: number, mode: SliderChangeMode) => {
            const stops = this.effortStopsOf(bot);
            if (stops.length === 0) {
              return;
            }
            const index = Math.max(0, Math.min(stops.length - 1, Math.round(value)));
            if (mode === SliderChangeMode.End) {
              this.effortPicked = stops[index].effort;
              this.effortPickedSet = true;
              this.pickEffort(stops[index].effort);
            }
          })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .opacity(this.isReadOnly() ? 0.55 : 1)
  }

  /** RN `PermissionPicker`：轨道 radius 10 padding 2 bg hover；>3 档换两列（48% 宽）。 */
  @Builder
  permissionPicker(options: PermissionOption[], saved: string, disabled: boolean) {
    if (options.length > 3) {
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Center }) {
        ForEach(options, (option: PermissionOption) => {
          this.permissionSegment(option, saved, disabled, true)
        }, (option: PermissionOption) => option.value)
      }
      .width('100%')
      .borderRadius(10)
      .padding(2)
      .backgroundColor(this.colors().hover)
      .opacity(disabled ? 0.45 : 1)
    } else {
      Row() {
        ForEach(options, (option: PermissionOption) => {
          this.permissionSegment(option, saved, disabled, false)
        }, (option: PermissionOption) => option.value)
      }
      .width('100%')
      .borderRadius(10)
      .padding(2)
      .backgroundColor(this.colors().hover)
      .opacity(disabled ? 0.45 : 1)
    }
  }

  @Builder
  permissionSegment(option: PermissionOption, saved: string, disabled: boolean, wrapped: boolean) {
    Text(presetLabel(option))
      .fontSize(FontSize.small)
      .lineHeight(18)
      .fontColor(option.value === 'danger-full-access' ? this.colors().danger
        : (option.value === saved ? this.colors().ink : this.colors().ink2))
      .fontWeight(option.value === saved ? FontWeight.Medium : FontWeight.Normal)
      .maxLines(wrapped ? 2 : 1)
      .textAlign(TextAlign.Center)
      .constraintSize({ minWidth: wrapped ? 0 : 44, minHeight: 36 })
        .flexGrow(wrapped ? 0 : 1)
        .width(wrapped ? '48%' : '100%')
        .padding({ left: 6, right: 6, top: 6, bottom: 6 })
        // RN `segmentsWrap` 的 rowGap: 2（Flex 无 rowGap 参数，用底边距替代）。
        .margin({ bottom: wrapped ? 2 : 0 })
        .borderRadius(8)
      .backgroundColor(option.value === saved ? this.colors().card : Color.Transparent)
      .onClick(() => {
        if (!disabled && option.value !== saved) {
          this.pickPermission(option.value);
        }
      })
  }

  @Builder
  body(bot: Bot) {
    Column() {
      this.identity(bot)
      this.tabs(bot)
      this.newPartCard()
      if (this.errorText.length > 0) {
        Text(this.errorText)
          .fontSize(FontSize.small)
          .fontColor(this.colors().danger)
          .width('100%')
          .margin({ top: 10 })
      }
      // 模型：DetailTitle + 触发卡 + （模型有档位时）内联思考强度滑杆。
      this.detailTitle('模型')
      this.modelTrigger(bot)
      if (this.modelRefOf(bot).length === 0) {
        Text('选好模型，' + bot.name + ' 就能开工了。')
          .fontSize(FontSize.small)
          .fontColor(this.colors().sub)
          .width('100%')
          .margin({ top: 6 })
      }
      if (this.effortStopsOf(bot).length > 0) {
        Column() {
          this.effortBar(bot)
        }
        .width('100%')
        .borderRadius(12)
        .border({ width: 0.5, color: this.colors().line })
        .backgroundColor(this.colors().card)
        .margin({ top: 8 })
      }
      // 权限：host 目录非空才出（RN `permissions?.options && options.length > 0`）。
      if (this.store.team !== undefined && this.store.team.permissions !== undefined
        && this.store.team.permissions.options.length > 0) {
        this.detailTitle('权限')
        Column() {
          this.permissionPicker(this.store.team.permissions.options,
            this.permissionSavedOf(bot), this.isReadOnly())
        }
        .width('100%')
        .padding({ left: Space.lg, right: Space.lg })
      }
      // 工作文件夹。
      this.detailTitle('工作文件夹')
      DetailDropdown({
        app: this.app,
        a11y: '工作文件夹',
        onCardClick: (): void => {
          this.openFolder(bot);
        }
      }) {
        Text(bot.workDir.length > 0 ? folderNameOf(bot.workDir) : '团队工作区')
          .fontSize(FontSize.body)
          .fontColor(this.colors().ink)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexGrow(1)
        // 美化（D-119 追加）：RN 用字符 '⌄'，字符图标在缺字形字体上会发虚 → 统一用
        // 与模型触发卡同款的 IconChevronDown。
        IconChevronDown({ markSize: 14, color: this.colors().sub })
      }
      // 指令：有 → 5 行截断的正文；没有 → 居中的「去设置里添加」链接。
      // 美化（D-119 追加，有意偏离上游）：上游词典无 zh 词条、Android 上显示英文原文，
      // 但中文界面里一整行英文观感突兀，这里用中文文案（H-13 i18n 落地后收敛回词典）。
      if (bot.instructions.length > 0) {
        Text(bot.instructions)
          .fontSize(FontSize.small)
          .fontColor(this.colors().ink2)
          .maxLines(5)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .margin({ top: 14 })
      } else {
        Text('在成员设置里添加指令')
          .fontSize(FontSize.small)
          .fontColor(this.colors().accent)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 14, bottom: 14 })
          .onClick(() => {
            this.openBotEdit();
          })
      }
      // 记忆摘要（team.memory === false 时整块隐藏）。
      if (this.store.team === undefined || this.store.team.memory !== false) {
        this.detailTitle('记忆')
        DetailDropdown({
          app: this.app,
          a11y: '管理' + bot.name + '的记忆',
          onCardClick: (): void => {
            this.openMemory(bot);
          }
        }) {
          Text(this.memoryLabel)
            .fontSize(FontSize.body)
            .fontColor(this.colors().ink)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexGrow(1)
          Text('管理')
            .fontSize(FontSize.small)
            .fontColor(this.colors().sub)
          IconChevronRight({ markSize: 20, color: this.colors().sub })
        }
      }
      // 用量摘要（RN：text 为空整块隐藏）。
      if (this.usageLine.length > 0) {
        this.detailTitle('用量')
        Row() {
          Text(bot.name)
            .fontSize(FontSize.small)
            .fontColor(this.colors().ink2)
          Text(this.usageLine)
            .fontSize(FontSize.small)
            .fontColor(this.colors().ink)
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween)
        .alignItems(VerticalAlign.Center)
        .constraintSize({ minHeight: 32 })
        .onClick(() => {
          this.openUsage(bot);
        })
      }
      // 定时任务摘要（活跃任务前 3 条；空态一行提示）。
      this.detailTitle(this.scheduleTitles.length === 0 ? '定时任务'
        : '定时任务 · ' + String(this.scheduleTitles.length))
      if (this.scheduleTitles.length === 0) {
        Text(this.scheduleEmptyLabel)
          .fontSize(FontSize.small)
          .fontColor(this.colors().sub)
          .width('100%')
          .constraintSize({ minHeight: 32 })
          .align(Alignment.Start)
          .onClick(() => {
            this.openSchedules(bot);
          })
      } else {
        ForEach(this.scheduleTitles, (title: string) => {
          Text(title)
            .fontSize(FontSize.small)
            .fontColor(this.colors().ink)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .constraintSize({ minHeight: 36 })
            .align(Alignment.Start)
            .onClick(() => {
              this.openSchedules(bot);
            })
        }, (title: string) => title)
      }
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
            .padding({ left: 18, right: 18, top: 4 })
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
      .bindContentCover(this.menuOpen, this.modelMenuOverlay(), {
        modalTransition: ModalTransition.DEFAULT,
        backgroundColor: this.colors().bg,
        onDisappear: () => {
          this.menuOpen = false;
        }
      })
    }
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
      void this.loadSummaries();
      this.loadEfforts();
    })
  }
}

@Builder
export function BotDetailsBuilder(name: string, param: Object) {
  BotDetailsPage()
}
