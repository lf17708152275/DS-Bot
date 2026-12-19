# Implementation Plan: 鸿蒙端对齐安卓 v0.4.14

**Feature**: `dsbot-sync-0.4.14`
**Spec**: `E:/ai/DS_Bot/spec/dsbot-sync-0.4.14/spec.md`
**基线**: `E:/ai/ds-bot/DS-Bot` @ `v0.4.14` / `473d9381a`（只读）

## Summary

在既有鸿蒙工程（ArkTS strict / SDK 26 / V2 状态管理 / 六层架构）上，把手机端能力从 v0.4.12 快照对齐到 v0.4.14：
锁屏实况（LiveViewKit）、@ 提及与 / 指令选择、模型选择菜单、群权限只读保护、状态同步可靠性改造、
失败文案与损坏会话恢复、侧边发送与草稿隔离、后台实况驱动、版本号 0.4.14 / 401499。
**不引入 MVVM、不重构分层**，沿用 `link/ data/ common/ services/ view/ pages/` 现有边界。

## Technical Context

| 项 | 值 |
|---|---|
| 语言/框架 | ArkTS（strict mode）、ArkUI 声明式、SDK 26（API 26） |
| 状态管理 | V2（`@ObservedV2/@Trace/@Local/@Param/@Monitor/@Computed`），延续现状，不迁移 |
| 架构 | 既有六层：`link`（传输/协议）、`data`（模型/存储/API）、`common`（工具/主题/i18n）、`services`（后台/通知/更新/图片）、`view`（可复用组件）、`pages`（页面） |
| 实况能力 | `Live View Kit`（`liveViewManager`，`SystemCapability.LiveView.LiveViewService`，API 11+；锁屏沉浸态需 `LiveViewLockScreenExtensionAbility`） |
| 通知 | `NotificationKit`（现有 NoticeCenter 复用） |
| 目标平台 | Phone / Tablet（`deviceTypes` 现状） |
| 语言 | zh / en 两套（沿用现有 i18n 表） |
| 对拍机制 | `tools/parity/gen-*.mjs`（Node 24 直跑上游源码生成期望值）+ ohosTest 断言的既有机制（D-017） |
| 版本口径 | `versionName 0.4.14` / `versionCode 401499`（遵循 D-085：看 APK 构建点） |

## Project Structure

### Documentation (this feature)

```
spec/dsbot-sync-0.4.14/
├── spec.md      # 需求（Phase 1）
├── plan.md      # 本文件（Phase 2）
└── tasks.md     # 任务拆解（Phase 3）
```

### Source Code (repository root)

```
entry/src/main/ets/
├── link/                      # 协议层：仅需读 hello 的 boot/seq/revision（无协议变更）
├── data/
│   ├── LiveActivity.ets       # 新增：实况状态归约（tracked/settle/四态/阶段/节流）
│   ├── ComposerPicker.ets     # 新增：@ 提及与 / 指令的纯逻辑（触发/候选/插入/本地指令）
│   ├── ModelPicker.ets        # 新增：模型分组/过滤/本机 agent 合并/思考档位
│   ├── FailureCopy.ets        # 新增：失败文案与动作判定
│   ├── SideSend.ets           # 新增：侧边发送计划与草稿版本/提交锁（或并入 DraftState）
│   ├── TeamStore.ets          # 改：同步代际（revision/forceFull/boot 重建/写队列）
│   ├── Connection.ets         # 改：写队列串行化接缝
│   ├── DraftState.ets         # 改：草稿版本号与提交锁
│   ├── Models.ets / Parse.ets # 改：local-agents、permissions、efforts 回包类型
│   └── api/
│       ├── TeamApi.ets        # 改：新增 local-agents / local-agent-models / local-agent-refresh
│       └── MgmtApi.ets        # 改：权限目录与只读态透传
├── common/
│   ├── I18n（现有词表）        # 改：新增文案（zh 逐字对齐上游）
│   └── Permissions.ets        # 新增：canCallEndpoint 能力门（local-agents 需能力位）
├── services/
│   ├── LiveView.ets           # 新增：LiveViewKit 封装（不支持时静默降级）
│   ├── BackgroundPolicy.ets   # 改：后台状态变化驱动实况（800ms 节流）
│   └── NoticeCenter.ets       # 改：与实况共用状态归约，避免双源
├── view/
│   ├── Composer.ets           # 改：@ / 触发 UI 与候选面板
│   ├── ModelMenu.ets          # 新增：分组/搜索/本机 agent/只读置灰
│   ├── MgmtUI.ets             # 改：disabled 统一支持（行/开关/分段/危险行）
│   └── ChatItems.ets          # 改：失败卡片（换模型/继续/恢复入口）
└── pages/
    ├── ChatPage.ets           # 改：实况上报、草稿版本、侧边发送、失败卡片接线
    ├── mgmt/GroupSettingsPage.ets  # 改：权限只读禁用 + 危险确认失效
    ├── mgmt/ManagePage 系列        # 改：只读态透传
    ├── settings/NoticeSettingsPage.ets  # 改：设置项文案/开关对齐
    └── settings/AccountPage 等      # 无改动
entry/src/ohosTest/ets/test/       # 新增对拍：LiveActivity / ComposerPicker / ModelPicker / FailureCopy / SideSend
tools/parity/gen-*.mjs             # 新增期望值生成器
AppScope/app.json5                 # 改：0.4.14 / 401499
```

**Structure Decision**：沿用既有架构（不引入 MVVM、不新增分层）。新增的能力以「纯逻辑模块 + 视图组件」成对落地：
纯逻辑进 `data/`（可被对拍覆盖），平台能力进 `services/`，UI 进 `view/`，页面只做接线。
文件数量控制在每个能力 1~2 个新文件，避免碎片化。

## Complexity Tracking

| 复杂点 | 说明 | 缓解 |
|---|---|---|
| 实况（Live Activity）语义移植 | 上游 model 字段多（steps、waitGroups、lead、badge…），鸿蒙呈现能力有限 | 只映射「四态 + 标题/正文/阶段步 + 角标 + 深链 + 头像色」；其余字段保留在模型里不呈现 |
| 同步代际改造 | 触及所有读写路径，回归面大 | 先加对拍（代际/丢包/重启场景的纯函数化）+ 逐场景真机验证（切聊/断线/重启/并发） |
| 模型菜单 | 上游 807 行 UI + 393 行逻辑 | 逻辑先纯函数化（分组/过滤/合并），UI 复用现有 `MgmtUI` 行/分段 |
| 只读保护 | 跨多个管理页 | 在 `MgmtUI` 统一加 `disabled`，页面只传 `readOnly` |
| 语言仅 zh/en | 上游新增多语言包 | 只取 zh 文案；缺词按上游 zh 值补齐 |

## Research & Decisions

### D1 · 实况用什么能力承载

- **Decision**: 用 **Live View Kit 的本地实况窗**（`liveViewManager`）承载，形态取「胶囊态 + 通知中心卡片态」；
  **不做**锁屏沉浸态 ExtensionAbility（那是另一种更重的扩展形态，本轮不引入）。
  能力不可用（`SystemCapability.LiveView.LiveViewService` 缺失或用户关闭）时**静默降级**——不出实况，主流程不受影响。
- **Rationale**: 与上游「灵动岛 / Live Activity」的定位一致（锁屏/通知中心的实时活动），且是系统级能力，
  不需要自建常驻通知。锁屏沉浸态需要额外 ExtensionAbility 与资源，收益边际，先不做。
- **Alternatives considered**: 常驻通知 + 进度条（自绘、无系统动效，体验差）；通知横幅逐条刷（噪声大、无「一条实况」语义）；不实现（用户可感知能力缺失）。

### D2 · 实况状态从哪来

- **Decision**: 新增 `data/LiveActivity.ets`，把上游 `live-activity.ts` 的归约语义（tracked 目标、settle 停留 15s、
  四态判定、阶段 steps、等待分组）移植成纯函数；`services/LiveView.ets` 只负责把归约结果推给系统；
  `services/BackgroundPolicy.ets` 在「前后台切换 + 状态变化」时以 **800ms 去抖** 调用归约。
- **Rationale**: 归约是纯逻辑 → 可对拍、可单测；平台调用隔离在 service，方便降级与替换。
- **Alternatives considered**: 在 ChatPage 里直接算（分散、无法覆盖后台场景）；复用 NoticeCenter 的通知条目（语义不匹配：通知是「事件」，实况是「持续状态」）。

### D3 · 同步可靠性怎么改

- **Decision**: 在 `data/TeamStore.ets` 引入上游的代际模型：
  1) **读请求携带代际**（`asked.gen`），旧代际的应答直接丢弃并触发重读；
  2) **forceFull**：本地可能显示过未被主机接受的猜测（写被拒 / 写还在路上断链）时，后续读一律请求全量，
     直到「该时间点之后发出的读」拿到全量应答才清除；每次进入 forceFull 递增代际；
  3) **boot 感知**：记录握手电脑的 boot 标识；boot 变化或「断链时尚未得知 boot」→ 重建而不是局部合并；
  4) **写队列**：按端点串行化写请求，保证顺序、避免互相覆盖。
- **Rationale**: 这正是上游修复「切聊丢消息 / 长会话漏回复 / 状态卡住」的根因改造（`team/link.ts` +194/−26）。
- **Alternatives considered**: 调大轮询频率（治标、耗电）；只做「revision 单调」校验（我们现状，正是丢消息的来源）。

### D4 · @ 提及与 / 指令

- **Decision**: 新增 `data/ComposerPicker.ets` 纯逻辑（触发检测、候选构造、文本插入与光标估算、
  `/` 本地指令判定：侧栏 / 日程 / 详情 / 记忆；提交后草稿清理；提交后是否需要打开侧栏）；
  `view/Composer.ets` 只做面板渲染与键盘/焦点交互。
- **Rationale**: 上游 625 行里绝大部分是纯逻辑（含测试 855 行），移植为纯函数可控且可对拍。
- **Alternatives considered**: 直接写在 Composer 里（不可测、易回归）。

### D5 · 模型选择

- **Decision**: 新增 `data/ModelPicker.ets`（分组/过滤/当前组展开/本机 agent 合并/思考档位排序与档位停点）
  与 `view/ModelMenu.ets`；数据来自现有 `providers`/`efforts` 与新增 `local-agents`、`local-agent-models`、`local-agent-refresh`。
- **Rationale**: 上游把「模型菜单」抽成独立模块，逻辑与 UI 分离；我们照此结构移植。
- **Alternatives considered**: 复用现有 BotDetailsPage 的下拉（无法分组/搜索，体验差距大）。

### D6 · 只读保护

- **Decision**: `view/MgmtUI.ets` 的行/开关/分段/危险行统一支持 `disabled`（透明度 0.45 + 点击无效）；
  群设置等管理页从 `TeamState.readOnly` 透传；危险确认的回调在执行时会重新读取当前只读态，
  只读则**让确认失效**（弹窗保留但点击无效，与上游一致，不自动关闭）。
- **Rationale**: 一处实现、全页生效，避免每页各写一套。
- **Alternatives considered**: 每页单独判断（易漏、行为不一致）。

### D7 · 失败文案与恢复

- **Decision**: 新增 `data/FailureCopy.ets`：`failureText(code, name, provider, status, {canContinue})`、
  `blockedActions`、`offersModelFix`、`failureCardActions`、损坏会话的恢复提示与动作；
  `view/ChatItems.ets` 渲染失败卡片并回调 ChatPage 执行动作。
- **Rationale**: 上游同样是纯函数 + 卡片组件，文案可对拍。
- **Alternatives considered**: 在 ChatPage 内联拼字符串（无法覆盖全部错误码）。

### D8 · 侧边发送与草稿

- **Decision**: `data/DraftState.ets` 扩展「草稿版本号 + 提交锁 + 订阅」；新增 `data/SideSend.ets`
  （侧边发送计划、会话消失判定）。草稿按会话键隔离，主会话与侧栏互不影响；同一会话只允许一个在途提交。
- **Rationale**: 上游 `draft-text.ts` / `side-send.ts` 就是这两个职责的纯函数集合。
- **Alternatives considered**: 复用 ChatPage 单一草稿字段（当前实现，正是「串台 / 重复发送」的来源）。

### D9 · 语言与文案

- **Decision**: 仅保留 zh / en；新增文案以**直接运行上游 `i18n.ts`（zh/en）得到的实际渲染值**为准写入词表。
- **Rationale**: 与既有做法一致（D-076），避免手译偏差。
- **Alternatives considered**: 引入上游多语言包（超出本轮范围）。

### D10 · 对拍与验收

- **Decision**: 每个纯逻辑模块配一个 Node 生成器 + ohosTest 套件：
  `LiveActivityParity`（四态/停留/节流/单实况）、`ComposerPickerParity`（触发/过滤/插入/本地指令）、
  `ModelPickerParity`（分组/过滤/合并/档位）、`FailureCopyParity`（错误码 → 文案/动作）、
  `DraftSideSendParity`（版本/锁/隔离）。同步代际用「纯函数化的代际判定 + 场景脚本」覆盖。
- **Rationale**: 沿用 D-017 机制，保证 1:1 且回归可查。
- **Alternatives considered**: 只靠真机点（不可回归）。

## Data Model

**LiveActivity（实况）**

| 字段 | 类型 | 说明 |
|---|---|---|
| `kind` | `running / waiting / done / failed` | 四态 |
| `stage` | 阶段枚举 + `stageLabel` | 当前动作（如「搜索 / 写入 / 思考」） |
| `steps` | 阶段数组（最多 4） | 本回合最近动作，用于步进条 |
| `targetKind` / `targetId` / `name` / `character` | string | 目标（bot / room / agent）与展示名、角色 |
| `sinceMs` / `roundSinceMs` | number | 本轮开始时间（切发言人不清零） |
| `badgeCount` | number | 等待数量角标 |
| `waitGroups` | `{kind,count,label}[]` | 等待分组摘要 |
| `title` / `text` / `publicText` | string | 实况主/副标题（publicText 用于锁屏隐私态） |
| `avatarColor` | string | 角色墨色 |
| `deepLink` | string | 点击实况的落地链接（`dsbot://open?...`） |
| `untilMs` | number | settle 结束时刻（完成/失败停留 15s） |

**ComposerTrigger / PickerItem**

| 字段 | 类型 | 说明 |
|---|---|---|
| `kind` | `mention / slash` | 触发类型 |
| `query` | string | 当前词（用于过滤） |
| `start` / `end` | number | 触发符到光标的区间 |
| `items` | 候选数组 | 提及：`id/name/character/all?`；指令：`id/label/local?` |
| `localAction` | `side / schedules / details / memory / error` | 本地指令动作 |

**ModelItem / LocalAgent**

| 字段 | 类型 | 说明 |
|---|---|---|
| `provider` / `id` / `name` | string | 供应商分组与展示名 |
| `local` | boolean | 是否本机 CLI agent 模型 |
| `efforts` | `{id,name}[]` + `defaultEffort` | 思考档位 |
| `readOnly` | boolean | 只读时置灰 |

**FailureEntry**

| 字段 | 类型 | 说明 |
|---|---|---|
| `code` / `provider` / `model` / `status` | string / number | 错误定位 |
| `text` | string | 用户可读文案（含下一步） |
| `actions` | `modelFix / resume / topUp / key / recover` | 可执行动作集合 |

**DraftSnapshot / SideSendPlan**

| 字段 | 类型 | 说明 |
|---|---|---|
| `chatKey` / `text` / `version` | string / string / number | 草稿键、文本、版本号 |
| `inFlight` | boolean | 是否有在途提交（锁） |
| `plan` | `send / open-side / cancel` | 侧边发送计划 |

## Contracts & Interfaces

**新增 RPC（client → host）**

| 端点 | 入参 | 出参（关键字段） | 备注 |
|---|---|---|---|
| `local-agents` | `{}` | `agents[]: {route, name, …}` | 需要能力位，缺失时报「不支持」而非报错 |
| `local-agent-models` | `{route}` | `models[]` | 本机 agent 可用模型 |
| `local-agent-refresh` | `{route}` | `ok` | 刷新本机 agent 清单 |
| `state`（既有，语义变化） | `{since, liveKey}` | `{revision, unchanged?, …}` | 新增「代际」语义：旧代际应答作废 |
| `hello`（既有，字段变化） | — | `{boot, seq, revision}` | 手机侧记录 boot 与最新 revision，用于重建判定 |

**既有端点复用（注意只读）**

- `efforts`、`permissions`（权限目录）、`patch`（写）——只读态下写请求必须被 UI 拦截，不依赖服务端报错。

**平台能力契约**

- Live View Kit：`liveViewManager` 创建/更新/结束实况；能力缺失或关闭 → 调用前判定并静默跳过。
- NotificationKit：沿用 `NoticeCenter` 的通知权限判定（`granted/denied/unknown`）。

**UI 契约**

- `MgmtRow / MgmtSwitchRow / MgmtSegmented / MgmtDangerRow` 统一支持 `disabled`；
  只读态下所有可写控件置灰且点击无效。
- 失败卡片：`{text, actions[]}`；动作回调由 ChatPage 实现（换模型 / 继续 / 充值 / 换 key / 恢复会话）。
