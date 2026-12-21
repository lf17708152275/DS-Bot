# 05 · 功能复刻清单（Feature Parity Matrix）

> **目的**：一比一跟踪 Android（React Native）→ HarmonyOS NEXT（ArkTS/ArkUI）的功能对齐情况。
> 后续安卓发版时，先按本文 §6 的流程补行，再改代码；**不要把「文件已迁移」误当成「功能已完成」**。
>
> 配套文档：
> - `03-contract-map.md`：迁移单元与 88 个 RPC 端点（技术契约）
> - `04-divergence-log.md`：差异决策（哪些是 bug、哪些是平台限制、哪些不做）
> - `00-current-state.md`：当前水位与验证证据

---

## 1. 基线与版本

| 项 | 当前值 | 说明 |
|---|---|---|
| 安卓源仓库 | `E:/ai/ds-bot/DS-Bot` | 功能对比的**唯一事实源** |
| 安卓基线 commit | **`e818174f1d48b06150989ee21239c2ed5bf05e66`** | 2026-12-21 实测 `git rev-parse v0.4.15^{commit}`（v0.4.15 同步批次起） |
| 安卓基线 tag | `v0.4.15` | `git describe --tags --exact-match HEAD`（本地 HEAD 即 `v0.4.15`） |
| 基线提交说明 | `Merge pull request #4387 from Fei-Craft/hotfix/0.4.15` | 提交日期 2026-12-20 |
| 基线工作区 | **干净**（`git status --short` 无输出） | 说明：当前 diff 只包含已提交改动 |
| 安卓版本号来源 | `ds-bot/package.json` 的 `version` | `mobile/app.config.js` 读取它，不读 `mobile/package.json` 的 `0.1.0` |
| 安卓 versionCode 算法 | `((major*1000+minor)*1000+patch)*100 + (pre ?? 99)` | `0.4.7` → `400799`；预发布 `0.4.0-rc.1` → `400000 + 1` |
| 鸿蒙版本号 | **`0.4.15` / `401599`** | 2026-12-21 对齐 v0.4.15（D-113）；`AppScope/app.json5` |
| 鸿蒙代码水位 | 149 个 `.ets` / 67899 行（非空行）/ 28 条路由 / 196 个单测（49 文件） | 2026-12-21 v0.4.15 批 + D-117~D-119 实测 |

### 1.1 基线历史（只追加，不覆盖）

| 记录日期 | 安卓 tag | 安卓 commit | 提交日期 | 鸿蒙对齐版本 | 说明 |
|---|---|---|---|---|---|
| 2026-12-06 | `v0.4.7` | `75ad7f7bd45573c1ed2c9b58dcd41f790c9eb104` | 2026-12-04 | `0.4.7 / 400799` | 当前功能台账基线；工作区干净 |
| 2026-12-15 | `v0.4.12` | `f45bf59c9820616ed0d774d96eb2dc28f51a9288` | 2026-12-11 | `0.4.12 / 401299` | 新基线；工作区干净；`git describe --tags HEAD` = `v0.4.12`；2026-12-16 对齐完成（T040，pack.info 实查） |
| 2026-12-20 | `v0.4.14` | `473d9381a4c32d4b1a3bec792da1d54aae2a21b5` | 2026-12-19 | `0.4.14 / 401499`（T046 落盘） | 新基线；`git describe --tags --exact-match HEAD` = `v0.4.14`；765 提交 / 653 文件 / +164198 −19896；手机相关 95 文件（spec 盘点口径），实测 `mobile/` 80（+14615/−596）、`ds-bot/src/shared` 6（+894/−9）、`ds-bot/src/deep-view` 5（+608/−18）、`ds-bot/src/client` 83（含桌面共用）；`link/` 仅 `README.md`（+39/−23，无代码变更） |
| 2026-12-21 | `v0.4.15` | `e818174f1d48b06150989ee21239c2ed5bf05e66` | 2026-12-20 | `0.4.15 / 401599` | 本轮新基线；`git describe --tags --exact-match HEAD` = `v0.4.15`；`473d9381a..e818174f1` = 71 提交 / 174 文件（+18830/−1052）；手机相关：`mobile/src` 19 文件（+387/−36）、`ds-bot/src/shared` 3 文件（+89/−0，含 `new-part-syntax.js` 从 client 迁入与 release-notes 元数据）、`ds-bot/src/client` 20 文件（+419/−92，桌面 web 端，不移植）；`link/` 零变更；`app/` 35 文件（桌面端，不移植）；`ds-bot/src/host` 为电脑端服务端，不在鸿蒙客户端范围 |

**APK 构建点判定（D-085）**：本轮按「是否重打手机 APK」决定对齐版本，而不是按 tag 序号。

| tag | `mobile/` 相对 v0.4.12 的差异 | 判定 |
|---|---|---|
| `v0.4.12` | 0 文件 | 上一次实际对齐基线 |
| `v0.4.13` | 0 文件（桌面端版本） | **未重打手机 APK**，跳过 |
| `v0.4.14` | 80 文件（+14615/−596） | **重打手机 APK** → 手机版本 `0.4.14 / 401499` |
| `v0.4.15` | 19 文件（+387/−36，`mobile/src`） | **重打手机 APK** → 手机版本 `0.4.15 / 401599` |

> 依据：`v0.4.13` 的 `mobile/` 相对 `v0.4.12` 零差异（`git diff --name-only v0.4.12..v0.4.13 -- mobile/` 为空），
> `v0.4.14` 才命中手机源码；版本源仍是 `ds-bot/package.json` 的 `version`（`0.4.14`），
> 鸿蒙按同一 `versionCode` 算法得 `((0*1000+4)*1000+14)*100+99 = 401499`。
> v0.4.15 命中 `mobile/src` 19 文件（`release.yml` 的 APK 构建范围含 `mobile/`），
> 版本源 `ds-bot/package.json` = `0.4.15`，`((0*1000+4)*1000+15)*100+99 = 401599`。

**v0.4.7 → v0.4.12 diff 统计**（2026-12-15 实测）：

| 范围 | 非合并提交 | 文件数 | 行变更 |
|---|---|---|---|
| `mobile/src` | 69 | 106 | **+14154 / −1516** |
| `link/src` | — | 12 | **+2080 / −114** |
| 合计（mobile+link） | — | 118 | **+16234 / −1630** |

> 版本跨度 `v0.4.8`～`v0.4.12`（含 hotfix），本表按「一次对齐 v0.4.12 最终 diff」策略执行（spec A-6）。

### 1.2 后续安卓更新时的 diff 命令

```bash
cd E:/ai/ds-bot/DS-Bot

# 1. 拉到最新（只更新远程跟踪引用，不改变本地 HEAD）
git fetch origin --tags

# 2. 看当前分支相对功能台账基线改了哪些文件
git diff --name-status 75ad7f7bd45573c1ed2c9b58dcd41f790c9eb104..HEAD
git diff --stat      75ad7f7bd45573c1ed2c9b58dcd41f790c9eb104..HEAD

# 3. 只看会影响手机端功能对齐的目录
git diff 75ad7f7bd45573c1ed2c9b58dcd41f790c9eb104..HEAD -- \
  mobile/src mobile/app.config.js mobile/app.json \
  ds-bot/package.json ds-bot/src/host ds-bot/src/client

# 4. 确认新版本号来源
git show HEAD:ds-bot/package.json | grep '"version"'
```

> 新基线确认后，在 §1.1 **新增一行**，不要删除旧 commit；旧 commit 仍用于回溯历史改动。

**版本规则**：安卓升版时，鸿蒙 `versionName` 同步；`versionCode` 按同一算法计算，保证鸿蒙升级覆盖旧包。

---

## 2. 状态图例

| 标记 | 状态 | 含义 |
|---|---|---|
| ✅ | 已完成 | 有真机、编译或单测证据；证据强度写在行尾 |
| 🟡 | 部分完成 | 主链路存在，但有明确缺口；缺口必须可执行 |
| ⬜ | 未开始 | 目标文件不存在，或只有空壳 |
| 🔵 | 平台降级 | 功能保留，但受 HarmonyOS 平台限制无法对等；**安卓迭代默认不跟** |
| ⚪ | 不做 | 与 RN 无对应，或已决策放弃；原因必须链到差异台账 |

> 证据强度：`真机` > `单测` > `走查` > `编译`。只写「编译」的行，不能当作端到端完成。

**当前统计（v5.2，实测扫描，随实现更新）**：✅ 132 · 🟡 13 · ⬜ 1 · 🔵 4 · ⚪ 7，**合计 157 个功能点**（v5.2：新增 K 节 v0.4.15 —— K-01~K-06 六行 ✅（D-114~D-116）、K-07/K-08 两行 🔵 Android 明文限制不跟（D-113）；剩余 ⬜ 仅 E-09 Push Kit（明确跳过））（v5.1：补齐 B-05 聊天 LRU / C-12 其他文档预览 / C-15 传输保持 / E-11 回补窗口缓冲 / H-14 错误边界 → ✅，D-105~D-109）（v5.0 校正：把已实现却仍标未做/部分的行对齐 —— B-13 `@`提及 / B-21 尾卡模型 / B-22 行分组 / D-01·D-02·D-05·D-07（Dock 系列）/ H-11 剪贴板 / H-18 更新状态机 / H-19 Release Notes → ✅；H-12 振动 → ⚪（不移植）。仍 ⬜ 的 9 行为：B-05 聊天 LRU、C-12 其他文档预览、C-15 传输保持、E-09 Push、E-11 catch-up 缓存、H-14 错误边界、H-13 i18n 抽表、H-15 上架证书，另 1 行同域占位）（v4.3 补漏：新增 D-11/D-12 两行并 F-13 🟡→✅；D-080~D-083 关闭 D-077 头像角标/侧栏等待点与 D-071 三项；T045 后按表实测重数；H-16 Cloud 登录 ⬜→🟡→✅ —— cloud-auth-core 全量落地（D-059），待定态视图随 T035 落地（D-060），AccountPage/设置入口随 T036 落地（D-061），深链回调分发随 T037 落地（D-062），Index 回调编排随 T038 落地（D-063），对拍随 T039 落地（CloudAuthParity.test.ets 11 用例，D-064）；v4.0 登记的 v0.4.8~v0.4.12 新功能行已全部落地 —— C-16/C-17 随 T027~T032 转 ✅（发送路径/能力位接线收口），C-18/C-19/C-21 随 T029~T031 落地、C-20 staged-send 随 T032 落地，四行对拍均随 T033（US3Parity.test.ets 12 用例）转 ✅；此前登记行合计 139 与实测 138 差 1，以实测为准。T040/T041 台账收口：版本行 I-04 更新 `0.4.12 / 401299`（pack.info 实查）、A-03 补 ScanKit 决策登记（D-067）。T043：A-17 ⬜→✅（终端拒绝停重连 + 云登录卡 + 账号错误 30s 节流 + 错误文案收敛，D-068）。T044/T045：A-03 🟡→✅（Scanner.ets 门面 + PairPage 扫码入口改接，D-069；设备扫码回归归验证批次）。

---

## 3. 功能总表

### A. 启动、配对与连接

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| A-01 | 启动编排与首屏路由 | `App.tsx`、`index.ts` | `pages/Index.ets`、`EntryAbility.ets` | ✅ | 真机；未配对进 Pair，已配对进抽屉 + 栈底会话 | 0.4.7 | v2.8 |
| A-02 | 配对串解析与手动输入 | `team/pair-input.ts`、`pair-fragment.ts` | `data/Pairing.ets`、`pages/PairPage.ets` | ✅ | 真机；手动配对成功 | 0.4.7 | v2.8 |
| A-03 | 相机扫码配对 | `screens/PairCamera.tsx` | `common/Scanner.ets` + `pages/PairPage.ets` | ✅ | arkts_check 0 错 + build SUCCESS（T044/T045，D-069）：`scanQrCode()` 门面（requestPermissionsFromUser 权限流程 + ScanOutcome 哨兵 uri/denied/failed）+ PairPage scan() 改接（识别复用 `data/Pairing.ets` 解析、拒绝提示回退手输/粘贴、busy 门控）；设备扫码回归归验证批次 | 0.4.7 | v0.4.12 批 |
| A-04 | 加密链路握手 | `connection.ts:openLink` | `link/*`、`data/Connection.ets` | ✅ | 真机；Noise IK、帧、RPC 全通 | 0.4.7 | v2.8 |
| A-05 | `hello` / `state` 同步与合并 | `team/link.ts` | `data/TeamStore.ets`、`data/Merge.ets` | ✅ | 真机；32 字段全解析、分块合并 | 0.4.7 | v2.8 |
| A-06 | 设备名「品牌 型号代码 - 型号名称」 | `phone-name.ts` | `common/DeviceName.ets` | ✅ | 2026-12-06 修订；真机按系统字段生成，模拟器实测 `HUAWEI emulator`；电脑端旧配对需移除后重配才刷新 | 0.4.7 | v3.2 |
| A-07 | `dsbot://pair` 冷/热启动 | `App.tsx` | `common/DeepLink.ets`、`EntryAbility` | ✅ | 真机；`onCreate` + `onNewWant` 两路 | 0.4.7 | v2.8 |
| A-08 | `dsbot://open` 冷/热启动 | `nav/open-chat.ts`、`App.tsx` | `common/DeepLink.ets`、`AppState` | ✅ | 真机；`kind=needs` 直达 | 0.4.7 | v2.8 |
| A-09 | 断线重连与状态恢复 | `team/link.ts` | `data/TeamStore.ets` | ✅ | 真机；重连不重置内存游标 | 0.4.7 | v3.0 |
| A-10 | 退后台断链、回前台重连 | `team/background-task.ts` ① | `services/BackgroundPolicy.ets` | ✅ | 真机；按 D-003 只保留这一段 | 0.4.7 | v3.0 |
| A-11 | 多电脑管理页 | RN 无独立页 | `pages/ComputersPage.ets` | ⚪ | 路由保留、无入口；RN 只有配对设备列表（D-020） | — | — |
| A-12 | 后台 JS / 开机自启 / 15min Job | `background-task.ts` ②③、Android Service | — | ⚪ | D-003 决策放弃，等 Push Kit | 0.4.7 | — |
| A-13 | 直连主机（非 Relay，含回退） | `link/src/direct-host.ts` | — | ⚪ | **不移植**：desktop 专用（仅 `link/src/node.ts` 引用），RN mobile 不含此模块（D-045）；手机永远走 Relay | 0.4.8 | — |
| A-14 | 关闭码归一化 / 半开检测 | `link/src/socket-close.ts` | `link/RelayTransport.ets` | ✅ | 手机侧半开检测由 RelayTransport watchdog/probe/`endCurrent` 承担（v0.4.12 唤醒宽限节奏已对齐）；`closeSocketWithHardDeadline` 本体是 desktop host 工具，不移植（D-045） | 0.4.8 | v0.4.12 批 |
| A-15 | 协议升级拒绝可读错误 | `link/src/upgrade-reject.ts` | — | ⚪ | **不移植**：服务端（gateway/server/direct-host）拒 upgrade 的工具，RN mobile 无对应逻辑，手机侧归入 `SERVER_UNREACHABLE` 可读错误、无静默重试（D-045） | 0.4.8 | — |
| A-16 | 握手期 close 时 settle + 配对 onDisconnected | `link/src/host.ts`、`connection.ts` | `data/Connection.ets` | 🟡 | 语义已并入 RelayTransport onclose 内联清理 + Connection 传播 `error.details`；无同名 `onDisconnected` 回调，配对页改由 `store.error` 呈现 | 0.4.8 | v4.4 |
| A-17 | 终端性配对拒绝停止全部重连 / authError 横幅收敛 | `screens/Pair.tsx`、`team/link.ts` | `pages/PairPage.ets`、`data/TeamStore.ets` | ✅ | arkts_check 0 错 + build SUCCESS（T043）：connect catch 撞 NOT_PAIRED/PAIRING_REJECTED 清 retry 定时器 + team=undefined + 不再 schedule（link.ts:542-548）；账号错误 30s 节流（AUTH_RETRY_MS）；配对页云登录卡整段 + ACCOUNT_AUTH_* zh 文案（D-068）；可读状态走既有 common/Errors.ets | 0.4.10 | v0.4.12 批 |
| A-18 | 唤醒后有界拨号（单拨号在途） | `connection.ts`、`host.ts` | `data/Connection.ets` | ✅ | `RelayTransport.connectGen` + `abortPreConnect` 保证单拨号在途；`handshakeTimeoutMs` 默认 10s 有界（T011） | 0.4.10 | v4.4 |

### B. 会话、消息与输入

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| B-01 | 团队/Bot/群扁平列表与未读数 | `screens/TeamList.tsx` | `view/SidebarList.ets` | ✅ | 真机；Main Bot + 其余合并排序 | 0.4.7 | v2.8 |
| B-02 | 抽屉手势、遮罩、点击关闭 | `nav/Drawer.tsx` | `view/AppDrawer.ets`、`view/DrawerContent.ets` | ✅ | 真机；宽度 `min(85%,340)`、位移联动 | 0.4.7 | v2.8 |
| B-03 | Bot / 群聊切换与会话路由 | `screens/Chat.tsx`、`ShellB.tsx` | `pages/ChatPage.ets` | ✅ | 真机；`bot:` / `room:` 路由 | 0.4.7 | v2.8 |
| B-04 | 历史消息分页加载 | `team/link.ts`、`Chat.tsx` | `pages/ChatPage.ets:loadChat` | ✅ | 真机；每次一页 | 0.4.7 | v2.8 |
| B-05 | 聊天页 LRU 缓存（16 页） | `team/chat-cache.ts` | `data/ChatCache.ets` | ✅ | **已实现**：泛型 `ChatCache<E>`（16 上限、get 命中提升、超限淘汰最久未用、`keep` 守卫 ownerKey===chatKey），并移植 `roomHeadPart`/`canCarryBackfilledRoomHistory`；`ChatPage` 旧 8 会话 NRU 换为 `ChatCache<ChatWindowCache>(16)`（存取字段不变）。对拍 `ChatCacheParity.test.ets` 6 用例（淘汰顺序/容量边界/命中提升/守卫/两纯函数，D-105） | 0.4.7 | D-105 |
| B-06 | 乐观消息上屏 | `team/optimistic.ts` | `data/Outbox.ets`、`pages/ChatPage.ets:send` | ✅ | arkts_check 0 错（T019）：乐观行经模块级 outbox 上屏，requestId = localId 幂等去重 | 0.4.7 | v4.1 |
| B-07 | 发送失败重试/状态结算 | `team/optimistic.ts`、`settled.ts` | `data/Outbox.ets`、`pages/ChatPage.ets` | ✅ | arkts_check 0 错（T019）：failed 标记 + retry 重投 + reconcileOutbox / OutboxHistory 漏页扫描 settled 对账；对拍 T020 | 0.4.7 | v4.1 |
| B-08 | 停止生成 | `Chat.tsx:stop` | `pages/ChatPage.ets:stop` | ✅ | 真机；`stop-chat` / `stop-agent` / `stop-room-work` | 0.4.7 | v2.8 |
| B-09 | 删除临时消息 | `Chat.tsx` | `pages/ChatPage.ets` | ✅ | 端点 `btw-delete` 有调用点 | 0.4.7 | v2.8 |
| B-10 | 消息状态标记 | `team/mark-state.ts` | `data/WorkMarks.ets` | ✅ | arkts_check 0 错（T019）：ownWorkOf/workPhrase/workMarkState/runningActivityOf 逐行对齐；对拍 T020 | 0.4.7 | v4.1 |
| B-11 | 回车发送三态 | `chat/enter-key.ts` | `common/EnterKey.ets` + `Prefs` | ✅ | 编译；三态已落盘，真机交互待补 | 0.4.7 | v2.8 |
| B-12 | 草稿跨页持久化 | `chat/draft-state.ts`（0.4.10 拆出） | `data/DraftState.ets` | ✅ | arkts_check 0 错（T017/T019）：keepDrafts/keepChatDrafts 接线；对拍 T020。**补漏（D-083）**：Deep View 卡片 `view:${sessionId}:${identity}`（+`/picked` `/custom` `/form`）读写穿 drafts、提交/关闭 clearDrafts；FollowupParity 对拍 key 规则 + clear/keep 场景 | 0.4.10 | v4.3 |
| B-13 | `@` 成员提及与选择 | `chat/composer.tsx` | `view/Composer.ets`、`data/ComposerPicker.ets` | ✅ | v0.4.14 US2（T016/T017）：候选面板 + 插入/光标 + 群「所有人」词表；`ComposerPickerParity` 6 用例对拍 | 0.4.7 | v5.0 |
| B-14 | 长按复制 / 振动反馈 | `chat/items.tsx` | `view/ChatItems.ets` | 🟡 | 长按选择/复制已实现（ab7bc69，`pasteboard`）；振动反馈不移植，改由系统默认触感承担 | 0.4.7 | v4.4 |
| B-15 | 「需要你」待办列表 | `screens/NeedsYou.tsx` | `pages/NeedsYouPage.ets` | ✅ | 编译 + 对拍（T053）；两部分段/来源筛选/分组卡/离开宽限/时钟/空态 1:1，卡体复用 PendingCards，resume 两端点接入（D-075）。**D-083**：页内 ShownViewCard 接入 drafts（离开再回来输入不丢） | 0.4.7 | v4.3 |
| B-16 | 侧栏对话 Side | `screens/side.tsx` | `pages/SidePage.ets` | ✅ | 真机；`side-*` 4 端点 | 0.4.7 | v2.8 |
| B-17 | 通知抑制当前会话 | `team/context.tsx`、`ShellB.tsx` | `common/AppState.ets`、`NoticeCenter` | ✅ | 真机；`activeChatId` 精确匹配 | 0.4.7 | v2.8 |
| B-18 | 待发队列（排队可见 / 恢复按序补发 / 失败重试） | `nav/pending.ts`（+255） | `data/Pending.ets` | ✅ | arkts_check 0 错（T014/T019）：Inbox 待办扩展 + outbox 队列（`data/Outbox.ets`）；断线排队可见 | 0.4.8 | v4.1 |
| B-19 | 一次发送一条气泡（requestId 对账去重） | `nav/pending.ts`、`chat/settled.ts`、`outbox.test.ts` | `data/Outbox.ets`、`pages/ChatPage.ets` | ✅ | arkts_check 0 错（T019）：settled 对账（sendBaseline/confirmedAfter 读戳/漏页扫描），跨 chat rollover 幂等；对拍 T020 | 0.4.8 | v4.1 |
| B-20 | 流式恢复续传 | `chat/streaming-store.ts`、`streaming.test.ts` | `data/StreamingStore.ets`、`ChatPage` | ✅ | arkts_check 0 错（T015/T019）：双通道 store + `ensureStreamStore` 换绑；重连续传不重头；对拍 T020。**D-117**：流式气泡改 `streamRowVisible()`（= `streamActive && text`）+ 活动通道回调同步文本快照（修「流结束后气泡残留 → 回复重复两份」）+ `followStream()` 贴底跟随（RN `autoscrollToTopThreshold` 对齐）；`StreamingParity` 9 组事件脚本对拍（含「end 只响 active 通道」语义固化），真机长/短回复均单份 | 0.4.10 | v4.1 / D-117 |
| B-21 | 聊天尾部合并模型 | `chat/tail-model.ts` | `data/TailModel.ets` | ✅ | 模型（T016，13 分支 → TailCard 判别类）+ 渲染接线（ChatPage `tailCards` ForEach）均完成 | 0.4.10 | v5.0 |
| B-22 | 行分组（rows） | `chat/rows.ts` | `data/Outbox.ets`（纯逻辑） | ✅ | rows.ts 纯逻辑（T019）+ 行键/分组渲染接线（T023）已完成；`US1Parity` 覆盖 keysOf/窗口/对账 | 0.4.8 | v5.0 |
| B-23 | ActionRow 空闲卸载 | `chat/action-row.tsx` | `view/ActionRow.ets` | ✅ | arkts_check 0 错（T018/T019）：无待操作不挂载；shimmer `animateTo` 近似见 D-048 | 0.4.10 | v4.1 |

### C. 富文本、附件与文档

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| C-01 | Markdown 标题/段落/代码/引用/列表 | `screens/chat/markdown.tsx` | `view/Markdown.ets` | ✅ | 真机 + 单测；709 行 | 0.4.7 | v2.8 |
| C-02 | GFM 表格与转义竖线 | `chat/markdown.tsx` | `view/Markdown.ets` | ✅ | 单测对拍；docx 管道表可渲染 | 0.4.7 | v2.8 |
| C-03 | Markdown 图片、失败回退与点按操作 | `chat/markdown.tsx` | `view/Markdown.ets:MdImage` | ✅ | `markdown-image` 四参；失败回退链接。**补漏（D-081）**：点图全屏查看 + PhotoActions（保存到相册/分享；远端图 `external` 说明；复用 ImageSave 服务与 SaveButton 授权窗口） | 0.4.7 | v4.3 |
| C-04 | 行内粗斜/删除线/任务列表 | `chat/inline-views.ts`、`markdown.tsx` | `view/Markdown.ets` | ✅ | 真机 + 单测 | 0.4.7 | v2.8 |
| C-05 | 数学公式 | `chat/markdown.tsx` | `common/Formula.ets` | ✅ | 真移植；D-008 | 0.4.7 | v2.8 |
| C-06 | 文件系统选择任意附件 | `chat/composer.tsx` | `common/FilePick.ets` | ✅ | 真机；`DocumentViewPicker` 最多 9 个 | 0.4.7 | v2.9 |
| C-07 | 图片压缩后发送 | `team/photos.ts` | `common/FilePick.ets` + ImageKit | ✅ | 真机；最长边 2048 JPEG → `stage-image` | 0.4.7 | v2.9 |
| C-08 | 非图片附件发送 | `chat/composer.tsx` | `common/FilePick.ets`、`ChatApi.stageFile` | ✅ | 真机；`stage-file` → `send.files[]`，上限 16MB | 0.4.7 | v2.9 |
| C-09 | 附件缩略图/原图/下载进度 | `chat/items.tsx` | `view/ChatItems.ets` | ✅ | 真机；`@ObservedV2` 修复异步重绘 | 0.4.7 | v2.9 |
| C-10 | txt/md「读取全文」 | `team/file-preview.ts` | `pages/ChatPage.ets:readLong` | ✅ | `file-text` 端点 → 整页阅读器 | 0.4.7 | v2.8 |
| C-11 | docx 本地解压与正文预览 | `team/file-preview.ts` | `common/DocxText.ets`、`services/DocxPreview.ets` | ✅ | 真机管线单测；`zlib` + GFM | 0.4.7 | v2.8 |
| C-12 | 其他文档格式预览 | `chat/document-view.tsx` | `view/DocumentView.ets`（ArkWeb） | ✅ | **已实现**：`view/DocumentView.ets`（ArkUI `Web` + 上游同款 HTML 壳：background/ink 取色板、CSP 禁外链脚本、表格横滚、代码等宽、20px 边距）；`ChatPage` 阅读器对**非文本（md/markdown/txt）、非 docx** 的格式走它（pdf/office/zip 等），全程本地拼接 HTML、禁联网（D-106） | 0.4.7 | D-106 |
| C-13 | 文件分块下载 | `team/file-download.ts` | `services/FileFetcher.ets` | ✅ | 编译；`done` 终止 + version/size 双保险 | 0.4.7 | v2.8 |
| C-14 | 系统分享文件 | `team/share-file.ts` | `services/FileFetcher.ets` | 🟡 | 编译；模拟器无接收方，真机待验（L2-07） | 0.4.7 | v2.8 |
| C-15 | 传输保持 / 后台下载 | `team/transfer-hold.ts` | `services/FileFetcher.ets` | ✅ | **已实现**：`data/TransferHold.ets`（计数/幂等释放/idle 单次触发）；`FileFetcher.fetchFile` 分块下载、`FileApi.uploadAttachment` 分块上传开始 acquire、结束/失败 release；`BackgroundPolicy` 退后台 4s 到点若 `hasActiveTransferHolds()` 则**延后关链路**并在 idle 回调重跑。对拍 `TransferHoldParity.test.ets` 2 用例（D-107） | 0.4.7 | D-107 |
| C-16 | 分块上传管线（新主机） | `team/upload.ts` | `data/api/FileApi.ets`、`data/api/Rpc.ets` | ✅ | T027 全量落地：`stage-upload-start/chunk/finish/abort` 二进制分块（≤256KiB 1-RTT 快速路径）、`bot/conflict`+`expectedOffset` 续传≤3、旧主机回退 `stage-image`/`stage-file`（≤2.8MB）、abort 信号；T032 发送路径接线收口（`uploadAttachment`/`queueStagedSend`/`cleanupSettled` 进 ChatPage，onUploadId 双写 handle+条目）；对拍随 T033 | 0.4.10 | — |
| C-17 | 文档暂存（≤20、扩展名截断、按实读字节校验） | `team/document-staging.ts`、`attachment-picker.ts` | `common/FilePick.ets` | ✅ | T028 双管线：`pickImages`/`pickFiles`（`PickedAttachment`+O(1) 分片读）、`checkDocumentCount`≤20、`sanitizeAttachmentName` 截断保扩展名、`probeDocumentStaging`；T031 接 21+ 拒绝文案进 Composer（超量整批拒文件、图片照收）；T032 probe 能力位接线收口（hello 缺 `stage-file` 时探、supported 补 patched Hello）；对拍随 T033 | 0.4.10 | — |
| C-18 | 图片缓存（防陈旧并发） | `team/image-cache.ts` | `services/ImageCache.ets` | ✅ | T029 全量：三份字节预算 LRU（16/24/16MB）+ runBounded(3) + 在途去重 + 分块拼装 + `fetchChatImageEntry`/`fetchMarkdownImage`；T031 接入格子（`loadThumb` 走 preview 档、查看器走 original 档）；换电脑 `clearAllImageCaches` 已接；T033 对拍收口（US3Parity：dedup/markdownRev/chunks/photoExtract 四用例，期望值 Node 真跑 image-cache.ts 生成） | 0.4.10 | — |
| C-19 | 图片保存系统相册 | `team/save-image.ts`、`save-image-core.ts`、`photo-bytes.ts`、`chat/photo-actions.tsx` | `services/ImageSave.ets`、`view/ChatItems.ets` | ✅ | T030 服务（MediaAssetChangeRequest + SaveButton 授权窗口、`photoUnavailable`/`saveFailure`、分享落 `shared-photos` 30min TTL）+ T031 查看器接线（保存/分享/问题文案排法、防串页校验）；T033 对拍收口（US3Parity：photo-bytes 全向量归一/补 =/拒绝空白，期望值 Node 真跑 photo-bytes.ts 生成）；真机待验 | 0.4.10 | — |
| C-20 | 附件与文本一起发送（staged-send） | `chat/staged-send.ts` | `pages/ChatPage.ets` | ✅ | T032 落地：`data/StagedSend.ets`（queueStagedSend 按 host 串行、previous.catch 断链续接）；ChatPage `deliver` 1:1（stagedId/inflight 复用→全新上传→带附件包裹 queueStagedSend + outboxHas 守卫；catch bot/stale 清 stagedId/promise + markOutbox failed）；`retry(item, discard)` + `cleanupSettled` 两处接线；transfer-hold 不移植（D-058）；T033 对拍收口（US3Parity：stagedSendMid/Done/Reject 三用例，期望值 Node 真跑 staged-send.ts 生成） | 0.4.10 | — |
| C-21 | 不可预览类型走系统分享/打开 | `chat/photo-actions.tsx`、`document-staging.ts` | `view/ChatItems.ets` | ✅ | T031 `attachmentOpenMode` 鸿蒙版：`previewFormatOf`（md/txt/html/docx）不认 → 下载+分享；正文>2MB/docx>4MB → 「文件太大，无法预览」；可预览且有定位 → `file-text` 阅读器；T033 对拍收口（US3Parity：documentLimits 21 上限/sanitize 13 向量/formatBytes 10 向量，期望值 Node 真跑 document-staging.ts + upload.ts 生成）；真机待验 | 0.4.10 | — |

### D. Dock、问询与动态视图

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| D-01 | 9 类问询/审批卡片 | ~~`screens/chat/dock.tsx`~~ → `chat/pending-cards.tsx`（**RN 0.4.10 已删除 dock**） | ~~`view/Dock.ets`~~ → `view/PendingCards.ets` | ✅ | 组件层全建（T022）+ ChatPage 接线（T023）+ 旧 Dock 已删除（T024）：尾部 ForEach(PendingTailCard) 挂流式气泡后，TailInput 13 字段就地重算，新卡 80ms 拉底；`US2Parity` 4 用例 | 0.4.10 | v5.0 |
| D-02 | 点标题收起已展开 Dock | ~~`chat/dock.tsx`~~ → `chat/pending-cards.tsx` | `view/PendingCards.ets` | ✅ | 随 D-01 重构收敛（Dock 已删，卡片展开态由 PendingCards 自持） | 0.4.10 | v5.0 |
| D-03 | 蓝图视图解释器 | `screens/chat/view.tsx` | `view/ShownView.ets` | ✅ | 真机；1795 行 | 0.4.7 | v2.8 |
| D-04 | 视图提交/关闭 | `chat/view.tsx` | `view/ShownView.ets` | ✅ | `view-reply` / `dismiss-view` | 0.4.7 | v2.8 |
| D-05 | Shimmer 加载动画 | `chat/shimmer.ts` | `view/ActionRow.ets`（内嵌） | ✅ | 常量与动画内嵌 `view/ActionRow.ets` 并原值导出（T018，D-048）；上游同样是组件内实现，无需独立文件 | 0.4.7 | v5.0 |
| D-06 | InlineViews 独立渲染层 | `chat/inline-views.ts` | `data/InlineViews.ets` | ✅ | T023 独立落地并接线：CONTROL_TYPES 九控件、viewHasControls、matchesPendingView/sameViewIdentity（id 优先不回退 callId）、splitChatViews（inline/suppressed/tail + inlineByKey）、viewReminderLabel（zh 锁定）、viewFocusKey；ChatPage @Computed viewSplit 驱动 ChatBubble 内联 pending 视图卡（DeepViewCard active + ShownViewCard bare）；T025 对拍通过（D-017：splitChatViews 8 视图向量 + viewReminderLabel zh 4 + viewFocusKey 3） | 0.4.7 | — |
| D-07 | 问题 dismiss | `chat/dock.tsx` | `PendingCards` | ✅ | `dismiss-question` 已声明但上游同样无调用点（1:1 一致），无需实现 | 0.4.7 | v5.0 |
| D-08 | 敏感内容擦除（sensitive-wipe） | `chat/sensitive-wipe.ts` | `data/SensitiveWipe.ets` | ✅ | 注册表已移植（T021）+ 五路 wipeAll 接线完成（T023：换会话 startChat/aboutToDisappear/掉线 isOnline 掉沿/feed hello/退后台 appForeground@Trace 由 EntryAbility 维护）；ChatPage 持实例经 PendingTailCard 下发；T025 对拍通过（D-017：7 规则场景——注册计数/按序擦除/wipeAll 不清表+幂等/同回调 Set 去重/反注册+幂等/单卡抛错不阻塞/擦除中反注册走快照+再注册下轮生效） | 0.4.10 | — |
| D-09 | 活动行（activity） | `chat/activity.ts` | `data/Activity.ets`、`view/ActionRow.ets` | ✅ | 稳定化已落（T019）+ 行分组渲染确认（T023 复核：活动行在 List 与 Composer 之间独立渲染，不混入消息行；尾卡挂 List 末尾）；T025 对拍通过（D-017：14 转移向量 + sameDisplay/重连/横幅 helpers + 常量；对拍暴露并修正保持期 bot 引用不换新——同 id 新 Bot 对象到达时名字/头像保持新鲜、短语照旧） | 0.4.10 | v4.1 |
| D-10 | Deep View 0.4.0 引擎 + DeepViewCard | `chat/view.tsx`（±355）、`ui/DeepViewCard.tsx`（195） | `view/ShownView.ets`、`view/Markdown.ets`、`view/ChatItems.ets`、`view/DeepViewCard.ets` | ✅ | 帧组件层已落（T022）+ 内联 pending 视图卡接入 ChatBubble（T023）；**D-071 四项已全部关闭（D-081/082/083/084）**：markdown 图片 PhotoActions、图表 scatter/pinned/「…」菜单与 CSV、卡片草稿持久化；**D-084**：deep-view fence 由移植后的 DSL 编译器（`entry/src/main/ets/deepview/`，36 DSL + 9 fence 对拍用例全绿）编译为 DeepViewCard，`deepui-html` 按 RN 显示「在电脑上查看」；settled 内联卡/AbortController 仍随 transcript 任务（D-056） | 0.4.10 | v4.4 |
| D-11 | Deep View 图表交互（pinned / scatter / 「…」菜单） | `chat/view.tsx:231-248,569-647` | `view/ShownView.ets:BlueprintChart` | ✅ | D-082：scatter 前 20 行元组表；点列 pinned 淡化其余 + 读数行；图例隐藏；`IconMore` inline 菜单 `View as table` / `复制为 CSV`（pasteboard）；表格 `View as chart`；sparkline/histogram/waterfall kind 映射；`arkts_check` 0 error | 0.4.10 | v4.3 |
| D-12 | Deep View 卡片草稿持久化 | `chat/view.tsx:62-65,477-535` | `data/DraftState.ets`、`view/ShownView.ets` | ✅ | D-083：`view:${sessionId}:${identity}` + `/picked` `/custom` `/form`；inputs 写穿/读回，提交/关闭 clearDrafts；PendingTailCard/NeedsYou/ChatBubble 共用一个 drafts Map；FollowupParity 对拍 | 0.4.10 | v4.3 |

### E. 通知

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| E-01 | 状态轮询通知 | `notification-bridge.ts` | `services/NoticeCenter.ets:PollingTransport` | ✅ | 真机；`state` 轮询兜底 | 0.4.7 | v2.8 |
| E-02 | `notices` 断线回补 | `team/notices.ts`、`link.ts` | `NoticeCenter:CursorTransport` | ✅ | 真机；每 5s 调用成功，`reset`/换 boot 处理 | 0.4.7 | v3.0 |
| E-03 | 已读水位持久化 | `team/seen.ts`、`notice-cursor-store.ts` | `NoticeCenter` | ✅ | 真机；`SEEN_KEY` + `CURSOR_KEY`，3s 节流、退出强写 | 0.4.7 | v3.0 |
| E-04 | 通知去重与当前会话抑制 | `notifications.ts`、`ShellB.tsx` | `NoticeCenter`、`AppState` | ✅ | 真机；同一时刻只启一个传输，不双弹 | 0.4.7 | v3.0 |
| E-05 | 通知点击深链 | `notifications-native.ts` | `NoticeCenter` + `wantAgent` | ✅ | 编译/真机日志；携带 `dsbot://` uri | 0.4.7 | v3.0 |
| E-06 | 通知设置页 | `screens/NotificationsSettings.tsx` | `pages/NoticeSettingsPage.ets` | ✅ | 真机；总开关联动子项 | 0.4.7 | v2.8 |
| E-07 | 通知分组 / tag 取消 | `notifications-native.ts` | `NoticeCenter` | 🟡 | **缺完整对等**；同 id 覆盖近似 `setOnlyAlertOnce`（L2-11） | 0.4.7 | v3.0 |
| E-08 | Android 三渠道细分 | `DsBotNotificationsModule.kt` | — | 🔵 | HarmonyOS 无等价渠道；D-006 | 0.4.7 | — |
| E-09 | UnifiedPush / Push Kit | `DsBotUnifiedPushReceiver.kt` | `NoticeApi.push-register/unregister` | ⬜ | **未接**；D-002 待办 | 0.4.7 | — |
| E-10 | 开机/更新后重启通知服务 | `DsBotBootReceiver.kt` | — | ⚪ | D-003 放弃 | 0.4.7 | — |
| E-11 | 周期同步期间缓存/排空 live 通知 | `team/notices.ts`、`link.ts` | `services/NoticeCenter.ets` | ✅ | **已实现**：`data/NoticeBuffer.ets`（窗口内入队/drain FIFO/同键去重/窗口外直通）；`NoticeCenter` 在两条传输（notices 回补 / 状态轮询）的补拉窗口内缓冲 live 通知，结束后按到达顺序 drain（去重沿用 `deliveredKeys`）。对拍 `NoticeBufferParity.test.ets` 2 用例（D-108） | 0.4.8 | D-108 |

### F. 团队、成员与群聊

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| F-01 | 图形化角色头像（20 剪影） | `ui/avatar/paint.ts` | `common/Characters.ets`、`view/CharacterMark.ets` | ✅ | 真机 + 单测；Canvas 重画、fnv1a 对拍 | 0.4.7 | v2.8 |
| F-02 | 头像时钟 / shown 轮换 | `ui/avatar/clock.ts`、`shown.ts` | `view/CharacterMark.ets` | ✅ | 真机截图 | 0.4.7 | v2.8 |
| F-03 | 群头像拼座 | `ui/avatar/*` | `view/RoomAvatar.ets` | ✅ | 真机截图 | 0.4.7 | v2.8 |
| F-04 | 图片头像与回退链 | `team/photos.ts`、`avatar-photo.ts` | `view/Avatar.ets` | 🟡 | 首字母/色块可用；**`avatars:'ref'` 未走 `image` 取图**（L1-20） | 0.4.7 | v2.8 |
| F-05 | 新建 Bot | `screens/manage.tsx:NewBot` | `pages/mgmt/BotNewPage.ets` | ✅ | 走查；名字/形象/颜色/模型/指令 | 0.4.7 | v3.0 |
| F-06 | 编辑 Bot | `manage.tsx:BotEdit` | `pages/mgmt/BotEditPage.ets` | ✅ | 走查；分组顺序已对齐 | 0.4.7 | v2.8 |
| F-07 | Bot 详情 | `manage.tsx:BotDetails` | `pages/mgmt/BotDetailsPage.ets` | ✅ | 走查；模型/档位菜单在页内。**D-119（v0.4.15）**：按上游 1:1 重写 —— 圆钮头部（返回/齿轮）、host 权限目录四档（`team.permissions.options` + confirmDanger + `team.readOnly` 补进状态）、模型触发卡 + 内联思考强度滑杆、换段卡（换到新的一段）、工作文件夹下拉卡、记忆/用量/定时任务摘要（用量改读 `run-stats.tokenUsage`，前 3 条任务）；`arkts_check` 0 错 + 196 用例 + 模拟器逐段对齐 | 0.4.7 | v2.8 / D-119 |
| F-08 | 删除/复制/设主 Bot | `manage.tsx` | `BotDetailsPage`、`BotEditPage` | ✅ | 端点全有调用点；逐链路真机待补 | 0.4.7 | v2.8 |
| F-09 | 新建群聊 | `manage.tsx:NewGroup` | `pages/mgmt/GroupNewPage.ets` | ✅ | 走查；成员圆形勾选 | 0.4.7 | v3.0 |
| F-10 | 群详情 | `manage.tsx:GroupDetails` | `pages/mgmt/GroupDetailsPage.ets` | ✅ | 走查；空公告居中、成员行无箭头 | 0.4.7 | v2.8 |
| F-11 | 群设置 | `manage.tsx:GroupSettings` | `pages/mgmt/GroupSettingsPage.ets` | ✅ | 走查；工作目录文案对齐 | 0.4.7 | v2.8 |
| F-12 | 添加 DSH Agent | `nav/ShellB.tsx` | `pages/Index.ets:addAgent` | ✅ | 编译/走查；失败红字 + 进行中态 | 0.4.7 | v2.8 |
| F-13 | 成员在线/未读/等待/工作状态与头像角标 | `TeamList.tsx`、`manage.tsx`、`ui/marks.tsx`、`ui/badge.ts` | `SidebarList`、`BotDetails`、`view/Avatar.ets` | ✅ | **D-080**：`botMarkState`/`badgeOf` 移植；Avatar 三种角标（alert 蓝 `?`/working 绿点/main 星）+ `badge/ring/live` 参数；侧栏 Main 磁贴/Bot 行、Chat 胶囊、BotDetails、ActionRow 按 RN 传参接线；侧栏群行 `roomHasPending` 等待点 + `work.rooms` 绿点；未读改走 `Seen.isUnread`；FollowupParity badge 真值表。逐链路真机待验（构建通过） | 0.4.7 | v4.3 |
| F-14 | 团队空态与排序 | `nav/team-list-empty.ts`、`TeamList.tsx` | `view/SidebarList.ets` | ✅ | 真机走查 | 0.4.7 | v2.8 |
| F-15 | 侧栏拖拽重排（置顶会话与分区） | `screens/TeamList.tsx`（intent-based pin-order） | `view/SidebarList.ets`、`data/SidebarOrder.ets` | ✅ | T046：长按拖动 + intent-based `pin-order` + host 事务落盘 + 回包收敛；`SidebarOrderParity` 4 例 | 0.4.10 | v4.4 |

### G. 管理功能

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| G-01 | 记忆查看 | `manage.tsx:Memory` | `pages/mgmt/MemoryPage.ets` | ✅ | 走查；范围/主题/正文/元信息 | 0.4.7 | v3.0 |
| G-02 | 记忆新增/编辑/删除 | `team/memory.ts` | `MemoryPage` | ✅ | 走查；居中弹层编辑、删除确认 | 0.4.7 | v3.0 |
| G-03 | 记忆询问 | `manage.tsx:Memory` | `MemoryPage` | ✅ | `memory-ask` 有调用点 | 0.4.7 | v3.0 |
| G-04 | 工作目录浏览/选择/手动输入 | `manage.tsx:Folder` | `pages/mgmt/FolderPage.ets` | ✅ | 走查；统一「工作文件夹」 | 0.4.7 | v3.0 |
| G-05 | 定时任务列表/新建/暂停/删除 | `manage.tsx:Schedules` | `pages/mgmt/SchedulesPage.ets` | ✅ | 走查；删除不二次确认（与 RN 一致） | 0.4.7 | v3.0 |
| G-06 | 定时任务周期/星期/时间 | `manage.tsx:Schedules` | `SchedulesPage` | ✅ | 走查；36 圆星期钮 | 0.4.7 | v3.0 |
| G-07 | 密钥列表/添加/删除 | `manage.tsx:Secrets` | `pages/mgmt/SecretsPage.ets` | ✅ | 走查；删除确认 + Gate | 0.4.7 | v3.0 |
| G-08 | Bot 浏览器真实画面 | `team/BrowserSession.tsx`、`manage.tsx` | `pages/mgmt/BotBrowserPage.ets` | ✅ | 编译；PixelMap + 2s，**端到端待电脑端开会话** | 0.4.7 | v3.0 |
| G-09 | 浏览器接管/交还/停止 | `manage.tsx:BotBrowser` | `BotBrowserPage` | ✅ | 端点全有调用点；真机待补 | 0.4.7 | v3.0 |
| G-10 | 单 Bot 用量 | `manage.tsx:Usage` | `pages/mgmt/BotUsagePage.ets` | ✅ | 走查；三组立即出现、缺值 `—` | 0.4.7 | v3.0 |
| G-11 | 团队用量与图表 | `screens/usage.tsx` | `pages/TeamUsagePage.ets` | ✅ | v3.7 按 RN 1:1 重写：堆叠柱状图（By Bot/By model + tip + 图例）、53 周热力格、Bots/Other/Models 排行齐；删除自造的「按类型」「明细」；**22:11 装机逐项对图通过**（5 胶囊 / hero+2×2 / 柱状图 / 三排行 / 热力格均渲染，范围与 By 切换刷新），`aa test` 51/51 | 0.4.7 | v3.7 |
| G-12 | 连接器管理 | `team/connectors.ts` | `pages/settings/ConnectorsPage.ets` | 🟡 | 719 行全建；逐链路真机未验（L1-15） | 0.4.7 | v2.8 |
| G-13 | 能力管理 | `team/capabilities.ts` | `pages/settings/CapabilitiesPage.ets` | 🟡 | 742 行全建；逐链路真机未验（L1-14） | 0.4.7 | v2.8 |
| G-14 | 供应商管理 | `screens/settings-pages.tsx` | `pages/settings/ProvidersPage.ets` | 🟡 | 端点齐；`provider-save` 无调用点与 RN 一致 | 0.4.7 | v2.8 |
| G-15 | 位置设置 | `screens/settings-pages.tsx` | `pages/settings/LocationPage.ets` | 🟡 | 页面全建；真机未验 | 0.4.7 | v2.8 |
| G-16 | 诊断日志 | `screens/settings-pages.tsx` | `pages/settings/UpdatesPage.ets` | 🟡 | `diagnostics` / `-log` / `-clear` 有调用点 | 0.4.7 | v2.8 |

### H. 设置、更新与系统能力

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| H-01 | 设置主页三组九项 | `screens/Settings.tsx` | `pages/settings/SettingsHomePage.ets` | ✅ | 真机；手机 / 通知与更新 / 应用 | 0.4.7 | v2.7 |
| H-02 | 关于页 | `Settings.tsx` | `pages/settings/AboutPage.ets` | ✅ | 真机 | 0.4.7 | v2.7 |
| H-03 | 主题与外观 | `ui/tokens.ts`、`Settings.tsx` | `common/Theme.ets`、`SettingsHome` | ✅ | 真机；亮/暗色 | 0.4.7 | v2.6 |
| H-04 | 调试模式开关 | RN 无对应 | `common/AppState.ets`、`SettingsHome` | ⚪ | Demo 能力；RN 无此页/开关（D-022） | — | — |
| H-05 | 检查电脑端更新 | `team/app-update.ts` | `services/UpdateService.ets`、`UpdatesPage` | ✅ | 真机；`update-check` | 0.4.7 | v2.8 |
| H-06 | 跳转 AppGallery 更新 App | `team/app-update-native.ts` | `UpdateService.openStore` | 🔵 | 三方不能自装 HAP；D-001 | 0.4.7 | v2.8 |
| H-07 | App 更新状态机/节流/semver | `team/app-update-store.ts`、`app-update.ts` | `services/AppUpdate.ets`（`UpdateService` 保留电脑端 check/openStore） | ✅ | 编译 + 对拍（T052）；semver/通道/节流/快照/状态机 1:1，安装→应用市场（D-073）；`UpdateService.ets` 原职责不变 | 0.4.7 | v4.2 |
| H-08 | 版本号显示 | `team/app-version.ts` | `UpdateService:selfVersion` | ✅ | `versionName (versionCode)`；本次起与安卓同号 | 0.4.7 | v3.1 |
| H-09 | Release Notes 弹窗 | `ui/ReleaseNotesModal.tsx` | `view/ReleaseNotesSheet.ets` + `data/ReleaseNotes.ets` | ✅ | 编译；结构 1:1、数据由 RN 生成（36 版）、升版首启自动弹 + 关于/更新页手动入口（D-074） | 0.4.7 | v4.2 |
| H-10 | 生物识别门控 | `team/gate.ts` | `common/Gate.ets` | 🟡 | 编译；不可用/失败放行，**真机弹窗未验**（L4-11） | 0.4.7 | v2.8 |
| H-11 | 剪贴板 | `chat/items.tsx` | `view/ChatItems.ets` | ✅ | 长按选择/复制已实现（commit ab7bc69，`pasteboard`） | 0.4.7 | v5.0 |
| H-12 | 振动反馈 | `chat/items.tsx` | — | ⚪ | 不移植：改由系统默认触感承担（D-077） | 0.4.7 | v5.0 |
| H-13 | i18n 词条 | `ui/i18n.ts` | `common/I18n.ets`（**待新建**） | 🟡 | 占位文件已随 D-041 删除，当前中文文案仍硬编码（L1-25） | 0.4.7 | v2.8 |
| H-14 | 错误边界 | `ui/error-boundary.tsx` | `services/ErrorGuard.ets` | ✅ | **已实现**（ArkUI 无组件级 catch 的等价）：`services/ErrorGuard.ets` 注册 `errorManager` 未捕获异常监听 → hilog + `AppStorage.pageError`（`@Trace` 镜像）；`Index` 整页兜底（出错页标题/摘要/重试→清状态重 bootstrap）；`ChatPage` refresh/loadOlder/deliver 异常转行内提示。最小验证 `ErrorGuard.test.ets`（D-109） | 0.4.7 | D-109 |
| H-15 | 真机签名与上架 | Android 签名链 | `build-profile.json5` | 🟡 | **debug `signingConfig` 已配**（D-10 关闭，产签名 HAP）；上架仍需正式证书 | 0.4.7 | v2.8 |
| H-16 | Cloud 账号登录（DS Bot 账号 + Relay JWT） | `team/cloud-auth-core.ts`（895）、`cloud-auth.ts`、`screens/Account.tsx`、`CloudSignInPending.tsx` | `data/CloudAuth.ets`、`pages/settings/AccountPage.ets`、`view/CloudSignInPending.ets`、`common/DeepLink.ets`、`pages/Index.ets` | ✅ | **全链落地**：核心随 T034（CloudAuth.ets ~1650 行：auth-info 缓存/PKCE/会话锁/单飞刷新/去重/白名单，D-059；JWKS 实查 RN 源无此项）；待定态视图随 T035（view/CloudSignInPending.ets，D-060，signInErrorText 导出复用）；AccountPage + 设置页 DS Bot 入口随 T036（路由 `Account`，D-061）；登录回调深链冷/热分发随 T037（D-062）；Index 回调编排随 T038（applyDeepLink 登录回调分支：completeCloudSignIn 失败吞掉、pendingOffer 预填回配对续接，D-063）；对拍随 T039（`ohosTest/.../CloudAuthParity.test.ets` 11 用例：纯函数边行/resolveRelayTokenIssuer 分支表/404 缓存与 TTL/providers 回退/begin-complete 全流程/瞬时错误保 pending/监听事件计数/静默轮换单飞/登出后迟到回答/新登录后旧刷新，D-064；纯函数真值表在 LinkParity，D-017）；单测级证据，真机端到端待云端服务联调 | 0.4.8 | 0.4.12 |
| H-17 | 多主题系统（tokens-core） | `ui/tokens-core.ts`、`ui/tokens.ts` | `common/ThemePalette.ets`（5 套内置主题逐字 + `palette(dark,{theme,accent,themes})` 等价入口）、`common/AppState.ets`（`colors()` 默认 deepseek + 缓存）、`data/TeamStore.ets`/`Merge.ets`（`prefs.themes` 解析） | ✅ | 与 RN `derivePaletteTokens` 数值对拍（light/dark 全 14 项一致）+ 真机截图走查；团队指定主题/accent/自带主题时跟随 | 0.4.10 | v4.3 |
| H-18 | App 更新状态机（Stable/Alpha 通道） | `team/app-update-store.ts`、`app-update.ts` | `services/AppUpdate.ets` | ✅ | v0.4.12 US9（T050）：semver/白名单/节流/不重复提示/Alpha→同核 Stable；`US9Parity` 12 用例 | 0.4.8 | v5.0 |
| H-19 | Release Notes 弹窗 | `ui/ReleaseNotesModal.tsx`、`team/release-notes.ts` | `view/ReleaseNotesSheet.ets`、`data/ReleaseNotes*.ets`、`pages/AppUpdatePage.ets` | ✅ | v0.4.12 US9（T051）：赞助块/Alpha 标记/「不再显示」落盘 + 升版首启自动弹 | 0.4.8 | v5.0 |

### I. 质量与可维护性

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| I-01 | 数据模型 32 字段 / Prefs 7 项 | `connection.ts` | `data/Models.ets` | ✅ | 真机 + 编译 | 0.4.7 | v2.8 |
| I-02 | 88 个 RPC 端点覆盖 | `ds-bot/src/host/*` | `data/api/*.ets` | ✅ | 3 个声明无调用点与 RN 一致；详见 03 §B | 0.4.7 | v3.0 |
| I-03 | 纯函数对拍单测 | RN Node 测试 | `ohosTest/Parity.test.ets` | ✅ | 51/51；角色/墨色/深链/Markdown/docx | 0.4.7 | v2.8 |
| I-04 | 版本号与安卓同步 | `mobile/app.config.js` | `AppScope/app.json5` | ✅ | `0.4.15` / `401599`（2026-12-21，v0.4.15 批；版本源 `ds-bot/package.json` = 0.4.15，命中 `mobile/src` 19 文件重打 APK；模拟器升级首启弹出 0.4.15 更新说明可证） | 0.4.12 | v0.4.15 批 |
| I-05 | 功能复刻清单 | 本文 | 本文 | ✅ | 新建；后续安卓迭代按 §6 维护 | 0.4.7 | v3.1 |

### J. v0.4.14 手机端新能力（本轮登记，未实现标 ⬜）

> 本节只登记 `v0.4.12 → v0.4.14` 新增/重做的九个手机端功能域。实现完成后在本行补证据并把状态改为 ✅/🟡；
> 平台差异（实况窗 vs 灵动岛）另见 `04-divergence-log.md`。

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| J-01 | 锁屏实况（四态 / settle 15s / 单实况 / 节流） | `team/live-activity.ts`、`live-activity-bridge.ts`、`live-activity-native.ts` | `data/LiveActivity.ets`、`services/LiveView.ets`、`services/BackgroundPolicy.ets` | ✅ | T009~T014：归约纯函数（16 场景 Node 直跑上游对拍）+ Live View Kit 封装（能力缺失静默降级）+ 800ms 去抖 + ChatPage `@Monitor` 接线；`arkts_check` 0 error、build SUCCESS；真机四态待验证（D-088、T052 清单） | 0.4.14 | v0.4.14 批 |
| J-02 | `@` 提及与成员候选 | `screens/chat/composer-picker.ts`（0.4.14 新增） | `data/ComposerPicker.ets`、`view/Composer.ets` | ✅ | T015~T019：触发/过滤/插入/光标纯函数（13 触发 / 7 提及 / 8 指令，Node 直跑对拍）；`Composer` 卡内候选面板（maxHeight 204、44 行高、28 图标）；群聊含 all/everyone/所有人/全体，单聊规则不同；`ComposerPickerParity` 6 用例 | 0.4.14 | v0.4.14 批 |
| J-03 | `/` 指令候选与本地指令 | `screens/chat/composer-picker.ts` | `data/ComposerPicker.ets`、`pages/ChatPage.ets` | ✅ | T016~T019：`/side`（异步开旁聊）、日程、详情、记忆本地执行不发网络请求；主机指令走普通发送；提交清草稿、`shouldOpenSide` 自动开侧栏；与 J-02 同套对拍 | 0.4.14 | v0.4.14 批 |
| J-04 | 模型选择菜单（分组/搜索/本机 agent/思考档位） | `team/model-picker.ts`、`screens/model-menu.tsx` | `data/ModelPicker.ets`、`view/ModelMenu.ets` | ✅ | T025~T029：按供应商分组、当前组展开、跨组搜索、同名供应商消歧、本机 CLI agent 合并与「未登录」标识、档位排序/停点、只读 0.45 置灰；`ModelPickerParity` 5 用例 | 0.4.14 | v0.4.14 批 |
| J-05 | 群权限只读保护 | `group-permissions.test.ts`、`screens/manage.tsx` | `view/MgmtUI.ets`、`pages/mgmt/GroupSettingsPage.ets` | ✅ | T030~T033：`MgmtUI` 四类控件统一 `disabled`（0.45 + 点击无效）；只读透传；危险确认执行前重读只读态，只读则仅失效不关窗（plan D6）；`PermissionGuardParity` 4 用例 | 0.4.14 | v0.4.14 批 |
| J-06 | 失败说明与损坏会话恢复 | `screens/chat/failure-copy.ts` | `data/FailureCopy.ets`、`view/ChatItems.ets` | ✅ | T034~T038：21 文案 + blockedActions + offersModelFix + 18 卡动作 + blocked/current 判定（Node 直跑对拍）；失败卡按钮（换密钥/充值/继续/换模型）上抛 ChatPage 执行；错误空态含恢复引导且不删原始数据；差 `cardFailureReasonText` 抑制规则（D-095） | 0.4.14 | v0.4.14 批 |
| J-07 | 侧边发送与草稿隔离 | `screens/chat/side-send.ts`、`chat/draft-text.ts` | `data/SideSend.ets`、`data/DraftState.ets`、`pages/ChatPage.ets` | ✅ | T039~T042：草稿版本号/订阅/`clearDraftTextIfUnchanged`/按会话键隔离；`/side` 在途锁（同会话仅一提交、迟到释放无效）；`SidePage` 按旁聊键隔离 + `sideSendPlan`（new/ask/loading/gone）与消失判定保留草稿；`DraftSideSendParity` 4 用例 | 0.4.14 | v0.4.14 批 |
| J-08 | 状态同步可靠性（代际 / forceFull / boot 重建 / 写队列） | `team/link.ts`（+194/−26） | `data/TeamStore.ets`、`data/Connection.ets` | ✅ | T020~T024：`data/SyncGeneration.ets` 完整移植 ask/apply/requireFull/rebuild/handshake/detach/onRevisionEvent；写按端点串行；旧代际作废、boot 变化重建、`bootUnknown` 兜底；`SyncGenerationParity` 2 用例（8 场景 + 4 组写队列）；乐观回滚缺口 D-091 | 0.4.14 | v0.4.14 批 |
| J-09 | 长历史会话性能 | `screens/chat/rows.ts`、`team/link.ts` | `pages/ChatPage.ets` | ✅ | T023：`ChatWindowCache`（older/pageItems/cursor/olderCursor/historyEpoch/sessionId，上限 16 LRU —— D-105）增量合并、空页不吞已显示尾部、切会话恢复窗口不重置；**D-112**：翻页游标与最新页游标分离（刷新不复位翻页位置）、对齐上游 history epoch（head 变清 older）、拼接后按行身份去重（`dedupeChatItems`）—— 修复「Bot 回复重复两次」；≥1 万条首屏/掉帧待真机（T052/NFR-001） | 0.4.14 | D-112 |

### K. v0.4.15 手机端新能力（本轮登记，未实现标 ⬜）

> 本节登记 `v0.4.14 → v0.4.15` 手机端新增/修改的功能点（`mobile/src` 19 文件 + `ds-bot/src/shared/new-part-syntax.js`）。
> 安卓专属规则（明文 relay / 明文图片）标 🔵，决策见 `04-divergence-log.md` D-113。

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| K-01 | `/new-part` 换段指令（单聊执行 / 群聊拒绝 / Agent 透传 / 参数·附件·浏览器拒绝） | `screens/chat/new-part.ts`、`composer.tsx`（onCommand）、`Chat.tsx`（command） | `data/NewPart.ets`、`view/Composer.ets`、`pages/ChatPage.ets` | ✅ | 编译 + 对拍：`NewPartParity` 5 用例（parse 19 / command 72 / send 14 向量，Node 直跑上游 `new-part-syntax.js` + `new-part.ts`）；`ChatApi.newPart`（`new-part` 端点）；拒绝文案中文取上游词典；端到端点击待 host 在线（D-114，06 清单 P0） | 0.4.15 | D-114 |
| K-02 | Bot 详情「开始新段」入口 | `screens/manage.tsx:BotDetails`（canCallEndpoint('new-part') 门控） | `pages/mgmt/BotDetailsPage.ets` | ✅ | 编译：tabs 下方 `MgmtCard`「开始新段」行，`runWrite` 门控 + 成功 `store.refresh()` + `nav.pop()`；原生 `canCallEndpoint` 恒真所以常显（D-114） | 0.4.15 | D-114 |
| K-03 | 发送落点与归档页判定（`sendPart` / `pageArchived`、空新段不自动补读、命令错误提示） | `screens/chat/new-part.ts`、`Chat.tsx`（sendSessionId / onEndReached 守卫 / commandError toast） | `data/NewPart.ets`、`pages/ChatPage.ets`、`data/TeamStore.ets` | ✅ | 编译 + 对拍（`sendPart` 14 场景）；`sendSessionId` 透传进 `sendText`；`refresh` 归档页边沿补读；`loadOlder` 空新段守卫 + 顶部「加载更早」行；`commandError` 与 `fileError` 共用提示行（D-114） | 0.4.15 | D-114 |
| K-04 | 连接器远程 MCP allowlist 阻断 | `team/connectors.ts:isAllowlistBlocked`、`screens/settings-pages.tsx:Connectors` | `data/Connectors.ets`、`data/Models.ets`、`data/Parse.ets`、`pages/settings/ConnectorsPage.ets` | ✅ | 编译 + 对拍：`ConnectorRulesParity` 2 用例（7 状态 × 13 auth 形态 = 91 向量）；状态文案「暂不支持远程连接」、阻断行不给连接/重新登录（D-115） | 0.4.15 | D-115 |
| K-05 | 抽屉「新建」弹层打开即清上次错误 | `nav/ShellB.tsx:115,133` | `pages/Index.ets` | ✅ | 编译：`onNewSheet` 与遮罩点击都清 `addError`（D-116） | 0.4.15 | D-116 |
| K-06 | Release Notes 数据跟进到 0.4.15（生成器入库） | `ds-bot/src/shared/release-notes(-generated).js` | `data/ReleaseNotesData.ets`、`tools/parity/gen-release-notes-ets.mjs` | ✅ | 模拟器升级首启实测弹出「v0.4.15 更新内容」（9 条中文，`ui layout` 读回）；数据 36→39 条（+0.4.13/0.4.14/0.4.15）；`US9Parity` 断言同步（D-116） | 0.4.15 | D-116 |
| K-07 | 安卓明文 relay 限制（`ws://` 仅本地地址、`ANDROID_RELAY_TLS_REQUIRED`、keepalive 立即退出） | `connection.ts:isLocalRelayHost`、`team/link.ts:nonRetryableConfigError`、`team/background-task.ts` | — | 🔵 | **平台专属不跟**：Android 网络安全配置无法表达 IP 段，故在拨号前拦截；HarmonyOS 无此限制（D-113） | 0.4.15 | — |
| K-08 | 安卓 HTTP 图片回退（Markdown 明文图片不加载、保留外链） | `screens/chat/markdown.tsx:MarkdownImage`（`Platform.OS === 'android'`） | — | 🔵 | **平台专属不跟**：Android cleartext 策略；HarmonyOS 无此限制（D-113） | 0.4.15 | — |

---

## 4. 未完成事项（可执行 Backlog）

### P0 · 上架前必须处理

| 项 | 关联 ID | 要做的事 | 验收标准 |
|---|---|---|---|
| 真机签名 | H-15 | ~~DevEco 生成 debug profile，恢复 `signingConfig`~~ ✅ 已完成；上架前换正式证书 | 签名 HAP 可装真机，版本号显示 `0.4.7 (400799)` |
| 扫码配对 | A-03 | 接 ScanKit，复用 `data/Pairing.ets` 解析 | 相机识别配对串后进入握手；取消/拒绝权限有提示 |
| App 更新状态机 | H-07 | 补 semver 比较、白名单、节流、下载中/可安装状态 | 与 `team/app-update-store.ts` 对拍；旧版本不重复提示 |
| Release Notes | H-09 | 首次启动/升版本弹 `ReleaseNotesModal` | 内容取 `team/release-notes.ts`，「不再显示」落盘 |
| 通知回补端到端 | E-02 | 电脑端在手机断网时造通知，恢复网络 | 只补一次、不重复、游标前进 |
| 浏览器画面端到端 | G-08 | 电脑端开 Bot 浏览器会话 | 2s 内出画面，接管/交还/停止可用 |
| Gate 真机验证 | H-10 | 真机触发 `secret-set` / `secret-delete` | 支持生物识别设备弹窗；取消不发请求 |

### P1 · 体验对齐

| 项 | 关联 ID | 要做的事 |
|---|---|---|
| 聊天 LRU | B-05 | 实现 `ChatCache` 16 页，切会话优先读缓存 |
| 乐观对账 | B-06/B-07 | 补 `requestId`，发送/失败/回包按 id 结算并去重 |
| 草稿持久化 | B-12 | 按 `bot/room` id 存草稿，跨页/重启恢复 |
| `@` 提及 | B-13 | Composer 输入 `@` 弹成员过滤列表，选中插入 mention |
| 复制与振动 | B-14/H-11/H-12 | 长按消息复制文本；关键操作接 vibrator |
| 图片头像 | F-04 | `avatars:'ref'` → `image` 端点 → 缓存 → 回退首字母 |
| 通知分组 | E-07 | 按会话分组，已读/关闭能取消对应 tag |
| i18n | H-13 | **新建** `common/I18n.ets`，至少支持 zh-Hans/en |
| ~~用量图表对图~~ | G-11 | ✅ **已完成（22:11）**：模拟器恢复后装机逐项对图，柱状图/热力格/排行/范围胶囊/By 切换全部通过，G-11 转 ✅ |

### P2 · 平台增强（不影响一比一主链路）

| 项 | 关联 ID | 说明 |
|---|---|---|
| Push Kit | E-09 | 换离线秒级推送；接入后与 `notices` 回补共用游标 |
| 后台任务 | A-12 | 鸿蒙后台能力允许时再评估 Headless/Job |
| ArkWeb 文档视图 | C-12 | 需要预览 pdf/html 等格式时再做 |
| 更多文件格式 | C-11 | 当前 docx/txt/md；xlsx/pptx 等待 RN 有对等能力再跟 |
| 传输保持 | C-15 | 大文件后台下载/断点续传 |

---

## 5. 平台限制与「不做」清单

以下项目**不是漏做**，安卓迭代时默认不跟；如需变化先改 `04-divergence-log.md`。

| 差异 | 内容 | 决策 |
|---|---|---|
| D-001 | Android APK 下载 + 安装器 | 鸿蒙三方不能自装 HAP，改跳 AppGallery |
| D-002 | UnifiedPush 离线推送 | 待 Push Kit；当前轮询 + `notices` 回补 |
| D-003 | Android 前台服务 / JobScheduler / Headless / BootReceiver | 只保留退后台断链、回前台重连 |
| D-006 | Android 通知三渠道 | 鸿蒙无等价渠道，改应用级通知 |
| D-007 | `setOnlyAlertOnce` / tag 取消 | 当前同 id 覆盖近似，完整对等挂 P1 |
| D-018～D-025 | Demo 自造 tab / 团队两级 / 链路可视化 / 团队设置页 | 已全部回滚到 RN 结构 |
| D-024 | 鸿蒙保留 `Computers` 路由但无入口 | RN 无独立电脑页，不作为功能缺口 |

---

## 6. 安卓迭代后的同步流程

1. **锁基线**：记录安卓新 tag / commit / 日期；先按 §1.2 的命令跑 `git diff`，确认本地 HEAD 确实是要对齐的提交。
2. **求变更集**：以 §1.1 的旧 commit 为起点，用 `git diff --name-status/--stat` 列改动文件，再按目录看具体 diff。
3. **先改本文**：只对 diff 涉及的功能域补行或更新状态；新增功能写「安卓引入版本」，未实现写 `⬜`；新基线追加到 §1.1。
4. **再改契约**：`03-contract-map.md` 补迁移单元 / 端点；新端点先在 §B 登记。
5. **实现与验证**：按 `编译 → 单测对拍 → 真机链路 → 人工对图` 逐级补证据。
6. **登记差异**：平台限制或主动偏离写 `04-divergence-log.md`，不要悄悄改行为。
7. **同步版本号**：鸿蒙 `versionName` 跟安卓；`versionCode` 用 §1 算法计算。
8. **收口**：更新 `00-current-state.md` 水位与验证清单、`sync-baseline.json` 的 `rnCommit/rnTag/date`；本文状态改为 `✅` 并写证据。

---

## 7. 修订记录

| 版本 | 日期 | 变更 |
|---|---|---|
| v1（v3.1） | 2026-12-06 | 初版；按 9 个功能域登记 100+ 功能点；版本号对齐 `0.4.7 / 400799`；未完成事项分 P0/P1/P2 |
| v2（v3.2） | 2026-12-06 | 设备名改为「品牌 型号代码 - 型号名称」；记录电脑端旧配对名字缓存与重配要求 |
| v1.1 | 2026-12-06 | 台账头部补安卓源仓库路径、当前 HEAD/tag/提交说明/工作区状态；新增基线历史与 `git diff --name-status/--stat` 对比命令；同步流程改为先 diff 再改功能表 |
| v5.2 | 2026-12-21 | **v0.4.15 同步批次**：§1 基线改 `v0.4.15` / `e818174f1`（2026-12-20），鸿蒙版本 `0.4.15 / 401599`，水位 149 文件 / 67518 行 / 194 用例；§1.1 追加 v0.4.15 行；APK 构建点表加 v0.4.15 行；新增 **§3 K 节**（K-01~K-06 ✅、K-07/K-08 🔵 Android 明文限制不跟）；I-04 版本行更新；统计 157 功能点（✅132/🟡13/⬜1/🔵4/⚪7） |
