# Tasks: DS-Bot 鸿蒙端同步 v0.4.12（1:1 复刻安卓 v0.4.7 → v0.4.12 delta）

**Input**: Design documents from `spec/dsbot-sync-0.4.12/`
**Prerequisites**: plan.md（必需，已通过）、spec.md（必需，已通过）
**验证范围**: build-only（用户已选定：只运行验证——构建+部署；不跑逐项 UI 验证）

**测试**: spec FR-18 明确要求对拍单测——各 story 含 ohosTest 用例任务，期望值由 Node 直接跑 RN `v0.4.12` 源码生成（D-017 机制延续）。

**组织**: 按 User Story 分组（spec.md US1~US13）。执行顺序按「依赖 + 优先级」排列：US5（link 协议）最先，其后 P1 链路 story，P2 story 可并行。

## Format: `[ID] [P?] [Story] Description`

- **[P]**: 可并行（不同文件、无未完成依赖）
- **[Story]**: 所属 User Story
- 所有行为契约以 RN `v0.4.12`（原仓 `E:/ai/ds-bot/DS-Bot`，tag `v0.4.12`）源码为权威；鸿蒙工程根 `E:/ai/DS_Bot`。

## Path Conventions

- 鸿蒙工程（实现目标）：`E:/ai/DS_Bot/`，源码在 `entry/src/main/ets/`（下文简写相对该根），单测在 `entry/src/ohosTest/ets/test/`，资源在 `entry/src/main/resources/`
- 原始安卓仓（契约权威，只读）：`E:/ai/ds-bot/DS-Bot/`，mobile 端在 `mobile/src/`，协议层在 `link/src/`
- 迁移台账：`E:/ai/DS_Bot/docs/migration/`（00/03/04/05 四文档 + sync-baseline）
- 本特性 SDD artifacts：`E:/ai/DS_Bot/spec/dsbot-sync-0.4.12/`

---

## Phase 1: Setup（基线锁定）

- [x] T001 锁基线：核验原仓 `E:/ai/ds-bot/DS-Bot` HEAD == `f45bf59c9`（tag `v0.4.12`）且工作区干净，把新旧基线（v0.4.7 `75ad7f7bd` → v0.4.12 `f45bf59c9`）与 diff 统计追加到 `docs/migration/05-feature-parity.md` §1 基线历史

## Phase 2: Foundational（台账先行——阻塞所有实现）

> 按 `05-feature-parity.md` §6 同步流程：先改 05，再改 03，然后才动代码。

- [x] T002 更新 `docs/migration/05-feature-parity.md`：按 9 个功能域登记 v0.4.8~v0.4.12 新增/变更功能行（未实现标 ⬜，安卓引入版本标 0.4.8~0.4.12；含 Cloud 登录、附件上传、拖拽排序、Deep View 0.4.0、多主题、更新通道、NeedsYou 扩展、Pair 收敛）
- [x] T003 更新 `docs/migration/03-contract-map.md`：登记新端点（`stage-upload-start/chunk/finish/abort`、relay `/v1/auth-info`）、新深链（`dsbot://auth/callback`）、新 link 模块（direct-host、upgrade-reject、socket-close）、二进制 RPC 帧与新迁移单元（RN 源 → 鸿蒙目标文件映射）

**Checkpoint**: 台账就绪，实现可开始。

---

## Phase 3: User Story 5 - link 协议层同步 (Priority: P1) 🎯 地基

**Goal**: 鸿蒙 `link/` 与 `link/src` v0.4.12 逐文件对齐（含 JWT、直连、升级拒绝、关闭码归一化、重连语义），为所有联网 story 打底。
**Independent Test**: 与真实 v0.4.12 电脑端配对稳定在线；upgrade-reject/帧序列对拍单测全绿。

- [x] T004 [US5] `entry/src/main/ets/link/Frames.ets` 对齐 `link/src/frames.ts` v0.4.12（帧大小上限、计数器、JWT 控制帧、base64url 密文不变式）
- [x] T005 [P] [US5] `entry/src/main/ets/link/Noise.ets` 对齐 `link/src/noise.ts`（IK 握手参数微调，prologue `DS-BOT-LINK\0v=1\0connection=…` 不变式保持）——错误码改 `PEER_IDENTITY_MISMATCH`；nodeCrypto 加速层不移植（D-046）
- [x] T006 [P] [US5] `entry/src/main/ets/link/Transport.ets` 并入 `link/src/socket-close.ts` 关闭码归一化语义（半开检测）——实改为 `RemoteTransport.supportsBinary?()`（transport.ts v0.4.12 唯一 diff）；socket-close 是 desktop/服务端模块，半开检测由 RelayTransport watchdog 承担（D-045）
- [x] T007 [P] [US5] 新建 `entry/src/main/ets/link/UpgradeReject.ets` ← `link/src/upgrade-reject.ts`（主机过旧/协议升级被拒的判定与可读错误，禁止静默重试）——**不移植**：引用图证实仅服务端（gateway/server/direct-host）使用，RN mobile 无此模块（D-045）
- [x] T008 [US5] `entry/src/main/ets/link/RpcClient.ets` 与 `entry/src/main/ets/link/SecureTransport.ets` 对齐 `link/src/rpc-client.ts` / `secure-transport.ts` 变更（rpcBinary/supportsBinary/decodeMessageWithBinary、hello features 校验 ≤16 项 1..32 字符、connect 默认发 `binary-rpc`）
- [x] T009 [US5] `entry/src/main/ets/link/RelayTransport.ets` 对齐 `link/src/relay-transport.ts`（JWT 白名单 `canSendCloudTokenToRelay`/`isOfficialRelayUrl` 语义、探活与重试节奏、`/v1/link` 路径处理）——已对齐 accountToken/getAccountToken 预取（abortPreConnect/connectGen/connecting）、二进制 relay（connectionIdBytes/Hex、counter 校验、DSBB 帧）、watchdog suspend-grace（wakeGapMs/suspendJumpMs/stalledWhileProbing/半程补 ping）、onclose 内联清理+必发 close、close() bump connectGen；JWT 白名单函数本体按 RN 架构落 `data/Connection.ets`+`data/CloudAuth.ets`（T011），`/v1/link` 路径判定在 `Frames.ets` LINK_PATH + Connection validServer
- [x] T010 [US5] 新建 `entry/src/main/ets/link/DirectHost.ets` ← `link/src/direct-host.ts`（1025 行直连握手、Relay 回退）——**不移植**：desktop 专用直连主机（仅 `link/src/node.ts` 引用），RN mobile 不含此模块（D-045）
- [x] T011 [US5] `entry/src/main/ets/data/Connection.ets` 对齐 `mobile/src/connection.ts` + `link/src/host.ts` 重连语义（握手期 close 时 settle connect 并触发配对 onDisconnected、唤醒后有界拨号、流式 subscribe-before-snapshot、终端拒绝停止全部重连）——已实现：openLink 第四参 OpenLinkOptions{signal?,handshakeTimeoutMs?}、LinkAbortSignal（link/Abort.ets，RpcClient rpc/rpcBinary 的 per-call signal 一并接入）、CloudAuth 接缝（canSendCloudTokenToRelay→loadCloudSession→resolveRelayTokenIssuer→getCloudAccessToken、ACCOUNT_AUTH_EXPIRED forceRefresh 重试、isAccountAuthError→invalidateRelayAuthInfo）、validServer 改 URL 解析、移除 bot.hello 探测、callBot/callBotBinary(新)/callBotState 传播 error.details（ApiError.details）、watchdogSilenceMs=30000/probeTimeoutMs=15000、TeamStore 重连不再传 ''；重连/watchdog 语义在 RelayTransport（T009）与 TeamStore 既有逻辑承担；`data/CloudAuth.ets` 新建（纯 URL 白名单 + 签出态桩，T034 替换桩体）
- [x] T012 [P] [US5] `entry/src/main/ets/data/Pairing.ets` 对齐 `link/src/pairing.ts`（±11 微调）——核对结论：pairing.ts v0.4.12 的 diff 全在 HandshakeHello codec（features 校验）与 BINARY_RPC_FEATURE，已并入 T008 `SecureTransport.ets`；`data/Pairing.ets`（parsePairingUri）无对应变更，无代码改动
- [x] T013 [US5] `entry/src/ohosTest/ets/test/` 新增 link 对拍用例：upgrade-reject 判定、关闭码归一化、JWT 白名单（期望值由 Node 跑 RN/`link/test` 向量生成）——已落 `LinkParity.test.ets`（DSBB 二进制消息/二进制 relay 帧/UUID↔字节/能力协商/hello codec 校验/cloud-auth URL 白名单真值表，期望值 Node 24 直跑 frames.ts + 剥离 import 的 pairing.ts/cloud-auth-core.ts 生成，`gen-link-parity.mjs`）；对拍**修正一处真 bug**：acceptNegotiatedCapabilities 原为静默跳过非字符串项，RN 是 every() 全有或全无 → 已改 `link/Frames.ets`；upgrade-reject/关闭码归一化按 D-045 不适用（服务端模块）

**Checkpoint**: 协议层就绪，联网 story 可开始。

---

## Phase 4: User Story 1 - 聊天发送可靠性 (Priority: P1) 🎯 MVP

**Goal**: outbox 队列、一次一条气泡、断线排队可见、恢复补发对账、草稿持久化、流式重连续传、ActionRow 空闲收起。
**Independent Test**: 断网发送→恢复不丢不重；草稿跨页/重启保留；流式断连续传。

- [x] T014 [US1] `entry/src/main/ets/data/Pending.ets` 扩展 ← `mobile/src/nav/pending.ts` v0.4.12（+255：待发队列、排队可见、恢复按序补发、requestId 对账去重、失败重试、pending.test 语义全覆盖）——描述里「待发队列/outbox」是规划期误标（outbox 语义在 T019/T032），实际 diff 是 **Inbox PendingItem 扩展**：PendingItem 新增 at/taskId/surface/inboxOnly；pendingItemsOf 语义改为 `team.inbox !== undefined` → fromInbox（哪怕空列表）、否则 fromTeam（老 host 自拼，顺序 questions→approvals→secrets→connectors→mail→computer asks/holds→browser holds→views→blocked→learning）；群内密钥 #2925（secretRequestOf/isInboxOnlySecret，不路由进聊天）；chatFocusKeyOf 新格式 `question:{sess}:{ref}`/`computer-ask:{ref}` 等，chatTargetOf 返回 `| undefined`（inboxOnly 不路由）；inboxSummary 1:1（zh 词典有 zh 用 zh，无词条按 RN t() 回退英文——此前手译中文是未登记偏差，本轮修正）；新增 UnreadReply/inboxUnreadRepliesOf、formatInboxBadge/formatInboxElapsed、inboxSourcesOf/filterInboxItems、questionsForChat/viewsForChat/computerAsksForChat、hasUnreadBotReply、botHasPending/roomHasPending；Models.ets：BotBlocked/SecretRequest + roomId?/sessionId?、BrowserHold + id；Parse.ets：对应解析扩展。哨兵：可选字符串 '' 代 undefined、status/at 用 0。arkts_check 全 93 文件 0 错误。对拍用例在 T020
- [x] T015 [P] [US1] 新建 `entry/src/main/ets/data/StreamingStore.ets` ← `mobile/src/screens/chat/streaming-store.ts`（进行中流的会话/游标/分片状态，重连续传不重头）——双通道 store（text/active 独立订阅）逐行对齐：feed('hello') 全清、'stream' 按 attemptId 追加（首片前清旧 attempt）、text join('\n\n')、text 变空不通知 textListeners、active 只在 空↔非空 翻转时通知、setActive(true) 连带通知 text。模块级 streamingStoreFor(sessionId) 惰性建 + feedStreamingStores(event, data) 总入口；ArkTS 适配：新增 streamingFrameOf 把原始 Object 载荷解析成 StreamingFrame（RN 在 Chat.tsx 里 `data as {...}` 断言，ArkTS 禁 as-断言裸对象，登记 04 待收 D-047 批次）
- [x] T016 [P] [US1] 新建 `entry/src/main/ets/data/TailModel.ets` ← `mobile/src/screens/chat/tail-model.ts`（聊天尾部合并模型：进行中/待发/失败）——TailInput 13 分支 → 单个 TailCard 类 + kind 判别（ArkTS 禁 union，DockEntry 同款手法）；buildTailCards 顺序与去重 1:1（blocked→secret→approval→mail→hold→ask→browser→question→view→view-jump→outbox seam→stream seam）；buildChatRows\<T\>/ChatRow\<T\>/MessageRowInput\<T\>（泛型显式参数）；emptyOf/tailScrollDecision/ScrollDecision、InlineFocusEntry/FocusRow/FocusTarget/resolveFocusTarget（含 legacy `^(question|view)::(.+)$`）/FocusRecord/focusSettled。questions/views/computerAsks 复用 Pending.ets 的 ChatQuestion/ChatViewEntry/ChatComputerAsk（名义类型下合并且 RN 结构相同）；handoffBotId '' 回退 sessionId 首段；view vid = id||callId
- [x] T017 [P] [US1] 新建 `entry/src/main/ets/data/DraftState.ets` ← `mobile/src/screens/chat/draft-state.ts`（按会话存取草稿、清空时机与 RN 一致）——纯函数 draftUnder/clearDrafts/keepDrafts 逐行对齐（clearDrafts 对 undefined drafts/prefix no-op；keepDrafts 只删 kind 前缀下不在 waiting 里的键）。ArkUI 适配（文件头注明）：无 React Context/hook，ChatPage 持普通 Map\<string, Object\>，卡片自持 @Local 渲染态并手动镜像 drafts.set，语义 = usePersistentState「读初值→写穿」；禁 type 别名故 Drafts 不做 alias
- [x] T018 [P] [US1] 新建 `entry/src/main/ets/view/ActionRow.ets` ← `mobile/src/screens/chat/action-row.tsx`（待操作才挂载，空闲不残留空白）——Row 高 36/左右 margin 12、Avatar 28 + rowPreview 文本（fontSize 14/lineHeight 20）marginLeft 8 flexGrow 1 maxLines 1 + '…' 后缀；shimmer 常量与 initialShimmerOpacity(reduced, active) 原值导出（SHIMMER_MIN 0.35/MAX 1/STATIC 1/PHASE_MS 900），循环用 UIContext.animateTo(iterations:-1, PlayMode.Alternate) 近似 RN Animated.loop(sequence(up,down))（Linear 代 RN 默认 easing，登记 04 待收批次）；@Monitor('active') 重启/停闪对齐 useEffect 依赖；containerOpacity(@Param number) 代 RN Animated.Value 由 ChatPage 驱动；hitTest active→Transparent(≈box-none)/false→None；头像 live-mark/ring/badge 属 03 台账 L3-24 已登记层级，state 参数保留接口。arkts_check 4 新文件 0 错误
- [x] T019 [US1] `entry/src/main/ets/pages/ChatPage.ets` 按 `mobile/src/screens/Chat.tsx` v0.4.12 接线：outbox 发送路径（一次一条气泡语义）、流式恢复、settled 对账、重放过滤——数据层新建 `data/Outbox.ets`（rows.ts 纯逻辑 + chat-cache roomHeadPart + 模块级 outbox store：keysOf/pageWindowOf/sendBaseline/reconcileOutbox/OutboxHistory 漏页扫描/nextLocalId）、`data/Activity.ets`（activity.ts 稳定化纯逻辑：resolveActivityTransition 等）、`data/WorkMarks.ets`（mark-state.ts + phrases.ts 工作短语：ownWorkOf/workPhrase/workMarkState/runningActivityOf）；ChatPage 重写（1772 行）：startChat 全量重置 + 15s poll 链、refresh(generation/reading/again) + keepSame 行键合并 + checkOutboxHistory + syncPending（visiblePending 同口径只对账最新页）+ keepChatDrafts、older/pageItems 分离（refresh 不冲已加载更早页，与 RN older 数组同构）、send/deliver/retry/agentSession（requestId=localId 幂等、attempt 基线仅首试、confirmedAfter=lastRead 读戳、failed 经 cloneChatItem 翻转、user 回声 outbox 非空不 append 防双行）、onFeedEvent（feedStreamingStores 全事件先喂 + room/message 处理；revision/live 直接 return——考证 RN Chat.tsx:558-582 同口径，1:1 非偏差，见 D-053）、@Computed computedActivityTarget/chatCardsSig/isOnline + @Monitor 盯 @Trace store.team（ActivityStabilizer sig 门控、卡片草稿清理、online 翻转立即补读 RN:544-548）、ensureStreamStore 流式换绑、reader/headerBar/ChatPage 路由壳保留；Models/Parse/ChatApi/TeamStore 扩展（cursor 原样 Object + null 折叠 undefined、ChatItem localId/via/callId/turn、sendText/sendAgentText 带 requestId、createAgentSession）。arkts_check 全 100 文件 0 错误。适配登记 04 台账 D-047~D-053；03 台账 v4.1 回写（L1-03/04/05/10/19/27/28/29/32、L3-28/31）；05 台账 B-06/B-07/B-10/B-12/B-18~B-23/D-05/D-09 状态更新。对拍用例在 T020
- [x] T020 [US1] `entry/src/ohosTest/ets/test/` 新增对拍用例：pending/outbox 状态机、draft 恢复、tail-model 合并（期望值 Node 跑 RN 生成）——新建 `US1Parity.test.ets`（1418 行，15 个 it）+ `List.test.ets` 注册第 6 套件；生成器 `tmp/gen-us1-parity.mjs`（rows/tail-model/pending/chat-cache 零剥离直跑、draft-state 剥 hook、setLang('zh')）→ `tmp/us1-parity.json` 唯一嵌入源。覆盖：keysOf 行键、roomHeadPart（3 JSON 向量 + 5 个 undefined 补测——JSON.stringify 丢 undefined，RN chat-cache.ts:12-19 考证 string/undefined/noPart/badPart/array 游标两侧均 undefined）、outboxWindow、sendBaseline、reconcileOutbox 15 场景、OutboxHistory 6 调用 + 探针对账（async it + load 闭包）、draft-state 7 例、buildTailCards 14 卡序、buildChatRows 6+3、emptyOf/tailScrollDecision/resolveFocusTarget/focusSettled、pendingItemsOf（fromTeam 17 行/fromInbox 24 行）、chatFocusKeyOf 17 向量/chatTargetOf 4 例、徽标/时长/来源/过滤、questions/views/computerAsks 聚合。**对拍暴露并修正**：InboxItem.count/limit 改可选（count=0 是真值）；OutboxHistory.check missed 窗口补 `beforeSeq = window.beforeSeq`（RN spread 语义）；inboxSummary ~14 处 zh 文案对齐 RN zh 实际渲染。已知等价差异记录在测试头注释不入断言。arkts_check 6 改动文件 0 错误

**Checkpoint**: 消息收发主链路 1:1 可用。

---

## Phase 5: User Story 2 - 聊天待发卡片重构 (Priority: P1)

**Goal**: dock → pending-cards/activity/rows 新结构；敏感内容擦除。
**Independent Test**: 审批/问询卡按 RN 新结构渲染；sensitive-wipe 对拍通过。

- [x] T021 [P] [US2] 新建 `entry/src/main/ets/data/SensitiveWipe.ets` ← `mobile/src/screens/chat/sensitive-wipe.ts`（含 sensitive-wipe.test 语义）——SensitiveWipeRegistry 类：register 返回反注册（Set 删除）、wipeAll 快照遍历（擦除中反注册安全）+ 单卡回调抛错不阻塞其余 + 幂等可重入 + size getter，语义与 RN 1:1（对应 sensitive-wipe.test 前两例）；React Context（Provider/useSensitiveWipe）由 ChatPage 持有实例 + 参数下发替代，退出路径接线随 T022/T023。arkts_check 0 错误。05 台账 D-08 ⬜→🟡
- [x] T022 [US2] 新建 `entry/src/main/ets/view/PendingCards.ets` ← `mobile/src/screens/chat/pending-cards.tsx`（613 行卡片区组件树，视觉与交互 1:1）。纪要：分三块写全 —— helpers（autospaced/errorCodeOf/errorMessageOf）+ 13 类 body（Question/Secret/Connector/Mail/Approval/ComputerAsk/ComputerHold/Handoff/Learning/Blocked/Btw/ViewJump）+ BtwTailCard + 组合层 PendingTailCard（13 分支 if/else，body 只出内容、DeepViewCard 出帧）。前置落 `data/LearningModel.ets`（agentEditRows/lineDiff LCS DIFF_CELLS=250000/answerKeepsCard）、`view/DeepViewCard.ets`（accentInkOf 公式 1:1、DeepViewButton/Actions/Badge/MetaChip/三变体帧）、Models.ets 补 `SecretRequest.purpose`（D-055）、Parse.ets 补 purpose 解析、UpdateApi.ets 补 `computerAppAnswer`/`computerHoldAnswer` 两端点。关键决策：① RN `Call` 抽象不移植，body 持 `@Param store` 直调（D-054）；② `canCallEndpoint` 浏览器 allowlist 原生恒真，不可答分支不可达（D-054）；③ 密码输入 `.type(InputType.Password)`（工程先例，auto-fix 曾误改 TextInputStyle 已纠正）；④ Flex 的 `alignItems`/`space` 均为 FlexOptions 构造参数（`space:{main,cross}` 走 `LengthMetrics.vp`，SidebarList 先例），无链式 alignItems/marginTop；⑤ QuestionBody 草稿键 `private key` 撞 CustomComponent 基类属性，改名 `draftKey`；⑥ LearningBody diff 为派生态，aboutToAppear + `@Monitor('proposal')` 重建，不在 build 重跑 LCS；⑦ zh 文案对拍锁定（Node 跑 RN `t()` setLang('zh') 实际输出，带参串本地 autospaced 复刻）。arkts_check 0 错误（6 文件）；devecocli build 成功（21.7s）。04 台账 D-054/D-055 已记；05 台账 D-01/D-02 证据更新（🟡，组件层全建、接线随 T023）、D-10 ⬜→🟡（帧组件已落）
- [x] T023 [US2] `entry/src/main/ets/view/ChatItems.ets` 接入 `chat/activity.ts` 活动行与 `chat/rows.ts` 行分组（184 行）→ 实际落地为 ChatPage 尾部待办全链路接线（活动行 T019 已接 ActionRow+ActivityStabilizer；rows.ts 的 keysOf/sendBaseline/reconcileOutbox T020 已移植 Outbox.ets）。纪要：分七块 —— ① 新建 `data/InlineViews.ets`（闭 05 台账 D-06）：CONTROL_TYPES 九控件、viewHasControls（chart+scatter+id 也算）、matchesPendingView/sameViewIdentity（id 优先，双有 id 不一致绝不回退 callId；「带 id」= 长度>0）、splitChatViews（inline/suppressed/tail + inlineByKey；suppressed 查 view 行或 answer.views 回执）、viewReminderLabel（zh 锁定『{bot} 等你回复：{title}』/『{bot} 等你回复』，名回退 'Bot'）、viewFocusKey；② Models.ets ChatItem 补 `pending?`/`views?`（answer 回执只留 id）+ Parse.ets 解析 + cloneChatItem 拷贝；③ Pending.ets 导出 typed `isComputerHandoff`（BrowserHold 哨兵版，注释区别 WorkMarks Object 版的 `!==undefined` 恒真缺陷）；④ ChatItems.ets ChatBubble：@Param pendingView + @Event onViewSettled，view 行三分支 —— pendingView 有 → DeepViewCard(active)+ShownViewCard(bare) 内联整卡、pending 无卡 → 空分支不渲染、其余 → 富文本气泡（settled 内联卡 D-056 不做）；⑤ ChatPage.ets 主接线：@Computed viewSplit（items+outbox 倒序 rows 喂 splitChatViews）/tailCards（TailInput 13 字段就地重算 RN L376-428 各 useMemo：blocked=directChatBlock+models ref 前缀查 providerName、computerHold=isComputerHandoff、learning=learningForChat（bot.sessionId??bot.id===sid）、approvals=sessionId∨roomId、secrets/connectorRequests/mailRequests=bot.id 过滤 status==='pending'（secrets 另限 roomId undefined，#2925）、btw=partId ''∨sid、browserHold=callId>0、jumpRows=inline rowIndex>0、botName）/inlineSig+@Monitor→dataSource.setItems 强刷（代 RN listExtraData）/tailViewsSig+@Monitor→每视图 id 只补读一次（fetchedViewIds，RN L770-781）/tailKeysSig+@Monitor→tailScrollDecision(prevTailKeys, nearEnd?0:10000, false) 新增卡才 80ms 后 scrollEdge(Bottom)/appForeground+@Monitor；五路 wipeAll（startChat 换会话重建/aboutToDisappear/onOnlineChange 掉线/onFeedEvent hello/退后台）；List 删 Dock 调用块、尾部 ForEach(PendingTailCard, indent=kind==='room', connectable=true, viewable=false) 挂流式气泡后、空态条件加 tailCards.length===0、LazyForEach 生成器下发 pendingView/onViewSettled、onScrollIndex 近底近似（last≥listChildCount()-2，代 RN offset≤80）；回调 openConnector（mail 拦截，connectors.ts:54）/openProviders（'SetProviders' new Object()）/openBotDetailsFromCard（'BotDetails' BotDetailArg）/openTopUp（Want viewData + Globals.context.startAbility，Markdown.ets openExternal 先例）/jumpToRow（剥 msg: 前缀→rowKeys.indexOf→loadingOlder 偏移→ScrollAlign.CENTER）/handleViewSettled（store.refresh()+refresh(gen)）；⑥ AppState.ets 补 @Trace appForeground、EntryAbility onForeground/onBackground 维护；⑦ 头注释补 T023 结构对照。arkts_check 0 错误（8 文件；首跑 8 错全因 ViewSplit 未导入，补 import 即清）；devecocli build 成功（17.6s）。04 台账 D-056 已记（settled 视图行内联卡不做/onScrollIndex 近底近似/jump 无重试链/SetConnectors focusId/focus 路由参数）；05 台账 D-06 ⬜→✅、D-01/D-02/D-08/D-09/D-10 证据更新（接线完成）
- [x] T024 [US2] 删除 `entry/src/main/ets/view/Dock.ets` 与 `entry/src/main/ets/view/DockCards.ets`，清理 ChatPage/路由/资源残留引用。纪要：两文件整删（Dock.ets 551 行手风琴容器 + DockCards.ets 卡片派发，均被 T022/T023 的 PendingCards/PendingTailCard 链路替代）；代码引用清零验证 —— ChatPage 的 import 与调用块已随 T023 移除，全仓 grep 仅剩历史性注释；顺手更新三处陈旧注释（TailModel.ets 的 `DockEntry 同款约定` 措辞、ShownView.ets 的 `嵌在 Dock 手风琴里用`、NeedsYouPage.ets 头部偏差说明改指 PendingTailCard + D-056）；路由表/资源/ohosTest 均无 Dock 引用（grep 验证）。devecocli build 成功（6.5s，无新告警）
- [x] T025 [US2] `entry/src/ohosTest/ets/test/` 新增对拍用例：sensitive-wipe 规则、activity 分组——新建 `US2Parity.test.ets`（4 个 it）+ `List.test.ets` 注册第 7 套件；生成器 `tmp/gen-us2-t025-parity.mjs` → `tmp/us2-t025-parity.json` 唯一嵌入源（sensitive-wipe.ts 剥 React Context/hook 尾巴直跑、activity.ts / inline-views.ts 零剥离直跑、setLang('zh') 锁定 reminder 文案）。覆盖：wipe 7 规则场景（注册计数/按序擦除/wipeAll 不清表+幂等重入/同回调 Set 去重/反注册+幂等反注册/单卡抛错不阻塞其余/擦除中反注册走快照遍历/擦除中再注册下轮生效）；activity 14 转移向量（空闲进入立即/退出宽限/空与不可见快照遇 null target no-op/同显示 no-op/同显示复活 shownAt=now/同显示换 Bot 引用立即换 entry/保持期短语挂起（同引用与同 id 新引用）/保持期满立即换/群发言人切换立即换/不可见立即换/自定义 phraseHoldMs、exitGraceMs）+ sameActivityDisplay 4 向量 + shouldShowReconnectImmediately 8 组合 + resolveHeaderBannerMode 5 分支 + 常量 5 项；inline-views 拆分（兑现 T023 在 D-06 登记的「对拍用例 T025」）：splitChatViews 8 视图向量（pending 行 inline 配对/settled view 行抑制/answer 回执抑制/双侧无 id 的 callId 配对/尾卡跨会话去重/双侧 id 不一致绝不回退 callId）+ viewReminderLabel zh 4 + viewFocusKey 3。**对拍暴露并修正**：Activity.ets 保持期分支补 RN 的 bot 引用换新（RN `{ ...current, entry: { ...current.entry, bot: target.bot } }`——同 id 新 Bot 对象到达时名字/头像保持新鲜、短语照旧；actHoldNewBotRef 向量暴露，此前我方保留旧引用）。已知等价差异记录测试头注释（null↔undefined 哨兵、no-op 原引用直返、React Context 不移植、inline-views 空串 id 哨兵、reminder zh 硬编码）。arkts_check 3 个改动 .ets 文件 0 错误；ohosTest build 成功（2.6s，无新告警）。05 台账 D-06 证据更新、D-08/D-09 🟡→✅

---

## Phase 6: User Story 3 - 附件上传管线 (Priority: P1)

**Goal**: 分块上传（新主机）+ 整段回退（旧主机）、文档 ≤20、扩展名保留、图片缓存、保存到系统相册。
**Independent Test**: 发送带附件消息全程回显正常；点开图片保存进相册；21 个文档被拒。

- [x] T026 [US3] `entry/src/main/ets/data/api/Rpc.ets` 支持二进制分块 RPC 帧（`callBinary` 语义）
  - 纪要（T026）：① `api/Rpc.ets`：新增 `BinaryAnswer`（value: Object + binary?: Uint8Array）、`RawBinaryCaller` 类型（endpoint, payload, binary?, signal? 四参）、`ApiEnv.callBinary` 注入位、`requireBinaryCaller`/`callBinary` helper（沿用 StateAnswer/requireStateCaller 先例，答案类型放 api/Rpc 供 Connection 反向引用）。② `Connection.ets`：删本地 `BotBinaryAnswer`（无外部消费者，grep 确认零残留），`callBotBinary` 增可选 `signal` 参数 → 映射 `RpcOptions.signal`（link/Abort 的 `LinkAbortSignal`），返回类型改 `BinaryAnswer`（从 api/Rpc import）。③ `TeamStore.ets`：新增 `callRawBinary` —— offline 检查（client undefined → ApiError 'link/offline'）+ `!client.supportsBinary()` → ApiError 'BINARY_UNSUPPORTED'（文案 'Binary link is not supported by this host'，RN link.ts:211-212 逐字对齐）+ lastRttMs 记录 + asApiError 归一；构造器注入 `this.env.callBinary`。链路层二进制栈早已就位（Frames.ets DSBB/DSBF codec、RpcClient.rpcBinary+supportsBinary、SecureTransport BINARY_RPC_FEATURE 协商），本任务只补 api 层出口。未移植：transfer-hold（其唯一作用是推迟 RN 后台 60s 断链，我方 TeamStore 无后台断链逻辑，无需 defer）；ensureUnlock（gate 机制我方无）；RN 的 hostDeviceId 漂移检查（与 callRaw 现状一致，不单独加）。signal 供 T027 `abortStagedAttachment`/上传中止透传到链路层。arkts_check 3 文件 0 错误；`devecocli build` 成功（仅既有 px2vp/animateTo 弃用告警）。
- [x] T027 [US3] `entry/src/main/ets/data/api/FileApi.ets` ← `mobile/src/team/upload.ts`（`stage-upload-start/chunk/finish/abort`、`bot/conflict`+`expectedOffset` 续传重试上限、`stage-image`/`stage-file` 旧主机回退、abort 信号）+ `team/photo-bytes.ts`（39 行）
  - 纪要（T027）：① `FileApi.ets` 大改（115→637 行）：上传常量（`UPLOAD_CHUNK_BYTES`=256KiB、`LEGACY_SINGLE_MAX_BYTES`=floor(2.8MiB)、`MAX_CONFLICT_RETRIES`=3、`MAX_FILENAME_LENGTH`=255）+ 类型（`PickedAttachment`（readSlice 函数字段由 T028 绑定）、`UploadOptions`（canChunkUpload/signal/onProgress/onUploadId）、`UploadedStage`、`UploadAbortError`（name='AbortError'+标记字段，无字段类会触发 arkts-no-structural-typing））+ 工具（`bytesToBase64`→util.Base64Helper、`sanitizeAttachmentName`、`formatBytes`、`raceAbort`、`expectedOffsetOf`）+ `FileApi.uploadAttachment`（≤256KiB 1-RTT 快速路径 final:true / 流式 start→chunk…→finish / conflict+expectedOffset 续传≤3 次 / 失败 best-effort abort）+ `uploadLegacy`（stage-image/stage-file 整段 base64 ≤2.8MB，超限 ApiError 'bot/refused'，迟到 staged id 补删）+ `abortStagedAttachment`（uploadId/id 二选一，best-effort）。② `Models.ets`：新增 `StageUploadAck`（start/chunk/finish 三种回包形状合并，缺失字段保持 undefined）+ `Photo`（save-image-core 的 mime/data/name?，无 web blob 变体）。③ `Parse.ets`：新增 `parseStageUploadAck`（只收 host 实际给的字段）。④ photo-bytes 移植：`MAX_PHOTO_BYTES`=8MB、四个 `PHOTO_UNAVAILABLE_*` 常量、`PhotoRead`、`photoFromDataUri`（data URI 正则 + 补垫号规则（已带 `=` 不补）+ 长度先算 size 超限不解码 + Base64Helper.decodeSync 代 atob 校验 + size===0 拒绝）、`photoUri`。对拍笔记：arkts 修正 4 处——无字段类加标记字段（structural typing）、executor 参数去掉显式 `(error: Error)` 注解（Error 子类传 Error 接口型参数会触发 structural typing，RpcClient 先例是不注解）、catch 变量 rethrow 需 `as Error`（arkts-limited-throw）、`let activeUploadId` 跨 if 赋 undefined 后失去收窄需防御性三元。未移植：transfer-hold（同 T026 决策）；RN 的 `canChunkUpload` 由调用方（T032）从 `hello.capabilities` 含 `stage-upload-chunks` 算出。JSON 回退分支保留（env.callBinary 未注入时走 base64 分块，生产恒走二进制）。arkts_check 0 错误；`devecocli build` 成功（仅既有弃用告警）。
- [x] T028 [US3] `entry/src/main/ets/common/FilePick.ets` ← `team/attachment-picker.ts`（111 行）+ `team/document-staging.ts`（≤20 文档、截断保扩展名、按实际读取字节校验大小、二进制文件不进文本阅读器）
  - 纪要（T028）：FilePick.ets 重写（239→380 行），新旧双管线并存——① 新管线（RN 对齐）：`pickImages(context)`（PhotoViewPicker 多选→逐张并发 1 压 ≤2048 JPEG q82 落 cacheDir 沙箱→`PickedAttachment`，`readSlice` 绑 `readLocalSlice` O(1) 内存分片读、`cleanup` 删临时 JPEG）、`pickFiles(context)`（DocumentViewPicker 多选→`PickedAttachment`，name 过 `sanitizeAttachmentName`（截断保扩展名，T027 已移植）、size 按 stat 实际字节、mime 按扩展名映射）、`readLocalSlice`（RN readNativeSlice：每次开文件按 offset 读 length）、`produceJpegBytes`（原 jpegOf 重构为共享字节产物）、`checkDocumentCount`+`MAX_DOCUMENTS`=20（RN documents.ts：host 一次只暂存 20 个文档，超量整批拒绝，图片不占额度）、`probeDocumentStaging`（RN team/document-staging.ts：缺名 stage-file 探支持，`bot/invalid`=支持；RN link.ts:444-451 只在 capabilities 缺 stage-file 时探——hello 补能力位接线留给 T032，本任务只导出函数）、`makeAttachmentId`（att-时间戳-序号）。② 兼容层保留：`AttachDraft`+`pickAttachments`（D-026 DocumentViewPicker 混选 UX 不变，内部改用共享 produceJpegBytes），Composer/Outbox/ChatPage 零改动，T031/T032 切 `PickedAttachment` 预暂存管线后删。③ 平台差异（头注释+纪要记录）：鸿蒙 DocumentViewPicker 给内容 URI 不拷缓存（RN expo copyToCacheDirectory:true），pickFiles 的 cleanup 必须是 no-op 否则删用户原文件；PhotoViewPicker 不回文件名（图片 photo-N.jpg，RN 无名资产同回退）；web 变体（prepareWebFiles/剪贴板/拖放）与 documents.ts 的 3MB 单发限制（web 无分块上传的回退）不移植。「二进制文件不进文本阅读器」（RN file-preview.ts attachmentOpenMode：save/preview/text 三态）属 ChatItems 接线，归 T031；file-preview.ts 全量（HTML 清洗/docx 解压/charset 探测）不在本任务。修正：PhotoViewPicker.select 回 `PhotoSelectResult.photoUris` 非裸 string[]。arkts_check 0 错误；`devecocli build` 成功（仅既有告警）。
- [x] T029 [P] [US3] 新建 `entry/src/main/ets/services/ImageCache.ets` ← `mobile/src/team/image-cache.ts`（454 行，防陈旧并发加载、image-cache.test 语义）
  - 纪要（T029）：① `services/ImageCache.ets` 新建（~530 行），RN 1:1 移植：三份字节预算 LRU（`BoundedImageLru`：预览 16MB/120、原图 24MB/8、Markdown 16MB/64，get 刷新热度、set 超限从最旧端逐出）+ 共享有界并发 `runBounded`（MAX_CONCURRENT_FETCHES=3，模块级 activeFetches+waitQueue）+ 在途去重（inFlightImages/inFlightMarkdown flightKey `p|o:{key}`，完成后身份比对再删）+ 分块回包拼装 `readRemainingImageChunks`（每块校验 nextOffset===offset+本块字节数，未完块为空即抛 `Image transfer failed`）+ `fetchChatImageEntry`/`fetchChatImage`（载荷 `chunkable:true`、二进制链路加 `binary:true`；分块/单块二进制/base64 三分支；空回包抛 `Empty image response`）+ `fetchMarkdownImage`（knownRev 条件请求 unchanged 原地复用、在途被 LRU 逐出则不带 knownRev 重取一次、svg 存原文不编码 URI、已缓存原图的预览请求 rev 一致直接复用、全空回 undefined 代 RN null）+ `photoFromCachedImage`（data URI 正则提 Photo）/`retainImageEntry`/`bytesToImageUri`/`base64ToImageUri`/`clearAllImageCaches`。② 平台差异（头注释记录）：无 Blob URL —— RN 的 canUseBlobUrls/revokeNow/revokeOrDefer 仅 Web 生效，鸿蒙与 RN 原生一致 `objectUrl` 恒 false、条目为内存 data URI（预算口径=编码后字符串长度 b64.length，RN 原生同口径）；retainImageEntry 因此为 no-op（保留签名与 items.tsx/markdown.tsx 调用点形状）；T027 在 Models.ets Photo 注释里预留的「落盘走沙箱文件」说法已修正为「内存 data URI 与 RN 原生一致」（原为规划期臆测）。③ 哨兵：`nextOffset` -1=未给、`hasDone`+`done` 三态代 RN `done?: boolean`（RN `done===false` 才进分块分支，undefined 不进，须区分）；rev 空串→undefined 保持可选字段。④ TeamStore 接线：`start()` 换电脑（switched）时 `clearAllImageCaches()`（RN link.ts:247 防陈旧；同电脑重启不清，对应 RN provider 不重挂）；新增 `caller(): RawCaller` 与 `binaryCaller(): RawBinaryCaller | undefined`（RN context.tsx:96 门控：client 未协商 supportsBinary 则 undefined→JSON+base64 回退；箭头包装避免 this 绑定，供 T031/T032 接线）。⑤ 修正：forward-reference 闭包（cleanup 捕获后声明的 promise）通过；`for (const key0 of this.map.keys())` 取最旧键；Map.forEach 收 values()；utf8Decode 复用 link/Crypto（svg 分支，base64 路径 = decodeBase64Slice→utf8Decode 代 RN decodeURIComponent(escape(atob))）。arkts_check 3 文件 0 错误；`devecocli build` 成功（13.3s，仅既有告警）。
- [x] T030 [P] [US3] 新建 `entry/src/main/ets/services/ImageSave.ets` ← `mobile/src/team/save-image.ts` + `save-image-core.ts`（photoAccessHelper 存系统相册，优先安全组件免权限弹窗）
  - 纪要（T030）：① `services/ImageSave.ets` 新建（~280 行），RN `save-image.ts`+`save-image-core.ts` 合并移植：`EXTENSIONS` MIME→扩展名目录（Record<string, Object> + `at()` 查表避开 string 索引的 TS 2367 陷阱）、`galleryMime`（image/jpg→image/jpeg 归一）、`PhotoError`（RN failPhoto 的 Error&{code}）、`photoUnavailable`（不收的格式照常显示但永不保存/分享；'' 哨兵代 undefined）、`galleryName`（去路径分隔/控制字符→'_'、剥原扩展名、去前导点、空回退 'DS Bot'、按 MIME 补标准扩展名；不支持格式抛 unsupported-format）、`saveFailure`（unsupported-format/unsupported/兜底 三分支）、`decodePhotoBytes`（trim→空抛 empty-photo→Base64Helper.decodeSync→空字节抛 empty-photo）。② 保存到相册：RN Android 10+ MediaStore → 鸿蒙安全组件路径 `photoAccessHelper.MediaAssetChangeRequest.createImageAssetRequest(context, fileUri.getUriFromPath(临时文件))` + `getPhotoAccessHelper(context).applyChanges(request)`，免 WRITE_IMAGEVIDEO 权限（受限权限，三方拿不到）；授权来自 T031 的 SaveButton 点击（本函数须在其授权窗口内跑完，注释已标）；`canSaveToGallery()` = `canIUse('SystemCapability.FileManagement.PhotoAccessHelper')`（RN 的 Platform≥29 对应物）。③ 分享：`shareImage` 落 `cacheDir/shared-photos/{时间戳}-{随机}/` 临时文件（`Math.random().toString(36).slice(2)` 同 RN）→ `systemShare.ShareController`（FileFetcher.share 同款，UTD 用 'general.image'、DETAIL 预览、SINGLE）；成功不删（面板在读，30 分钟 TTL 清扫收尾）、失败 discardDir 删半成品；`pruneSharedPhotos` 正则 `/^(?:photo-)?(\d+)-/` 兼容 RN 的 photo- 前缀，statSync 分文件/目录删。④ 文案：zh 词典内联（RN mobile/src/ui/i18n.ts:144-155，如 '这种图片格式不能保存或分享'/'保存到相册失败'/'这台手机还不能保存到相册'/'分享这张图片失败'），每条带 RN 原文注释；本工程无 i18n 模块的既有惯例。⑤ 临时文件写入共用 `writePhotoBytes`（mkdirSync 递归 + writeSync + finally closeSync）；saveImageToGallery 用 try/finally 保证临时目录删掉（applyChanges 失败也删）。arkts_check 0 错误；`devecocli build` 成功（2.6s，仅既有告警）。
- [x] T031 [US3] `entry/src/main/ets/view/ChatItems.ets` 接入 `chat/photo-actions.tsx`（保存/分享/打开）与文档上限/超大提示（21+ 拒绝文案）
  - 纪要（T031）：① **PhotoCell 精简**：删 `full/expanded/error/saved/actionError`（行内展开 UI 整段移除：气泡内大图/『分享』/『用其他应用打开』/『收起』），新增 `failed`；`@ObservedV2+@Trace` 保留（ForEach key 不变时缩略图到货仍能刷新格子）。② **缩略图走缓存**：`loadThumb` 改 `fetchChatImageEntry(caller, binaryCaller, sessionId, attachmentId, preview=true)`（内部 LRU 命中+在途去重+runBounded(3)），不再直调 `files.image` 手拼 data URI；乐观行 `ref.local` 直填 thumb；到货后校验 `this.photos[index].attachmentId` 未变才落格（消息中途重建防贴错）；失败/无会话信息 → `failed`，格子回退固定文案『在电脑上查看』（RN zh 'View it on the computer'）；rebuild 从「首 6 张预取」改为全量预取（并发/预算由 ImageCache 把关，修复第 7+ 张永不加载且 openViewer guard 拦死的死角）。③ **全屏查看器**（RN photo-actions.tsx ChatPhotoViewer）：strip 根 Column `.bindContentCover(viewerIndex>=0, viewerBuilder(), {modalTransition: ModalTransition.ALPHA, onDisappear→-1})`；`openViewer` guard `!failed && thumb 非空 && attachmentId 非空`（本地乐观图不可点，RN LocalImages 同）；rebuild 换 key 时 viewerIndex 重置 -1。`ChatPhotoViewer` @ComponentV2：Swiper(loop false/indicator false/onChange→onSwipe 重置 whole/busy/status 再取下一张)+当前页原图/其余缩略图降级链+加载中转圈；`loadOriginal` 走 `fetchChatImageEntry(preview=false)`（originalImageCache 命中即回显），完成校验 `cells[current].attachmentId===id` 防串页；底部动作条说明行排法=problem(`photoUnavailable`) > busy('save'→'正在保存…') > status，问题非空不出按钮；『分享』胶囊 busy 换字『正在分享…'、photo 未到货半透明，catch→'分享这张图片失败'；保存用 `SaveButton({text: SaveDescription.SAVE_TO_GALLERY, buttonType: ButtonType.Capsule})`（SDK 实查 save_button.d.ts：SAVE_TO_GALLERY since 12，比 SAVE_IMAGE 更贴 RN『保存到相册'）`.onClick((event, result)=>result===SaveButtonOnClickResult.SUCCESS→savePhoto())`，`saveImageToGallery` 成功→'已保存到相册'、失败→`saveFailure(failure as Object)`；`canSaveToGallery()` 为 false 只出分享（DeviceConf 不支持相册的优雅降级）；安全控件文案系统锁定不可换（RN 可换字），『正在保存…'放说明行（平台差异）。④ **attachmentOpenMode 鸿蒙版**：module 级 `previewFormatOf`（PREVIEW_FORMATS Record：md/markdown→markdown、txt、html/htm、docx；''=不可预览）+ `MAX_TEXT_BYTES`=2MB/`MAX_DOCX_BYTES`=4MB（RN file-preview.ts）；`openCell` 重写——不可预览→`downloadFile(index, true)`（下载+分享，RN saveFile）；可预览且 `ref.bytes` 超限→`cell.error='文件太大，无法预览'`（RN too-large zh）；可预览且有定位（attachmentId 或老附件 seq）→`onReadLong`；否则下载兜底。⑤ **21+ 拒绝文案**：FilePick.`checkDocumentCount` 抛出文案改 zh『每条消息最多可发送 20 个文件』（RN i18n.ts:50）；Composer.`attach()` pick 后对（已选非图+新选非图）跑 checkDocumentCount，超 20 整批拒绝文件写 `pickError`、图片照收（对齐 RN composer.tsx enqueueItems L174-180；compat 层每批上限 9、多批可触发）。⑥ **顺手修正**：`openExternally` 错误写 `setActionError(path,…)` 永不匹配格子 key（旧 bug，改传 cell.key）；`setActionError` 删 photos 循环（PhotoCell 无 actionError）；删未用的 `inkColor()/dataUri/patchPhoto`。arkts_check 3 文件 0 错误；`devecocli build` 成功（5.2s，仅既有 px2vp/animateTo 弃用告警）。
- [x] T032 [US3] `entry/src/main/ets/pages/ChatPage.ets` 接入 `chat/staged-send.ts` 发送路径（附件与文本一起发、上传期间保持链路开启、串行化到各主机）
  - 纪要（T032）：staged-send 发送路径全量接线（10 文件改动）。① `data/StagedSend.ets` 新建：RN staged-send.ts 12 行 1:1 —— 模块级 `pendingByHost Map` 按 host 串行 `queueStagedSend(hostId, send)`，previous.catch 断链续接、finally 同引用才 delete；transfer-hold 不移植（T026 决策重申，头注记录）。② `common/FilePick.ets`：新增 `DraftAttachmentHandle`（uploadId/stagedId/abort/promise）+ `DraftAttachment`（item/status/progress/stagedId/uploadId/error/promise/abort/handle，RN composer.tsx:16-33）+ `DRAFT_STATUS_*` 四常量 —— 放本文件避免 data→view 反向依赖（RN 在 composer.tsx）；**兼容层整删**（AttachDraft/pickAttachments/readAll/STAGED_IMAGE_MIMES/util import/READ_CHUNK/MAX_FILE_BYTES，D-026 的文件管理器诉求由 pickFiles 入口保留）；nameOf/mimeOf 上移新管线段。③ `Models/Parse/Merge`：`ImageLimits` 类 + `TeamState.imageLimits?`（maxImageBytes/maxFileBytes/maxBatchBytes/maxImagesPerMessage/maxMessageImageBytes/mediaTypes，RN connection.ts:214）+ `parseImageLimits`（typeof number 逐字段、readStrList mediaTypes）+ `mergeBlock` 整块替换。④ `data/Outbox.ets`：`Outgoing.attachments: DraftAttachment[]`；新增 `cleanupSettled(prev, next)`（kept=next 的 localId 集，退休行跑 `att.item.cleanup()`）。⑤ `view/Composer.ets` 全量重写（RN composer.tsx 原生路径 1:1）：@Param +store/chatKey/canAttachImages/canAttachFiles/canChunkUpload/maxImageBytes/maxFileBytes，onSend 改 `(text, DraftAttachment[])`；导出 `DEFAULT_MAX_IMAGE_BYTES` 16MB/`DEFAULT_MAX_FILE_BYTES` 64MB；patch-clone 体系（@Local 数组换引用，cloneEntry+patch(id, apply)）；`pumpUploads`（并发 2、onUploadId/onProgress 双写 handle+条目、settle 双分支收尾——本仓无 .finally 先例）；`enqueueItems`（checkDocumentCount≤20 整批拒文件图片照收、能力位门、`${name}: max ${formatBytes(limit)}` 超限）；attach() 双能力弹选择/单能力直开；removeAttachment/retryAttachment/discardAttachments（transferredIds 跳过已移交）；aboutToDisappear + `@Monitor('chatKey')` 换会话丢弃（代 RN `key={chatKey}` 重挂）；imageCell 64 方块+3px 进度条+失败遮罩「重试」/fileCell icon+name+`大小 · 百分比`+2px 进度。⑥ `pages/ChatPage.ets`：`capHas` 助手 + `@Computed` canAttachImages(`send-images`)/canAttachFiles(`stage-file|send-files|stage-upload-chunks` 任一)/canChunkUpload(`stage-upload-chunks`)/maxImageBytes/maxFileBytes（team.imageLimits 回退默认）；`send(text, DraftAttachment[])`（乐观行 photos=previewUri 的 ChatImageRef.local、files={name, bytes:size}，RN localImages/fileRefs）；`deliver` RN 602-689 1:1（stagedId=handle??att 复用→在途 inflight await 复用→全新 uploadAttachment w/ onUploadId→agentSession→首试基线→send→confirm；带附件 `queueStagedSend(store.hostDeviceId(), …)` 包裹 + outboxHas 守卫；catch `bot/stale` 清 att+handle 的 stagedId/promise、markOutbox failed、fileError）；`retry(item, discard)` RN 716-734（discard：abort→abortStagedAttachment→cleanup→setOutbox 过滤移除）；cleanupSettled 两处接线（refresh 漏页 setOutbox 内 + syncPending 的 `list!==pending` 守卫）；Composer 实例化换全套新参数；删 AttachDraft import 与 `store.chat.stageImage/stageFile` 调用。⑦ `view/ChatItems.ets`：`@Event onRetry: (item, discard)`；失败行改 RN items.tsx:277-285 双段式——`chat_send_failed` 资源（danger）+ 硬编码「删除」（ink2），Row gap 12。⑧ `data/TeamStore.ets`：`this.hello = hello` 后 capabilities 缺 `stage-file` 时 `probeDocumentStaging((endpoint, payload) => this.callRaw(...))`，supported && !stopped && client 未换 → patched Hello 补 `stage-file`（RN link.ts:444-451；无 android 平台门，恒手机端）。**修偏**：AlertDialog.show 三按钮形态不被 ArkUI 接受（AlertDialogParamWithButtons 只有 primaryButton/secondaryButton 两钮）→ 改 `ActionSheet.show`（title+必填 message:''+confirm「取消」+sheets 照片/文件，SDK 文档实查 ActionSheetOptions 必填字段）；Agent 会话附件不再禁用（RN 只按能力位门，「＋」对 Agent 也显示，D-058 登记）。arkts_check 10 文件 0 错误；`devecocli build` 成功（17s，仅既有 px2vp/animateTo 弃用告警）。台账：05 C-16/C-17 ✅、C-20 ⬜→🟡（对拍随 T033）；04 新增 D-058（7 点）
- [x] T033 [US3] `entry/src/ohosTest/ets/test/` 新增对拍用例：upload 分块/冲突续传、photo-bytes、文档上限与扩展名截断
  - 纪要（T033）：D-017 对拍机制第三次落地（继 T013/T020/T025）。① **生成器**：`E:\DevEco\system\deveco-code\v1\tmp\gen-us3-t033-parity.mjs` 在 Node 24 `--experimental-strip-types` 真跑 RN v0.4.12 源码（upload.ts/photo-bytes.ts/document-staging.ts/staged-send.ts/image-cache.ts 零剥离直跑，import 全为 erasable type 或纯函数模块）→ `us3-t033-parity.json` 为本表期望值唯一来源。覆盖 11 段：photoOk/photoNoBytes/photoBad/photoTooLarge、maxPhotoBytes=8388608、sanitize 13 向量、formatBytes 10 向量、uploadFast/uploadConflict/uploadAbort/uploadLegacy、stagedSendMid/Done/Reject、imgDedup/imgMarkdown/imgChunks/imgPhotoExtract。② **测试**：`US3Parity.test.ets` 新建（20 组断言、12 个 it：photoBytes/sanitizeAndFormatBytes/documentLimits/uploadFastPath/uploadChunkConflict/uploadAbort/uploadLegacy/stagedSend/imageCacheDedup/imageCacheMarkdownRev/imageCacheChunks/imageCachePhotoExtract），头注记录覆盖面与 4 条已知等价差异（transfer-hold 剥除断言、大数组三重对拍口径、Web Blob 变体跳过、maxActive ≤3）。③ **关键实现决策**：imul32（al/ah 拆分手写 32 位乘，ArkTS 无 Math.imul）+ fnv1a 已 node 十万随机样本验证与生成器 Math.imul 哈希全等；大字节数组不落 JSON——长度+FNV-1a 哈希+确定性字节源逐位比对（mismatch 计数）三重等价 RN Buffer.concat/deepEqual；`\x00` 转义改 String.fromCharCode(0/31)、长字符串用自写 repeated()（本仓无 .repeat 先例）；mock Record 值一律 `const value: Record<string, Object>` 有类型上下文；stagedSend 用 `releaser: Array<() => void>` 持 resolver、host key 用 't033-host-a/b' 防模块级 Map 跨测试污染；image-cache 用例首尾 clearAllImageCaches（模块级 LRU/在途/runBounded 计数跨测试共享）；probe 补充「不报错老 host=不支持」向量（RN 测试只有三错误码，此为语义补充）。④ **注册**：List.test.ets 第 8 套件（import us3ParityTest + 调用）。arkts_check 2 文件 0 错误；**ohosTest 编译命令实查为 `devecocli build --modules entry@ohosTest`**（默认 build 不含 ohosTest 目标，OhosTestCompileArkTS 实际执行 4.9s 编入新用例，BUILD SUCCESSFUL，仅既有弃用告警）。台账：05 C-18/C-19/C-20/C-21 → ✅；04 无新增差异（既有等价差异已在头注与 D-029/D-058 记录，不另开 D 条目）

---

## Phase 7: User Story 4 - Cloud 账号登录 + Relay JWT (Priority: P1)

**Goal**: Account 页、浏览器授权回调、CloudSignInPending、sign-out；JWT 按白名单送 Relay。
**Independent Test**: 有云端全流程 ≤3 分钟；无云端显示「服务器未配置登录方式」空态且不影响配对。

- [x] T034 [US4] 新建 `entry/src/main/ets/data/CloudAuth.ets` ← `mobile/src/team/cloud-auth-core.ts`（895 行：issuer 默认与绑定校验、JWKS、有界超时 fetch、`/v1/auth-info`、PendingCloudSignIn 轮询、completeCloudSignIn/signOutCloudAuth、URL 白名单）+ `cloud-auth.ts`（81 行增量）
  - 纪要（T034）：T011 签出态桩体整删，`data/CloudAuth.ets` 全量重写（~1650 行）。① **纯函数层保持**（旧导出面不变，Connection.ets/LinkParity.test.ets 零改动）：DEFAULT_CLOUD_AUTH_ISSUER/MOBILE_AUTH_REDIRECT_URI/CloudAuthUser/StoredCloudSession/MobileAuthCallback/ResolveRelayTokenIssuerOptions/isLoopbackHostname/normalizeCloudAuthIssuer/canSendCloudTokenToRelay/isOfficialRelayUrl/relayHttpOrigin/isRelayTrustedForIssuer/relayAuthInfoUrl/parseMobileAuthCallbackUrl/isAccountAuthError/loadCloudSession/resolveRelayTokenIssuer/getCloudAccessToken/invalidateRelayAuthInfo 模块级委托全部保留。② **fetch 抽象**：`CloudFetchFn = (url, CloudFetchRequest) => Promise<CloudFetchReply>`（bodyText 而非 res.json()，JSON 解析统一收口 parseJsonBody，falsy JSON 按 RN `!json` 收敛 undefined）；`fetchJsonWithTimeout` settle 单出口（本仓无 Promise.race 先例）——timeoutMs>0 到点先 combined.abort()（底层 http destroy）再 reject `Error('Request timed out')`，上游 signal 桥接进 combined；`httpFetch` 用 @ohos.net.http 一次性请求封装。③ **KeyValueStore**：`SecureStoreKeyValueStore` 实现 KeyValueStore 接口——Asset DEVICE_FIRST_UNLOCKED 优先、preferences 回退（D-059），sessionGen/authGen/recentSuccess(30s TTL)/dedupKey `w|n:state:code:error` 与 RN 全 1:1。④ **CloudAuthClient**：probeRelayAuthInfo 5min 缓存（404/405 也缓存）/fetchIssuerTrustedRelays/fetchCloudAuthProviders fallback（数组失败回退官方三家）/beginCloudSignIn（PKCE S256 + url.URL.parseURL().params.set() 建链）/completeCloudSignIn（代际 + withSessionLock + inflightCompletions 去重 + TTL 10min 过期清 pending + state 不匹配不清 + 5xx/429 保留 pending + commit 先写盘后改代际 + revokeDiscardedRefreshToken）/completeCloudSignInFromUrl/getCloudAccessToken（refreshInFlight 单飞 + 静默轮换不通知 session 监听 + 400/401 清会话通知）/signOutCloudAuth；`VoidDeferred` 替代 RN `let release!: () => void` 非空断言；Promise 收尾 `.then(onOk, onErr)` 双分支（无 .finally 先例）。⑤ **归一**：回包 JSON cast 命名 Raw 模型（RawStoredSession/RawPendingFlow/RawTokenReply）再逐字段 typeof 收窄；user 经 cloudUserFromRaw 归一（providers 过滤 string）；JSON body 一律先落 `Record<string, Object>` 再 stringify。⑥ **任务描述中的 JWKS 实查不存在**（RN v0.4.12 mobile/src 全目录 grep jwks/JWKS/.well-known 零命中），描述为推测性表述，按「以 RN 源码为准」不实现。⑦ **验证**：arkts_check CloudAuth.ets+Connection.ets 0 错（修 4 处：parsed 联合类型补 undefined、failure 回调 Object→Error（arkts-limited-throw）、token 刷新闭包内 typeof 窄化丢失提为 const accessToken/refreshToken）；`devecocli build` BUILD SUCCESSFUL（CompileArkTS 2.9s 实际执行）；`devecocli build --modules entry@ohosTest` BUILD SUCCESSFUL（OhosTestCompileArkTS 2.4s，LinkParity.test.ets 导入面未破坏），均仅既有弃用告警。台账：04 追加 D-059（存储可及性映射/isWeb 不移植/fetch 抽象差异）；05 C-22 保持 🟡（US4 剩 T035~T039）
- [x] T035 [P] [US4] 新建 `entry/src/main/ets/view/CloudSignInPending.ets` ← `mobile/src/screens/CloudSignInPending.tsx`（256 行待定态）
  - 纪要（T035）：`view/CloudSignInPending.ets` 新建（@ComponentV2，~320 行）。① **结构 1:1**：头行「正在等待 {provider} 登录…」+「取消」（cancelCloudSignIn(false)）→「重新打开」（want+startAbility 拉浏览器，失败提示「无法自动打开浏览器…」）+「复制链接」（pasteboard setData，copied 反馈「已复制到剪贴板」）→ 兜底盒（0.5px 顶分割线 + 说明行 + TextInput（EnterKeyType.Go、onSubmit 直提）+「粘贴」按钮（getData 后 parseMobileAuthCallbackUrl 命中即自动提交）+ 输入非空才出「完成登录」强调按钮（accent 底、右对齐））。② **提交链**：submitUrl → clearCloudAuthError + onError('') → completeCloudSignInFromUrl → ok 则 onCompleted(pendingOffer)（续接意图交宿主），!ok 则 onError(signInErrorText(result.error))，catch → failureText（Error.message）。③ **导出 `signInErrorText`**：RN `t(result.error)` 的 zh 词条表（i18n.ts:366-373 七条原词 + RN zh 缺词两条语义补齐「已取消登录。/登录失败，请重试。」），未命中原样透传（宿主端原文）——AccountPage（T036）与 Index（T038）复用。④ **平台映射（D-060）**：tokens-core 未落地（H-17）按旧 Palette 就近映射（ink3→sub、main→card、accentInk→card、hairline→0.5px line；pressed 态省略只留 submitting 透明度）；RN zh 缺 5 个 UI 文案按语义补 zh（重新打开/复制链接/已复制到剪贴板/粘贴/完成登录）；submittingRef 并入 @Local submitting（ArkTS 赋值同步）；onError(null) → onError('') 哨兵；useEffect 重置 → @Monitor('pending')；Linking/expo-clipboard → startAbility/pasteboard。⑤ **验证**：arkts_check 0 错（修 1 处：enterKeyType 是 TextInput 链式方法而非构造参数，从 TextInputOptions 移到 `.enterKeyType(EnterKeyType.Go)`）；`devecocli build` BUILD SUCCESSFUL（CompileArkTS 1.8s，仅既有弃用告警）。台账：04 追加 D-060；05 H-16 保持 🟡（备注更新，剩 T036~T039）
- [x] T036 [US4] 新建 `entry/src/main/ets/pages/settings/AccountPage.ets` ← `mobile/src/screens/Account.tsx`（205 行：provider 列表/已登录态/退出/错误横幅），并在 `resources/base/profile/router_map.json` 注册路由、设置页加入口
  - 纪要（T036）：`pages/settings/AccountPage.ets` 新建（@ComponentV2，~390 行），路由 `Account` 注册进 router_map.json（AccountBuilder，03 契约 L3-30）。① **结构 1:1**：已登录段「账号」卡（主行 displayName/email/「已登录」+ 右值 email 或 provider 汇总；姓名+邮箱+provider 齐全时追加「已登录 | provider 汇总」行；居中「退出登录」行 → signOutCloudAuth，busy 半透明禁用）；未登录段「登录」卡（providers===null 加载行 LoadingProgress+「加载中…」→ 空态「当前服务器尚未配置可用的登录方式。」→ Flex wrap gap8 padding14 的 provider 药丸按钮（minHeight40、pill、hover 底、busy 0.5 禁用）→ MgmtDivider + 非 compact CloudSignInPending 嵌入（onError 冒泡本页横幅，不传 onCompleted 同 RN））；错误横幅 danger 小字（error ?? 账号类链路错误 zh 文案）。② **数据流同 RN**：reload（loadCloudSession + loadPendingCloudSignIn(false) 顺序 await，reloadSeq 时序守卫同 reloadSeqRef，有会话清 pending，getLastCloudAuthError → signInErrorText，有会话清 error）挂载跑 + 订阅 onCloudAuthUiChange（T034 notifySession 级联 notifyUi，退出登录后同样触发刷新）；discover（TeamStore 新增 `computerServer()` 访问器；server 非空且 ≠'demo' → fetchRelayAuthInfo → authIssuer → setIssuer → fetchCloudAuthProviders → setProviders，两读端点不 reject 同 RN 无 catch，discoverSeq 守卫）；startSignIn（busy 门 + beginCloudSignIn{provider,issuer,isWeb:false} → want+startAbility 拉浏览器，失败「无法自动打开浏览器，请复制登录链接后在浏览器中打开。」）；catch → signInErrorText(failureText)。③ **设置页 DS Bot 行**（SettingsHomePage，RN Settings.tsx:77-82 同序插在电脑之后）：MgmtRow 增可选 `@Param valueColor`（RN SettingsRow.valueColor 对位，空串=ink2 不变）；值 accountSummary=会话 displayName/email/「已登录」否则 isAccountAuthError（store.error ∈ ACCOUNT_AUTH_* 三条）?「需要登录」:「登录」；未登录且账号类错误值染 danger；@Local cloudSession + onCloudAuthChange 订阅/退订（aboutToAppear/aboutToDisappear）。④ **差异登记 D-061**：RN useTeam().{authError,linkError} 单字段化（TeamStore.error 存 code，横幅/染色的 authError 判定落为三条 code 集合）；CloudProviderIcon 无鸿蒙资产，provider 按钮纯文字；Promise.all → 顺序 await；RN discover 的 computer.server 依赖重跑省略（页面生命周期内电脑不切换）；RN Settings 的 focus 重载省略（onCloudAuthChange 已覆盖会话变更）。⑤ **验证**：arkts_check 4 文件 0 错（一次通过）；`devecocli build` BUILD SUCCESSFUL（CompileArkTS 10.5s，仅既有弃用告警）；ohosTest build SUCCESSFUL（回归，TeamStore/MgmtUI 共享面无破坏）。台账：04 追加 D-061；05 H-16 保持 🟡（备注更新，剩 T037~T039）
- [x] T037 [US4] `entry/src/main/ets/common/DeepLink.ets` 与 `entry/src/main/ets/entryAbility.ets` 新增 `dsbot://auth/callback` 冷/热启动分发（对应 RN `App.tsx` 的 `parseMobileAuthCallbackUrl`/`takeWebAuthCallbackParams` 处理序）
  - 纪要（T037）：① **分发管道零新增（D-062）**：冷/热深链分发（EntryAbility.takeLink → AppState.deliverLink → Index.bindLinkHandler）在配对/通知故事已按链接种类无关实现，`dsbot://auth/callback?…` 经 onCreate/onNewWant 原样投递，无需新分发代码；本任务落地为 `DeepLink.ets` 增 `LINK_AUTH_CALLBACK` 常量 + `isAuthCallbackLink` 前缀粗判（供 Index 分流；真校验在 parseMobileAuthCallbackUrl——state 缺失或 code/error 双缺解析 null 按未识别处理）、模块头注释改三种链接（pair → 登录回调 → open，RN applyDeepLink 同序）、EntryAbility onCreate/onNewWant/takeLink 注释与 module.json5 skills 注释更新。② **takeWebAuthCallbackParams 不移植（D-062）**：RN web 专属（页面 URL 查询串剥 code/state/error + history.replaceState 清址），鸿蒙无 web 面（isWeb 恒 false），浏览器重定向直接 `dsbot://auth/callback` 深链拉回走移动路径。③ **completeCloudSignIn 编排位置**：RN 在 App.tsx（Ability 层）；本工程按既有架构放 Index.applyDeepLink（T038 落地），Ability 不做异步编排。④ **验证**：arkts_check 2 文件 0 错（一次通过）；`devecocli build` BUILD SUCCESSFUL（CompileArkTS 1.9s，仅既有弃用告警）。台账：04 追加 D-062；05 H-16 保持 🟡（剩 T038~T039）
- [x] T038 [US4] `entry/src/main/ets/pages/Index.ets` 授权回调编排（completeCloudSignIn 后接续 pendingOffer/原导航意图）
  - 纪要（T038）：`pages/Index.ets` applyDeepLink 增登录回调分支（RN App.tsx:159-193 三段同序：pair → 登录回调 → open）。① **分支形态**：`parseMobileAuthCallbackUrl(uri)` 命中 → `completeCloudSignIn(authCb, {isWeb:false})`（CompleteCloudSignInOptions 显式构造）；失败吞掉（RN `.catch(() => null)` → try/catch 置 null；AccountPage 登录场景经 onCloudAuthUiChange 自刷新，无 pendingOffer 不动导航）；成功且 `pendingOffer` 非空（登录前在配对的场景，Pair 时 beginCloudSignIn 存入）→ `pairOffer` 预填 + `pairing = true`（RN `setOffer` + `setAdding(true)`，强制回配对页续接，Index build `!hasComputer || pairing` 分支承接）；恒 return。② **签名变化**：applyDeepLink void → async（completeCloudSignIn 是网络往返），唯一调用点 bindLinkHandler 回调 fire-and-forget（同 RN `void applyDeepLink(event.url)`），函数内部全捕获不外抛；补 CompleteCloudSignInOptions/Result/completeCloudSignIn/parseMobileAuthCallbackUrl 导入。③ **pendingOffer 真值口径**：RN JS truthy（'' 不触发）→ `!== null && length > 0`。④ **差异登记 D-063**（04 台账）。⑤ **验证**：arkts_check 0 错（一次通过）；`devecocli build` BUILD SUCCESSFUL（CompileArkTS 1.1s，仅既有弃用告警）。05 H-16 保持 🟡（剩 T039 对拍）
- [x] T039 [US4] `entry/src/ohosTest/ets/test/` 新增对拍用例：cloud-auth URL/issuer/白名单解析、回调参数解析（cloud-auth.test 关键分支）
  - 纪要（T039）：D-017 对拍机制第四次落地。① **测试**：`ohosTest/ets/test/CloudAuthParity.test.ets` 新建（~590 行，11 用例两 describe）：CloudAuthGuardsParity（纯函数边行 2 用例：relayAuthInfoAndIssuerEdges（relayAuthInfoUrl/canSend/normalizeIssuer 边行——prefix 路径 auth-info、`javascript:` issuer fail-closed）+ mobileCallbackEdges（`DSBOT://` 大写、userinfo 拒绝、https 伪装、state 缺失解析 null））；CloudAuthClientParity（客户端流 9 用例：resolveRelayTokenIssuerBranches（off/404/网络失败/仿冒 issuer fail-closed、同源自托管缓存、跨域 trustedRelays、官方 404 回退、off 尊重）/authInfo404CacheAndTtl（404 缓存命中不重探 + invalidate 重探 + AUTH_INFO_CACHE_MS 5min TTL）/providersFallback（空数组 ok/reachable、端点挂→官方三家 google/github/zhihu reachable:false、id 抽取）/beginAndCompleteMobileSignIn（client_type=mobile、redirect_uri、S256、challenge/state 存在、pending 写盘、auth_url 前缀、完成 user=Mobile Dev、pendingOffer 透传=PAIR_OFFER、pending 清盘、30s recentSuccess 去重二次回调 ok 且 pendingOffer=null、bad issuer 抛 `Auth server address must use https://`、signout 会话清+logout 端点 1 次）/transientErrorPreservesPending（首次 complete 失败 `Could not reach the sign-in server. Check your network and try again.`、pending 保留、二次成功、错误位清、pending 清）/listenerEventCounts（begin→ui1/spoof 只打 UI 不清 pending（state 不匹配 ok=false）/clear→ui3/cancel→ui4/commit→session1+ui6/unsolicited 不通知且不污染错误位）/accessTokenRefreshSemantics（旧 refresh 载入、单飞 t1===t2 且 tokenHits=1、静默轮换不通知 notifications=0、rotated refresh 落盘、issuer 不匹配 undefined、匹配 fresh-access、401→undefined+通知 1+会话清）/refreshAnsweredAfterSignOut（登出后迟到 token 回答丢弃：token undefined、session null、grant_type=refresh_token）/staleRefreshAfterNewSignIn（旧 refresh 撞新会话丢弃：session null、旧 token 回答 grant_type=authorization_code、新 complete ok、session=signed-in-refresh、idle token=signed-in-access））。② **期望值生成器**：`E:\DevEco\system\deveco-code\v1\tmp\gen-t039-cloud-auth-parity.mjs` Node 24 直跑 RN v0.4.12 cloud-auth-core.ts（唯一 import randomToken 换 Node base64url stub，keys.ts:26-28 等价），输出全量期望值经逐项比对与 .ets 断言一致；**404 缓存用例踩坑**：生成器首版共享客户端被先前 official-404 场景缓存污染（hits=0），改独立客户端后 1→2 与 RN 测试 L403-417 一致；undefined 期望（issuer 不匹配/过期/登出后迟到）以 `=== undefined` 断言（JSON.stringify 省略键即 undefined）。③ **注入面**：CloudAuthClientDeps 全依赖注入（内存 KeyValueStore 实现 + 脚本 CloudFetchFn + 注入 now 时钟）；RN heldSessionClient 延迟应答移植为 HeldCall 类 + 5ms 轮询 waitHeld（RN L514-523 轮询先例）；预置会话手写 JSON 串（ArkTS 禁裸对象字面量）。④ **适配出表（D-064）**：RN L569-601/L660-695/L697-712 三处延迟应答 revoke 交错 + L324-355 真实 HTTP 停滞 body 超时 + web 变体不移植（守卫机制 authGen/sessionGen/withSessionLock 已被登出后迟到/新登录后旧刷新两用例等价覆盖）；Promise.all 单飞 → 顺序两次 invoke 后分别 await。⑤ **注册**：List.test.ets cloudAuthParityTest()。验证：arkts_check 0 错；ohosTest build SUCCESS（`devecocli build --modules entry@ohosTest`）；台账 04 追加 D-064、05 H-16 翻 ✅（T034~T039 证据链，鸿蒙对齐 0.4.12）+ 统计行更新 ✅ 91 · 🟡 20 · ⬜ 19 · 🔵 2 · ⚪ 6 = 138

---

## Phase 8: User Story 13 - 版本号与台账收口 (Priority: P1)

**Goal**: 版本号 `0.4.12/401299`；04/00/05/sync-baseline 全部指向新基线。
**Independent Test**: 设置页显示 `0.4.12 (401299)`；台账基线字段核对。

- [x] T040 [US13] `AppScope/app.json5` 版本号改 `0.4.12` / `401299`（versionCode 算法 `((0*1000+4)*1000+12)*100+99`）——**2026-12-17 校正为 `0.4.11` / `401199`**：安卓发布流程只在 mobile/link 等手机相关代码变更时重打 APK（release.yml `Decide Android APK build scope`），`v0.4.11→v0.4.12→v0.4.13` 手机端零变更，线上 APK 一直是 v0.4.11 构建的那个，手机 App 显示 0.4.11 / 401199。口径：**源码基线看 tag（v0.4.12），版本号看 APK 构建点**。详见 04 §D-085
  - 纪要（T040）：① **版本源核实**：`git show v0.4.12:ds-bot/package.json` → `"version": "0.4.12"`（mobile/package.json 是 0.1.0 不作数，`mobile/app.config.js` 从 `../ds-bot/package.json` require，与 app.json5 头注释一致）；versionCode `((0*1000+4)*1000+12)*100+99 = 401299`（release 恒 99，v0.4.12 无 pre-release 后缀）。② **改动**：app.json5 三字段 versionCode 400799→401299、versionName/buildVersion 0.4.7→0.4.12，注释示例同步 `0.4.12 -> 401299`。③ **零联动改动**：设置页/关于页/诊断导出/UpdateService 全部 `bundleManager.getBundleInfoForSelfSync` 动态读版本（SettingsHomePage 'v'+versionName、AboutPage `versionName (versionCode)`、DiagExport「应用版本」行），无硬编码版本串；05/00/sync-baseline 的版本字段留 T041/T042 台账批次一起收口。④ **验证**：`devecocli build` BUILD SUCCESSFUL（2.98s，仅既有弃用告警）；`entry/build/default/outputs/default/pack.info` 实查 `"version":{"code":401299,"name":"0.4.12","build":"0.4.12"}` 落包成功。
- [x] T041 [US13] `docs/migration/04-divergence-log.md` 登记本轮新差异与决策（相册保存平台映射、web 变体不移植、direct-host 验证边界、ScanKit 接入），`docs/migration/05-feature-parity.md` 本轮功能行状态翻 ✅ 并写证据
  - 纪要（T041）：任务列的四项预期差异经逐项核对，逐任务登记的 D-045~D-064 已覆盖大部分，本任务补齐缺口并收口。① **04 追加三 entry**：D-065 相册保存平台映射服务层（T030 ImageSave.ets——安全组件 SaveButton 授权窗口+MediaAssetChangeRequest 免权限路径、WRITE_IMAGEVIDEO 受限不可得、canSaveToGallery 口径、share 落沙箱+ShareController+30min TTL 清扫、PhotoError/saveFailure/galleryName 1:1、photo-bytes 纯函数零差异；查看器 UI 层差异此前只在 D-057，服务层此前缺登记）；D-066 web 平台变体整批不移植（`git ls-tree` 实查 v0.4.12 共 14 个 `.web.ts` + 6 个文件内 `Platform.OS === 'web'` 分支，逐个列名；cloud-auth web 变体已 D-062、documents.ts 3MB web 限制已 D-058，本条整批收口防误当缺口补）；D-067 ScanKit 接入决策先行（RN PairCamera.tsx 15 行瘦封装实查：expo-camera CameraView + useCameraPermissions 未授权降级「Use the camera」按钮 + busy 置 undefined 防重复；PairCamera.web.tsx 返回 null；鸿蒙对位 @kit.ScanKit，权限拒绝回退手输，实现随 T044/T045）。② **direct-host 验证边界不重复开条**：核对已由 D-045（US5）完整覆盖（引用图证据 + A-13/A-14/A-15 三行已按其翻写），04 末尾注明。③ **05 更新**：meta 表基线三行换 v0.4.12（commit `f45bf59c9`、tag、提交说明 `Merge pull request #3765 from Fei-Craft/hotfix/0.4.12`——git log 实查修正，首版误写 #3173/release-0.4.12）；鸿蒙版本号行 `0.4.12 / 401299`（T040）；基线历史行补「2026-12-16 对齐完成（T040，pack.info 实查）」；I-04 版本行更新 `0.4.12 / 401299` + pack.info 证据；A-03 补 D-067 登记（仍 🟡，实现随 T044/T045）；统计行尾注 T040/T041 收口说明（无状态翻转，✅ 91 · 🟡 20 · ⬜ 19 · 🔵 2 · ⚪ 6 = 138 不变）。④ 本任务纯台账，无代码改动，不触发构建。
- [x] T042 [US13] `docs/migration/00-current-state.md` 水位收口（文件数/单测数/路由数/版本号）与 sync-baseline 基线记录（rnCommit `f45bf59c9` / rnTag `v0.4.12` / date）
  - 纪要（T042）：① **水位实测**（2026-12-16）：主模块 108 个 `.ets` / 42342 行（PowerShell 递归统计 `entry/src/main/ets`）；路由 28 条（`router_map.json` `"name":` 计数，+Account 是 T036 新增）；单测 102 个用例（ohosTest 10 个 `.ets` 静态 `it(` 全量计数 1+11+7+4+20+0+28+15+4+12=102，无动态生成——QRTest/模板 Ability.test 已在 D-041 删除，旧「51/40」口径含动态生成与模板用例不可比，纪要注明）。② **00-current-state.md**：更新时间戳改 2026-12-16（v0.4.12 同步批次收口）；§1 水位表五行全换（基线 commit `f45bf59c9`/v0.4.12、版本号 `0.4.12/401299`、entry 108/42342、路由 28、单测 102——单测注明「ohosTest 编译通过，设备 `aa test` 全量回归归验证批次」不冒充运行证据；形态行补云端登录）；§5 单测期望末行 `Tests run: 102`（历史值 40/51 注明）。③ **sync-baseline.json** 整写：rnCommit `f45bf59c9820616ed0d774d96eb2dc28f51a9288` / rnCommitDate 2026-12-11 / rnTag v0.4.12 / date 2026-12-16 / appVersion 0.4.12 / appVersionCode 401299 / demoEts 108/42342 / routeCount 28 / testCaseCount 102 / rnFileCount 195（`git ls-tree v0.4.12 mobile/src` 实测，旧值 151 为 v0.4.7 口径）；endpointCount 沿用 88 + 既有「待下一轮盘点校正」注（端点数不在本任务收口面，stage-upload 四端点归 03 §B 盘点批次）。④ **05 meta 表**：鸿蒙代码水位行同步 108/42342/28/102（T042 收口实测）。⑤ 本任务纯台账无代码改动，不触发构建；**顺手修正 T039 台账三处用例计数**（tasks.md 纪要/04 D-064/05 H-16：10 用例→11 用例，两 describe 划分按实测文件修正——Guards 2（relayAuthInfoAndIssuerEdges/mobileCallbackEdges）+ Client 9，删除不存在的 spoofedStateRejected 独立用例表述，spoof 断言实际在 listenerEventCounts 内）。

---

## Phase 9: User Story 11 - 配对页收敛 (Priority: P2)

**Goal**: authError 横幅在头部触控边界内；终端拒绝停止全部重连形式。
**Independent Test**: 电脑端移除设备后手机停止重连并展示可读状态。

- [x] T043 [US11] `entry/src/main/ets/pages/PairPage.ets` 对齐 `mobile/src/screens/Pair.tsx` v0.4.12（±200：authError 横幅布局、终端拒绝 UI 收敛、错误文案）
  - 纪要（T043）：① **范围裁定**：任务文本只列 PairPage.ets，但 US11 独立测试是「电脑端移除设备后手机停止重连」——重连循环在 `TeamStore.ets`（非 RN 的组件内 useTeamLink），故 connect 侧终端拒绝一并落地；不整页重写，既有 StepRail 自造结构（A-02 ✅ 真机验证过）只移植 ±200 增量。② **TeamStore.ets**：`scheduleRetry(authFailed)` 对齐 RN `reconnectDelayMs`（link.ts:79-82）——authFailed 走新增 `AUTH_RETRY_MS=30_000`（link.ts:22），否则 `hadLink && failStreak===0 ? 0 : RETRY_MS`；connect catch 撞 `NOT_PAIRED`/`PAIRING_REJECTED`（RN `rejected()`，link.ts:71）时清 retry 定时器 + `team=undefined` + 不再 schedule（link.ts:542-548 "stop every form of automatic reconnect"），revision 刻意不重置（RN setTeam(null) 同形）；其余错误 `scheduleRetry(isAccountAuthError(failure))`（TeamStore→CloudAuth import 无环，实查 CloudAuth 仅依赖 url/http/Abort/Crypto/Keys/SecureStore）。③ **PairPage.ets**：云登录卡整段（Pair.tsx:174-215）——needsSignIn/authIssuer/providers（官方三件套初值 `CLOUD_AUTH_PROVIDERS`）/cloudSession/pendingSignIn/startingSignIn 状态 + lastOffer；`pair(uri)` 重构为 RN 单 try 形态（busy 前置守卫，Pair.tsx:43-67），catch 撞 `isAccountAuthError` 记 lastOffer/空输入框回填/亮卡/`fetchRelayAuthInfo(parsedServer)` 探 issuer（Pair.tsx:51-60）；`reload`（挂载 + `onCloudAuthUiChange` 订阅 + seq 守卫，登录落定自动续接原配对 Pair.tsx:95-101）；`discover`（needsSignIn||pending 时 fetchCloudAuthProviders）；`startSignIn`（beginCloudSignIn→startAbility 拉浏览器，resolvedOffer 链 link||lastOffer||pending||offer，深链 offer 已在 aboutToAppear 进 editUri/lastOffer 链尾覆盖）；`handlePendingCompleted` 续接配对；卡片形状 hover 底/radius.card/padding 12/间距 10，已登录行 + 退出登录 pill + 未登录 Flex wrap provider pills + compact CloudSignInPending。④ **错误文案**：新增 `pairingErrorText` = RN `errorText`（link.ts:715-722）——`ACCOUNT_AUTH_*` 三码给 zh（i18n.ts:358-360 原词，与 AccountPage 同源 Record）；`pairingErrorResource` 把 NOT_PAIRED/PAIRING_REJECTED 从 host_offline 组移入 rejected 组（error_rejected 诚实文案，R16-B1 注释保真）；主页面可读状态走既有 common/Errors.ets（NOT_PAIRED 已映射 error_rejected，ChatPage 横幅承载）。⑤ **D-068 登记**（04 台账）：含四条已知偏差——provider pills 无品牌图标（鸿蒙无 CloudProviderIcon 资源，同 AccountPage 文本先行）、reload 的 `t(authErr)` 落为 `signInErrorText(authErr)`（带兜底，AccountPage 同形）、退出登录 fire-and-forget 补 `.catch` 防崩、RN link.ts `subscribeCloudAuth`（云登录态变化立即重拨）不在 US11 spec 范围。⑥ **验证**：`arkts_check` 两文件 0 错误；`devecocli build` BUILD SUCCESSFUL（8.26s，仅既有 px2vp/animateTo 弃用告警）；05 A-17 翻 ✅（证据 D-068），统计行 ✅ 91→92 · ⬜ 19→18。

## Phase 10: User Story 12 - 扫码配对 ScanKit (Priority: P2)

**Goal**: 相机扫码识别 `dsbot://pair` 自动配对；权限拒绝回退手输。
**Independent Test**: 扫码后自动进入配对流程。

- [x] T044 [US12] 新建 `entry/src/main/ets/common/Scanner.ets`（ScanKit 扫码组件封装：识别 URI、相机权限/不可用降级）
  - 纪要（T044）：① **形状裁定（D-069）**：RN PairCamera 是页内 260×260 预览卡 + useCameraPermissions 降级按钮；鸿蒙 `startScanForResult` 是全屏模态系统扫码页（帧解析/取景器/回调全归框架，D-067 第 1 点），页内无预览帧可嵌——落成**模块级门面** `scanQrCode()`，与 A-02 已真机验证的既有调用路径等价（调用点从 PairPage 内联迁入）。② **权限流程**：`requestPermissionsFromUser`（RN `requestPermission()` 对位，已授权幂等放行/未授权弹系统框；module.json5 既有 user_grant + camera_reason 承载 reason/usedScene），拒绝（含不再询问）→ `denied` 哨兵。③ **ScanOutcome 哨兵**（判别联合摊平，永不 reject）：`uri`（识别成功唯一信号）/`denied`（权限拒）/`failed`（上下文未就绪、相机不可用、用户关闭扫码页）；三者全空 = 取消/空结果静默回退。④ **识别结果透传**：只回 URI 字符串（RN `onScan(data)` 同形），解析归 `data/Pairing.ets`，扫码层零校验（D-067 第 3 点）。⑤ **验证**：`arkts_check` 0 错误；`devecocli build` BUILD SUCCESSFUL（2.38s，仅既有告警）。
- [x] T045 [US12] `entry/src/main/ets/pages/PairPage.ets` 相机扫码入口（识别结果复用 `data/Pairing.ets` 解析；权限拒绝提示后回退手输/粘贴）
  - 纪要（T045）：① **scan() 改接门面**：删内联 `scanBarcode.startScanForResult`（及 ScanKit import），改 `scanQrCode()`——`uri` 非空 → `this.uri` 赋值 + `pair(uri)` 复用 `data/Pairing.ets` 既有解析链；`denied||failed` → `pair_camera_unavailable`（「相机不可用或权限被拒，请改用粘贴链接。」）提示后回退手输/粘贴；取消/空结果静默（旧实现把取消也当「相机不可用」提示，RN 页内预览无取消概念，按不误报收口，D-069 第 3 点）。② **busy 门控**：scan() 入口自查 busy（RN `busy` 时把 `onBarcodeScanned` 置 undefined 的对位；系统扫码页模态一次 resolve，无连发回调）。③ **RN「使用相机」降级按钮不复刻**：系统扫码无页内预览帧可降级，权限请求入口就是「扫描二维码」按钮本身；拒绝后才提示回退（RN 拒绝时仅保留按钮无文案，此处多一句提示属增强，D-069 第 2 点）。④ **验证**：`arkts_check` PairPage+Scanner 双文件 0 错误；`devecocli build` BUILD SUCCESSFUL（2.38s）；05 A-03 🟡→✅（证据 D-069，设备扫码回归归验证批次），统计行 ✅ 92→93 · 🟡 20→19。

## Phase 11: User Story 6 - 侧栏拖拽排序 (Priority: P2)

**Goal**: 置顶会话与分区长按拖拽重排，事务性保存、重启保留。
**Independent Test**: 拖动置顶项到新位置生效，重启后顺序不变。

- [x] T046 [US6] `entry/src/main/ets/view/SidebarList.ets` 对齐 `mobile/src/screens/TeamList.tsx` + 拖拽重排（intent-based pin-order 移动、事务性保存、长按+拖动手势）——已实现：`data/SidebarOrder.ets`（180 行）1:1 移植 `shared/conversation-order.js`（activityTime/comparePinOrder/orderConversations/reorderIdList）；`SidebarList.ets`（555 行）置顶组走原生 `ForEach.onMove`（长按浮起/让位/落位动画），落手映射桌面 `onDropRow`（target=拖前[to]、position=to>from?'after':'before'），本地 splice 预览 + `@Monitor(store.revision)` 收敛；intent 只发 `MgmtApi.pinOrder(moveId,targetId,position,sectionId,baseOrder)`（`pin-order` 端点，host 事务落盘）；未置顶/Agent/磁贴不可拖。对拍单测 `SidebarOrderParity.test.ets`（119 行）。`arkts_check` 3 文件 0 错误；差异登记 D-070，03 契约补 B.7 `pin-order`。

## Phase 12: User Story 7 - Deep View 0.4.0 (Priority: P2)

**Goal**: 聊天视图按 Deep View 0.4.0 引擎渲染。
**Independent Test**: 电脑端输出带视图回复，渲染/提交/关闭与 RN 对拍。

- [x] T047 [US7] `entry/src/main/ets/view/ShownView.ets` 对齐 `mobile/src/screens/chat/view.tsx` v0.4.12（±355）并引入 `ui/DeepViewCard.tsx`（195 行）卡片结构；`view/Markdown.ets`/`view/ChatItems.ets` 联动 inline-views 变更（±127）——已实现：`view/ShownView.ets`（~2500 行）补齐 RN `Node` switch 缺失节点（badge/image/steps/tabs/input/flow·math·map）+ `choice` 升级 `BlueprintChoice`（multi/allowCustom）+ `options` 补 allowCustom；`view/DeepViewCard.ets`（377 行，T022 已落，本轮核对 1:1）；`data/InlineViews.ets` 追加 `inline-views.ts:123-190` 五个纯函数（toggleOptionSelection/applyCustomOptionText/effectiveOptionSelection/applyChoiceCustomDraft/initialChoiceCustomDraft）；`ViewInputs` 增 setList 支持多选值随 view-reply 带出。未完成登记 D-071：markdown deep-view fence 渲染（依赖 deep-view DSL 编译器）、markdown 图片 PhotoActions、图表 scatter/pinned/菜单、草稿持久化。`arkts_check` 5 文件 0 错误。

## Phase 13: User Story 8 - 多主题 (Priority: P2)

**Goal**: `palette(dark, {theme, accent, themes})` 多主题；设置外观区跟随 RN。
**Independent Test**: 电脑端切换主题/强调色，鸿蒙端浅/深分别取对应 token 即时生效。

- [x] T048 [US8] `entry/src/main/ets/common/Theme.ets` ← `mobile/src/ui/tokens-core.ts`（87 行）+ `tokens.ts`（±95）：palette 新签名与 token 表；`entry/src/main/ets/data/TeamStore.ets`/`Merge.ets` 解析 `prefs.themes`——已实现：新建 `common/ThemePalette.ets`（~360 行）1:1 移植 `shared/theme-palette.js`（BUILT_IN_THEMES 5 套×light/dark×8 色、resolveThemes/cleanTheme/USER_THEME、derivePaletteTokens、accentIn/darkAccent/accentInk/rgba/luminance/contrast）+ `themedPalette()` 把新 token 映射回既有 `Palette`（向后兼容旧调用点）；`Models.TeamPrefs` 增 `themes` + `Parse.parseTeamPrefs` 解析；`AppState` 增 setTeamTheme/clearTeamTheme + colors() 灰度跟随（电脑端显式设主题才生效，D-072）；`TeamStore.applyState` 下发、断开复位。`arkts_check` 6 文件 0 错误。**收口（2026-12-17）**：按 1:1 方针取消 D-072 灰度——`colors()` 无条件走 `themedPalette`（空主题名回退 deepseek，同 RN `?? themes.deepseek`），删除 `teamThemeReady` 开关，新增 palette 按 key 缓存（避免 build 内高频重建主题表）；数值与 RN `derivePaletteTokens(deepseek)` light/dark 全项对拍一致，真机截图走查通过（见 D-079）。
- [x] T049 [US8] `entry/src/main/ets/pages/settings/SettingsHomePage.ets` 外观区对齐 `mobile/src/screens/Settings.tsx` v0.4.12 的主题选择 UI——核对结论：RN v0.4.12 `Settings.tsx:83-84` 外观仍是 system/light/dark 三档 `Choice`（本地明暗偏好），**移动端无主题列表/accent 选择器**；主题名/accent/自带主题属电脑端 team prefs，手机随 T048 引擎自动跟随。`SettingsHomePage` 外观区保持三档 + 加注释说明（persist 写本地 Prefs.theme 明暗）；无代码逻辑改动。差异 D-072 第 5 点。

## Phase 14: User Story 9 - 更新通道与 Release Notes (Priority: P2)

**Goal**: semver 状态机（关 H-07）、Stable/Alpha 通道、ReleaseNotesModal（关 H-09）、安装跳应用市场（D-001）。
**Independent Test**: 模拟版本高/低/等，提示行为与 `app-update-store.test` 对拍；首启/升版弹 Release Notes。

- [x] T050 [US9] `entry/src/main/ets/services/UpdateService.ets` ← `mobile/src/team/app-update-store.ts` + `app-update.ts` v0.4.12（semver 比较、白名单、节流、下载中/可安装状态、Stable/Alpha 通道规则、Alpha→同核 Stable 升级、safeHttpsUrl 校验）
  - 纪要（T050）：**落点拆分**：`services/UpdateService.ets` 保持原职责（电脑端 `update-check` 端点 + 跳应用市场，页面既有 DS Bot/DSH 段在用，未改）；手机自身更新引擎新建 `services/AppUpdate.ets`（~1200 行，与 RN 两文件同构；`AppUpdatePage` 同时消费二者，D-073 第 2 点）。① **纯逻辑 1:1**：semver 解析/比较（RN BigInt → 数字串「长度+字典序」任意精度比较，结果等价）、`isNewerVersion`/`isEligibleVersion`（stable 拒 prerelease；alpha 收更新 prerelease 与同核 stable 转正）/`isPrereleaseVersion`/`defaultUpdateChannel`/`normalizeUpdateChannel`；`isSafeUpdateUrl`（https 或 dev loopback http、禁凭据/空白/控制字符/超长）、`normalizeMirrorBase`、`parseSha256Sums`、`parseGitHubDigest`、`parseReleaseMirrorUrl`、`stripDownloadTable`、`formatMegabytes`。② **保留 RN 怪癖**：`isPrereleaseVersion('bogus') === true`（`undefined !== null`）→ 未知版本默认 alpha，对拍向量据此对齐。③ **状态机**：`AppUpdateStore`（`@ObservedV2`+`@Trace state`）——manual 同步翻 `checking` 防连点、非 manual 快照水合（`parseSnapshot` 版本/通道/镜像三重校验）+ `AUTO_CHECK_INTERVAL_MS=4h` 节流、代数令牌 `checkGen/activeCheckGen` 让保存镜像/切通道作废在途检查、`unchanged` 按已有 release 回 available/up-to-date、失败→`error`。④ **可注入端口** `AppUpdatePorts` 供 T052 无网络对拍。⑤ **平台差异（D-073）**：无 download/install 原生链路→`install()` 只拉起应用市场（保留 `installing` 过渡后回 `available`，`downloading`/`ready` 不可达）；资产名 `harmonyHapName()`、镜像清单 `latest-harmony.json`/`alpha-harmony.json`；网络用 `@kit.NetworkKit` http（15s、读 etag、destroy；final URL 不可见）；RN 无「不再提示」→ 新增 `dismiss()` + prefs `updatePromptedVersion`。⑥ **prefs**：`Models.Prefs`+`Store.ets` 增七个更新键（前六与 RN 同名）。⑦ **页面**：`AppUpdatePage.ets` 顶部改为 RN `AppUpdate.tsx` 内容（当前版本/状态/主按钮/更新内容/错误）+「更新偏好」段（自动检查、Stable/Alpha、下载镜像行内编辑、立即检查、打开发行页），保留既有电脑端 DS Bot/DSH 段。⑧ `arkts_check` 0 错误；`devecocli build` BUILD SUCCESSFUL。
- [x] T051 [US9] Release Notes 弹层对齐 `mobile/src/ui/ReleaseNotesModal.tsx` + `team/release-notes.ts` v0.4.12（赞助块、Alpha 预发布、「不再显示」落盘；落点 `entry/src/main/ets/pages/AppUpdatePage.ets` 及新弹层组件）
  - 纪要（T051）：① `data/ReleaseNotes.ets`（~600 行）：`RELEASE_NOTES_SEEN_KEY`（`dsbot.release-notes.last-seen-version`，落 SecureStore）、`parseSemver`/`cleanSemver`/`compareSemver`/`isNewerRelease`、`getReleaseEntry`（精确优先、prerelease 回退 base）、`pendingReleaseVersions`、`selectReleaseNotes`（zh-TW→zh→en/zh→en/其他→精确→base→en→首个）、`safeHttpsUrl`（url.URL 校验 authority）、`seedFreshInstallReleaseNotes`/`checkMobileReleaseNotes`。② 数据 `data/ReleaseNotesData.ets`（36 版本 zh/en 逐字）由 `tmp/gen-release-notes-ets.mjs` 从 RN `release-notes-generated.js` 机械生成。③ 弹层 `view/ReleaseNotesSheet.ets`（~470 行）：遮罩+居中卡片（maxWidth440/maxHeight82%/radius16/0.5px）+ 标题/日期/× + 滚动正文 + 赞助块（标题+「赞助」标签+正文+外链）+ 底栏（完整更新日志/知道了）；RN `<Modal>` → `bindContentCover`（ALPHA）。④ **任务书与 RN 不符按 RN 为准（D-074）**：RN 弹层没有「更新/稍后/不再显示」按钮（「不再显示」= 打开即写 `last-seen-version`）、正文是纯文本非 markdown、无独立 Alpha 标记。⑤ 入口：关于页「发行说明」行（RN settings-pages:787）、`AppUpdatePage`「本版本的发行说明」行；**自动 host 补接线**（RN v0.4.12 的 `checkMobileReleaseNotes` 无调用点）：`Index.bootstrap` 用 `loadIdentityWithMeta().existed` 调一次，命中弹一次。⑥ RN zh 缺 5 条弹层文案按 T035 先例补语义中文。⑦ `arkts_check` 0；`devecocli build` BUILD SUCCESSFUL。
- [x] T052 [US9] `entry/src/ohosTest/ets/test/` 新增对拍用例：更新状态机（版本比较/节流/通道/不重复提示，期望值 Node 跑 RN `app-update-store.test` 生成）
  - 纪要（T052）：D-017 机制第五次落地。① 生成器 `tmp/gen-us9-parity.mjs`（Node 24 `--experimental-strip-types`）：`app-update.ts` 零剥离；`app-update-store.ts` 只 mock react/react-native/expo-constants/`../store.ts`/`./app-update-native`，`./app-update.ts` 转发真实现（仅替换 `checkAndroidUpdate` 网络入口）；`release-notes.js`+`semver.js` 零剥离。产出 `tmp/us9-parity.json`（唯一来源）+ `US9ParityData.ets`（同一对象机械生成）。② 覆盖：semver 19、通道 17、通道名归一 6、`safeHttpsUrl` 18、镜像 6、SHA256SUMS 7、剥离 2、大小 6、Notes pending 9/entry 5/select 7/外链 7/semver 5/compare 6、状态机 6 场景（manual/节流 networkCalls=0/保存镜像作废在途/切通道复位/无更新/失败）。③ 等价映射：RN 水合 `ready` → 鸿蒙 `available`（无本地 HAP 缓存），断言用 `mapPhase()`。④ 鸿蒙新增语义单测：`dismissSuppressesRepeatPrompt`、`installOpensMarketplaceInsteadOfDownloading`（期望非 RN 产物，注释标明）。⑤ `List.test.ets` 第 11 套件；`devecocli build --modules entry@ohosTest` BUILD SUCCESSFUL（OhosTestCompileArkTS 2.2s）。

## Phase 15: User Story 10 - 「需要你」页扩展 (Priority: P2)

**Goal**: NeedsYou 页 ±780 行对齐：连接器入口、CompactAction、分组色、离开动画、空态。
**Independent Test**: 有待办逐项核对；无待办显示空态。

- [x] T053 [US10] `entry/src/main/ets/pages/NeedsYouPage.ets` 对齐 `mobile/src/screens/NeedsYou.tsx` v0.4.12 全量（onOpenConnector 入口、CompactAction、groupDot/TagColor、useLeaving 离开动画、useClock、EmptyState）
  - 纪要（T053）：工作区先整读（`git diff` 仅头注 3 行、无实质实现），随后整页重写（302 → ~1100 行）。① 结构 1:1：`SheetHeader`（完成）+ 分段「等你处理/新回复」（带计数）+ 来源药丸（16 头像+名字，`sources>1` 才出）+ 分组卡流（6px 分组点/标题/剩余计数）+ 卡片（20 头像/名字/中点/分组色标签/中点/相对时间；右侧「在聊天中查看」或「已处理」）+ 空态。② 卡体复用 PendingCards：`NeedsYouBody` 按 kind 分派到 Approval/ComputerAsk/Question/ShownViewCard(bare)/Secret/Connector/Mail/Handoff/Learning；`room-paused`/`blocked` 用新 `CompactAction`（busy 门控+错误行），调新增 `UpdateApi.resumeRoomPause(roomId)`/`resume(botId,sessionId,roomId)`。③ useLeaving：离开条目以 0.52 原位留 900ms（右侧「已处理」+摘要），`scheduleGoneCleanup` 定时移除、回来的从 gone 撤销；卸载清定时器。④ useClock：60s 内有更新→1s 否则 15s，`restartClock()` 重排、卸载清 interval。⑤ groupDot/TagColor：decide→xiang/fix→danger/其余 accent；tag 色 decide 固定 `#ffb74d/#b26200`。⑥ `data/Pending.ets` 追加：`inboxTag`/`inboxTagText`（RN zh 仅 Approval→审批、Question→提问）、`cleanInboxPreview`（剥四种卡答复前缀，handoffTitleOf 四档）、`inboxRoomTitle`（默认名 `You…`→「你…」）、`inboxHasOwnAction`（14 种 kind 逐一对 RN 判定；blocked 原生恒真）。⑦ 已读：新建 `data/Seen.ets`（1:1 `team/seen.ts`：`dsbot.seenAt`、mergeHost 只增、dirty 循环+单飞 flushing、isUnread、version 订阅）；`ChatPage.rebuildItems()` 调 `markSeen(hostId, chatId, max(lastAt, items.time))`（RN Chat.tsx:532-541）；新回复 = `inboxUnreadRepliesOf(team,hostId,isUnread)`。⑧ 擦除/草稿：drafts Map + SensitiveWipeRegistry，四路 wipe（卸载/掉线/feed hello/退后台），`keepDrafts` 清 question:/view:。⑨ 平台映射（D-075）：SectionList→Scroll+Column；safeAreaInsets→`app.safeBottom`；Haptics 不移植；onOpenConnector→覆盖层内 push `SetConnectors`（无 focusId）。⑩ `arkts_check` 0；`devecocli build` BUILD SUCCESSFUL。

---

## Phase 16: Polish（横切收尾）

- [x] T054 [P] 文案核对：本轮新增用户可见字符串（Account/更新通道/附件提示/错误横幅）与 RN `mobile/src/ui/i18n.ts` v0.4.12 zh 文案一致
  - 纪要（T054）：① **核对方法**：用 Node 24 `--experimental-strip-types` 直接 import RN `ui/i18n.ts` 并 `setLang('zh')` 逐键取值，按 RN 真实查找顺序（MOBILE_SENSE→MOBILE_ZH，否则 desktop `ZH`，再否则 `MOBILE_ZH`）取「实际渲染值」——只读 i18n.ts 字面量会把被 desktop 词典覆盖的移动端条目当真值（如 `Phone app` 实际是「手机 App」而非 i18n.ts 写的「手机应用」，`Question` 实际是「追问」而非「提问」）。② **逐文件核对 10 个**：`pages/settings/AccountPage.ets`、`pages/AppUpdatePage.ets`、`view/ReleaseNotesSheet.ets`、`common/FilePick.ets`、`data/api/FileApi.ets`、`view/ChatItems.ets`、`pages/PairPage.ets`（含 `resources/base/element/string.json` 错误横幅）、`pages/NeedsYouPage.ets`、`pages/settings/AboutPage.ets`、`view/CloudSignInPending.ets`（Account 嵌入件）。③ **修正 24 条**：Account「账号→账户」；AppUpdate 11 条（手机 App / 运行状态 / 已是最新版本 / 有新版本 {v} / 更新失败 / 新内容 / 偏好设置 / 恢复默认 / 重新检查 / 打开发布页 / 发布说明）；About 4 条（手机 App / 发布说明 / 许可 / 仓库）；ReleaseNotesSheet 3 条（v{v} 更新内容 / 发布说明 / 当前版本暂无更新说明。）；NeedsYou 2 条（页头「收件箱」、空态统一「没有等你处理的事」）；`data/Pending.ets` 段落「Bot 的建议」+ `inboxTagText` 完整真值表 14 项（纠正 D-075「其余回退英文键」的误判，`Question` 为「追问」）；Pair 错误横幅 7 条资源按 RN zh 重写。④ **不改的**：`FileApi.uploadLegacy` 的英文超限错误是 RN `upload.ts:215` 裸英文（不经 t()），保持 1:1；FilePick「每条消息最多可发送 20 个文件」、ChatItems「文件太大，无法预览」「在电脑上查看」「分享这张图片失败」「已保存到相册」等已与 RN zh 一致。⑤ 台账：04 追加 D-076（含对 D-074 第 6 点、D-075 第 7 点的更正）。`arkts_check` 0 错；两次 build 见 T057。
- [x] T055 [P] `mobile/src/ui/icons.tsx`（±57）与 `marks.tsx` 变更涉及的图标/标记跟随（鸿蒙侧 SymbolGlyph/自绘映射核对）
  - 纪要（T055）：① **增量核对**：`git diff v0.4.7 v0.4.12` 实查 icons.tsx 新增 `InboxIcon`/`ImageIcon`/`FileIcon`/`GoogleIcon`/`GitHubIcon`/`ZhihuIcon`/`CloudProviderIcon`（+57 行）；marks.tsx 仅 `client/*`→`shared/*` import 路径变化，绘制代码零变化。② **新建 `view/Icons.ets`**（~250 行）：ArkUI `Shape + Path` 照搬 RN path（`viewPort` 缩放，描边宽按 `strokeWidth×size/viewBox` 折算）——`IconInbox`/`IconFile`/`IconClose`/`IconPin`（45°）/`IconGoogle`（四色）/`IconGitHub`/`IconZhihu`/`CloudProviderIcon`。③ **落点 6 处**：`DrawerContent` 头部新增「收件箱」圆钮（IconInbox + `formatInboxBadge` 计数徽标 + 无障碍文案），删除旧「需要你」文字行（RN v0.4.12 已收进圆钮）；NeedsYou 空态 doc_text→IconInbox(22)；Account/Pair provider 药丸加 CloudProviderIcon(16/15；取代 D-061/D-068 的纯文字临时态)；Composer 文件条 IconFile、移除钮 IconClose(10)；ReleaseNotesSheet/DeepViewCard 关闭钮 IconClose(18/16)；SidebarList 置顶 emoji `📌`→IconPin(12)。④ **不建 ImageIcon**（RN 仅 iOS 内联附件菜单用，android/鸿蒙走 Alert/ActionSheet，无调用点）；RN 无「更新通道」专用图标、扫码为相机预览无图标 → 不臆造。⑤ 已知存量缺口（非本轮 delta）：`view/Avatar.ets` 未实现 RN Avatar 的 ?/工作点/主 Bot 星角标（`data/WorkMarks.avatarBadge` 已移植但未接线），列入 D-077 风险另开批次。
- [x] T056 残留清理：删除 Dock 相关死引用后全工程扫描未使用 import/死导出/死资源（沿 D-041 审计方式收敛）
  - 纪要（T056）：① **审计方式**（沿 D-041）：脚本按 import 语句取本地名并在文件其余部分计词、导出符号全工程计词、私有成员文件内计词、文件被 import 计词；**引用判断纳入 ohosTest**；**排除 `*Builder`**（router_map.json 的 buildFunction 注册，不写代码引用）。② **Dock 残留**：源码 grep 仅剩解释性注释（ChatPage「T023 起替代 Dock」等），无代码引用；`view/Dock.ets`/`DockCards.ets` 早已删；构建缓存里的旧产物不计。③ **删除未使用 import 11 处**：ChatPage(LearningProposal)、BotDetailsPage(ChatRouteParam)、NeedsYouPage(FontSize, Space)、DiagExport(CrashRecord)、CryptoKAT.test(hilog/noiseNonce/transportNonce/generateX25519/concatBytes)、US2Parity.test(ChatItem)。④ **删除 Harmony 自造死导出 9 个**：`DeepLink.isAuthCallbackLink`/`LINK_AUTH_CALLBACK`（Index 直接走 parseMobileAuthCallbackUrl）、`FilePick.DRAFT_STATUS_READY`、`Pending.pendingInGroup`、`ReleaseNotes.releaseNotesLocale`、`WorkMarks.isRunningState`、`AppUpdate.LATEST_RELEASE_API_URL`/`PHASE_DOWNLOADING`/`PHASE_READY`/`logUpdateState`（连带去 hilog import）。⑤ **保留并说明（RN 同源 API，现无鸿蒙调用点，按 D-041「不得盲删」）**：`Pending.botHasPending/roomHasPending`（RN TeamList 群行 waitDot 用，属将来接线）、`Pending.dockFocusKeyOf`、`WorkMarks.avatarBadge/isBrowserHandoff`、`FileApi.photoUri`、`FileApi.PHOTO_UNAVAILABLE_*`（完整枚举）、`link/Frames.ConnectIncomingPayload/ControlErrorPayload/isBinaryReply`。⑥ **死文件 0**（主模块 108 + ohosTest 均可达）；**死资源 0**（string.json 41 条全被 `app.string.`/`$string:` 引用，color/media 均被 module.json5 引用）；死私有 0。⑦ **03 台账回写**：L3-20 由 Dock 改为 PendingCards/DeepViewCard（T024 删除单元），L3-24 由「未开始」改为 Icons.ets + ReleaseNotesSheet 已完成。⑧ 终态扫描：未使用 import 0 / 死导出仅剩路由 Builder / 死私有 0。
- [x] T057 全量 `arkts_check`（fix 模式）修复至 0 error——已完成（117 文件 0 error）。**收口追加（2026-12-17）**：全工程弃用告警清理——`px2vp` 9 处（EntryAbility 封装 `toVp()`、ChatItems/ShownView/ChatPage/Index 改 `display` 密度等价换算）、全局 `animateTo` 4 处（AppDrawer → `getUIContext().animateTo`）、`getContext` 7 处（ChatPage/Composer/ChatItems/PairPage → `getUIContext().getHostContext()` + 判空）、`AlertDialog.show` 2 处（MemoryPage/SecretsPage → `showAlertDialog`）、`ActionSheet.show` 1 处（Composer → `showActionSheet`）、`getStringSync(Resource)` 3 处（Errors/ChatPage/PairPage → `getStringSync(r.id)`）。clean 重建 BUILD SUCCESSFUL、部署 Smoke PASS、ohosTest 118/118 全绿。残余仅 "Function may throw exceptions" 静态提示（SDK 调用点存量，每轮构建轮换显示 7 条，未逐点包裹 try/catch）
  - 纪要（T057）：① `arkts_check files:["E:\\ai\\DS_Bot"]`（fix 默认开）**117 文件 0 error**（新增 Icons.ets；本轮修复 1 处：Icons 的 `@Param size` 撞 `CustomComponent.size` → 改名 `markSize`；ReleaseNotesSheet Row `alignItems` 误用 HorizontalAlign → VerticalAlign）。② `devecocli build clean` + `devecocli build`：**BUILD SUCCESSFUL**（17.5s），告警 8 条 = px2vp 弃用 3 + animateTo 弃用 4 + Index.ets:77「Function may throw exceptions」1（既有，非本轮）。③ `devecocli build --modules entry@ohosTest`：**BUILD SUCCESSFUL**（6.4s），告警 5 条均为「Function may throw exceptions」（既有 API 调用），0 error。④ 产物 `entry/build/default/outputs/default/entry-default-signed.hap` 正常落盘。

---

## Phase 17: Verification

<!-- verification_scope: build-only -->

**Purpose**: 构建、部署验证（用户已选定 build-only，不跑逐项 UI 验证）。

- [x] T058 构建工程并修复全部编译错误（`devecocli build`，修复→重建循环至 BUILD SUCCESSFUL）
- [x] T059 部署到设备/模拟器（`devecocli run --skip-build`）
- [x] T060 运行 ohosTest 单测（`aa test`，期望全绿 0 Failure 0 Error，含本轮新增对拍用例）
  - 纪要（T058~T060）：① `devecocli build clean` + `devecocli build` **BUILD SUCCESSFUL**（17.6s，32/33 task 实执行；`arkts_check` 117 文件 0 error；告警 8 条均为既有 deprecated/throws）。② 设备：模拟器 `Mate 90 Pro`（hdc 127.0.0.1:5555）自动拉起，`devecocli run --skip-build` **start ability successfully + Smoke: PASS**（修复后二次部署同样 PASS）。③ ohosTest：`devecocli build --modules entry@ohosTest` BUILD SUCCESSFUL；`hdc install` + `aa test -b io.github.fei2411.dsbot -m entry_test -s unittest OpenHarmonyTestRunner` 首轮 **118 run / 6 Failure / 112 Pass**，修复后重跑 **118 run / 0 Failure / 0 Error / 118 Pass**。④ 首轮 6 个失败的定性与修复：`relayHttpOrigin` 由于 ArkTS `url.URL.origin` 只读且在解析期定型（`protocol` setter 不生效），wss→https 后仍返回 `wss://…`，导致自托管 relay 的 issuer 信任判定全部 fail-closed——**实现缺陷**，改为按 `scheme + host` 手工拼装（同时修好 `CloudAuthUrlParity.httpOriginTable/trustedTable` 与 `CloudAuthClientParity.resolveRelayTokenIssuerBranches` 共 4 个用例）；`parseMobileAuthCallbackUrl` 依赖 `URLParams.get()` 返回 null，实测缺键返回空/undefined，导致 `state` 单参数回调被误判为合法——**实现缺陷**，新增 `nonEmptyParam()` 收口（同时用于 `takeWebAuthCallbackParams`）；`accessTokenRefreshSemantics` 用例把「并发强刷」写成了两个串行 `await`（tokenHits=2 属正确行为）——**用例缺陷**，改为先发起两个 Promise 再 await；`US9Parity.dismissSuppressesRepeatPrompt` 未等 `dismiss()` 的 fire-and-forget prefs 落盘就断言——**用例缺陷**，补 3 个微任务 tick。

---

## Phase 18: 收尾补漏（D-077 / D-071 存量缺口，D-080~D-083）

> 不属于原 delta；是 05 台账已登记的「已知缺口」关闭批次。验证仍归 `spec-verify`。

- [x] T061 `view/Avatar.ets` 三类角标 + `MainStarIcon`；`data/WorkMarks.ets` 补 `badgeOf`/`botMarkState`；接线 SidebarList（Main 磁贴/Bot 行）、ChatPage 胶囊、BotDetailsPage、ActionRow（D-080）
- [x] T062 `view/SidebarList.ets` 群行 `roomHasPending` 等待点 + 成员工作绿点（RN TeamList 18×18/-2/3px 描边）（D-080）
- [x] T063 `view/Markdown.ets:MdImage` 点图全屏 + PhotoActions（复用 ImageSave；远端 external 说明）（D-081）
- [x] T064 `view/ShownView.ets:BlueprintChart` scatter 元组表、pinned 淡化/读数、`IconMore` 菜单（View as table / 复制为 CSV）、kind 映射（D-082）
- [x] T065 `data/DraftState.ets` 补 `draftKeyOf`；ShownViewCard inputs/Options/Form 按 `view:${sessionId}:${identity}` 读写穿，提交/关闭 clearDrafts（D-083）
- [x] T066 `entry/src/ohosTest/ets/test/FollowupParity.test.ets` + `List.test.ets` 注册；生成器 `tools/parity/gen-followup-parity.mjs`（Node 直跑 RN badge.ts/mark-states.js/draft-state.ts）→ `tools/parity/followup-parity.json`

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup（Phase 1）**: 无依赖，立即开始
- **Foundational（Phase 2）**: 依赖 T001；**阻塞所有实现**（台账先行是既定同步流程）
- **US5（Phase 3）**: 依赖 Phase 2；是所有联网 story 的地基
- **US1/US2/US3/US4（Phase 4~7）**: 依赖 US5（协议层）；US2 依赖 US1 的 ChatPage 尾部结构；US3 的 staged-send 依赖 US1 的 outbox
- **US13（Phase 8）**: 依赖全部 P1 story 完成（状态翻转需要证据）
- **P2 stories（Phase 9~15）**: 各自独立（文件互不相交），依赖 US5/US1 的地基
- **Polish（Phase 16）**: 依赖全部 story
- **Verification（Phase 17）**: 最后执行

### User Story Dependencies

- US5（link 协议）→ US1（重连语义）、US3（二进制 RPC）、US4（JWT）、US11（终端拒绝）
- US1（outbox/tail）→ US2（卡片区挂接聊天流）、US3（staged-send 并入发送路径）
- US13 → 全部（收口性质）
- 其余 P2 story 相互独立

### 📊 Dependency Graph

```mermaid
graph TD
    T001-->T002-->T003
    T003-->T004
    T004-->T005
    T005-->T006
    T006-->T007
    T007-->T008
    T008-->T009
    T009-->T010
    T010-->T011
    T011-->T012
    T012-->T013
    T013-->T014
    T014-->T019
    T014-->T022
    T019-->T020
    T013-->T026
    T026-->T027
    T027-->T028
    T028-->T031
    T028-->T032
    T031-->T032
    T032-->T033
    T013-->T034
    T034-->T036
    T036-->T037
    T037-->T038
    T038-->T039
    T014-->T040
    T039-->T040
    T033-->T040
    T040-->T041
    T041-->T042
    T042-->T043
    T043-->T044
    T044-->T045
    T045-->T046
    T046-->T047
    T047-->T048
    T048-->T049
    T049-->T050
    T050-->T051
    T051-->T052
    T052-->T053
    T053-->T054
    T054-->T056
    T056-->T057
    T057-->T058
    T058-->T059
    T059-->T060
```

> 注：Mermaid 图表达**推荐执行序**（US5 地基 → P1 链路 → US13 收口 → P2 → Polish → 验证）。
> 实际可并行的任务见下方并行表——P2 各 story（US6/US7/US8/US9/US10）文件互不相交，
> 单代理执行时按编号顺序即可，多代理时可按并行表并发。

### ⚡ Parallel Execution Guide

| Phase | Tasks | Required Files | Execution Notes |
|---|---|---|---|
| US5 内部 | T005, T006, T007 | Noise.ets / Transport.ets / UpgradeReject.ets | 文件互不相交，可在 T004 后并行 |
| US1 内部 | T015, T016, T017, T018 | StreamingStore / TailModel / DraftState / ActionRow | 四个新文件互不相交 |
| US3 内部 | T029, T030 | ImageCache.ets / ImageSave.ets | 互不相交，T028 后并行 |
| US4 内部 | T035 | CloudSignInPending.ets | 与 T034 可并行 |
| P2 stories | T046, T047, T048~T049, T050~T052, T053 | SidebarList / ShownView / Theme+Settings / UpdateService / NeedsYouPage | 文件互不相交，可整体并行 |
| Polish | T054, T055 | 文案 / 图标映射 | 互不相交 |

## Parallel Example

### User Story 1

```bash
# 并行启动 US1 的四个独立新文件：
Task: "T015 新建 data/StreamingStore.ets ← chat/streaming-store.ts"
Task: "T016 新建 data/TailModel.ets ← chat/tail-model.ts"
Task: "T017 新建 data/DraftState.ets ← chat/draft-state.ts"
Task: "T018 新建 view/ActionRow.ets ← chat/action-row.tsx"

# 全部完成后再做 T019 ChatPage 接线（依赖上述四者）。
```

### Within Each User Story

- 对拍单测任务（T013/T020/T025/T033/T039/T052）在对应实现任务完成后立即执行，期望值由 Node 直接跑 RN `v0.4.12` 源码生成
- 数据层（data/）先于视图层（view/）先于页面接线（pages/）
- 每完成一个 story 编译一次（`devecocli build`）防止偏差累积

---

## Implementation Strategy

### MVP First（若中途需要交付）

1. Phase 1~2（台账）→ Phase 3（US5 link 地基）→ Phase 4（US1 聊天可靠性）即可交付「稳定连接 + 可靠收发」的最小增量
2. 其后 US2/US3/US4 依次补齐 P1 完整体验
3. P2 story 与 Polish 完成后进入 Verification

### Incremental Delivery

1. 台账（05/03）→ 2. US5 协议 → 3. US1 收发 → 4. US2 卡片 → 5. US3 附件 → 6. US4 登录 → 7. US13 收口 → 8. P2 stories → 9. Polish → 10. 验证

---

## Notes

- 行为契约权威：RN `v0.4.12` 源码；禁止自造行为，平台差异走 T041 台账登记（04-divergence-log）
- 鸿蒙 ArkTS 坑清单见 `docs/migration/00-current-state.md` §6，实现期先读（V2 状态管理、`@Builder` 按值传参、placeholderColor、NavDestination 双头等 30+ 条）
- 版本号算法与「跟随 `ds-bot/package.json`」规则为既定决策
- [P] 任务 = 不同文件、无未完成依赖
- 每 story 完成后立即编译一次；Commit 在 story 粒度进行

---

## Summary Report

- **总任务数**: 60（T001~T060）
- **Per-story**: US5=10, US1=7, US2=5, US3=8, US4=6, US13=3, US11=1, US12=2, US6=1, US7=1, US8=2, US9=3, US10=1, Setup/Foundational=3, Polish=4, Verification=3
- **并行机会**: 见并行表（约 14 个任务可并行）
- **独立测试标准**: 每个 story 的 Independent Test 均可在不依赖其他 story 的前提下验证（US5 协议对拍、US1 断网发消息、US2 卡片渲染、US3 附件回显、US4 登录流程等）
- **建议 MVP 范围**: Phase 1~4（台账 + link 地基 + 聊天可靠性）
- **格式校验**: ✅ 全部任务 `- [ ]` 开头、ID 唯一递增、story 任务带 `[USx]`、Setup/Foundational/Polish/Verification 无 story 标签
