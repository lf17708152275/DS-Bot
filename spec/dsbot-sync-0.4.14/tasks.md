# Tasks: 鸿蒙端对齐安卓 v0.4.14

**Feature**: `dsbot-sync-0.4.14`
**Spec**: `E:/ai/DS_Bot/spec/dsbot-sync-0.4.14/spec.md`
**Plan**: `E:/ai/DS_Bot/spec/dsbot-sync-0.4.14/plan.md`
**上游基线**: `E:/ai/ds-bot/DS-Bot` @ `v0.4.14` / `473d9381a`（**只读，禁止修改**）
**版本口径**: 0.4.14 / 401499（D-085：跟随 APK 构建点）

## Format: `[ID] [P?] [Story] Description`

- **[P]**: 可与同阶段其他任务并行（改不同文件、无未完成依赖）
- **[USx]**: 对应 spec.md 的用户故事编号
- 描述末尾给出确切文件路径

## Path Conventions

- 鸿蒙工程根：`E:/ai/DS_Bot`
- 主源码：`entry/src/main/ets/{link,data,common,services,view,pages}`
- 单测：`entry/src/ohosTest/ets/test/`（新套件必须在 `List.test.ets` 注册）
- 对拍生成器：`tools/parity/gen-*.mjs`（Node 24 直跑上游源码）
- 台账：`docs/migration/00~06`
- 版本：`AppScope/app.json5`

---

## Phase 1: Setup (Shared Infrastructure)

- [x] T001 锁基线并写入台账：把 `v0.4.12 f45bf59c9 → v0.4.14 473d9381a`（765 提交 / mobile 80 文件 +14615）与 APK 构建点判定（v0.4.12、v0.4.13 均未重打，v0.4.14 命中 95 个手机相关文件）写进 `docs/migration/05-feature-parity.md` §1 基线历史
  - 实现纪要：`05` §1.1 追加 v0.4.14 行 + APK 构建点判定表（v0.4.12=0 / v0.4.13=0 / v0.4.14=80 文件）；实测 765 提交 / 653 文件 / +164198 −19896，mobile 80（+14615/−596）、shared 6、deep-view 5、client 83，`link/` 仅 README；版本口径 0.4.14/401499 留给 T046。
- [x] T002 更新 `docs/migration/03-contract-map.md`：登记新端点 `local-agents` / `local-agent-models` / `local-agent-refresh`、`state` 的代际语义、手机侧 `hello` 的 `boot/seq/revision`、Live View Kit 能力（`SystemCapability.LiveView.LiveViewService`），并标注 link 协议代码无变更
  - 实现纪要：新增 L1-36~L1-40、L2-21/L2-22、L4-16；§B.2 补三端点 + `hello.revision` / `state` 代际 / fail-closed 说明；§B.7 顶部注明 `link/` 仅 README、协议零变更。
- [x] T003 更新 `docs/migration/05-feature-parity.md` 功能行：实况窗、@ 提及、/ 指令、模型菜单、群权限只读、失败文案/恢复、侧边发送/草稿、同步可靠性、长历史性能（未实现标 ⬜，标注上游引入版本 0.4.14）
  - 实现纪要：新增 §J（J-01~J-09）九行，全部 ⬜，安卓引入列写 0.4.14；每条带 RN 源 / 鸿蒙落点 / 待办任务号。

## Phase 2: Foundational (Blocking Prerequisites)

- [x] T004 新增能力门 `entry/src/main/ets/common/Permissions.ets`：`canCallEndpoint(host, endpoint)`（`local-agents` 系需能力位，缺失时按「不支持」降级而非报错），供数据层复用
  - 实现纪要：1:1 搬 `browser-endpoints.js` 的 `BROWSER_ALLOWED` 与 `canCallEndpoint(endpoint, platformOs)`（原生恒 true / web 白名单）；新增 `LOCAL_AGENT_ENDPOINTS`、`canReadLocalAgents(apiVersion)`、`isUnsupportedEndpointError`（CAPABILITY_MISSING / bot/unsupported / ENDPOINT_UNKNOWN 等）；`arkts_check` 0 error。
- [x] T005 扩展 `entry/src/main/ets/data/api/TeamApi.ets`：新增 `localAgents` / `localAgentModels` / `localAgentRefresh` 三个调用与错误归一（CAPABILITY_MISSING → 空列表）
  - 实现纪要：三方法走 `callRead`；不支持类错误与 `bot/not-found` 归一为空 `LocalAgentsView` / `LocalAgentModels`，其余原样重抛；`arkts_check` 0 error。
- [x] T006 扩展模型层 `entry/src/main/ets/data/Models.ets` 与 `entry/src/main/ets/data/Parse.ets`：`LocalAgent`、`LocalAgentModels`、`PermissionOption`（readOnly 透传）、`EffortChoice` 完整字段
  - 实现纪要：新增 `LocalAgentDetected/Profile/Custom/LocalAgentsView/LocalAgentModel/LocalAgentModels`；`PermissionOption` 加 `description/readOnly`（读 `readOnly` 或 `disabled`）；`EffortChoice` 加可选 `description`；`Hello` 加 `revision?/readOnly/memory`；新增 `parseLocalAgents` / `parseLocalAgentModels`；`arkts_check` 0 error。
- [x] T007 核对并补齐 `entry/src/main/ets/data/Connection.ets`：握手 hello 读取 `boot` / `seq` / `revision` 并在断开时清理（供 T026 使用）
  - 实现纪要：`hello` 回包实际由 `TeamApi.hello → parseHello` 解析、`TeamStore` 落地——补 `Hello.revision/readOnly/memory` 解析、`TeamStore.hostBoot`（hello.boot）与 `resetState` 清理、patched Hello 复制新字段；`Connection.ets` 补交接口径注释（握手请求体不变）。`arkts_check` 0 error。
- [x] T008 [P] 对拍脚手架：在 `tools/parity/` 复用既有 `gen-*.mjs` 模式，补一个共享的「剥离 import / 直跑上游 TS」工具，供 T013/T017/T021/T025/T033/T028/T037 使用
  - 实现纪要：新增 `tools/parity/lib/upstream.mjs`（`importUpstream` / `readUpstream` / `stripImports` / `loadPureSegment` / `etsString` / `writeFileEnsured`），默认 RN 根支持 `DSBOT_RN_ROOT` 覆盖；纯 Node 侧，不进入 ArkTS 构建。

---

## Phase 3: User Story 1 - 锁屏实况（Priority: P1）🎯 MVP

### Tests for User Story 1

- [x] T009 [P] [US1] 新增对拍生成器 `tools/parity/gen-live-activity-parity.mjs`：直跑上游 `mobile/src/team/live-activity.ts`，产出四态判定、settle 15s、单实况约束、等待分组、节流的期望值 `tools/parity/live-activity-parity.json`
  - 实现纪要：生成器直跑上游（Node 24 剥类型），16 场景（prefs 关 / 无团队 / 单 Bot / 双 Bot / 群 / steps 累积 / 换回合 / steps 裁 4 / 等待 1 条 / 等待多条 / done / failed / settle 过期 / activity 兜底 / roundSince 保留 / 前台抑制自身结算）；同时机械生成 `LiveActivityParityData.ets`。实测期望：`steps-accumulate=thinking,search,command`、`steps-cap-four=browse,write,memory,command`、`waiting-many=approval,question,secret,other (1,1,1,2)`、settle=15000ms。

### Implementation for User Story 1

- [x] T010 [US1] 新增 `entry/src/main/ets/data/LiveActivity.ets`：`LiveKind` / `LiveStage` / `TrackedTarget` / `SettleState` / `Snapshot` 与归约纯函数（四态、steps 最多 4、roundSince 不清零、settle 15s、只保留一条实况、等待分组摘要）
  - 实现纪要：逐段对齐上游 `collectActiveEntries` / `detectFailureForTracked` / 优先级级联；`LiveTarget/LiveSettle/LiveSnapshot/LiveOptions/LivePayload/LiveResult`；`appendStep`（同阶段去重 + `slice(-4)`）、`nextRoundSince`（缺失沿用上一份）、`groupWaiting`（前 3 类 + 其他）、`buildOpenChatUrl`、`roomTitleOf`、`liveStageOf`；`arkts_check` 0 error。平台差异（头像墨色仅取 hex、workPhrase 固定 zh）记 D-088。
- [x] T011 [US1] 新增 `entry/src/main/ets/services/LiveView.ets`：Live View Kit 封装（创建/更新/结束），启动时判定能力可用性，不可用或用户关闭时静默降级；暴露 `push(snapshot)` / `clear()` 两个入口
  - 实现纪要：`canIUse('SystemCapability.LiveView.LiveViewService')` + `isLiveViewEnabled()` 双判定；`startLiveView/updateLiveView/stopLiveView` 固定 id 4101（单实况），`sequence` 自增；`PrimaryData.clickAction` 用 wantAgent 拉起 EntryAbility（深链 uri）；任一失败 hilog 后吞掉；`keepTime=15`。`arkts_check` 0 error。
- [x] T012 [US1] 改造 `entry/src/main/ets/services/BackgroundPolicy.ets`：前后台切换与状态变化时以 800ms 去抖调用 `LiveActivity` 归约并 `LiveView.push`；回到前台 `clear()`
  - 实现纪要：新增 `requestLiveRefresh()`（800ms 去抖 + 1s 最小间隔）、`reduceAndPush()`（NoticeCenter 偏好 + AppState.lang + activeChatId）、`armSettleTimer()`（15s 到点清）、`clearLiveNow()`；onForeground 立即 clear 再重建、onBackground 触发更新；`NoticePrefs` 补 `liveActivity`（落盘/读取/snapshot/setPref）。`arkts_check` 0 error。
- [x] T013 [US1] 接线 `entry/src/main/ets/pages/ChatPage.ets`：把当前会话的 work/等待信息喂给实况归约（含 `@Monitor` 触发点），确保切会话不叠加实况
  - 实现纪要：新增 `@Computed liveSignal`（revision + work.bots/rooms/agents + inbox + activity + chatId）与 `@Monitor('liveSignal')`；`onChatChange`、`onAppForegroundChange`、`aboutToAppear` 均触发 `requestLiveRefresh()`；归约保持单实况（不叠加）。
- [x] T014 [US1] 新增 `entry/src/ohosTest/ets/test/LiveActivityParity.test.ets` 并在 `List.test.ets` 注册，断言 T009 生成的期望值
  - 实现纪要：测试把生成的 `LiveScene` 还原成 `TeamState/WorkState/Inbox` 后逐字段比对 active/enabled/kind/title/badge/stage/steps/等待分组/settleDelay/text/settleKind；另有 settle 常量、单实况、prefs 关闭三个补充断言；已在 `List.test.ets` 注册。`arkts_check` 全工程 133 文件 0 error，`devecocli build` 与 `devecocli build --modules entry@ohosTest` 均 BUILD SUCCESSFUL。
  - **X1 修复（本批）**：设备实测 `scenesMatchRn`（settle-failed waiting vs failed）与 `oneLiveActivityAtATime` 两失败，根因为对拍 harness 偏差——仅在有 inbox 项时才设 `team.inbox`（上游生成器恒带空 inbox），致 `pendingItemsOf` 走 `fromTeam` 把 blocked 当 fix 待办；单实况断言误用 `snapshot.tracked<=1`（上游 tracked 可多条）。修：恒设空 inbox；断言改为「settle 与 tracked 互斥」。设备 `aa test -s class LiveActivityParity`：Tests run 5 / Failure 0 / Pass 5。详见 `04-divergence-log.md` D-093。

---

## Phase 4: User Story 2 - @ 提及与 / 指令选择（Priority: P1）

### Tests for User Story 2

- [X] T015 [P] [US2] 新增对拍生成器 `tools/parity/gen-composer-picker-parity.mjs`：直跑上游 `mobile/src/screens/chat/composer-picker.ts`，产出触发检测、过滤、插入与光标、`/` 本地指令、提交后清理的期望值
  - 实现纪要：`importUpstream` 直跑上游（Node 24 剥类型），产出 `tools/parity/composer-picker-parity.json` + 机械生成 `ComposerPickerParityData.ets`；13 触发 / 7 提及 / 8 指令 / 7 插入 / 5 光标 / 11 本地指令 / 4 草稿 / 4 侧栏，实测期望含 `mention-keeps-tail-word=@Alice Smith Smith hi`、`mention-cjk-tail=@小王 请检查`、`room-all` 四行（含 `所有人`）。
- [X] T016 [US2] 新增 `entry/src/main/ets/data/ComposerPicker.ets`：`ComposerTrigger`（mention/slash）、`mentionCandidates`（群 All 词表 all/everyone/所有人/全体；单聊规则）、`buildMentionItems` / `buildSlashItems`、`applyMentionInsert`、`estimateCaretAfterEdit`、`parseLocalSlashSubmit`（side/schedules/details/memory/error）
  - 实现纪要：逐段移植上游 `activeComposerTrigger` / `mentionSpans` / `literalSpans`（代码段·围栏·Markdown 链接）/ `applyTriggerText` / `applyMentionInsert` / `buildMentionItems` / `buildSlashItems` / `parseLocalSlashSubmit` / `reconcileSubmittedSlashDraft` / `shouldOpenSideAfterSubmit` / `composerTriggerKey`；`ComposerContext` 承载 chatKind/bots/capabilities/canSide…；`LocalSlashAction` 用 `kind` 判别（无联合类型）；简化 literalSpans 记 D-089。`arkts_check` 0 error。
- [X] T017 [US2] 改造 `entry/src/main/ets/view/Composer.ets`：输入变化时检测触发并渲染候选面板（键盘避让、点选上屏、删除关闭），面板样式对齐上游
  - 实现纪要：卡内顶部候选面板（`pickerWrap`：maxHeight 204、底部 0.5 分隔线；行 minHeight 44、圆角 10、28 图标 + 标题/说明 + 技能 chip）；`onChange` 用 `estimateCaretAfterEdit` 同步估算光标、`onTextSelectionChange` 校正；点选按 mention/command 分别走 `applyMentionInsert`/`applyTriggerText` 并 `TextAreaController.caretPosition`；无候选自动关闭；`multi` 圆角加入面板/错误态。
- [X] T018 [US2] 接线 `entry/src/main/ets/pages/ChatPage.ets`：本地指令执行（打开侧栏/日程/详情/记忆）、主机指令按普通消息发送、提交后清草稿、需要时自动开侧栏
  - 实现纪要：`@Computed composerCtx` 从 team 算 abilities；`onSlashAction` 分派 schedules→`Schedules`、details→`openDetail`、memory→`Memory`、side→`chat.sideAskRecent` 后 `shouldOpenSide` 同会话自动 push `Side`；`SideRouteParam.chatId` + SidePage 定位新旁聊；`ChatApi.sideAskRecent`（不带 chatId，对齐 `side-model.js:136`）；Composer 提交前 `parseLocalSlashSubmit`，error 留框、本地动作清空、主机指令走 `send`（草稿清空）。
- [X] T019 [US2] 新增 `entry/src/ohosTest/ets/test/ComposerPickerParity.test.ets` 并注册，覆盖 T015 期望值
  - 实现纪要：6 个 `it` 覆盖 trigger+key / mention / slash / insert+caret / local / draft+sideOpen，逐字段比对；已在 `List.test.ets` 注册。`arkts_check` 全通过，`devecocli build` BUILD SUCCESSFUL（仅既有 ImageSave/FileFetcher 告警 + TextAreaController 能力提示）。

---

## Phase 5: User Story 5 - 状态同步可靠性（Priority: P1）

### Tests for User Story 5

- [X] T020 [P] [US5] 新增场景对拍 `tools/parity/gen-sync-parity.mjs` + `entry/src/ohosTest/ets/test/SyncGenerationParity.test.ets`：覆盖「旧代际应答作废」「forceFull 进入与退出」「boot 变化重建」「并发写串行」四组期望（可由纯函数模拟上游判定）
  - 实现纪要：生成器先读上游 `team/link.ts` 并断言 10 条核心谓词仍在（防漂移），再按同一语义跑 8 个场景脚本（旧代际作废 / 写拒回退低 revision / boot 变化 / boot 未知 / 同 boot hello 回退 / revision 事件 / forceFull 退出 / 在途写断链）+ 4 组写队列规划（同端点串行 `0,2,1`、同目标 `0,1,2`、不同端点并行、失败仍释放）；产出 `sync-parity.json` + `SyncGenerationParityData.ets`。
- [X] T021 [US5] 改造 `entry/src/main/ets/data/TeamStore.ets`：引入读请求代际（`asked.gen`）、`forceFull`（写被拒/在途断链后强制全量，直到该时间点之后的读拿到全量应答）、`baselineGen` 作废旧代际、`hostBoot` 变化触发重建、`bootUnknown` 兜底
  - 实现纪要：新增 `data/SyncGeneration.ets`（纯模型：`ask/apply/requireFull/rebuild/handshake/detach/onRevisionEvent`，字段与上游 `revision/forceFull/forceFullGen/baselineGen/hostBoot/bootUnknown` 一一对应）；`TeamStore` 持有唯一实例，`poll()` 用 `ask()` 的 `since/gen`、`applyState` 返回是否采用、握手按 `hello.boot/revision` 重建、`handleClose` 调 `detach(inFlightWrites>0)`、`revision` feed 事件走 `onRevisionEvent`。`arkts_check` 0 error。
- [X] T022 [US5] 改造 `entry/src/main/ets/data/TeamStore.ets` 与 `entry/src/main/ets/data/Connection.ets`：写请求按端点串行队列（同一端点不并发、失败不吞后续）；`apply` 返回是否采用并触发重读
  - 实现纪要：`TeamStore.callRawState` 以端点 key 排队（`writeQueues` 尾 promise、`finally` 释放，失败不吞后续），排队后再取 `ask()` 并回写 `state.since`；`StateAnswer` 增 `askedGen/askedSince`；`Rpc.callWrite` 用它们调 `apply`，未采用 → `onStateRejected`（`requireFull+poll`），无 state → `onWriteNoState`（poll）。`Connection.ets` 只补注释：写信封仍走 `callBotState`，代际在 TeamStore 侧（无协议变更）。乐观回滚缺口记 D-091。
- [X] T023 [US5] 优化 `entry/src/main/ets/pages/ChatPage.ets` 长历史路径：增量合并（不整体替换已加载页）、尾部新消息必达（不能因分页/缓存丢最新）、切会话不重置已加载窗口
  - 实现纪要：新增 `ChatWindowCache`（older/pageItems/cursor/sessionId/pageRead/pageLoaded，上限 8、NRU），`startChat` 命中即恢复窗口（不再从最新页重读），`refresh` 保留 `keepSame` 且空页不吞已显示尾巴，`loadOlder`/`refresh`/`aboutToDisappear` 落缓存；切回会话可继续往上翻。
- [X] T024 [US5] 在 `entry/src/ohosTest/ets/test/List.test.ets` 注册 T020 套件并确保通过
  - 实现纪要：`List.test.ets` 注册 `SyncGenerationParity`（2 个 it：8 场景逐步比对 revision/gen/forceFull/baselineGen/hostBoot/bootUnknown + 4 组写队列顺序/并发）。`arkts_check` 0 error；`devecocli build` 与 `devecocli build --modules entry@ohosTest` 均 BUILD SUCCESSFUL（设备已安装 hap；aa test 运行受当前环境无 hdc/aa 入口限制，未执行）。

---

## Phase 6: User Story 3 - 模型切换（Priority: P2）

### Tests for User Story 3

- [X] T025 [P] [US3] 新增对拍生成器 `tools/parity/gen-model-picker-parity.mjs`：直跑上游 `mobile/src/team/model-picker.ts`，产出分组、过滤、当前组展开、本机 agent 合并、档位排序的期望值
  - 实现纪要：`importUpstream` 直跑上游，注入 zh translate（CLI default→CLI 默认 / Default→默认）；产出 `model-picker-parity.json` + 机械 `ModelPickerParityData.ets`；覆盖 6 分组（含同名供应商 `OpenAI (openai-azure)` 消歧）+ 6 过滤 + 5 当前组 + 6 展开 + 6 档位排序 + 4 标签 + 4 停点 + 3 agent 归一化 + 4 合并 + 3 每 agent 模型 + 4 agent 过滤。
- [X] T026 [US3] 新增 `entry/src/main/ets/data/ModelPicker.ets`：`groupModels` / `filterModelGroups` / `currentGroupId` / `groupOpen` / `mergeLocalAgents` / `orderedEfforts` / `effortLabel` / `normalizeLocalAgents`
  - 实现纪要：逐段移植 `model-picker.ts`；补 `ModelItem/ReasonItem/Reasoning/ModelGroup/LocalAgentEntry/LocalAgentGroup/EffortStop`；`isLocalRoute/routeOf` 对齐 `agent-routes.js` 的 `AGENT_BADGES`（含 `local-acp-*` 与 `@profile`）；另含 `modelNameOf/groupIdOf/toggledGroup/effortStops/localAgentModelsFor/filterLocalAgents`；文案取 zh 渲染值；`arkts_check` 0 error。
- [X] T027 [US3] 新增 `entry/src/main/ets/view/ModelMenu.ets`：分组列表 + 搜索框 + 本机 agent 标识 + 档位选择 + 只读置灰（复用 `MgmtUI`）
  - 实现纪要：Models / 本地 Agent 两页签（`MgmtSegmented`）；搜索框；可折叠分组（manualProviders）；本机 agent 行（登录点 ok/xiang/ink2 + 未登录标签 + 展开 + 刷新）；`localAgentRefresh` 重扫后 `store.refresh()`；思考强度 chip 行（`effortStops`）；只读整体 0.45 透明且点击无效；写操作 `store.mgmt.updateBot`；`arkts_check` 0 error。
- [X] T028 [US3] 接线 `entry/src/main/ets/pages/ChatPage.ets` 与 `entry/src/main/ets/pages/mgmt/BotDetailsPage.ets`：打开菜单、选择生效即时刷新、本机 agent 刷新入口
  - 实现纪要：ChatPage 头部会话胶囊右侧新增模型短名 chip（`modelChipLabel`），点击 `bindContentCover` 打开 `ModelMenu`（`readOnly=hello.readOnly`）；BotDetails「当前模型」行改为打开同一 `ModelMenu` 全屏面板（移除原页内展开），只读时置灰；选择后 `updateBot + store.refresh()`，模型标记即时更新。
- [X] T029 [US3] 新增 `entry/src/ohosTest/ets/test/ModelPickerParity.test.ets` 并注册
  - 实现纪要：5 个 `it`（分组 / 过滤 / 当前组+展开+toggledGroup / 档位排序+标签+停点+CLI默认 zh / agent 归一化+合并+每 agent 模型+过滤），逐 CSV 比对；已在 `List.test.ets` 注册。设备 `aa test -s class ModelPickerParity`：Tests run 5 / Failure 0 / Pass 5。

---

## Phase 7: User Story 4 - 群权限只读保护（Priority: P2）

- [X] T030 [US4] 改造 `entry/src/main/ets/view/MgmtUI.ets`：`MgmtRow` / `MgmtSwitchRow` / `MgmtSegmented` / `MgmtDangerRow` 统一支持 `disabled`（0.45 透明 + 点击无效 + 可访问性态）
  - 实现纪要：`MgmtRow`/`MgmtSwitchRow` 原有 `disabled` 保留；`MgmtSegmented` 加 `disabled`（0.45 + onPick 拦截）；`MgmtDangerRow` 加 `disabled` 与 `guard` 回调；取消按钮也受 `disabled` 约束。
- [X] T031 [US4] 改造 `entry/src/main/ets/pages/mgmt/GroupSettingsPage.ets` 与相关管理页：从 `TeamState.readOnly` 透传 `disabled` 到权限项
  - 实现纪要：新增 `isReadOnly()`（`store.hello.readOnly`）；`runWrite` 与 `uploadAvatar` 在只读时直接拒绝；头像块 / 群成员行 / 上传与移除头像 / 工作目录行 0.45 置灰；回答模式 `MgmtSegmented`、危险行透传 `disabled`。
- [X] T032 [US4] 改造 `entry/src/main/ets/view/MgmtUI.ets` 的危险确认路径：确认回调执行前重读当前只读态，只读则**仅失效不关窗**（与上游一致）
  - 实现纪要：新增 `data/PermissionGuard.ets`（`controlDisabled/dangerConfirmActive/dangerArmedAfterTap/dangerShouldConfirm`）；`MgmtDangerRow` 第二次点击前 `guard()` 重读只读态：可写才 `onConfirm`，只读则保持 armed（弹窗不关）；GroupSettings 传入 `guard: () => isReadOnly()`。
- [X] T033 [P] [US4] 新增 `entry/src/ohosTest/ets/test/PermissionGuardParity.test.ets`：只读→禁用判定、只读切换后确认失效的真值表
  - 实现纪要：4 个 `it`（置灰判定 / 确认有效性 2×2 / armed 迁移 3×2 / 全 8 组 `dangerShouldConfirm`）；已在 `List.test.ets` 注册。设备 `aa test -s class PermissionGuardParity`：Tests run 4 / Failure 0 / Pass 4。

---

## Phase 8: User Story 6 - 失败说明与恢复（Priority: P2）

### Tests for User Story 6

- [X] T034 [P] [US6] 新增对拍生成器 `tools/parity/gen-failure-copy-parity.mjs`：直跑上游 `mobile/src/screens/chat/failure-copy.ts`，产出各错误码 → 文案与动作的期望值
  - 实现纪要：`setLang('zh')` 后直跑上游；产出 `failure-copy-parity.json` + `FailureCopyParityData.ets`；覆盖 21 文案（含 status / paused canContinue）+ 7 blockedActions + 8 offersModelFix + 18 failureCardActions（3 平台×6 码）+ 4 blockedFailureMessage + 6 currentChatFailure。
- [X] T035 [US6] 新增 `entry/src/main/ets/data/FailureCopy.ets`：`failureText` / `blockedActions` / `offersModelFix` / `failureCardActions` / `blockedFailureMessage` / `currentChatFailure`
  - 实现纪要：逐码移植 zh 文案（status<=0 视同 undefined）；`BlockedActions/FailureCardActions/ChatFailure` 具名类；`failureCardActions` 用 `canCallEndpoint('resume', platformOs)`（web 失败、原生通过）；`failureOfBlock` 2s 同失败判定；`arkts_check` 0 error。
- [X] T036 [US6] 改造 `entry/src/main/ets/view/ChatItems.ets`：失败卡片（文案 + 动作按钮：换模型 / 继续 / 充值 / 换密钥），回调上抛
  - 实现纪要：新增 `FailureCard`（@ComponentV2）：标题/原因 + 条件按钮（换密钥/去充值/继续/换个模型），全部 @Event 上抛，busy 置灰；`key` 参数改名 `showKey`（避开 CustomComponent 保留成员）。
- [X] T037 [US6] 接线 `entry/src/main/ets/pages/ChatPage.ets`：动作执行（打开模型菜单、续写、跳设置），以及损坏会话的恢复引导入口（失败时保留原始数据）
  - 实现纪要：`chatFailure()` 用 `currentChatFailure`（直连、排除 blocked 已报、botTails.latestTurn 优先）；列表尾追加 `FailureCard`，换模型→打开 ModelMenu、继续→`store.call('resume',{botId,sessionId})` 后 refresh；错误空态加「恢复失败不删除原始数据」引导。
- [X] T038 [US6] 新增 `entry/src/ohosTest/ets/test/FailureCopyParity.test.ets` 并注册
  - 实现纪要：6 个 `it`（文案/blockedActions/offersModelFix/failureCardActions/blockedFailureMessage/currentChatFailure），逐 CSV 比对；已在 `List.test.ets` 注册。设备 `aa test -s class FailureCopyParity`：Tests run 6 / Failure 0 / Pass 6。

---

## Phase 9: User Story 7 - 侧边发送与草稿隔离（Priority: P2）

- [x] T039 [US7] 改造 `entry/src/main/ets/data/DraftState.ets`：草稿版本号（每次写入递增）、订阅通知、`clearDraftTextIfUnchanged`、按会话键隔离
  - 实现纪要：逐行移植上游 `draft-text.ts`：`DraftSnapshot`/`DraftListener`/`SideSubmitLock`；全局版本计数器 `nextDraftVersion`（同值不递增）、`keepDraftText` / `draftTextOf` / `draftVersionOf` / `draftSnapshotOf` / `draftEntryExists`、空草稿且无在途即 prune、`clearDraftTextIfUnchanged`（文本+可选版本双重守卫）、`acquireSideSubmitLock`（同会话重入返回 undefined、迟到/重复 release 无效、在途保活记录）、`sideSubmitInFlight`、`subscribeDraftText`（返回退订闭包）；保留 v0.4.12 交互卡草稿函数、新增 `resetDraftStoreForTest`。`arkts_check` 0 error。
- [x] T040 [P] [US7] 新增 `entry/src/main/ets/data/SideSend.ets`：侧边发送计划（send / open-side / cancel）与会话消失判定
  - 实现纪要：移植 `side-send.ts`：`SideChatLike`/`sideChatIdOf`（`??` 语义，空串不回退）、`SideSendPlan`（`kind` 具名常量 new/ask/loading/gone + chatId）、`sideSendPlan`、`SideChatGoneInput`/`sideChatGone`（列表有→false、见过→true、全量 `sideChats[botId]` 记录不含→true、否则 loading）。`arkts_check` 0 error。
- [x] T041 [US7] 接线 `entry/src/main/ets/pages/ChatPage.ets`：提交锁（同一会话仅一个在途）、侧边与主会话草稿隔离、成功后清对应草稿
  - 实现纪要：`Composer` 改为草稿 store 驱动（`bindDraft`/订阅/`changeText` 写穿/`@Monitor('chatKey')` 换键）；`onSlashAction` 改 `Promise<void>`，`/side` 用 `acquireSideSubmitLock(chatKey)` 跨异步持锁，成功后经 `reconcileSubmittedSlashDraft` 仅内容未变才清；`ChatPage.onSlashAction` 改 async 并 await `runSideQuestion`；`SidePage` 接入同一 store（键 `side:<botId>:<chatId|new>` 按旁聊隔离）、`sideSendPlan` 分派 new/ask/loading/gone、`sideChatGone` 依据 `seenIds` 判定已关闭并保留草稿。`devecocli build` BUILD SUCCESSFUL。
- [x] T042 [US7] 新增 `entry/src/ohosTest/ets/test/DraftSideSendParity.test.ets` 并注册：版本、锁、隔离、清理四组真值表
  - 实现纪要：新增 `tools/parity/gen-draft-side-send-parity.mjs` 直跑上游两文件，产出 `draft-side-send-parity.json` + `DraftSideSendParityData.ets`（8 草稿步骤用例 / 6 发送计划 / 8 消失判定）；测试按生成顺序重放（全局版本计数对齐）另有 chatKey 隔离独立断言；已在 `List.test.ets` 注册。`devecocli build --modules entry@ohosTest` BUILD SUCCESSFUL。

---

## Phase 10: User Story 8 - 后台提醒与通知设置（Priority: P3）

- [x] T043 [US8] 改造 `entry/src/main/ets/services/NoticeCenter.ets`：通知与实况共用同一状态归约（避免双源、避免重复刷新），后台路径遵循 800ms 节流
  - 实现纪要：`data/LiveActivity.ets` 新增共享常量 `LIVE_DEBOUNCE_MS=800` / `LIVE_MIN_INTERVAL_MS=1000` 与纯函数 `liveRefreshDelay(elapsed,min,debounce)`；`BackgroundPolicy.requestLiveRefresh` 改用它（唯一时间判定来源）并改为私构造注册 `NoticeCenter.setLiveHooks(refresh,clear)`；`NoticeCenter` 不再自行归约：`setPref(enabled/liveActivity/preview)` 变化时请求刷新（走 800ms 去抖）或关闭即清除，`stop()` 也清实况。`devecocli build` BUILD SUCCESSFUL。
- [x] T044 [US8] 改造 `entry/src/main/ets/pages/settings/NoticeSettingsPage.ets`：设置项文案与开关语义对齐上游（zh 逐字、en 同上游），保留既有权限提示
  - 实现纪要：实际文件在 `entry/src/main/ets/pages/NoticeSettingsPage.ets`；新增 `tr(zh,en)`（按 `AppState.lang`）；分段/行文案改为上游键值：系统权限 / 提醒类型 / 等你处理 / 回复与任务完成 / 群聊消息 / 显示消息预览 / 应用内横幅 / 静默规则；新增「实时活动」开关（`liveActivity`，打开时顺带打开总开关，总开关关闭时禁用）；权限值改「已允许 / 关闭 / 未申请」；保留权限降级提示与投递计数。
- [x] T045 [P] [US8] 新增 `entry/src/ohosTest/ets/test/NoticeLiveParity.test.ets`：节流窗口、通知抑制（当前会话）、关闭总开关 → 不产生实况的真值表
  - 实现纪要：新增 `tools/parity/gen-notice-live-parity.mjs` 直跑上游 `live-activity.ts`（8 场景）+ 静态取 `BG_LIVE_DEBOUNCE_MS=800`（6 节流窗口），产出 `notice-live-parity.json` + `NoticeLiveParityData.ets`；测试断言 800/1000 常量、6 组延迟、8 组 active/enabled/settleDelay（含前台同会话抑制、别的会话照常、后台同会话结算、总开关关闭）、总开关独立断言；已注册。`devecocli build --modules entry@ohosTest` BUILD SUCCESSFUL。

---

## Phase 11: User Story 9 - 版本号对齐（Priority: P3）

- [x] T046 [US9] 修改 `AppScope/app.json5`：`versionName 0.4.14` / `versionCode 401499` / `buildVersion 0.4.14`，并更新注释中的口径说明
  - 实现纪要：三处版本字段改 0.4.14 / 401499；注释更新为「v0.4.12/v0.4.13 未重打手机 APK（v0.4.13 为桌面端版本），v0.4.14 命中 95 个手机相关文件才重打」，仍指向 04 §D-085 的 APK 构建点判定。
- [x] T047 [US9] 收口 `docs/migration/00-current-state.md`（水位：文件数/行数/单测数/路由数/版本）与 `docs/migration/sync-baseline.json`（`rnCommit 473d9381a` / `rnTag v0.4.14` / `appVersion 0.4.14` / `appVersionCode 401499` / notes 写明 APK 构建点判定）
  - 实现纪要：00 §1 水位实测 140 个 `.ets` / 64160 行、路由 28、单测 160（21 套件）、版本 0.4.14/401499；§5 期望末行同步 160。`sync-baseline.json` 写 `rnCommit 473d9381a…` / `rnCommitDate 2026-12-19` / `rnTag v0.4.14` / `rnFileCount 212` / `demoEtsCount 140` / `demoEtsLines 64160` / `testCaseCount 160` / `appVersion 0.4.14` / `appVersionCode 401499`，notes 写明 APK 构建点判定与 v0.4.13 桌面端说明。

---

## Phase 12: Polish & Cross-Cutting Concerns

- [x] T048 [P] 文案补齐：新增用户可见字符串以「Node 直跑上游 `ui/i18n.ts`（zh/en）」的实际渲染值写入词表；核对 `data/FailureCopy.ets`、`view/ModelMenu.ets`、`view/Composer.ets`、`pages/settings/NoticeSettingsPage.ets`
  - 实现纪要：用 `importUpstream` 直跑上游 `ui/i18n.ts` 打印 50+ 键的 zh/en 实际值核对：`FailureCopy`/`ModelMenu`/`Composer` 现有中文与上游一致（无改动）；修正 `NoticeSettingsPage` 权限值 `Off`→zh「关」（非「关闭」）；`SidePage` 三处对齐上游 zh：`Side chat`→「侧边对话」、`New side chat`→「新的旁聊」、`Ask about the work so far`→「问问目前做到哪了」；通知设置新增文案统一走 `tr(zh,en)`。
- [x] T049 [P] 残留清理：扫描未使用 import / 死导出 / 死文件（含改造后失效的旧同步路径），沿 `04-divergence-log.md` D-041 的审计方式
  - 实现纪要：脚本扫描主模块全部 import/导出；删除零引用项：`Permissions` 的 `LOCAL_AGENT_ENDPOINTS`/`isLocalAgentEndpoint`/`canReadLocalAgents`、`ComposerPicker` 的 `ComposerPickerResult`/`pickerFor`、`LiveActivity` 的 `primaryTracked`/`snapshotActive`/`lastStepOf`/私有 `lastString`；删除未使用 import（`ModelPicker:EffortChoice`、`SignalDot:FontSize/Space`、`deepview/Views:REMOVED_*`）。路由 `@Builder`（router_map 字符串引用）与单测专用导出保留；历史死导出另立批次，详见 D-099。build 两模块均 SUCCESS。
- [x] T050 台账收口：`docs/migration/04-divergence-log.md` 追加本轮 D 条目（实况映射、同步代际、模型菜单、只读保护、语言范围、性能路径），`05-feature-parity.md` 状态与证据更新
  - 实现纪要：04 追加 D-096（草稿 store 驱动与 `/side` 跨异步锁）、D-097（通知与实况共用归约、800ms+1s）、D-098（通知设置页平台专属行与实时活动映射）、D-099（T049 清理清单）；05 §J 的 J-02~J-09 由 ⬜ 全部改为 ✅ 并补任务号/对拍数/残余缺口。
- [x] T051 全量 `arkts_check`（fix 模式）修复至 0 error；构建弃用告警保持为 0
  - 实现纪要：`arkts_check`（fix）对 `entry/src/main/ets` + `entry/src/ohosTest/ets` 0 error；`devecocli build` 与 `--modules entry@ohosTest` 均 BUILD SUCCESSFUL；主模块告警仅既有 ImageSave/FileFetcher 异常提示与 TextAreaController 能力提示，无 px2vp/animateTo/getContext/AlertDialog/ActionSheet/getStringSync 弃用告警（ohosTest 的 `Parity.test` 仍有既存 `getContext` 提示，非本轮引入）。
- [x] T052 [P] 新增真机验证清单 `docs/migration/07-device-checklist-v0.4.14.md`（实况四态、@/指令、模型菜单、只读保护、失败恢复、侧边发送、同步场景、长历史性能）
  - 实现纪要：按 `06-device-checklist-v0.4.12.md` 格式新增：A 实况（四态/15s/单实况/降级）、B `@`/指令、C 模型菜单、D 只读、E 失败恢复、F 侧边发送与草稿（含消失/loading）、G 同步（切聊/断线/重启/并发）、H 长历史（1 万条）、I 通知设置、J 版本、K 回归；含优先级、`［需电脑端/锁屏/1 万条/外网］` 标注与走查记录表；版本 0.4.14/401499、单测 160。

---

## Phase 13: Verification

<!-- verification_scope: build+ui -->

- [x] T053 构建工程并修复全部编译错误（`devecocli build`，修复→重建循环至 BUILD SUCCESSFUL）
  - 实现纪要：`devecocli build` BUILD SUCCESSFUL。
- [x] T054 构建测试模块（`devecocli build --modules entry@ohosTest`）并确保通过
  - 实现纪要：`devecocli build --modules entry@ohosTest` BUILD SUCCESSFUL。
- [x] T055 部署到设备/模拟器（`devecocli run --skip-build`，Smoke PASS）
  - 实现纪要：Mate 90 Pro 模拟器（127.0.0.1:6555）部署并启动，Smoke PASS；多次覆盖安装/重启均成功。
- [x] T056 运行 ohosTest 全量单测（`aa test`，期望 Failure 0 / Error 0，含本轮新增 7 个套件）
  - 实现纪要：首轮 160 用例 1 Failure（`DraftSideSendParity.sideChatGoneTruthTable`），根因为 `sideChatGone`
    在全量状态缺该 bot 列表时误判「未消失」；修 `data/SideSend.ets`（见 D-100）后重建重装，
    重跑 Tests run 160 / Failure 0 / Error 0。
- [x] T057 逐用户故事 UI 验证：实况四态与 15s 消失、@/指令面板、模型菜单分组与搜索、只读置灰、失败卡片动作、侧边发送锁、切聊/断线/重启同步、长历史加载与尾部可见
  - 实现纪要：US1 实况创建成功（修 401 参数，见 D-101），通知中心显示 Bot 名 + 阶段；锁屏四态/15s 由模拟器不支持锁屏，逻辑由 `LiveActivityParity`/`NoticeLiveParity` 覆盖。US2 `@` 弹提及候选、「/」四条指令面板（英文说明为上游 `t()` 回退 key，1:1）。US3 模型菜单分组展开、当前模型 ✓、搜索过滤（空态「没有模型」）、本地 Agent 空态「没有找到 Agent CLI」。US5 切会话后消息完整不重复。US8 通知设置文案齐备（系统权限/提醒类型/实时活动）。US9 装机 0.4.14/401499、应用内「应用更新 v0.4.14」。US4 只读置灰、US6 失败卡片动作需主机只读态/可注入失败，当前可写主机无法在 UI 层稳定构造，由 `PermissionGuardParity`/`FailureCopyParity` 覆盖。

---

## Dependencies & Execution Order

### Phase Dependencies

- Setup（T001~T003）必须先完成：台账先行，后续所有实现以台账为准。
- Foundational（T004~T008）阻塞全部用户故事：能力门、端点、模型层、hello 读取、对拍脚手架。
- 用户故事（Phase 3~11）在 Foundational 之后可并行，但**共享文件需串行**：
  `pages/ChatPage.ets`（US1/US2/US5/US6/US7）、`view/MgmtUI.ets`（US3/US4）。
- Polish（Phase 12）依赖全部故事完成；Verification（Phase 13）必须最后。

### User Story Dependencies

- US1 实况：仅依赖 Foundational。可与任何故事并行。
- US2 @/指令：依赖 Foundational。与 US1 的文件重叠仅 `ChatPage.ets` 的接线区。
- US5 同步：依赖 T007（hello 读取）。触及 `TeamStore`，应在 US1/US2 的 ChatPage 接线之后合并，减少冲突。
- US3 模型菜单：依赖 T004~T006（能力门 + 端点）。
- US4 只读保护：独立，可与 US3 并行（`MgmtUI` 与 `ModelMenu` 文件不同，但 `MgmtUI` 改动需先落地）。
- US6 失败恢复：依赖 Foundational，与 US2/US5 的 ChatPage 改动串行。
- US7 草稿/侧边：依赖 Foundational，与 US6 的 ChatPage 改动串行。
- US8 后台：依赖 US1 的归约（共用逻辑）。
- US9 版本：最后收口。

### Within Each User Story

- 先「对拍期望值生成器」→ 再「纯逻辑模块」→ 再「视图/接线」→ 最后「对拍用例 + 注册」。
- 每个故事完成后单独编译一次，防止偏差累积。

## 📊 Dependency Graph

```mermaid
graph TD
  T001 --> T002 --> T003
  T004 --> T005 --> T006
  T006 --> T026
  T007 --> T021
  T008 --> T009 & T015 & T020 & T025 & T034
  T009 --> T014
  T010 --> T011 --> T012 --> T013 --> T014
  T015 --> T019
  T016 --> T017 --> T018 --> T019
  T020 --> T024
  T021 --> T022 --> T023 --> T024
  T025 --> T029
  T026 --> T027 --> T028 --> T029
  T030 --> T031 --> T032 --> T033
  T034 --> T038
  T035 --> T036 --> T037 --> T038
  T039 --> T041 --> T042
  T040 --> T041
  T043 --> T045
  T044 --> T045
  T046 --> T047
  T048 & T049 & T050 --> T051 --> T052
  T051 --> T053 --> T054 --> T055 --> T056 --> T057
```

## ⚡ Parallel Execution Guide

| Phase | Tasks | Required Files | Execution Notes |
|---|---|---|---|
| Setup | T001→T002→T003 | `docs/migration/05`, `03` | 台账先行，顺序执行 |
| Foundational | T004→T005→T006；T007；T008[P] | `common/Permissions.ets`、`data/api/TeamApi.ets`、`data/Models.ets`、`tools/parity/` | T007 与 T004~T006 可并行；T008 独立 |
| US1 实况 | T009[P] 可与 T010 并行；T010→T011→T012→T013→T014 | `data/LiveActivity.ets`、`services/LiveView.ets`、`services/BackgroundPolicy.ets`、`pages/ChatPage.ets`、`ohosTest/.../LiveActivityParity.test.ets` | 归约先于封装；UI 最后接线 |
| US2 @/指令 | T015[P]；T016→T017→T018→T019 | `data/ComposerPicker.ets`、`view/Composer.ets`、`pages/ChatPage.ets` | 与 US1 并行安全（文件不重叠，除 ChatPage 接线需顺序） |
| US5 同步 | T020[P]；T021→T022→T023→T024 | `data/TeamStore.ets`、`data/Connection.ets`、`pages/ChatPage.ets` | 与 US1/US2 的 ChatPage 改动需串行合并 |
| US3 模型 | T025[P]；T026→T027→T028→T029 | `data/ModelPicker.ets`、`view/ModelMenu.ets` | 依赖 T004~T006 的能力门与端点 |
| US4 只读 | T030→T031→T032；T033[P] | `view/MgmtUI.ets`、`pages/mgmt/GroupSettingsPage.ets` | T033 独立 |
| US6 失败 | T034[P]；T035→T036→T037→T038 | `data/FailureCopy.ets`、`view/ChatItems.ets` | 与 US2/US5 的 ChatPage 改动串行 |
| US7 草稿 | T039；T040[P]；T041→T042 | `data/DraftState.ets`、`data/SideSend.ets` | T040 可与 T039 并行 |
| US8 后台 | T043→T045；T044→T045；T045[P] | `services/NoticeCenter.ets`、`pages/settings/NoticeSettingsPage.ets` | T043/T044 改不同文件可并行 |
| US9 版本 | T046→T047 | `AppScope/app.json5`、`docs/migration/00`、`sync-baseline.json` | 全部实现后收口 |
| Polish | T048[P]、T049[P]、T050、T052[P] → T051 | 多处 | T051 必须最后（全量静态检查） |
| Verification | T053→T054→T055→T056→T057 | 构建产物、设备 | 顺序执行 |

## Parallel Example: User Story 1

```text
# US1 内部可并行的两条线（改不同文件）：
T009  生成对拍期望值（tools/parity/gen-live-activity-parity.mjs）
T010  归约纯逻辑（entry/src/main/ets/data/LiveActivity.ets）

# 完成后串行：
T011 → T012 → T013 → T014
```

## Implementation Strategy

### MVP First (User Story 1 Only)

T001~T003（台账）→ T004~T008（地基）→ T009~T014（实况）即可产出可感知 MVP：锁屏能看到 Bot 状态。

### Incremental Delivery

1. **P1 三件套**：US1 实况 → US2 @/指令 → US5 同步可靠性（这三项构成「能用且不丢消息」的底线）
2. **P2**：US3 模型菜单 → US4 只读保护 → US6 失败恢复 → US7 草稿/侧边
3. **P3**：US8 后台节流与设置文案 → US9 版本收口
4. **Polish + Verification**：文案/清理/静态检查 → 构建/部署/单测/UI 逐故事验证

### Parallel Team Strategy

- 纯逻辑模块（LiveActivity / ComposerPicker / ModelPicker / FailureCopy / DraftState+SideSend）彼此独立，可并行开发 + 各自对拍；
- 共享文件 `pages/ChatPage.ets`、`view/MgmtUI.ets` 的改动必须串行，由同一执行者收口以免冲突；
- 台账（docs）与代码并行，但每个故事完成后必须即时登记 D 条目。

## Notes

- 上游仅 `link/README.md` 变更，**协议层不需要改动**；如实现中发现确需协议调整，先停下登记到 04 台账再决定。
- 实况能力不可用时按 plan D1 **静默降级**；危险确认在只读切换时按 plan D6 **仅失效不关窗**。
- 每个用户的验证脚本（T009/T015/T020/T025/T034/T042/T045）的期望值必须由 **Node 直跑上游源码** 生成，禁止手写。
- 每个故事完成后编译一次（`devecocli build`）防止偏差累积；最终 T053 再做全量洁净构建。
