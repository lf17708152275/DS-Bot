// B 组 45 个端点（管理台）：Bot / 群 / 工作区 / 目录 / 记忆 / 计划任务 / 供应商 /
// 连接器 / 能力 / 用量 / 诊断 / 密钥。
//
// 状态标注（`01-inventory.md §4`）：
// - 已实现 = payload 与回包都按 `mobile/src` 调用点转成强类型；
// - 骨架   = payload 已对齐、方法可用，但回包结构在盘点里推不出细节 → 返回 `Object`
//            并标 `// 待核实`，由 Batch 2 页面按真实数据补强类型。
//
// 写操作一律走 `callWrite`（带 state），回包 state 由 `TeamStore.applyState` 落地。

import {
  Bot, DiagnosticsView, EffortsView, FolderList, FoldersInfo, MemoryAskView, MemoryView, ProvidersView, Room,
  RunStats, SchedulesView, UsageSummary, UsageView
} from '../Models';
import {
  parseBot, parseDiagnostics, parseEfforts, parseFolderList, parseFoldersInfo, parseMemoryAskView,
  parseMemoryView, parseProvidersView, parseRoom, parseRunStats, parseSchedulesView, parseUsageSummary,
  parseUsageView
} from '../Parse';
import { ApiEnv, StateAnswer, callRead, callWrite, fieldStr } from './Rpc';

// ---------------------------------------------------------------- 入参

export class AvatarPatch {
  shape?: string;
  image?: string;
  imageRef?: string;
}

export class BotPatch {
  name?: string;
  role?: string;
  color?: string;
  avatar?: AvatarPatch;
  model?: string;
  /** `null` = 回模型默认档位（`roster.js:954`：`patch.effort === null || === ''`）；`undefined` = 本次不改。 */
  effort?: string | null;
  permission?: string;
  browser?: boolean;
  workDir?: string;
  instructions?: string;
  main?: boolean;
  pinned?: boolean;
  hidden?: boolean;
  /**
   * `private` 开关。**线上键名是 `private`**（`roster.js:885/909` 读 `patch.private`，
   * `flag = patch.private === true`），但 `private` 是 ArkTS 保留字，不能做属性名 →
   * 这里叫 `isPrivate`，由 `applyBotPatch` 手工映射成 JSON 键 `private`。
   * `true` = 私密、`false` = 公开、`undefined` = 不改。
   */
  isPrivate?: boolean;
}

class SetMainParams {
  id: string = '';
  main: boolean = false;
}

class BotCapabilityParams {
  botId: string = '';
  name: string = '';
  attached: boolean = false;
}

class CreateBotParams {
  name: string = '';
  color: string = '';
  avatar: AvatarPatch = new AvatarPatch();
  model?: string;
}

class IdParams {
  id: string = '';
}

export class RoomPatch {
  name?: string;
  mode?: string;
  members?: string[];
  notice?: string;
  workDir?: string;
  /**
   * 群头像。电脑端 `roster.js:23 cleanRoomAvatar` **只取 `image`**（返回 `{image}`），
   * 且 `image` 必须是 `data:` URL（`avatar.js:107`），否则抛
   * `AvatarValidationError`；`shape` / `imageRef` 会被静默丢弃。
   * 省略 = 不改；**`null` = 移除群头像**（`roster.js:1422` 的 `if (avatar === null) delete room.avatar`）。
   *
   * 注意：**空串不是"清除"** —— `{}` / `{image: ''}` 都会被 `avatar.js:107` 拒掉（抛错），
   * 所以「移除头像」唯一正确发法是整个对象发 `null`。
   */
  avatar?: AvatarPatch | null;
  /**
   * `null` = 取消管理员（RN `manage.tsx:703` 的 `update({ admin: null })`）。
   * 「群不能没有管理员」由电脑端拦（`roster.js:1338` 抛错），这里不预检、不改写错误。
   */
  admin?: string | null;
  pinned?: boolean;
  hidden?: boolean;
}

class CreateRoomParams {
  members: string[] = [];
  admin: string = '';
  /** host 以 `greet: true` 表示建群后让 admin 先打招呼。 */
  greet: boolean = true;
}

/** `pin-order` 请求体（US6；桌面 `sidebar.js:929` 的 `{ moveId, targetId, position, sectionId, baseOrder }`）。 */
class PinOrderParams {
  moveId: string = '';
  targetId: string = '';
  position: string = '';
  /** `null` = 未分组（必须真发，host 用它校验落点分区）；`undefined` 不可能出现（类字段直填）。 */
  sectionId: string | null = null;
  /** 客户端可见的置顶 id 序（host 平局裁决用）；空数组时不发。 */
  baseOrder?: string[];
}

/** `section-order` 请求体（US6；`{ ids }`）。 */
class SectionOrderParams {
  ids: string[] = [];
}

class PathParams {
  path: string = '';
}

class OwnerParams {
  botId?: string;
  roomId?: string;
}

class MemoryAskParams {
  botId?: string;
  roomId?: string;
  text: string = '';
}

class MemoryEntryParams {
  botId?: string;
  roomId?: string;
  scope: string = '';
  topic: string = '';
  text: string = '';
  next?: string;
}

class ScheduleCreateParams {
  /** `{botId}` 或 `{roomId}`。 */
  target: Object = new Object();
  title: string = '';
  prompt: string = '';
  /** `{kind:'at'|'daily'|'weekly'|'every', …}`。 */
  when: Object = new Object();
}

class SchedulePauseParams {
  sessionId: string = '';
  id: string = '';
  active: boolean = false;
}

class ScheduleDeleteParams {
  sessionId: string = '';
  id: string = '';
}

class ProviderKeyParams {
  provider: string = '';
  /** `null` = 清除 key。 */
  value: string | null = null;
}

export class ProviderAddParams {
  custom?: boolean;
  provider: string = '';
  name?: string;
  baseURL?: string;
  api?: string;
  key?: string;
  models?: string[];
}

class ProviderParams {
  provider: string = '';
}

class ProviderDraftParams {
  baseURL: string = '';
  api: string = '';
  key: string = '';
}

class ConnectorIdParams {
  id: string = '';
}

/** `connector-connect` 的三种登录材料：无、`key`、`token`（`settings-pages.tsx:504`）。 */
class ConnectorConnectParams {
  id: string = '';
  key?: string;
  token?: string;
}

class ConnectorClientParams {
  id: string = '';
  clientId: string = '';
  clientSecret?: string;
}

class ConnectorCodeParams {
  id: string = '';
  input: string = '';
}

export class CapabilitySaveParams {
  name: string = '';
  originalName?: string;
  kind: string = '';
  description?: string;
  transport?: string;
  command?: string;
  args?: string[];
  /** 纯 JSON 对象（`JSON.stringify` 直传，不能用 Map）。 */
  env?: Object;
  url?: string;
  /** 纯 JSON 对象。 */
  headers?: Object;
  content?: string;
  items?: string[];
}

class NameParams {
  name: string = '';
}

class BotIdParams {
  botId: string = '';
}

class TimeZoneParams {
  timeZone: string = '';
}

class RefParams {
  ref: string = '';
}

class SecretNameParams {
  name: string = '';
}

class SecretValueParams {
  name: string = '';
  value: string = '';
}

// ---------------------------------------------------------------- 客户端

export class MgmtApi {
  private env: ApiEnv;

  constructor(env: ApiEnv) {
    this.env = env;
  }

  // ------------------------------------------------------------ Bot

  /**
   * `update-bot`：按字段改名/改模型/改头像等。host 会把整份 patch 合进 Bot。
   *
   * 请求体由 `applyBotPatch` 显式构造（不能用 patch 对象直传）：`private` 是 ArkTS
   * 保留字，`BotPatch` 里只能叫 `isPrivate`，键名必须手工映射。
   */
  async updateBot(id: string, patch: BotPatch): Promise<void> {
    const body: Record<string, PatchValue> = applyBotPatch(id, patch);
    await callWrite(this.env, 'update-bot', body);
  }

  async setMain(id: string, main: boolean): Promise<void> {
    const params = new SetMainParams();
    params.id = id;
    params.main = main;
    await callWrite(this.env, 'set-main', params);
  }

  async botCapability(botId: string, name: string, attached: boolean): Promise<void> {
    const params = new BotCapabilityParams();
    params.botId = botId;
    params.name = name;
    params.attached = attached;
    await callWrite(this.env, 'bot-capability', params);
  }

  async createBot(name: string, color: string, shape: string, model: string): Promise<Bot> {
    const params = new CreateBotParams();
    params.name = name;
    params.color = color;
    const avatar = new AvatarPatch();
    avatar.shape = shape;
    params.avatar = avatar;
    if (model.length > 0) {
      params.model = model;
    }
    const answer = await callWrite(this.env, 'create-bot', params);
    return parseBot(answer.value);
  }

  async deleteBot(id: string): Promise<void> {
    const params = new IdParams();
    params.id = id;
    await callWrite(this.env, 'delete-bot', params);
  }

  async duplicateBot(id: string): Promise<Bot> {
    const params = new IdParams();
    params.id = id;
    const answer = await callWrite(this.env, 'duplicate-bot', params);
    return parseBot(answer.value);
  }

  // ------------------------------------------------------------ 群

  async createRoom(members: string[], admin: string): Promise<Room> {
    const params = new CreateRoomParams();
    params.members = members;
    params.admin = admin;
    params.greet = true;
    const answer = await callWrite(this.env, 'create-room', params);
    return parseRoom(answer.value);
  }

  /** `update-room`：改名/改管理员/改群头像等。请求体同样显式构造，见 `applyRoomPatch`。 */
  async updateRoom(id: string, patch: RoomPatch): Promise<void> {
    const body: Record<string, PatchValue> = applyRoomPatch(id, patch);
    await callWrite(this.env, 'update-room', body);
  }

  async deleteRoom(id: string): Promise<void> {
    const params = new IdParams();
    params.id = id;
    await callWrite(this.env, 'delete-room', params);
  }

  // ------------------------------------------------------------ 侧栏置顶 / 分区（US6）

  /**
   * `pin-order`（host `channel.js` sidebar 域 → `roster.js reorderPinned`，桌面端
   * `sidebar.js:929` 的拖拽落点发送形状）：把 `moveId` 移到 `targetId` 的
   * `position`（'before' | 'after'）侧。host 在 `withSidebarLock` 里按 live 状态
   * 重算并**事务性**落盘（stage/commit，失败回滚），回包带新 state，
   * `callWrite` 已顺带给 `TeamStore.applyState` —— 列表顺序随回包刷新。
   *
   * - `sectionId`：目标所在分区（`null` = 未分组）。桌面端恒带上（host 用来校验
   *   「落点还在预期分区」，锚点被并发挪走时按无效丢弃）；
   * - `baseOrder`：客户端可见的目标分区置顶 id 序（拖动项 + 锚点含在内），
   *   host 只拿它做无 `pinOrder` 项的平局裁决，真值以 host live 状态重算为准
   *   —— 这就是「intent-based 移动」：手机只发意图，不写序号。
   */
  async pinOrder(moveId: string, targetId: string, position: string, sectionId: string | null,
    baseOrder: string[]): Promise<void> {
    const params = new PinOrderParams();
    params.moveId = moveId;
    params.targetId = targetId;
    params.position = position;
    params.sectionId = sectionId;
    if (baseOrder.length > 0) {
      params.baseOrder = baseOrder;
    }
    await callWrite(this.env, 'pin-order', params);
  }

  /**
   * `section-order`（host `channel.js` → `roster.js reorderSections`）：整表重排
   * 分区顺序。桌面端 `sidebar.js` 的分区拖拽发送形状；**仅声明未调用**
   * （RN 移动端 `TeamList.tsx` 不渲染分区头、无分区拖拽 UI，本端对齐 RN 只做
   * 平铺列表），保留以对齐端点表（同 `providerSave` 的 gated 先例）。
   */
  async sectionOrder(ids: string[]): Promise<void> {
    const params = new SectionOrderParams();
    params.ids = ids;
    await callWrite(this.env, 'section-order', params);
  }

  // ------------------------------------------------------------ 工作区 / 目录

  async teamWorkspace(path: string): Promise<void> {
    const params = new PathParams();
    params.path = path;
    await callWrite(this.env, 'team-workspace', params);
  }

  async folders(): Promise<FoldersInfo> {
    const raw = await callRead(this.env, 'folders', new Object());
    return parseFoldersInfo(raw);
  }

  async folderList(path: string): Promise<FolderList> {
    const params = new PathParams();
    params.path = path;
    const raw = await callRead(this.env, 'folder-list', params);
    return parseFolderList(raw);
  }

  // ------------------------------------------------------------ 记忆

  /**
   * `memory-view`（`memory.js:3116`）：整份记忆面板（条目 / 摘要 / 大小 / 上限 / 可切换归属）。
   *
   * 返回**强类型** `MemoryView`：形状知识只在 `Parse.parseMemoryView` 一处，页面直接用字段，
   * 不要再 `parseMemoryView(await …)` 二次解析（那会把已解析的对象当原始包再拆一遍）。
   */
  async memoryView(botId: string, roomId: string): Promise<MemoryView> {
    const raw = await callRead(this.env, 'memory-view', ownerOf(botId, roomId));
    return parseMemoryView(raw);
  }

  /** `memory-ask`：回答 + 改动列表 + 最新一份 `view`（同一份 `MemoryView` 形状）。 */
  async memoryAsk(botId: string, roomId: string, text: string): Promise<MemoryAskView> {
    const params = new MemoryAskParams();
    params.text = text;
    if (roomId.length > 0) {
      params.roomId = roomId;
    } else {
      params.botId = botId;
    }
    const raw = await callRead(this.env, 'memory-ask', params);
    return parseMemoryAskView(raw);
  }

  async memoryAdd(botId: string, roomId: string, scope: string, topic: string, text: string): Promise<void> {
    const params = new MemoryEntryParams();
    if (roomId.length > 0) {
      params.roomId = roomId;
    } else {
      params.botId = botId;
    }
    params.scope = scope;
    params.topic = topic;
    params.text = text;
    await callWrite(this.env, 'memory-add', params);
  }

  async memoryEdit(botId: string, roomId: string, scope: string, topic: string, text: string, next: string): Promise<void> {
    const params = new MemoryEntryParams();
    if (roomId.length > 0) {
      params.roomId = roomId;
    } else {
      params.botId = botId;
    }
    params.scope = scope;
    params.topic = topic;
    params.text = text;
    params.next = next;
    await callWrite(this.env, 'memory-edit', params);
  }

  async memoryForget(botId: string, roomId: string, scope: string, topic: string, text: string): Promise<void> {
    const params = new MemoryEntryParams();
    if (roomId.length > 0) {
      params.roomId = roomId;
    } else {
      params.botId = botId;
    }
    params.scope = scope;
    params.topic = topic;
    params.text = text;
    await callWrite(this.env, 'memory-forget', params);
  }

  // ------------------------------------------------------------ 计划任务

  /**
   * `schedules`（`schedules.js:380-443`）：可用性 + 是否支持暂停 + 任务列表。
   *
   * 返回**强类型** `SchedulesView`：形状知识只在 `Parse.parseSchedulesView` 一处，
   * 页面直接用字段，不要再 `parseSchedulesView(await …)` 二次解析。
   */
  async schedules(): Promise<SchedulesView> {
    const raw = await callRead(this.env, 'schedules', new Object());
    return parseSchedulesView(raw);
  }

  async scheduleCreate(target: Object, title: string, prompt: string, when: Object): Promise<void> {
    const params = new ScheduleCreateParams();
    params.target = target;
    params.title = title;
    params.prompt = prompt;
    params.when = when;
    await callWrite(this.env, 'schedule-create', params);
  }

  async schedulePause(sessionId: string, id: string, active: boolean): Promise<void> {
    const params = new SchedulePauseParams();
    params.sessionId = sessionId;
    params.id = id;
    params.active = active;
    await callWrite(this.env, 'schedule-pause', params);
  }

  async scheduleDelete(sessionId: string, id: string): Promise<void> {
    const params = new ScheduleDeleteParams();
    params.sessionId = sessionId;
    params.id = id;
    await callWrite(this.env, 'schedule-delete', params);
  }

  // ------------------------------------------------------------ 供应商

  /** `providers`：可用性 + 协议列表 + 已配置的供应商 + 可新增的供应商。 */
  async providers(): Promise<ProvidersView> {
    const raw = await callRead(this.env, 'providers', new Object());
    return parseProvidersView(raw);
  }

  /** `value === null` 表示清除该供应商的 key（`settings-pages.tsx:176`）。 */
  async providerKey(provider: string, value: string | null): Promise<void> {
    const params = new ProviderKeyParams();
    params.provider = provider;
    params.value = value;
    await callWrite(this.env, 'provider-key', params);
  }

  /** 已知供应商：只给 `provider` + `key`；自定义：`custom: true` + 名称/地址/协议/模型。 */
  async providerAdd(params: ProviderAddParams): Promise<void> {
    await callWrite(this.env, 'provider-add', params);
  }

  async providerRemove(provider: string): Promise<void> {
    const params = new ProviderParams();
    params.provider = provider;
    await callWrite(this.env, 'provider-remove', params);
  }

  /** 仅声明未调用（`gated.ts:4`），保留以对齐端点表。 */
  async providerSave(baseURL: string, api: string, key: string): Promise<void> {
    const params = new ProviderDraftParams();
    params.baseURL = baseURL;
    params.api = api;
    params.key = key;
    await callWrite(this.env, 'provider-save', params);
  }

  /** 待核实：回包是 `[{name}]`（`settings-pages.tsx:122` 用它挑模型），这里原样返回。 */
  async providerModels(baseURL: string, api: string, key: string): Promise<Object> {
    const params = new ProviderDraftParams();
    params.baseURL = baseURL;
    params.api = api;
    params.key = key;
    return callWrite(this.env, 'provider-models', params).then((answer: StateAnswer): Object => answer.value);
  }

  // ------------------------------------------------------------ 连接器
  // 待核实：`connector-*` 回包可能是 `true` 或一张待办 view（`settings-pages.tsx:294-521`）。

  /**
   * `connector-connect`：`key` / `token` 是两种登录材料，空串表示不带该字段
   * （RN `settings-pages.tsx:504`：`mode === 'key' ? {id, key} : {id, token}`；
   * `connect-now` / `oauth-signin` 只发 `{id}`，`settings-pages.tsx:340-342`）。
   */
  async connectorConnect(id: string, key: string, token: string): Promise<Object> {
    const params = new ConnectorConnectParams();
    params.id = id;
    if (key.length > 0) {
      params.key = key;
    }
    if (token.length > 0) {
      params.token = token;
    }
    return callRead(this.env, 'connector-connect', params);
  }

  async connectorDisconnect(id: string): Promise<void> {
    const params = new ConnectorIdParams();
    params.id = id;
    await callWrite(this.env, 'connector-disconnect', params);
  }

  async connectorRetry(id: string): Promise<void> {
    const params = new ConnectorIdParams();
    params.id = id;
    await callWrite(this.env, 'connector-retry', params);
  }

  async connectorCancel(id: string): Promise<void> {
    const params = new ConnectorIdParams();
    params.id = id;
    await callWrite(this.env, 'connector-cancel', params);
  }

  async connectorClient(id: string, clientId: string, clientSecret: string): Promise<Object> {
    const params = new ConnectorClientParams();
    params.id = id;
    params.clientId = clientId;
    if (clientSecret.length > 0) {
      params.clientSecret = clientSecret;
    }
    return callRead(this.env, 'connector-client', params);
  }

  async connectorSignInCode(id: string, input: string): Promise<void> {
    const params = new ConnectorCodeParams();
    params.id = id;
    params.input = input;
    await callWrite(this.env, 'connector-sign-in-code', params);
  }

  // ------------------------------------------------------------ 能力

  async capabilitySave(params: CapabilitySaveParams): Promise<void> {
    await callWrite(this.env, 'capability-save', params);
  }

  async capabilityApprove(name: string): Promise<void> {
    const params = new NameParams();
    params.name = name;
    await callWrite(this.env, 'capability-approve', params);
  }

  async capabilityDelete(name: string): Promise<void> {
    const params = new NameParams();
    params.name = name;
    await callWrite(this.env, 'capability-delete', params);
  }

  // ------------------------------------------------------------ 用量 / 模型档位

  async usage(timeZone: string): Promise<UsageView> {
    const params = new TimeZoneParams();
    params.timeZone = timeZone;
    const raw = await callRead(this.env, 'usage', params);
    return parseUsageView(raw);
  }

  async usageSummary(botId: string): Promise<UsageSummary> {
    const params = new BotIdParams();
    params.botId = botId;
    const raw = await callRead(this.env, 'usage-summary', params);
    return parseUsageSummary(raw);
  }

  async runStats(botId: string): Promise<RunStats> {
    const params = new BotIdParams();
    params.botId = botId;
    const raw = await callRead(this.env, 'run-stats', params);
    return parseRunStats(raw);
  }

  async efforts(ref: string): Promise<EffortsView> {
    const params = new RefParams();
    params.ref = ref;
    const raw = await callRead(this.env, 'efforts', params);
    return parseEfforts(raw);
  }

  // ------------------------------------------------------------ 诊断

  async diagnostics(): Promise<DiagnosticsView> {
    const raw = await callRead(this.env, 'diagnostics', new Object());
    return parseDiagnostics(raw);
  }

  /** `diagnostics-log` 直接回一段文本（host 回 string，不是对象）。 */
  async diagnosticsLog(): Promise<string> {
    const raw = await callRead(this.env, 'diagnostics-log', new Object());
    if (typeof raw === 'string') {
      return raw as string;
    }
    return fieldStr(raw, 'text');
  }

  async diagnosticsClear(): Promise<void> {
    await callWrite(this.env, 'diagnostics-clear', new Object());
  }

  // ------------------------------------------------------------ 密钥（管理页写入，受门控）

  /**
   * `secret-set` 的管理页语义：**不带 `requestId`**，只给 `{name, value}`
   * （RN `manage.tsx:1199` 的 `run('secret-set', { name, value })`）。
   *
   * 与 `UpdateApi.secretSet(requestId, name, value)` 是同一个端点的两条分支：
   * 带 `requestId` = 回答聊天里弹出的密钥请求；不带 = 管理页新建一条密钥。
   */
  async secretSet(name: string, value: string): Promise<void> {
    const params = new SecretValueParams();
    params.name = name;
    params.value = value;
    await callWrite(this.env, 'secret-set', params);
  }

  async secretDelete(name: string): Promise<void> {
    const params = new SecretNameParams();
    params.name = name;
    await callWrite(this.env, 'secret-delete', params);
  }

  /**
   * `secret-update`：电脑端**只改 `scope` / `purpose`，忽略 `value`**
   * （`ds-bot/src/host/secrets.js:1627`），所以改名/改值要删掉再新建。
   * 本方法保留 `value` 字段只是为了结构对齐，改值不会生效 —— 别指望它。
   * 仅声明未调用（`gated.ts:5`）。
   */
  async secretUpdate(name: string, value: string): Promise<void> {
    const params = new SecretValueParams();
    params.name = name;
    params.value = value;
    await callWrite(this.env, 'secret-update', params);
  }
}

// ---------------------------------------------------------------- 入参辅助

/**
 * 写请求体的值域：JSON 里的 `string|number|boolean|null` 与嵌套对象/数组。
 * 用 `Record` 而不是 `class` 是为了能把键名叫 `private`（ArkTS 保留字，进不了属性名）。
 */
type PatchValue = string | number | boolean | null | Object;

/**
 * patch → `update-bot` 的请求体：`id` 与 patch 字段同层（host 直接当 patch 用）。
 *
 * **「省略」与「发 null」必须分清**：`undefined` 的键**根本不写进 body**（`JSON.stringify`
 * 也不会输出），`null` 的键**一定写进去**让 host 看到「回默认」。两者混淆会导致
 * 「点保存顺手把档位清空」。
 */
function applyBotPatch(id: string, patch: BotPatch): Record<string, PatchValue> {
  const body: Record<string, PatchValue> = {};
  body['id'] = id;
  if (patch.name !== undefined) {
    body['name'] = patch.name;
  }
  if (patch.role !== undefined) {
    body['role'] = patch.role;
  }
  if (patch.color !== undefined) {
    body['color'] = patch.color;
  }
  if (patch.avatar !== undefined) {
    body['avatar'] = patch.avatar;
  }
  if (patch.model !== undefined) {
    body['model'] = patch.model;
  }
  // `effort`：`string` = 换档位，`null` = 回默认（必须真的发出去），没提到就不发。
  if (patch.effort !== undefined) {
    body['effort'] = patch.effort;
  }
  if (patch.permission !== undefined) {
    body['permission'] = patch.permission;
  }
  if (patch.browser !== undefined) {
    body['browser'] = patch.browser;
  }
  if (patch.workDir !== undefined) {
    body['workDir'] = patch.workDir;
  }
  if (patch.instructions !== undefined) {
    body['instructions'] = patch.instructions;
  }
  if (patch.main !== undefined) {
    body['main'] = patch.main;
  }
  if (patch.pinned !== undefined) {
    body['pinned'] = patch.pinned;
  }
  if (patch.hidden !== undefined) {
    body['hidden'] = patch.hidden;
  }
  // ArkTS 侧 `isPrivate` → 线上键 `private`（`roster.js:885/909` 读的就是 `patch.private`）。
  if (patch.isPrivate !== undefined) {
    body['private'] = patch.isPrivate;
  }
  return body;
}

/** patch → `update-room` 的请求体，语义同 `applyBotPatch`（`undefined` 省略 / `null` 发出）。 */
function applyRoomPatch(id: string, patch: RoomPatch): Record<string, PatchValue> {
  const body: Record<string, PatchValue> = {};
  body['id'] = id;
  if (patch.name !== undefined) {
    body['name'] = patch.name;
  }
  if (patch.mode !== undefined) {
    body['mode'] = patch.mode;
  }
  if (patch.members !== undefined) {
    body['members'] = patch.members;
  }
  if (patch.notice !== undefined) {
    body['notice'] = patch.notice;
  }
  if (patch.workDir !== undefined) {
    body['workDir'] = patch.workDir;
  }
  // 群头像：Host 只认 `image`（`data:` URL），见 `RoomPatch.avatar` 的注释。
  if (patch.avatar !== undefined) {
    body['avatar'] = patch.avatar;
  }
  // `admin`：`string` = 换管理员，`null` = 取消管理员（「群不能没有管理员」由 host 拦）。
  if (patch.admin !== undefined) {
    body['admin'] = patch.admin;
  }
  if (patch.pinned !== undefined) {
    body['pinned'] = patch.pinned;
  }
  if (patch.hidden !== undefined) {
    body['hidden'] = patch.hidden;
  }
  return body;
}

function ownerOf(botId: string, roomId: string): Object {
  const owner = new OwnerParams();
  if (roomId.length > 0) {
    owner.roomId = roomId;
  } else {
    owner.botId = botId;
  }
  return owner;
}
