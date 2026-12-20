# 03 · 契约对照表（Contract Map）

> **现状速览先看 `00-current-state.md`**（水位 + 已验证/未验证清单 + 同步四步）。
> 配套：`01-inventory.md`（事实源）· `02-architecture.md`（架构决策）。
> 本表是**长期维护的唯一迁移单元清单**：把 01-inventory 的 L1–L4 四张表 + 端点表合并成可跟踪的状态表。
> 维护规则见 `02-architecture.md §ADR-6.3`。**任何一轮安卓迭代，先改本表，再改代码。**

**修订记录**

| 版本 | 日期 | 变更 |
|---|---|---|
| v1 | 2026-12-05 | 初版盘点（Batch 0 前）。此时全表基本是「未开始」，水位 39 文件 / 9053 行。 |
| v2 | 2026-12-06 | **按代码实况重写状态列**：Batch 0–5 已完成后回填。水位 84 文件 / 33813 行。补齐 `rnCommit`。新增 §D 本轮核实发现。 |
| v2.5 | 2026-12-06 | 导航与信息架构收口：底部 tab 定 4 档、会话路由化（D-018）、配对标识改 `型号-市场名`（D-019）、设置页去「电脑」（D-020）、链路可视化下沉到卡片（D-021）、调试字段 `rev` 全量下线（D-022）。删 `view/TeleRow.ets`。水位 84 文件 / 33480 行。新增 §D-17～§D-21。 |
| v2.6 | 2026-12-06 | **调试展示统一收口**：`teleShow` → `debugMode`（缺省**关**，旧键不迁移，升级后自动回到关闭态）；团队/设备/会话/抽屉/连接诊断的所有 RTT、心跳、遥测条统一听这一个开关；连接诊断页去掉「外观」组、页首改为「调试」总开关、修掉系统标题栏 + 页内标题的「双标题」；团队页「+」与设备页统一成 48×48 圆形。水位 84 文件 / 33495 行。新增 §D-22。 |
| v2.7 | 2026-12-06 | **团队配置归位**：设置主页「团队」组里的 模型/连接器/能力/用量/密钥/位置 6 项，挪到新建的「团队设置」页（`pages/TeamSettingsPage.ets`，路由 `TeamSettings`），入口在团队详情页右上角齿轮；团队主页保留「+」新建，详情页不再显示「+」。设置页该分组改名「应用」（只剩更新与诊断 / 关于 / 连接诊断）。水位 85 文件 / 33599 行，路由 29→30。新增 §D-23。 |
| v2.8 | 2026-12-06 | **一比一复刻 RN 收口**：补齐 D-009 / D-010 / D-011 / D-012 / D-013 / D-015 / D-017 七个缺口 —— 图形化角色头像（`common/Characters.ets` + `view/CharacterMark.ets` + `view/RoomAvatar.ets`）、Markdown 表格/图片/内联样式、已读游标持久化、深链 `dsbot://pair` 与 `dsbot://open` 冷热启动、附件三端点（`stage-image` / `file-text` / `markdown-image`）全部接到调用点、docx 预览（纯函数 + `zlib` 真机管线）、`@ohos/hypium` 纯函数对拍 **51 例全绿**；另补 D-5 的新建「添加 DSH Agent」失败回显与进行中状态。水位重测 **91 文件 / 34894 行**。另：外壳已按 RN 改回「抽屉 + 栈底会话、无底部 tab」，§A 中仍描述 demo 两级结构的行见 §D-24。 |
| v2.9 | 2026-12-06 | **联调期的三条实修**（真机配对成功后暴露）：① 问询 Dock 点标题真的能收起（`view/Dock.ets` 加 `manual` 标记，RN 的「回到自动」在这里等于点不动）；② 发送按钮从字符 `↑` 改系统符号 `sys.symbol.arrow_up`（原字符在设备字体里画不出，只剩空白圆）；③「＋」改为**系统文件管理器**（`common/FilePick.ets` = `DocumentViewPicker`），图片自动压 2048 走 `stage-image`、其余走 **`stage-file` + `send.files[]`**；`common/ImagePick.ets` 删除。顺手修掉三个真 bug：`parseImageBlob` 少读 `data` 字段（附件图恒为空）、`PhotoCell`/`FileCell` 未 `@ObservedV2`（图与下载进度不刷新）、`ChatBubble.sessionId` 从未被页面传入（一切附件端点都缺 session）。详见 §D-26。 |
| v3.0 | 2026-12-06 | **通知回补接上 + 管理八页视觉收口**：`notices` 端点真正接线（`CursorTransport` 按 `{boot, since}` 拉回补、`RoutingTransport` 在「有 `notices` 能力」与「状态轮询」之间选路，游标按电脑存 `dsbot.notice.cursor`）→ D-015 关闭；八个管理页按 `manage.tsx` 逐项对齐（Memory 改居中弹层编辑、Folder 统一「工作文件夹」、Schedules 改「定时任务」+ 圆形星期钮 + CTA 出卡、Secrets 改「密钥/添加」+ 确认弹窗、BotUsage 立即出三组 `—`、BotBrowser **恢复真实画面**（PixelMap + 2s）、BotNew/GroupNew 文案与控件对齐）；同时移除 Memory/Schedules 上**多于 RN** 的 Gate（RN `GATED` 不含这几个端点）。水位 **91 文件 / 35762 行**。 |

| v3.1 | 2026-12-06 | **版本号对齐 + 功能复刻清单**：`AppScope/app.json5` 改为与安卓基线一致的 `0.4.7 / 400799`（`mobile/app.config.js` 同一算法）；新建 `05-feature-parity.md`，按功能域登记 100+ 功能点的完成状态与缺口，作为后续安卓迭代的产品视角入口。代码水位不变。 |
| v3.2 | 2026-12-06 | **用户反馈实修**：设置根路由接管系统返回，修白屏；会话头部左右按钮垂直居中；设备名改「品牌 型号代码 - 型号名称」。水位 **91 文件 / 35762 行**，见 D-029。 |
| v3.3 | 2026-12-06 | **沉浸式体验**：透明状态栏/底部手势区 + 全屏布局 + 统一安全区避让（状态栏 39vp、底部 28vp），主题切换同步图标明暗；水位 **91 文件 / 35762 行**，见 D-030。 |
| v3.4 | 2026-12-06 | **沉浸式二次收口（D-031）**：用户反馈深色是自己在设置里改的，但状态栏/底部手势区仍与页面不融合。根因是那两段由系统窗口层绘制、透明栏露出的是**系统颜色模式**的窗口底色（与**应用内**主题不同步），且根底色固定 `bg` 而抽屉主体是 `home`。改为系统栏实色跟随顶层页面（`AppState.surface` / `systemBarColor()`）、根布局同色，`EntryAbility.onConfigurationUpdate` + `Index.syncSurface()` 在主题/系统深浅色/抽屉开合时同步。四种场景像素采样三段同色。水位 **91 文件 / 35834 行**，`aa test` 51/51。 |

| v3.5 | 2026-12-06 | **抽屉底部暗带收口（D-032）**：D-031 后用户反馈底部仍有一条横线。颜色偏差放大定位到是 `AppDrawer` 面板 `.shadow(radius:24)` 的**全向高斯扩散**溢出 `safeBottom` 手势区（渐隐、只覆盖面板宽度），并非系统栏色差；上一轮稀疏比例采样恰好跳过该 20~30px 带子才误判为「三段同色」。移除全向阴影，层次仍由 RN 的 32% 遮罩承担。逐行采样：浅色抽屉偏离行 19→**0**、深色抽屉全屏恒定 `#1B1F28`。水位 **91 文件 / 35840 行**，`aa test` 51/51。 |

| v3.6 | 2026-12-06 | **设置页交互收口（D-033 / D-034）**：① 外观等三组分段控件的选中色块不跟随切换 —— 根因是 `@Builder` 基本类型参数按值传递，`app.themeMode` 变化不刷新内部 UI；改为 `@ComponentV2 SettingsSegmented`，`value` 走 `@Param` 直接读 `@Trace` 字段。②「电脑 → 添加电脑」点了没反应 —— 只改了 `hasComputer`，但设置覆盖层是不透明全屏层，把切出来的配对页盖住了；改为沿路由回传 `SheetParam`，置 `app.pairing` 后收起覆盖层。装机逐个点开设置页 11 个入口全部有响应。水位 **91 文件 / 35894 行**，`aa test` 51/51。 |

| v3.7 | 2026-12-06 | **设置页输入框 + 服务商色块 + 用量页 1:1 复刻（D-035 / D-036 / D-037）**：① `ProvidersPage` 的 `chip` / `textAction` 由 `@Builder` 改 `@ComponentV2`（`selected` / `usable` 走 `@Param`），修「已知服务商点了色块不变、添加按钮不亮」；② 输入控件统一 RN `LabeledInput` 版式（1px 边框 / 圆角 10 / 40 高 / 有值才浮 label）并显式设 `placeholderColor(sub)`，修深色模式下 placeholder 暗到看不见的「暗纹」；③ `TeamUsagePage` 按 `usage.tsx` 整体重写，补回堆叠柱状图（By Bot/By model、可点 tip、图例）、53 周热力格、Bots/Other/Models 排行，删掉自造的「按类型」与「明细」段。水位 **91 文件 / 36455 行**。`assembleHap` BUILD SUCCESSFUL；**22:11 装机复验补齐**：服务商色块 `deepseek` 点击后 `#23262D → #69A4B4` 且「添加」按钮亮青可用、深色输入框 1px 边框可见（`#2C2E3A`）且 placeholder 清晰、用量页堆叠柱状图 / 热力格 / 三张排行卡全部渲染，范围胶囊与「按 Bot / 按模型」切换均刷新；`aa test` **51/51**、hilog 无 error（详见 04 §8）。 |

| v3.8 | 2026-12-06 | **非代码文档与配置审计（D-042）**：修正本文 4 处过期描述 —— L1-22 / L1-25 的目标 `common/I18n.ets` 已随 D-041 删除，改为「待新建」；§A.3「Demo 独有只剩三个」实际只剩 `SignalDot` / `StepRail` 两个（`common/QR.ets` 已删）；§D-10 签名条目关闭（debug `signingConfig` 已配，产签名 HAP）。另 `deviceTypes` 去掉 `wearable`、应用数据备份关闭。**代码零改动**，水位仍 **89 文件 / 35448 行**，`aa test` 40/40（详见 04 §13）。 |

## 列约定

| 列 | 取值 |
|---|---|
| `层` | `L1` 数据模型/纯逻辑 · `L2` 能力调用（网络/存储/文件/异步）· `L3` UI/导航/动效 · `L4` 平台能力 |
| `动作` | `沿用`（Demo 已验证，不动）· `扩写`（在现有文件上补）· `新建` · `替换`（Demo 有但内容不对，需重做）· `作废`（无对应能力，不迁移） |
| `状态` | `未开始` · `进行中` · `已完成` · `降级`（功能保留但能力受限）· `不做`。**括号里是证据强度**，见下 |
| `验证方式` | `编译` · `单测对拍`（`node --test` 语义对齐）· `真机-页面` · `真机-链路` · `真机-系统通知` · `人工对图` |
| `端点` | 该单元直接调用的 RPC 端点名，`—` 表示不直接调 |

**证据强度口径**（v2 新增，避免「编过就算完成」）：

- `已完成（真机）` —— 在模拟器/真机上走通了该单元的核心交互，日志或截图可查。
- `已完成（编译）` —— 代码写完、`assembleHap` 通过，**但没有设备证据**。下次改动它之前应补真机。
- `进行中（真机）` / `进行中（编译）` —— 同上，但还有已知缺口（缺口写在括号后）。
- `未开始` —— 目标文件不存在，或存在但是空壳。

> **只有 `已完成（真机）` 允许在没有备注的情况下被下游依赖。** 带「编译」字样的行，读表的人必须知道它没被跑过。

## 当前水位（`docs/migration/sync-baseline.json` 落盘内容）

```json
{
  "rnCommit": "75ad7f7bd45573c1ed2c9b58dcd41f790c9eb104",
  "rnCommitDate": "2026-12-04",
  "rnTag": "v0.4.7",
  "date": "2026-12-06",
  "endpointCount": 100,
  "rnFileCount": 151,
  "demoEtsCount": 91,
  "demoEtsLines": 36455,
  "appVersion": "0.4.7",
  "appVersionCode": 400799,
  "routeCount": 27,
  "testCaseCount": 51
}
```

> `rnCommit` 由盘点人补齐（v2 已填）—— 没有它，§ADR-6.3 的第 1 步 `git diff <commit>..HEAD` 跑不起来，整套跟进规程失效。
> `demoEtsCount/Lines` 含 `entry/src/main/ets` 下全部 `.ets`（**91 个 / 36455 行**，v3.7 重测），不含 `ohosTest`；单测另有 `entry/src/ohosTest/ets/test` 下 7 个文件、**51 个用例**（`aa test` 全绿）。
> `routeCount` = `router_map.json` 的 `routerMap` 条目数（v2.8 实测 27，v2.7 记的是 30 —— 差额来自随 demo 结构删除的 `TeamSettings` / `Diagnostics` 等，见 §D-24）。
> `endpointCount` **重盘为 101**（2026-12-21，D-114）：按 §B 各表逐行重数——B.1=17 · B.2=6 · B.3=3 · B.4=46 · B.5=8 · B.6=20 · B.7=2 = 102 条声明位，`secret-set` 在 B.4/B.6 各出现一次，去重后 **101**（v0.4.15 新增 `new-part`）。此前（2026-12-20，D-102）为 100，见 §D-1 关闭记录。

---

## A. 迁移单元主表

### A.1 L1 · 数据模型 / 纯逻辑

| ID | 层 | RN 源（文件:符号） | 目标 .ets | 动作 | 状态 | 端点 | 批次 | 验证方式 |
|---|---|---|---|---|---|---|---|---|
| L1-01 | L1 | `connection.ts`（interface 区，20 个 interface） | `data/Models.ets` | 扩写 | 已完成（真机，1210 行；32 字段齐，`Prefs` 7 项齐） | — | 0 | 编译 + 真机-链路 |
| L1-02 | L1 | `nav/pending.ts:pendingItemsOf/pendingCountOf` | `data/Pending.ets` | 新建 | 已完成（真机，411 行；含 inbox 分组 / dockFocus / chatTarget） | — | 1 | 真机-页面 |
| L1-03 | L1 | `team/mark-state.ts` | `data/WorkMarks.ets` | 新建 | 已完成（v0.4.12 批次 T019：ownWorkOf/workPhrase/workMarkState/runningActivityOf 逐行对齐；`ui/phrases.ts` 的工作短语一并并入；arkts_check 0 错） | — | v4.1 | 单测对拍（T020） |
| L1-04 | L1 | `team/optimistic.ts` | `data/Outbox.ets`（outbox 模块） | 新建 | 已完成（v0.4.12 批次 T019：乐观行经模块级 outbox 上屏，requestId = localId 幂等，`ChatPage.send/deliver/retry` 接线；`team/optimistic.ts` 在 v0.4.12 已并入 rows.ts 语义） | `send` | v4.1 | 单测对拍（T020） |
| L1-05 | L1 | ~~`team/settled.ts`~~（v0.4.12 已不存在；settled 语义并入 `screens/chat/rows.ts` 的 reconcileOutbox/outbox 对账） | `data/Outbox.ets`（reconcileOutbox/OutboxHistory） | 新建 | 已完成（v0.4.12 批次 T019：sendBaseline/漏页扫描 checkOutboxHistory/confirmedAfter 读戳防晚到页退休；行合并 keysOf/keepSame 同文件） | `chat` 等读端点 | v4.1 | 单测对拍（T020） |
| L1-06 | L1 | `screens/chat/markdown-model.ts` | `view/MarkdownModel.ets` | 新建 | 进行中（真机，解析仍内联于 `view/Markdown.ets` **709 行**，块类型已齐 `para/heading/code/quote/item/table/hr/image`；未独立成文件） | — | 1 | 单测对拍 |
| L1-07 | L1 | `screens/chat/inline-views.ts` | `data/InlineViews.ets` | 新建 | 未开始 | — | 1 | 单测对拍 |
| L1-08 | L1 | `screens/chat/learning.ts` | 并入 `data/Pending.ets` | 新建 | 已完成（真机，learning 提案并入 inbox 列表 `Pending.ets:318`） | — | 1 | 编译 |
| L1-09 | L1 | `chat/enter-key.ts`、`chat/draft-text.ts` | `common/EnterKey.ets`（39 行）+ `Prefs` | 新建 | 已完成（编译；`enterToSend` 三态已落 `Prefs`） | — | 2 | 真机-页面 |
| L1-10 | L1 | `chat/shimmer.ts` | `view/Shimmer.ets` | 新建 | 进行中（v0.4.12 批次 T018：常量（MIN 0.35/MAX 1/STATIC 1/PHASE_MS 900）与 `initialShimmerOpacity` 已内嵌 `view/ActionRow.ets` 并原值导出，未独立 Shimmer.ets） | — | 1 | 人工对图 |
| L1-11 | L1 | `team/notifications.ts`（分类/文案/深链） | `data/NoticeRules.ets` | 新建 | 进行中（真机，分类/文案**内联于** `services/NoticeCenter.ets:245-260`；未独立成文件） | — | 4 | 真机-系统通知 |
| L1-12 | L1 | `team/app-update.ts`（semver/校验/白名单/节流） | `data/UpdateRules.ets` | 新建 | 未开始（`UpdateService` 只做 check + openStore，无 semver 比较 / 节流 / 白名单） | — | 5 | 单测对拍 |
| L1-13 | L1 | `team/app-version.ts` | `services/UpdateService.ets:selfVersion` | 扩写 | 已完成（编译；`bundleManager.getBundleInfoForSelfSync` 取 `versionName (versionCode)`；v3.1 起与安卓同步为 `0.4.7 / 400799`，RN 侧也只用于设置页显示，不上报电脑端） | — | 5 | 编译 |
| L1-14 | L1 | `team/capabilities.ts`（状态聚合排序） | `data/Capabilities.ets` | 新建 | 进行中（真机走查，聚合**内联于** `pages/settings/CapabilitiesPage.ets` 742 行） | — | 2 | 真机-页面 |
| L1-15 | L1 | `team/connectors.ts`（行类型/动作推导 + v0.4.15 `isAllowlistBlocked`） | `data/Connectors.ets` | 新建 | 已完成（v0.4.15 批：`connectorActionOf` / `isAllowlistBlocked` 从 `ConnectorsPage` 内联上移到 `data/Connectors.ets`，行类型 `ConnectorRow`/`ConnectorAuth` 仍在 `data/Models.ets`；对拍 `ConnectorRulesParity`，D-115） | — | 2 | 单测对拍 |
| L1-16 | L1 | `team/memory.ts` | `data/Memory.ets` | 新建 | 进行中（真机走查，**内联于** `pages/mgmt/MemoryPage.ets` 553 行） | `memory-view` | 2 | 真机-页面 |
| L1-17 | L1 | `team/usage.ts` + `ds-bot/src/client/usage-data.js:summarize` | `data/Usage.ets` | 新建 | 进行中（真机走查，**内联于** `pages/TeamUsagePage.ets` 936 行；`KIND_LABELS` 已对齐三级 fallback） | `usage` | 2 | 真机-页面 |
| L1-18 | L1 | `team/seen.ts`、`team/notice-cursor-store.ts` | 并入 `services/NoticeCenter.ets` | 新建 | 已完成（真机；两套水位：状态轮询用 `SEEN_KEY`（inbox/botAt/roomAt），回补用 `CURSOR_KEY`（按 `hostDeviceId` 存 `{boot, seq}`，3s 节流 + `stop()` 强写）。v3.0 起回补链路真正跑起来 → D-015 关闭） | — | 4 | 真机-系统通知 |
| L1-19 | L1 | `team/chat-cache.ts`（LRU 16 页） | `data/ChatCache.ets` | 新建 | 已完成（D-105：`data/ChatCache.ets` 16 页真 LRU + roomHeadPart/canCarryBackfilledRoomHistory 移植；ChatPage 换用 `ChatCache<ChatWindowCache>(16)`） | — | 1 | 真机-页面 |
| L1-20 | L1 | `team/photos.ts`、`avatar-photo.ts` | `view/Avatar.ets` | 扩写 | 进行中（真机，66 行；首字母/色块已用，**图片头像回退链仍未接** —— `avatars:'ref'` 只到 `state`，未走 `image` 端点取图） | `avatar` | 2 | 真机-页面 |
| L1-21 | L1 | `team/pair-input.ts`、`pair-fragment.ts` | `data/Pairing.ets` | 扩写 | 已完成（真机，85 行；配对串解析 + 手动输入） | — | 0 | 真机-页面 |
| L1-22 | L1 | `ui/badge.ts`、`phrases.ts` | `common/I18n.ets`（**待新建**） | 新建 | 未开始（D-041 删掉了 3 行恒等函数占位文件，词条仍未抽） | — | 2 | 真机-页面 |
| L1-23 | L1 | `ui/avatar/clock.ts`、`shown.ts` | `view/CharacterMark.ets` | 新建 | 已完成（真机，播放时钟 + `shown` 轮换；截图验证抽屉蓝鲸鱼、成员页 5×4 格、群头像拼座） | — | 2 | 人工对图 |
| L1-24 | L1 | `ui/avatar/paint.ts`（假 canvas→SVG） | `common/Characters.ets` + `view/CharacterMark.ets` | 替换 | 已完成（真机；**在真 Canvas 2D 上重画**，不再拼 SVG。20 个剪影 path 全部移植，`Path2D` 手写 tokenizer，`destination-out` 做抠洞，`createLinearGradient` 做渐变；`fnv1a` 取色与 RN 对拍一致） | — | 2 | 人工对图 + 单测对拍 |
| L1-25 | L1 | `ui/i18n.ts`、`ui/tokens.ts` | `common/I18n.ets`（**待新建**）、`common/Theme.ets` | 扩写 | 进行中（真机，`Theme.ets` 117 行已就位；`I18n` 占位文件已随 D-041 删除，词条仍硬编码） | — | 2 | 人工对图 |
| L1-26 | L1 | `team/demo*.ts` | — | 作废 | 不做 | — | — | — |
| L1-27 | L1 | `screens/chat/streaming-store.ts`（0.4.10 新） | `data/StreamingStore.ets` | 新建 | 已完成（v0.4.12 批次 T015：双通道 store/`streamingFrameOf` 载荷解析（D-047）；ChatPage `ensureStreamStore` 换绑接线 T019） | — | v4.1 | 单测对拍（T020） |
| L1-28 | L1 | `screens/chat/tail-model.ts`（0.4.10 新，201 行） | `data/TailModel.ets` | 新建 | 已完成（v0.4.12 批次 T016：TailInput 13 分支 → TailCard 类 + kind 判别；模型已移植，渲染接线随 T022/T023） | — | v4.1 | 单测对拍（T020） |
| L1-29 | L1 | `screens/chat/draft-state.ts`（0.4.10 拆出） | `data/DraftState.ets` | 新建 | 已完成（v0.4.12 批次 T017：纯函数逐行对齐；ChatPage `keepChatDrafts` 接线 T019） | — | v4.1 | 单测对拍（T020） |
| L1-30 | L1 | `screens/chat/sensitive-wipe.ts`（0.4.10 新） | `data/SensitiveWipe.ets` | 新建 | 本轮 | — | v4.0 | 单测对拍 |
| L1-31 | L1 | `team/cloud-auth-core.ts`（0.4.8 新，895 行）+ `cloud-auth.ts` | `data/CloudAuth.ets` | 新建 | 本轮 | relay `/v1/auth-info`（HTTP） | v4.0 | 单测对拍 |
| L1-32 | L1 | `nav/pending.ts` v0.4.12（+255：待发队列/settled 对账） | `data/Pending.ets` | 替换 | 已完成（v0.4.12 批次 T014：Inbox PendingItem 扩展 + inboxSummary 1:1 + questionsForChat/viewsForChat 等；**注意**：+255 的「待发队列/outbox」语义规划期误标，实际落在 `data/Outbox.ets`（T019）） | — | v4.1 | 单测对拍（T020） |
| L1-33 | L1 | `team/app-update-store.ts` v0.4.12（semver 状态机/通道/节流） | `services/UpdateService.ets`（扩写） | 替换 | 本轮 | — | v4.0 | 单测对拍 |
| L1-34 | L1 | `ui/tokens-core.ts`（0.4.10 新，87 行）+ `tokens.ts`（palette 新签名） | `common/Theme.ets` | 替换 | 本轮 | — | v4.0 | 单测对拍 |
| L1-35 | L1 | `team/release-notes.ts` v0.4.12（赞助块/Alpha 预发布） | `services/UpdateService.ets` 及弹层 | 扩写 | 本轮 | — | v4.0 | 单测对拍 |
| L1-36 | L1 | `team/live-activity.ts` v0.4.14（1203 行：四态归约 / settle 15s / tracked / steps≤4 / waitGroups） | `data/LiveActivity.ets` | 新建 | 已完成（T009~T014：16 场景 Node 直跑上游对拍；四态/settle/steps/roundSince/waitGroups/单实况；`arkts_check` 0 error） | — | v0.4.14 | 单测对拍 + 真机-系统通知 |
| L1-37 | L1 | `team/model-picker.ts` v0.4.14（分组 / 过滤 / 当前组展开 / 本机 agent 合并 / 档位） | `data/ModelPicker.ets` | 新建 | 未开始（J-04 / T026） | `local-agents` 系 | v0.4.14 | 单测对拍 |
| L1-38 | L1 | `screens/chat/composer-picker.ts` v0.4.14（`@` 触发 / `/` 指令 / 插入与光标） | `data/ComposerPicker.ets` | 新建 | 未开始（J-02/J-03 / T016） | — | v0.4.14 | 单测对拍 + 真机-页面 |
| L1-39 | L1 | `screens/chat/failure-copy.ts` v0.4.14（错误码 → 文案 / 动作） | `data/FailureCopy.ets` | 新建 | 未开始（J-06 / T035） | `resume` 等 | v0.4.14 | 单测对拍 |
| L1-40 | L1 | `screens/chat/side-send.ts` v0.4.14（侧边发送计划 / 会话消失判定） | `data/SideSend.ets` | 新建 | 已完成（J-07 / T040，`DraftSideSendParity` 4 用例） | — | v0.4.14 | 单测对拍 |
| L1-41 | L1 | `ds-bot/src/shared/new-part-syntax.js` v0.4.15（`parseNewPartLine` / `NEW_PART_ALIASES`）+ `screens/chat/new-part.ts`（`newPartCommand` / `pageArchived` / `sendPart`） | `data/NewPart.ets` | 新建 | 已完成（K-01/K-03，`NewPartParity`；D-114） | `new-part` | v0.4.15 | 单测对拍 |

### A.2 L2 · 能力调用

| ID | 层 | RN 源（文件:符号） | 目标 .ets | 动作 | 状态 | 端点 | 批次 | 验证方式 |
|---|---|---|---|---|---|---|---|---|
| L2-01 | L2 | `connection.ts:openLink/callBot/callBotState` | `data/Connection.ets` | 扩写 | 已完成（真机，126 行；`hello.name` 已由固定串 `HarmonyOS` 改为 `deviceLabel()`，见 D-019） | 全部 | 0 | 真机-链路 |
| L2-02 | L2 | `team/link.ts:useTeamLink`（491 行） | `data/TeamStore.ets` | 扩写 | 进行中（真机，526 行；**缺** optimistic / notice 游标持久化） | `state`/`hello` | 0 | 真机-链路 |
| L2-03 | L2 | `store.ts`、`storage.ts` | `data/Store.ets`、`data/SecureStore.ets` | 沿用 | 已完成（真机，Asset + preferences 双路） | — | — | 真机-链路 |
| L2-04 | L2 | `team/gate.ts`、`gated.ts` | `common/Gate.ets` | 新建 | 已完成（编译，123 行；不可用/失败一律放行） | 门控 3 端点 | 5 | 真机-页面 |
| L2-05 | L2 | `team/file-download.ts`（分块 offset/version） | `services/FileFetcher.ets` | 新建 | 已完成（编译，421 行；`done` 终止 + version/size 双保险） | `file-download` | 3 | 真机-页面 |
| L2-06 | L2 | `team/file-preview.ts`（fflate/htmlparser2/marked） | `common/DocxText.ets` + `services/DocxPreview.ets` | 新建 | 已完成（编译 + 单测；txt/md 走 `file-text` 端点 → `ChatPage.readLong`，docx 走本地 `zlib` 解压 + `docxBodyToMarkdown` → GFM 管道表。**没有** WebView 文档视图，统一进整页阅读器 → L3-23 仍不做） | `file-text` | 3 | 单测对拍 |
| L2-07 | L2 | `team/share-file.ts` | 并入 `services/FileFetcher.ets` | 新建 | 进行中（编译；`share` 调用存在，**模拟器无接收方，未验**） | — | 3 | 真机-页面 |
| L2-08 | L2 | `team/transfer-hold.ts` | 并入 `services/FileFetcher.ets` | 新建 | 已完成（D-107：`data/TransferHold.ets` + FileFetcher 下载 / FileApi 分块上传 acquire-release + BackgroundPolicy 延后关链路） | — | 3 | 真机-链路 |
| L2-09 | L2 | `team/background-task.ts`（291 行三段逻辑） | `ability/HeadlessTask.ets` + `workability/` | 新建 | 不做（见 D-003 决定：只保留①退后台断链） | `hello`/`notices` | 4 | 真机-系统通知 |
| L2-10 | L2 | `team/notification-bridge.ts` | `services/NoticeCenter.ets` | 新建 | 已完成（真机；v3.0 起 `RoutingTransport` 选路：`hello.capabilities` 带 `notices` → `CursorTransport`（主），否则/连续失败 → `PollingTransport`（兜底）。真机日志 `call notices ok` 每 5s 一次） | `notices` / `state` | 4 | 真机-系统通知 |
| L2-11 | L2 | `team/notifications-native.ts`（15 方法） | 并入 `services/NoticeCenter.ets` | 新建 | 进行中（真机；`publish` 走 `notificationManager`，通知点按已通过 `wantAgent` 携带 uri（配合 L3-01 深链），**未做**分组/tag 取消的完整对等） | — | 4 | 真机-系统通知 |
| L2-12 | L2 | `team/app-update-store.ts`（状态机） | 并入 `services/UpdateService.ets` | 新建 | 未开始（152 行只有 `check`/`openStore`，无状态机） | `update-check` | 5 | 真机-页面 |
| L2-13 | L2 | `team/app-update-native.ts` | — | 作废 | 不做（见 D-001） | — | — | — |
| L2-14 | L2 | `ui/avatar/host.ts`（帧回调） | `view/CharacterMark.ets` | 替换 | 已完成（真机；ArkUI `Canvas` 的 `onReady` + 自绘帧，无外部 host 回调层） | — | 2 | 人工对图 |
| L2-15 | L2 | `polyfills.ts`（expo-crypto） | `common/Globals.ets` | 扩写 | 已完成（真机，9 行；加密链路依赖它跑通） | — | 0 | 编译 |
| L2-16 | L2 | `link/src/relay-transport.ts` v0.4.12（+191：JWT 白名单 `canSendCloudTokenToRelay`/`isOfficialRelayUrl`、探活重试、`/v1/link`） | `link/RelayTransport.ets` | 扩写 | 本轮（v0.4.12 批次） | — | v4.0 | 单测对拍 |
| L2-17 | L2 | `link/src/direct-host.ts`（0.4.8 新，1025 行直连握手 + Relay 回退） | `link/DirectHost.ets` | 新建 | 本轮 | — | v4.0 | 编译 |
| L2-18 | L2 | `link/src/upgrade-reject.ts`（0.4.8 新，109 行）+ `socket-close.ts`（关闭码归一化） | `link/UpgradeReject.ets` + 并入 `link/Transport.ets` | 新建 | 本轮 | — | v4.0 | 单测对拍 |
| L2-19 | L2 | `team/upload.ts` v0.4.12（238 行：`stage-upload-*` 分块、`bot/conflict`+`expectedOffset` 续传、旧主机回退）+ `photo-bytes.ts`（39 行） | `data/api/FileApi.ets` | 替换 | 本轮 | `stage-upload-start/chunk/finish/abort`、`stage-image`/`stage-file`（回退） | v4.0 | 单测对拍 |
| L2-20 | L2 | `team/save-image.ts` + `save-image-core.ts`（0.4.10：存系统相册） | `services/ImageSave.ets` | 新建 | 本轮（平台映射 photoAccessHelper，优先安全组件） | — | v4.0 | 真机-页面 |
| L2-21 | L2 | `team/link.ts` v0.4.14（hello `boot/seq/revision`；`state` 代际 + forceFull） | `data/Connection.ets`、`data/api/TeamApi.ets`、`data/TeamStore.ets` | 扩写 | 进行中（T005~T007：`hello.revision` + `hostBoot` 已落；代际/forceFull 随 T021） | `hello` / `state` | v0.4.14 | 单测对拍 + 真机-链路 |
| L2-22 | L2 | `mobile/src/team/model-picker.ts` 的本机 agent 读取（`local-agents` / `local-agent-models` / `local-agent-refresh`） | `data/api/TeamApi.ets` | 扩写 | 已完成（编译 T005：三端点 + 不支持/`bot/not-found` → 空列表归一） | `local-agents` 系 | v0.4.14 | 编译 |

### A.3 L3 · UI / 导航 / 动效

| ID | 层 | RN 源（文件:符号） | 目标 .ets | 动作 | 状态 | 端点 | 批次 | 验证方式 |
|---|---|---|---|---|---|---|---|---|
| L3-01 | L3 | `App.tsx`、`index.ts`（启动编排/深链/发行说明） | `pages/Index.ets`、`entryability/EntryAbility.ets` | 扩写 | 进行中（真机；深链 `dsbot://pair`、`dsbot://open` 冷/热启动均直达，`onCreate` + `onNewWant` 两路都读了 `want.uri`；**仍无**发行说明弹窗） | — | 0 | 真机-页面 |
| L3-02 | L3 | `nav/ShellB.tsx`（483 行，11+13 个 Stack.Screen） | `pages/Index.ets` + `router_map.json` | 扩写 | 已完成（真机，**27** 条路由；已按 RN 改回「`Navigation` 栈底就是会话 + 抽屉从左侧覆盖」，**底部 tab 整组删除**；`Settings/Needs/NewBot/NewGroup` 走独立 `sheetNav` 栈做 modal 升起 → D-24） | — | 1–2 | 真机-页面 |
| L3-03 | L3 | `nav/Drawer.tsx` | `view/AppDrawer.ets` + `view/DrawerContent.ets` | 替换 | 已完成（真机，174 + 187 行；宽度 `min(屏宽*0.85, 340)`、遮罩透明度随位移线性、点击关闭，均按 `Drawer.tsx:17-100` 重做。旧 demo 的 `view/DevDrawer.ets` 已删 → D-24） | — | 2 | 真机-页面 |
| L3-04 | L3 | `nav/sheet.tsx`、`notice-banner.ts`、`open-chat.ts`、`drawer-back.ts`、`computers.ts`、`confirm-danger.ts`、`team-list-empty.ts` | 随宿主页面分散 | 新建 | 进行中（真机；`banners` 已接 `Prefs`→`AppState`，`confirm-danger` 内联各页） | — | 1–2 | 真机-页面 |
| L3-05 | L3 | `screens/Chat.tsx`（927 行） | `pages/ChatPage.ets` | 扩写 | 进行中（真机，**898** 行；结构已对齐 RN —— `ChatPage` 是薄路由壳、`ChatPageInternal` 是 UI；图片发送 / 整页阅读器（`bindContentCover` + `MarkdownView`）/ 长文剥离已补齐；**仍缺**分页缓存 LRU 与 outbox `requestId` 对账） | `chat`/`send`/`stop-*`/`file-text` | 1 | 真机-页面 |
| L3-06 | L3 | `screens/manage.tsx`（1312 行，13 屏） | `pages/mgmt/*.ets`（12 文件，6953 行） | 新建 | 进行中（真机走查；12 页全建，逐链路未验） | B 组 45 | 2 | 真机-页面 |
| L3-07 | L3 | `screens/settings-pages.tsx`（812 行，7 屏） | `pages/settings/*.ets`（7 文件，3376 行） | 新建 | 进行中（真机走查；7 页全建） | B 组 | 2 | 真机-页面 |
| L3-08 | L3 | `screens/Settings.tsx`（设置主页 11 项树） | `pages/settings/SettingsHomePage.ets` | 新建 | 已完成（真机，294 行；v2.7 起只剩「手机 / 通知与更新 / 应用」三组 9 项，团队级 6 项移到团队设置 → D-025） | — | 2 | 真机-页面 |
| L3-09 | L3 | （Demo 原有诊断页，无 RN 对应） | — | 作废 | 不做（`pages/DiagnosticsPage.ets` 已随 demo 结构一起删除，调试开关并入「设置 → 应用 → 更新与诊断」。RN 无此页，不复刻 → D-24） | — | — | — |
| L3-10 | L3 | `screens/TeamList.tsx`（206 行） | `view/SidebarList.ets` | 替换 | 已完成（真机基数，555 行；**单团队扁平列表**：Main Bot 磁贴 + 其余 Bot/群合并排序 + 未读数口径对齐 `TeamList.tsx:122`。US6 置顶组拖拽重排走原生 `onMove` + `pin-order` intent，排序纯函数落 `data/SidebarOrder.ets`，见 D-070；旧 demo 两级列表 `view/TeamList.ets` 已删 → D-24） | `pin-order` | 1–2 | 真机-页面 |
| L3-11 | L3 | `screens/NeedsYou.tsx`（72 行） | `pages/NeedsYouPage.ets` | 新建 | 已完成（真机，268 行） | — | 1 | 真机-页面 |
| L3-12 | L3 | `screens/usage.tsx`（325 行，柱/折线/热力） | `pages/TeamUsagePage.ets` | 新建 | 进行中（真机，936 行；文案映射已修，图表形态待人工对图） | `usage`/`usage-summary`/`run-stats` | 2 | 人工对图 |
| L3-13 | L3 | `screens/model-menu.tsx`（249 行） | 并入 `pages/mgmt/BotDetailsPage.ets` | 新建 | 已完成（真机走查；模型/档位抽屉在 Bot 详情页内） | `efforts`/`update-bot` | 2 | 真机-页面 |
| L3-14 | L3 | `screens/side.tsx`（119 行） | `pages/SidePage.ets` | 新建 | 已完成（真机，395 行） | `side-*` 4 个 | 1 | 真机-页面 |
| L3-15 | L3 | `screens/AppUpdate.tsx`（246 行） | `pages/AppUpdatePage.ets` | 新建 | 已完成（真机，503 行；整宽 `blockText` 修掉截断，见 D-001） | `update-check` | 5 | 真机-页面 |
| L3-16 | L3 | `screens/NotificationsSettings.tsx`（282 行） | `pages/NoticeSettingsPage.ets` | 新建 | 已完成（真机，281 行；三组内容，总开关联动子项 `disabled`） | — | 4 | 真机-系统通知 |
| L3-17 | L3 | `screens/Pair.tsx`、`PairCamera.tsx`、`settings-primitives.tsx` | `pages/PairPage.ets` | 扩写 | 进行中（真机，403 行；**相机扫码未接 ScanKit**，只支持手输） | — | 0 | 真机-页面 |
| L3-18 | L3 | `screens/chat/items.tsx`（592 行，9 类 kind） | `view/ChatItems.ets` | 扩写 | 进行中（编译，**939** 行；9 类 kind 齐，附件条 / 图片格 / 「读取全文」链接（`onReadLong`）已建，`ChatFileTarget` 带 `seq/index` 兼容老 host 定位；**端到端仍未验** → D-4 已关闭，剩电脑端发文件） | `image` | 1 | 真机-页面 |
| L3-19 | L3 | `screens/chat/markdown.tsx`（542 行） | `view/Markdown.ets` | 扩写 | 已完成（真机，**709** 行；表格（GFM 管道，单元格内的竖线已转义）/ 图片（`markdown-image` 端点，含 loading 与失败回退）/ 内联样式已补齐，列表按缩进分档 + 有序列表重排 | `markdown-image` | 1 | 人工对图 + 单测对拍 |
| L3-20 | L3 | `screens/chat/dock.tsx`（520 行，9 种卡片；v0.4.12 已删 dock） | `view/PendingCards.ets` + `view/DeepViewCard.ets`（T022/T023；旧 `view/Dock.ets`/`DockCards.ets` 已于 T024 删除） | 重构 | 已完成（编译；13 类 body + `PendingTailCard` 组合层，聊天尾卡 / 「需要你」页共用 → D-054/D-075） | D 组 | 1 | 真机-页面 |
| L3-21 | L3 | `screens/chat/view.tsx`（483 行，蓝图解释器） | `view/ShownView.ets` | 新建 | 已完成（真机，1795 行；**公式已真移植**，见 D-008） | `view-reply`/`dismiss-view` | 1 | 真机-页面 |
| L3-22 | L3 | `screens/chat/composer.tsx`（124 行） | `view/Composer.ets` | 扩写 | 进行中（真机，**262** 行；v2.9 起「＋」接 `common/FilePick.ets:pickAttachments`（`DocumentViewPicker`，任意文件），图片压 2048 后走 `stage-image`、其余走 `stage-file`；草稿 `@` 与跨页持久化仍无） | `stage-image` / `stage-file` | 1 | 真机-页面 |
| L3-23 | L3 | `screens/chat/document-view.tsx` | `view/DocumentView.ets`（ArkWeb） | 新建 | 已完成（D-106：ArkUI `Web` + 上游同款 HTML 壳；ChatPage 阅读器对非文本/非 docx 格式接入） | — | 3 | 真机-页面 |
| L3-24 | L3 | `ui/marks.tsx`、`icons.tsx`、`LiveMark.tsx`、`ReleaseNotesModal.tsx`、`error-boundary.tsx` | `view/Icons.ets`（自绘 Path）+ `view/ReleaseNotesSheet.ets` + 系统符号 | 新建 | 已完成（T051/T055；icons.tsx v0.4.12 增量的 Inbox/File/Close/Pin/Google/GitHub/Zhihu/CloudProvider 全部落位；marks.tsx 本版无图形变更。既存缺口：头像角标 ?/工作点/主 Bot 星未实现 → D-077） | — | 2 | 人工对图 |
| L3-25 | L3 | `team/context.tsx` | `data/TeamStore.ets` + `common/AppState.ets` | 扩写 | 已完成（真机；`@ObservedV2` 单例 + `activeChatId` 抑制） | — | 0 | 真机-页面 |
| L3-26 | L3 | `team/BrowserSession.tsx`（原生空壳） | — | 作废 | 不做 | — | — | — |
| L3-27 | L3 | `screens/chat/pending-cards.tsx`（0.4.10 新，613 行；**dock.tsx 已删除**） | `view/PendingCards.ets` | 新建 | 本轮（v0.4.12 批次）；`view/Dock.ets`/`view/DockCards.ets` 删除 | D 组 | v4.0 | 真机-页面 |
| L3-28 | L3 | `screens/chat/action-row.tsx`（0.4.10 新，51 行；空闲卸载） | `view/ActionRow.ets` | 新建 | 已完成（v0.4.12 批次 T018：常量原值 + shimmer `animateTo` 近似（D-048）；ChatPage `ActivityStabilizer` 挂载接线 T019） | — | v4.1 | 真机-页面 |
| L3-29 | L3 | `screens/CloudSignInPending.tsx`（0.4.10，256 行待定态） | `view/CloudSignInPending.ets` | 新建 | 本轮 | — | v4.0 | 真机-页面 |
| L3-30 | L3 | `screens/Account.tsx`（0.4.8，205 行：provider 列表/已登录态/退出） | `pages/settings/AccountPage.ets`（路由 `Account`） | 新建 | 本轮 | — | v4.0 | 真机-页面 |
| L3-31 | L3 | `screens/chat/rows.ts`（0.4.8，184 行）+ `activity.ts`（0.4.10） | `data/Outbox.ets`（rows 纯逻辑）+ `data/Activity.ets`（activity 稳定化）| 新建 | 纯逻辑已完成（v0.4.12 批次 T019：keysOf/pageWindowOf/reconcileOutbox + resolveActivityTransition/ActivityStabilizer）；`ChatItems` 行分组渲染接线随 T023 | — | v4.1 | 单测对拍（T020）+ 真机-页面 |
| L3-32 | L3 | `screens/chat/photo-actions.tsx`（0.4.10：保存/分享/打开）+ 文档上限/超大提示 | 并入 `view/ChatItems.ets` | 扩写 | 本轮 | — | v4.0 | 真机-页面 |
| L3-33 | L3 | `screens/chat/view.tsx` v0.4.12（±355）+ `ui/DeepViewCard.tsx`（195 行）+ `chat/staged-send.ts` | `view/ShownView.ets`、`view/Markdown.ets`、`pages/ChatPage.ets` | 扩写 | 本轮（Deep View 0.4.0） | — | v4.0 | 真机-页面 |

**Demo 独有、无 RN 对应的组件**（D-041 后只剩两个）：

`view/SignalDot.ets`(124) · `view/StepRail.ets`(61)。
已删除：~~`common/QR.ets`~~(585，配对二维码生成；鸿蒙配对走 `@kit.ScanKit` 扫码，不生成二维码，D-041) · ~~`view/LinkBand.ets`~~(325，链路流光卡) · ~~`view/HeartbeatBar.ets`~~(109) · ~~`view/TeleRow.ets`~~(84，v2.5) · ~~`view/TeamList.ets`~~ · ~~`view/DevDrawer.ets`~~ · ~~`pages/DiagnosticsPage.ets`~~（见 D-24；`grep` 全仓已无引用）。

### A.4 L4 · 平台能力

| ID | 层 | RN 源（文件:符号） | 目标 .ets | 动作 | 状态 | 端点 | 批次 | 验证方式 |
|---|---|---|---|---|---|---|---|---|
| L4-01 | L4 | `DsBotNotificationsModule.kt`（346 行，15 方法） | 并入 `services/NoticeCenter.ets` | 替换 | 降级（真机；渠道→应用级通知，逐渠道设置不可对等 → D-006） | — | 4 | 真机-系统通知 |
| L4-02 | L4 | `DsBotNotifyHelper.kt`（230 行，三渠道/构建/tag 取消） | 同上 | 替换 | 降级（真机；同 id 覆盖 publish 近似 `setOnlyAlertOnce` → D-007） | — | 4 | 真机-系统通知 |
| L4-03 | L4 | `DsBotBackgroundService.kt`（140 行，remoteMessaging 前台服务） | `services/BackgroundPolicy.ets` | 替换 | 降级（真机，199 行；**已定**：只做①退后台 4s 断链 + 回前台重连 → D-003） | — | 4 | 真机-系统通知 |
| L4-04 | L4 | `DsBotSyncJobService.kt`（84 行，JobScheduler 15min） | `workability/WorkSchedulerAbility.ets` | 替换 | 不做（随 D-003 一并放弃，等 Push Kit） | `notices` | 4 | 真机-系统通知 |
| L4-05 | L4 | `DsBotHeadlessRunner.kt`（253 行，无 UI 跑 JS） | `ability/HeadlessTask.ets` | 替换 | 不做（随 D-003 一并放弃） | — | 4 | 真机-系统通知 |
| L4-06 | L4 | `DsBotBootReceiver.kt`（22 行，开机/更新重启） | `StaticSubscriberExtensionAbility` | 替换 | 不做（随 D-003 一并放弃） | — | 4 | 真机-系统通知 |
| L4-07 | L4 | `DsBotUnifiedPushReceiver.kt`（109 行） | `services/NoticeCenter.ets`（`PollingTransport`） | 替换 | 降级（真机；**已定**走服务端轮询，Push Kit 挂待办 → D-002） | `state` | 4 | 真机-系统通知 |
| L4-08 | L4 | `DsBotUpdaterModule.kt`（440 行，下载+SHA+安装器） | `services/UpdateService.ets` | 替换 | 降级（真机，152 行；检查 + 跳 AppGallery，三方不能自装 HAP → D-001） | `update-check` | 5 | 真机-页面 |
| L4-09 | L4 | `ApkFileProvider.kt` + `dsbot_update_paths.xml` | — | 作废 | 不做 | — | — | — |
| L4-10 | L4 | `DsBotAndroidPackage.kt`（RN 模块注册样板） | — | 作废 | 不做 | — | — | — |
| L4-11 | L4 | `team/gate.ts`（生物识别门控） | `common/Gate.ets` | 新建 | 已完成（编译，123 行；与 L2-04 同一文件，**真机弹窗未验**） | `secret-set` 等 | 5 | 真机-页面 |
| L4-12 | L4 | `mobile/app.json` 权限清单（6 项） | `module.json5:requestPermissions` | 扩写 | 降级（真机，**4** 项：`INTERNET`/`GET_NETWORK_INFO`/`CAMERA`/`ACCESS_BIOMETRIC`；`KEEP_BACKGROUND_RUNNING` 随 D-003 撤除） | — | 4 | 编译 |
| L4-13 | L4 | `PairCamera.tsx`（expo-camera） | ScanKit（`@kit.ScanKit`） | 新建 | 未开始（配对页只支持手输） | — | 0 | 真机-页面 |
| L4-14 | L4 | `composer.tsx`、`manage.tsx`（expo-image-picker/manipulator） | `common/FilePick.ets` + ImageKit | 新建 | 已完成（真机；v2.9 起是 `DocumentViewPicker` 选 9 个任意文件，`mime/base64/name` 回传，图片走 `ImageKit` 最长边 2048 压 JPEG；**注意**：`manage.tsx` 的头像选图仍用 `photoAccessHelper`，两处入口不同是有意的） | `stage-image` / `stage-file` | 2 | 真机-页面 |
| L4-15 | L4 | `items.tsx`（Clipboard/Haptics）· `app-version.ts` | pasteboard / vibrator / bundleManager | 新建 | 进行中（编译；`bundleManager` 已用，剪贴板/振动未接） | — | 1 | 真机-页面 |
| L4-16 | L4 | `team/live-activity-bridge.ts`、`live-activity-native.ts`（Android 16 Live Updates / iOS ActivityKit / 小米 Focus 的**上层状态语义**） | `services/LiveView.ets`（Live View Kit：`liveViewManager`，`SystemCapability.LiveView.LiveViewService`，API 11+） | 新建 | 已完成（编译 T011：创建/更新/结束 + 能力/开关双判定 + wantAgent 深链 + 失败静默；仅前台可创建，D-088） | — | v0.4.14 | 真机-系统通知 |

---

## B. 端点表（101 个，按 api client 归属）

> 状态口径：`✅` = 已声明且**有真实调用点**（页面/服务/stroe） · `⚠️` = 已声明但**无调用点**（骨架） · `❌` = 未实现。
> 分组沿用 `01-inventory §4`。**v0.4.15（D-114）**：B.1 新增 `new-part` → 按表逐行重数 B.1=17 · B.2=6 · B.3=3 · B.4=46 · B.5=8 · B.6=20 · B.7=2 = **102 条声明位**，`secret-set` 在 B.4/B.6 各出现一次，去重后 **101**。此前（D-102）重盘为 100（B.1=16，`secret-set` 去重 1），含 `local-agents` / `local-agent-models` / `local-agent-refresh` / `resume` / `resume-room-pause` / `pin-order` / `section-order`。
> v2 核对方式：`grep` 各 `api/*.ets` 的端点字符串 + `grep` 页面/服务层的 `.<method>(` 调用点。

### B.1 `data/api/ChatApi.ets`（核）

| 端点 | 调用点 | 状态 | 备注 |
|---|---|---|---|
| `chat` / `room-chat` / `agent-chat` | `ChatPage.ets` → `loadChat` | ✅ | 附件字段（`files`/`photos`/`presented`）已解析 |
| `agent-session` | `TeamStore.ets:221` | ✅ | |
| `send` | `ChatPage.ets` → `send` → `TeamStore.sendText` | ✅ | 带 `images[]` 与 `files[]`（各自先 `stage-image` / `stage-file` 换句柄再发）；v2.9 前 `files` 未接 |
| `stage-image` | `ChatPage.ets:send`（`store.chat.stageImage`） | ✅ | 选图在 `view/Composer.ets` → `common/FilePick.ets:pickAttachments`（图片压到 2048 的 JPEG）；逐张 `stage-image` 拿句柄 → D-4 已关闭 |
| `stage-file` | `ChatPage.ets:send`（`store.chat.stageFile`） | ✅ | v2.9 新增：非图片附件原字节直传（上限 16 MB），句柄进 `send.files[]`；来源同一入口（`DocumentViewPicker`） |
| `stop-chat` / `stop-agent` / `stop-room-work` | `ChatPage.ets` → `stop` | ✅ | |
| `new-part` | `ChatPage.ets:command`（`/new-part` 指令）、`BotDetailsPage.ets:startNewPart`（「开始新段」） | ✅ | **v0.4.15 新增**：`{botId, sessionId?, manual:true, clean:true}` → `{sessionId}`（host `parts.js:recoverNewPart`）；群聊换段在手机端被拒（K-01），Bot 详情入口是 `canCallEndpoint('new-part', 原生)` 恒真所以常显 |
| `btw-delete` | `ChatPage.ets` | ✅ | |
| `side-new` / `side-ask` / `side-cancel` / `side-close` | `SidePage.ets` | ✅ | |
| `add-agent` | `pages/Index.ets:addAgent`（新建弹层第三项） | ✅ | 条件 `canAddAgent()`；v2.8 补了失败红字与进行中转圈 → D-5 |

### B.2 `data/api/TeamApi.ets`（核基线 + 读）

| 端点 | 状态 | 备注 |
|---|---|---|
| `hello` | ✅ | v0.4.14 起回包多 `revision?`（`mobile/src/team/link.ts:59`）；手机侧同时记录 `boot` 与最新 `revision`，`boot` 变化 → 全量重建（T007/T021） |
| `state` | ✅ | 32 字段全解析；`mergeTeamState` 按块合并。**v0.4.14 代际语义**：读请求携带「代际」（`since + gen`），旧代际的应答直接丢弃并触发重读；`forceFull`（写被拒 / 在途断链后）期间 `since=-1` 取全量，直到该时间点之后发出的读拿到全量应答才清除（T021） |
| `avatar` | ✅ | `avatars:'ref'` 第二跳 |
| `local-agents` | 本轮 | `{}` → `{ detected[], profiles[], custom[] }`（`model-picker.ts:51` `LocalAgentsResponse`）；能力缺失 / 未知端点 → 按「不支持」返回空列表，不报错（T005） |
| `local-agent-models` | 本轮 | `{route}` → 本机 agent 可用模型数组（`state.models` 的 `route/...` 子集）；同上归一 |
| `local-agent-refresh` | 本轮 | `{route?}` → 重扫本机 agent 清单并回最新 roster（同 `local-agents` 形状） |

> 只读门槛：`local-agents` 系在 host 侧属于 `TEAM_ENDPOINTS`（可被配对手机调用），浏览器端由 `BROWSER_ALLOWED` fail-closed 拒绝；
> 鸿蒙的 `common/Permissions.ets:canCallEndpoint` 照此语义实现，未知/不支持时降级为空而不是抛错。

### B.3 `data/api/NoticeApi.ets`（A 组 3）

| 端点 | 状态 | 备注 |
|---|---|---|
| `notices` | ✅ | v3.0 接线：`CursorTransport` 按 `{boot, since}` 拉回补、处理 `reset`/换 `boot`，成功后推进并持久化游标；`RoutingTransport` 在没有该能力或连续 3 次失败时退回 `state` 轮询 |
| `push-register` / `push-unregister` | ⚠️ | 随 D-002 挂待办，未接线 |

### B.4 `data/api/MgmtApi.ets`（B 组 45）

| 域 | 端点 | 状态 |
|---|---|---|
| Bot | `update-bot` · `set-main` · `bot-capability` · `create-bot` · `delete-bot` · `duplicate-bot` | 全 ✅ |
| 群 | `create-room` · `update-room` · `delete-room` · `team-workspace` | 全 ✅ |
| 目录 | `folders` · `folder-list` | 全 ✅ |
| 记忆 | `memory-view` · `memory-ask` · `memory-add` · `memory-edit` · `memory-forget` | 全 ✅ |
| 计划 | `schedules` · `schedule-create` · `schedule-pause` · `schedule-delete` | 全 ✅ |
| 供应商 | `providers` · `provider-key` · `provider-add` · `provider-remove` · `provider-models` | 全 ✅ |
| 供应商 | `provider-save` | ⚠️ 无调用点 —— **与 RN 一致**（RN UI 编辑也走 `provider-add`，见 D-1） |
| 连接器 | `connector-connect` · `connector-disconnect` · `connector-retry` · `connector-cancel` · `connector-client` · `connector-sign-in-code` | 全 ✅ |
| 能力 | `capability-save` · `capability-approve` · `capability-delete` | 全 ✅ |
| 用量 | `usage` · `usage-summary` · `run-stats` | 全 ✅ |
| 密钥 | `secret-delete` · `secret-set` | ✅ |
| 密钥 | `secret-update` | ⚠️ 无调用点（RN UI 亦未用） |
| 诊断 | `diagnostics` · `diagnostics-log` · `diagnostics-clear` | 全 ✅ |
| 模型 | `efforts` | ✅ |

### B.5 `data/api/FileApi.ets`（C 组 3 + 图片 3）

| 端点 | 调用点 | 状态 | 备注 |
|---|---|---|---|
| `file-download` | `services/FileFetcher.ets` | ✅ | 分块；`done` 终止、version+size 双保险 |
| `file-text` | `ChatPage.ets:readLong`（`store.files.fileText`） | ✅ | txt/md 走本端点；`.docx` 不走端点，改 `services/DocxPreview.ets` 本地解压（见 L2-06） |
| `image` | `view/ChatItems.ets`、`view/Avatar.ets` | ✅ | 缩略图/原图两级 |
| `markdown-image` | `view/Markdown.ets:MdImage` | ✅ | 带 `sessionId/path/botId/knownRev` 四参；失败只回退成链接文案，不中断整段渲染 |
| `stage-upload-start` | `data/api/FileApi.ets`（本轮 L2-19） | 本轮 | **v0.4.10 新增**，二进制分块 RPC（首块随调用），返回 `{uploadId, offset, chunkBytes?}`；权威源 `team/upload.ts` |
| `stage-upload-chunk` | 同上 | 本轮 | 二进制，返回 `{id?, offset, done, size?}`；`bot/conflict`+`details.expectedOffset` 驱动续传重试（有上限） |
| `stage-upload-finish` | 同上 | 本轮 | 返回 `{id, size?}` |
| `stage-upload-abort` | 同上 | 本轮 | 取消上传信号 |

> **二进制 RPC 帧**（v0.4.10）：`stage-upload-start/chunk` 为二进制分块端点 —— RPC 帧载荷携带原始字节而非 base64 文本（`frames.ts` 帧上限/计数器对齐 v0.4.12；`data/api/Rpc.ets` 增加 `callBinary` 语义）。旧主机无这些端点时回退整段 `stage-image` / `stage-file`。

### B.7 Relay / 云端 HTTP 与深链（本轮 v0.4.12 新增）

> **v0.4.14 协议层变更：无。** `link/` 目录相对 v0.4.12 只改了 `README.md`（+39/−23），
> 传输 / 帧 / 握手 / 加密代码零变更，因此 `link/*.ets` 不需要跟随；本轮同步只动手机侧 `mobile/`
> 与 host 的读接口语义（`hello.revision`、`state` 代际）。若后续发现确需协议调整，先登记 `04-divergence-log.md` 再改。

| 契约 | 方向 | 说明 |
|---|---|---|
| `GET <relay-origin>/v1/auth-info` | HTTP | 登录方式（provider 列表）与 JWT 要求；权威源 `team/cloud-auth-core.ts` |
| `dsbot://auth/callback` | 深链（新） | 授权回调：冷启动 `EntryAbility.onCreate`、热启动 `onNewWant` → `DeepLink` → `Index` 编排（对应 RN `App.tsx` 的 `parseMobileAuthCallbackUrl`/`takeWebAuthCallbackParams`）；粘贴回退路径同 RN |
| JWT 白名单 | 链路层 | `canSendCloudTokenToRelay` / `isOfficialRelayUrl` 语义随 `link/RelayTransport.ets`（`/v1/link` 路径、探活重试） |

### B.6 `data/api/UpdateApi.ets`（D 组 17）

| 域 | 端点 | 状态 |
|---|---|---|
| 提问 | `answer-question` · `dismiss-question` | `answer-question` ✅ / `dismiss-question` ⚠️ 无调用点 |
| 视图 | `view-reply` · `dismiss-view` | 全 ✅ |
| 审批 | `approval-answer` | ✅ |
| 学习 | `learning-answer` | ✅ |
| 密钥 | `secret-set` · `secret-allow` · `secret-cancel` | 全 ✅ |
| 连接器/邮件 | `connector-request-cancel` · `mail-send-answer` | 全 ✅ |
| 浏览器 | `browser-frame` · `browser-takeover` · `browser-stop` · `browser-give-back` | 全 ✅（`BotBrowserPage` 376 行） |
| 电脑端更新 | `update-check` · `update-install` · `dsh-update-install` | 全 ✅ |
| 恢复（T053） | `resume` · `resume-room-pause` | 全 ✅（`UpdateApi.resume(botId, sessionId?, roomId?)` / `resumeRoomPause(roomId)`；调用点 `pages/NeedsYouPage.ets` 的 blocked / room-paused 卡，对应 RN `NeedsYou.tsx` ItemBody） |

### B.7a 手机应用更新通道的外部契约（T050，D-073）

| 契约 | 方向 | 说明 |
|---|---|---|
| `GET api.github.com/repos/Fei-Craft/DS-Bot/releases?per_page=100` | HTTP | RN `RELEASES_API_URL` 同名；ETag 条件请求（`if-none-match` → 304 = unchanged） |
| `GET github.com/Fei-Craft/DS-Bot/releases/latest` | HTTP | 非 alpha 时 releases API 网络失败 / 403 / 429 / 5xx 的回退（解析 tag） |
| `GET <mirror>/latest-harmony.json` · `<mirror>/alpha-harmony.json` | HTTP | 自定义镜像清单（RN 用 `*-android.json`；鸿蒙按 D-073 换名，字段 version/sha256/hapName/hapUrl/size/releasePageUrl/notes/publishedAt） |
| `GET <download>/SHA256SUMS.txt` | HTTP | 校验摘要（`<64hex>  DS-Bot-<version>-harmony.hap`） |
| HAP 资产名 | 命名 | `DS-Bot-<version>-harmony.hap`（RN `androidApkName` 的鸿蒙对位） |
| prefs 键（本地） | 存储 | `updateMirror` / `updateChannel` / `autoUpdate` / `updateCacheVersion` / `updateCheckAt` / `updateSnapshot`（与 RN 同名）+ `updatePromptedVersion`（鸿蒙新增，D-073） |
| `dsbot.release-notes.last-seen-version` | 存储 | Release Notes 已见版本（RN `RELEASE_NOTES_SEEN_KEY`，SecureStore/preferences） |
| `dsbot.seenAt` | 存储 | 已读时间表（RN `team/seen.ts`，T053） |

### B.7 `data/api/MgmtApi.ets` 侧栏排序（US6，D-070）

| 域 | 端点 | 状态 |
|---|---|---|
| 侧栏 | `pin-order` | ✅ 移动端拖拽重排 intent（`{moveId,targetId,position,sectionId,baseOrder}`，`view/SidebarList.ets:onMove`；host `withSidebarLock` 重算 pinOrder 事务落盘，桌面 `sidebar.js:929` 同款） |
| 侧栏 | `section-order` | ⚠️ 无 UI 调用点（抽屉平铺无分区头，D-070 第 7 点；方法保留） |

---

## C. 维护动作清单（每轮同步照做）

1. 更新 `sync-baseline.json` 的 `rnCommit` / `date` / `endpointCount` / `rnFileCount` / `demoEtsCount` / `demoEtsLines`。
2. 按 `02-architecture.md §ADR-6.3` 四步：取变更集 → 求交集 → 先改契约后改 UI → 登记差异台账。
3. 本表 `状态` 列按 §列约定 的证据强度写：**编译通过最多写 `已完成（编译）`**，真机跑过才写 `已完成（真机）`。
4. 新增端点：先在 §B 加行，再在对应 `api/*.ets` 加方法，最后才允许页面调用。
5. 作废单元（`作废`/`不做`）**保留行不删除**，避免下一轮求交集时「文件消失了却查不到原因」。
6. 方法已写但无调用点时，§B 必须写 `⚠️` 并链到差异台账条目 —— 否则下一轮会误判成"已完成"。

---

## D. v2 本轮核实发现（需跟进）

> 下面每条都在正文里留了 `→ D-N` 的反向引用。**改动前先读这条。**

| ID | 发现 | 影响 | 处置 |
|---|---|---|---|
| **D-1** | B 组此前记 44/45 与清单不符，且 `remote-endpoints.js` 里还有 `provider-detail` 从未进清单 | `endpointCount` 可能少算 | **已关闭（2026-12-20，D-102）**：按 §B 表逐行重数，全表 101 声明位、去重 100（仅 `secret-set` 跨 B.4/B.6）；B 组按表为 46 行（含 `provider-save` / `secret-update` 两个 ⚠️ 无调用点）。`endpointCount` 由 88/91 校正为 **100**。`provider-detail` 不在手机 UI 调用链，按 D-009 维持不迁移 |
| **D-2** | ~~`NoticeApi.notices`（离线回补）**没有任何调用点**~~ | 断网期间的通知不补发 | **已关闭（v3.0）**：`CursorTransport` 接上 `notices`（首连按 `hello.seq` 播种、之后按游标推进；`reset`/换 `boot` 时回放该轮保留条目），`RoutingTransport` 负责在有/无该能力之间切换。**真机已验证端点每 5s 调用成功；「断网期间产生通知 → 回来补弹」的端到端仍需电脑端造事件** |
| **D-3** | ~~`L1-18` 已读游标**未持久化**，重启后 `seen` 归零~~ | 冷启动可能重复弹通知 | **已关闭（v2.8）**：落点在 `services/NoticeCenter.ets`（`SEEN_KEY = 'dsbot.notice.seen'`，`SecureStore` 存放，`persist` 3s 节流 + 退出前强制写一次；三段状态 `seenInbox` / `botAt` / `roomAt`）。重启不重复弹的真机复验仍挂电脑端 |
| **D-4** | ~~`stage-image` / `file-text` / `markdown-image` 三个方法都无调用点~~ | 「发图」「看附件」「看图」三条链路只有壳 | **已关闭（v2.8）**：`stage-image` → `ChatPage.send`（选图 `view/Composer.ets`）；`file-text` → `ChatPage.readLong`；`markdown-image` → `view/Markdown.ets:MdImage`。**仍缺的是电脑端出数据做端到端**，不是代码接线 |
| **D-5** | `ChatApi.addAgent` 曾有「方法已写但无调用点」的记录。**v2.8 复核：调用点其实早就在 `pages/Index.ets`**（新建弹层不在 `DrawerContent`，而在 `Index` 的 `newSheet` builder 里），条件与 RN `ShellB.tsx:57` 一致：`canAddAgent() = hello.capabilities 含 'agents' && team.agents 为空` | 曾误记为缺口；实际只差两处细节 —— ① 失败时 `catch` 为空、**不显示原因**（RN 在弹层底部留红字）；② 行尾无 `ActivityIndicator`、无置灰 | **已补齐（v2.8）**：加 `@Local adding` / `@Local addError`，失败不关弹层并在底部显示红字，进行中行置灰 + 行尾转圈。失败分支无法在模拟器复现（需电脑端拒绝），按 Code Review 收 |
| **D-6** | ~~`Markdown.ets` 缺表格 / 图片 / 内联样式（321 行 vs RN 542 行）~~ | 长回复的表格会退化成纯文本 | **已关闭（v2.8）**：709 行，表格/图片/内联齐；`docxBodyToMarkdown` 产出的 GFM 管道表能直接吃下 |
| **D-7** | `sync-baseline.json` 此前**从未落盘**，水位只活在本表代码块里 | 跟进规程第 1 步没有机器可读输入 | v2 已建文件（见 §当前水位） |
| **D-8** | ~~包名仍是占位 `com.example.ds_bot`~~ | 上架前必须换 | **已定（2026-12-06）**：`io.github.fei2411.dsbot`，与 Android `applicationId` 同名。已全量替换（仅 `AppScope/app.json5` 一处引用）并重编装机验证 |
| **D-10** | ~~签名配置 `.sign/sign-config.json5` 里的 debug profile 把 `bundle-name` 写死成旧包名（`com.example.ds_bot`），改包名后 `SignHap` 报 `00303074`~~ | ~~本地构建暂时摘掉 `signingConfig`，只产未签名 HAP（模拟器可直接装）~~ | **已关闭**：DevEco 重新签发 debug profile 后 `build-profile.json5` 的 `"signingConfig": "default"` 已加回，现产出 `entry-default-signed.hap`。**真机 / 上架仍需正式证书**（当前是 debug profile）。⚠️ 两个配置文件里的口令都是明文，入库前必须摘掉，见 `00-current-state.md` 开头的安全提示 | 已关闭（debug）；上架待办 | 2026-12-06 | `.sign/sign-config.json5`、`build-profile.json5` |
| **D-9** | ~~`ohosTest` 只有 Crypto / QR / LinkCrypto / AlgorithmProbe 四个用例，**没有**「单测对拍」框架~~ | 本表 `验证方式` 列大量写着「单测对拍」，实际无基础设施 | **已关闭（v2.8）**：`@ohos/hypium` 框架已就位，`entry/src/ohosTest/ets/test/Parity.test.ets` 内联了从 RN 源码用 Node 实跑出来的期望值表（`ROSTER_ROWS` 23 行 / `INK_ROWS` 19×2 / `LINK_CASES` 12 条向量），连同既有 4 个文件共 **51 例全绿**。跑法：`aa test -b <bundle> -m entry_test -s unittest OpenHarmonyTestRunner`，末行 `Tests run: 51, Failure: 0, Error: 0, Pass: 51` |
| **D-11** | 会话曾有两套实现：tab 内嵌的 `ChatPageInternal`（有自定义头部/在线点/心跳/标题进详情/`syncActiveChat`）与路由版 `ChatPage`（只有系统标题栏，缺上述全部）。而 Bot 详情/群详情/NeedsYou 等 6 处入口早就在 push `Chat` | **同一个会话因入口不同、长相与行为不同**；且路由版不写 `activeChatId`，从这些入口进会话时通知抑制失效 | **v2.1 已修**：`ChatPage` 改为薄路由壳（`hideTitleBar` + `onReady` 读参 + 注入 `pop`），UI 统一为 `ChatPageInternal`；文件 803→571 行，全仓 ets 33813→33519 行 |
| **D-12** | 底部 tab 原是 5 档（含"会话"），RN 侧根本没有底部 tab | `Index` 里靠 `tabIndex===1` 判断"在会话页"，会话用 `visibility` 隐藏时组件不销毁、`activeChatId` 不自清 | 已去"会话"档改为 4 档；通知抑制去掉 `tabIndex` 判断，只靠 `activeChatId`（`pop` 时 `aboutToDisappear` 清空）。详见 `04-divergence-log.md D-018` |
| **D-13** | 配对握手 `hello.name` 原写死 `'HarmonyOS'`（`Connection.ets:64`） | 电脑端「设备」列表里所有鸿蒙机显示成同一个名字，多设备时无法区分 | 改为 `common/DeviceName.ets:deviceLabel()` → `<型号代码>-<市场名称>`；**两段相同则折叠成一段**（模拟器 `productModel`/`marketName` 同为 `emulator`，不折叠会显示 `emulator-emulator`，用户 12-06 反馈后修）；缺一段只发一段，都取不到回落 `HarmonyOS`。**模拟器无 `marketName`**（`param get const.product.marketname` 报 106），但 `deviceInfo.marketName` 在模拟器上返回 `emulator`，故两段同源。`Connection.openLink` 现打一条 `hello.name=…` 日志便于核对。详见 D-019 |
| **D-14** | 链路追踪卡片（`LinkBand`，带流光特效）原先钉在**团队主 tab 顶部**和**设备页顶部**，各占整块 | 一屏里有多个团队 / 多台设备时，顶部只有一块「当前链路」，会让人误以为是全局状态；设备页那块对非当前设备其实是假数据（数据源是当前链路） | v2.2 已挪位：团队 → 只在**进团队后的详情页**显示（列表顶部不再有）；设备 → 只在**当前设备卡片内部**显示（`bare: true` 去掉自身卡片外壳，避免卡片套卡片）。`LinkBand` 新增 `bare` 参数；设备卡片里当前设备的 rtt/心跳不再重复显示 |
| **D-15** | 设置页原有一项「电脑 → 当前连接的电脑」，跳 `Computers` 路由 | 与设备主 tab 重复；且该路由与主 tab 指向同一页，两处入口状态容易不同步 | v2.3 已移除该行（设置主页 11 项 → **10 项**），`computerName()` 一并删除；`router_map.json` 的 `Computers` 路由保留但暂无调用点。详见 `04-divergence-log.md D-020` |
| **D-16** | 团队 tab 顶部原有一个「在线」胶囊（`ChipDot`）+ 底部一条诊断栏（`TeleRow`：`在线 1 · 断开 0`、rtt、心跳、`rev`） | ① 底部那条的「在线/断开」永远只有 0 或 1（`onlineCount()` 取的是链路状态，不是团队数）；② `rev` 是状态版本号（增量同步用），原样显示对用户无意义；③ 与"每个团队各有状态"的直觉冲突 | v2.4 已改：顶部去掉胶囊，汇总改为 `N 个团队 · M 在线`；每个团队卡片自带状态点+在线/断开，主团队卡片额外带 rtt/心跳；团队页底部诊断栏整条移除，`rev` 不再出现在界面。**注意**：数据层只有一条链路（`store.online`），所以各团队卡片的状态值必然一致，这是模型限制不是 bug |
| **D-17** | `rev`（`TeamState.revision`）原先在**五处**界面露出：团队页顶部胶囊、bot/群行右侧、设备页底部栏、会话页顶部条、`LinkBand` 参数；`rtt` 还带 `'rtt '` 前缀（`rtt 726ms`） | 调试字段外露；`rtt` 前缀属冗余文案（`726ms` 自明） | v2.5 已全量下线：删 `TeamList.revText()`/`syncStatusText()`、`ComputersPage.revLabelText()`、`LinkBand.rev` 参数、`ChatPage` 顶部 `rev` 文本、`TeleRow.rev` 参数；`rtt` 统一只显示数值（`726ms`）。数据层 `revision` **保留**（增量同步还在用），只是不再上屏 |
| **D-18** | 抽查 RN 源码：`mobile/src` 里**不存在** `rtt` / `心跳` / `链路` / `隧道` / `revision` 的任何展示（`grep` 全空） | 团队详情/设备页那套链路可视化（`LinkBand` 的 PH—RL—PC、`TeleRow`）**是 demo 自建的可视化，不是 Android 能力** | 保留（用户认可它的可读性），但记在这里：下一轮同步时**不要**去 RN 找对应实现，也不要把「Android 有、鸿蒙删了」当回归 |
| **D-19** | 设备页底部原有一条 `TeleRow`（`1 隧道 · 269ms · 心跳 15s`），与当前设备卡片内的 `LinkBand` 底部那行**完全重复**；且它对**非当前设备**展示的是当前链路数据 | 同一屏同一份数字出现两次；多设备时误导 | v2.5 已删该 `TeleRow`；`view/TeleRow.ets` 因此无调用点，**整文件删除**（84 个 ets 少一个组件文件，行数 33643→33480 含其它增删） |
| **D-20** | 团队页顶部「＋」（新建成员 / 新建群）位置随 `rev` 胶囊一起调整 | —— | v2.5 已确认「＋」是标题行（`Row`）的**最后一个子元素**，标题列 `layoutWeight(1)` 把它顶到右上角，右侧留白与标题左侧一致（`Space.lg`）。实测 `uitest dumpLayout`：`＋` 边框 `x2 = 屏宽 − 56`（= `Space.lg`），垂直与标题块居中。详见 `04-divergence-log.md D-021` |
| **D-21** | 会话页顶部仍有一条 telemetry 条（`debugMode` 为真时）：`N 条消息 · 心跳 15s · 上下文 —` | `上下文 —` 是**硬编码占位**，上下文 token 数未接（RN 侧也无对应数据源） | `rev` 已去掉（D-17）；整条现在跟随 **调试模式**（缺省关闭即不显示）。占位文案保留，待有数据源再填 |
| **D-22** | 调试信息原先分散在五处、由 `AppState.teleShow`（缺省 **true**）控制：团队卡片 rtt/心跳、团队详情链路卡底行、设备卡片 rtt/心跳、设备抽屉心跳/波形、会话页遥测条；而 `ComputersPage` 非当前设备的 rtt/心跳、`DevDrawer` 的心跳行**根本没接开关**，一直显示 | ① 链路已通，这些数字对用户只剩噪音；② 开关藏在「遥测材质层」这种 demo 措辞下，没人找得到；③ 有的地方接了开关、有的没接，行为不一致 | v2.6 统一收口：`teleShow` **改名 `debugMode`**（键名一起换，旧存档的 `teleShow:true` 不再读取 → 升级即回到关闭态），缺省 `false`；五处展示 + 原先漏接的两处全部接上；开关升格为「设置 → 连接诊断 → 调试」组的第一项，文案改「调试模式」。**代码全部保留**，打开即恢复。连接诊断页同时去掉「外观」组（主题在设置主页）并加 `hideTitleBar` 修掉双标题 |
| **D-23** | 「模型 / 连接器 / 能力 / 用量 / 密钥 / 位置」原先在设置主页的「团队」组里（RN 也是这么放的，`Settings.tsx:97-107`） | ① 设置页混了「这端 App」与「整个团队」两层配置，用户不知道改了影响谁；② 团队详情页右上角被「+」占着，而「+」（新建 bot/群）在主页已有，详情页重复；③ 团队配置没有归口页面 | v2.7 已改：新建 `pages/TeamSettingsPage.ets`（116 行，路由 `TeamSettings`）承载这 6 项；团队详情页右上角改为**齿轮 → 团队设置**，团队主页保留「+」；设置页该分组改名「应用」，只剩 更新与诊断 / 关于 DS Bot / 连接诊断。详见 `04-divergence-log.md D-025`。**注意：v2.8 的一比一重构里该页已随「团队两级结构」一起删除，当前口径见 D-24** |
| **D-24** | **外壳已按 RN 一比一重构，§A/§D-12~D-23 有一批行描述的是已删除的 demo 结构**。实测现状：`router_map.json` **27** 条路由；`pages/` 9 文件 + `pages/mgmt/` 12 + `pages/settings/` 7；`entry/src/main/ets` **91** 文件 / **34894** 行。`Index.ets` 的根内容**就是会话页**，团队列表在抽屉里，**没有底部 tab** | ① 读旧行会以为「底部 4 档 tab」「团队两级列表」「链路流光卡」「团队设置页」「连接诊断页」还在 —— 它们**都不在了**；② §D-12/D-14/D-16/D-19/D-20/D-23 的「处置」写于重构之前，结论已不适用于当前代码，但**作为决策历史仍有效**；③ 路由 30→27 | 已就地更新 L3-02 / L3-03 / L3-09 / L3-10 与本节的 demo 组件清单，其余按新事实重盘留给下一轮。**下一轮同步时不要拿 v2.5–v2.7 的行去和 RN 对差**，先以代码为准 |

| **D-28** | 鸿蒙版本号原为 `1.0.0 / 1000000`，与安卓 `0.4.7` 不一致；且缺一份按功能点追踪完成度的清单 | 后续安卓迭代时无法快速判断「哪些已对齐、哪些还没做」 | **已关闭（v3.1）**：版本号对齐 `0.4.7 / 400799`（算法同 `mobile/app.config.js`）；新建 `05-feature-parity.md`，按 9 个域登记 100+ 功能点与 P0/P1/P2 Backlog。见 `04-divergence-log.md D-028` |

| **D-29** | **v0.4.8~v0.4.12 同步批次的新契约登记**（基线 `75ad7f7bd` → `f45bf59c9`，mobile/link +16234/−1630） | 新增 4 个 RPC 端点（`stage-upload-*`）、relay HTTP `/v1/auth-info`、深链 `dsbot://auth/callback`、3 个新 link 模块（`direct-host`/`upgrade-reject`/`socket-close`）、二进制 RPC 帧；~28 个新迁移单元（见 §A 各表新增行） | 本轮（v4.0）按 §6 流程先登记后实现；期望值对拍沿 D-017 机制 |

## 修订记录（续）

| 版本 | 日期 | 变更 |
|---|---|---|
| v4.0 | 2026-12-15 | **v0.4.12 同步批次契约登记**（T003）：§A.1 新增 L1-27~L1-35（streaming-store/tail-model/draft-state/sensitive-wipe/cloud-auth-core/upload/document-staging/image-cache 等）；§A.2 新增 L2-16~L2-20（RelayTransport JWT/DirectHost/UpgradeReject/SocketClose/ImageSave）；§A.3 新增 L3-27~L3-33（pending-cards/ActionRow/CloudSignInPending/Account/rows-activity/photo-actions/DeepViewCard）；§B.5 新增 `stage-upload-start/chunk/finish/abort` 四端点与二进制 RPC 帧说明；§B.7 新增 relay `/v1/auth-info` 与深链 `dsbot://auth/callback`；L2-12/L1-12（更新状态机）、L3-20（dock→pending-cards）、L3-10（TeamList 拖拽）状态重置为本轮待办。基线：`f45bf59c9`（tag `v0.4.12`）。 |
| v4.1 | 2026-12-16 | **US1 批次落地回写**（T014–T019）：L1-27/L1-28/L1-29（streaming-store/tail-model/draft-state）已完成；L1-03 落点修正为 `data/WorkMarks.ets`（已完成）；L1-04/L1-05 合并落点 `data/Outbox.ets`（乐观发送 + settled 对账，`team/settled.ts` 在 v0.4.12 已不存在、语义并入 rows.ts）；L1-19 进行中（roomHeadPart 已并入 Outbox.ets，LRU 仍缺）；L1-32 已完成（T014，outbox 语义修正见 tasks.md T014 注）；L1-10 进行中（shimmer 内嵌 ActionRow）；L3-28 已完成；L3-31 落点修正为 `data/Outbox.ets` + `data/Activity.ets`（纯逻辑完成，渲染接线随 T023）。适配与考证见 `04-divergence-log.md` D-047~D-053。 |
| v4.2 | 2026-12-17 | **US9/US10 批次契约回写**（T050–T053）：§B.6 新增 `resume` / `resume-room-pause`（`UpdateApi`，调用点 `NeedsYouPage`）；新增 §B.7a「手机应用更新通道的外部契约」——GitHub releases / latest 回退 / `*-harmony.json` 镜像清单 / `SHA256SUMS.txt` / HAP 资产名 / 六+一个 prefs 键 / `dsbot.release-notes.last-seen-version` / `dsbot.seenAt`。落点：`services/AppUpdate.ets`（更新引擎）、`data/ReleaseNotes.ets` + `data/ReleaseNotesData.ets`（生成）、`view/ReleaseNotesSheet.ets`、`data/Seen.ets`、`pages/NeedsYouPage.ets`。差异 D-073~D-075。 |
| v4.3 | 2026-12-21 | **v0.4.15 同步批次契约回写**（D-113~D-116）：§B.1 新增 `new-part`（`ChatApi.newPart`，调用点 `ChatPage.command` 与 `BotDetailsPage.startNewPart`）→ endpointCount 101；§A.1 新增 L1-41（`new-part-syntax.js` + `new-part.ts` → `data/NewPart.ets`）；L1-15 落点补齐 `data/Connectors.ets`（`connectorActionOf` 上移 + `isAllowlistBlocked`）。基线 `e818174f1`（tag `v0.4.15`）。 |