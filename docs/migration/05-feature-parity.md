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
| 安卓基线 commit | **`75ad7f7bd45573c1ed2c9b58dcd41f790c9eb104`** | 2026-12-06 20:40 实测 `git rev-parse HEAD` |
| 安卓基线 tag | `v0.4.7` | `git describe --tags --exact-match HEAD` |
| 基线提交说明 | `Merge pull request #3151 from Fei-Craft/chore/release-0.4.7` | 提交日期 2026-12-04 |
| 基线工作区 | **干净**（`git status --short` 无输出） | 说明：当前 diff 只包含已提交改动 |
| 安卓版本号来源 | `ds-bot/package.json` 的 `version` | `mobile/app.config.js` 读取它，不读 `mobile/package.json` 的 `0.1.0` |
| 安卓 versionCode 算法 | `((major*1000+minor)*1000+patch)*100 + (pre ?? 99)` | `0.4.7` → `400799`；预发布 `0.4.0-rc.1` → `400000 + 1` |
| 鸿蒙版本号 | **`0.4.7` / `400799`** | 2026-12-06 对齐；`AppScope/app.json5` |
| 鸿蒙代码水位 | 91 个 `.ets` / 35615 行 / 27 条路由 / 51 个单测 | 不含本文档 |

### 1.1 基线历史（只追加，不覆盖）

| 记录日期 | 安卓 tag | 安卓 commit | 提交日期 | 鸿蒙对齐版本 | 说明 |
|---|---|---|---|---|---|
| 2026-12-06 | `v0.4.7` | `75ad7f7bd45573c1ed2c9b58dcd41f790c9eb104` | 2026-12-04 | `0.4.7 / 400799` | 当前功能台账基线；工作区干净 |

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

**当前统计（v3.8，随实现更新）**：✅ 74 · 🟡 15 · ⬜ 16 · 🔵 2 · ⚪ 4，**合计 111 个功能点**（v3.8：H-15 真机签名由 ⬜ 转 🟡 —— debug `signingConfig` 已配，上架仍需正式证书）。

---

## 3. 功能总表

### A. 启动、配对与连接

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| A-01 | 启动编排与首屏路由 | `App.tsx`、`index.ts` | `pages/Index.ets`、`EntryAbility.ets` | ✅ | 真机；未配对进 Pair，已配对进抽屉 + 栈底会话 | 0.4.7 | v2.8 |
| A-02 | 配对串解析与手动输入 | `team/pair-input.ts`、`pair-fragment.ts` | `data/Pairing.ets`、`pages/PairPage.ets` | ✅ | 真机；手动配对成功 | 0.4.7 | v2.8 |
| A-03 | 相机扫码配对 | `screens/PairCamera.tsx` | `pages/PairPage.ets` + ScanKit | ⬜ | **缺 ScanKit 接入**；当前只支持手输（L4-13） | 0.4.7 | — |
| A-04 | 加密链路握手 | `connection.ts:openLink` | `link/*`、`data/Connection.ets` | ✅ | 真机；Noise IK、帧、RPC 全通 | 0.4.7 | v2.8 |
| A-05 | `hello` / `state` 同步与合并 | `team/link.ts` | `data/TeamStore.ets`、`data/Merge.ets` | ✅ | 真机；32 字段全解析、分块合并 | 0.4.7 | v2.8 |
| A-06 | 设备名「品牌 型号代码 - 型号名称」 | `phone-name.ts` | `common/DeviceName.ets` | ✅ | 2026-12-06 修订；真机按系统字段生成，模拟器实测 `HUAWEI emulator`；电脑端旧配对需移除后重配才刷新 | 0.4.7 | v3.2 |
| A-07 | `dsbot://pair` 冷/热启动 | `App.tsx` | `common/DeepLink.ets`、`EntryAbility` | ✅ | 真机；`onCreate` + `onNewWant` 两路 | 0.4.7 | v2.8 |
| A-08 | `dsbot://open` 冷/热启动 | `nav/open-chat.ts`、`App.tsx` | `common/DeepLink.ets`、`AppState` | ✅ | 真机；`kind=needs` 直达 | 0.4.7 | v2.8 |
| A-09 | 断线重连与状态恢复 | `team/link.ts` | `data/TeamStore.ets` | ✅ | 真机；重连不重置内存游标 | 0.4.7 | v3.0 |
| A-10 | 退后台断链、回前台重连 | `team/background-task.ts` ① | `services/BackgroundPolicy.ets` | ✅ | 真机；按 D-003 只保留这一段 | 0.4.7 | v3.0 |
| A-11 | 多电脑管理页 | RN 无独立页 | `pages/ComputersPage.ets` | ⚪ | 路由保留、无入口；RN 只有配对设备列表（D-020） | — | — |
| A-12 | 后台 JS / 开机自启 / 15min Job | `background-task.ts` ②③、Android Service | — | ⚪ | D-003 决策放弃，等 Push Kit | 0.4.7 | — |

### B. 会话、消息与输入

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| B-01 | 团队/Bot/群扁平列表与未读数 | `screens/TeamList.tsx` | `view/SidebarList.ets` | ✅ | 真机；Main Bot + 其余合并排序 | 0.4.7 | v2.8 |
| B-02 | 抽屉手势、遮罩、点击关闭 | `nav/Drawer.tsx` | `view/AppDrawer.ets`、`view/DrawerContent.ets` | ✅ | 真机；宽度 `min(85%,340)`、位移联动 | 0.4.7 | v2.8 |
| B-03 | Bot / 群聊切换与会话路由 | `screens/Chat.tsx`、`ShellB.tsx` | `pages/ChatPage.ets` | ✅ | 真机；`bot:` / `room:` 路由 | 0.4.7 | v2.8 |
| B-04 | 历史消息分页加载 | `team/link.ts`、`Chat.tsx` | `pages/ChatPage.ets:loadChat` | ✅ | 真机；每次一页 | 0.4.7 | v2.8 |
| B-05 | 聊天页 LRU 缓存（16 页） | `team/chat-cache.ts` | `data/ChatCache.ets` | ⬜ | **当前无 LRU**，来回切会话重复拉取（L1-19） | 0.4.7 | — |
| B-06 | 乐观消息上屏 | `team/optimistic.ts` | `pages/ChatPage.ets:send` | 🟡 | 真机；`local=true` 先上屏，**缺 requestId 对账/去重**（L1-04） | 0.4.7 | v2.9 |
| B-07 | 发送失败重试/状态结算 | `team/optimistic.ts`、`settled.ts` | `pages/ChatPage.ets` | 🟡 | 失败文案已有；**无独立 settled 对账层**（L1-05） | 0.4.7 | v2.9 |
| B-08 | 停止生成 | `Chat.tsx:stop` | `pages/ChatPage.ets:stop` | ✅ | 真机；`stop-chat` / `stop-agent` / `stop-room-work` | 0.4.7 | v2.8 |
| B-09 | 删除临时消息 | `Chat.tsx` | `pages/ChatPage.ets` | ✅ | 端点 `btw-delete` 有调用点 | 0.4.7 | v2.8 |
| B-10 | 消息状态标记 | `team/mark-state.ts` | 散落各页 | ⬜ | **未独立实现**（L1-03） | 0.4.7 | — |
| B-11 | 回车发送三态 | `chat/enter-key.ts` | `common/EnterKey.ets` + `Prefs` | ✅ | 编译；三态已落盘，真机交互待补 | 0.4.7 | v2.8 |
| B-12 | 草稿跨页持久化 | `chat/draft-text.ts` | `Prefs` / `ChatPage` | ⬜ | **未实现**；离开页面草稿丢失 | 0.4.7 | — |
| B-13 | `@` 成员提及与选择 | `chat/composer.tsx` | `view/Composer.ets` | ⬜ | **未实现**（L3-22） | 0.4.7 | — |
| B-14 | 长按复制 / 振动反馈 | `chat/items.tsx` | `view/ChatItems.ets` | ⬜ | **剪贴板/振动未接**（L4-15） | 0.4.7 | — |
| B-15 | 「需要你」待办列表 | `screens/NeedsYou.tsx` | `pages/NeedsYouPage.ets` | ✅ | 真机；inbox 合并 learning 提案 | 0.4.7 | v2.8 |
| B-16 | 侧栏对话 Side | `screens/side.tsx` | `pages/SidePage.ets` | ✅ | 真机；`side-*` 4 端点 | 0.4.7 | v2.8 |
| B-17 | 通知抑制当前会话 | `team/context.tsx`、`ShellB.tsx` | `common/AppState.ets`、`NoticeCenter` | ✅ | 真机；`activeChatId` 精确匹配 | 0.4.7 | v2.8 |

### C. 富文本、附件与文档

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| C-01 | Markdown 标题/段落/代码/引用/列表 | `screens/chat/markdown.tsx` | `view/Markdown.ets` | ✅ | 真机 + 单测；709 行 | 0.4.7 | v2.8 |
| C-02 | GFM 表格与转义竖线 | `chat/markdown.tsx` | `view/Markdown.ets` | ✅ | 单测对拍；docx 管道表可渲染 | 0.4.7 | v2.8 |
| C-03 | Markdown 图片与失败回退 | `chat/markdown.tsx` | `view/Markdown.ets:MdImage` | ✅ | `markdown-image` 四参；失败回退链接 | 0.4.7 | v2.8 |
| C-04 | 行内粗斜/删除线/任务列表 | `chat/inline-views.ts`、`markdown.tsx` | `view/Markdown.ets` | ✅ | 真机 + 单测 | 0.4.7 | v2.8 |
| C-05 | 数学公式 | `chat/markdown.tsx` | `common/Formula.ets` | ✅ | 真移植；D-008 | 0.4.7 | v2.8 |
| C-06 | 文件系统选择任意附件 | `chat/composer.tsx` | `common/FilePick.ets` | ✅ | 真机；`DocumentViewPicker` 最多 9 个 | 0.4.7 | v2.9 |
| C-07 | 图片压缩后发送 | `team/photos.ts` | `common/FilePick.ets` + ImageKit | ✅ | 真机；最长边 2048 JPEG → `stage-image` | 0.4.7 | v2.9 |
| C-08 | 非图片附件发送 | `chat/composer.tsx` | `common/FilePick.ets`、`ChatApi.stageFile` | ✅ | 真机；`stage-file` → `send.files[]`，上限 16MB | 0.4.7 | v2.9 |
| C-09 | 附件缩略图/原图/下载进度 | `chat/items.tsx` | `view/ChatItems.ets` | ✅ | 真机；`@ObservedV2` 修复异步重绘 | 0.4.7 | v2.9 |
| C-10 | txt/md「读取全文」 | `team/file-preview.ts` | `pages/ChatPage.ets:readLong` | ✅ | `file-text` 端点 → 整页阅读器 | 0.4.7 | v2.8 |
| C-11 | docx 本地解压与正文预览 | `team/file-preview.ts` | `common/DocxText.ets`、`services/DocxPreview.ets` | ✅ | 真机管线单测；`zlib` + GFM | 0.4.7 | v2.8 |
| C-12 | 其他文档格式预览 | `chat/document-view.tsx` | `view/DocumentView.ets`（ArkWeb） | ⬜ | **未实现**；当前统一文本阅读器（L3-23） | 0.4.7 | — |
| C-13 | 文件分块下载 | `team/file-download.ts` | `services/FileFetcher.ets` | ✅ | 编译；`done` 终止 + version/size 双保险 | 0.4.7 | v2.8 |
| C-14 | 系统分享文件 | `team/share-file.ts` | `services/FileFetcher.ets` | 🟡 | 编译；模拟器无接收方，真机待验（L2-07） | 0.4.7 | v2.8 |
| C-15 | 传输保持 / 后台下载 | `team/transfer-hold.ts` | `services/FileFetcher.ets` | ⬜ | **未实现**（L2-08） | 0.4.7 | — |

### D. Dock、问询与动态视图

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| D-01 | 9 类问询/审批卡片 | `screens/chat/dock.tsx` | `view/Dock.ets`、`view/DockCards.ets` | ✅ | 真机；9 类齐 | 0.4.7 | v2.8 |
| D-02 | 点标题收起已展开 Dock | `chat/dock.tsx` | `view/Dock.ets` | ✅ | 真机；`manual` 区分自动/手动 | 0.4.7 | v2.9 |
| D-03 | 蓝图视图解释器 | `screens/chat/view.tsx` | `view/ShownView.ets` | ✅ | 真机；1795 行 | 0.4.7 | v2.8 |
| D-04 | 视图提交/关闭 | `chat/view.tsx` | `view/ShownView.ets` | ✅ | `view-reply` / `dismiss-view` | 0.4.7 | v2.8 |
| D-05 | Shimmer 加载动画 | `chat/shimmer.ts` | `view/Shimmer.ets` | ⬜ | **未实现**（L1-10） | 0.4.7 | — |
| D-06 | InlineViews 独立渲染层 | `chat/inline-views.ts` | `data/InlineViews.ets` | ⬜ | 语义已并入 Markdown，未独立（L1-07） | 0.4.7 | — |
| D-07 | 问题 dismiss | `chat/dock.tsx` | `DockCards` | 🟡 | `dismiss-question` 已声明但无调用点；与 RN 一致 | 0.4.7 | — |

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

### F. 团队、成员与群聊

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| F-01 | 图形化角色头像（20 剪影） | `ui/avatar/paint.ts` | `common/Characters.ets`、`view/CharacterMark.ets` | ✅ | 真机 + 单测；Canvas 重画、fnv1a 对拍 | 0.4.7 | v2.8 |
| F-02 | 头像时钟 / shown 轮换 | `ui/avatar/clock.ts`、`shown.ts` | `view/CharacterMark.ets` | ✅ | 真机截图 | 0.4.7 | v2.8 |
| F-03 | 群头像拼座 | `ui/avatar/*` | `view/RoomAvatar.ets` | ✅ | 真机截图 | 0.4.7 | v2.8 |
| F-04 | 图片头像与回退链 | `team/photos.ts`、`avatar-photo.ts` | `view/Avatar.ets` | 🟡 | 首字母/色块可用；**`avatars:'ref'` 未走 `image` 取图**（L1-20） | 0.4.7 | v2.8 |
| F-05 | 新建 Bot | `screens/manage.tsx:NewBot` | `pages/mgmt/BotNewPage.ets` | ✅ | 走查；名字/形象/颜色/模型/指令 | 0.4.7 | v3.0 |
| F-06 | 编辑 Bot | `manage.tsx:BotEdit` | `pages/mgmt/BotEditPage.ets` | ✅ | 走查；分组顺序已对齐 | 0.4.7 | v2.8 |
| F-07 | Bot 详情 | `manage.tsx:BotDetails` | `pages/mgmt/BotDetailsPage.ets` | ✅ | 走查；模型/档位菜单在页内 | 0.4.7 | v2.8 |
| F-08 | 删除/复制/设主 Bot | `manage.tsx` | `BotDetailsPage`、`BotEditPage` | ✅ | 端点全有调用点；逐链路真机待补 | 0.4.7 | v2.8 |
| F-09 | 新建群聊 | `manage.tsx:NewGroup` | `pages/mgmt/GroupNewPage.ets` | ✅ | 走查；成员圆形勾选 | 0.4.7 | v3.0 |
| F-10 | 群详情 | `manage.tsx:GroupDetails` | `pages/mgmt/GroupDetailsPage.ets` | ✅ | 走查；空公告居中、成员行无箭头 | 0.4.7 | v2.8 |
| F-11 | 群设置 | `manage.tsx:GroupSettings` | `pages/mgmt/GroupSettingsPage.ets` | ✅ | 走查；工作目录文案对齐 | 0.4.7 | v2.8 |
| F-12 | 添加 DSH Agent | `nav/ShellB.tsx` | `pages/Index.ets:addAgent` | ✅ | 编译/走查；失败红字 + 进行中态 | 0.4.7 | v2.8 |
| F-13 | 成员在线/未读/等待手OFF 状态 | `TeamList.tsx`、`manage.tsx` | `SidebarList`、`BotDetails` | 🟡 | 主状态已展示；逐链路真机未全验 | 0.4.7 | v2.8 |
| F-14 | 团队空态与排序 | `nav/team-list-empty.ts`、`TeamList.tsx` | `view/SidebarList.ets` | ✅ | 真机走查 | 0.4.7 | v2.8 |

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
| H-07 | App 更新状态机/节流/semver | `team/app-update-store.ts`、`app-update.ts` | `UpdateService` | ⬜ | **只有 check + openStore**，无状态机/白名单/节流（L1-12、L2-12） | 0.4.7 | — |
| H-08 | 版本号显示 | `team/app-version.ts` | `UpdateService:selfVersion` | ✅ | `versionName (versionCode)`；本次起与安卓同号 | 0.4.7 | v3.1 |
| H-09 | Release Notes 弹窗 | `ui/ReleaseNotesModal.tsx` | — | ⬜ | **未实现**（L3-24） | 0.4.7 | — |
| H-10 | 生物识别门控 | `team/gate.ts` | `common/Gate.ets` | 🟡 | 编译；不可用/失败放行，**真机弹窗未验**（L4-11） | 0.4.7 | v2.8 |
| H-11 | 剪贴板 | `chat/items.tsx` | — | ⬜ | **未接**（L4-15） | 0.4.7 | — |
| H-12 | 振动反馈 | `chat/items.tsx` | — | ⬜ | **未接**（L4-15） | 0.4.7 | — |
| H-13 | i18n 词条 | `ui/i18n.ts` | `common/I18n.ets`（**待新建**） | 🟡 | 占位文件已随 D-041 删除，当前中文文案仍硬编码（L1-25） | 0.4.7 | v2.8 |
| H-14 | 错误边界 | `ui/error-boundary.tsx` | — | ⬜ | **未实现**（L3-24） | 0.4.7 | — |
| H-15 | 真机签名与上架 | Android 签名链 | `build-profile.json5` | 🟡 | **debug `signingConfig` 已配**（D-10 关闭，产签名 HAP）；上架仍需正式证书 | 0.4.7 | v2.8 |

### I. 质量与可维护性

| ID | 功能点 | 安卓 RN 源 | 鸿蒙落点 | 状态 | 证据 / 缺口 | 安卓引入 | 鸿蒙对齐 |
|---|---|---|---|---|---|---|---|
| I-01 | 数据模型 32 字段 / Prefs 7 项 | `connection.ts` | `data/Models.ets` | ✅ | 真机 + 编译 | 0.4.7 | v2.8 |
| I-02 | 88 个 RPC 端点覆盖 | `ds-bot/src/host/*` | `data/api/*.ets` | ✅ | 3 个声明无调用点与 RN 一致；详见 03 §B | 0.4.7 | v3.0 |
| I-03 | 纯函数对拍单测 | RN Node 测试 | `ohosTest/Parity.test.ets` | ✅ | 51/51；角色/墨色/深链/Markdown/docx | 0.4.7 | v2.8 |
| I-04 | 版本号与安卓同步 | `mobile/app.config.js` | `AppScope/app.json5` | ✅ | `0.4.7` / `400799` | 0.4.7 | v3.1 |
| I-05 | 功能复刻清单 | 本文 | 本文 | ✅ | 新建；后续安卓迭代按 §6 维护 | 0.4.7 | v3.1 |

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
