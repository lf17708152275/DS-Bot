// Strict data models for the DS-Bot HarmonyOS client.
//
// 语义唯一来源：`mobile/src/connection.ts`（20+ interface）、`team/connectors.ts`、
// `team/usage.ts`、`screens/chat/learning.ts`。本文件只放类型，不含解析逻辑（见 Parse.ets）
// 与合并逻辑（见 Merge.ets）。
//
// 约定（与 docs/migration/02-architecture.md §ADR-2 一致）：
// - 业务对象一律 `class` + 默认值；不用 `interface` + 可选字段。
// - 例外：字段“是否被 host 带上”本身有语义的（如 `Bot.preview`、`InboxItem.roomId`、
//   `TeamState.questions`），保留 `?:` / `| undefined`，解析层靠它区分“本次没带”。
// - `Record<string, T>` 只出现在解析入口（Parse.ets 的 RawTeam）与 `BlueprintNode.raw`。
// - 枚举型字符串保留 `string` + 模块级常量，不用 `enum`。

// ---------------------------------------------------------------- 身份与连接

export class DeviceIdentity {
  deviceId: string = '';
  publicKey: string = '';
  privateKey: string = '';
  accessToken: string = '';
}

export class SavedComputer {
  server: string = '';
  hostDeviceId: string = '';
  hostKey: string = '';
  name: string = '';
  addedAt: number = 0;
  pairingCode: string = '';
}

export class ComputerList {
  activeId: string | null = null;
  computers: SavedComputer[] = [];
}

/** `hello` 回包：`api === null` 表示电脑端 DS Bot 版本过旧。 */
export class Hello {
  api: number | null = null;
  capabilities: string[] = [];
  boot: string = '';
  seq: number = 0;
  /**
   * v0.4.14 新增（`mobile/src/team/link.ts:59`）：电脑端当前 `state.revision`。
   * 手机侧重连时用它判断「新 boot 是否带回了更低的 revision」，避免旧修订号比较
   * 把新状态拒之门外。老主机不带 → undefined。
   */
  revision?: number;
  /** v0.4.14 `hello.readOnly`：主机只读态（`null` → false）。T031 起用于 UI 置灰。 */
  readOnly: boolean = false;
  /** v0.4.14 `hello.memory`：电脑端是否启用记忆。 */
  memory: boolean = true;
}

// ---------------------------------------------------------------- 值对象

/** 头像：`shape` 为内置图案；`image` 为 base64；`imageRef` 为内容哈希（avatars:'ref' 模式）。 */
export class AvatarInfo {
  shape?: string;
  image?: string;
  imageRef?: string;
}

/** `avatar` 端点回包。 */
export class AvatarAnswer {
  ref: string = '';
  image: string = '';
}

/** 凭证/余额失败：挡住这个 Bot 直到用户处理（connection.ts:31-32）。 */
export class BotBlocked {
  code: string = '';
  status: number = 0;
  provider: string = '';
  at: number = 0;
  /** v0.4.12 `nav/pending.ts` fromTeam 的 blocked 行要用（群内卡死 / 按会话定位）。 */
  roomId?: string;
  sessionId?: string;
}

/** 最新一轮的失败（按 part 记，后来成功了就清）。 */
export class BotFailure {
  turn: number = 0;
  code: string = '';
  message: string = '';
  provider: string = '';
  at: number = 0;
}

/** Bot 的后台任务（connection.ts:10-23）。 */
export class BotTask {
  id: string = '';
  title: string = '';
  status: string = '';
  sessionId: string = '';
  roomId?: string;
  origin?: string;
  startedAt: number = 0;
  updatedAt: number = 0;
  endedAt: number = 0;
  summary: string = '';
  error: string = '';
  running: boolean = false;
}

/** 模型目录条目（`state.models`）。 */
export class ModelRef {
  ref: string = '';
  name: string = '';
  provider: string = '';
  providerName: string = '';
}

// ---------------------------------------------------------------- Bot / Room / Agent

/**
 * 一个 Bot。字段分两类：
 * - 必答字段（host 一定会带）→ 默认值；
 * - `?` 字段（host 可能不带，UI/合并靠 `undefined` 判断）→ 保留可选。
 */
export class Bot {
  id: string = '';
  name: string = '';
  role?: string;
  /** DSH 权限预设；未设 = 用默认预设。 */
  permission: string = '';
  blocked?: BotBlocked;
  /** 按 part 记的最新失败。 */
  failures: Map<string, BotFailure> = new Map<string, BotFailure>();
  color?: string;
  avatar?: AvatarInfo;
  model: string = '';
  appliedModel: string = '';
  capabilities: string[] = [];
  browser: boolean = false;
  effort: string = '';
  workDir: string = '';
  main: boolean = false;
  /** RN 字段名是 `private`；`private` 在 ArkTS 是修饰符保留字，改名 isPrivate。 */
  isPrivate: boolean = false;
  instructions: string = '';
  sessionId?: string;
  parts: string[] = [];
  tasks: BotTask[] = [];
  waiting: boolean = false;
  pinned: boolean = false;
  /** 置顶区显式序号（`conversation-order.js` `comparePinOrder`）；`undefined` = 未排名。 */
  pinOrder?: number;
  /** 所属侧栏分区（US6 / feat/sidebar-drag-reorder）；`undefined` = 未分组。 */
  sectionId?: string;
  hidden: boolean = false;
  createdAt: number = 0;
  /** 尾部元数据由 `botTails` 增量投影，未带时保持 undefined。 */
  lastAt?: number;
  lastBotAt?: number;
  latestTurn?: number;
  preview?: string;
}

export class Room {
  id: string = '';
  name: string = '';
  avatar?: AvatarInfo;
  workDir: string = '';
  preview?: string;
  lastAt?: number;
  members?: string[];
  admin: string = '';
  mode: string = '';
  notice: string = '';
  named: boolean = false;
  sessionId?: string;
  pinned: boolean = false;
  /** 置顶区显式序号（同 `Bot.pinOrder`）。 */
  pinOrder?: number;
  /** 所属侧栏分区（同 `Bot.sectionId`）。 */
  sectionId?: string;
  hidden: boolean = false;
  createdAt: number = 0;
}

/** 侧栏分区（US6；host `channel.js` view 的 `sections`，RN `connection.ts` 同名形状）。 */
export class Section {
  id: string = '';
  name?: string;
  collapsed?: boolean;
  color?: string;
}

/** 团队的 DSH Agent：纯 DSH 会话，不是 Bot。 */
export class Agent {
  id: string = '';
  name?: string;
  sessions: string[] = [];
  createdAt: number = 0;
}

export class TeamPrefs {
  theme: string = 'system';
  accent: string = '';
  layout: string = '';
  width: number = 0;
  flatWidth: number = 0;
  enterToSend: boolean = true;
  motion: string = '';
  effects: string = '';
  usageModelColors: Map<string, string> = new Map<string, string>();
  /** 团队自带主题表（`prefs.themes`，键 `my-…`；T048 多主题，D-072）。 */
  themes: Record<string, Object> = {};
}

// ---------------------------------------------------------------- 卡片块（T2）

export class QuestionOption {
  label: string = '';
}

export class Question {
  id: string = '';
  question: string = '';
  detail: string = '';
  options: QuestionOption[] = [];
  multiSelect: boolean = false;
}

/**
 * NeedsYou 的一行（`ds-bot/src/host/inbox.js`）。`id` 形如 `kind:ref`；
 * `text` 之后的字段只有部分 kind 有 → 保留可选，判断“有无”靠 `undefined`。
 */
export class InboxItem {
  id: string = '';
  kind: string = '';
  group: string = GROUP_DECIDE;
  ref: string = '';
  at: number = 0;
  botId?: string;
  roomId?: string;
  sessionId?: string;
  taskId?: string;
  text: string = '';
  tool: string = '';
  note: string = '';
  taskTitle: string = '';
  need: string = '';
  connectorId: string = '';
  to: string = '';
  surface: string = '';
  reason: string = '';
  status: number = 0;
  provider: string = '';
  // count/limit 可选：RN 是 `count ?? limit ?? 0`，count 为 0 是真值（暂停在中继前），
  // 只有「没带」才回退 limit（T020 对拍修正；Parse 仅在 host 真带了数字时赋值）。
  limit?: number;
  count?: number;
  proposal: string = '';
}

export class InboxCounts {
  decide: number = 0;
  fix: number = 0;
  suggest: number = 0;
}

export class Inbox {
  count: number = 0;
  counts: InboxCounts = new InboxCounts();
  items: InboxItem[] = [];
}

export class ApprovalDetail {
  text: string = '';
  code: string = '';
}

export class Approval {
  id: string = '';
  sessionId: string = '';
  botId: string = '';
  roomId?: string;
  taskId?: string;
  taskTitle: string = '';
  at: number = 0;
  tool: string = '';
  reason: string = '';
  detail?: ApprovalDetail;
  answerable: boolean = true;
}

/** RN 的 `scope` 是 `string | string[]`，这里统一成数组。 */
export class SecretRequest {
  id: string = '';
  name: string = '';
  scope: string[] = [];
  status: string = '';
  /** `'allow'` = 允许 Bot 使用已有密钥；其余 = 需要填一个新密钥（RN `dock.tsx:256`）。 */
  kind: string = '';
  /** host `secrets.js` 随请求下发的用途说明（`SecretBody` 在密钥名下显示；D-055 补）。 */
  purpose?: string;
  /** v0.4.12：群内发起的密钥请求带 `roomId`（#2925，仅入 Inbox，不进成员私聊）。 */
  roomId?: string;
  sessionId?: string;
}

/**
 * `state.secrets` 的一行（`ds-bot/src/host/secrets.js:1215-1235` `secretView()`）。
 *
 * 字段说明：
 * - RN 只用到 `name` / `description` / `scope`（`mobile/src/screens/manage.tsx:1196` 的内联类型）；
 * - 但 host 实际给的是 `name/purpose/scope/requestedBy/createdAt/updatedAt`（+ 外部密钥的
 *   `kind/providerId/reference/externalStatus`），管理页要用到 `purpose`/`kind`/`updatedAt`，
 *   所以这里按 host 的真实形状收，`description` 一并保留（RN 类型里的名字）。
 * - `scope` 在 host 是 `'all' | string | string[]` 三态，统一成 `string[]`：
 *   `'all'` → `[SECRET_SCOPE_ALL]`；单个 id → `['botId']`。
 */
export class SecretView {
  name: string = '';
  description: string = '';
  /** host 的 `purpose`（RN 内联类型里叫 `description`，两者都收着）。 */
  purpose: string = '';
  /** 空数组 = host 没给 scope（不显示第二行）。 */
  scope: string[] = [];
  requestedBy: string = '';
  createdAt: number = 0;
  updatedAt: number = 0;
  /** 只有外部引用的密钥带 `kind`（`'external'`）。 */
  kind: string = '';
}

export class ConnectorRequest {
  id: string = '';
  connectorId: string = '';
  name: string = '';
  purpose: string = '';
  callId: string = '';
  sessionId: string = '';
  status: string = '';
}

export class MailAttachment {
  name: string = '';
  path: string = '';
  size: number = 0;
}

export class MailRequest {
  id: string = '';
  sessionId: string = '';
  to: string = '';
  cc: string = '';
  bcc: string = '';
  subject: string = '';
  body: string = '';
  attachments: MailAttachment[] = [];
  attachmentDetails: MailAttachment[] = [];
  status: string = '';
}

/** 学习提案（`screens/chat/learning.ts`）。 */
export class LearningEdit {
  op: string = '';
  old: string = '';
  text: string = '';
  why: string = '';
}

export class LearningProposal {
  id: string = '';
  botId: string = '';
  kind: string = '';
  action: string = '';
  name: string = '';
  description: string = '';
  content: string = '';
  previousContent: string = '';
  why: string = '';
  folder: string = '';
  edits: LearningEdit[] = [];
}

export class BtwCard {
  id: string = '';
  partId: string = '';
  question: string = '';
  answer: string = '';
  failure: string = '';
  status: string = '';
}

export class BtwEntry {
  id: string = '';
  question: string = '';
  answer: string = '';
  status: string = '';
  failure: string = '';
}

export class SideChat {
  chatId: string = '';
  entries: BtwEntry[] = [];
}

export class BrowserHold {
  /** v0.4.12 computerLive.holds 的 `hold.id`（`ch-${hold.id ?? botId}` 用）；浏览器 hold 无 id。 */
  id: string = '';
  by: string = '';
  fromBot: boolean = false;
  reason: string = '';
  note: string = '';
  callId: string = '';
}

export class ComputerAsk {
  id: string = '';
  botId: string = '';
  appName: string = '';
  roomId: string = '';
}

export class ComputerLive {
  asks: Map<string, ComputerAsk> = new Map<string, ComputerAsk>();
  holds: Map<string, BrowserHold> = new Map<string, BrowserHold>();
}

// ---------------------------------------------------------------- 工作态（T3）

/** `work.bots[botId]` / `work.agents[agentId]`。 */
export class WorkBot {
  tool: string = '';
  said: string = '';
  note: string = '';
  target: string = '';
  switching: boolean = false;
  folder: boolean = false;
  roomId: string = '';
  /** v0.4.14 实况归约用：本轮开始时刻（`work.bots[id].since`）。 */
  since?: number;
}

/** `work.rooms[roomId][]` 的一行。 */
export class WorkRoom {
  botId: string = '';
  tool: string = '';
  said: string = '';
  note: string = '';
  target: string = '';
  /** 该成员开始本步的时刻（`work.rooms[id].since`）。 */
  since?: number;
  /** 群里当前发言人（`work.rooms[id].speaking === true`）。 */
  speaking: boolean = false;
}

export class WaitingState {
  bots: string[] = [];
  rooms: string[] = [];
}

export class WorkState {
  bots: Map<string, WorkBot> = new Map<string, WorkBot>();
  agents: Map<string, WorkBot> = new Map<string, WorkBot>();
  rooms: Map<string, WorkRoom[]> = new Map<string, WorkRoom[]>();
  approvals: Approval[] = [];
  waiting: Map<string, WaitingState> = new Map<string, WaitingState>();
  turns: Map<string, number> = new Map<string, number>();
}

/** `botTails` 的单条：unchanged 轮询时的实时尾巴。字段可缺（`??` 回退到 Bot 自身值）。 */
export class BotTail {
  lastAt?: number;
  lastBotAt?: number;
  latestTurn?: number;
  preview?: string;
}

// ---------------------------------------------------------------- 能力 / 连接器

export class CapabilityStatus {
  state: string = '';
  error: string = '';
}

export class CapabilityItem {
  name: string = '';
  description: string = '';
  kind: string = '';
  transport: string = '';
  command: string = '';
  args: string[] = [];
  env: Map<string, string> = new Map<string, string>();
  url: string = '';
  headers: Map<string, string> = new Map<string, string>();
  content: string = '';
  items: string[] = [];
  status: string = '';
  approved: boolean = true;
}

export class ConnectorClient {
  id: string = '';
  deviceFlow: boolean = false;
}

export class ConnectorAuth {
  kind: string = '';
  keyUrl: string = '';
  /** RN 里叫 `token`，语义是“已有 token”的布尔标记，不是 token 本身。 */
  token: boolean = false;
  client: ConnectorClient = new ConnectorClient();
  /**
   * v0.4.15（RN `ConnectorAuth.allowlist`）：远端 MCP 只允许已批准客户端，
   * 手机端不能连（`isAllowlistBlocked`）。对象存在即 `hasAllowlist`（空对象也算）。
   */
  hasAllowlist: boolean = false;
  allowlistLocalUrl: string = '';
  allowlistDocsUrl: string = '';
}

export class ConnectorPending {
  kind: string = '';
  url: string = '';
  userCode: string = '';
  verificationUri: string = '';
}

/** `ds-bot/src/host/connectors/index.js` `rowFor`。 */
export class ConnectorRow {
  id: string = '';
  name: string = '';
  about: string = '';
  state: string = '';
  account: string = '';
  error: string = '';
  /** RN 是工具数量（number），不是名字列表。 */
  tools: number = 0;
  custom: boolean = false;
  readOnly: boolean = false;
  auth: ConnectorAuth = new ConnectorAuth();
  pending: ConnectorPending | undefined = undefined;
}

/** `state.connectors`：是对象（行 + 邮箱），不是数组本身。 */
export class ConnectorsView {
  connectors: ConnectorRow[] = [];
  mailAvailable: boolean = false;
  google: boolean = false;
}

// ---------------------------------------------------------------- 蓝图（T4）

/**
 * `ShownView.view` 是电脑端画的任意 JSON 树（`screens/chat/view.tsx`）。
 * `raw` 是唯一允许 `Record` 的字段：未知字段原样透传，`view-reply` 回写时可能要用。
 */
export class BlueprintNode {
  type: string = '';
  id: string = '';
  /** 字面量，或 `{ '=': 'expr' }`；阶段 1 只渲染占位。 */
  value: Object | undefined = undefined;
  text: string = '';
  children: BlueprintNode[] = [];
  options: BlueprintNode[] = [];
  lets: Map<string, Object> = new Map<string, Object>();
  raw: Record<string, Object> = {};
}

/** 一张“电脑端画的卡片”（`DockView` / `memory-ask` 的 view）。 */
export class ShownView {
  id: string = '';
  callId: string = '';
  callSessionId: string = '';
  title: string = '';
  view: BlueprintNode | undefined = undefined;
}

// ---------------------------------------------------------------- 用量（T5）

/**
 * RN 的 `UsageRow` 是 9 元组 `[hour, owner, model, kind, input, cacheRead, cacheWrite, output, calls]`
 * （`ds-bot/src/client/usage-data.js`）。ArkTS 没有 tuple，改成具名字段。
 */
export class UsageRow {
  hour: string = '';
  owner: number = 0;
  model: number = 0;
  kind: number = 0;
  input: number = 0;
  cacheRead: number = 0;
  cacheWrite: number = 0;
  output: number = 0;
  calls: number = 0;
}

export class UsageOwner {
  key: string = '';
  id: string = '';
  name: string = '';
  kind: string = '';
  deleted: boolean = false;
}

export class UsageModelRef {
  key: string = '';
  name: string = '';
  model: string = '';
  providerName: string = '';
  provider: string = '';
}

export class UsageView {
  now: string = '';
  scanning: boolean = false;
  owners: UsageOwner[] = [];
  models: UsageModelRef[] = [];
  kinds: string[] = [];
  rows: UsageRow[] = [];
}

/** `usage-summary` 的一组计数（`Totals = input/cacheRead/cacheWrite/output`）。 */
export class UsageTotals {
  input: number = 0;
  cacheRead: number = 0;
  cacheWrite: number = 0;
  output: number = 0;
}

export class UsageModelTotals {
  key: string = '';
  name: string = '';
  input: number = 0;
  cacheRead: number = 0;
  cacheWrite: number = 0;
  output: number = 0;
}

export class UsageSummary {
  day: UsageTotals | undefined = undefined;
  week: UsageTotals | undefined = undefined;
  month: UsageTotals | undefined = undefined;
  models: UsageModelTotals[] = [];
}

/** `run-stats`：DSH 自己的整日志统计。 */
export class SessionStats {
  turns: number = 0;
  steps: number = 0;
}

export class ContextPressure {
  pressureTokens: number = 0;
  contextWindow: number = 0;
}

export class RunStats {
  sessionStats: SessionStats | undefined = undefined;
  contextPressure: ContextPressure | undefined = undefined;
  /**
   * v0.4.15（RN `manage.tsx:UsageSummary`）：`tokenUsage` 四桶 —— 输入（未缓存/缓存读/缓存写）+ 输出。
   * host 未给（非本机 agent 等）时 undefined，用量摘要行整体隐藏。
   */
  tokenUsage: RunTokenUsage | undefined = undefined;
}

/** `run-stats.tokenUsage` 的四个桶（RN `UsageSummary` 的解构字段，v0.4.15）。 */
export class RunTokenUsage {
  uncachedInputTokens: number = 0;
  cacheReadTokens: number = 0;
  cacheWriteTokens: number = 0;
  outputTokens: number = 0;
}

// ---------------------------------------------------------------- 网络应答（L2）

/** `notices` 回包（`notification-bridge.ts`）。 */
export class NoticeEntry {
  seq: number = 0;
  kind: string = '';
  botId: string = '';
  name: string = '';
  roomId: string = '';
  title: string = '';
  sessionId: string = '';
  text: string = '';
  time: number = 0;
  boot: string = '';
}

export class NoticesPage {
  boot: string = '';
  seq: number = 0;
  /**
   * `true` = 客户端游标与电脑端这一轮 `boot` 对不上（电脑端重启过），或者落后超过保留区
   * （`mobile.js:374-380`）。电脑端会把这一轮保留的条目一并回给客户端，客户端按 RN
   * `link.ts:366` 的规则「有历史游标才回放」处理。
   */
  reset: boolean = false;
  notices: NoticeEntry[] = [];
}

/** `file-download` 的一块（`ds-bot/src/shared/file-chunks.js`）。 */
export class FileChunk {
  /** base64。 */
  bytes: string = '';
  name: string = '';
  mime: string = '';
  size: number = 0;
  /** 老 host 返回整文件时不带分块元数据 → `hasNext === false`。 */
  hasNext: boolean = false;
  nextOffset: number = 0;
  done: boolean = false;
  /** 文件版本：电脑端给的是**字符串** —— 附件路径用 `attachmentId`、溢出文件用 sha256 hex（`mobile.js:835` / `:880`）。 */
  version: string = '';
}

export class TextFile {
  text: string = '';
  truncated: boolean = false;
}

/** `image` / `markdown-image` 回包。 */
export class ImageBlob {
  mime: string = '';
  /** base64。`image` 端点给 `data`、`markdown-image` 给 `bytes`，解析时统一到这里。 */
  bytes: string = '';
  size: number = 0;
  rev: string = '';
  unchanged: boolean = false;
}

/**
 * `stage-upload-start` / `stage-upload-chunk` / `stage-upload-finish` 的回包
 * （RN `team/upload.ts` 的三个回包形状合并成一个；host 没给的字段保持 undefined，
 * 由上传循环按场景取用：快速路径读 `id`/`size`，流式路径读 `uploadId`/`offset`/`chunkBytes`）。
 */
export class StageUploadAck {
  id?: string;
  uploadId?: string;
  offset: number = 0;
  chunkBytes?: number;
  done: boolean = false;
  size?: number;
}

/**
 * 电脑端送来的一张图：原始字节的 base64 + MIME（RN `team/save-image-core.ts` 的
 * `Photo`；无 Web 的 `blob` 变体 —— 鸿蒙侧图片缓存与 RN 原生一致走内存 data URI，
 * 见 `services/ImageCache.ets`）。
 */
export class Photo {
  mime: string = '';
  /** base64。 */
  data: string = '';
  name?: string;
}

/** `browser-frame` 回包。 */
export class BrowserFrame {
  mime: string = '';
  /** base64 JPEG。 */
  data: string = '';
  title: string = '';
  url: string = '';
}

/** `efforts` 回包（`model-menu.tsx` 只用 `id` / `defaultEffort`）。 */
export class EffortChoice {
  id: string = '';
  name: string = '';
  /** v0.4.14 host 可带说明（可选，缺省不展示）。 */
  description: string = '';
}

export class EffortsView {
  efforts: EffortChoice[] = [];
  defaultEffort: string = '';
}

// ---------------------------------------------------------------- 本机 CLI agent（v0.4.14）
//
// 权威源：`mobile/src/team/model-picker.ts:37-77`。
// `local-agents` 回包 = `{ detected[], profiles[], custom[] }`；
// `local-agent-models` 回包 = 该 route 下的模型数组（元素与 `state.models` 同形）。

/** `local-agents.detected[]`：自动扫描到的本机 CLI agent。 */
export class LocalAgentDetected {
  route: string = '';
  name: string = '';
  version: string = '';
  /** 登录方式描述（如 `oauth` / `api-key`）。 */
  signIn: string = '';
  /** 是否已登录；`undefined` = 主机没给（不要当成未登录）。 */
  signedIn?: boolean;
  /** 该 agent 是否可用（主机可选）。 */
  available?: boolean;
}

/** `local-agents.profiles[]`：同一 CLI 的多个具名配置（如 work / personal）。 */
export class LocalAgentProfile {
  id: string = '';
  route: string = '';
  baseRoute: string = '';
  name: string = '';
  displayName: string = '';
  version: string = '';
  signIn: string = '';
  signedIn?: boolean;
  available?: boolean;
}

/** `local-agents.custom[]`：用户手工登记的可执行文件。 */
export class LocalAgentCustom {
  route: string = '';
  name: string = '';
  command: string = '';
  args: string[] = [];
  available?: boolean;
}

/** `local-agents` 回包。 */
export class LocalAgentsView {
  detected: LocalAgentDetected[] = [];
  profiles: LocalAgentProfile[] = [];
  custom: LocalAgentCustom[] = [];
}

/** `local-agent-models` 的一个模型（与 `ModelRef` 同形，保留本机 agent 专用字段）。 */
export class LocalAgentModel {
  ref: string = '';
  name: string = '';
  id: string = '';
  provider: string = '';
  providerName: string = '';
  needsKey: boolean = false;
}

/** `local-agent-models` 回包（端点本身返回数组，这里包一层便于调用方携带 route）。 */
export class LocalAgentModels {
  route: string = '';
  models: LocalAgentModel[] = [];
}

// ---------------------------------------------------------------- 记忆（`memory-view`）

/**
 * 一条记忆（电脑端 `panelEntries`，`ds-bot/src/host/memory.js:2864-2868`）。
 * `topic` / `added` / `by` / `source` / `until` 在 host 侧可能是 `null` → 这里统一成 `''`。
 * `added` 是「今天」的日期字符串，不是时间戳。
 */
export class MemoryEntryView {
  scope: string = '';
  topic: string = '';
  text: string = '';
  id: string = '';
  added: string = '';
  by: string = '';
  source: string = '';
  until: string = '';
  pinned: boolean = false;
  expired: boolean = false;
}

/** `summary`：`{ text, at }`，host 在没有摘要时给 `null`。 */
export class MemorySummaryView {
  text: string = '';
  at: number = 0;
}

/** `places`：可切换的记忆归属（`memory.js:3144-3147`）。 */
export class MemoryPlaceView {
  key: string = '';
  /** `'bot'` / `'group'`。 */
  kind: string = '';
  name: string = '';
}

/**
 * `memory-view` 回包（`ds-bot/src/host/memory.js:3131-3149` 的 `memoryView`）。
 *
 * `memory-ask` / `memory-add` / `memory-edit` / `memory-forget` 的 `view` 也是这一份形状
 * （`return memoryView(panelBody(panel))`），所以统一成这一个类型。
 * `sizes` / `limits` / `keys` 是按 scope 标签（`own` / `team` / `group`）索引的映射；
 * `limits` 里除每个 scope 的字节上限外还带 `MEMORY_LIMITS` 的公共上限
 * （`memory-entries.js:9`：`entry/group/bot/team/topic/topics`），所以键不全是 scope。
 */
export class MemoryView {
  botId: string = '';
  roomId: string = '';
  entries: MemoryEntryView[] = [];
  /** host 给 `null` = 没有摘要（不显示摘要块）。 */
  summary?: MemorySummaryView;
  sizes: Map<string, number> = new Map<string, number>();
  limits: Map<string, number> = new Map<string, number>();
  keys: Map<string, string> = new Map<string, string>();
  places: MemoryPlaceView[] = [];
  /** `false` = 摘要与当前记忆不一致（可以重新生成）。 */
  fresh: boolean = false;
  summarizing: boolean = false;
  /** 摘要生成失败的说明（host 给 `null` 表示没有错）。 */
  error: string = '';
  /** 原始回包兜底，未知字段（`tidy` 等）不丢。 */
  raw: Record<string, Object> = {};
}

/** `memory-ask` 回包（`memory.js:3191-3200`）：回答 + 改动列表 + 最新一份 view。 */
export class MemoryAskView {
  reply: string = '';
  view?: MemoryView;
}

// ---------------------------------------------------------------- 模型供应商（`providers`）

/** `providers` 里某个供应商可选的一个模型（元素可能是 `'provider/model'` 字符串或 `{id,name}`）。 */
export class ProviderModelView {
  id: string = '';
  name: string = '';
}

/**
 * `providers` 里的一行（`settings-pages.tsx:89-274` 用的字段）。
 * `key` 是嵌套对象 `{ configured, writable }`（缺失 = 该供应商没有 key 概念，`hasKey = false`）。
 */
export class ProviderItemView {
  id: string = '';
  name: string = '';
  hasKey: boolean = false;
  keyConfigured: boolean = false;
  keyWritable: boolean = false;
  removable: boolean = false;
  error: string = '';
  models: ProviderModelView[] = [];
}

/** 可新增的供应商条目（`addable`）。 */
export class ProviderOptionView {
  id: string = '';
  name: string = '';
}

/** `providers` 回包：`{ available, protocols[], providers[], addable[] }`。 */
export class ProvidersView {
  available: boolean = true;
  protocols: string[] = [];
  providers: ProviderItemView[] = [];
  addable: ProviderOptionView[] = [];
}

// ---------------------------------------------------------------- 计划任务（`schedules`）

/**
 * 一条计划任务（`ds-bot/src/host/schedules.js:426-436`）：
 * host 是 `{ ...entry, sessionId, ...owner, state }`，`entry` 来自 DSH 的 `service.catalog()`。
 * `kind`：`at` / `after` / `every` / `daily` / `weekly` / `cron` / `rrule`；
 * `status`：`active` / `paused` / `finished` / `ended`；
 * `state`（host 派生）：`scheduled` / `overdue` / `paused` / `finished`。
 * `time` / `everySeconds` / `weekdays` / `expression` / `timeZone` 只有对应 kind 才有。
 */
export class ScheduleTaskView {
  id: string = '';
  sessionId: string = '';
  botId: string = '';
  roomId: string = '';
  title: string = '';
  prompt: string = '';
  kind: string = '';
  status: string = '';
  state: string = '';
  scheduledAt: number = 0;
  time: string = '';
  timeZone: string = '';
  everySeconds: number = 0;
  weekdays: number[] = [];
  expression: string = '';
}

/**
 * `schedules` 回包（`schedules.js:380-443` 的 `schedulesView`）。
 * `available: false` 时还可能有 `canEnable` / `reason` / `error` / `pending` / `restartRequired`
 * （`schedules.js:415-423`），这里一并收着，页面按需展示。
 */
export class SchedulesView {
  available: boolean = false;
  /** 只有 host-wide 的 DSH 才支持暂停（`schedules.js:443`）。 */
  canPause: boolean = false;
  tasks: ScheduleTaskView[] = [];
  canEnable: boolean = false;
  /** `'disabled'` / `'error'` 之类的原因码。 */
  reason: string = '';
  error: string = '';
  pending: boolean = false;
  restartRequired: boolean = false;
}

/** `folders` / `folder-list`（`manage.tsx:1015,1039`）。 */
export class FolderEntry {
  path: string = '';
  title: string = '';
}

export class FoldersInfo {
  picker: string = '';
  folders: FolderEntry[] = [];
  team: string = '';
}

export class FolderCrumb {
  path: string = '';
}

export class FolderListEntry {
  name: string = '';
  path: string = '';
}

export class FolderList {
  path: string = '';
  crumbs: FolderCrumb[] = [];
  entries: FolderListEntry[] = [];
  truncated: boolean = false;
}

/** `diagnostics`（`settings-pages.tsx:694-695`）。 */
export class DiagEntry {
  time: string = '';
  level: string = '';
  source: string = '';
  text: string = '';
}

export class DiagnosticsView {
  total: number = 0;
  entries: DiagEntry[] = [];
}

/**
 * `update-check` / `update-install` / `dsh-update-install` 的单条更新态。
 *
 * 形状来源：DS Bot 侧 `ds-bot/src/host/update.js:364-370` 的 `view()`；
 * DSH 侧 `ds-bot/src/host/dsh-update.js:37-43` 的 `view()`（多 `verified` / `blockedBy` / `kind`）。
 * RN 的 `settings-pages.tsx:692-693` 把两边都收进同一种结构 → 这里合成一个宽类型。
 * `version` / `notes` / `url` 是旧实现（`parseUpdateInfo`）的字段，保留以兼容老 host。
 */
export class UpdateInfo {
  available: boolean = false;
  // ---- DS Bot：update.js `status`
  name: string = '';
  current: string = '';
  latest: string = '';
  source: string = '';
  notesUrl: string = '';
  repoUrl: string = '';
  enabled: boolean = true;
  checkedAt: number = 0;
  phase: string = '';
  installed: string = '';
  error: string = '';
  // ---- DSH：dsh-update.js `status`
  verified: string = '';
  blockedBy: string = '';
  kind: string = '';
  // ---- 兼容旧解析结果（host 有时只摊平给 `{version,notes,url}`）
  version: string = '';
  notes: string = '';
  url: string = '';
  /** 原始回包兜底：解析时未知字段不丢（`Record<string, Object>` 只在解析边界出现）。 */
  raw: Record<string, Object> = {};
}

export class UpdateCheck {
  update: UpdateInfo | undefined = undefined;
  dsh: UpdateInfo | undefined = undefined;
}

// ---------------------------------------------------------------- 聊天

/**
 * 消息里的一个文件引用（RN `mobile/src/screens/chat/items.tsx:99-140` 的 chip）。
 * 下载时把它整份塞进 `FileDownloadParams.file`，或按 `attachmentId` / `seq` 定位。
 */
export class ChatFileRef {
  attachmentId?: string;
  /** 只有老 host 用 `seq` 定位附件（`seq` 是单个 Session 内的序号）。 */
  seq?: number;
  index?: number;
  name: string = '';
  bytes?: number;
  mime?: string;
  description?: string;
  /** 附件所属 Session；缺省时用 `ChatItem.sessionId`。 */
  sessionId?: string;
}

/** 消息里的图片引用（RN 同处的图片网格，`{attachmentId, mime, name}`）。 */
export class ChatImageRef {
  attachmentId: string = '';
  mime?: string;
  name?: string;
  /**
   * 本机已有的缩略图（`data:image/jpeg;base64,…`）。
   * 只用于**乐观行**：刚发出的图还没有真正的 `attachmentId`，`image` 端点读不到，
   * 直接在本地显示（RN `items.tsx:50` 的 `localImages` 同理）。
   */
  local?: string;
}

export class ChatItem {
  id?: string;
  kind: string = '';
  text?: string;
  time?: number;
  seq?: number;
  role?: string;
  event?: string;
  local?: boolean;
  failed?: boolean;
  /**
   * 本机发送行的幂等 id（RN `Chat.tsx:693` 的 `localId = Date.now()-random`）：
   * 行键（`local-<localId>`）、重试定位、`send` 的 `requestId` 都用它。
   */
  localId?: string;
  /** 私聊里 IM 中转的标记（`rows.ts:41`）：带 `via` 的 user 行不参与 outbox 对账。 */
  via?: string;
  /** `view` 行的呼叫 id（`inline-views.ts:11`）：行键 `view-<id ?? callId>` 的回退。 */
  callId?: string;
  /**
   * `view` 行的工具调用是否还在等电脑端结果（T023，RN `inline-views.ts:12`）：
   * pending 的行配 team 状态里的视图卡内联渲染；没配上卡时不渲染
   * （RN `items.tsx:179`）。
   */
  pending?: boolean;
  /**
   * `answer` 行携带的已答复视图回执（T023，RN `inline-views.ts:91-92` 的
   * `item.views: {id}[]`）：只取 id —— 供视图的重叠检查（suppressed）比对。
   */
  views?: string[];
  /** `steps` 行的回合号（行键 `steps-t<turn>` 的回退，`rows.ts:15`）。 */
  turn?: number;
  /** 这条消息所属 Session：`image` / `file-download` 都靠它定位（缺了电脑端回 `bot/not-found`）。 */
  sessionId?: string;
  /** 附件文件（Bot 产出的文档、用户上传的文件）。 */
  files?: ChatFileRef[];
  /** 图片附件（用户发图 / Bot 回图）。 */
  photos?: ChatImageRef[];
  /** 长文被截断时，正文对应的整份文件。 */
  file?: ChatFileRef;
  /** 长文「读取全文」用：**取自 `whole.file`**（`whole` 是嵌套结构，不是文件本身）。 */
  wholeFile?: ChatFileRef;
}


export class ChatItemDataSource implements IDataSource {
  private items: ChatItem[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): ChatItem {
    return this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const pos = this.listeners.indexOf(listener);
    if (pos >= 0) {
      this.listeners.splice(pos, 1);
    }
  }

  setItems(items: ChatItem[]): void {
    this.items = items;
    for (let i = 0; i < this.listeners.length; i += 1) {
      this.listeners[i].onDataReloaded();
    }
  }

  notifyDataChange(index: number): void {
    for (let i = 0; i < this.listeners.length; i += 1) {
      this.listeners[i].onDataChange(index);
    }
  }
}

export class ChatPage {
  sessionId?: string;
  items: ChatItem[] = [];
  /**
   * 历史游标，**原样保留** host 的值（RN `ChatPage.cursor: unknown`）：Bot/Agent
   * 是字符串，群是 `{ part, beforeSeq? }` 对象。分页时原样回传；`roomHeadPart`
   * 与 `outboxWindow` 从这里读 part。**null 被折叠成 undefined**（ArkTS 的
   * `Object` 不收 null；RN 里 `cursor: null` → part 0 的场景见 04 台账）。
   */
  cursor?: Object;
  /** 读戳（RN `Chat.tsx:101-107`）：每次读自增，对账时防止晚到的旧页退休一条已确认的发送。 */
  read: number = 0;
}

export class ChatRouteParam {
  kind: string = 'bot';
  id: string = '';
  name: string = '';
}

// ---------------------------------------------------------------- 团队全量状态

/**
 * 权限档位的一项。来源：`channel.js:480` 的 `permissions: rt.permissionCatalog() ?? null`，
 * 目录元素形如 `{ value, name, description? }`（`permissions.js:19`）—— 与 RN
 * `manage.tsx:233` 用的 `{ value, name }` 一致，`description` 未强类型化。
 */
export class PermissionOption {
  value: string = '';
  name: string = '';
  /** host 目录可带说明（`permissions.js:19` 的 `description?`）。 */
  description: string = '';
  /**
   * 只读态下该档位不可选。v0.4.14 的只读保护在 UI 层统一置灰，
   * 目录若显式标记 `readOnly` / `disabled` 则透传到这里。
   */
  readOnly: boolean = false;
}

/** 权限三档目录：`options` 是可选档位（如 `read-only` / `workspace-write` / `review`），`defaultPreset` 是默认档。 */
export class PermissionPreset {
  options: PermissionOption[] = [];
  defaultPreset: string = '';
}

/**
 * 电脑端的附件大小上限（RN `connection.ts:214-221` 的 `team.imageLimits`，v0.4.10）。
 * 全部可选：host 没给就回退 Composer 的默认（16 MB 图 / 64 MB 文件）。
 */
export class ImageLimits {
  maxImageBytes?: number;
  maxFileBytes?: number;
  maxBatchBytes?: number;
  maxImagesPerMessage?: number;
  maxMessageImageBytes?: number;
  mediaTypes?: string[];
}

/**
 * `state` 的 32 块。所有“块级”字段都是 `| undefined`：
 * `undefined` = 本次没带（增量轮询 / unchanged），`{}`（→ 空 Map）= 已清空。
 * 这个区分是 Batch 0 的核心约定，见 Parse.ets / Merge.ets。
 */
export class TeamState {
  revision: number = 0;
  unchanged?: boolean;
  liveKey?: string;
  bots: Bot[] = [];
  /**
   * 解析层标记：本次回包是否真的带了 `bots` 块。
   * `unchanged` 增量轮询常常只带 `revision/unchanged/liveKey` + live 值，此时
   * `bots` 必须回退到上一份快照（Merge.ets 用它判断，而不是用“空数组”猜）。
   */
  botsCarried: boolean = true;
  rooms?: Room[];
  agents?: Agent[];
  /** 侧栏分区（US6）：`undefined` = 本次没带（merge 保留上一份），`[]` = 已清空。 */
  sections?: Section[];
  mainBotId?: string | null;
  mainBotIds?: string[];
  models?: ModelRef[];
  defaultModel?: string;
  memory?: boolean;
  questions?: Map<string, Question>;
  views?: Map<string, ShownView>;
  secretRequests?: Map<string, SecretRequest[]>;
  connectorRequests?: Map<string, ConnectorRequest[]>;
  /** 管理页「密钥」列表（`state.secrets`，RN `manage.tsx:1196`）。 */
  secrets?: SecretView[];
  mailRequests?: Map<string, MailRequest[]>;
  learning?: Map<string, LearningProposal[]>;
  connectors?: ConnectorsView;
  capabilities?: CapabilityItem[];
  browserHolds?: Map<string, BrowserHold>;
  computerLive?: ComputerLive;
  inbox?: Inbox;
  btwCards?: Map<string, BtwCard[]>;
  sideChats?: Map<string, SideChat[]>;
  /**
   * `capabilityStatuses` 的两种形状拆成两张表（RN 是 `Record<string, Record<string, X> | X>`）：
   * 扁平 `statuses[name]` → `capabilityStatusesByName`；
   * 按 Bot 分组 `statuses[botId][name]` → `capabilityStatusesByBot`。
   */
  capabilityStatusesByName?: Map<string, CapabilityStatus>;
  capabilityStatusesByBot?: Map<string, Map<string, CapabilityStatus>>;
  workspace?: string;
  dataPath?: string;
  version?: string;
  work?: WorkState;
  activity?: Map<string, string>;
  botTails?: Map<string, BotTail>;
  exchangeTurns?: Map<string, number[]>;
  prefs?: TeamPrefs;
  /**
   * 权限三档目录（RN `manage.tsx:233` `team.permissions`）。`undefined` = 本次没带
   * （merge 保留上一份）；电脑端给 `null` 时也不写，页面回退到固定预设。
   */
  permissions?: PermissionPreset;
  /**
   * v0.4.15（RN `connection.ts:184` `team.readOnly`）：主机只读的**原因串**；
   * `undefined` = 本次没带（merge 保留），null 折成不写（RN 的 null 同样 falsy）。
   * 与 `hello.readOnly`（布尔）并存：前者带原因、随 state 走，后者是握手期的布尔。
   */
  readOnly?: string;
  /** 附件大小上限（RN `connection.ts:214` `team.imageLimits`）；`undefined` = 没带，merge 保留。 */
  imageLimits?: ImageLimits;
}

// ---------------------------------------------------------------- 通用信封

export class SendResult {
  ok: boolean = false;
  error: string = '';
}

// ---------------------------------------------------------------- 本地偏好

/**
 * 手机端「回车键」偏好三态（`mobile/src/screens/chat/enter-key.ts:6`）。
 * `follow` 读电脑端的 `TeamPrefs.enterToSend`（布尔），`send`/`newline` 忽略电脑端。
 * 移动端默认 `newline`（回车换行），见 `enter-key.ts:11`。
 */
export const ENTER_FOLLOW: string = 'follow';
export const ENTER_SEND: string = 'send';
export const ENTER_NEWLINE: string = 'newline';

export class Prefs {
  theme: string = 'system';
  lang: string = 'zh';
  /** 三态字符串（`ENTER_FOLLOW` / `ENTER_SEND` / `ENTER_NEWLINE`），默认换行。 */
  enterToSend: string = ENTER_NEWLINE;
  /**
   * 调试模式（原 `teleShow`，键名一并改掉）：缺省**关闭**。
   * 换键名是为了让升级上来的存档不再带着旧的 `teleShow: true` 把诊断信息打回屏幕。
   */
  debugMode: boolean = false;
  animationEnabled: boolean = true;
  useColorNames: boolean = true;
  /**
   * 应用内横幅。RN 存的是 `'on' | 'off'` 字符串，判定式为
   * `banners: prefs.banners !== 'off'`（`mobile/src/team/notifications.ts:93`），
   * 即**缺省为开**；这里用布尔表达同一语义，落盘键名不变。
   */
  banners: boolean = true;

  // ------------------------------------------------ 应用更新（T050，RN prefs 同名键）
  //
  // RN `team/app-update-store.ts` 通过 `readPrefs/writePrefs` 读写这六个键；
  // 鸿蒙侧键名一致，缺省值与 RN 的「未设置」等价（'' 空串哨兵）。

  /** 下载镜像基址（`updateMirror`）；`''` = 默认 GitHub。 */
  updateMirror: string = '';
  /** `'stable' | 'alpha'`（`updateChannel`）；`''` = 按当前版本推断。 */
  updateChannel: string = '';
  /** `'on' | 'off'`（`autoUpdate`）；`''` = 缺省开（RN `autoUpdate !== 'off'`）。 */
  autoUpdate: string = '';
  /** 上次检查时的已安装版本（`updateCacheVersion`）：升版后清缓存用。 */
  updateCacheVersion: string = '';
  /** 上次检查时间（RN 存字符串化的毫秒数 `updateCheckAt`）。 */
  updateCheckAt: string = '';
  /** 上次检查结果快照 JSON（`updateSnapshot`）：冷启直接水合、免网络。 */
  updateSnapshot: string = '';
  /**
   * 已提示过的可用版本（鸿蒙侧 D-073 落盘位）。
   * RN 没有这个键：RN 的提示就是页面上的状态，离开即无痕。鸿蒙按任务要求
   * 「已提示版本不再弹」，用这个键记录用户 dismiss 过的版本号。
   */
  updatePromptedVersion: string = '';
}

// 枚举型字符串常量（不用 enum，JSON 互转与跨文件复用更直接）。
export const THEME_LIGHT: string = 'light';
export const THEME_DARK: string = 'dark';
export const THEME_SYSTEM: string = 'system';
export const LANG_ZH: string = 'zh';
export const LANG_EN: string = 'en';

/** `SecretView.scope` 的「全部 Bot」哨兵值（RN `manage.tsx:1211` 的 `scope === 'all'`）。 */
export const SECRET_SCOPE_ALL: string = 'all';

/** inbox 分组（`nav/pending.ts:5`）。 */
export const GROUP_DECIDE: string = 'decide';
export const GROUP_FIX: string = 'fix';
export const GROUP_SUGGEST: string = 'suggest';
