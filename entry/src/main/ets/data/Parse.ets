// `state` / 各端点回包的解析层（ADR-2 的 T0-T5 分层）。
//
// 核心约定：**先产 `RawTeam`（字段全可选，语义与 RN 的 TeamState 一致），再逐块决定是否覆盖。**
// 只有 host 本次真的带上来的块才会被写进 `TeamState`；没带的块保持 `undefined`，
// 由 Merge.ets 回退到上一份快照。这是 `unchanged` 增量轮询不丢卡片的前提。
//
// 本文件是唯一允许出现 `Record<string, Object>` 的解析入口。

import {
  Agent, Approval, ApprovalDetail, AvatarAnswer, AvatarInfo, BlueprintNode, Bot, BotBlocked, BotFailure,
  BotTail, BotTask, BrowserFrame, BrowserHold, BtwCard, BtwEntry, CapabilityItem, CapabilityStatus, ChatFileRef,
  ChatImageRef, ChatItem,
  ChatPage, ComputerAsk, ComputerLive, ConnectorAuth, ConnectorClient, ConnectorPending, ConnectorRequest,
  ConnectorRow, ConnectorsView, ContextPressure, DiagEntry, DiagnosticsView, EffortChoice, EffortsView, FileChunk,
  FolderCrumb, FolderEntry, FolderList, FolderListEntry, FoldersInfo, Hello, ImageBlob, ImageLimits, Inbox, InboxCounts, InboxItem,
  LearningEdit, LearningProposal, MailAttachment, MailRequest, MemoryAskView, MemoryEntryView, MemoryPlaceView,
  MemorySummaryView, MemoryView, ModelRef, NoticeEntry, NoticesPage, Question,
  QuestionOption, PermissionOption, PermissionPreset, Room, RunStats, RunTokenUsage, SecretRequest, SecretView, SessionStats, ShownView, SideChat, StageUploadAck, TextFile,
  ScheduleTaskView, SchedulesView, UpdateCheck, UpdateInfo,
  ProviderItemView, ProviderModelView, ProviderOptionView, ProvidersView,
  UsageModelRef, UsageModelTotals, UsageOwner, UsageRow, UsageSummary, UsageTotals, UsageView, WaitingState, WorkBot,
  WorkRoom, WorkState, TeamPrefs, TeamState, Section,
  LocalAgentsView, LocalAgentDetected, LocalAgentProfile, LocalAgentCustom, LocalAgentModels, LocalAgentModel
} from './Models';

// ---------------------------------------------------------------- Raw 形状

interface RawTeam {
  revision?: number;
  unchanged?: boolean;
  liveKey?: string;
  bots?: Object[];
  rooms?: Object[];
  agents?: Object[];
  /** 侧栏分区（US6；host view 的 `sections: state.sections ?? []`）。 */
  sections?: Object[];
  mainBotId?: string | null;
  mainBotIds?: Object[];
  models?: Object[];
  defaultModel?: string;
  memory?: boolean;
  questions?: Record<string, Object>;
  views?: Record<string, Object>;
  secretRequests?: Record<string, Object>;
  connectorRequests?: Record<string, Object>;
  /** `state.secrets`：管理页「密钥」列表（`channel.js` 的 `secrets: rt.secretsView()`）。 */
  secrets?: Object[];
  mailRequests?: Record<string, Object>;
  learning?: Record<string, Object>;
  connectors?: Object;
  capabilities?: Object[];
  browserHolds?: Record<string, Object>;
  computerLive?: Object;
  inbox?: Object | null;
  btwCards?: Record<string, Object>;
  sideChats?: Record<string, Object>;
  capabilityStatuses?: Record<string, Object>;
  workspace?: string;
  dataPath?: string;
  version?: string;
  work?: Object;
  activity?: Record<string, Object>;
  botTails?: Record<string, Object>;
  exchangeTurns?: Record<string, Object>;
  prefs?: Object;
  /** 权限三档目录（`channel.js:480`；电脑端没有预设时给 `null`）。 */
  permissions?: Object;
  /** v0.4.15（RN `connection.ts:184`）：主机只读原因串（null = 非只读）。 */
  readOnly?: string;
  /** 附件大小上限（RN `connection.ts:214` 的 `team.imageLimits`）。 */
  imageLimits?: Object;
}

// ---------------------------------------------------------------- 基础读值

function readStr(value: Object | undefined): string {
  if (typeof value === 'string') {
    return value as string;
  }
  return '';
}

function readNum(value: Object | undefined): number {
  if (typeof value === 'number') {
    return value as number;
  }
  return 0;
}

function readBool(value: Object | undefined): boolean {
  if (typeof value === 'boolean') {
    return value as boolean;
  }
  return false;
}

/** 可选数字：只在 host 真带了数字时返回，否则 `undefined`（`pinOrder` 之类「没排名」哨兵）。 */
function readOptNum(value: Object | undefined): number | undefined {
  return typeof value === 'number' ? (value as number) : undefined;
}

/** 可选字符串：同 `readOptNum` 的「没带」哨兵语义（`sectionId` 之类）。 */
function readOptStr(value: Object | undefined): string | undefined {
  return typeof value === 'string' ? (value as string) : undefined;
}

function readStrList(value: Object | undefined): string[] {
  if (!Array.isArray(value)) {
    return [];
  }
  const list = value as Object[];
  const out: string[] = [];
  for (let i = 0; i < list.length; i += 1) {
    const entry = list[i];
    if (typeof entry === 'string') {
      out.push(entry as string);
    }
  }
  return out;
}

/** 数字数组（`schedule.weekdays` 之类）；非数字项跳过。 */
function readNumList(value: Object | undefined): number[] {
  if (!Array.isArray(value)) {
    return [];
  }
  const list = value as Object[];
  const out: number[] = [];
  for (let i = 0; i < list.length; i += 1) {
    const entry = list[i];
    if (typeof entry === 'number') {
      out.push(entry as number);
    }
  }
  return out;
}

function readObjectList(value: Object | undefined): Object[] {
  if (!Array.isArray(value)) {
    return [];
  }
  return value as Object[];
}

/** 取字典里的键（`Object.keys` 是本工程已验证可用的写法）。 */
function keysOf(map: Record<string, Object> | undefined): string[] {
  if (map === undefined) {
    return [];
  }
  return Object.keys(map);
}

/** 取字典里的一项；缺失返回 undefined（`null` 也当缺失）。 */
export function at(map: Record<string, Object>, key: string): Object | undefined {
  const value = map[key] as Object | null;
  if (value === null) {
    return undefined;
  }
  return value as Object | undefined;
}

function isRecord(value: Object | undefined): boolean {
  return value !== undefined && !Array.isArray(value) && typeof value === 'object';
}

export function asRecord(value: Object): Record<string, Object> {
  return value as Record<string, Object>;
}

// ---------------------------------------------------------------- 值对象

export function parseAvatar(raw: Object | undefined): AvatarInfo | undefined {
  if (raw === undefined || !isRecord(raw)) {
    return undefined;
  }
  const r = asRecord(raw);
  const avatar = new AvatarInfo();
  avatar.shape = readStr(at(r, 'shape'));
  avatar.image = readStr(at(r, 'image'));
  avatar.imageRef = readStr(at(r, 'imageRef'));
  return avatar;
}

export function parseAvatarAnswer(raw: Object): AvatarAnswer {
  const r = asRecord(raw);
  const answer = new AvatarAnswer();
  answer.ref = readStr(at(r, 'ref'));
  answer.image = readStr(at(r, 'image'));
  return answer;
}

export function parseHello(raw: Object): Hello {
  const r = asRecord(raw);
  const hello = new Hello();
  const api = at(r, 'api');
  hello.api = typeof api === 'number' ? (api as number) : null;
  hello.capabilities = readStrList(at(r, 'capabilities'));
  hello.boot = readStr(at(r, 'boot'));
  hello.seq = readNum(at(r, 'seq'));
  const revision = at(r, 'revision');
  if (typeof revision === 'number') {
    hello.revision = revision as number;
  }
  // `readOnly` 在 host 上可为 `null`（非只读），`null` 一律折成 false。
  hello.readOnly = readBool(at(r, 'readOnly'));
  // `memory` 缺省视为启用（老主机不带该字段）。
  const memory = at(r, 'memory');
  hello.memory = typeof memory === 'boolean' ? (memory as boolean) : true;
  return hello;
}

export function parseModelRef(raw: Object): ModelRef {
  const r = asRecord(raw);
  const model = new ModelRef();
  model.ref = readStr(at(r, 'ref'));
  model.name = readStr(at(r, 'name'));
  model.provider = readStr(at(r, 'provider'));
  model.providerName = readStr(at(r, 'providerName'));
  return model;
}

// ---------------------------------------------------------------- Bot / Room / Agent

function parseBotTask(raw: Object): BotTask {
  const r = asRecord(raw);
  const task = new BotTask();
  task.id = readStr(at(r, 'id'));
  task.title = readStr(at(r, 'title'));
  task.status = readStr(at(r, 'status'));
  task.sessionId = readStr(at(r, 'sessionId'));
  const roomId = at(r, 'roomId');
  task.roomId = typeof roomId === 'string' ? (roomId as string) : undefined;
  const origin = at(r, 'origin');
  task.origin = typeof origin === 'string' ? (origin as string) : undefined;
  task.startedAt = readNum(at(r, 'startedAt'));
  task.updatedAt = readNum(at(r, 'updatedAt'));
  task.endedAt = readNum(at(r, 'endedAt'));
  task.summary = readStr(at(r, 'summary'));
  task.error = readStr(at(r, 'error'));
  task.running = readBool(at(r, 'running'));
  return task;
}

function parseBotBlocked(raw: Object): BotBlocked {
  const r = asRecord(raw);
  const blocked = new BotBlocked();
  blocked.code = readStr(at(r, 'code'));
  blocked.status = readNum(at(r, 'status'));
  blocked.provider = readStr(at(r, 'provider'));
  blocked.at = readNum(at(r, 'at'));
  const roomId = at(r, 'roomId');
  blocked.roomId = typeof roomId === 'string' ? (roomId as string) : undefined;
  const sessionId = at(r, 'sessionId');
  blocked.sessionId = typeof sessionId === 'string' ? (sessionId as string) : undefined;
  return blocked;
}

function parseBotFailure(raw: Object): BotFailure {
  const r = asRecord(raw);
  const failure = new BotFailure();
  failure.turn = readNum(at(r, 'turn'));
  failure.code = readStr(at(r, 'code'));
  failure.message = readStr(at(r, 'message'));
  failure.provider = readStr(at(r, 'provider'));
  failure.at = readNum(at(r, 'at'));
  return failure;
}

export function parseBot(raw: Object): Bot {
  const r = asRecord(raw);
  const bot = new Bot();
  bot.id = readStr(at(r, 'id'));
  const name = at(r, 'name');
  bot.name = typeof name === 'string' ? (name as string) : bot.id;
  const role = at(r, 'role');
  bot.role = typeof role === 'string' ? (role as string) : undefined;
  bot.permission = readStr(at(r, 'permission'));
  const blocked = at(r, 'blocked');
  bot.blocked = blocked !== undefined && isRecord(blocked) ? parseBotBlocked(blocked) : undefined;
  const failures = at(r, 'failures');
  if (failures !== undefined && isRecord(failures)) {
    const map = asRecord(failures);
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i += 1) {
      const entry = at(map, keys[i]);
      if (entry !== undefined) {
        bot.failures.set(keys[i], parseBotFailure(entry));
      }
    }
  }
  const color = at(r, 'color');
  bot.color = typeof color === 'string' ? (color as string) : undefined;
  bot.avatar = parseAvatar(at(r, 'avatar'));
  bot.model = readStr(at(r, 'model'));
  bot.appliedModel = readStr(at(r, 'appliedModel'));
  bot.capabilities = readStrList(at(r, 'capabilities'));
  bot.browser = readBool(at(r, 'browser'));
  bot.effort = readStr(at(r, 'effort'));
  bot.workDir = readStr(at(r, 'workDir'));
  bot.main = readBool(at(r, 'main'));
  bot.isPrivate = readBool(at(r, 'private'));
  bot.instructions = readStr(at(r, 'instructions'));
  const sessionId = at(r, 'sessionId');
  bot.sessionId = typeof sessionId === 'string' ? (sessionId as string) : undefined;
  bot.parts = readStrList(at(r, 'parts'));
  const tasks = readObjectList(at(r, 'tasks'));
  const taskList: BotTask[] = [];
  for (let i = 0; i < tasks.length; i += 1) {
    taskList.push(parseBotTask(tasks[i]));
  }
  bot.tasks = taskList;
  bot.waiting = readBool(at(r, 'waiting'));
  bot.pinned = readBool(at(r, 'pinned'));
  bot.pinOrder = readOptNum(at(r, 'pinOrder'));
  bot.sectionId = readOptStr(at(r, 'sectionId'));
  bot.hidden = readBool(at(r, 'hidden'));
  bot.createdAt = readNum(at(r, 'createdAt'));
  const lastAt = at(r, 'lastAt');
  bot.lastAt = typeof lastAt === 'number' ? (lastAt as number) : undefined;
  const lastBotAt = at(r, 'lastBotAt');
  bot.lastBotAt = typeof lastBotAt === 'number' ? (lastBotAt as number) : undefined;
  const latestTurn = at(r, 'latestTurn');
  bot.latestTurn = typeof latestTurn === 'number' ? (latestTurn as number) : undefined;
  const preview = at(r, 'preview');
  bot.preview = typeof preview === 'string' ? (preview as string) : undefined;
  return bot;
}

export function parseRoom(raw: Object): Room {
  const r = asRecord(raw);
  const room = new Room();
  room.id = readStr(at(r, 'id'));
  const name = at(r, 'name');
  room.name = typeof name === 'string' ? (name as string) : room.id;
  room.avatar = parseAvatar(at(r, 'avatar'));
  room.workDir = readStr(at(r, 'workDir'));
  const preview = at(r, 'preview');
  room.preview = typeof preview === 'string' ? (preview as string) : undefined;
  const lastAt = at(r, 'lastAt');
  room.lastAt = typeof lastAt === 'number' ? (lastAt as number) : undefined;
  const members = at(r, 'members');
  room.members = Array.isArray(members) ? readStrList(members) : undefined;
  room.admin = readStr(at(r, 'admin'));
  room.mode = readStr(at(r, 'mode'));
  room.notice = readStr(at(r, 'notice'));
  room.named = readBool(at(r, 'named'));
  const sessionId = at(r, 'sessionId');
  room.sessionId = typeof sessionId === 'string' ? (sessionId as string) : undefined;
  room.pinned = readBool(at(r, 'pinned'));
  room.pinOrder = readOptNum(at(r, 'pinOrder'));
  room.sectionId = readOptStr(at(r, 'sectionId'));
  room.hidden = readBool(at(r, 'hidden'));
  room.createdAt = readNum(at(r, 'createdAt'));
  return room;
}

export function parseAgent(raw: Object): Agent {
  const r = asRecord(raw);
  const agent = new Agent();
  agent.id = readStr(at(r, 'id'));
  const name = at(r, 'name');
  agent.name = typeof name === 'string' ? (name as string) : undefined;
  agent.sessions = readStrList(at(r, 'sessions'));
  agent.createdAt = readNum(at(r, 'createdAt'));
  return agent;
}

/** 侧栏分区的一行（US6；RN `connection.ts` 的 `{ id, name?, collapsed?, color? }`）。 */
export function parseSection(raw: Object): Section {
  const r = asRecord(raw);
  const section = new Section();
  section.id = readStr(at(r, 'id'));
  section.name = readOptStr(at(r, 'name'));
  section.collapsed = readBool(at(r, 'collapsed'));
  section.color = readOptStr(at(r, 'color'));
  return section;
}

/**
 * `state.secrets` 的一行（`secrets.js:1215-1235`）。`scope` 在 host 侧是三态
 * （`'all' | string | string[]`），统一成 `string[]`；整个字段缺失时保持空数组。
 */
export function parseSecretView(raw: Object): SecretView {
  const r = asRecord(raw);
  const view = new SecretView();
  view.name = readStr(at(r, 'name'));
  view.description = readStr(at(r, 'description'));
  view.purpose = readStr(at(r, 'purpose'));
  const scope = at(r, 'scope');
  if (typeof scope === 'string') {
    const text = scope as string;
    view.scope = text.length > 0 ? [text] : [];
  } else if (Array.isArray(scope)) {
    view.scope = readStrList(scope as Object);
  }
  view.requestedBy = readStr(at(r, 'requestedBy'));
  view.createdAt = readNum(at(r, 'createdAt'));
  view.updatedAt = readNum(at(r, 'updatedAt'));
  view.kind = readStr(at(r, 'kind'));
  return view;
}

export function parseTeamPrefs(raw: Object): TeamPrefs {
  const r = asRecord(raw);
  const prefs = new TeamPrefs();
  prefs.theme = readStr(at(r, 'theme')) === '' ? 'system' : readStr(at(r, 'theme'));
  prefs.accent = readStr(at(r, 'accent'));
  prefs.layout = readStr(at(r, 'layout'));
  prefs.width = readNum(at(r, 'width'));
  prefs.flatWidth = readNum(at(r, 'flatWidth'));
  const enterToSend = at(r, 'enterToSend');
  prefs.enterToSend = typeof enterToSend === 'boolean' ? (enterToSend as boolean) : true;
  prefs.motion = readStr(at(r, 'motion'));
  prefs.effects = readStr(at(r, 'effects'));
  const colors = at(r, 'usageModelColors');
  if (colors !== undefined && isRecord(colors)) {
    const map = asRecord(colors);
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i += 1) {
      prefs.usageModelColors.set(keys[i], readStr(at(map, keys[i])));
    }
  }
  const themes = at(r, 'themes');
  if (themes !== undefined && isRecord(themes)) {
    prefs.themes = asRecord(themes);
  }
  return prefs;
}

/**
 * 权限三档目录（`state.permissions`）。
 * 电脑端形状：`{ options: [{ value, name }], defaultPreset }`（`permissions.js:19`
 * 的 `permissionCatalog`，经 `channel.js:480` 发出）。RN 没给它定类型，这里按实际形状收。
 */
export function parsePermissionPreset(raw: Object): PermissionPreset {
  const r = asRecord(raw);
  const preset = new PermissionPreset();
  const options = readObjectList(at(r, 'options'));
  for (let i = 0; i < options.length; i += 1) {
    const entry = options[i];
    if (!isRecord(entry)) {
      continue;
    }
    const item = asRecord(entry);
    const option = new PermissionOption();
    option.value = readStr(at(item, 'value'));
    option.name = readStr(at(item, 'name'));
    option.description = readStr(at(item, 'description'));
    // 目录层可能显式标记不可选（`readOnly` 或 `disabled` 两种写法都收）。
    option.readOnly = readBool(at(item, 'readOnly')) || readBool(at(item, 'disabled'));
    preset.options.push(option);
  }
  preset.defaultPreset = readStr(at(r, 'defaultPreset'));
  return preset;
}

// ---------------------------------------------------------------- 卡片块

function parseQuestionOption(raw: Object): QuestionOption {
  const option = new QuestionOption();
  option.label = readStr(at(asRecord(raw), 'label'));
  return option;
}

export function parseQuestion(raw: Object): Question {
  const r = asRecord(raw);
  const question = new Question();
  question.id = readStr(at(r, 'id'));
  question.question = readStr(at(r, 'question'));
  question.detail = readStr(at(r, 'detail'));
  const options = readObjectList(at(r, 'options'));
  const list: QuestionOption[] = [];
  for (let i = 0; i < options.length; i += 1) {
    list.push(parseQuestionOption(options[i]));
  }
  question.options = list;
  question.multiSelect = readBool(at(r, 'multiSelect'));
  return question;
}

export function parseInboxItem(raw: Object): InboxItem {
  const r = asRecord(raw);
  const item = new InboxItem();
  item.id = readStr(at(r, 'id'));
  item.kind = readStr(at(r, 'kind'));
  const group = readStr(at(r, 'group'));
  item.group = group === '' ? 'decide' : group;
  item.ref = readStr(at(r, 'ref'));
  item.at = readNum(at(r, 'at'));
  const botId = at(r, 'botId');
  item.botId = typeof botId === 'string' ? (botId as string) : undefined;
  const roomId = at(r, 'roomId');
  item.roomId = typeof roomId === 'string' ? (roomId as string) : undefined;
  const sessionId = at(r, 'sessionId');
  item.sessionId = typeof sessionId === 'string' ? (sessionId as string) : undefined;
  const taskId = at(r, 'taskId');
  item.taskId = typeof taskId === 'string' ? (taskId as string) : undefined;
  item.text = readStr(at(r, 'text'));
  item.tool = readStr(at(r, 'tool'));
  item.note = readStr(at(r, 'note'));
  item.taskTitle = readStr(at(r, 'taskTitle'));
  item.need = readStr(at(r, 'need'));
  item.connectorId = readStr(at(r, 'connectorId'));
  item.to = readStr(at(r, 'to'));
  item.surface = readStr(at(r, 'surface'));
  item.reason = readStr(at(r, 'reason'));
  item.status = readNum(at(r, 'status'));
  item.provider = readStr(at(r, 'provider'));
  // count/limit 仅在 host 真带了数字时赋值（RN `count ?? limit ?? 0`：0 是真值）。
  const limit = at(r, 'limit');
  if (typeof limit === 'number') {
    item.limit = limit as number;
  }
  const count = at(r, 'count');
  if (typeof count === 'number') {
    item.count = count as number;
  }
  item.proposal = readStr(at(r, 'proposal'));
  return item;
}

export function parseInbox(raw: Object): Inbox {
  const r = asRecord(raw);
  const inbox = new Inbox();
  inbox.count = readNum(at(r, 'count'));
  const counts = at(r, 'counts');
  if (counts !== undefined && isRecord(counts)) {
    const c = asRecord(counts);
    const parsed = new InboxCounts();
    parsed.decide = readNum(at(c, 'decide'));
    parsed.fix = readNum(at(c, 'fix'));
    parsed.suggest = readNum(at(c, 'suggest'));
    inbox.counts = parsed;
  }
  const items = readObjectList(at(r, 'items'));
  const list: InboxItem[] = [];
  for (let i = 0; i < items.length; i += 1) {
    list.push(parseInboxItem(items[i]));
  }
  inbox.items = list;
  return inbox;
}

export function parseApproval(raw: Object): Approval {
  const r = asRecord(raw);
  const approval = new Approval();
  approval.id = readStr(at(r, 'id'));
  approval.sessionId = readStr(at(r, 'sessionId'));
  approval.botId = readStr(at(r, 'botId'));
  const roomId = at(r, 'roomId');
  approval.roomId = typeof roomId === 'string' ? (roomId as string) : undefined;
  const taskId = at(r, 'taskId');
  approval.taskId = typeof taskId === 'string' ? (taskId as string) : undefined;
  approval.taskTitle = readStr(at(r, 'taskTitle'));
  approval.at = readNum(at(r, 'at'));
  approval.tool = readStr(at(r, 'tool'));
  approval.reason = readStr(at(r, 'reason'));
  const detail = at(r, 'detail');
  if (detail !== undefined && isRecord(detail)) {
    const d = asRecord(detail);
    const parsed = new ApprovalDetail();
    parsed.text = readStr(at(d, 'text'));
    parsed.code = readStr(at(d, 'code'));
    approval.detail = parsed;
  }
  const answerable = at(r, 'answerable');
  approval.answerable = typeof answerable === 'boolean' ? (answerable as boolean) : true;
  return approval;
}

export function parseSecretRequest(raw: Object): SecretRequest {
  const r = asRecord(raw);
  const request = new SecretRequest();
  request.id = readStr(at(r, 'id'));
  request.name = readStr(at(r, 'name'));
  // RN 的 scope 是 string | string[]，统一成数组。
  const scope = at(r, 'scope');
  request.scope = typeof scope === 'string' ? [scope as string] : readStrList(scope);
  request.status = readStr(at(r, 'status'));
  // RN `dock.tsx:256` 用 `kind === 'allow'` 区分两种模式；host 会发这个字段。
  request.kind = readStr(at(r, 'kind'));
  const purpose = at(r, 'purpose');
  request.purpose = typeof purpose === 'string' ? (purpose as string) : undefined;
  const roomId = at(r, 'roomId');
  request.roomId = typeof roomId === 'string' ? (roomId as string) : undefined;
  const sessionId = at(r, 'sessionId');
  request.sessionId = typeof sessionId === 'string' ? (sessionId as string) : undefined;
  return request;
}

export function parseConnectorRequest(raw: Object): ConnectorRequest {
  const r = asRecord(raw);
  const request = new ConnectorRequest();
  request.id = readStr(at(r, 'id'));
  request.connectorId = readStr(at(r, 'connectorId'));
  request.name = readStr(at(r, 'name'));
  request.purpose = readStr(at(r, 'purpose'));
  request.callId = readStr(at(r, 'callId'));
  request.sessionId = readStr(at(r, 'sessionId'));
  request.status = readStr(at(r, 'status'));
  return request;
}

function parseMailAttachment(raw: Object): MailAttachment {
  const r = asRecord(raw);
  const attachment = new MailAttachment();
  attachment.name = readStr(at(r, 'name'));
  attachment.path = readStr(at(r, 'path'));
  attachment.size = readNum(at(r, 'size'));
  return attachment;
}

export function parseMailRequest(raw: Object): MailRequest {
  const r = asRecord(raw);
  const request = new MailRequest();
  request.id = readStr(at(r, 'id'));
  request.sessionId = readStr(at(r, 'sessionId'));
  request.to = readStr(at(r, 'to'));
  request.cc = readStr(at(r, 'cc'));
  request.bcc = readStr(at(r, 'bcc'));
  request.subject = readStr(at(r, 'subject'));
  request.body = readStr(at(r, 'body'));
  // attachments 既可能是路径字符串，也可能是 {name,path,size}。
  const rawAttachments = readObjectList(at(r, 'attachments'));
  const attachments: MailAttachment[] = [];
  for (let i = 0; i < rawAttachments.length; i += 1) {
    const entry = rawAttachments[i];
    if (typeof entry === 'string') {
      const plain = new MailAttachment();
      plain.path = entry as string;
      attachments.push(plain);
    } else {
      attachments.push(parseMailAttachment(entry));
    }
  }
  request.attachments = attachments;
  const details = readObjectList(at(r, 'attachmentDetails'));
  const detailList: MailAttachment[] = [];
  for (let i = 0; i < details.length; i += 1) {
    detailList.push(parseMailAttachment(details[i]));
  }
  request.attachmentDetails = detailList;
  request.status = readStr(at(r, 'status'));
  return request;
}

function parseLearningEdit(raw: Object): LearningEdit {
  const r = asRecord(raw);
  const edit = new LearningEdit();
  edit.op = readStr(at(r, 'op'));
  edit.old = readStr(at(r, 'old'));
  edit.text = readStr(at(r, 'text'));
  edit.why = readStr(at(r, 'why'));
  return edit;
}

export function parseLearningProposal(raw: Object, botId: string): LearningProposal {
  const r = asRecord(raw);
  const proposal = new LearningProposal();
  proposal.id = readStr(at(r, 'id'));
  proposal.botId = readStr(at(r, 'botId')) === '' ? botId : readStr(at(r, 'botId'));
  proposal.kind = readStr(at(r, 'kind'));
  proposal.action = readStr(at(r, 'action'));
  proposal.name = readStr(at(r, 'name'));
  proposal.description = readStr(at(r, 'description'));
  proposal.content = readStr(at(r, 'content'));
  const previous = at(r, 'previous');
  if (previous !== undefined && isRecord(previous)) {
    proposal.previousContent = readStr(at(asRecord(previous), 'content'));
  }
  proposal.why = readStr(at(r, 'why'));
  proposal.folder = readStr(at(r, 'folder'));
  const edits = readObjectList(at(r, 'edits'));
  const list: LearningEdit[] = [];
  for (let i = 0; i < edits.length; i += 1) {
    list.push(parseLearningEdit(edits[i]));
  }
  proposal.edits = list;
  return proposal;
}

export function parseBtwCard(raw: Object): BtwCard {
  const r = asRecord(raw);
  const card = new BtwCard();
  card.id = readStr(at(r, 'id'));
  card.partId = readStr(at(r, 'partId'));
  card.question = readStr(at(r, 'question'));
  card.answer = readStr(at(r, 'answer'));
  card.failure = readStr(at(r, 'failure'));
  card.status = readStr(at(r, 'status'));
  return card;
}

function parseBtwEntry(raw: Object): BtwEntry {
  const r = asRecord(raw);
  const entry = new BtwEntry();
  entry.id = readStr(at(r, 'id'));
  entry.question = readStr(at(r, 'question'));
  entry.answer = readStr(at(r, 'answer'));
  entry.status = readStr(at(r, 'status'));
  entry.failure = readStr(at(r, 'failure'));
  return entry;
}

export function parseSideChat(raw: Object): SideChat {
  const r = asRecord(raw);
  const chat = new SideChat();
  chat.chatId = readStr(at(r, 'chatId'));
  const entries = readObjectList(at(r, 'entries'));
  const list: BtwEntry[] = [];
  for (let i = 0; i < entries.length; i += 1) {
    list.push(parseBtwEntry(entries[i]));
  }
  chat.entries = list;
  return chat;
}

export function parseBrowserHold(raw: Object): BrowserHold {
  const r = asRecord(raw);
  const hold = new BrowserHold();
  hold.id = readStr(at(r, 'id'));
  hold.by = readStr(at(r, 'by'));
  hold.fromBot = readBool(at(r, 'fromBot'));
  hold.reason = readStr(at(r, 'reason'));
  hold.note = readStr(at(r, 'note'));
  hold.callId = readStr(at(r, 'callId'));
  return hold;
}

function parseComputerAsk(raw: Object): ComputerAsk {
  const r = asRecord(raw);
  const ask = new ComputerAsk();
  ask.id = readStr(at(r, 'id'));
  ask.botId = readStr(at(r, 'botId'));
  ask.appName = readStr(at(r, 'appName'));
  ask.roomId = readStr(at(r, 'roomId'));
  return ask;
}

// ---------------------------------------------------------------- 工作态

function parseWorkBot(raw: Object): WorkBot {
  const r = asRecord(raw);
  const work = new WorkBot();
  work.tool = readStr(at(r, 'tool'));
  work.said = readStr(at(r, 'said'));
  work.note = readStr(at(r, 'note'));
  work.target = readStr(at(r, 'target'));
  work.switching = readBool(at(r, 'switching'));
  work.folder = readBool(at(r, 'folder'));
  work.roomId = readStr(at(r, 'roomId'));
  const since = at(r, 'since');
  if (typeof since === 'number' && Number.isFinite(since) && (since as number) > 0) {
    work.since = Math.trunc(since as number);
  }
  return work;
}

function parseWorkRoom(raw: Object): WorkRoom {
  const r = asRecord(raw);
  const work = new WorkRoom();
  work.botId = readStr(at(r, 'botId'));
  work.tool = readStr(at(r, 'tool'));
  work.said = readStr(at(r, 'said'));
  work.note = readStr(at(r, 'note'));
  work.target = readStr(at(r, 'target'));
  work.speaking = readBool(at(r, 'speaking'));
  const since = at(r, 'since');
  if (typeof since === 'number' && Number.isFinite(since) && (since as number) > 0) {
    work.since = Math.trunc(since as number);
  }
  return work;
}

function parseWaitingState(raw: Object): WaitingState {
  const r = asRecord(raw);
  const waiting = new WaitingState();
  waiting.bots = readStrList(at(r, 'bots'));
  waiting.rooms = readStrList(at(r, 'rooms'));
  return waiting;
}

export function parseWorkState(raw: Object): WorkState {
  const r = asRecord(raw);
  const work = new WorkState();
  const bots = at(r, 'bots');
  if (bots !== undefined && isRecord(bots)) {
    const map = asRecord(bots);
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i += 1) {
      const entry = at(map, keys[i]);
      if (entry !== undefined) {
        work.bots.set(keys[i], parseWorkBot(entry));
      }
    }
  }
  const agents = at(r, 'agents');
  if (agents !== undefined && isRecord(agents)) {
    const map = asRecord(agents);
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i += 1) {
      const entry = at(map, keys[i]);
      if (entry !== undefined) {
        work.agents.set(keys[i], parseWorkBot(entry));
      }
    }
  }
  const rooms = at(r, 'rooms');
  if (rooms !== undefined && isRecord(rooms)) {
    const map = asRecord(rooms);
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i += 1) {
      const list = readObjectList(at(map, keys[i]));
      const parsed: WorkRoom[] = [];
      for (let j = 0; j < list.length; j += 1) {
        parsed.push(parseWorkRoom(list[j]));
      }
      work.rooms.set(keys[i], parsed);
    }
  }
  const approvals = readObjectList(at(r, 'approvals'));
  const approvalList: Approval[] = [];
  for (let i = 0; i < approvals.length; i += 1) {
    approvalList.push(parseApproval(approvals[i]));
  }
  work.approvals = approvalList;
  const waiting = at(r, 'waiting');
  if (waiting !== undefined && isRecord(waiting)) {
    const map = asRecord(waiting);
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i += 1) {
      const entry = at(map, keys[i]);
      if (entry !== undefined) {
        work.waiting.set(keys[i], parseWaitingState(entry));
      }
    }
  }
  const turns = at(r, 'turns');
  if (turns !== undefined && isRecord(turns)) {
    const map = asRecord(turns);
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i += 1) {
      work.turns.set(keys[i], readNum(at(map, keys[i])));
    }
  }
  return work;
}

export function parseComputerLive(raw: Object): ComputerLive {
  const r = asRecord(raw);
  const live = new ComputerLive();
  const asks = at(r, 'asks');
  if (asks !== undefined && isRecord(asks)) {
    const map = asRecord(asks);
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i += 1) {
      const entry = at(map, keys[i]);
      if (entry !== undefined) {
        live.asks.set(keys[i], parseComputerAsk(entry));
      }
    }
  }
  const holds = at(r, 'holds');
  if (holds !== undefined && isRecord(holds)) {
    const map = asRecord(holds);
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i += 1) {
      const entry = at(map, keys[i]);
      if (entry !== undefined) {
        live.holds.set(keys[i], parseBrowserHold(entry));
      }
    }
  }
  return live;
}

export function parseBotTail(raw: Object): BotTail {
  const r = asRecord(raw);
  const tail = new BotTail();
  const lastAt = at(r, 'lastAt');
  tail.lastAt = typeof lastAt === 'number' ? (lastAt as number) : undefined;
  const lastBotAt = at(r, 'lastBotAt');
  tail.lastBotAt = typeof lastBotAt === 'number' ? (lastBotAt as number) : undefined;
  const latestTurn = at(r, 'latestTurn');
  tail.latestTurn = typeof latestTurn === 'number' ? (latestTurn as number) : undefined;
  const preview = at(r, 'preview');
  tail.preview = typeof preview === 'string' ? (preview as string) : undefined;
  return tail;
}

// ---------------------------------------------------------------- 能力 / 连接器

export function parseCapabilityStatus(raw: Object): CapabilityStatus {
  const r = asRecord(raw);
  const status = new CapabilityStatus();
  status.state = readStr(at(r, 'state'));
  status.error = readStr(at(r, 'error'));
  return status;
}

export function parseCapabilityItem(raw: Object): CapabilityItem {
  const r = asRecord(raw);
  const item = new CapabilityItem();
  item.name = readStr(at(r, 'name'));
  item.description = readStr(at(r, 'description'));
  item.kind = readStr(at(r, 'kind'));
  item.transport = readStr(at(r, 'transport'));
  item.command = readStr(at(r, 'command'));
  item.args = readStrList(at(r, 'args'));
  const env = at(r, 'env');
  if (env !== undefined && isRecord(env)) {
    const map = asRecord(env);
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i += 1) {
      item.env.set(keys[i], readStr(at(map, keys[i])));
    }
  }
  item.url = readStr(at(r, 'url'));
  const headers = at(r, 'headers');
  if (headers !== undefined && isRecord(headers)) {
    const map = asRecord(headers);
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i += 1) {
      item.headers.set(keys[i], readStr(at(map, keys[i])));
    }
  }
  item.content = readStr(at(r, 'content'));
  item.items = readStrList(at(r, 'items'));
  item.status = readStr(at(r, 'status'));
  const approved = at(r, 'approved');
  item.approved = typeof approved === 'boolean' ? (approved as boolean) : true;
  return item;
}

function parseConnectorAuth(raw: Object | undefined): ConnectorAuth {
  const auth = new ConnectorAuth();
  if (raw === undefined || !isRecord(raw)) {
    return auth;
  }
  const r = asRecord(raw);
  auth.kind = readStr(at(r, 'kind'));
  auth.keyUrl = readStr(at(r, 'keyUrl'));
  auth.token = readBool(at(r, 'token'));
  const client = at(r, 'client');
  if (client !== undefined && isRecord(client)) {
    const c = asRecord(client);
    const parsed = new ConnectorClient();
    parsed.id = readStr(at(c, 'id'));
    parsed.deviceFlow = readBool(at(c, 'deviceFlow'));
    auth.client = parsed;
  }
  // v0.4.15：远端 MCP 的 allowlist 标记（`{ localUrl?, docsUrl? }`；对象存在即阻断条件之一）。
  const allowlist = at(r, 'allowlist');
  if (allowlist !== undefined && isRecord(allowlist)) {
    const a = asRecord(allowlist);
    auth.hasAllowlist = true;
    auth.allowlistLocalUrl = readStr(at(a, 'localUrl'));
    auth.allowlistDocsUrl = readStr(at(a, 'docsUrl'));
  }
  return auth;
}

function parseConnectorPending(raw: Object | undefined): ConnectorPending | undefined {
  if (raw === undefined || !isRecord(raw)) {
    return undefined;
  }
  const r = asRecord(raw);
  const pending = new ConnectorPending();
  pending.kind = readStr(at(r, 'kind'));
  pending.url = readStr(at(r, 'url'));
  pending.userCode = readStr(at(r, 'userCode'));
  pending.verificationUri = readStr(at(r, 'verificationUri'));
  return pending;
}

export function parseConnectorRow(raw: Object): ConnectorRow {
  const r = asRecord(raw);
  const row = new ConnectorRow();
  row.id = readStr(at(r, 'id'));
  row.name = readStr(at(r, 'name'));
  row.about = readStr(at(r, 'about'));
  row.state = readStr(at(r, 'state'));
  row.account = readStr(at(r, 'account'));
  row.error = readStr(at(r, 'error'));
  row.tools = readNum(at(r, 'tools'));
  const custom = at(r, 'custom');
  row.custom = custom !== undefined;
  row.readOnly = readBool(at(r, 'readOnly'));
  row.auth = parseConnectorAuth(at(r, 'auth'));
  row.pending = parseConnectorPending(at(r, 'pending'));
  return row;
}

/** `state.connectors` 既可能是 `{connectors, mail}`，也兼容“直接就是数组”的老 host。 */
export function parseConnectorsView(raw: Object): ConnectorsView {
  const view = new ConnectorsView();
  const rows = Array.isArray(raw) ? readObjectList(raw) : readObjectList(at(asRecord(raw), 'connectors'));
  const list: ConnectorRow[] = [];
  for (let i = 0; i < rows.length; i += 1) {
    const entry = rows[i];
    if (entry !== undefined && isRecord(entry)) {
      list.push(parseConnectorRow(entry));
    }
  }
  view.connectors = list;
  if (!Array.isArray(raw) && isRecord(raw)) {
    const mail = at(asRecord(raw), 'mail');
    if (mail !== undefined && isRecord(mail)) {
      const m = asRecord(mail);
      view.mailAvailable = readObjectList(at(m, 'accounts')).length > 0;
      view.google = readBool(at(m, 'google'));
    }
  }
  return view;
}

// ---------------------------------------------------------------- 蓝图（T4）

export function parseBlueprintNode(raw: Object): BlueprintNode {
  const node = new BlueprintNode();
  if (!isRecord(raw)) {
    return node;
  }
  const r = asRecord(raw);
  node.type = readStr(at(r, 'type'));
  node.id = readStr(at(r, 'id'));
  const value = at(r, 'value');
  node.value = value;
  node.text = readStr(at(r, 'text'));
  const children = readObjectList(at(r, 'children'));
  const childList: BlueprintNode[] = [];
  for (let i = 0; i < children.length; i += 1) {
    childList.push(parseBlueprintNode(children[i]));
  }
  node.children = childList;
  const options = readObjectList(at(r, 'options'));
  const optionList: BlueprintNode[] = [];
  for (let i = 0; i < options.length; i += 1) {
    optionList.push(parseBlueprintNode(options[i]));
  }
  node.options = optionList;
  // RN `view.tsx:96` 读的是 `node.let`（单数）；`lets` 只作旧版兜底。
  const lets = at(r, 'let') ?? at(r, 'lets');
  if (lets !== undefined && isRecord(lets)) {
    const map = asRecord(lets);
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i += 1) {
      node.lets.set(keys[i], at(map, keys[i]) as Object);
    }
  }
  // 未知字段原样透传（`view-reply` 回写时可能要用）；唯一允许 Record 的业务字段。
  node.raw = r;
  return node;
}

export function parseShownView(raw: Object): ShownView {
  const view = new ShownView();
  if (!isRecord(raw)) {
    return view;
  }
  const r = asRecord(raw);
  view.id = readStr(at(r, 'id'));
  view.callId = readStr(at(r, 'callId'));
  view.callSessionId = readStr(at(r, 'callSessionId'));
  view.title = readStr(at(r, 'title'));
  const node = at(r, 'view');
  view.view = node !== undefined ? parseBlueprintNode(node) : undefined;
  return view;
}

// ---------------------------------------------------------------- 用量（T5）

export function parseUsageRow(raw: Object): UsageRow {
  const row = new UsageRow();
  // 老格式是 9 元组；新格式写成具名字段。两种都收。
  if (Array.isArray(raw)) {
    const tuple = raw as Object[];
    row.hour = readStr(tuple[0]);
    row.owner = readNum(tuple[1]);
    row.model = readNum(tuple[2]);
    row.kind = readNum(tuple[3]);
    row.input = readNum(tuple[4]);
    row.cacheRead = readNum(tuple[5]);
    row.cacheWrite = readNum(tuple[6]);
    row.output = readNum(tuple[7]);
    row.calls = readNum(tuple[8]);
    return row;
  }
  const r = asRecord(raw);
  row.hour = readStr(at(r, 'hour'));
  row.owner = readNum(at(r, 'owner'));
  row.model = readNum(at(r, 'model'));
  row.kind = readNum(at(r, 'kind'));
  row.input = readNum(at(r, 'input'));
  row.cacheRead = readNum(at(r, 'cacheRead'));
  row.cacheWrite = readNum(at(r, 'cacheWrite'));
  row.output = readNum(at(r, 'output'));
  row.calls = readNum(at(r, 'calls'));
  return row;
}

export function parseUsageView(raw: Object): UsageView {
  const r = asRecord(raw);
  const view = new UsageView();
  view.now = readStr(at(r, 'now'));
  view.scanning = readBool(at(r, 'scanning'));
  const owners = readObjectList(at(r, 'owners'));
  const ownerList: UsageOwner[] = [];
  for (let i = 0; i < owners.length; i += 1) {
    const o = asRecord(owners[i]);
    const owner = new UsageOwner();
    owner.key = readStr(at(o, 'key'));
    owner.id = readStr(at(o, 'id'));
    owner.name = readStr(at(o, 'name'));
    owner.kind = readStr(at(o, 'kind'));
    owner.deleted = readBool(at(o, 'deleted'));
    ownerList.push(owner);
  }
  view.owners = ownerList;
  const models = readObjectList(at(r, 'models'));
  const modelList: UsageModelRef[] = [];
  for (let i = 0; i < models.length; i += 1) {
    const m = asRecord(models[i]);
    const model = new UsageModelRef();
    model.key = readStr(at(m, 'key'));
    model.name = readStr(at(m, 'name'));
    model.model = readStr(at(m, 'model'));
    model.providerName = readStr(at(m, 'providerName'));
    model.provider = readStr(at(m, 'provider'));
    modelList.push(model);
  }
  view.models = modelList;
  view.kinds = readStrList(at(r, 'kinds'));
  const rows = readObjectList(at(r, 'rows'));
  const rowList: UsageRow[] = [];
  for (let i = 0; i < rows.length; i += 1) {
    rowList.push(parseUsageRow(rows[i]));
  }
  view.rows = rowList;
  return view;
}

function parseUsageTotals(raw: Object | undefined): UsageTotals | undefined {
  if (raw === undefined || !isRecord(raw)) {
    return undefined;
  }
  const r = asRecord(raw);
  const totals = new UsageTotals();
  totals.input = readNum(at(r, 'input'));
  totals.cacheRead = readNum(at(r, 'cacheRead'));
  totals.cacheWrite = readNum(at(r, 'cacheWrite'));
  totals.output = readNum(at(r, 'output'));
  return totals;
}

export function parseUsageSummary(raw: Object): UsageSummary {
  const r = asRecord(raw);
  const summary = new UsageSummary();
  summary.day = parseUsageTotals(at(r, 'day'));
  summary.week = parseUsageTotals(at(r, 'week'));
  summary.month = parseUsageTotals(at(r, 'month'));
  const models = readObjectList(at(r, 'models'));
  const list: UsageModelTotals[] = [];
  for (let i = 0; i < models.length; i += 1) {
    const m = asRecord(models[i]);
    const entry = new UsageModelTotals();
    entry.key = readStr(at(m, 'key'));
    entry.name = readStr(at(m, 'name'));
    entry.input = readNum(at(m, 'input'));
    entry.cacheRead = readNum(at(m, 'cacheRead'));
    entry.cacheWrite = readNum(at(m, 'cacheWrite'));
    entry.output = readNum(at(m, 'output'));
    list.push(entry);
  }
  summary.models = list;
  return summary;
}

export function parseRunStats(raw: Object): RunStats {
  const stats = new RunStats();
  if (!isRecord(raw)) {
    return stats;
  }
  const r = asRecord(raw);
  const sessionStats = at(r, 'sessionStats');
  if (sessionStats !== undefined && isRecord(sessionStats)) {
    const s = asRecord(sessionStats);
    const parsed = new SessionStats();
    parsed.turns = readNum(at(s, 'turns'));
    parsed.steps = readNum(at(s, 'steps'));
    stats.sessionStats = parsed;
  }
  const pressure = at(r, 'contextPressure');
  if (pressure !== undefined && isRecord(pressure)) {
    const p = asRecord(pressure);
    const parsed = new ContextPressure();
    parsed.pressureTokens = readNum(at(p, 'pressureTokens'));
    parsed.contextWindow = readNum(at(p, 'contextWindow'));
    stats.contextPressure = parsed;
  }
  // v0.4.15（RN `manage.tsx:UsageSummary`）：tokenUsage 四桶；缺失 = host 没给，摘要行隐藏。
  const tokenUsage = at(r, 'tokenUsage');
  if (tokenUsage !== undefined && isRecord(tokenUsage)) {
    const t = asRecord(tokenUsage);
    const usage = new RunTokenUsage();
    usage.uncachedInputTokens = readNum(at(t, 'uncachedInputTokens'));
    usage.cacheReadTokens = readNum(at(t, 'cacheReadTokens'));
    usage.cacheWriteTokens = readNum(at(t, 'cacheWriteTokens'));
    usage.outputTokens = readNum(at(t, 'outputTokens'));
    stats.tokenUsage = usage;
  }
  return stats;
}

// ---------------------------------------------------------------- 网络应答

export function parseNoticeEntry(raw: Object): NoticeEntry {
  const r = asRecord(raw);
  const entry = new NoticeEntry();
  entry.seq = readNum(at(r, 'seq'));
  entry.kind = readStr(at(r, 'kind'));
  entry.botId = readStr(at(r, 'botId'));
  entry.name = readStr(at(r, 'name'));
  entry.roomId = readStr(at(r, 'roomId'));
  entry.title = readStr(at(r, 'title'));
  entry.sessionId = readStr(at(r, 'sessionId'));
  entry.text = readStr(at(r, 'text'));
  entry.time = readNum(at(r, 'time'));
  entry.boot = readStr(at(r, 'boot'));
  return entry;
}

export function parseNoticesPage(raw: Object): NoticesPage {
  const r = asRecord(raw);
  const page = new NoticesPage();
  page.boot = readStr(at(r, 'boot'));
  page.seq = readNum(at(r, 'seq'));
  page.reset = readBool(at(r, 'reset'));
  const notices = readObjectList(at(r, 'notices'));
  const list: NoticeEntry[] = [];
  for (let i = 0; i < notices.length; i += 1) {
    list.push(parseNoticeEntry(notices[i]));
  }
  page.notices = list;
  return page;
}

export function parseFileChunk(raw: Object): FileChunk {
  const r = asRecord(raw);
  const chunk = new FileChunk();
  chunk.bytes = readStr(at(r, 'bytes'));
  chunk.name = readStr(at(r, 'name'));
  chunk.mime = readStr(at(r, 'mime'));
  chunk.size = readNum(at(r, 'size'));
  const nextOffset = at(r, 'nextOffset');
  chunk.hasNext = typeof nextOffset === 'number';
  chunk.nextOffset = readNum(nextOffset);
  chunk.done = readBool(at(r, 'done'));
  chunk.version = readStr(at(r, 'version'));
  return chunk;
}

export function parseTextFile(raw: Object): TextFile {
  const r = asRecord(raw);
  const file = new TextFile();
  file.text = readStr(at(r, 'text'));
  file.truncated = readBool(at(r, 'truncated'));
  return file;
}

export function parseImageBlob(raw: Object): ImageBlob {
  const r = asRecord(raw);
  const blob = new ImageBlob();
  blob.mime = readStr(at(r, 'mime'));
  // 两个端点字段名不一样（电脑端 `mobile.js`）：
  //   `image`          → `{ mime, data }`（`serveImageBlock` / 预览命中的 `shown()`）
  //   `markdown-image` → `{ mime, bytes, size, rev }`
  // 早前只读 `bytes`，于是附件图一直拿到空串（气泡里只剩空白）。
  blob.bytes = readStr(at(r, 'data'));
  if (blob.bytes.length === 0) {
    blob.bytes = readStr(at(r, 'bytes'));
  }
  blob.size = readNum(at(r, 'size'));
  blob.rev = readStr(at(r, 'rev'));
  blob.unchanged = readBool(at(r, 'unchanged'));
  return blob;
}

/**
 * `stage-upload-*` 回包（RN `team/upload.ts`）：只收 host 实际给的字段，
 * 缺失的保持 undefined —— 上传循环靠 `undefined` 区分「没给」（回退默认值）
 * 与「给了 0 / 空串」。
 */
export function parseStageUploadAck(raw: Object): StageUploadAck {
  const r = asRecord(raw);
  const ack = new StageUploadAck();
  const id = at(r, 'id');
  if (typeof id === 'string') {
    ack.id = id as string;
  }
  const uploadId = at(r, 'uploadId');
  if (typeof uploadId === 'string') {
    ack.uploadId = uploadId as string;
  }
  ack.offset = readNum(at(r, 'offset'));
  const chunkBytes = at(r, 'chunkBytes');
  if (typeof chunkBytes === 'number') {
    ack.chunkBytes = chunkBytes as number;
  }
  ack.done = readBool(at(r, 'done'));
  const size = at(r, 'size');
  if (typeof size === 'number') {
    ack.size = size as number;
  }
  return ack;
}

export function parseBrowserFrame(raw: Object): BrowserFrame {
  const r = asRecord(raw);
  const frame = new BrowserFrame();
  frame.mime = readStr(at(r, 'mime'));
  frame.data = readStr(at(r, 'data'));
  frame.title = readStr(at(r, 'title'));
  frame.url = readStr(at(r, 'url'));
  return frame;
}

export function parseEfforts(raw: Object): EffortsView {
  const r = asRecord(raw);
  const view = new EffortsView();
  const efforts = readObjectList(at(r, 'efforts'));
  const list: EffortChoice[] = [];
  for (let i = 0; i < efforts.length; i += 1) {
    const e = asRecord(efforts[i]);
    const choice = new EffortChoice();
    choice.id = readStr(at(e, 'id'));
    choice.name = readStr(at(e, 'name'));
    choice.description = readStr(at(e, 'description'));
    list.push(choice);
  }
  view.efforts = list;
  view.defaultEffort = readStr(at(r, 'defaultEffort'));
  return view;
}

// ---------------------------------------------------------------- 本机 CLI agent（v0.4.14）

/** `local-agents`：`{ detected[], profiles[], custom[] }`（`model-picker.ts:51`）。 */
export function parseLocalAgents(raw: Object): LocalAgentsView {
  const view = new LocalAgentsView();
  if (!isRecord(raw)) {
    return view;
  }
  const r = asRecord(raw);
  const detected = readObjectList(at(r, 'detected'));
  for (let i = 0; i < detected.length; i += 1) {
    const d = asRecord(detected[i]);
    const entry = new LocalAgentDetected();
    entry.route = readStr(at(d, 'route'));
    entry.name = readStr(at(d, 'name'));
    entry.version = readStr(at(d, 'version'));
    entry.signIn = readStr(at(d, 'signIn'));
    const signedIn = at(d, 'signedIn');
    if (typeof signedIn === 'boolean') {
      entry.signedIn = signedIn as boolean;
    }
    const available = at(d, 'available');
    if (typeof available === 'boolean') {
      entry.available = available as boolean;
    }
    view.detected.push(entry);
  }
  const profiles = readObjectList(at(r, 'profiles'));
  for (let i = 0; i < profiles.length; i += 1) {
    const p = asRecord(profiles[i]);
    const entry = new LocalAgentProfile();
    entry.id = readStr(at(p, 'id'));
    entry.route = readStr(at(p, 'route'));
    entry.baseRoute = readStr(at(p, 'baseRoute'));
    entry.name = readStr(at(p, 'name'));
    entry.displayName = readStr(at(p, 'displayName'));
    entry.version = readStr(at(p, 'version'));
    entry.signIn = readStr(at(p, 'signIn'));
    const signedIn = at(p, 'signedIn');
    if (typeof signedIn === 'boolean') {
      entry.signedIn = signedIn as boolean;
    }
    const available = at(p, 'available');
    if (typeof available === 'boolean') {
      entry.available = available as boolean;
    }
    view.profiles.push(entry);
  }
  const custom = readObjectList(at(r, 'custom'));
  for (let i = 0; i < custom.length; i += 1) {
    const c = asRecord(custom[i]);
    const entry = new LocalAgentCustom();
    entry.route = readStr(at(c, 'route'));
    entry.name = readStr(at(c, 'name'));
    entry.command = readStr(at(c, 'command'));
    entry.args = readStrList(at(c, 'args'));
    const available = at(c, 'available');
    if (typeof available === 'boolean') {
      entry.available = available as boolean;
    }
    view.custom.push(entry);
  }
  return view;
}

/**
 * `local-agent-models`：主机直接回模型数组；也兼容 `{ models: [...] }`。
 * 坏包/空包一律回空列表（调用方按「无本机模型」渲染，不报错）。
 */
export function parseLocalAgentModels(raw: Object | undefined, route: string): LocalAgentModels {
  const view = new LocalAgentModels();
  view.route = route;
  if (raw === undefined || raw === null) {
    return view;
  }
  let entries: Object[] = [];
  if (Array.isArray(raw)) {
    entries = raw as Object[];
  } else if (isRecord(raw)) {
    entries = readObjectList(at(asRecord(raw), 'models'));
  }
  for (let i = 0; i < entries.length; i += 1) {
    const entry = entries[i];
    const model = new LocalAgentModel();
    if (typeof entry === 'string') {
      model.ref = entry as string;
      model.id = model.ref;
      model.name = model.ref;
      view.models.push(model);
      continue;
    }
    if (!isRecord(entry)) {
      continue;
    }
    const m = asRecord(entry);
    model.ref = readStr(at(m, 'ref'));
    model.name = readStr(at(m, 'name'));
    if (model.name.length === 0) {
      model.name = model.ref;
    }
    model.id = readStr(at(m, 'id'));
    model.provider = readStr(at(m, 'provider'));
    model.providerName = readStr(at(m, 'providerName'));
    model.needsKey = readBool(at(m, 'needsKey'));
    if (model.ref.length > 0) {
      view.models.push(model);
    }
  }
  return view;
}

// ---------------------------------------------------------------- 记忆（`memory-view`）

function parseMemoryEntry(raw: Object): MemoryEntryView {
  const r = asRecord(raw);
  const entry = new MemoryEntryView();
  entry.scope = readStr(at(r, 'scope'));
  entry.topic = readStr(at(r, 'topic'));
  entry.text = readStr(at(r, 'text'));
  entry.id = readStr(at(r, 'id'));
  entry.added = readStr(at(r, 'added'));
  entry.by = readStr(at(r, 'by'));
  entry.source = readStr(at(r, 'source'));
  entry.until = readStr(at(r, 'until'));
  entry.pinned = readBool(at(r, 'pinned'));
  entry.expired = readBool(at(r, 'expired'));
  return entry;
}

/** `{ [tag]: number }` → `Map<string, number>`（非数字项直接跳过）。 */
function readNumMap(value: Object | undefined): Map<string, number> {
  const map = new Map<string, number>();
  if (value === undefined || !isRecord(value)) {
    return map;
  }
  const record = asRecord(value);
  const keys = Object.keys(record);
  for (let i = 0; i < keys.length; i += 1) {
    const item = at(record, keys[i]);
    if (typeof item === 'number') {
      map.set(keys[i], item as number);
    }
  }
  return map;
}

/** `{ [tag]: string }` → `Map<string, string>`。 */
function readStrMap(value: Object | undefined): Map<string, string> {
  const map = new Map<string, string>();
  if (value === undefined || !isRecord(value)) {
    return map;
  }
  const record = asRecord(value);
  const keys = Object.keys(record);
  for (let i = 0; i < keys.length; i += 1) {
    const item = at(record, keys[i]);
    if (typeof item === 'string') {
      map.set(keys[i], item as string);
    }
  }
  return map;
}

/** `memory-view`（`memory.js:3131-3149`）。`summary` / `error` 的 `null` 落成 `undefined` / `''`。 */
export function parseMemoryView(raw: Object): MemoryView {
  const view = new MemoryView();
  if (!isRecord(raw)) {
    return view;
  }
  const r = asRecord(raw);
  view.botId = readStr(at(r, 'botId'));
  view.roomId = readStr(at(r, 'roomId'));
  const entries = readObjectList(at(r, 'entries'));
  const list: MemoryEntryView[] = [];
  for (let i = 0; i < entries.length; i += 1) {
    list.push(parseMemoryEntry(entries[i]));
  }
  view.entries = list;
  const summary = at(r, 'summary');
  if (summary !== undefined && isRecord(summary)) {
    const s = asRecord(summary);
    const parsed = new MemorySummaryView();
    parsed.text = readStr(at(s, 'text'));
    parsed.at = readNum(at(s, 'at'));
    view.summary = parsed;
  }
  view.sizes = readNumMap(at(r, 'sizes'));
  view.limits = readNumMap(at(r, 'limits'));
  view.keys = readStrMap(at(r, 'keys'));
  const places = readObjectList(at(r, 'places'));
  const placesList: MemoryPlaceView[] = [];
  for (let i = 0; i < places.length; i += 1) {
    const p = asRecord(places[i]);
    const place = new MemoryPlaceView();
    place.key = readStr(at(p, 'key'));
    place.kind = readStr(at(p, 'kind'));
    place.name = readStr(at(p, 'name'));
    placesList.push(place);
  }
  view.places = placesList;
  view.fresh = readBool(at(r, 'fresh'));
  view.summarizing = readBool(at(r, 'summarizing'));
  // host 给 `null`；`readStr` 对非字符串返回 `''`，正好等价。
  view.error = readStr(at(r, 'error'));
  view.raw = r;
  return view;
}

/** `memory-ask` 回包（`memory.js:3191-3200`）：`{ reply, changes[], view }`。 */
export function parseMemoryAskView(raw: Object): MemoryAskView {
  const result = new MemoryAskView();
  if (!isRecord(raw)) {
    return result;
  }
  const r = asRecord(raw);
  result.reply = readStr(at(r, 'reply'));
  const view = at(r, 'view');
  if (view !== undefined && isRecord(view)) {
    result.view = parseMemoryView(view);
  }
  return result;
}

// ---------------------------------------------------------------- 模型供应商（`providers`）

/**
 * 模型列表。两种来源都吃：
 * - `providers` 回包里每行的 `models`；
 * - `provider-models` 端点（可能直接回 `[{name}]` 或 `{models:[...]}`，`settings-pages.tsx:122`）。
 * 元素可能是 `'provider/model'` 字符串，也可能是 `{id,name}` 对象。
 */
export function parseProviderModelList(raw: Object | undefined): ProviderModelView[] {
  const list: ProviderModelView[] = [];
  if (raw === undefined || raw === null) {
    return list;
  }
  let entries: Object[] = [];
  if (Array.isArray(raw)) {
    entries = raw as Object[];
  } else if (isRecord(raw)) {
    entries = readObjectList(at(asRecord(raw), 'models'));
  }
  for (let i = 0; i < entries.length; i += 1) {
    const entry = entries[i];
    if (typeof entry === 'string') {
      const text = entry as string;
      if (text.length > 0) {
        const ref = new ProviderModelView();
        ref.id = text;
        list.push(ref);
      }
    } else if (isRecord(entry)) {
      const record = asRecord(entry);
      const id = readStr(at(record, 'id'));
      if (id.length > 0) {
        const ref = new ProviderModelView();
        ref.id = id;
        ref.name = readStr(at(record, 'name'));
        list.push(ref);
      }
    }
  }
  return list;
}

function parseProviderItem(raw: Object): ProviderItemView {
  const r = asRecord(raw);
  const item = new ProviderItemView();
  item.id = readStr(at(r, 'id'));
  item.name = readStr(at(r, 'name'));
  if (item.name.length === 0) {
    item.name = item.id;
  }
  item.error = readStr(at(r, 'error'));
  item.removable = readBool(at(r, 'removable'));
  const keyValue = at(r, 'key');
  if (keyValue !== undefined && isRecord(keyValue)) {
    const keyRecord = asRecord(keyValue);
    item.hasKey = true;
    item.keyConfigured = readBool(at(keyRecord, 'configured'));
    item.keyWritable = readBool(at(keyRecord, 'writable'));
  }
  item.models = parseProviderModelList(at(r, 'models'));
  return item;
}

/** `providers` 回包：`{ available, protocols[], providers[], addable[] }`。 */
export function parseProvidersView(raw: Object): ProvidersView {
  const view = new ProvidersView();
  if (!isRecord(raw)) {
    return view;
  }
  const r = asRecord(raw);
  // `available` 缺省 true（老 host 不带这个字段时不该把整页判成不可用）。
  const available = at(r, 'available');
  view.available = typeof available === 'boolean' ? (available as boolean) : true;
  view.protocols = readStrList(at(r, 'protocols'));
  const providers = readObjectList(at(r, 'providers'));
  const list: ProviderItemView[] = [];
  for (let i = 0; i < providers.length; i += 1) {
    const item = parseProviderItem(providers[i]);
    if (item.id.length > 0) {
      list.push(item);
    }
  }
  view.providers = list;
  const addable = readObjectList(at(r, 'addable'));
  const options: ProviderOptionView[] = [];
  for (let i = 0; i < addable.length; i += 1) {
    const o = asRecord(addable[i]);
    const option = new ProviderOptionView();
    option.id = readStr(at(o, 'id'));
    option.name = readStr(at(o, 'name'));
    if (option.name.length === 0) {
      option.name = option.id;
    }
    if (option.id.length > 0) {
      options.push(option);
    }
  }
  view.addable = options;
  return view;
}

// ---------------------------------------------------------------- 计划任务（`schedules`）

function parseScheduleTask(raw: Object): ScheduleTaskView {
  const r = asRecord(raw);
  const task = new ScheduleTaskView();
  task.id = readStr(at(r, 'id'));
  task.sessionId = readStr(at(r, 'sessionId'));
  task.botId = readStr(at(r, 'botId'));
  task.roomId = readStr(at(r, 'roomId'));
  task.title = readStr(at(r, 'title'));
  task.prompt = readStr(at(r, 'prompt'));
  task.kind = readStr(at(r, 'kind'));
  task.status = readStr(at(r, 'status'));
  task.state = readStr(at(r, 'state'));
  task.scheduledAt = readNum(at(r, 'scheduledAt'));
  task.time = readStr(at(r, 'time'));
  task.timeZone = readStr(at(r, 'timeZone'));
  task.everySeconds = readNum(at(r, 'everySeconds'));
  task.weekdays = readNumList(at(r, 'weekdays'));
  task.expression = readStr(at(r, 'expression'));
  return task;
}

/** `schedules`（`schedules.js:380-443`）。`available: false` 的分支带 `canEnable/reason/error/pending`。 */
export function parseSchedulesView(raw: Object): SchedulesView {
  const view = new SchedulesView();
  if (!isRecord(raw)) {
    return view;
  }
  const r = asRecord(raw);
  view.available = readBool(at(r, 'available'));
  view.canPause = readBool(at(r, 'canPause'));
  const tasks = readObjectList(at(r, 'tasks'));
  const list: ScheduleTaskView[] = [];
  for (let i = 0; i < tasks.length; i += 1) {
    list.push(parseScheduleTask(tasks[i]));
  }
  view.tasks = list;
  view.canEnable = readBool(at(r, 'canEnable'));
  view.reason = readStr(at(r, 'reason'));
  view.error = readStr(at(r, 'error'));
  view.pending = readBool(at(r, 'pending'));
  view.restartRequired = readBool(at(r, 'restartRequired'));
  return view;
}

export function parseFoldersInfo(raw: Object): FoldersInfo {
  const r = asRecord(raw);
  const info = new FoldersInfo();
  info.picker = readStr(at(r, 'picker'));
  const folders = readObjectList(at(r, 'folders'));
  const list: FolderEntry[] = [];
  for (let i = 0; i < folders.length; i += 1) {
    const f = asRecord(folders[i]);
    const entry = new FolderEntry();
    entry.path = readStr(at(f, 'path'));
    entry.title = readStr(at(f, 'title'));
    list.push(entry);
  }
  info.folders = list;
  info.team = readStr(at(r, 'team'));
  return info;
}

export function parseFolderList(raw: Object): FolderList {
  const r = asRecord(raw);
  const listing = new FolderList();
  listing.path = readStr(at(r, 'path'));
  const crumbs = readObjectList(at(r, 'crumbs'));
  const crumbList: FolderCrumb[] = [];
  for (let i = 0; i < crumbs.length; i += 1) {
    const c = asRecord(crumbs[i]);
    const crumb = new FolderCrumb();
    crumb.path = readStr(at(c, 'path'));
    crumbList.push(crumb);
  }
  listing.crumbs = crumbList;
  const entries = readObjectList(at(r, 'entries'));
  const entryList: FolderListEntry[] = [];
  for (let i = 0; i < entries.length; i += 1) {
    const e = asRecord(entries[i]);
    const entry = new FolderListEntry();
    entry.name = readStr(at(e, 'name'));
    entry.path = readStr(at(e, 'path'));
    entryList.push(entry);
  }
  listing.entries = entryList;
  listing.truncated = readBool(at(r, 'truncated'));
  return listing;
}

export function parseDiagnostics(raw: Object): DiagnosticsView {
  const r = asRecord(raw);
  const view = new DiagnosticsView();
  view.total = readNum(at(r, 'total'));
  const entries = readObjectList(at(r, 'entries'));
  const list: DiagEntry[] = [];
  for (let i = 0; i < entries.length; i += 1) {
    const e = asRecord(entries[i]);
    const entry = new DiagEntry();
    entry.time = readStr(at(e, 'time'));
    entry.level = readStr(at(e, 'level'));
    entry.source = readStr(at(e, 'source'));
    entry.text = readStr(at(e, 'text'));
    list.push(entry);
  }
  view.entries = list;
  return view;
}

/**
 * `update-check` 的单条更新态。host 两侧的 `view()`：
 * - DS Bot：`update.js:364-370` → `name/current/latest/source/notesUrl/repoUrl/enabled/
 *   checkedAt/phase/installed/error/available`
 * - DSH：`dsh-update.js:37-43` → `current/verified/kind/blockedBy/checkedAt/phase/
 *   installed/error/available`
 *
 * 两份字段是并集关系，这里一次读全；未知字段留在 `raw` 里兜底。
 */
function parseUpdateInfo(raw: Object | undefined): UpdateInfo | undefined {
  if (raw === undefined || !isRecord(raw)) {
    return undefined;
  }
  const r = asRecord(raw);
  const info = new UpdateInfo();
  info.available = readBool(at(r, 'available'));
  info.name = readStr(at(r, 'name'));
  info.current = readStr(at(r, 'current'));
  info.latest = readStr(at(r, 'latest'));
  info.source = readStr(at(r, 'source'));
  info.notesUrl = readStr(at(r, 'notesUrl'));
  info.repoUrl = readStr(at(r, 'repoUrl'));
  // `enabled` 缺省为 true（`update.js:325` 的 `config.updateCheck !== false`）。
  const enabled = at(r, 'enabled');
  info.enabled = typeof enabled === 'boolean' ? (enabled as boolean) : true;
  info.checkedAt = readNum(at(r, 'checkedAt'));
  info.phase = readStr(at(r, 'phase'));
  info.installed = readStr(at(r, 'installed'));
  info.error = readStr(at(r, 'error'));
  info.verified = readStr(at(r, 'verified'));
  info.blockedBy = readStr(at(r, 'blockedBy'));
  info.kind = readStr(at(r, 'kind'));
  // 兼容老 host / 早期解析只给的 `{version,notes,url}`。
  info.version = readStr(at(r, 'version'));
  info.notes = readStr(at(r, 'notes'));
  info.url = readStr(at(r, 'url'));
  if (info.latest.length === 0) {
    info.latest = info.version;
  }
  info.raw = r;
  return info;
}

/**
 * `update-check` 回包。host（`channel.js:1622-1625`）是
 * `ok({ ...(await rt.updateCheck()), dsh: ... })`，即 **DS Bot 的字段摊平在顶层**、
 * DSH 放在 `dsh` 里。RN 的兜底是 `(r as ...).update ?? r`（`settings-pages.tsx:701`），
 * 这里照抄：优先读嵌套的 `update`，没有再读顶层。
 */
export function parseUpdateCheck(raw: Object): UpdateCheck {
  const check = new UpdateCheck();
  if (!isRecord(raw)) {
    return check;
  }
  const r = asRecord(raw);
  const nested = parseUpdateInfo(at(r, 'update'));
  check.update = nested !== undefined ? nested : parseUpdateInfo(raw);
  check.dsh = parseUpdateInfo(at(r, 'dsh'));
  return check;
}

// ---------------------------------------------------------------- 聊天

export function parseChatItem(raw: Object): ChatItem {
  const r = asRecord(raw);
  const item = new ChatItem();
  const id = at(r, 'id');
  item.id = typeof id === 'string' ? (id as string) : undefined;
  const kind = at(r, 'kind');
  item.kind = typeof kind === 'string' ? (kind as string) : 'event';
  const text = at(r, 'text');
  item.text = typeof text === 'string' ? (text as string) : undefined;
  const time = at(r, 'time');
  item.time = typeof time === 'number' ? (time as number) : undefined;
  const seq = at(r, 'seq');
  item.seq = typeof seq === 'number' ? (seq as number) : undefined;
  const role = at(r, 'role');
  item.role = typeof role === 'string' ? (role as string) : undefined;
  const event = at(r, 'event');
  item.event = typeof event === 'string' ? (event as string) : undefined;
  const sessionId = at(r, 'sessionId');
  item.sessionId = typeof sessionId === 'string' ? (sessionId as string) : undefined;
  const localId = at(r, 'localId');
  item.localId = typeof localId === 'string' ? (localId as string) : undefined;
  const via = at(r, 'via');
  item.via = typeof via === 'string' ? (via as string) : undefined;
  const callId = at(r, 'callId');
  item.callId = typeof callId === 'string' ? (callId as string) : undefined;
  const turn = at(r, 'turn');
  item.turn = typeof turn === 'number' ? (turn as number) : undefined;
  // T023：view 行的 pending 标记（RN `inline-views.ts:12`）—— 内联视图拆分靠它
  // 配对 team 状态里的视图卡；没配上卡的 pending 行不渲染。
  const pending = at(r, 'pending');
  item.pending = typeof pending === 'boolean' ? (pending as boolean) : undefined;
  // T023：answer 行携带的视图回执（RN `item.views: {id}[]`）—— 只取 id，
  // 供 `splitChatViews` 的重叠检查比对。
  const viewsRaw = readObjectList(at(r, 'views'));
  const viewIds: string[] = [];
  for (let i = 0; i < viewsRaw.length; i += 1) {
    if (isRecord(viewsRaw[i])) {
      const vid = readStr(at(asRecord(viewsRaw[i]), 'id'));
      if (vid.length > 0) {
        viewIds.push(vid);
      }
    }
  }
  if (viewIds.length > 0) {
    item.views = viewIds;
  }

  // 附件引用（RN `mobile/src/screens/chat/items.tsx:99-140`）。只有带 `attachmentId` 或 `seq`
  // 的才算出得来 —— 两者都没有就没法定位文件，直接丢弃，别留一个下载不了的 chip。
  const toFileRef = (value: Object): ChatFileRef | undefined => {
    if (!isRecord(value)) {
      return undefined;
    }
    const fr = asRecord(value);
    const attachmentId = readStr(at(fr, 'attachmentId'));
    const seqValue = at(fr, 'seq');
    const hasSeq = typeof seqValue === 'number';
    if (attachmentId.length === 0 && !hasSeq) {
      return undefined;
    }
    const file = new ChatFileRef();
    file.attachmentId = attachmentId.length > 0 ? attachmentId : undefined;
    file.seq = hasSeq ? (seqValue as number) : undefined;
    const indexValue = at(fr, 'index');
    file.index = typeof indexValue === 'number' ? (indexValue as number) : undefined;
    file.name = readStr(at(fr, 'name'));
    const bytes = at(fr, 'bytes');
    file.bytes = typeof bytes === 'number' ? (bytes as number) : undefined;
    const mime = readStr(at(fr, 'mime'));
    file.mime = mime.length > 0 ? mime : undefined;
    const description = readStr(at(fr, 'description'));
    file.description = description.length > 0 ? description : undefined;
    const owner = readStr(at(fr, 'sessionId'));
    file.sessionId = owner.length > 0 ? owner : undefined;
    return file;
  };

  const files = readObjectList(at(r, 'files'));
  const fileRefs = readObjectList(at(r, 'fileRefs'));
  const presented = readObjectList(at(r, 'presented'));
  const fileList: ChatFileRef[] = [];
  const pushFile = (value: Object): void => {
    const file = toFileRef(value);
    if (file === undefined) {
      return;
    }
    // 同一份附件可能同时出现在 `files` / `fileRefs` / `presented` 里，按 id+seq 去重。
    for (let i = 0; i < fileList.length; i += 1) {
      const seen = fileList[i];
      if ((seen.attachmentId ?? '') === (file.attachmentId ?? '') && (seen.seq ?? -1) === (file.seq ?? -1)) {
        return;
      }
    }
    fileList.push(file);
  };
  for (let i = 0; i < files.length; i += 1) {
    pushFile(files[i]);
  }
  for (let i = 0; i < fileRefs.length; i += 1) {
    pushFile(fileRefs[i]);
  }
  for (let i = 0; i < presented.length; i += 1) {
    pushFile(presented[i]);
  }
  if (fileList.length > 0) {
    item.files = fileList;
  }

  // 图片：电脑端发的是 `imageRefs`（`parts.js:5663` / `mobile.js:178`，`{attachmentId, mime, name}`）；
  // 兼容 `photos` 这个别名。
  const imageRefs = readObjectList(at(r, 'imageRefs'));
  const photos = readObjectList(at(r, 'photos'));
  const photoList: ChatImageRef[] = [];
  const pushPhoto = (value: Object): void => {
    if (!isRecord(value)) {
      return;
    }
    const pr = asRecord(value);
    const attachmentId = readStr(at(pr, 'attachmentId'));
    if (attachmentId.length === 0) {
      return;
    }
    for (let i = 0; i < photoList.length; i += 1) {
      if (photoList[i].attachmentId === attachmentId) {
        return;
      }
    }
    const photo = new ChatImageRef();
    photo.attachmentId = attachmentId;
    const mime = readStr(at(pr, 'mime'));
    photo.mime = mime.length > 0 ? mime : undefined;
    const name = readStr(at(pr, 'name'));
    photo.name = name.length > 0 ? name : undefined;
    photoList.push(photo);
  };
  for (let i = 0; i < imageRefs.length; i += 1) {
    pushPhoto(imageRefs[i]);
  }
  for (let i = 0; i < photos.length; i += 1) {
    pushPhoto(photos[i]);
  }
  if (photoList.length > 0) {
    item.photos = photoList;
  }

  const fileRef = at(r, 'file');
  if (fileRef !== undefined) {
    item.file = toFileRef(fileRef);
  }

  // 长文体：`{ whole: { file: {...} } }` —— 取的是 `whole.file`，不是 `whole` 本身。
  const whole = at(r, 'whole');
  if (whole !== undefined && isRecord(whole)) {
    const wholeFile = at(asRecord(whole), 'file');
    if (wholeFile !== undefined) {
      item.wholeFile = toFileRef(wholeFile);
    }
  }
  return item;
}

export function parseChatPage(raw: Object): ChatPage {
  const r = asRecord(raw);
  const page = new ChatPage();
  const sessionId = at(r, 'sessionId');
  page.sessionId = typeof sessionId === 'string' ? (sessionId as string) : undefined;
  // cursor 原样保留（string 或 {part, beforeSeq?} 对象），null 折叠成 undefined。
  const cursor = at(r, 'cursor');
  page.cursor = cursor;
  const items = readObjectList(at(r, 'items'));
  const list: ChatItem[] = [];
  for (let i = 0; i < items.length; i += 1) {
    list.push(parseChatItem(items[i]));
  }
  page.items = list;
  return page;
}

// ---------------------------------------------------------------- TeamState

/**
 * T0-T5 分层解析。**返回 undefined = 坏包**（没有 `revision`），TeamStore 应丢弃该帧。
 * 每个块只有在 host 本次真的带了的时候才写进结果；没带的保持 `undefined`。
 */
export function parseTeamState(raw: Object): TeamState | undefined {
  if (!isRecord(raw)) {
    return undefined;
  }
  const data = raw as RawTeam;
  if (typeof data.revision !== 'number') {
    return undefined;
  }
  const state = new TeamState();
  // T0
  state.revision = data.revision as number;
  state.unchanged = data.unchanged === true;
  if (typeof data.liveKey === 'string') {
    state.liveKey = data.liveKey as string;
  }
  // T1 基线
  state.botsCarried = Array.isArray(data.bots);
  if (Array.isArray(data.bots)) {
    const bots = data.bots as Object[];
    const list: Bot[] = [];
    for (let i = 0; i < bots.length; i += 1) {
      const entry = bots[i];
      if (entry !== undefined && isRecord(entry)) {
        const bot = parseBot(entry);
        if (bot.id !== '') {
          list.push(bot);
        }
      }
    }
    state.bots = list;
  }
  if (Array.isArray(data.rooms)) {
    const rooms = data.rooms as Object[];
    const list: Room[] = [];
    for (let i = 0; i < rooms.length; i += 1) {
      const entry = rooms[i];
      if (entry !== undefined && isRecord(entry)) {
        const room = parseRoom(entry);
        if (room.id !== '') {
          list.push(room);
        }
      }
    }
    state.rooms = list;
  }
  if (Array.isArray(data.agents)) {
    const agents = data.agents as Object[];
    const list: Agent[] = [];
    for (let i = 0; i < agents.length; i += 1) {
      const entry = agents[i];
      if (entry !== undefined && isRecord(entry)) {
        const agent = parseAgent(entry);
        if (agent.id !== '') {
          list.push(agent);
        }
      }
    }
    state.agents = list;
  }
  // 侧栏分区（US6）：带 `[]` 就是已清空（merge 用 mergeBlock 语义处理「没带」）。
  if (Array.isArray(data.sections)) {
    const secs = data.sections as Object[];
    const secList: Section[] = [];
    for (let i = 0; i < secs.length; i += 1) {
      const entry = secs[i];
      if (entry !== undefined && isRecord(entry)) {
        const section = parseSection(entry);
        if (section.id !== '') {
          secList.push(section);
        }
      }
    }
    state.sections = secList;
  }
  if (data.mainBotId !== undefined) {
    state.mainBotId = typeof data.mainBotId === 'string' ? (data.mainBotId as string) : null;
  }
  if (Array.isArray(data.mainBotIds)) {
    state.mainBotIds = readStrList(data.mainBotIds as Object);
  }
  if (Array.isArray(data.models)) {
    const models = data.models as Object[];
    const list: ModelRef[] = [];
    for (let i = 0; i < models.length; i += 1) {
      const entry = models[i];
      if (entry !== undefined && isRecord(entry)) {
        list.push(parseModelRef(entry));
      }
    }
    state.models = list;
  }
  if (typeof data.defaultModel === 'string') {
    state.defaultModel = data.defaultModel as string;
  }
  if (typeof data.memory === 'boolean') {
    state.memory = data.memory as boolean;
  }

  // T2 卡片块：`undefined` = 本次没带（保留旧值）；`{}` = 已清空（空 Map）。
  if (data.questions !== undefined) {
    const map = new Map<string, Question>();
    const rawQuestions = data.questions as Record<string, Object>;
    const keys = Object.keys(rawQuestions);
    for (let i = 0; i < keys.length; i += 1) {
      const entry = at(rawQuestions, keys[i]);
      if (entry !== undefined) {
        map.set(keys[i], parseQuestion(entry));
      }
    }
    state.questions = map;
  }
  if (data.views !== undefined) {
    const map = new Map<string, ShownView>();
    const rawViews = data.views as Record<string, Object>;
    const keys = Object.keys(rawViews);
    for (let i = 0; i < keys.length; i += 1) {
      const entry = at(rawViews, keys[i]);
      if (entry !== undefined) {
        map.set(keys[i], parseShownView(entry));
      }
    }
    state.views = map;
  }
  if (data.secretRequests !== undefined) {
    const map = new Map<string, SecretRequest[]>();
    const rawRequests = data.secretRequests as Record<string, Object>;
    const keys = Object.keys(rawRequests);
    for (let i = 0; i < keys.length; i += 1) {
      const list = readObjectList(at(rawRequests, keys[i]));
      const parsed: SecretRequest[] = [];
      for (let j = 0; j < list.length; j += 1) {
        parsed.push(parseSecretRequest(list[j]));
      }
      map.set(keys[i], parsed);
    }
    state.secretRequests = map;
  }
  if (data.secrets !== undefined) {
    // 管理页「密钥」列表（`team.secrets`）。空数组 = host 明确清空。
    const items = readObjectList(data.secrets as Object);
    const list: SecretView[] = [];
    for (let i = 0; i < items.length; i += 1) {
      const view = parseSecretView(items[i]);
      if (view.name !== '') {
        list.push(view);
      }
    }
    state.secrets = list;
  }
  if (data.connectorRequests !== undefined) {
    const map = new Map<string, ConnectorRequest[]>();
    const rawRequests = data.connectorRequests as Record<string, Object>;
    const keys = Object.keys(rawRequests);
    for (let i = 0; i < keys.length; i += 1) {
      const list = readObjectList(at(rawRequests, keys[i]));
      const parsed: ConnectorRequest[] = [];
      for (let j = 0; j < list.length; j += 1) {
        parsed.push(parseConnectorRequest(list[j]));
      }
      map.set(keys[i], parsed);
    }
    state.connectorRequests = map;
  }
  if (data.mailRequests !== undefined) {
    const map = new Map<string, MailRequest[]>();
    const rawRequests = data.mailRequests as Record<string, Object>;
    const keys = Object.keys(rawRequests);
    for (let i = 0; i < keys.length; i += 1) {
      const list = readObjectList(at(rawRequests, keys[i]));
      const parsed: MailRequest[] = [];
      for (let j = 0; j < list.length; j += 1) {
        parsed.push(parseMailRequest(list[j]));
      }
      map.set(keys[i], parsed);
    }
    state.mailRequests = map;
  }
  if (data.learning !== undefined) {
    const map = new Map<string, LearningProposal[]>();
    const rawLearning = data.learning as Record<string, Object>;
    const keys = Object.keys(rawLearning);
    for (let i = 0; i < keys.length; i += 1) {
      const list = readObjectList(at(rawLearning, keys[i]));
      const parsed: LearningProposal[] = [];
      for (let j = 0; j < list.length; j += 1) {
        parsed.push(parseLearningProposal(list[j], keys[i]));
      }
      map.set(keys[i], parsed);
    }
    state.learning = map;
  }
  if (data.btwCards !== undefined) {
    const map = new Map<string, BtwCard[]>();
    const rawCards = data.btwCards as Record<string, Object>;
    const keys = Object.keys(rawCards);
    for (let i = 0; i < keys.length; i += 1) {
      const list = readObjectList(at(rawCards, keys[i]));
      const parsed: BtwCard[] = [];
      for (let j = 0; j < list.length; j += 1) {
        parsed.push(parseBtwCard(list[j]));
      }
      map.set(keys[i], parsed);
    }
    state.btwCards = map;
  }
  if (data.sideChats !== undefined) {
    const map = new Map<string, SideChat[]>();
    const rawChats = data.sideChats as Record<string, Object>;
    const keys = Object.keys(rawChats);
    for (let i = 0; i < keys.length; i += 1) {
      const list = readObjectList(at(rawChats, keys[i]));
      const parsed: SideChat[] = [];
      for (let j = 0; j < list.length; j += 1) {
        parsed.push(parseSideChat(list[j]));
      }
      map.set(keys[i], parsed);
    }
    state.sideChats = map;
  }
  if (data.browserHolds !== undefined) {
    const map = new Map<string, BrowserHold>();
    const rawHolds = data.browserHolds as Record<string, Object>;
    const keys = Object.keys(rawHolds);
    for (let i = 0; i < keys.length; i += 1) {
      const entry = at(rawHolds, keys[i]);
      if (entry !== undefined) {
        map.set(keys[i], parseBrowserHold(entry));
      }
    }
    state.browserHolds = map;
  }
  if (data.capabilities !== undefined) {
    const items = readObjectList(data.capabilities as Object);
    const list: CapabilityItem[] = [];
    for (let i = 0; i < items.length; i += 1) {
      list.push(parseCapabilityItem(items[i]));
    }
    state.capabilities = list;
  }
  if (data.capabilityStatuses !== undefined) {
    // 两种形状：`statuses[name]`（扁平）与 `statuses[botId][name]`（按 Bot 分组）。
    const byName = new Map<string, CapabilityStatus>();
    const byBot = new Map<string, Map<string, CapabilityStatus>>();
    const rawStatuses = data.capabilityStatuses as Record<string, Object>;
    const keys = Object.keys(rawStatuses);
    for (let i = 0; i < keys.length; i += 1) {
      const entry = at(rawStatuses, keys[i]);
      if (entry === undefined) {
        continue;
      }
      const record = asRecord(entry);
      const stateValue = at(record, 'state');
      if (typeof stateValue === 'string') {
        byName.set(keys[i], parseCapabilityStatus(entry));
        continue;
      }
      const nested = new Map<string, CapabilityStatus>();
      const names = Object.keys(record);
      for (let j = 0; j < names.length; j += 1) {
        const inner = at(record, names[j]);
        if (inner !== undefined && isRecord(inner)) {
          nested.set(names[j], parseCapabilityStatus(inner));
        }
      }
      byBot.set(keys[i], nested);
    }
    state.capabilityStatusesByName = byName;
    state.capabilityStatusesByBot = byBot;
  }
  if (data.connectors !== undefined) {
    state.connectors = parseConnectorsView(data.connectors as Object);
  }
  if (data.inbox !== undefined && data.inbox !== null && isRecord(data.inbox as Object)) {
    state.inbox = parseInbox(data.inbox as Object);
  }

  // T3 工作态
  if (data.work !== undefined && isRecord(data.work as Object)) {
    state.work = parseWorkState(data.work as Object);
  }
  if (data.computerLive !== undefined && isRecord(data.computerLive as Object)) {
    state.computerLive = parseComputerLive(data.computerLive as Object);
  }
  if (data.activity !== undefined) {
    const map = new Map<string, string>();
    const rawActivity = data.activity as Record<string, Object>;
    const keys = Object.keys(rawActivity);
    for (let i = 0; i < keys.length; i += 1) {
      map.set(keys[i], readStr(at(rawActivity, keys[i])));
    }
    state.activity = map;
  }
  if (data.botTails !== undefined) {
    const map = new Map<string, BotTail>();
    const rawTails = data.botTails as Record<string, Object>;
    const keys = Object.keys(rawTails);
    for (let i = 0; i < keys.length; i += 1) {
      const entry = at(rawTails, keys[i]);
      if (entry !== undefined) {
        map.set(keys[i], parseBotTail(entry));
      }
    }
    state.botTails = map;
  }
  if (data.exchangeTurns !== undefined) {
    const map = new Map<string, number[]>();
    const rawTurns = data.exchangeTurns as Record<string, Object>;
    const keys = Object.keys(rawTurns);
    for (let i = 0; i < keys.length; i += 1) {
      const list = readObjectList(at(rawTurns, keys[i]));
      const parsed: number[] = [];
      for (let j = 0; j < list.length; j += 1) {
        parsed.push(readNum(list[j]));
      }
      map.set(keys[i], parsed);
    }
    state.exchangeTurns = map;
  }

  // 元信息
  if (typeof data.workspace === 'string') {
    state.workspace = data.workspace as string;
  }
  if (typeof data.dataPath === 'string') {
    state.dataPath = data.dataPath as string;
  }
  if (typeof data.version === 'string') {
    state.version = data.version as string;
  }
  if (data.prefs !== undefined && isRecord(data.prefs as Object)) {
    state.prefs = parseTeamPrefs(data.prefs as Object);
  }
  // 权限三档目录：`null` / 缺失都不写（页面回退固定预设，merge 保留上一份）。
  if (data.permissions !== undefined && data.permissions !== null && isRecord(data.permissions as Object)) {
    state.permissions = parsePermissionPreset(data.permissions as Object);
  }
  // v0.4.15（RN `connection.ts:184`）：只读原因串；null / 缺省 / 非字符串 → 不写（merge 保留）。
  const readOnlyRaw = data.readOnly;
  if (typeof readOnlyRaw === 'string') {
    state.readOnly = readOnlyRaw as string;
  }
  // 附件大小上限（RN `connection.ts:214` `team.imageLimits`）：缺失不写（merge 保留）。
  if (data.imageLimits !== undefined && isRecord(data.imageLimits as Object)) {
    state.imageLimits = parseImageLimits(data.imageLimits as Object);
  }
  return state;
}

/** RN `connection.ts:214-221` 的 `imageLimits`：字段全可选，没给的保持 undefined。 */
function parseImageLimits(raw: Object): ImageLimits {
  const r = asRecord(raw);
  const limits = new ImageLimits();
  const maxImageBytes = at(r, 'maxImageBytes');
  if (typeof maxImageBytes === 'number') {
    limits.maxImageBytes = maxImageBytes;
  }
  const maxFileBytes = at(r, 'maxFileBytes');
  if (typeof maxFileBytes === 'number') {
    limits.maxFileBytes = maxFileBytes;
  }
  const maxBatchBytes = at(r, 'maxBatchBytes');
  if (typeof maxBatchBytes === 'number') {
    limits.maxBatchBytes = maxBatchBytes;
  }
  const maxImagesPerMessage = at(r, 'maxImagesPerMessage');
  if (typeof maxImagesPerMessage === 'number') {
    limits.maxImagesPerMessage = maxImagesPerMessage;
  }
  const maxMessageImageBytes = at(r, 'maxMessageImageBytes');
  if (typeof maxMessageImageBytes === 'number') {
    limits.maxMessageImageBytes = maxMessageImageBytes;
  }
  const mediaTypes = at(r, 'mediaTypes');
  if (mediaTypes !== undefined) {
    limits.mediaTypes = readStrList(mediaTypes);
  }
  return limits;
}

