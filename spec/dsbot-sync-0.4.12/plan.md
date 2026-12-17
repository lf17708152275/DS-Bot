# Implementation Plan: DS-Bot 鸿蒙端同步 v0.4.12

**Input**: Feature specification from `spec/dsbot-sync-0.4.12/spec.md`

## Summary

把鸿蒙端（`E:/ai/DS_Bot`）从安卓基线 `v0.4.7`（`75ad7f7bd`）一次对齐到 `v0.4.12`
（`f45bf59c9`，106 提交 / mobile +14384 行 delta），行为契约以 RN `v0.4.12` 源码为权威。
技术路径：在既有工程架构上做**增量对齐**——link 协议层逐文件对齐（含新增 direct-host /
upgrade-reject / socket-close / Relay JWT），聊天层按 RN 新结构重构（outbox 队列、
pending-cards、streaming-store、tail-model、草稿、ActionRow），新增附件分块上传管线与
图片保存相册、Cloud 账号登录子系统（Account 页 + 浏览器授权回调 + JWT）、侧栏拖拽排序、
Deep View 0.4.0、多主题、更新通道状态机，顺带补 ScanKit 扫码配对；版本号同步
`0.4.12 / 401299`；迁移台账四文档 + sync-baseline 按 `05-feature-parity.md` §6 流程收口。

## Technical Context

**Language/Version**: ArkTS（HarmonyOS SDK 26，`build-profile.json5` `targetSdkVersion 26.0.1`），ArkTS strict mode
**Primary Dependencies**: cryptoFramework（X25519/ChaChaPoly/SHA-256）、ScanKit（扫码）、photoAccessHelper（相册保存）、@kit.CoreFileKit（文件选择/分块读）、zlib、WebSocket（既有实现）
**State Management**: 既有项目——保留现状（V2 `@ObservedV2/@Trace/@Local/@Param` 为主，V1 存量不动，不迁移）
**Storage**: 既有——SecureStore（密钥/配对/游标）、Preferences 类（Prefs）、应用沙箱文件（图片缓存）；新增项沿用同一套
**Testing**: `ohosTest` 对拍单测（期望值由 Node 直接跑 RN 源码生成，D-017 机制延续）+ `aa test`；`arkts_check` + `devecocli build`；装机（模拟器/真机）人工对图
**Target Platform**: HarmonyOS NEXT 手机/平板（`deviceTypes: ["phone","tablet"]`）
**Project Type**: 既有 HarmonyOS 应用增量迭代（原 RN mobile 客户端的 1:1 复刻仓）
**Performance Goals**: 与 0.4.7 基线持平——数百条消息流畅滚动；分块上传不阻塞 UI；图片缓存命中不重复拉取
**Constraints**: 字节级协议互通（对 real Relay/host v0.4.12）；私有钥不离开安全存储；NFR 沿用 MVP 规格的 NFR-1~NFR-6
**Scale/Scope**: 鸿蒙端 89 个 `.ets` 增量对齐；RN delta 116 文件中需移植约 90 个（web 变体与纯测试文件除外）；预计新增/重写 25~35 个 ArkTS 文件

## Project Structure

### Documentation (this feature)

```text
E:/ai/DS_Bot/spec/dsbot-sync-0.4.12/
├── spec.md               # 已通过的需求规格
├── plan.md               # 本文件
└── tasks.md              # Phase 3 产出

E:/ai/DS_Bot/docs/migration/   # 迁移台账（同步流程的正式产物，本轮按 §6 更新）
├── 00-current-state.md        # 水位收口
├── 03-contract-map.md         # 契约映射（先改 05 后改 03）
├── 04-divergence-log.md       # 差异登记
└── 05-feature-parity.md       # 功能台账（先改）
```

### Source Code (repository root)

遵循既有工程结构（`entry/src/main/ets/` 下 `link/ data/ common/ services/ view/ pages/
entryability/`），**不引入 MVVM 重构、不新增目录层级**。本轮目标文件全景：

```text
entry/src/main/ets/
├── link/                          # 协议层对齐（RN 权威源：link/src/*）
│   ├── Frames.ets                 # ← frames.ts (+146)：帧上限/计数器/JWT 控制帧
│   ├── Noise.ets                  # ← noise.ts (+152)
│   ├── RelayTransport.ets         # ← relay-transport.ts (+191)：JWT、探活
│   ├── RpcClient.ets              # ← rpc-client.ts (+42)
│   ├── SecureTransport.ets        # ← secure-transport.ts (+13)
│   ├── Transport.ets              # ← transport.ts / socket-close.ts (+53 新)
│   ├── UpgradeReject.ets          # 新增 ← upgrade-reject.ts (+109 新)
│   └── DirectHost.ets             # 新增 ← direct-host.ts (1025 新，直连)
├── data/
│   ├── Connection.ets             # ← connection.ts (+143) + host.ts 重连语义
│   ├── Pending.ets                # ← nav/pending.ts (+255)：待发队列/对账
│   ├── Pairing.ets                # ← pairing.ts (±11)
│   ├── TeamStore.ets / Merge.ets  # ← link.ts (+295) 状态合并变更、themes 字段
│   ├── CloudAuth.ets              # 新增 ← team/cloud-auth-core.ts (895) + cloud-auth.ts
│   ├── StreamingStore.ets         # 新增 ← chat/streaming-store.ts (120)
│   ├── TailModel.ets              # 新增 ← chat/tail-model.ts (201)
│   ├── DraftState.ets             # 新增 ← chat/draft-state.ts (43)
│   ├── SensitiveWipe.ets          # 新增 ← chat/sensitive-wipe.ts (47)
│   └── api/
│       ├── ChatApi.ets            # ← chat 端点参数变更（outbox 对账相关）
│       ├── FileApi.ets            # ← upload.ts (238)：stage-upload-start/chunk/
│       │                          #    finish/abort 分块、photo-bytes、冲突重试
│       └── Rpc.ets                # 二进制 RPC 帧支持（分块上传需要）
├── common/
│   ├── Theme.ets                  # ← ui/tokens-core.ts (87 新) + tokens.ts (±95)：
│   │                              #    多主题 palette(dark,{theme,accent,themes})
│   ├── FilePick.ets               # ← attachment-picker.ts (111) + document-staging.ts：
│   │                              #    ≤20 文档、扩展名保留、大小校验
│   ├── DeepLink.ets               # ← dsbot://auth/callback 授权回调（冷/热启动）
│   └── Scanner.ets                # 新增：ScanKit 扫码（A-03）
├── services/
│   ├── ImageCache.ets             # 新增 ← team/image-cache.ts (454)
│   ├── ImageSave.ets              # 新增 ← save-image.ts：photoAccessHelper 存相册
│   ├── UpdateService.ets          # ← app-update-store.ts / app-update.ts：semver
│   │                              #    状态机（H-07）、Stable/Alpha 通道
│   ├── NoticeCenter.ets           # ← notification-bridge.ts (±9)、background-task.ts
│   │                              #    在 D-003 范围内的对齐
│   └── BackgroundPolicy.ets       # ← background-task.ts (±122)（D-003 边界内）
├── view/
│   ├── Dock.ets / DockCards.ets   # 重构：dock.tsx 已删 → PendingCards.ets + Activity
│   ├── PendingCards.ets           # 新增 ← chat/pending-cards.tsx (613)
│   ├── ActionRow.ets              # 新增 ← chat/action-row.tsx (51，空闲卸载)
│   ├── ChatItems.ets              # ← chat/items.tsx (±181) + rows.ts (184) +
│   │                              #    photo-actions.tsx (保存/分享/打开)
│   ├── Composer.ets               # ← chat/composer.tsx (±502)
│   ├── Markdown.ets               # ← markdown.tsx (±187) + inline-views (±127) +
│   │                              #    markdown-image 对拍
│   ├── ShownView.ets              # ← view.tsx (±355) + DeepViewCard.tsx (195)：
│   │                              #    Deep View 0.4.0
│   ├── SidebarList.ets            # ← TeamList 拖拽重排（长按+拖动）
│   └── CloudSignInPending.ets     # 新增 ← screens/CloudSignInPending.tsx (256)
├── pages/
│   ├── ChatPage.ets               # ← Chat.tsx (±841)：outbox/流式恢复/卡片区接线
│   ├── NeedsYouPage.ets           # ← NeedsYou.tsx (±780)：连接器入口/分组色/空态/动画
│   ├── PairPage.ets               # ← Pair.tsx (±200)：终端拒绝收敛 + ScanKit 入口
│   ├── Index.ets                  # ← App.tsx (±51) + ShellB.tsx (±170)：
│   │                              #    授权回调编排、主题 Provider
│   └── settings/
│       └── AccountPage.ets        # 新增 ← screens/Account.tsx (205)
├── entryability/EntryAbility.ets  # 深链 dsbot://auth/callback 冷启动分发
└── AppScope/app.json5             # 版本号 0.4.12 / 401299

entry/src/ohosTest/ets/test/       # 对拍单测新增用例（期望值 Node 跑 RN 生成）
```

**Structure Decision**: 遵循既有项目架构（`link/data/common/services/view/pages` 六层），
不选新 tier、不引入 MVVM 目录、不做状态管理迁移。理由：这是成熟存量工程（89 个 `.ets`、
40 单测）的版本对齐迭代，既有目录与 RN 源文件有稳定的一一对应关系（见 03-contract-map），
保持映射关系才能持续可审计。新增文件均为既有层内的 1:1 落点（如 `CloudAuth.ets` 对
`cloud-auth-core.ts`），预计新增 12~16 个、重写/大改 10~14 个、微调 30+ 个。

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| `DirectHost.ets` 单文件较大（对应 RN 1025 行） | 1:1 对齐 `direct-host.ts`，拆散会破坏「文件 ↔ RN 源」可审计映射 | 按 RN 源分段拆多个文件会丢失映射关系；后续 RN 更新时难以 diff 对齐 |
| 单轮 delta 覆盖 9 个功能域 | 用户已确认「一次对齐 v0.4.12」 | 分批会造成中间状态协议/页面混版，违反 1:1 原则 |

## Research & Decisions

- **Decision**: 遵循既有工程架构与状态管理现状（V2 为主），只做增量对齐。
  **Rationale**: spec-plan 规则要求 existing project 跟随现有架构；1:1 复刻的可审计性依赖
  「鸿蒙文件 ↔ RN 源文件」稳定映射。**Alternatives**: MVVM 重构——被拒，纯重构无需求驱动
  且会破坏 diff 对齐能力。

- **Decision**: link 协议层以 `link/src` v0.4.12 为准逐文件对齐；`direct-host.ts`、
  `upgrade-reject.ts`、`socket-close.ts` 各建一个新 `.ets`；Relay JWT 的发送白名单逻辑
  （`canSendCloudTokenToRelay` / `isOfficialRelayUrl`）随 `RelayTransport.ets` 落地。
  **Rationale**: 协议是地基，必须先行；原仓 `link/test` 的帧序列/升级拒绝向量作为单测
  期望值来源。**Alternatives**: 只移植 mobile 用到的子集——被拒，host.ts 的升级握手
  依赖新帧，半套协议会在真机联调时表现为随机断连。

- **Decision**: dock → pending-cards 重构采用「新建 `PendingCards.ets` + 在
  `ChatItems.ets` 增加活动行/rows」的方式，删除 `Dock.ets`/`DockCards.ets`。
  **Rationale**: RN 侧 dock.tsx 已删除，1:1 跟随；避免旧结构残留造成双实现。
  **Alternatives**: 在旧 Dock 上叠加修改——被拒，结构差异过大（613 行新组件树）。

- **Decision**: 附件上传完整移植 `upload.ts` 的分块管线（`stage-upload-start/chunk/
  finish/abort` 二进制 RPC + `bot/conflict`/`expectedOffset` 冲突重试 + 旧主机回退
  `stage-image`/`stage-file`），不自行简化为整段 base64。
  **Rationale**: 16MB 上限与移动网络下整段传输不可行；RN 已定义冲突续传语义，主机端按
  offset 校验。**Alternatives**: 只做小文件整段上传——被拒，>1MB 附件必失败。

- **Decision**: Cloud 登录完整移植：`cloud-auth-core.ts`（issuer 默认
  `auth.dsbot.app`、`MOBILE_AUTH_REDIRECT_URI = dsbot://auth/callback`、relay
  `/v1/auth-info`、有界超时、JWKS/issuer 校验）→ `data/CloudAuth.ets`；
  `Account.tsx` → `pages/settings/AccountPage.ets`；`CloudSignInPending.tsx` →
  `view/CloudSignInPending.ets`；授权回调深链经 `EntryAbility` → `DeepLink` →
  `Index` 编排（对应 RN `App.tsx` 的 `completeCloudSignIn` 路径）。
  **Rationale**: 用户已确认完整复刻；浏览器拉起用系统浏览器（openLink），
  回调走既有深链通道，与 RN 的 `parseMobileAuthCallbackUrl` 语义一致。
  **Alternatives**: 只做协议层——被用户否决。

- **Decision**: 图片保存到相册用 `photoAccessHelper`（`save-image.ts` 的鸿蒙等价），
  需要 `ohos.permission.WRITE_IMAGEVIDEO` 或用户授权流（以 `saveButton` 安全组件
  优先，避免 perm 提示）。
  **Rationale**: RN 侧 `save-image` 的平台分支即「保存到系统相册」；D-003/D-006 类
  平台差异已由既有决策覆盖，相册保存是本轮新增的平台映射。
  **Alternatives**: 只存到应用沙箱——被拒，用户预期是系统相册可见。

- **Decision**: 多主题：`common/Theme.ets` 扩展 `palette(dark, {theme, accent,
  themes})` 新签名（对应 `tokens-core.ts` + `tokens.ts` 重构），全工程取色点跟随新
  签名；`prefs.themes` 在 `TeamStore/Merge` 解析。
  **Rationale**: token 结构是全部页面的视觉来源；旧签名在 0.4.12 已不存在。
  **Alternatives**: 只支持默认主题——被拒，RN 侧 themes 为正式偏好字段。

- **Decision**: 更新通道：完整移植 `app-update-store.ts` 状态机（semver 比较、
  白名单、节流、Stable/Alpha 通道规则、下载中/可安装状态，关闭旧 P0 H-07）与
  `ReleaseNotesModal`（含赞助块、Alpha 预发布、「不再显示」落盘，关闭 H-09）；
  「安装」动作按 D-001 跳应用市场。
  **Rationale**: 旧 P0 缺口 + 本轮 RN 重写；状态机对拍 `app-update-store.test.ts`。
  **Alternatives**: 沿用鸿蒙侧旧简化实现——被拒，不满足 1:1 且不修 H-07。

- **Decision**: web 变体文件（`attachment-picker.web.ts`、`file-download.web.ts`、
  `save-image.web.ts`、`.web.test`）不移植；纯 RN 测试文件不移植，但其用例语义转为
  鸿蒙对拍单测（`outbox/pending/draft/tokens/upload/cloud-auth/sensitive-wipe/
  tail-model` 等按 D-017 机制用 Node 跑 RN 生成期望值）。
  **Rationale**: 鸿蒙端无 web 构建目标；测试语义不丢即可。
  **Alternatives**: 全部移植——被拒，web 分支在鸿蒙是死代码。

- **Decision**: Android 原生模块平台映射：`DsBotMediaModule.kt`（相册保存）→
  `services/ImageSave.ets`；`DsBotRelaySockets.kt` → 沿用既有 WebSocket 实现
  （不新写原生 socket）；`DsBotSyncJobService.kt` → 维持 D-003（不做后台 Job）。
  **Rationale**: 既有平台决策边界内消化，新差异（若有）登记 04 台账。

- **Decision**: ScanKit 扫码（A-03）：`common/Scanner.ets` 封装 ScanKit 扫码组件，
  `PairPage` 相机权限被拒时回退手输（既有）。
  **Rationale**: P0 缺口，用户确认并入；识别结果复用既有 `Pairing.ets` 解析。

- **Decision**: i18n：本轮 RN 新增字符串按其中文文案内联跟随（既有工程无独立
  I18n 层，H-13 维持 P1 Backlog 不在本轮展开）。
  **Rationale**: 与现状一致；避免本轮夹带无关重构。

## Data Model

（字段级契约以 RN 源为权威，此处登记实体与状态迁移；实现时逐字段对拍。）

- **PendingSend（待发队列项）** ← `nav/pending.ts`：目标会话 id、文本/附件引用、
  requestId、状态机 `queued → sending → settled | failed`、排序时序；恢复后按
  requestId 与 transcript 对账去重；失败可重试；跨会话切换不丢。
- **DraftState（草稿）** ← `chat/draft-state.ts`：按会话 id 存取文本草稿，页面
  离开/应用重启恢复；清空时机与 RN 一致。
- **UploadTask / StagedDocument（暂存与分块上传）** ← `upload.ts` /
  `document-staging.ts`：kind（image/file）、本地 uri、name（截断保扩展名）、
  size（≤16MB，≤20 个文档）、uploadId、offset、chunkBytes、done/id 终态；
  冲突错误 `bot/conflict` + `details.expectedOffset` 驱动续传重试（上限次数）。
- **CloudSignInSession（云端登录会话）** ← `cloud-auth-core.ts`：provider id、
  authUrl、PendingCloudSignIn（待定态轮询）、回调参数（code/state）、会话用户摘要
  （displayName/email/avatarUrl）、JWT（token）、issuer 绑定校验；
  状态机 `idle → pending → signed-in | error`，sign-out 清除。
- **TeamThemes（多主题偏好）** ← `tokens-core.ts` + `prefs.themes`：主题键、
  accent、浅/深两套 token 表；palette(dark, {theme, accent, themes}) 解析优先级与
  RN 一致（themes 命中 > theme/accent > 默认）。
- **AppUpdateState（更新状态机）** ← `app-update-store.ts`：当前版本、远端版本、
  通道（stable/alpha）、状态 `idle → checked → available → dismissed | installing`、
  提示不重复（版本比较 + 落盘标记）；ReleaseNotes 内容（版本、块、赞助块、
  「不再显示」标记）。
- **SidebarOrder（侧栏顺序）** ← `TeamList.tsx` 拖拽重排：置顶会话与分区的用户序，
  事务性保存（intent-based 移动语义），重启保留。
- **StreamingState（流式恢复）** ← `streaming-store.ts`：进行中的回复流（会话 id、
  游标、已收分片）；重连后 `subscribe before snapshot` 语义续传，不重头。
- **ActivityRow / TailModel（聊天尾模型）** ← `activity.ts` / `tail-model.ts`：
  活动行事件类型与渲染分组；聊天尾部（进行中/待发/失败）合并模型。

## Contracts & Interfaces

### RPC 端点（对 real host v0.4.12；参数以 `team/*.ts` 为权威）

| 端点 | 变更 | 权威源 |
|---|---|---|
| `stage-upload-start` | 新增，二进制分块（首块随调用），返回 `{uploadId, offset, chunkBytes?}` | `team/upload.ts` |
| `stage-upload-chunk` | 新增，二进制，返回 `{id?, offset, done, size?}` | `team/upload.ts` |
| `stage-upload-finish` | 新增，返回 `{id, size?}` | `team/upload.ts` |
| `stage-upload-abort` | 新增 | `team/upload.ts` |
| `stage-image` / `stage-file` | 保留为旧主机回退路径 | `team/upload.ts` |
| `send` / `room-send` | 参数含暂存附件 id 引用；outbox 对账相关字段 | `chat/staged-send.ts`、`nav/pending.ts` |
| `chat`/`room-chat`/`agent-chat` | 游标/分页语义微调（±对齐） | `team/link.ts` |
| 既有其余端点 | 以 03-contract-map 登记 + 本轮 diff 复核 | `03-contract-map.md` |

### Relay / 云端 HTTP

- `GET <relay-origin>/v1/auth-info`：登录方式（provider 列表）与 JWT 要求。
- 授权：浏览器打开 `authUrl`（issuer 默认 `auth.dsbot.app`），回调
  `dsbot://auth/callback`（深链冷/热启动分发），`completeCloudSignIn` 完成会话。
- JWT 白名单：`canSendCloudTokenToRelay`/`isOfficialRelayUrl` 语义随
  `RelayTransport.ets`；HTTP 均有界超时（fetch 竞争 AbortController）。

### 控制协议 / 帧层（link/src v0.4.12）

- `frames.ts`：帧上限/计数器新值、JWT 控制帧、base64url 密文不变式。
- `upgrade-reject.ts`：主机过旧/升级被拒的可读错误语义。
- `socket-close.ts`：关闭码归一化（半开检测用）。
- `direct-host.ts`：直连（非 Relay）握手与回退语义。
- `noise.ts`/`secure-transport.ts`：IK 握手参数微调，prologue 不变式保持。
- 对拍基准：`link/test/*.test.ts` 的向量（升级拒绝、relay 行为）转译为鸿蒙单测期望值。

### 深链

- `dsbot://pair?...`（既有）、`dsbot://open?...`（既有）、**新增**
  `dsbot://auth/callback`（授权回调，冷启动经 `EntryAbility.onCreate`、热启动
  `onNewWant` → `DeepLink` → `Index` 编排，对应 RN `App.tsx` 处理序）。

### 版本与配置

- `AppScope/app.json5`：`versionName 0.4.12`、`versionCode 401299`
  （`((0*1000+4)*1000+12)*100+99`，跟随 `ds-bot/package.json`）。
- `module.json5`：相机/扫码所需权限（ScanKit）；相册保存优先用安全组件，
  需要权限时补 `reason`/`usedScene`。

### UI 契约（1:1 对拍基准）

- 视觉 token：`ui/tokens-core.ts`（浅/深 × 多主题）；间距/字号沿用既有 token 映射。
- 组件结构：`pending-cards.tsx`、`action-row.tsx`、`rows.ts`、`DeepViewCard.tsx`、
  `CloudSignInPending.tsx`、`Account.tsx`、`NeedsYou.tsx`、`TeamList.tsx`（拖拽）、
  `composer.tsx`、`items.tsx`、`view.tsx` 为逐组件对拍基准。
- 文案：RN `ui/i18n.ts` v0.4.12 的 zh 文案。

### 单测契约（ohosTest 新增）

- 对拍用例（期望值 Node 跑 RN 生成）：outbox/pending 队列状态机、draft 恢复、
  tokens 多主题解析、upload 分块/冲突重试、cloud-auth URL/issuer 解析、
  sensitive-wipe、tail-model、upgrade-reject 判定、版本号算法。
- 既有 40 用例保持全绿；回归阈值：`aa test` 0 Failure 0 Error。

## Changelog

- 2026-12-15 初版：依据 `spec/dsbot-sync-0.4.12/spec.md` 生成；RN→鸿蒙全量文件映射、
  协议/端点/深链契约、平台映射决策（相册保存/web 不移植/Android 原生模块处理）。
