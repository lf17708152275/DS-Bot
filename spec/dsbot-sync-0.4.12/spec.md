# Feature Specification: DS-Bot 鸿蒙端同步 v0.4.12（1:1 复刻安卓 v0.4.7 → v0.4.12 delta）

**Created**: 2026-12-15
**Status**: Draft
**Input**: 用户：「原始安卓项目更新了，继续进行1:1复刻」。用户已确认三项决策：①一次对齐 v0.4.12（不逐版复刻中间版本，只看最终 diff）；②Cloud 账号登录完整复刻；③顺带补 ScanKit 扫码配对（旧 P0 缺口 A-03）。

## Overview

原始安卓仓（`E:/ai/ds-bot/DS-Bot`）自鸿蒙端基线 tag `v0.4.7`（`75ad7f7bd`）以来发布了
`v0.4.8`～`v0.4.12`，mobile 端累计 **106 个提交、116 个文件、+14384/-1826 行**变更，HEAD
正好落在 tag `v0.4.12`（`f45bf59c9`）。本轮把鸿蒙端（`E:/ai/DS_Bot`）一比一对齐到该最终状态：
聊天发送可靠性重构、附件上传管线、Cloud 账号登录、link 协议层升级（含 Relay JWT 与直连）、
聊天待发卡片重构、侧栏拖拽排序、Deep View 0.4.0、多主题系统、应用更新通道，以及顺带补齐
ScanKit 扫码配对。电脑端 DS Bot、Relay Server、云端认证服务均不改动。

**同步遵循既定流程**（`docs/migration/05-feature-parity.md` §6）：锁基线 → diff 求变更集 →
先更新 05 功能台账 → 再更新 03 契约映射 → 实现与验证 → 04 差异登记 → 版本号同步 →
00 水位收口。行为契约的权威来源始终是 RN 源码本身，鸿蒙侧不自造行为。

**基线锁定**：

| 项 | 值 |
|---|---|
| 安卓旧基线 | `75ad7f7bd45573c1ed2c9b58dcd41f790c9eb104`（tag `v0.4.7`） |
| 安卓新基线 | `f45bf59c9…`（tag `v0.4.12`，HEAD，工作区干净） |
| 鸿蒙目标版本号 | `0.4.12` / `401299`（算法 `((major*1000+minor)*1000+patch)*100+(pre ?? 99)`，跟随 `ds-bot/package.json`） |

## User Scenarios & Testing

> 每个故事对应 delta 的一个功能域，独立可验证；行为验收一律以 RN `v0.4.12` 源码对拍为准。

### User Story 1 - 聊天发送可靠性（outbox / 草稿 / 流式恢复）(Priority: P1)

用户在任意网络条件下发消息：消息立即上屏且**一次发送只有一条气泡**；断线时消息进入
可见的待发队列而不是丢失或重复；链路恢复后按序补发并与历史对账去重；离开页面草稿保留；
流式回复在重连后恢复续传；输入区上方的操作行空闲时收起不留空白。

**Why this priority**: 发消息是 App 的核心动作，v0.4.8~0.4.12 期间安卓端大量修复集中于此
（重复消息 #3193、流式重连 #3108、pending 队列、settled 对账），是可用性的根基。

**Independent Test**: 断网发送 → 消息以排队态留在列表；恢复网络 → 自动补发且不重复；
杀进程重进 → 草稿仍在。与 `mobile/src/nav/pending.ts`、`screens/chat/{outbox,draft-state,
streaming-store,tail-model,action-row,rows}.ts(x)` 对拍。

**Acceptance Scenarios**:
1. Given 断线状态，When 发送消息，Then 消息立即以排队样式上屏，不报错不丢失。
2. Given 恢复连接，Then 排队消息按发送顺序补发，每条消息最终只出现一个气泡（requestId 对账）。
3. Given 发送失败，Then 该消息显示失败态且可重试。
4. Given 输入文字后离开会话再返回（或重启应用），Then 草稿按会话恢复。
5. Given 正在流式输出的回复遇链路断开又恢复，Then 流式内容续传不中断、不重头。
6. Given 无待操作，Then 输入区上方不残留操作行空白（ActionRow 空闲卸载）。

### User Story 2 - 聊天待发卡片与活动区重构（dock → pending-cards）(Priority: P1)

聊天页的「需要你」卡片区按 RN 新结构重构：`dock.tsx` 已删除，改为 `pending-cards.tsx` +
`activity` + `rows` 组合；新增敏感内容擦除（sensitive-wipe）、活动行渲染；问询/审批卡片的
交互与视觉与 RN `v0.4.12` 一致。

**Why this priority**: 卡片区是用户与 Bot 审批/问询交互的主要入口，旧 dock 结构已不存在于
RN，必须跟随否则视觉与行为双偏离。

**Independent Test**: 触发一个需要审批/问询的会话，卡片渲染与展开/收起行为与 RN 对拍；
含敏感标记的内容按 RN 的擦除规则显示。

**Acceptance Scenarios**:
1. Given 电脑端发出审批/问询，Then 聊天流内按 RN 新卡片区结构渲染。
2. Given 卡片有敏感内容标记，Then 按 `sensitive-wipe` 规则处理后才显示。
3. Given 活动类事件，Then 按 `activity.ts` 渲染为活动行，不混入普通消息。

### User Story 3 - 附件上传管线（选件 / 暂存 / 上传 / 保存）(Priority: P1)

用户可以像安卓端一样：从文件系统选图片/文档（单次暂存文档上限 20 个）、发送时保持链路开启
直到上传完成、附件名保留扩展名、超大文件拒绝、不支持的类型走系统分享打开；聊天里的图片
可以**保存到系统相册**；图片按 `image-cache` 缓存，`photo-bytes` 处理字节。

**Why this priority**: 附件是 0.4.7 后新增的大块能力（安卓端从「只能发文本」升级为完整
文档管线），且旧 Backlog C-15/F-04 相关缺口一并收敛。

**Independent Test**: 选 1 张图 + 1 个 txt 发送成功回显；长按/点开图片能保存进相册；
选 21 个文档被拒绝并提示。对拍 `team/{upload,attachment-picker,photo-bytes,image-cache,
save-image,document-staging}.ts`。

**Acceptance Scenarios**:
1. Given 发送带附件的消息，Then 上传期间链路保持开启，完成后附件正常回显。
2. Given 单次选择超过 20 个暂存文档，Then 拒绝并给出与 RN 一致的提示。
3. Given 点开聊天图片选择保存，Then 图片进入系统相册（鸿蒙用系统相册能力等价实现）。
4. Given 附件类型不可预览，Then 提供系统分享/打开入口。
5. Given 截断过长的文件名，Then 保留扩展名。

### User Story 4 - Cloud 账号登录与 Relay JWT (Priority: P1)

用户可以在设置里进入「DS Bot」账号页：未登录时列出服务器配置的登录方式，点按拉起系统
浏览器完成 OAuth 授权，回调（深链/粘贴回退）后完成登录；登录中显示待定态页；已登录显示
账号信息并可退出。链路层在 Relay 要求时使用 JWT 认证。

**Why this priority**: 全新子系统（用户已确认完整复刻）；账号体系是后续云端能力的基础。

**Independent Test**: 有云端服务器时全流程可走通；无云端时账号页显示与 RN 一致的
「服务器未配置登录方式」空态，其余功能不受影响。对拍 `screens/{Account,CloudSignInPending}.tsx`
与 `team/{cloud-auth,cloud-auth-core}.ts`。

**Acceptance Scenarios**:
1. Given 服务器配置了登录方式，Then 账号页列出可点按的 provider 列表。
2. Given 点按某 provider，Then 拉起浏览器授权；回调 URI 到达后自动完成登录。
3. Given 授权等待中，Then 显示 CloudSignInPending 待定态并轮询结果。
4. Given 已登录，Then 显示账号摘要，提供退出登录。
5. Given Relay 要求 JWT，Then 控制协议带 JWT 完成；无 JWT 时退回原有配对方式不破坏。
6. Given 无云端/未配置，Then 显示空态文案，不报错。

### User Story 5 - link 协议层同步（frames / noise / transport / direct-host / upgrade-reject）(Priority: P1)

鸿蒙端 `link/` 端口与 `link/src` 的 v0.4.12 状态逐文件对齐：`frames.ts`（+146 行）、
`noise.ts`（+152）、`relay-transport.ts`（+191）、`host.ts`（+446）、`rpc-client.ts`、
`secure-transport.ts`、`pairing.ts`；新增 `socket-close.ts`、`upgrade-reject.ts`、
`direct-host.ts`（1025 行直连）；Relay JWT 支持。字节级互通以原仓测试向量为对拍基准。

**Why this priority**: 协议层是所有功能的地基；电脑端 v0.4.12 可能依赖新帧为/升级拒绝逻辑，
不对齐会直接失联或握手失败。

**Independent Test**: 与真实电脑端 v0.4.12 配对并保持稳定连接（不复现频繁断连）；关键
帧序列与 RN 对拍（复用原仓 `link/test` 向量思路做单测期望值）。

**Acceptance Scenarios**:
1. Given 电脑端升级到 v0.4.12，Then 配对、握手、RPC 全通且长时间在线不频繁断连。
2. Given 主机版本过旧/协议升级被拒，Then 按 `upgrade-reject` 语义给出可读错误而非异常退出。
3. Given 直连可用场景，Then 按 `direct-host` 语义工作；不可用时回退 Relay 不影响使用。

### User Story 6 - 侧栏拖拽排序 (Priority: P2)

用户可以像安卓端一样在抽屉团队列表里**拖拽重排**置顶会话与分区顺序，顺序事务性保存、
重启后保留。

**Why this priority**: 高频体验增强，但非核心链路；RN 已上线该能力（feat/sidebar-drag-reorder）。

**Independent Test**: 拖动一个置顶项到新位置，顺序即时变化；重启后顺序保留。对拍
`screens/TeamList.tsx` 与相关 intent-based pin-order 语义。

**Acceptance Scenarios**:
1. Given 抽屉打开，When 长按并拖动置顶会话，Then 跟手移动、落点生效。
2. Given 重排完成，Then 顺序持久化，重启/重连后不变。

### User Story 7 - Deep View 0.4.0 与视图渲染同步 (Priority: P2)

聊天里的蓝图视图按 Deep View 0.4.0 引擎渲染：`DeepViewCard` 组件、`view.tsx` 的渲染/
提交/关闭行为与 RN v0.4.12 对齐；旧 `ShownView` 的偏差消除。

**Why this priority**: 视图是 Bot 输出富内容的主要载体，0.4.0 引擎与旧版有结构差异。

**Independent Test**: 让电脑端输出一个带视图的回复，渲染、交互、提交与 RN 对拍。

**Acceptance Scenarios**:
1. Given 回复含视图，Then 按 Deep View 0.4.0 渲染结构与样式。
2. Given 视图内提交/关闭，Then 端点调用与状态流转与 RN 一致。

### User Story 8 - 多主题系统 (Priority: P2)

外观从「浅色/深色」扩展为跟随电脑端 `prefs.themes` 的多主题：`palette(dark, {theme, accent,
themes})` 新签名、`tokens-core` 拆分；主题切换即时生效。

**Why this priority**: 视觉基建，影响所有页面；0.4.12 的 RN 端已按新 token 结构渲染。

**Independent Test**: 电脑端切换主题/强调色，手机端跟随变化；对拍 `ui/tokens-core.ts`。

**Acceptance Scenarios**:
1. Given 电脑端设置主题与强调色，Then 鸿蒙端 UI 跟随（浅/深分别取对应 token）。
2. Given 无主题设置，Then 回退默认主题不异常。

### User Story 9 - 应用更新通道与 Release Notes (Priority: P2)

应用内更新体验与安卓端对齐：Stable/Alpha 双通道、semver 比较与提示状态机（不重复提示
旧版本）、Release Notes 弹窗（含赞助块、Alpha 预发布支持、「不再显示」落盘）。鸿蒙侧
沿用既定差异 D-001：不能自装 HAP，安装动作跳转应用市场。

**Why this priority**: 补齐旧 P0 Backlog H-07/H-09，且安卓端本轮重写了更新状态机。

**Independent Test**: 模拟服务端版本号高于/低于/等于当前，提示行为与 `team/app-update-store.ts`
对拍；首启/升版弹 ReleaseNotesModal。

**Acceptance Scenarios**:
1. Given 服务端有更新版本，Then 按通道规则提示一次，不反复打扰。
2. Given 首次启动或版本升级，Then 弹出 Release Notes，可「不再显示」。
3. Given 用户点安装，Then 跳转应用市场（D-001 既定决策）。

### User Story 10 - 「需要你」页扩展 (Priority: P2)

NeedsYou 页跟随 RN +780 行扩展：连接器入口（onOpenConnector）、紧凑操作按钮、分组
点/标签颜色、条目离开动画、空态、时钟刷新等。

**Why this priority**: 待办页是通知体系的核心界面，本轮 RN 结构变化明显。

**Independent Test**: 有待办时逐项核对渲染与操作；无待办时显示空态。对拍
`screens/NeedsYou.tsx` v0.4.12 全量。

**Acceptance Scenarios**:
1. Given 存在多组待办，Then 分组颜色/标签与 RN 一致，操作可用。
2. Given 待办被处理，Then 条目按离开动画移除，列表不跳变。

### User Story 11 - 配对页收敛与终端拒绝 (Priority: P2)

配对页：鉴权错误横幅保持在头部触控范围内；一旦发生**终端性配对拒绝**（设备被移除等），
所有重连形式立即停止，不再无限重试；其余错误仍按原策略重试。

**Why this priority**: 防止设备被电脑端移除后手机端无限重连耗电；行为修正在安卓端已定。

**Independent Test**: 电脑端移除设备后手机端停止重连并展示可读状态。对拍
`screens/Pair.tsx`（±200 行）与 `stop all reconnect forms on terminal pairing rejection`。

**Acceptance Scenarios**:
1. Given 终端性拒绝（NOT_PAIRED/PAIRING_REJECTED 等），Then 停止一切自动重连，显示说明。
2. Given 普通网络错误，Then 保持短延迟重试与离线指示。

### User Story 12 - 扫码配对（ScanKit，旧 P0 A-03）(Priority: P2)

顺带补齐：配对页支持相机扫码识别 `dsbot://pair?...` 后自动进入配对流程；相机权限拒绝/
不可用时回退手输并提示。

**Why this priority**: P0 上架缺口，用户已确认并入本轮。

**Independent Test**: 扫电脑端 Settings → Phone 的二维码直接进入配对；拒绝权限时可选手输。

**Acceptance Scenarios**:
1. Given 授权相机，When 识别到配对码，Then 自动开始配对。
2. Given 权限被拒，Then 提示并可改用手动输入/粘贴。

### User Story 13 - 版本号与台账收口 (Priority: P1)

版本号同步为 `0.4.12 / 401299`；按既定同步流程更新 `05-feature-parity.md`（先改）、
`03-contract-map.md`（新端点/迁移单元）、`04-divergence-log.md`（新平台差异登记）、
`00-current-state.md`（水位）与 sync-baseline 基线记录。

**Why this priority**: 台账是「1:1 与否」的可审计事实源，流程上先于代码。

**Independent Test**: `AppScope/app.json5` 静态核对；台账各文件基线字段指向 `v0.4.12`。

**Acceptance Scenarios**:
1. Given 本轮完成，Then 版本号显示 `0.4.12 (401299)`，台账基线字段全部更新。

### Edge Cases

- 网络在排队消息补发途中再次断开：队列不丢、不重复，恢复后继续。
- 云端服务器不可达/超时：登录流程有界超时与可读错误，不阻塞普通配对使用。
- 主机协议版本过旧：`upgrade-reject` 语义给出可读提示，不崩溃不静默重试。
- 直连不可用（防火墙/跨网段）：自动回退 Relay，用户无感。
- 超大附件 / 21+ 文档 / 空文件：按 RN 上限规则拒绝并提示。
- 授权回调深链在冷启动到达：先完成登录再继续原导航意图（对应 RN `App.tsx` 回调处理）。
- 电脑端无 `themes` 偏好（旧版本）：回退默认主题。
- `feedListeners` 拿不到 payload 等鸿蒙既有坑（见 00 §6）在新功能上不复发。

## Requirements

### Functional Requirements

- **FR-01**: 聊天发送队列：断线排队可见、恢复按序补发、requestId 对账去重（一次发送一个气泡）、失败可重试。来源 `nav/pending.ts`、`screens/chat/{outbox,staged-send}.ts`。
- **FR-02**: 草稿持久化：按会话保存/恢复输入草稿。来源 `screens/chat/draft-state.ts`。
- **FR-03**: 聊天卡片区重构：pending-cards + activity 行 + rows + sensitive-wipe + tail-model + streaming-store，替换旧 dock 结构。来源 `screens/chat/*`。
- **FR-04**: ActionRow 空闲卸载：无待操作时输入区上方不残留 36vp 空白。
- **FR-05**: 附件管线：attachment-picker（文档 ≤20）、upload 管线、image-cache、photo-bytes、文件名截断保扩展名、上传期间保持链路、不可预览类型走系统分享。
- **FR-06**: 图片保存到系统相册（鸿蒙相册等价能力）；保存规则对拍 `team/save-image.ts`。
- **FR-07**: Cloud 登录：Account 页（provider 列表/已登录态/退出）、浏览器拉起、CloudSignInPending 待定态、授权回调深链（冷/热启动）完成登录、有界超时。
- **FR-08**: link 协议同步：frames/noise/relay-transport/host/rpc-client/secure-transport/pairing 与 v0.4.12 对齐；新增 socket-close、upgrade-reject、direct-host 语义；Relay JWT；字节级以原仓测试向量为对拍基准。
- **FR-09**: 侧栏拖拽重排：置顶会话与分区可拖拽、顺序事务性保存、重启保留。
- **FR-10**: Deep View 0.4.0：DeepViewCard 结构、view.tsx 渲染/提交/关闭行为对齐。
- **FR-11**: 多主题：`prefs.themes` 解析、palette 新签名、tokens-core 拆分、浅/深分别取值、即时生效。
- **FR-12**: 更新通道：Stable/Alpha 规则、semver 状态机（不重复提示）、Release Notes Modal（含赞助块、Alpha 支持、不再显示落盘）、安装跳转应用市场（D-001）。
- **FR-13**: NeedsYou 页扩展：连接器入口、CompactAction、分组颜色、离开动画、空态。
- **FR-14**: 配对收敛：authError 横幅在头部触控范围内、终端拒绝停止全部重连、其余错误照常重试。
- **FR-15**: ScanKit 扫码配对：识别 `dsbot://pair` 自动配对；权限拒绝回退手输。
- **FR-16**: 版本号 `0.4.12 / 401299`；台账（05/03/04/00/sync-baseline）按 §6 流程更新。
- **FR-17**: i18n：本轮 RN 新增/变更的用户可见字符串跟随（含账号、更新通道、附件提示）。
- **FR-18**: 既有单测期望值机制延续：能由 RN 源码生成对拍期望值的用例全部生成并保持全绿。

### Key Entities

- **PendingSend（待发队列项）**：消息内容、目标会话、requestId、状态（排队/发送中/已入档/失败）、时序。
- **CloudSignInSession（云端登录会话）**：provider、授权 URL、待定态（PendingCloudSignIn）、回调参数、账号摘要、JWT。
- **StagedDocument / UploadTask（暂存与上传）**：本地 URI、大小、扩展名保留、上限（20）、进度、完成回执。
- **TeamThemes（多主题偏好）**：主题键、强调色、浅/深两套 token；来源 `prefs.themes`。
- **DeepViewNode（视图节点）**：Deep View 0.4.0 引擎的节点/卡片结构、提交与关闭动作。
- **ReleaseChannel / AppUpdateState（更新通道与状态）**：Stable/Alpha、当前/远端版本比较、提示状态、Release Notes 内容与「不再显示」标记。
- **SidebarOrder（侧栏顺序）**：置顶与分区的用户定义顺序，持久化。

## Success Criteria

- **SC-1**: 与运行 v0.4.12 的真实电脑端配对成功，长时间在线不频繁断连（对应安卓端 #3108/#3090 系列修复）。
- **SC-2**: 断网发送→恢复的全流程中，每条用户消息最终恰好一个气泡；草稿跨页面/重启保留。
- **SC-3**: 附件（图片/文档）发送、回显、保存到相册全链路可用；21+ 文档被拒且有提示。
- **SC-4**: 有云端服务器时账号登录全流程 ≤ 3 分钟完成；无云端时空态文案正确且不影响配对使用。
- **SC-5**: 抽屉拖拽重排后顺序重启保留。
- **SC-6**: `arkts_check` 与 `devecocli build` 通过；`aa test` 全绿（含本轮新增对拍用例）。
- **SC-7**: 版本号显示 `0.4.12 (401299)`；迁移台账四份文档 + sync-baseline 全部指向新基线。
- **SC-8**: 深浅色与多主题下逐页无暗纹/错色（不复发 D-031/D-036/D-038 类问题）。

## Assumptions

- **A-1**: 电脑端 DS Bot 将升级到 v0.4.12；协议对拍以其为准。端到端验证依赖电脑端/云端配合的部分，沿既有「待验清单」机制收口，不阻塞本轮交付。
- **A-2**: 云端认证服务（cloud-auth）已按原仓部署；鸿蒙端只做客户端。JWT 由 Relay/云端签发，鸿蒙端不做本地校验逻辑的自造（对拍 `cloud-auth-core.ts`）。
- **A-3**: Android 原生模块按平台等价实现：相册保存用鸿蒙系统相册能力；Relay 套接字沿用鸿蒙端既有 WebSocket 实现；后台同步 Job 维持 D-003 决策（不做）。
- **A-4**: 安装更新跳转应用市场为既定差异 D-001，本轮只对齐「检测/提示/说明」体验。
- **A-5**: 直连（direct-host）优先级低于 Relay 主链路；实现按 RN 语义，真机直连场景验证依赖网络环境，允许列入待验清单。
- **A-6**: 中间版本（0.4.8~0.4.11）不逐版复刻，直接以 v0.4.12 最终 diff 为准。
- **A-7**: 本轮不改变 `bundleName`（`io.github.fei2411.dsbot`）；上架更名仍为独立事项。

## Open Questions

- **Q-1**: Alpha 通道在鸿蒙侧是否需要完整展示（AppGallery 上只有 Stable 包时，Alpha 检查是否隐藏）？默认：对齐 RN 全量逻辑，通道内容由服务端返回决定，鸿蒙侧不特判。
- **Q-2**: 赞助块（Release Notes 内嵌 sponsor）依赖外部链接跳转，鸿蒙侧默认保留渲染与跳转，如需去除属产品决策（默认保留，1:1）。
- **Q-3**: 桌面端「拖拽重排」在无触控板/长按冲突时的手势阈值是否需要鸿蒙特调？默认：跟随 RN 的长按+拖动语义，不做特调。
