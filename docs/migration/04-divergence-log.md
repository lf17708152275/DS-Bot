# 04 · 差异台账（Divergence Log）

> **摘要版见 `00-current-state.md §3`**（30 条一行一个）。
> 从 `02-architecture.md §附录 A` 迁出（条目超 15 条，按 `§6.2` 规则独立成文）。
> 表头与字段定义见 `02-architecture.md §6.2`，此处只记事实与决定。
>
> **读法**：`决策` 列写 `已定` 的条目，行为已按鸿蒙列落地；写 `待定` 的，说明当下**没有**对应能力，不要按 Android 行为预期它。
> `状态` 列对应 `03-contract-map.md` 的同一单元，两表必须一致。

| 编号 | 功能 | Android 行为 | 鸿蒙行为 | 原因类别 | 影响面 | 决策 | 日期 | 上游锚点 |
|---|---|---|---|---|---|---|---|---|
| D-001 | 应用自更新 | 应用内下载 APK → SHA256 双校验 → FileProvider 拉起安装器 | 只做「检查更新 + 跳分发渠道」，安装由系统承担（三方不能自装 HAP） | 平台限制 | `AppUpdatePage.ets`、设置主页更新行 | **已定**（用户 12-05） | 2026-12-05 | `rn:mobile/plugins/android-native/DsBotUpdaterModule.kt:install@1-440` `endpoint:update-check` |
| D-002 | 离线推送 | UnifiedPush v2：用户自选分发器、自建服务器、端点注册/轮转 | **暂不实现 Push Kit**，走服务端轮询（`PollingTransport`）；无自选分发器生态 | 平台限制 + 产品决策 | `NoticeCenter.ets`、A 组全部 | **已定**（用户 12-05）；Push Kit 挂待办 | 2026-12-05 | `rn:mobile/plugins/android-native/DsBotUnifiedPushReceiver.kt@1-109` `endpoint:push-register` |
| D-003 | 后台实时保活 | `remoteMessaging` 前台服务常驻，断线 4s 宽限，秒级推送 | **只做①**：退后台申请短时任务 + 4s 断链，回前台归还 + 重连。②延迟任务 / ③持续任务**放弃** | 平台限制 + 产品决策 | `BackgroundPolicy.ets`（199 行）、连接稳定性 | **已定**（用户 12-06，实测通过） | 2026-12-06 | `rn:mobile/plugins/android-native/DsBotBackgroundService.kt@70-133`、`rn:mobile/src/team/link.ts:BACKGROUND_DISCONNECT_MS@20` |
| D-004 | 周期同步间隔 | JobScheduler 15min 精确 | **不做**。随 D-003 撤销 `WorkSchedulerExtensionAbility`，等 Push Kit | 产品决策 | 离线通知回补延迟 | **已定**（随 D-003 撤销） | 2026-12-06 | `rn:mobile/plugins/android-native/DsBotSyncJobService.kt@21-65` `endpoint:notices` |
| D-005 | 电池优化豁免 | `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` 一键跳转 | 无对等 API，改为文案引导到「设置-应用-耗电管理」 | 平台限制 | `NoticeSettingsPage.ets` hint | **已定**（文案引导已落） | 2026-12-06 | `rn:mobile/src/screens/NotificationsSettings.tsx:224-229` |
| D-006 | 逐渠道通知设置 | 跳系统「通知渠道」页 | 鸿蒙无逐渠道设置页，降级为应用级通知设置；总开关关闭时子项 `disabled` + hint 说明 | 平台限制 | `NoticeSettingsPage.ets` 三组内容 | **已定**（降级实现） | 2026-12-06 | `rn:mobile/src/screens/NotificationsSettings.tsx:164-174` |
| D-007 | `setOnlyAlertOnce` | 更新同 tag 通知不重复响铃 | 以「同 id 覆盖 `publish`」近似，未逐项核实 NotificationKit 等价项 | 平台限制 | 长任务进度通知 | **已定**（近似方案） | 2026-12-06 | `rn:mobile/plugins/android-native/DsBotNotifyHelper.kt@51-89` |
| D-008 | ShownView 公式 | `deep-view/core` 求值 `{ '=': expr }` | **真移植**：`common/Formula.ets` 1022 行，`compileFormula` / `show` / `formatNumber`；非占位 | 平台限制 | `ShownView.ets`、`memory-ask` 视图、`Goal` | **已定**（用户 12-05 选「移植」） | 2026-12-06 | `rn:mobile/src/screens/chat/view.tsx:val@40-49`、`rn:mobile/src/deep-view.d.ts@1-12` |
| D-009 | docx 预览 | `fflate` + `htmlparser2` + `marked` 解压/净化，渲染 HTML | **已实现**：`common/DocxText.ets`（WordprocessingML → Markdown：标题按 `w:pStyle`、段落、`w:br`、`w:tab`、表格）+ `services/DocxPreview.ets`（`@ohos.zlib.decompressFile` 解 zip）。阅读器对 `.docx` 用 `MarkdownView` 排版 | 平台限制（无 `DocumentView`/WebView 预览层） | `views` 无、`ChatPage.readLong`、`services/DocxPreview` | **已定**（12-06，用户要求补全） | 2026-12-06 | `rn:mobile/src/team/file-preview.ts@1-4,121-179` `endpoint:file-text` |
| D-010 | Markdown 渲染 | `marked@18` 全量 + 自研 table/image 扩展 | **已实现**：`view/Markdown.ets` 手写 tokenizer，覆盖代码块/标题/引用/有序无序任务列表/**GFM 表格**/**独立图片**（`markdown-image` → data URI）/分隔线，内联粗斜体、`~~删除线~~`、行内码、链接；**嵌套列表**按 RN 的 `• ◦ ▪` 分档缩进，有序列表按「起点 + 序号」重排 | 平台限制（无 marked） | 聊天全部文本 | **已定**（12-06） | 2026-12-06 | `rn:mobile/src/screens/chat/markdown.tsx@54-542`、`markdown-model.ts:76-113` |
| D-011 | 深链 | `dsbot://pair`、`dsbot://open?kind=&id=&host=` | **已实现**：`module.json5` 注册 `dsbot` scheme（`entity.system.browsable` + `ohos.want.action.viewData`）；`common/DeepLink.ets` 按 RN `parseOpenChatUrl` 口径解析（authority 必须是 `open`、大小写敏感、`+` 当空格）；`EntryAbility.onCreate/onNewWant` → `AppState.deliverLink`（回调直投，不用 `@Monitor`）；通知点按用 `wantAgent` 携带同一条 uri | 待定 → 已定 | 通知点按、外部唤起 | **已定**（12-06） | 2026-12-06 | `rn:mobile/App.tsx:135-152`、`rn:mobile/src/team/notifications.ts:198-213` |
| D-012 | 头像绘制 | 假 canvas → SVG 字符串（`paint.ts`） | **已实现**：`common/Characters.ets` 一比一移植角色表/别名/墨色双档/fnv1a 派生；`view/CharacterMark.ets` 用 ArkUI Canvas 重画 SVG 剪影（`Path2D` + `destination-out` 挖透明眼睛 + 渐变）；`view/RoomAvatar.ets` 复刻群头像拼座 | 平台限制（无 SVG 渲染） | 全部头像/群头像 | **已定**（12-06） | 2026-12-06 | `rn:mobile/src/ui/marks.tsx`、`rn:mobile/src/ui/avatar/paint.ts@1-200`、`ds-bot/src/client/characters.js` |
| D-013 | 附件端到端 | 选图 → 压缩 → `stage-image` → 上传 → 下载 → 预览 → 分享 | **三个端点都有调用点**：`stage-image`（`Composer` 选图 → `ChatPage.send`）、`file-text`（附件点按「读取全文」→ 阅读器）、`markdown-image`（`Markdown` 内嵌图 → data URI）；`file-download` 补齐 `seq`/`index` 老附件定位 | 待定 → 已定 | `ChatItems` / `Composer` / `Markdown` / `ChatPage` | **已定**（12-06；端到端需电脑端发文件复验） | 2026-12-06 | `rn:mobile/src/screens/chat/items.tsx@99-140`、`rn:mobile/src/screens/Chat.tsx:354-381` |
| D-014 | 应用包名 | `io.github.fei2411.dsbot`（Android `applicationId`） | **同名沿用**：鸿蒙 `bundleName` = `io.github.fei2411.dsbot` | 产品决策（对齐优先） | 上架、设备配对、后续所有构建 | **已定**（2026-12-06，我推荐 + 用户授权自定） | 2026-12-06 | `rn:mobile/app.json:android.package@33` |
| D-015 | 通知回补与已读游标 | 连上后按 `{boot, since}` 调 `notices` 拉回补；`notice-cursor-store` 按电脑 `hostDeviceId` 持久化 `{boot, seq}`；`reset`/换 `boot` 时回放该轮保留条目 | **两半都接上**：① 已读游标 `SEEN_KEY`（状态轮询用，200 条上限、3s 节流）；② v3.0 起 `CursorTransport` 走 `notices` 回补 —— 首连按 `hello.seq` 播种（历史不回放）、之后按游标推进，`reset`/换 `boot` 有历史游标才回放；游标按电脑存 `dsbot.notice.cursor`；`RoutingTransport` 在「`hello.capabilities` 含 `notices`」与「状态轮询」之间选路（连续 3 次失败退回），两者互斥，不会双弹 | 对齐（无差异） | 通知去重、断网/重启回补 | **已定**（12-06 第四批） | 2026-12-06 | `rn:mobile/src/team/notices.ts@1-48`、`rn:mobile/src/team/notice-cursor-store.ts@1-150`、`rn:mobile/src/team/link.ts@341-390` `endpoint:notices` |
| D-016 | 添加 DSH Agent 入口 | `ShellB.tsx:57` 新建弹层第三项：`hello.capabilities` 含 `agents` 且 `team.agents` 为空时出现，`call('add-agent')` → 关弹层关抽屉 → `refresh` → 打开该 agent 会话；失败红字留弹层底部 | **同口径已实现**：调用点在 `pages/Index.ets:addAgent`（新建弹层在 `Index` 的 `newSheet` builder，不在 `DrawerContent`），条件同 RN；12-06 补上失败红字（不关弹层）与行尾转圈 + 置灰 | 对齐（无差异） | `pages/Index.ets`、`ChatApi.addAgent` | **已定**（12-06；曾误记为「无调用点」，见 `03 §D-5`） | 2026-12-06 | `rn:mobile/src/nav/ShellB.tsx:57-74,132-141` `endpoint:add-agent` |
| D-017 | 单测对拍基础设施 | `node --test` 语义对拍 | **已建**：`ohosTest/.../Parity.test.ets`，25 个用例对拍「角色派生 / 墨色表 / 深链解析 / 回车语义 / 长文标记 / Markdown 块与行内」，期望值由 Node 直接跑 RN 源码生成；另有 docx 管线 4 例（造 zip → 解压 → 解析）。当前 `aa test` **51/51 通过** | 待定 → 已定 | `03-contract-map` 的 `验证方式` 列可信度 | **已定**（12-06） | 2026-12-06 | `rn:mobile/src/team/link.ts@1-491`、`rn:mobile/src/team/notifications.test.ts` |
| D-018 | 底部导航结构 | **无底部 tab**：`ShellB.tsx` 是单栈，主屏为团队列表，`Chat` 是普通栈屏，设置在嵌套栈里；配对是未配对时的全屏页，Computers 位于 `Settings → Computers` | **已改回与 RN 一致**：`Index.ets` 的 `Navigation` 根内容就是会话页，团队列表在左侧抽屉（`view/AppDrawer` + `view/DrawerContent`），`Settings/Needs/NewBot/NewGroup` 走独立 `sheetNav` 栈做 modal 升起，**没有底部 tab**。（4 档 tab 方案已撤销，`router_map.json` 30 → 27 条） | 产品决策（用户 12-06 先定 4 档，后要求「一比一按照安卓的转」→ 撤销） | `Index.ets`、`router_map.json` | **已定（改为一比一）** | 2026-12-06 | `rn:mobile/src/nav/ShellB.tsx@340-411` |
| D-019 | 配对时的客户端标识 | `hello.name = phoneName(Platform.OS, Platform.constants)`：Android 取 `Manufacturer + Model`，iOS 取 `iPhone`/`iPad` | `hello.name = deviceLabel()`：**`品牌 型号代码 - 型号名称`**，如 `HUAWEI SGT-AL10 - HUAWEI Mate 80`；代码与名称相同则折叠，缺名称只发品牌 + 代码，都取不到回落 `HarmonyOS`。模拟器系统字段本身为 `emulator`，所以显示 `HUAWEI emulator`，这不是旧格式残留 | 产品决策（用户 2026-12-06 指定「当前手机实际机型：型号代码-型号名称」） | 电脑端「设备」列表显示的手机名 | **已定**（2026-12-06 20:45 修订） | 2026-12-06 | `rn:mobile/src/phone-name.ts@1-5`、`rn:mobile/src/connection.ts:openLink@224-242` |
| D-020 | 设置页「电脑」入口 | `Settings.tsx:68` 手机组第一项 `Row label={t('Computers')} value={computer?.name} → navigate('Computers')` | **与 RN 一致**：设置页手机组第一项就是「电脑 / <电脑名> >」。曾一度移除（4 档 tab 时期），一比一重构后已恢复。（`router_map.json` 的 `Computers` 路由在引擎里，会话内不再作为主 tab） | 对齐（无差异） | `pages/settings/SettingsHomePage.ets` | **已定**（12-06 回滚后复核） | 2026-12-06 | `rn:mobile/src/screens/Settings.tsx@67-96` |
| D-021 | 新建入口位置 | `ShellB.tsx:123/128` 把 `NewBot / NewGroup` 放在**常驻抽屉底部**（抽屉属导航层，鸿蒙侧没有对应常驻抽屉） | 团队页标题行最右一个「＋」圆钮，点开 `bindMenu` 两项（新建成员 / 新建群）。能力等价（同两条路由、同样流程），只是入口形态不同 | 产品决策 + 平台差异 | `view/TeamList.ets:MainContent.build()` 头部 `Row` | **已定**（用户 2026-12-06：「＋号就可以放右上角了」） | 2026-12-06 | `rn:mobile/src/nav/ShellB.tsx:123-131` |
| D-022 | 链路可视化（`LinkBand` / 诊断行） | **RN 侧完全没有**：`mobile/src` 里搜不到 `rtt` / `心跳` / `链路` / `隧道` / `revision` 的展示 | 保留 demo 自建的链路卡（PH—RL—PC 三段 + 隧道 + agents + `726ms · 心跳 15s`），位置收敛为「团队详情页顶部」「当前设备卡片内部」；调试字段 `rev` 已全量下线 | 产品决策（demo 既有资产，用户认可可读性） | `view/LinkBand.ets`、`TeamList` 详情、`ComputersPage` 当前设备卡片 | **已定**（2026-12-06） | 2026-12-06 | —（无上游：demo 独创，见 `03 §D-18`） |
| D-023 | 团队/设备的状态展示粒度 | RN 团队列表**不展示在线状态**（只有未读与会话预览） | 每个团队卡片自带状态点 + `在线 / 连接中 / 已断开`，主团队卡片额外带 `726ms · 心跳 15s`；页面顶部只留汇总 `N 个团队 · M 在线` | 产品决策（用户 2026-12-06：「每个团队都有状态，放到卡片上」） | `view/TeamList.ets:TeamCard`、`ComputersPage` | **已定** | 2026-12-06 | `rn:mobile/src/screens/TeamList.tsx@1-200` |
| D-024 | 调试模式开关 | **无对应设置**：`Settings.tsx` / `settings-pages.tsx` 里没有任何 telemetry / debug 开关，RN 也不展示 rtt、心跳、隧道 | 「设置 → 连接诊断 → 调试」里的**调试模式**总开关，控制全App 的 RTT / 心跳 / 遥测条显示；**缺省关闭**，代码保留 | 产品决策（用户 2026-12-06：「整体链路已经通了，可以不展示了，代码可保留…统一加个开关」） | `common/AppState.ets:debugMode`、`pages/DiagnosticsPage.ets`、`TeamList`、`ComputersPage`、`DevDrawer`、`ChatPage` | **已定** | 2026-12-06 | —（无上游：demo 自造的诊断层） |
| D-025 | 团队级配置的入口位置 | `Settings.tsx:97-107`：Models / Connectors / Capabilities / Usage / Secrets / Location 全在**设置页**的「Team」组里，与手机设置混在一起 | 设置页只留「这端 App」的东西（手机 / 通知与更新 / 应用）；团队级 6 项移到**团队设置**页（`pages/TeamSettingsPage.ets`，路由 `TeamSettings`），入口 = 团队详情页右上角**齿轮**；团队主页仍用「+」新建成员 / 群 → 两个入口按「列表=增，详情=配」分工 | 产品决策（用户 2026-12-06：「设置中的团队入口放到团队详情中，加号只在团队主页展示，腾出位置给团队设置」） | `SettingsHomePage.ets`（9 项 / 3 组）、`TeamSettingsPage.ets`（新）、`TeamList.ets` 头部、`router_map.json`（+1 条） | **已定** | 2026-12-06 | `rn:mobile/src/screens/Settings.tsx:97-107` |
| D-026 | 输入卡的「＋」与问询卡片的收起 | 「＋」= `expo-image-picker.launchImageLibraryAsync`（**只拉相册**，只能发照片）；问询卡片点标题 = `onExpand(null)`，而 `null` 又会被 `active` 回落到第一条需要你的卡片 | ①「＋」= `DocumentViewPicker`（**系统文件管理器**，任意文件）：图片压 2048 JPEG 走 `stage-image`，其余原字节走 `stage-file` → `send.files[]`；②问询卡片点已展开的标题 = **真的收起全部**（`Dock` 加 `manual` 标记） | 用户诉求（2026-12-06：「发送只能选图片，应该拉起手机的文件系统，不是图库系统」「审核弹窗无法缩小」） | `common/FilePick.ets`（新，替代并删除 `common/ImagePick.ets`）、`view/Composer.ets`、`view/Dock.ets`、`data/api/ChatApi.ets`（+`stageFile` / `send.files`）、`data/TeamStore.ets`（`sendText` +`files`）、`pages/ChatPage.ets` | **已定**（真机验证：txt 与 png 各发一条，回显正常） | 2026-12-06 | `rn:mobile/src/screens/chat/composer.tsx@60-71`、`rn:mobile/src/screens/chat/dock.tsx@112-125`、`rn:ds-bot/src/host/channel.js:1481`（`stage-file`）、`:1494`（`send.files`） |

| D-027 | 管理八页的细粒度版式 | `manage.tsx` 的 `Memory / Folder / Schedules / Secrets / BotBrowser / Usage / NewBot / NewGroup`：居中弹层编辑记忆、`Working folder` 统一标题、`N entries` / `Nothing saved yet`、`Schedules` / `New task`、`Secrets` / `Add`、`Usage`/`Model`/`Runs` 三组立即出现（缺值 `—`）、浏览器真实画面（2s）、新建 Bot/群的形状/颜色/成员选择 | **逐项对齐**（v3.0）：Memory 编辑器改 `bindContentCover` 居中卡片（主题 + 内容 + 取消/保存）、删掉自造的「问记忆 / 记忆条目 ·」标题与页脚说明；Folder 标题固定「工作文件夹」，`文件夹 / 文件夹路径 / 使用这个文件夹 / 上面没有文件夹。`；Schedules 改「定时任务」、星期钮改 36 圆、CTA 移出卡片、删除不再二次确认；Secrets 改「密钥 / 添加」、行只留名字 + 范围、删除走确认弹窗 + 门控；BotUsage 立刻出三组占位；BotBrowser 恢复 PixelMap 画面 + 2s 刷新 + 胶囊按钮；BotNew 去掉头像下名字、分组改「名字/形象/颜色」；GroupNew 成员组不带计数、勾选改圆形 | 对齐（无差异，残留见下） | 管理台八页 | **已定**（12-06 第四批） | 2026-12-06 | `rn:mobile/src/screens/manage.tsx@214-1312` |

| D-028 | 版本号与功能复刻台账 | `mobile/app.config.js` 从 `ds-bot/package.json` 读 `version`，并按 `((major*1000+minor)*1000+patch)*100 + (pre ?? 99)` 生成 Android `versionCode`；基线 `0.4.7` → `400799` | `AppScope/app.json5` 已对齐 **`0.4.7 / 400799`**；另建 `05-feature-parity.md`，按 9 个功能域登记 100+ 功能点（已完成 / 部分完成 / 未开始 / 平台降级 / 不做），附 P0/P1/P2 Backlog 与安卓迭代同步流程 | 产品决策（版本一致 + 可追踪） | `AppScope/app.json5`、`docs/migration/05-feature-parity.md`、`03/00/sync-baseline` | **已定**（12-06 第五批） | 2026-12-06 | `rn:mobile/app.config.js@1-27`、`rn:ds-bot/package.json:version` |

| D-029 | 设置返回白屏与会话头部按钮对齐 | RN 设置 Sheet 的系统返回逐层 pop 或关闭 Sheet；左右头部按钮均垂直居中 | `SettingsRoutePage` 根 `NavDestination` 增加 `onBackPressed`：子页存在则 pop，根页则关闭覆盖层，避免 Navigation 自行消费返回后留下空路由；会话页左侧 44×44 按钮外补居中 `Column`（`Stack` 不支持 `justifyContent`），与右侧侧聊按钮中心线对齐 | 缺陷修复 | `pages/settings/SettingsHomePage.ets`、`pages/ChatPage.ets` | **已定**（20:50 截图 + 编译 + 51 单测） | 2026-12-06 | `rn:mobile/src/nav/ShellB.tsx:407-462`、`rn:mobile/src/screens/Settings.tsx:65-109` |> **D-027 残留差异**（都记在这里，不另开条目）：① `Schedules` 对 `available:false` 仍按「需重启 / 插件被关 / 报错 / 加载中」分因说明（RN 只有一句「去插件页打开」，归档到 D-004 的降级语境）；② `Folder` 保留 RN 没有的「只浏览」模式（无 `onPick` 时），方便从设置页直接看目录，不写回；③ `Memory / Schedules / BotUsage / BotBrowser` 顶部保留一行归属名（RN 把名字放在系统标题栏，鸿蒙自绘头部只能二选一）；④ `Memory` 的弹层不做点遮罩关闭（`ClickEvent` 没有 `stopPropagation`，避免误触），用「取消」关闭；⑤ 早前给 `memory-*` / `schedule-*` 加的 Gate 已移除 —— RN `team/gated.ts` 只保护密钥/连接器/能力/安装这类端点。

| D-030 | 状态栏与底部手势区沉浸式 | RN 依赖 `react-native-safe-area-context` + `expo-status-bar` 让内容延至系统栏；系统栏透明、内容避让 | `EntryAbility` 开启 `setWindowLayoutFullScreen(true)` 并把状态栏/导航栏底色设透明；`AppState` 保存状态栏 39vp / 底部手势区 28vp 安全区（旋转时随 `avoidAreaChange` 更新），`Index` 最外层背景 `expandSafeArea` 延伸、内层统一避让；主题切换同步系统栏图标明暗 | 体验优化（用户 2026-12-06 反馈） | `EntryAbility.ets`、`common/AppState.ets`、`pages/Index.ets` | **已定**（深浅色截图 + 51/51 单测） | 2026-12-06 | `rn:mobile/App.tsx` |
> **D-019 说明**：用户 20:45 再次明确格式为「当前手机实际机型」，已修订为 `品牌 型号代码 - 型号名称`。字段均来自 `deviceInfo` 的 `Startup.SystemInfo` 常量，无需权限。**模拟器实测 `productModel=marketName=emulator`**，因此模拟器只能显示 `HUAWEI emulator`；真机不会走这个兜底。另：电脑端 `DeviceRegistry.authorize()` 只在首次配对保存名字，旧配对不会因重连自动刷新，需要移除设备后重新配对。
>
> **D-023 说明**：数据层只有**一条**链路（`store.online` / `rttMs()` / `revision` 都是全局单例），所以「每个团队各有状态」目前只是**展示位置**的修正，各卡片的数值必然同源。要真正做到「按团队各自在线」，需要上游 `state` 事件提供 per-team 的链路信息 —— 这条要记到与电脑端协议对齐的待办里。

---

## 与 `03-contract-map.md` 的对应关系

| 台账条目 | 对照表单元 |
|---|---|
| D-001 | L2-13（作废）、L3-15、L4-08 |
| D-002 | L4-07、L2-10、L2-11 |
| D-003 | L2-09（不做）、L4-03、L4-04 / L4-05 / L4-06（不做） |
| D-004 | L4-04 |
| D-005 / D-006 / D-007 | L4-01、L4-02、L3-16 |
| D-008 | L3-21（`Formula.ets` 走 L1 侧无独立行） |
| D-009 / D-013 | L2-06、L3-23、L3-18 |
| D-010 | L1-06、L3-19（`view/Markdown.ets`） |
| D-011 | L3-01（`common/DeepLink.ets`、`EntryAbility`） |
| D-012 | L1-23、L1-24、L2-14（`common/Characters.ets`、`view/CharacterMark.ets`、`view/RoomAvatar.ets`） |
| D-014 | 全局（`AppScope/app.json5`） |
| D-015 | L1-18、L2-10（`services/NoticeCenter.ets`） |
| D-016 | L3-10、`ChatApi.addAgent`（实际调用点在 `pages/Index.ets:addAgent`） |
| D-017 | `ohosTest/ets/test/Parity.test.ets`（框架落在 `entry_test` 模块） |
| D-018 | L3-02、L3-05（会话路由化）；`Index.ets` / `ChatPage.ets` / `NoticeCenter` |
| D-019 | L2-01（`Connection.openLink` 的 `hello.name`）、`common/DeviceName.ets` |
| D-020 | L3-08（设置主页 10 项）、`ComputersPage.ets`（设备页作为主 tab） |
| D-021 | L3-10（团队页头部 `＋` 入口，`TeamList.ets:MainContent`） |
| D-022 | L3 附表「Demo 独有组件」（`view/LinkBand.ets`，无上游实现）、`ComputersPage` 当前设备卡片 |
| D-023 | L3-10（`TeamCard` 状态行）、L3 附表（设备卡片内 telemetry） |
| D-024 | L3-09（`pages/DiagnosticsPage.ets`，连接诊断）、`common/AppState.ets:debugMode`、L3-10 / L3-05 / L3-06 的诊断展示 |
| D-025 | L3-08（设置主页 9 项）、`pages/TeamSettingsPage.ets`（新增，L3-02 路由表 +1）、L3-10（详情页齿轮 / 主页「+」） |
| D-026 | L3-22（`view/Composer.ets`，`＋` 入口）、L4-14（`common/FilePick.ets`，替换 `ImagePick.ets`）、§B.1（`stage-file` 新端点）、`view/Dock.ets`（§A L2-09 / `DockCards`） |
| D-027 | L3-10～L3-14（`pages/mgmt/*` 八页）、L1-16 / L1-17（数据投影）、`view/MgmtUI.ets`（控件语义） |
| D-028 | 全局（`AppScope/app.json5` 版本号）、`05-feature-parity.md`（功能复刻清单） |
| D-029 | `pages/settings/SettingsHomePage.ets`（根路由返回）、`pages/ChatPage.ets`（左侧头部按钮居中） |
| D-030 | `EntryAbility.ets`（透明栏/全屏布局/安全区）、`common/AppState.ets`（安全区与图标刷新）、`pages/Index.ets`（全局背景与安全区 padding） |
| D-031 | `entryability/EntryAbility.ets`（系统栏实色 + `onConfigurationUpdate`）、`common/AppState.ets`（`surface` / `systemBarColor()`）、`pages/Index.ets`（`syncSurface()`、根背景同色） |
| D-032 | `view/AppDrawer.ets`（抽屉面板，移除全向 `.shadow()`） |
| D-033 | `pages/settings/SettingsHomePage.ets`（`segmented` @Builder → `SettingsSegmented` 组件） |
| D-034 | `pages/settings/SettingsHomePage.ets`（「电脑」路由带 `SheetParam`）、`pages/ComputersPage.ets`（`addComputer()` 置 `pairing` + 收起覆盖层） |
| D-035 | `pages/settings/ProvidersPage.ets`（`chip` / `textAction` → `ProviderChip` / `TextAction` 组件） |
| D-036 | `view/MgmtUI.ets`（`MgmtField` 对齐 RN `LabeledInput`）、`pages/settings/ProvidersPage.ets`（`SecretField`）、`pages/settings/ConnectorsPage.ets`（3 处输入） |
| D-037 | `pages/TeamUsagePage.ets`（按 `usage.tsx` 整体重写，删除自造区块） |
| D-038 | 全工程输入控件占位色补齐（`mgmt/{SecretsPage,MemoryPage,SchedulesPage,FolderPage,BotNewPage}`、`pages/PairPage.ets`、`view/Composer.ets`） |
| D-039 | `pages/SidePage.ets`（移除 `.title('侧聊')`、加 `.hideTitleBar(true)`、补 RN 的返回箭头与头像） |
| D-040 | `pages/ComputersPage.ets`（`backRow()` 换 `Text('‹')` 28 号固定 40×40、头部 padding `Space.sm`→`Space.lg`、右侧占位 44→40） |
| D-041 | 全仓死代码与死资源清理（未使用 import 21、死文件 4、死资源 151 项等，见 §12） |
| D-042 | 非代码文档与配置审计（台账过期描述 10 处、`.shared` 残留 12 项、`wearable` 设备类型、备份开关、模板占位、`.gitignore` 缺口，见 §13） |
| D-043 | 手机端崩溃日志采集与诊断包导出（`services/CrashLog.ets`、`services/DiagExport.ets`、`EntryAbility` 注册、`UpdatesPage` 入口，见 §14） |
| D-044 | 会话页接入 feed 的 `message`/`stream` 事件：bot 回复实时上屏（`TeamStore` feed 回调带载荷、`ChatPage` 追加+流式气泡，见 §15） |

---

## 2026-12-06 · 一比一复刻回滚（用户指令）

> **指令原文**：「调整所有布局和相关代码，一比一按照安卓的转吧，不重新设置 ui 了」
>
> 以下条目此前都是按「产品决策」做的自有设计，现**全部废止**，行为回归 RN 原样。
> 平台限制类（D-001～D-007）**不受影响** —— 那些是鸿蒙物理做不到的，不是 UI 主张。

| 编号 | 原决策 | 回滚后 |
|---|---|---|
| D-018 | 底部固定 4 档 tab（团队/配对/设备/设置） | **删除 tab**。`Index` 根 = `AppDrawer` 包 `Navigation`，导航根内容直接是会话页；团队列表在抽屉里 |
| D-020 | 设置页移除「电脑」入口 | 恢复 `设置 → Phone → Computers`（`Settings.tsx:68`） |
| D-021 | 新建入口放团队页右上「＋」 | 回到**抽屉头部「＋」** → 底部卡片：新建 Bot / 新建群聊 / 加 DSH Agent（`ShellB.tsx:99,120-143`） |
| D-022 | 保留 demo 自建流光链路卡（`LinkBand`） | **删除**（RN `mobile/src` 里没有 rtt/心跳/隧道的任何展示） |
| D-023 | 团队卡片自带在线状态点 | **删除**（RN 团队列表 `TeamList.tsx` 不展示在线状态，只有未读点与预览） |
| D-024 | 「调试模式」总开关 + 连接诊断页 | **入口删除**（RN 无任何 debug/telemetry 开关）；`DiagnosticsPage.ets` 文件保留不接线 |
| D-025 | 团队配置（模型/连接器/能力/用量/密钥/位置）移到团队设置页 | 回到设置页的 `Team` 组（`Settings.tsx:98-107`）；`TeamSettingsPage.ets` 文件保留不接线 |

**本批实际落地（`assembleHap` 通过 + 模拟器装机验证）**

| 文件 | 动作 | 对齐的 RN 源 |
|---|---|---|
| `view/AppDrawer.ets` | 新增 | `nav/Drawer.tsx:17-100`（左缘右滑打开、面板左滑关闭、遮罩点击关闭、宽度 `min(屏宽*0.85,340)`） |
| `view/SidebarList.ets` | 新增 | `screens/TeamList.tsx:91-193`（Main Bot 磁贴 104×52 头像、Agent 行、Bot/群行 52 高、pinned 优先 + lastAt 降序） |
| `view/DrawerContent.ets` | 新增 | `nav/ShellB.tsx:43-154`（DS Bot 头 + 搜索 + 新建 + 需要你 + 列表 + 底部齿轮） |
| `pages/Index.ets` | 重写 | `App.tsx:238-244` + `ShellB.tsx:457-462`（未配对=全屏 Pair，已配对=抽屉包会话） |
| `pages/ChatPage.ets` | 改头部 | `ShellB.tsx:167-201`（44×44 抽屉钮 + 待办红点、居中会话胶囊 24 头像 + 14/500、右侧侧聊、断开时「重连中…」） |

**尚未回滚（下一批）**：Settings/Needs/NewBot/NewGroup 仍是 push 路由，RN 是 `presentation:'modal'` 的从下滑入 sheet；
设置页内部仍有 Diagnostics/TeamSettings 两个自造入口；Composer、Dock、Chat 气泡、各 manage 页的视觉仍是 demo 版。

---

## 2026-12-06 16:45 · 一比一复刻第二批 + 仓库清理

> 承接上一节「一比一复刻回滚」。这一批把剩下的**形态差异**收干净，并删掉回滚后无人引用的旧代码。

### 二批落地（`assembleHap` 通过 + 模拟器逐项点过）

| 项 | 之前 | 现在（对齐 RN） |
|---|---|---|
| `Settings / Needs / NewBot / NewGroup` | push 路由，从右滑入，和会话平级 | **从底部升起的整页**：`Index.sheetHost()` + 独立 `NavPathStack`，`TransitionEffect.move(TransitionEdge.BOTTOM)`（`ShellB.tsx:389,407-412` 的 `presentation:'modal'`） |
| 关掉覆盖层 | — | `common/SheetParam.ets`：页面读 `param instanceof SheetParam` 走 `onClose` / `onOpenChat`，否则退回 `nav.pop()` |
| 设置的分组 | 「手机 / 通知与更新 / 应用」3 组，含自造入口 | **「手机 / 团队」2 组**（`Settings.tsx:67-107`）：手机=电脑·外观·语言·通知·应用更新·回车发送；团队=模型·连接器·能力·用量·密钥·位置·更新与诊断·关于 |
| 设置顶栏 | 自绘「设置 + 连接状态」 | `SheetHeader`：居中「设置」+ 右侧「完成」（`sheet.tsx:26-47`） |
| 「电脑」入口（D-020） | 已删除 | **恢复**：设置 → 手机 → 电脑，值 = 当前电脑名 |
| 「连接诊断」入口（D-024） | 在设置里 | **删除**（RN 没有 debug 开关） |
| 「团队设置」入口（D-025） | 团队详情齿轮 | **删除**（团队级配置回到设置页「团队」组） |
| 电脑页 | demo「设备」页：卡片 + 流光链路 + 协议抽屉 + rtt/心跳 | **RN `Computers`**：返回行 + 「名字 / 状态 · 指纹」+ 切换 + 移除 + 添加电脑（`manage.tsx:1146-1188`） |
| 指纹 | 全串截断 | SHA-256 前 16 hex 大写、每 4 位分组（`manage.tsx:1141`） |
| 需要你 | 大标题 + 总数徽标 | `SheetHeader`「需要你 + 完成」，只有分组小标题与分组计数（`NeedsYou.tsx:39-52`） |
| 输入框 | 描边胶囊 TextArea + 卡外 48 圆钮 | **一张卡**：min 44 / 圆角 22（多行 18）/ 0.5 描边 / 内边距 7.5，卡内透明输入 + **36×36 圆形发送**、空草稿透明度 0.35（`composer.tsx:76-124`） |
| 管理页双标题 | `BotDetails / BotEdit / GroupDetails / GroupSettings / BotNew / GroupNew / Needs` 同时有系统标题栏和自绘头部 | 全部 `.hideTitleBar(true)` |
| 新建成员的形状/颜色选择 | `Grid` 只有 `columnsTemplate` + 固定高度 → 5 个格子被拉满整块高度 | `Flex({ wrap: Wrap })` + 每格 18.4%/15.4% + `aspectRatio(1)`，恢复 5 列 / 6 列方格子（`PickGrid`） |
| 分组标题对齐 | `MgmtSectionTitle` 被父层 `alignItems(Center)` 居中 | 加 `width('100%')` + `textAlign(Start)` |

### 清理（回滚后无人引用）

| 删除 | 理由 |
|---|---|
| `pages/MainPage.ets` | 旧 4 tab 外壳，`Index` 重写后无引用 |
| `pages/DiagnosticsPage.ets` | D-024 回滚，入口已删 |
| `pages/TeamSettingsPage.ets` | D-025 回滚，入口已删 |
| `view/TeamList.ets` | demo 的多团队卡片列表，被 `SidebarList` 取代 |
| `view/LinkBand.ets`、`view/DevDrawer.ets`、`view/HeartbeatBar.ets` | D-022 回滚：RN 里没有 rtt / 心跳 / 隧道的展示 |
| `AppState.tabIndex` | tab 语义删除后无人读 |
| 路由 `Main` / `Diagnostics` / `TeamSettings` | 对应页面已删（30 → 27 条） |
| 根目录 `*.ftrace` / `*.summary.json` / `x.json` / `x01pix.json` / `screen.jpeg` / `fin.py` / `coldstart.json` / `.cache` / `.tmp-shots` / `design/.edge-tmp` / `.shared/evidence` | 调试抓包、截图、浏览器临时配置等非源码产物（约 1.7 GB） |
| `docs/delivery/*`、`docs/migration/{01,02,04-batch0,05,06-batch2-*,08,09}`、`design/*` | 历史批次报告与 demo 期设计稿，结论已并入 `00-current-state.md` 与本文 |
| ~~`docs/migration/sync-baseline.json`~~ | 曾随上述文档一起删除；**v2.8 已按 `03-contract-map §维护动作清单` 第 1 步补回**（`ADR-6.3` 第 1 步 `git diff <commit>..HEAD` 需要机器可读的 `rnCommit`，缺了它整套跟进规程失效） |

保留：`docs/migration/{00-current-state,03-contract-map,04-divergence-log,10-platform-gaps-and-background}.md`、`spec/`。

### 本轮收尾（12-06 第二批）

| 改动 | 依据 |
|---|---|
| `BotDetails` 去掉自造的「能力 / 浏览器 / 危险操作」三组（连同 `hideBot` / `browser` 开关） | RN `BotDetails`(`manage.tsx:214-283`) 到 `ScheduleSummary` 就结束；能力在 `BotEdit`，删除在 `BotEdit`，隐藏 RN **没有入口** |
| `BotEdit` 去掉「权限 / 工作目录」，分组改为 资料 → 角色形状 → 角色颜色 → 照片 → 模型 → 指令 → 隐私 → 主成员 → 能力 → 成员 | RN `BotEdit`(`manage.tsx:429-499`) 的 `Section` 顺序；权限与目录在 `BotDetails` |
| `GroupDetails` 去掉「进入群聊」按钮、成员行右侧 `›`；空公告从卡片行改居中文案 | RN `manage.tsx:591-604`：没有入群按钮、成员行无箭头、空公告是居中 `Pressable` 文本 |
| `GroupDetails`「谁会回答」从卡片行改「标题 + 纯文本」 | RN `manage.tsx:616-617`（`DetailTitle` + `Text`） |
| `GroupSettings`「群工作目录」→「工作目录」 | RN `t('Working folder')`，与 `BotDetails` 同词 |
| Markdown 列表：嵌套按 `• ◦ ▪` 分档 + 每层缩进 14、有序列表按起点重排 | RN `markdown-model.ts:76-113` 的 `listItemInfo` |
| 深链 `pairOfferOf` 改为**原样返回整条 uri** | RN `App.tsx:136-138` 是 `setOffer(url)`；只抽 `code=` 会让配对页 `NOT_DSBOT_PAIR` |
| 深链 `parseOpenChatUrl` 要求 authority 恰为 `open`、大小写敏感、`+` 解成空格 | RN 用 `new URL` + `parsed.host !== 'open'` 判空（实测 12 条向量见 `Parity.test.ets`） |

### 仍未做完

~~八个页面的细粒度视觉核对~~ → **已做（第四批，见下）**。

~~通知回补（D-015 的剩下一半）~~ → **已接（第四批，见下）**。

---

## 2026-12-06 · 配对成功后的联调实修（第三批）

> 用户手动配对成功（`state` / `hello` / `chat` 全 ok）后，真机上才暴露出来的一批问题。
> 前四个是用户直接提的，后三个是修的过程中查出来的真 bug。

| # | 现象 | 真因 | 修法 |
|---|---|---|---|
| 1 | 问询卡片点标题**收不起来** | `expandedKey === ''` 同时表示「没手选」和「已收起」，`activeKey()` 把空串当「自动展开第一条需要你的卡片」→ 点完立刻弹回 | `view/Dock.ets` 加 `manual` 标记区分两种空串；`toggle()` 改成「已展开 → 全部收起」（RN 的「回到自动」等于点不动，见 D-026） |
| 2 | 发送按钮是**空白圆** | 用 `Button('↑')` 靠字符渲染，设备字体里没有该字形 | 改 `Stack + SymbolGlyph(sys.symbol.arrow_up)`；忙线态用 `ellipsis_message` |
| 3 | 「＋」只能选相册 | RN 用 `expo-image-picker`，天生只能发照片 | 新建 `common/FilePick.ets`（`DocumentViewPicker` + `fileIo` 分块读，上限 16 MB），图片压 2048 JPEG，删掉 `common/ImagePick.ets` |
| 4 | 用户气泡里的附件白卡**比气泡宽、溢出左侧**，文件名与副行重叠 | 用户气泡的 `Column` 不设宽（由内容撑），子项 `width('100%')` 在「宽度未定」的父容器里退化成父级可用宽，反过来把气泡顶宽（也绕过 `constraintSize(maxWidth:74%)`） | 附件行/大图/按钮行一律改**内容宽 + 明确上限**（`constraintSize({maxWidth:240})` / `bubbleInnerWidth()`）；白卡按 RN `items.tsx:105` 固定 `p.card` 底 + `p.line` 描边 |
| 5 | 附件图永远只有「…」/空白 | ① `parseImageBlob` 只读 `bytes`，而 `image` 端点返回的是 **`data`**（`markdown-image` 才用 `bytes`）；② `PhotoCell` / `FileCell` 是普通类，`ForEach` 的 key 不变 → 到货不重绘；③ `ChatBubble.sessionId` **从未被页面传入**（`ChatPage` 没给），所有附件端点都拿空 session | ① `parseImageBlob` 先读 `data` 再回退 `bytes`；② 两个 cell 改 `@ObservedV2` + `@Trace`；③ `ChatBubble` 加 `sessionId` 参数、`sessionIdOf()` 回退到页面级 |
| 6 | 展开的大图顶出气泡 | 同上第 4 条的百分比宽度 | `Image(cell.full).width(bubbleInnerWidth())` |
| 7 | 展开按钮「分享 / 用其他应用打开」在深绿气泡上看不见 | 用 `palette.accent`（强调绿）画在强调绿底上 | 改用 `inkColor()`（own 时反白） |

**验证**：`assembleHap` 通过；`aa test` **51/51 全绿**；真机（模拟器）实测
「txt 附件发送 → 回显 `TXT · 1 KB` 白卡」「png 发送 → 缩略图 + 点开原图 + 分享/打开/收起」全部正常。

---

## 2026-12-06 · 第四批（通知回补 + 管理八页视觉收口）

> 用户指令：「剩余的两件事情都做了吧」—— 指上一节「仍未做完」里剩下的两项：
> **D-015 的 `notices` 回补** 与 **八个管理页的细粒度视觉核对**。

### 1. 通知回补（D-015 关闭）

`services/NoticeCenter.ets` 新增两层：

| 组件 | 作用 |
|---|---|
| `CursorTransport` | 按 `{ boot, since }` 调 `notices`；首连按 `hello.seq` 播种（历史不回放，`link.ts:346-350`）；同 boot 只投 `seq > 本地游标`；`reset` / 换 boot 时**有历史游标才回放**该轮保留条目（`notices.ts:acceptCatchUp` + `link.ts:366`）；游标按 `hostDeviceId` 存 `dsbot.notice.cursor`（3s 节流、`stop()` 强写） |
| `RoutingTransport` | 每 3s 选路：`hello.capabilities` 含 `notices` 且回补未连续失败 3 次 → 回补；否则退回 `PollingTransport`（状态轮询）。同一时刻只启一个，**不会双弹**；电脑端换 boot 时给回补清零重试 |

与 RN 的简化（不影响可观察行为）：不保留 `seenBoots` 多轮次表 —— 鸿蒙侧不消费 live `notice`
事件（`FeedListener` 只有事件名，没有 payload），不存在「旧 boot 的延迟推送回滚游标」这种竞态。

**真机证据**：`notice center started` → `notice transport: notices catch-up` →
`notices cursor for host: boot=82131108-… seq=1`；`call notices ok rtt≈225ms` 每 5s 一次；
强制停止再启动后游标从盘上恢复（boot 非空），没有重复弹。

### 2. 八个管理页对齐（D-027）

| 页面 | 改了什么 |
|---|---|
| `Memory` | 编辑器从「页内尾部分组」改成 **`bindContentCover` 居中卡片**（主题 + 内容 + 取消/保存，与 RN Modal 同形）；去掉自造的「问记忆」「记忆条目 ·」标题与页脚说明；分组标题只显示 `N 条`；`×` 走确认弹窗；主题在编辑时也可改（`memory-edit` 的 `topic` 就是新主题） |
| `Folder` | 标题固定「工作文件夹」（RN `BackRow`）；去掉自造的「群聊的工作目录 / 团队工作区」副行与两段说明；分组改 `文件夹 / 文件夹路径 / 上一级 / 里面没有文件夹。`；CTA 固定「使用这个文件夹」；列目录失败且有已知目录时补 RN 的「请从“文件夹”中选择一个文件夹。」 |
| `Schedules` | 全面改叫「定时任务」（RN `Schedules`）；星期钮从「等分长条」改成 RN 的 **36×36 圆**（单字标签，`whenText` 补「周」前缀）；CTA 从卡内移出成独立胶囊；删除不再二次确认（RN 点 `×` 直接发端点）；空态统一「还没有保存的内容」 |
| `Secrets` | 分组改 `密钥 / 添加`；行只留名字 + 范围（去掉 purpose / 更新时间 / 外部引用徽标）；删除改 `删除` + 确认弹窗（之后仍走门控，RN `secret-delete` 在 `GATED` 里）；去掉「刷新列表」行与两段页脚；CTA 出卡 |
| `BotUsage` | 三个分组**立刻出现**（RN 不等读取完成），缺值显示 `—`；去掉「正在读取用量…」「这个 Bot 还没有用量」与卡内空行；`上下文已用` → `上下文占用`，去掉自造 hint |
| `BotBrowser` | **恢复真实画面**：`browser-frame` 的 base64 用 `Base64Helper` + `image.createImageSource` 解成 `PixelMap`，`Image(...).aspectRatio(0.62).objectFit(Contain)`；页面可见时 **2s 重拉**（`onShown`/`onHidden`）；版式改成 RN 的「画面 → 标题 → 网址 → 错误/说明 → 胶囊按钮（完成/跳过 或 交还 或 接管 + 停止）」；电脑端关了浏览器时隐藏按钮 |
| `BotNew` | 去掉头像下的名字（RN 只画头像）；错误红字移到顶部；分组改 `名字 / 形象 / 颜色`；模型从「分组 + 同名行」改成一行值 + `›` |
| `GroupNew` | 成员分组去掉计数（RN `NewGroup` 是 `Members`，只有 `GroupSettings` 才带计数）；勾选框 22×22 圆形、1.5 描边；去掉「还没有成员…」这段 RN 没有的空态文案 |

### 3. 顺手收敛的偏离

`memory-add` / `memory-edit` / `memory-forget` / `schedule-create` / `schedule-delete` /
`schedule-pause` 全部**移除 `Gate.confirm`**：RN `team/gated.ts` 的 `GATED` 只含
`provider-*` / `secret-*` / `connector-*` / `capability-*` / `learning-answer` / `*-install`，
这几条本来就不需要设备解锁；多出来的指纹弹窗是对 RN 的偏离。密钥写入/删除保留门控。

### 验证

- `assembleHap` **BUILD SUCCESSFUL**（需 `DEVECO_SDK_HOME`）；装机启动正常。
- `aa test` **51/51** 全绿（`entry-ohosTest-signed.hap` 重装后跑）。
- 真机日志：`notice transport: notices catch-up`；`call notices ok` 每 5s；重启后游标恢复。
- **没有截图**：本轮的命令被安全策略拦在 `snapshot_display` 落盘那一步，页面像素级证据待下一轮补
  （版式判断依据是 `manage.tsx` 逐段对读 + 编译期结构校验）。


---

## 2026-12-06 · 第五批（版本号对齐 + 功能复刻台账）

> 用户指令：「版本号这些跟安卓一样，然后1比1复刻的功能（未完成、已完成）的都记录下来，
> 后续原安卓迭代更新，鸿蒙这边也好对齐功能」。

### 1. 版本号对齐

安卓的版本号**不在** `mobile/package.json`（那里仍是 `0.1.0`），而是
`mobile/app.config.js` 从 `ds-bot/package.json` 读取，当前基线为 `0.4.7`。
Android `versionCode` 算法：

```js
((major * 1000 + minor) * 1000 + patch) * 100 + (preReleaseNumber ?? 99)
```

`0.4.7` → `400799`。`AppScope/app.json5` 已从 `1.0.0 / 1000000` 改为
**`0.4.7 / 400799`**，`buildVersion` 同步为 `0.4.7`。

### 2. 功能复刻清单

新建 `docs/migration/05-feature-parity.md`：

- 按 **9 个功能域**登记 100+ 功能点：启动/配对/连接、会话/消息、富文本/附件、
  Dock/视图、通知、团队/成员/群、管理、设置/更新/系统能力、质量与可维护性。
- 每行含：RN 源文件、鸿蒙落点、状态、证据/缺口、安卓引入版本、鸿蒙对齐版本。
- 状态分五类：**已完成 / 部分完成 / 未开始 / 平台降级 / 不做**。
- 未完成事项拆成 **P0（上架前）/ P1（体验对齐）/ P2（平台增强）**，每项都有验收标准。
- 文末固定了「安卓迭代后的同步流程」：锁基线 → 求变更集 → 先改 05 → 再改 03 → 实现验证
  → 登记 04 → 同步版本号 → 更新 00。

### 3. 文档联动

- `03-contract-map.md` 升 **v3.1**，水位 JSON 增加 `appVersion/appVersionCode`，新增 §D-28。
- `00-current-state.md` 更新时间戳、版本行、文件分工 `ImagePick` → `FilePick`、§4 第 18 行、
  §7 移除「版本号是否对齐」待决项。
- `sync-baseline.json` 增加 `appVersion: 0.4.7` / `appVersionCode: 400799`。
- 代码水位不变：91 个 `.ets` / 35615 行。


---

## 2026-12-06 · 第六批（用户三项反馈实修）

1. **设置系统返回白屏**：`SettingsRoutePage` 根 `NavDestination.onBackPressed` 自己处理返回。子页存在时 pop 一层，根页则调用 `SheetParam.onClose()` 收起整个设置覆盖层，不再让空 `Navigation` 留在屏幕上。
2. **侧边栏按钮与侧聊高度对齐**：左侧按钮图标外层 `Stack` 原为顶对齐，改为 44×44 `Column` 垂直/水平居中。截图复核两图标中心线一致。
3. **对端机型格式**：`DeviceName.deviceLabel()` 改为 `品牌 型号代码 - 型号名称`；品牌已包含在名称且缺少代码时才折叠，防止重复。模拟器日志实测 `hello.name=HUAWEI emulator`，与系统字段一致；真机按实际字段生成。

验证：`assembleHap` BUILD SUCCESSFUL；`aa test` 51/51；最终包已装模拟器并启动。设置返回的根路由处理已编译校验，受当前自动化工具限制，未完成设备上的系统返回键端到端点击回归。


### 4. 沉浸式收口（20:57 追加）

- 用户反馈状态栏与底部仍有独立底色；定稿为「背景延伸、内容避让」，不是隐藏系统栏。
- 真机日志：`avoid area status=39 top=39 bottom=28`；会话页与抽屉截图确认顶部标题不与状态栏重叠、输入框/齿轮避开手势区，深浅色均跟随主题。
- 实现注意：沉浸式后 `getWindowAvoidArea(TYPE_SYSTEM).topRect` 会归零但状态栏仍可见，必须在切换全屏布局**之前**测量并保留状态栏高度。

### 5. 沉浸式二次收口（21:25 追加，D-031）

用户澄清「深色是自己改的配置」，但「状态栏、底部手势区与页面背景不融合」依然存在 —— 上一批的透明方案只解决了「不遮挡」，没解决「不同色」。

**根因（控件树 + 像素采样，不是推测）**：

1. `uitest dumpLayout` 显示应用根 `Stack` 从 `y=137` 起，状态栏 `0–136px`、底部手势区 `2734–2832px` 完全由**系统窗口层**绘制，应用布局碰不到。v3.3 把两个系统栏设成 `#00000000` 透明，露出的窗口底色由**系统颜色模式**决定；而主题是**应用内**用户自己改的，两者不同步 —— 应用内深色、系统浅色时就留下浅色/黑色带。
2. 根布局底色固定取 `colors().bg`，但抽屉主体是 `home` 色：浅色 `#F5F6F8` vs `#EEF1F5`、深色 `#0F1115` vs `#1B1F27`。抽屉一开，「上下两条」与中间必然差一档。

**修法**：系统栏 `statusBarColor` / `navigationBarColor` 改取 `AppState.systemBarColor()` 的**实色**（跟随最上层页面：抽屉开 → `home`，其余 → `bg`），`Index` 根布局背景同色；`EntryAbility.onConfigurationUpdate` 处理系统深浅色切换，`Index.syncSurface()` 在主题 / 系统深浅色 / 抽屉 / 覆盖层变化时同步底色与图标明暗。实色系统栏 + 应用根自绘同色背景互为双保险，无论全屏模式下系统栏是否绘制都融合。

**像素验证**（`snapshot_display` 1280×2832 + PIL 逐行采样，JPEG 压缩带来 ±2 误差）：

| 场景 | 改前（状态栏 / 主体 / 底部） | 改后（状态栏 / 主体 / 底部） |
|---|---|---|
| 浅色抽屉 | `#F5F6F8` / `#F0F1F5` / `#F5F6F8`（上下差一档） | 三者均 `#F0F1F5` |
| 深色会话页 | 系统栏底色随系统模式，与应用内深色不同步 | 三者均 `#101115`（≈ `bg #0F1115`） |
| 深色抽屉 | 同上 + `home` 差一档 | 三者均 `#1B1F28`（≈ `home #1B1F27`） |
| 深色设置页 | — | 三者均 `#101115` |

验证：`assembleHap` BUILD SUCCESSFUL、`aa test` **51/51**；新包（`0.4.7 / 400799`）已装模拟器并启动。为验证深色临时切过主题，**已切回用户原值「系统」**（浅色），恢复后采样全屏 `#F5F6F8`。

**仍未实测**：① 系统颜色模式切换触发的 `onConfigurationUpdate` 路径（只做到编译通过 + 应用内主题切换实测）；② 真机（非模拟器）上的最终观感。两项留待下轮装机复验，不影响本批的功能状态（已完成·真机模拟器）。

### 6. 抽屉底部手势区暗带（21:32 追加，D-032）

用户反馈：D-031 之后状态栏已融合，但**底部仍有一条横线**（深色抽屉截图红框标注）。

**定位（放大 + 逐行扫描，不是推测）**：把截图颜色相对 `home` 基准放大 16 倍后，暗带呈**渐隐**（浅色 `#F0F1F5 → #D2D4D8 → #F0F1F5`、深色 `#1B1F28 → #171B24 → #1C2029 → #1B1F28`），且**横贯抽屉面板宽度、在面板右缘 `x ≈ panelWidth` 处截断**，右侧被遮罩压暗的会话页上没有 —— 因此不是系统栏色差，而是 `view/AppDrawer.ets` 面板的 `.shadow({ radius: 24, color: '#40000000', offsetX: 6, offsetY: 0 })`。ArkUI 的 `shadow(radius)` 是**全向**高斯扩散；沉浸式下根布局把底部 `safeBottom` 让给系统栏，向下扩散的那部分阴影正好叠在手势区的实色上，形成一条可见暗带。

**上一轮漏检原因**：D-031 的像素表按 `0.002 / 0.015 / 0.03 / …` 稀疏比例采样，采样点恰好跳过 `y ≈ 2729–2755` 这 20~30px 的带子，才误判成「三段同色」。沉浸式验收必须**逐行扫描**底部安全区，不能只取几个比例点。

**修法**：移除面板的全向阴影。面板与会话页之间已有 RN 的 32% 遮罩（`#52000000`）承担层次区分，底部由根布局与系统栏填同一实色，整屏只剩一种底色。这是对 RN `Drawer.tsx` 的 `shadowOffset.width: 6` / `elevation` 的**平台渲染差异取舍**：RN 的 elevation 阴影被非沉浸式系统栏遮挡，鸿蒙的全向 `shadow` 在沉浸式下必然溢出手势区；`clip` 对独立绘制层的 shadow 不保证生效，故不采用「裁阴影」而直接不画。

**逐行像素验证**（`snapshot_display` 1280 × 2832，逐行取主色，JPEG ±2）：

| 场景 | 改前底部 | 改后底部 |
|---|---|---|
| 浅色抽屉 | `y=2735 → #D3D4D8`（主体 `#F0F1F5`），`y=2729–2751` 共 **19 行**偏离 > 6 | 全屏恒定 `#F0F1F5`，偏离行数 **0** |
| 深色抽屉 | `y=2735 → #171B24`、`2747 → #1A1E27`、`2758 → #1C2029`（主体 `#1B1F28`） | `y=5 … 2823` 恒定 `#1B1F28` |

`y ≈ 2803` 的 `#DFE0E4` 是系统手势提示条（白色横条），两种主题、改前改后都存在，属系统绘制，不在本条范围。

验证：`assembleHap` BUILD SUCCESSFUL、`aa test` **51/51**；新包已装模拟器并启动。为验证浅色临时切过主题，**已切回用户当班值「深色」**（恢复后会话页采样 `#101115`）。

### 7. 设置页两项交互修复（21:40 追加，D-033 / D-034）

用户反馈「设置页面还有很多的 bug」，举了两个例子，逐个定位如下。

**① 外观切换后选中色块不动（D-033）**

`SettingsHomePage` 用 `@Builder segmented(label, options, value, onPick)` 把 `this.app.themeMode` 当**普通字符串参数**传给 `MgmtSegmented`。ArkUI 的 `@Builder` 基本类型参数是**按值传递**：`value` 只在首次构建求值一次，之后 `app.themeMode`（`@Trace`）变化不会刷新 `@Builder` 内部组件树 —— 所以整页颜色都跟着变了，唯独选中色块停在旧档位。项目里其他页面（`BotDetailsPage` / `GroupSettingsPage` / `ProvidersPage` / `CapabilitiesPage` 等）都是直接在 `build()` 里写 `MgmtSegmented({...})`，因此只有设置页中招。

修法：删掉 `@Builder segmented()`，新增 `@ComponentV2 struct SettingsSegmented`，`value` 用 `@Param`；父 `build()` 里 `value: this.app.themeMode` 直接读 `@Trace` 字段，依赖链完整。外观 / 语言 / 回车发送三组一起换。

**②「电脑 → 添加电脑」没反应（D-034）**

`ComputersPage.addComputer()` 原本只做 `this.app.hasComputer = false`。`Index` 确实会因此把根内容切成 `PairView`，但设置页是 `sheetHost` 里的**不透明全屏覆盖层**（`backgroundColor(bg)`），把配对页整个盖住，用户看到的界面毫无变化。

修法：设置页「电脑」行 push 时随路由带一个 `SheetParam`（`onClose` → `SettingsRoutePage.close()` → `Index.closeSheet()`）；`ComputersPage` 先置 `app.pairing = true`（让根内容切到配对页，同时保留 `hasComputer`，「取消」才能回会话页），再调 `onClose()` 收起覆盖层。不再改 `hasComputer`，语义也更贴近 RN 的 `setAdding(true)` / Boot 切 Pair 屏。

**验证**（装机 + `uitest` + 像素 / 控件树）：

| 项 | 改前 | 改后 |
|---|---|---|
| 外观切浅色 | 页面变色、选中块仍在「深色」 | 页面 `#101115 → #F5F6F8`，选中块 `#171A21(深色档) → #FFFFFF(浅色档)` |
| 添加电脑 | 界面无变化 | 控件树出现「配对 / 等待扫描配对码 / 扫描二维码 / 取消」，覆盖层消失 |
| 配对页「取消」 | — | 回到会话页（可再次打开设置） |
| 设置页 11 个入口 | — | 逐个点击 + `dumpLayout` 校验子页标题，**全部有响应** |

11 个入口：电脑 / 通知 / 应用更新 / 模型 / 连接器 / 能力 / 用量 / 密钥 / 位置 / 更新与诊断 / 关于 DS Bot。团队组后四项需先 `swipe` 滚动；返回统一用 `uitest uiInput keyEvent Back`（实测有效）。

验证：`assembleHap` BUILD SUCCESSFUL、`aa test` **51/51**；新包已装模拟器，主题恢复深色、设置覆盖层已关闭。

### 8. 服务商色块 / 深色输入框 / 用量页 1:1（21:58 追加，D-035 / D-036 / D-037）

用户反馈三点：①「模型 → 添加服务商 → 已知服务商」点击色块不变；② 设置页有输入框「暗纹」时深色模式展示不对；③ 用量页与原安卓不一样，要求重新 1:1 复刻。

**① 已知服务商色块（D-035）**

`ProvidersPage` 里 `chip(label, selected, palette, onTap)` 与 `textAction(label, color, enabled, action)` 都是 `@Builder` 函数。`selected = this.draftProvider === option.id`、`enabled = this.draftProvider.trim().length > 0` 都是**按值**传入（D-033 同一个坑）：点完 `draftProvider` 变了，Builder 内部不刷新 —— 色块不动，「添加」按钮也一直灰。改前深色截图确认：点 `deepseek` 后所有胶囊仍是同一个 `hover` 色。

修法：改成 `@ComponentV2 struct ProviderChip` / `TextAction`，`selected` / `usable` / `onTap` 走 `@Param`，配色由组件内部 `this.app.colors()` 直接读（主题切换也刷新）。**注意 `enabled` 是 `CustomComponent` 的通用属性名**，做 `@Param` 会编译报 `Property 'enabled' ... base type 'CustomComponent'`，改名 `usable`。10 处调用点一起换。

**② 深色输入框暗纹（D-036）**

改前深色截图：「供应商名称」label 下面还有一行几乎看不见的同名 placeholder，其余 `MgmtField` 同理；`SecretField` 虽有 1px 边框，placeholder 也偏暗。两个根因：

- `MgmtField` / `SecretField` / `ConnectorsPage` 的输入控件**都没设 `placeholderColor`**，系统默认色在深色下极暗；
- `MgmtField` 是「label 常驻 + 同文 placeholder」的**无边框** `TextArea`，与 RN `settings-pages.tsx:89` 的 `LabeledInput`（`props.value` 为空时只靠 placeholder 承担字段名、1px `p.line` 边框、圆角 10、padding 12、height 40）完全不同，深色下只剩两行暗字 —— 即用户说的「暗纹」。

修法：沿用项目既有约定，**鸿蒙用 `sub` 对应 RN 的 `p.ink3`，不新增 `ink3` 字段**；`MgmtField` 改为 LabeledInput 语义（有值才浮 label）+ 边框/圆角/内边距 + 显式 `.placeholderColor(sub)`；`SecretField` 与 `ConnectorsPage` 三处输入同样显式设色并统一圆角 10 / padding 12。

**③ 用量页 1:1 复刻（D-037）**

旧 `TeamUsagePage` 文件头自己就写着「RN 的堆叠柱状图 `UsageChart` 与活动热力格 `Activity` 未实现，改为按成员/模型/类型排行 + 明细表」——「按类型」与「明细」都是 RN 没有的自造区块。本轮按 `mobile/src/screens/usage.tsx` + `mobile/src/team/usage.ts` + `ds-bot/src/client/usage-data.js` 整体重写：

| RN 区块 | 鸿蒙落地 |
|---|---|
| 横向滚动的 5 个 `Choice` 时间范围 | `UsageChoice` 胶囊 + 横向 `Scroll` |
| `Totals`（hero 44px 大数 + 2×2 指标） | `UsageCard` 同结构 |
| `UsageChart`：By Bot / By model、3 条网格线、堆叠柱、点柱出 tip、X 轴刻度、图例 | 全部补齐；`usageChart` 的 7 系列上限与 More(-1)/Other(-2) 合并照抄 |
| `Ranking`：Bots / Other / Models | 三张卡，32×32 glyph + 进度条 + 副标题 + 占比 |
| `Activity`：53 周 × 7 天热力格 + Light/Heavy 图例 | 横向滚动热力格 + 5 档图例 |
| ~~按类型 / 明细表~~ | **删除**（RN 无对应物） |

口径照 `usage-data.js`：`tokensOf = input+cacheRead+cacheWrite+output`、cacheWrite 计入 input、`bucketsOf/spanOf/keyOf` 桶边界、`previous` 上一周期、`usageActivity` 364 天窗口。

平台降级（已写进 `TeamUsagePage.ets` 文件头）：`BotMark` / `ModelLogo` → 32×32 首字母方块（RN 的 `entry.glyph ?? 方块` 本身有此 fallback）；`team.prefs.usageModelColors` 未接入，按 `MODEL_INKS[id % 7]` 取色；X 轴刻度由百分比绝对定位改等宽 Row；网格线由 absolute bottom 改 Column 等分；时区仍传空串。

**验证状态（21:58 初版 → 22:11–22:24 补齐）**：`assembleHap` **BUILD SUCCESSFUL**；初版验证到一半 `hdc list targets` 变空、`127.0.0.1:5555` 无监听，装机 / `uitest` / `aa test` 未执行。随后重新拉起 `Mate 90 Pro` 模拟器（`Emulator.exe -start`，WHP 加速可用），`127.0.0.1:5555` 恢复 **Connected**，新包 `0.4.7 / 400799` 降级覆盖安装并重启，三项逐项实测：

| 项 | 改前 | 改后（深色，1280×2832 像素 + 控件树 + 截图） |
|---|---|---|
| ① 已知服务商色块 | 点 `deepseek` 色块不变、「添加」恒灰 | `deepseek` `#23262D → #69A4B4`（accent 选中），`anthropic` 保持 `#171A21`；滚到底部「添加」亮青可用、「取消」灰；按钮区出现 `#50B0C0` 像素（改前该区纯 `#101020`） |
| ② 深色输入框 | label 常驻 + 同名极暗 placeholder、无边框「暗纹」 | 全部输入框 1px 边框可见（左缘 `#171A21 → #2C2E3A`）、圆角 10、内部背景与卡片同为 `#171A21` 无暗纹色块；placeholder 清晰（供应商名称 / `https://api.example.com/v1` / API 密钥 / `gpt-4o, claude-3-5-sonnet`） |
| ③ 用量页 1:1 | 无图表、无热力格，多出「按类型」「明细」 | 5 个范围胶囊（7 天高亮）、`1.08B` hero + 2×2 指标、堆叠柱状图（网格线 629M/315M/0 + X 轴 11/30~12/6 + 图例 DSH Agent/Chief/其他）、Bot/其他/模型 三张排行卡、53 周×7 天热力格 + 5 档「少→多」图例 +「过去一年有 31 天活跃」；**无**「按类型」「明细」 |

交互分支另测：范围胶囊 `7 天 → 30 天` 选中态 `#53C1D0 → #5EAFCC` 移动；「按 Bot → 按模型」选中态 `#4EB8C6 → #6AB7D3` 移动且图表重绘 —— 均证明 `@ComponentV2`/`@Local` 状态刷新链路通。

`aa test` **51/51**（Failure 0 / Error 0）；`hilog -r` 无 error/exception/crash。最终界面已回到会话页，主题保持深色、沉浸式三段同色（状态栏/底部 `#101115`）。截图留档：改前 `dsb_add_chip.jpeg`、`dsb_add_custom.jpeg`、`dsb_usage_before.jpeg`；改后 `dsb_v_pick.jpeg`、`dsb_v_addbtn.jpeg`、`dsb_v_custom.jpeg`、`dsb_v_usage.jpeg`、`dsb_v_usage3.jpeg`、`dsb_v_bymodel2.jpeg`、`dsb_v_30d.jpeg`、`dsb_v_final.jpeg`。

**遗留未实测**（沿用 D-031）：系统颜色模式切换触发的 `onConfigurationUpdate` 路径、真机（非模拟器）最终观感。

### 9. 设置其余入口输入框暗纹（D-038，22:30–22:52）

用户反馈「设置中其他地方的暗纹展示还是有问题」。D-036 当时只覆盖了 `MgmtField` / `SecretField` / `ConnectorsPage` 三处，**其余输入控件全部漏了**。

**审计方法**：写脚本按缩进收集每个 `TextInput` / `TextArea` 的整条属性链，统计缺失项（首版脚本把分段截断在第一个 `)` 上，导致已修好的也被误报，改为按缩进回退判定后结果可信）。最终结论：**全工程 25 处输入控件中 12 处缺 `placeholderColor`**。

**根因**：RN 侧这些输入框本身就是**无边框行内输入**（`manage.tsx:551/823/855/857/961/962/969/970/985/991/1077/1220/1221`、`chat/composer.tsx:97`），唯一必需的是 `placeholderTextColor={p.ink3}`；鸿蒙侧漏设后走系统默认占位色，深色下几乎不可见 —— 即用户说的「暗纹」。**不需要加边框**，加了反而偏离 RN。

**修法**（沿用既有约定，鸿蒙 `sub` 对应 RN `p.ink3`，不新增 `ink3` 字段）：

| 文件 | 处数 | 改动 |
|---|---|---|
| `pages/mgmt/SecretsPage.ets` | 2 | 名字 / 粘贴或输入密钥，补 `.placeholderColor(sub)` |
| `pages/mgmt/MemoryPage.ets` | 3 | 主题 / 内容 / 问记忆 |
| `pages/mgmt/SchedulesPage.ets` | 6 | 任务名 / 要它做什么 / YYYY-MM-DD / HH:MM×2 / 每隔数字 |
| `pages/mgmt/FolderPage.ets` | 1 | 文件夹完整路径 |
| `pages/mgmt/BotNewPage.ets` | 1 | 新成员（该页用 `this.colors()` 而非 `this.app.colors()`） |
| `pages/PairPage.ets` | 1 | `ink2` → `sub`（RN `Pair.tsx:46` 用的是 `p.ink3`，原值偏离） |
| `view/Composer.ets` | 1 | `ink2` → `sub`（RN `chat/composer.tsx:97` 用 `p.ink3`） |

**验证**（`assembleHap` BUILD SUCCESSFUL → 装机 `0.4.7 / 400799` → 深色实测）：

| 页面 | 入口路径 | 占位文字主色（像素提取） | 结论 |
|---|---|---|---|
| 密钥 | 设置 → 密钥 | `#9299A3` | ✅ 清晰，卡片底 `#171A21` 无暗纹 |
| 定时任务 | 会话页标题胶囊 → 详情 → 计划任务 | 任务名 `#9097A1` / 要它做什么 `#9097A1` | ✅ 6 处全清晰 |
| 记忆 | 会话页标题胶囊 → 详情 → 记忆 | `#8F95A1` | ✅ 清晰 |
| 新建成员 | 抽屉右上「＋」→ 新建 Bot | `#8F96A0` | ✅ 清晰（上一轮误判为「无路由」，实际走 `Index.openSheet('BotNew')`） |

参考值 `sub`(深色) = `#8E98A6`，实测四页均落在 `#8F95A1`～`#9299A3`（抗锯齿略亮），**占位色链路全通**。`09:00` 这类已填值走 `ink` `#ECEFF6`，正确。

`aa test` **51/51**（Failure 0 / Error 0）；`hilog -r` 后重启应用，日志无 error/exception/crash。

**未触发项**：`FolderPage` 的「文件夹完整路径」输入框只在 `!browsable` 时渲染（`FolderPage.ets:300`）。`browsable` 由电脑端 `folders` 端点的 `picker` 字段决定：`ds-bot/src/host/folders.js:381` 只在 `kind` 为 `'native'` / `'browse'` 时回填该字段，`kind` 来自 `app/engine/index.js:77` 的 `shouldUseNativeDirectoryPicker` —— **Windows / macOS 恒为 `'native'`**，Linux 有 `zenity`/`kdialog` 也为 `'native'`。因此 `browsable = false`、**手填模式本应生效**。实测位置页只见「团队工作区」一行、未见输入框，说明当时并未真正进入 `FolderPage`（`LocationPage:74` 的 `pushPathByName('Folder', param)` 需点该行才跳）。此项留待复验。



### 10. 侧聊页顶部双层标题 / 暗字（D-039，22:58–23:05）

用户反馈「深色模式下侧聊顶部文字颜色问题」。

**现象**：侧聊页顶部出现**两层标题** —— 上层原生标题栏的「侧聊」深色几乎看不见，下层自绘的「Chief / 侧聊」正常。

**根因**：`SidePage` 已经自绘了头部（Bot 名 + 副标题 + 关闭），却**又叠了 `.title('侧聊')`**。`NavDestination` 的原生标题栏**不跟应用内主题**，标题文字取系统默认色；主题是应用内设置的（用户自己切了深色），两者不同步，深色下标题文字与背景同处 `#101115` 级别 —— 与 D-031 系统栏同类问题。**这正是 `.title()` 这个写法本身的问题，不是颜色值配错。**

改前像素实测：原生标题栏文字区（`y=158..276`）**亮像素 0**，文字与背景 `#101115` 完全不可分；自绘头部 `Chief` `#E8EBF2`、副标题 `#8F96A0` 正常。

**修法**（照 RN `side.tsx:53-64` 的 `styles.head`，并沿用项目既有约定）：

| 改动 | 说明 |
|---|---|
| 删 `.title('侧聊')` | RN 原版只有一层自绘头部，没有系统标题栏 |
| 加 `.hideTitleBar(true)` | 项目里所有自绘头部的页面都这么写（`ChatPage` / `BotDetailsPage` / `BotNewPage` / `AppUpdatePage` / `ComputersPage` / `BotBrowserPage` / `BotEditPage` / `Index`），`SidePage` 是唯一漏的 |
| 补返回箭头 | RN `ChevronLeftIcon size={20} color={p.ink2}` + `headBtn` 40×40；鸿蒙沿用 `MgmtHeader` 的 `Text('‹')` 28 号 `ink2` 写法，点按 `stack.pop()` |
| 补 Bot 头像 | RN `<Avatar bot={bot} dark={dark} size={28} ring={p.main} />`；鸿蒙 `AvatarView`（`avatarSize: 28` + `lookShape` / `lookColor` / `storedShape` / `storedColor`） |
| 新增 `botIdText()` / `botAvatar()` / `botTint()` | `bot()` 可能返回 `undefined`，头像三个字段要安全取值，取不到退回首字母色块 |

**验证**（`assembleHap` BUILD SUCCESSFUL → 装机 → 深色实测）：

| 元素 | 实测像素主色 | 应取 | 结论 |
|---|---|---|---|
| 头部上方空白带 | `#171A21`（卡片色） | — | ✅ 原生标题栏已消失，无残留 |
| 返回箭头 | `#959DA8` | `ink2` `#98A5B0` | ✅ |
| Bot 名 `Chief` | `#E8EBF2` | `ink` `#E8EDF3` | ✅ |
| 副标题「侧聊」 | `#9197A7` | `sub` `#8E98A6` | ✅ |

返回箭头功能实测可用（点 `[125,227]` 回到会话页，控件树确认）。`aa test` **51/51**（Failure 0 / Error 0）；`hilog -r` 后重启并进侧聊页，日志无 error/exception/crash。

### 11. 设置-电脑页返回图标与侧聊页不统一（D-040，23:07–23:12）

用户反馈「设置 - 电脑左上角的返回图标改下，预期：大小和位置与侧聊页统一」。

**现象**：`ComputersPage.backRow()` 用的是 `SymbolGlyph($r('sys.symbol.chevron_left'))`，与 D-039 刚按 RN 补齐的侧聊页头部（`Text('‹')`）不是同一套写法，视觉上明显小一圈、位置更靠左。

**差异对照（改前）**：

| 项 | 侧聊页 / `MgmtHeader` | 设置-电脑页（改前） |
|---|---|---|
| 图标 | `Text('‹')` | `SymbolGlyph($r('sys.symbol.chevron_left'))` |
| 字号 | `28` | `FontSize.body`（= 17） |
| 尺寸 | 固定 `width(40).height(40)` | 仅 `constraintSize({ minWidth: 44, minHeight: 44 })`（下限，非固定） |
| 头部左右边距 | `Space.lg`（16） | `Space.sm`（8） |
| 右侧占位 | `40` | `44` |

**改法**：三处对齐到侧聊页/`MgmtHeader` 的写法 —— `Text('‹')` + `fontSize(28)` + 固定 `40×40` + `textAlign(Center)` + `ink2`；头部 `padding` 左右 `Space.sm` → `Space.lg`；右侧占位 `Row().width(44)` → `width(40)`（保持标题真正居中）。**未动**标题字号（16/600）与头部高度（52）。

**验证**（`assembleHap` BUILD SUCCESSFUL → 装机 → 控件树实测，density 3.5）：

| 页 | 箭头控件 bounds | 宽×高 | 箭头字形像素 | 主色 |
|---|---|---|---|---|
| 侧聊页 | `[56,164][196,304]` | 140×140 | — | `#959DA8` |
| 设置-电脑页 | `[56,157][196,297]` | 140×140 | `x=112..139` 宽 28 | `#9DA7B1` |

**横向左缘同为 `x=56`（= 16vp × 3.5）、框体同为 140×140（= 40vp），大小与水平位置完全一致**；颜色 `#9DA7B1` 贴合 `ink2` `#98A5B0`。纵向差 7px（≈2vp）来自两页头部容器高度不同（侧聊页头部自适应 56vp，电脑页固定 `height(52)`），不影响横向对齐，属预期。点击实测：点 `[126,227]` 回到设置首页（控件树确认「设置」标题 +「完成」+「电脑」条目可见）。`aa test` **51/51**（Failure 0 / Error 0）。

**遗留**：全工程仍有 9 处 `SymbolGlyph`（`Index` 新建菜单、`Composer`、`Dock`、`DrawerContent`），都是 RN 侧本来就用图标的地方，**不在本次范围内**，未动。

### 12. 全仓静态检查与冗余清理（D-041，23:13–23:35）

用户要求「再次检查整个项目，做一轮静态检查 + 冗余处理 + 清除残留或者废弃不用的代码」。

**前置：工程不是 git 仓库**（无 `.git`），删除无版本控制兜底 → 先全量备份源码到 `E:/ai/DS_Bot_backup_20261206_2313`（129 文件 / 2.0M，含 `entry/src`、`AppScope`、`docs`、根配置文件）。

#### 扫描方法

写脚本按缩进回退收集每个 `TextInput`/`TextArea`/声明的完整属性链判定缺失（沿用 D-038 的教训）。**引用判断必须纳入 `ohosTest`**，否则会把测试在用的符号误判为死代码。

#### 清理清单

| 类别 | 数量 | 明细 |
|---|---|---|
| 未使用 import | 21 处 / 9 文件 | `RpcClient`(hilog)、`ChatPage`(SignalDot, Palette)、`Index`(Palette)、`BotEditPage`(storedShape, storedColor)、`BotNewPage`(storedShape, storedColor, lookColor, lookShape, MgmtRow)、`GroupSettingsPage`(roomTitleOf)、`PairPage`(BusinessError, Palette, Radius, ChipDot)、`DrawerContent`(Palette, Radius, FontSize)、`SidebarList`(Palette, FontSize) |
| 纯别名包装 | 4 | `swatchColor`(=inkOf)、`shapeOfBot`(=lookShape)、`colorOfBot`(=lookColor)、`ConnectorsPage.pendingOf`(=直接读 row.pending) |
| 未用工具函数 | 11 | `MAIN_LOOK_SHAPE`、`isRejected`、`fieldNum`/`fieldObj`/`fieldBool`、`stateBlockCount`、`learningLabelOf`、`botHasPending`/`roomHasPending`、`onPrefsChange`(+`prefListeners` 订阅侧与 forEach)、`bytesEqual`、`dockEntryCount` |
| 自检链 | 4 | `formulaSelfTest` + `FormulaTestRow`/`FormulaCase`/`runCase` |
| 死类 | 4 | `UsageSum`(有 UsageTotals)、`BotResult<T>`(有 SendResult)、`TeamListDataSource` + `TeamListItem` |
| 死常量 | 12 | `TASK_*`×7、`CAP_*`×4、`STATUS_PENDING`（对应字段解析走 `readBool`/`readStr`，不做状态串比较） |
| 死私有成员 | 6 | `ChatPage.initialized`、`BotUsagePage.isEmpty`（逻辑还错：`sumOf(...) < 0` 恒假）、`BotDetailsPage.openChat`/`toggleMain`、`GroupDetailsPage.openChat`、`ConnectorsPage.pendingOf` |
| 死组件 | 1 | `SignalDot.ets` 的 `ChipDot`（55 行，只有声明） |
| 死文件 | 4 | `common/I18n.ets`（3 行恒等函数 `t(k,_l){return k}`）、`common/QR.ets`（585 行）、`ohosTest/QRTest.test.ets`（413 行）、`ohosTest/Ability.test.ets`（34 行 DevEco 模板默认测试，断言 `'abc'` 含 `'b'`） |
| 模板残留 | 17 处 | `EntryAbility` 15 处 + `EntryBackupAbility` 2 处 `'testTag'` → 改 `TAG` 常量；`DOMAIN` 由模板默认 `0x0000` 统一为项目约定的 `0x4453` |
| 死资源 | 151 项 | `string.json` 156→40、`color.json`(base) 35→1、`color.json`(dark) 35→1、`float.json` 整文件删除（唯一项 `page_text_font_size` 未用，且删空后 hvigor 报 `11203005: array node 'float' cannot be empty`） |
| 连带死符号 | 4 | 删完后二次扫描新暴露：`GroupDetailsPage.ChatRouteParam`、`Avatar.lookColor`/`lookShape`、`Models.BotError` |

**用户决策项**（AskUserQuestion）：死资源「全删」、`QR.ets`+`QRTest`「删」、两个 `openChat`「删掉」。

#### 关键判断：死代码 vs 功能缺失

「完整实现但无人调用」的方法不能盲删，可能是**漏接的 UI 入口**。逐个对照 RN：

| 符号 | RN 侧 | 结论 |
|---|---|---|
| `BotDetailsPage.toggleMain` | RN `manage.tsx:486` 的主成员开关在**编辑页**；鸿蒙 `BotEditPage:743` 已实现且 `setMain` 已调用 | 冗余，删 |
| `BotDetailsPage.openChat` / `GroupDetailsPage.openChat` | RN 详情页只有 `BackRow`，无「打开会话」；鸿蒙详情页由会话页标题胶囊进入，返回即回会话 | 冗余，删 |
| `stateBlockCount` | 注释写「`DiagnosticsPage` 的只读行用」，但全工程**不存在 DiagnosticsPage** | 给已删页面用的残留，删 |
| `encodeQR` | 被 ohosTest 引用 | 保留（后随 `QR.ets` 整体删除） |

#### 踩坑

1. **Python `write_text` 在 Windows 上把 LF 改成 CRLF** —— 12 个文件行尾被改，导致 diff 显示整文件差异、无法审查真实改动。修复：按备份的行尾风格逐文件还原（`read_bytes` + `write_bytes`）。**后续脚本改文件一律用 bytes 读写**。
2. **删除脚本对「无 `{` 的单行声明」会一直向下吞到第一个 `{}` 块** —— 删 `ChatPage.initialized` 时连带吞掉了 `lastKind`/`lastId` 和整个 `aboutToDisappear()`（清理订阅 + 清 `activeChatId`，属关键逻辑）。从备份精确恢复。**单行声明不能走括号匹配删除**。
3. `float.json` 删空后 hvigor 报 `11203005`，只能删整个文件。
4. `*Builder` 系列（27 个）不在代码里被引用，靠 `router_map.json` 的 `buildFunction` 注册 —— 扫描必须排除，否则会误删全部路由入口。

#### 验证

| 项 | 结果 |
|---|---|
| `assembleHap` | BUILD SUCCESSFUL |
| 三轮扫描收敛 | 未使用 import 21→0、死导出 51→0、未使用私有 6→0 |
| `aa test` | **40/40**（Failure 0 / Error 0） |
| 装机启动 | 深色会话页渲染正常；hilog 见 `A04453/DSBot: call notices ok rtt=285ms`，通知轮询正常 |

**测试数 51 → 40 的构成说明**：`QRTest.test.ets:348` 用 `for (vi < QR_EXPECT.length) it(...)` **动态生成**用例 —— 4 个静态 `it(` 声明实际产出 **10 个用例**。51 − 10(QRTest) − 1(Ability 模板) = 40，数字吻合。损失的 10 个用例覆盖的是**主代码零引用**的二维码生成能力（鸿蒙配对走 `@kit.ScanKit` 扫码，不生成二维码）。

#### 规模变化

| | 清理前 | 清理后 |
|---|---|---|
| main ets | 91 文件 / 36515 行 | **89 文件 / 35448 行** |
| ohosTest | 7 文件 / 1416 行 | **5 文件 / 967 行** |
| 资源项 | 156 string + 70 color + 1 float | **40 string + 2 color + 0 float** |

---

### 13. 非代码文档与配置审计（D-042，23:30–00:05）

用户要求「非代码的文档和配置也一并检查下」。**先只读盘点，用户逐项决策后再动手**；备份到 `E:/ai/DS_Bot_backup_20261206_2340`（docs + .shared + 8 个配置文件，4.3M）。

#### 已核实无问题（不动）

| 项 | 结论 |
|---|---|
| `router_map.json` 27 条 | 目标文件与对应 `@Builder` 全部存在 |
| `string.json` 40 条 | 全部被引用，无死资源 |
| `main_pages.json` | `pages/Index` 有效 |
| `color.json` base/dark | 各 1 项 `start_window_background` |
| `ohosTest` 5 文件 | 无对已删 `QRTest` / `Ability.test` 的残留引用 |
| `hvigor-config.json5` | 全默认注释 |
| `code-linter.json5` | 规则集与 ignore 列表正常 |

#### 改掉的问题

| 类别 | 落点 | 处理 |
|---|---|---|
| **签名口令明文** | `.gitignore` | 加 `/.sign`、`/.shared`、`/.workbuddy`；`00-current-state.md` 开头加安全提示（`build-profile.json5` 仍会被跟踪，入库前必须摘掉 `signingConfigs`） |
| **台账与事实矛盾** | `00` / `03` / `05` / `10` | 10 处：水位 91→**89**、单测 51→**40**、签名「未配」→**已配**、`common/QR` 残留引用、`I18n.ets` 目标改为「待新建」、`§A.3`「只剩三个」→**两个**、`§D-10` 关闭、H-13/H-15 状态、P1 backlog、占位包名 `com.example.ds_bot`→`io.github.fei2411.dsbot` |
| **`.shared` 残留** | `.shared/artifacts` | 删 `login-oauth-err/out.txt`(50KB)、`login-probe.txt`、`providers-help.txt`、`d5-run.log`、`deveco-direct.jsonl`、`r3-dump.py`、`r3-crops/`、`r3-dumps/`；删空目录 `audit-14/`、`audit-progress/`、`docs/archive/` |
| **`.shared/README.md` 过期** | `.shared/README.md` | 删掉不存在的 `tasks/design-brief.md` 行；`design-library/` 描述改为「当前只剩 `rework-suggestions.json`」；开头补「已收口转历史归档」说明与清理清单 |
| **设备类型** | `main` + `ohosTest` `module.json5` | `deviceTypes` 去掉 `wearable`（手机远程控制器，手表形态完全未适配，留着会允许安装后白屏） |
| **应用数据备份** | `backup_config.json` | `allowToBackupRestore` → **false**，避免配对身份密钥（SecureStore）随系统备份迁移到别的设备；`module.json5` 的 `EntryBackupAbility` 加注释说明已停用 |
| **模板占位** | `oh-package.json5` ×2 | `description` 填真实项目描述 |
| **空文件 / 缺换行** | `local.properties`、`entry/.gitignore` | 删掉只剩注释的 `local.properties`（DevEco 会自动重建）；`entry/.gitignore` 补末尾换行 |

#### 保留（审计证据，非残留）

- `.shared/tasks/qr-test-vectors.ets.txt` —— 被 `audit-12.md` / `audit-15.md` 当作参考向量证据引用，**不是**规避编译的残留。
- `.shared/artifacts/rework/*.orig|*.patched` —— `Crypto` / `Noise` / `SecureTransport` / `List.test` 的补丁前后快照。

#### 图标资源（复用安卓品牌图标，已收口）

原先 `AppScope` 与 `entry` 各有一份 `layered_image.json`（md5 相同）和 `background.png`（md5 相同），`foreground.png` 不同 —— 对图后确认**两份都是 DevEco 默认模板四宫格，项目没有自定义图标**。

用户选择**沿用安卓品牌图标**。安卓侧 `mobile/assets/` 正好是分层自适应图标（1024×1024）：`android-icon-background.png`（纯色 `#EEF1F7`）、`android-icon-foreground.png`（蓝鲸，透明底）、`android-icon-monochrome.png`、`icon.png`（品牌合成图）。

| 落点 | 来源 | 处理 |
|---|---|---|
| `AppScope/.../background.png` | `android-icon-background.png` | 直接转 RGBA |
| `AppScope/.../foreground.png` | `android-icon-foreground.png` | **放大到鲸鱼宽 66%**（见下） |
| `entry/.../startIcon.png` | 上面两层合成 | 152×152 + 圆角遮罩（沿用模板尺寸） |
| `entry/.../{background,foreground}.png` + `layered_image.json` | — | **删除**（与 AppScope 重复） |

**为什么前景层必须放大**：安卓自适应图标画布 108dp、可见区只有 72dp，所以前景里的鲸鱼按安全区画，只占画布 **33%** 宽；鸿蒙 `layered_image` 的遮罩几乎覆盖整张 1024 画布，照搬会让鲸鱼明显偏小。放大到 **66%** 后与品牌图 `icon.png` 的鲸鱼大小一致，四边留白 173/173/298/298 仍大于圆角遮罩半径 230，不会被裁切。

**单一来源已验证**：删掉 `entry` 侧重复份后 `module.json5` 的 `$media:layered_image` 仍能正确解析到 AppScope 资源，`assembleHap` BUILD SUCCESSFUL。

**未用**：`android-icon-monochrome.png`（鸿蒙 `layered_image.json` 只支持 background/foreground，无 monochrome 槽位）。

**中间产物**：曾先手绘过一套「青蓝渐变 + 白色对话气泡 Bot」图标（`/.tmp-shots/gen_icon.py`，已弃用删除），用户看后决定改用安卓品牌图标。

#### 踩坑

1. **hvigor 提示 `A configuration with the same name 'default' exists in sign-config.json5. The configuration in sign-config.json5 takes precedence.`** —— 说明 `build-profile.json5` 里的 `signingConfigs` 其实是**冗余**的，签名实际由 `.sign/sign-config.json5` 决定。摘掉 `build-profile.json5` 的签名段不影响签名（前提是 `.sign` 还在），这让「入库前清理口令」的成本比预想低。
2. **`.shared` 里的文件不能只看扩展名判残留** —— `qr-test-vectors.ets.txt` 看着像「改扩展名规避编译」，实际被两份审计报告引用为证据。删除前必须 `grep` 引用。

#### 验证

| 项 | 结果 |
|---|---|
| `assembleHap`（主模块） | BUILD SUCCESSFUL（14.4s） |
| `assembleHap`（ohosTest） | BUILD SUCCESSFUL（13.5s） |
| `aa test` | **40/40**（Failure 0 / Error 0） |
| 装包 | `entry-default-signed.hap` 安装成功；`aa start` 正常；`bm dump` 显示 `0.4.7 / 400799` |
| 打包产物核对 | `deviceTypes: ["phone","tablet"]`；`allowToBackupRestore: false` |
| 图标装机 | 桌面第二页见 `DS Bot` 蓝鲸图标，圆角完整、鲸鱼居中无裁切；打包产物图标被 hvigor 压到 512×512 |
| 代码水位 | **零改动**（89 文件 / 35448 行不变） |

---

## 2026-12-07 · 手机端崩溃日志采集（D-043，01:23–01:42）

> **需求原文**：「类似的这种崩溃或者其他bug，能否提供一个日志打包，这样客户直接给开发者错误日志，方便定位和修复问题」

### 为什么做

排查「新建 Bot 后 App 自动退出」时，崩溃现场只能靠 hdc 从 `/data/log/faultlog/faultlogger/` 拉 jscrash。客户手上没有 hdc，崩了只能口头描述，定位全靠猜。需要一条客户自己能导出日志的通道。

### 平台硬限制（决定了方案）

**三方应用读不到 `/data/log/faultlog/faultlogger/`** —— 那是系统目录，只有 hdc / DevEco FaultLog 面板能取。官方给的通道是 HiAppEvent：

1. 应用订阅 `hiAppEvent.event.APP_CRASH`；
2. 崩溃时 DFX 把完整故障日志写进**应用自己的沙箱**；
3. 事件 params 的 `external_log` 给出沙箱路径，应用有权限读；
4. 崩溃后进程已死，事件要等**下次启动**才回调。

### 实现

| 文件 | 职责 |
|---|---|
| `services/CrashLog.ets`（新增） | `install()` 幂等注册 watcher + `configEventPolicy` 开页面切换轨迹；历史事件靠 `holder.takeNext()` 分三轮（1.5s/4s/9s）主动拉；转存到 `filesDir/crash/`，20 份轮转，单份上限 512 KB |
| `services/DiagExport.ets`（新增） | 拼「环境信息 + 崩溃记录」为单个 `.txt`，脱敏后写沙箱；`share()` 拉起系统分享面板；`history()` 列已导出包 |
| `entryability/EntryAbility.ets` | `onCreate` 里 `CrashLog.install()` —— 必须最早装，晚了会漏掉上次遗留的事件 |
| `pages/settings/UpdatesPage.ets` | 「诊断」分组下新增「手机端」分组：已捕获崩溃条数 + 导出入口 + 回执文案 |

### 关键判断

1. **不用 zip** —— `@kit.CoreFileKit` 没有压缩 API，要 zip 得自实现 deflate 或引三方包。崩溃日志是文本，gzip 收益有限，单文件还能让客户直接点开看。
2. **`onReceive` 不够，必须配 `takeNext()`** —— 实测 `onReceive` 只对同进程内新上报的异常实时触发，上次运行崩溃遗留的事件不会回调。文档也明确说「主动获取可能查询为空（事件未生成 / 日志未抓完）」，所以分三轮拉而非只拉一次。
3. **入口并入「更新与诊断」而非新建路由** —— 该页「诊断」分组读的是**电脑端** `diagnostics-log`，手机端自身崩溃记录是另一回事，同页分组最省改动且语义清晰。

### 踩坑

1. **自测崩溃放 `onCreate` 里导致采集链路测不到** —— 进程立刻死，`drain()` 的定时器根本没机会跑。改成 `setTimeout(…, 12000)` 后进程能活过前两轮拉取，才采到 4 份历史日志。
2. **脱敏过度破坏定位能力** —— 第一版规则把三类定位必需信息抹掉了：
   - `at onCreate (…EntryAbility.ets:15)` 的 `.ets` 被 host 规则当「域名+端口」→ 堆栈行整行豁免；
   - `Build info:emulator 7.0.0.130(…)` 与 `OpenHarmony-7.0.0.130` 被当 IPv4 → 版本号行整行豁免（`Build info` / `系统版本` 前缀，范围收窄）；
   - `systemLimitsPX: [… 1.000000 …]` 的纯数字被当十六进制指纹 → HEX 规则加 `(?=[0-9a-fA-F]*[a-fA-F])` 要求至少含一个字母。
   - 环境信息段是我们自己生成的，改为只过凭据类规则（`redactSecretsOnly`），系统版本与构建号完整保留。
   - 修正后用 13 条用例逐条断言（7 条应保留 / 6 条应抹掉），全部符合预期。
3. **分享必须用 `fileUri.getUriFromPath()`** —— 手拼 `file://` 前缀分享面板认不出来。
4. **`deviceInfo.cpuAbi` 不存在** —— 编译报 `Property 'cpuAbi' does not exist`，实际字段是 `abiList`。

### 验证

| 项 | 结果 |
|---|---|
| `assembleHap` | BUILD SUCCESSFUL（16.9s） |
| watcher 注册 | hilog `crash watcher installed` |
| 崩溃采集 | 注入自测崩溃后下次启动，4 份历史 jscrash 全部转存（15–16 KB/份），含完整堆栈、页面切换轨迹、hilog 尾部 |
| 导出 | `dsbot-diag-20261207-013949.txt` 122,150 字节，5 份崩溃记录 |
| 脱敏 | `sk-abcdefgh…` → `<REDACTED>`、`192.168.1.50` → `<REDACTED_IP>`、64 位指纹 → `<REDACTED_HEX>`；堆栈文件名行号与系统版本完整保留 |
| 分享面板 | 正常拉起，标题 `dsbot-diag-20261207-013949.txt`、描述「DS Bot 手机端诊断包」，可选华为分享/另存为/中转站 |
| 自测代码 | 已全部移除，App 正常存活（pid 25826） |

## 2026-12-07 · bot 回复实时上屏（D-044，12:30–13:20）

> **需求原文**：「真机体验发现一个问题：我使用bot发送消息后，bot回复了不会在页面立马展示出来，需要杀掉app然后重新进入就能看到消息回复了」

### 根因（链路级，不是 UI 级）

电脑端对「bot 回复」的实时通知走的是 **`message` 事件**（`ds-bot/src/host/feed.js` 的
`ctx.on('session/event')` → `publish('message', { botId, sessionId, item })`，每条落盘消息一条）；
`revision` 只在团队**存档**时发（`rt.onSaved`），`live` 只在 agent 状态变化/tool 调用时节流发。
实测：bot 回复落地后手机侧 `rev` 纹丝不动（停在 129），证明回复**不 bump revision**。

RN 原版 `Chat.tsx:421` 订阅 `message`：`data.sessionId` 匹配当前会话时把 `data.item` 按 seq 去重
追加进列表再 refresh —— 这是回复实时上屏的**主通道**。鸿蒙版的 feed 回调只处理了
`revision`/`live`（还只传了事件名、没传载荷），`message` 事件被整个忽略 → 回复永远不出现，
只有重进会话重新 `loadChat` 才看得到。诊断包导出的流式气泡（`stream` 事件，`Chat.tsx:900` 的
`Streaming`）同样缺失。

### 排查过程（先复现取证，再改代码）

1. 真机有生物识别锁没法自动解锁，改用模拟器（Mate 90 Pro）复现；
2. 模拟器没有输入法（`ime list` 空但 `ime -g` 显示 BASIC_MODE）、`uitest uiInput inputText`
   对 `TextArea` 无效 → **`uinput -K -t <text>`（内核级键盘注入）能输入**；
   composer 点击坐标必须从 dump 现算（键盘弹出后位置会移）；
3. 用 `uinput` 发消息 + 后台抓 hilog：`send` → `poll apply rev=128→129`（事件链路本身通）→
   Chief 13:03 就回复了 → 但 rev 停在 129、无 `call chat` → 页面 3 分钟不显示回复
   → **完整复现用户描述**；重启 App 后回复立刻可见（历史接口正常）；
4. 对照桌面端源码 + RN 源码定位到 `message` 事件缺失。

### 修复

| 文件 | 改动 |
|---|---|
| `data/TeamStore.ets` | `FeedListener` 签名加 `data: Object`（`handleEvent` 传 `event.data`）—— RN 的会话页要靠载荷里的 `sessionId`/`item` 工作，只有事件名干不了活 |
| `data/Parse.ets` | 导出 `at` / `asRecord`（页面解析事件载荷复用同一套字段读取） |
| `pages/ChatPage.ets` | ① `message` 事件：sessionId 匹配 → `parseChatItem` 解析 → 按 seq 去重追加 → `scrollToBottom` + `reloadLatest` 兜底（与 RN 逐步对齐）；② `stream` 事件：按 attemptId 累积的流式打字气泡（`@Local streamItem`，每次整体重建对象触发渲染，不进 LazyForEach 数据源）；③ 切会话清流式状态 |

### 验证

| 项 | 结果 |
|---|---|
| `assembleHap` | BUILD SUCCESSFUL |
| 复现（旧包） | 发 `hello reply` → Chief 13:03 回复 → 页面 3 分钟不显示，重启后才可见 |
| 修复（新包） | 发 `live test two` → Chief 回复「收到了，第二条测试消息也通了」**实时上屏**（13:16 发送，13:17 截图确认已显示，全程未重启未切页） |
| 流式气泡 | `stream` 事件链路接通（模拟器上 Chief 秒回，未观察到打字阶段的中间态；链路与 RN 一致） |

### 顺带发现

- `phone.js` 的 feedTap 会把 `message`/`stream`/`live`/`revision` 都转发给手机（只滤
  `terminal`/`terminal-exit`/`jobs`/`workspace-changed`），链路上没有其它丢弃点；
- 桌面端全事件清单：`live` / `message` / `recovered` / `revision` / `stream` / `notice`
  （`notice` 由 NoticeCenter 的轮询通道消费，与会话页无关）；
- RN 还处理 `room` 事件（`Chat.tsx:420`）刷新群聊，但桌面端**从不发布** `room` 事件
  （`grep publish('room'` 全空），属 RN 遗留，鸿蒙版未实现，记为已知差异。

> **注（2026-12-17 修复）**：本文件在 v0.4.12 同步期间被以错误编码写入，D-045 及之后的条目出现字符级损坏。
> 现以 git HEAD 版本的 D-001~D-044 原文为基底重建，并重新接回 D-045~D-077 条目；
> 损坏处（丢失的个别汉字/标点）已剥离占位符，语义可读但偶有缺字，如需精确原文请对照 `spec/dsbot-sync-0.4.12/tasks.md` 的实现纪要与当归档的子代理报告。

## 2026-12-15 · v0.4.12 同步 · US5 link 协议层（D-045 / D-046

> 背景：`spec/dsbot-sync-0.4.12` 工程（RN v0.4.7 v0.4.12 1:1 同步），本节处理 US5（T005–T013
> 中与 tasks.md 原描述不符、经上游源码考证后调整的两项决策。考证基线：原HEAD
> `f45bf59c9`（tag v0.4.12），工作区干净

### D-045：`direct-host.ts` / `upgrade-reject.ts` / `socket-close.ts` 不移

tasks.md T007（UpgradeReject.ets）、T010（DirectHost.ets）、T006 socket-close 半开部分
依据的是「文件在 `link/src` 下」这一事实，但**引用图考证结论是三者均不属 RN mobile 客户*

| 模块 | 全仓引用（排`link/test`| 归属 |
|---|---|---|
| `direct-host.ts` | `link/src/node.ts:4`（Node 入口 re-export| desktop 直连主机 |
| `upgrade-reject.ts` | `link/server/gateway.ts:27`、`link/server/server.ts:9`、`link/src/direct-host.ts:44` | 服务/ desktop |
| `socket-close.ts` | `link/server/gateway.ts:26`、`link/src/direct-host.ts:43`、`link/src/host.ts:35` | 服务/ desktop host |

`mobile/src` link 库的**唯一入口**`link/src/index.ts`（`connection.ts`/`store.ts`/
`team/{background-task,cloud-auth-core,link,pair-input}.ts` 8 import，全部指向该入口），
入口不导出这三个模块；`mobile/src` 全文`DirectHost`/`direct-host` 仅命
`connection.ts:294` 的一条注释*RN 手机端从不含直连主机、升级拒绝器Node 关闭码归一化*

鸿蒙侧对应能力落点：

1. **半开检*（T006 的实质诉求）：手机侧`RelayTransport` 承担 —watchdog 静默探测
   （v0.4.12 的唤醒宽`suspendGraceUsed`/`wakeGapMs`/`suspendJumpMs` 节奏已在 T009 对齐），
   `endCurrent` 不等 socket close 事件立即收口，这正是「半开链路socket 自身 close 事件可能
   数分钟才到」的手机侧对策；`closeSocketWithHardDeadline` **desktop host 主动socket**
   的服务端工具，手机不主动关对端
2. **协议升级被拒**（T007 的实质诉求）：服务端WebSocket upgrade 时手机只看到连接失败
   RN mobile 无任何解析逻辑，鸿蒙同样归`SERVER_UNREACHABLE` 可读错误，无静默重试
3. **直连主机**（T010）：desktop 侧功能（电脑暴露 LAN 直连口），手机侧永远
   `RelayTransport SecureTransport RpcClient`，无需移植

**处理**：T007/T010 按「不移植」关闭（tasks.md 勾选并注明 D-045）；T006 仅并
`RemoteTransport.supportsBinary?()`（transport.ts v0.4.12 唯一实改），socket-close 部分归本条
`05-feature-parity.md` A-13/A-15 ⚪、A-14 改注 RelayTransport 承担

### D-046：`noise.ts` Node 原生加速层不移

v0.4.12 noise.ts diff52 行）全部`node:crypto` 加速层（OpenSSL 后端 + 回落JS），
**wire 100% 一*。鸿`Noise.ets` `cryptoFramework`（系统原生），不存在「纯 JS 慢路径
问题。T005 的实质对齐点只有一个：readHandshake 的对端静态钥防御校验错误码从
`NOISE_KEY_MISMATCH` 改为 v0.4.12 `PEER_IDENTITY_MISMATCH`（消
`'The peer key does not match the paired key.'`）。prologue 不变式保持不变

---

## 2026-12-16 · v0.4.12 同步 · US1 聊天发送可靠性（D-047 ~ D-053

> 背景：`spec/dsbot-sync-0.4.12` 工程 US1 批次（T014–T020）落地期间的 ArkTS/平台适配
> 上游考证。基线：原仓 HEAD `f45bf59c9`（tag v0.4.12）。涉及文件：`data/StreamingStore.ets`（T015）
> `view/ActionRow.ets`（T018）、`data/{Outbox,Activity,WorkMarks}.ets` `pages/ChatPage.ets`（T019）

### D-047：`streamingFrameOf` RN `as` 断言解析流式事件载荷

RN `Chat.tsx:554` feed 载荷直接断言 `data as { sessionId?; attemptId?; phase?; text? }`
喂给 `feedStreamingStores`。ArkTS as-断言裸对象，`data/StreamingStore.ets` 新增
`streamingFrameOf(raw)`：按字段逐个 `at()` 读取，产`StreamingFrame` 类。字段缺=
undefined，语1:1，仅类型入口不同

### D-048：ActionRow shimmer 循环动画`animateTo` 近似

RN `action-row.tsx` shimmer `Animated.loop(Animated.sequence([timing(up), timing(down)]))`
（easing 缺省 = ease-in-out）。ArkUI 无等价循API，`view/ActionRow.ets` 
`getUIContext().animateTo({ duration: SHIMMER_PHASE_MS, iterations: -1, playMode: PlayMode.Alternate,
curve: Curve.Linear })` 近似：`Alternate` up/down sequence，`Linear` RN 缺省 easing
（视觉差：相位起停无缓动）。常量原值保留导出（MIN 0.35 / MAX 1 / STATIC 1 / PHASE_MS 900）

### D-049：读会话`steps: true` 参数T023 启用（当前暂缺）

RN `Chat.tsx:105` readChat 固定`steps: true`（host 返回里的 step 行供 0.4.10 rows
行分组渲染消费）。`ChatApi.loadChat` 当前不带该参—step 行没有任何消费方时先不引入，
T023（`ChatItems` 接入 `chat/rows.ts` 行分组）落地时一并启用

### D-050：`chatKey` 不含 hostDeviceId

RN `Chat.tsx:166`：`` chatKey = `${computer?.hostDeviceId ?? ''}:${kind}:${id}` ``（多电脑
前缀隔离 outbox）。本工程单电脑连接（无电脑列表），`ChatPage.chatKey()` =
`` `${kind}:${chatId}` ``。outbox key 仅进程内存使用、不落盘不跨端，缺前缀不影响行为

### D-051：cursor 的三union 落地`Object`（null 折叠 undefined

RN cursor `string | { part: string; beforeSeq?: number } | null`。ArkTS union
`ChatPage.cursor` / `ChatApi.loadChat` `Object | undefined` 承载：Bot/Agent string
原样、群聊对象字面量原样、null 在解析层折叠undefined（`loadOlder` 
`cursor === undefined` 哨兵RN `== null` 同判）

### D-052：乐观行的附件与 `local` 状态模型适配

RN `Chat.tsx:692-710` 的乐观行：图片走扁平 `localImages: string[]`（previewUri），文件
`fileRefs: {name, bytes}[]` chip，`local: 'sending' | 'failed'` 是字符串字面量。鸿蒙侧
`ChatItem` 复用既有字段：图片进 `photos: ChatImageRef[]`（`ChatImageRef.local` = 本机 uri
`ChatBubble` 现成的本机图渲染直接吃），文件进 `files: ChatFileRef[]` chip；`local` 拆成
`local: boolean` + `failed: boolean` 双布尔（**sending = `local && !failed`**），翻转
`failed` 时经 `cloneChatItem` 克隆行保持数组内其余引用不变

### D-053：team 变化消费机制feed 考证（含两项「不立偏差」结论）

1. **`revision`/`live` 不触发会话页 refresh 1:1 对齐，不是偏*（考证关闭候选）
   RN `Chat.tsx:558-582` feed 订阅只处`room`/`message`；`revision`/`live` 到达
   会话页不重读（内容更新走 15s 轮询 + `message` 事件 + online 翻转）。鸿
   `onFeedEvent` 同口径直return（TeamStore 收到这两类事件自poll 更新 @Trace team）
2. **team 变化的消费机*：RN react 重渲染消`team`（useMemo 链）；ArkUI 
   `@Computed computedActivityTarget` / `chatCardsSig` `@Trace store.team` + `@Monitor`
   驱动 `ActivityStabilizer`（`useStableActivity` 类形态）`keepChatDrafts`。机制不同
   时机等价。稳定器入口有签名门控（`activitySig` 没变不打断定时器链，对应 RN memo 身份跳过）
3. **online 翻转立即补读**（RN `Chat.tsx:544-548`）以 `@Computed isOnline` + `@Monitor` +
   `wasOnline` 边沿检测实现（本轮补齐）
4. **RN `Chat.tsx:574-576` 焦点时对入站消息 `markSeen`（通知已读水位）不接线**（考证关闭）：
   鸿蒙 `NoticeCenter.collectBots/collectRooms` 无条件推`botAt/roomAt` 水位，加
   `handle()` 的「前台且正在看该会话」抑制，共同覆盖同效—正在A A 的新消息不弹
   水位已记账、离开后同一条不补弹。无需 ChatPage 侧再写水位

### D-054：T022 尾卡的文件落点、call 抽象替代与帧参数收窄

RN 尾卡分三个模块：`ui/DeepViewCard.tsx`（帧）、`screens/chat/pending-cards.tsx`3 
body + `PendingTailCard` 组合）、`ds-bot/src/shared/learning-card-model.js`（学习行 diff
纯函数）。plan.md 原把帧并`view/ShownView.ets`、diff 留在 `view/DockCards.ets`；落地按
RN 的模块边界各立文件：`view/DeepViewCard.ets`、`view/PendingCards.ets`
`data/LearningModel.ets`（T024 `Dock.ets`/`DockCards.ets` 时学习卡逻辑PendingCards
收编）。`LearningModel` 本轮先落 T022 有消费方的部分（`fileLines`/`editLines`/
`agentEditRows`/`lineDiff`/`answerKeepsCard`）；`proposalPlacement`/`answerFailure`/
`proposalCards` US3 transcript 卡片任务（T026+）补

1. **call 抽象**：RN `type Call = (endpoint, payload) => Promise` ArkTS 无对应，body
   直接 `@Param store: TeamStore` `store.updates.*` / `store.chat.btwDelete`
   （UpdateApi `computerAppAnswer`/`computerHoldAnswer`）
2. **浏览allowlist**：RN `canCallEndpoint` 在原生恒真，body `canAnswer` 收成
   `true` 常量（「浏览器不支持此操作」分支保留文案但不可达）；`connectorCanConnectOnMobile`
   保留（mail 连接器不在手机上连）
3. **帧参数收*：RN ReactNode `detail`/`badge` 收成 `detailText`（`''` = 无）+
   `detailSub`（true ink3，btw「旁注」；默认 ink2，approval 任务名，均单行截断）
   `badgeText`（`''` = 无）；`title`/`error` 同以 `''` 为「不带」。`onDismiss`/`onLongPress`
   ArkUI 是恒@Event，以 `dismissible`/`longPressable` 开关渲染分支（RN 
   `undefined` 判断）
4. **调色映射**：RN `ink3` 鸿蒙 `palette.sub`；`line2`（badge 虚线边）`palette.line`
   `accentInk`（主按钮文字）按 RN `theme-palette.js:accentInk` 公式本地计算
   （`contrast('#ffffff', accent) >= 4.2` 白，否则亮主色落 `#141414`）
5. **像素级差*：RN 关闭钮负 margin4×44 触达区外扩）ArkUI 不支持，BtwTailCard 
   关闭钮按 44×44 占位（仅该卡头部略高，字形沿用工程先`Text('×')`）；按钮行不
   `flexBasis`（flexGrow + minWidth 104 已等效均分）；RN `expo-haptics` 触感反馈无鸿
   接线，先不接（后续接 vibrator 再登记）；a11y hint（`accessibilityHint`）暂不落
6. **哨兵**：邮件附`size: 0` 与「没带」在我们模型里同0，RN 只在「没带」时不显
   体积后缀，我们统一 0 不显示（host 实际不发 0）；`Question.question`/`botName` 
   空串哨兵在标题拼接里回退占位文案（RN `??` 只兜 nullish，空串原样渲—我们
   模型无法表达 undefined 字符串字段，回退文案是可用的近似）

### D-055：`SecretRequest` `purpose` 字段

RN `connection.ts` `SecretRequest` `purpose?: string`（`SecretBody` 在密钥名下显
用途说明，host `secrets.js` 随请求下发）。T016 建模时漏了：本轮`Models.ets` 
`purpose?: string` + `Parse.ets` `parseSecretRequest` 的解析（不带 = undefined，与
`roomId` 同款 `typeof === 'string'` 判断）

### D-056：T023 尾部待办接线的行为近似与暂缓

RN `Chat.tsx:741-962`（消息行 / 视图拆分 / tailSpecs / 滚动决策 / renderRow）移植到
正向 `List` + `@Computed`/`@Monitor` 体系时的取舍

1. **settled 视图行不渲染内联*：RN `items.tsx:180-187` 对已定案view 行渲
   `item.view` 的紧凑卡（`viewHasControls` 决定 readOnly/unframed）或标题回退卡。我
   `ChatItem` 不解`item.view`/`item.title`（蓝图嵌在消息行 JSON 里，体量大），本
   settled view 行维持富文本气泡。pending 视图的内联卡（RN L165-177）已实现。transcript
   视图卡随 US3 T026+ 任务再评估
2. **近底判定近似**：RN `isNearEnd`（`offset 80`，倒置列表 contentOffset）在正向
   `List` 无对应读数，`onScrollIndex((first, last) => last listChildCount() - 2)`
   （倒数第二行内 = 贴底）。粒度比像素粗，但「用户在读新消息」的语义等价
3. **跳转无落点保重试*：RN `jumpToRowKey` `scrollRetryRowKeyRef`00ms 保持
   `scrollToIndex` 失败重试）与 `viewPosition: 0.5`；ArkUI `scrollToIndex` 一次调
   （`ScrollAlign.CENTER`），行在懒加载窗口外时静默失败，等下team 刷新再触发。跳
   提醒卡仍可用
4. **`SetConnectors` 不带 `focusId`**：RN 连接器卡「去连接」带
   `{ focusId: connectorId }` 进设置；我们 push `'SetConnectors'`（`new Object()`），
   连接器页聚焦随该页自身任务再补
5. **focus / focusToken 路由参数不接**：「需要你」点进会话的 `resolveFocusTarget` /
   `focusSettled` 跳转链（RN L905-924）依赖路由参数传递，本工程的 NeedsYou Chat
   入口暂不focus，整链暂缓（`TailModel.ets` `resolveFocusTarget`/`focusSettled`
   纯函数已就位，接线随时可补）
6. **`hasChatPending` feed 补读不接**：RN `message`/`room` feed 事件里对
   `hasChatPending` 的会话额`refreshTeam()`（缩卡片延迟）；我们 TeamStore 
   revision/live 事件自轮询已覆盖主要路径5s 轮询兜底
 7. **行内缩进**：RN `indent={inRoom && !flat}` 作用于消息行内的卡；`ChatBubble` 全系
    无缩进概念（既有版式），内联视图卡同样不缩进；尾`PendingTailCard` 
    `indent = kind === 'room'`（flat 布局偏好本工程未消费）

### D-057：T031 图片查看器与 attachmentOpenMode 的平台差

RN `chat/photo-actions.tsx`（ChatPhotoViewer `Chat.tsx:500-518`（`openFile` 
`attachmentOpenMode` 分派 `composer.tsx:174-180`（文21+ 整批拒绝）落
`view/ChatItems.ets` / `view/Composer.ets` 的取舍：

1. **保存按钮是安全控*：RN 的「保存到相册」是普通按钮（expo-media-library 后台授权）；
   鸿蒙保存系统相册必须`SaveButton`（点击即授权0 秒窗口内须完
   `MediaAssetChangeRequest`）。文案由 `SaveDescription` 枚举提供（用
   `SAVE_TO_GALLERY`，since 12），**换不了字** —RN busy 文案「正在保存…
   放到按钮上方的说明行；分享按钮不受限（普通胶囊，busy 时换字「正在分享…」）
   `canSaveToGallery()` false（无 PhotoAccessHelper 能力）时只出分享，不出按钮
2. **查看器挂载方*：RN RN `Modal`（`animationType="fade"`）；鸿蒙
   `bindContentCover`（`ModalTransition.ALPHA`）挂在附件条根节点上，`viewerIndex >= 0`
   即开。每条消息的 strip 各挂各的（消息列表里多条并存不冲突）
3. **原图缓存复用**：RN 查看器逐张 `usePhotoQuery`；鸿`loadOriginal` 
   `fetchChatImageEntry(preview=false)`（`originalImageCache` 命中即回显），完成后校验
   `cells[current].attachmentId` 未变才上原图（滑重建防串页）。缩略图同款
   preview 档（`previewImageCache`）
4. **超大判定前置**：RN android too-large `readFilePreview` 内部（拉回来才发现）
   鸿蒙`openCell` `ChatFileRef.bytes` **前置**判断（正2MB/docx>4MB 直接
   「文件太大，无法预览」，不浪费一`file-text` 往返）。`bytes` 缺失时照常进阅读器，
   由服务端错误兜底
5. **不可预览格式的分*：RN iOS docx/attachmentId save、其余走 text
   鸿蒙android 语义（最接近）：`previewFormatOf` 不认（pdf/zip/…）下载+分享
   认且有定位（`attachmentId` 或老附`seq`）→ `file-text` 阅读器
6. **行内展开 UI 删除**：旧实现「点格子气泡内展开大图 + 分享/打开/收起」整段移
   （RN 从无此交互）；格子点按一律进全屏查看器（本地乐观图与拉取失败格不响应
   失败格回退固定文案「在电脑上查看」）
 7. **顺手修正**：`openExternally` 的失败提示此`setActionError(path, ` 用文件路
    key，永远匹配不到格子（错误不可见）；改`cell.key`

### D-058：T032 staged-send 发送路径的平台差异与决

RN `chat/staged-send.ts` + `composer.tsx`（原生路径）+ `Chat.tsx:592-734`（deliver/retry/
cleanupSettled）落`data/StagedSend.ets` / `common/FilePick.ets` / `view/Composer.ets` /
`pages/ChatPage.ets` / `view/ChatItems.ets` / `data/TeamStore.ets` 的取舍：

 1. **附件入口恢复 RN 形态（D-026 修订*：D-026 曾以」直开 DocumentViewPicker 混
    为准；T032 `attach()` RN `composer.tsx:139-160` —双能力（照片+文件）弹
    选择、单能力直开对应 picker；`pickImages`（PhotoViewPicker`pickFiles`
    （DocumentViewPicker）分立。D-026 的「文件管理器可选文件」诉求由 pickFiles 入口
    保留；混UX 不再存在。`AttachDraft`/`pickAttachments` 兼容层整删
 2. **三按Alert ActionSheet**：RN android `Alert.alert` 三按钮（取消/照片/文件
    ArkUI 无对应形—`AlertDialog.show` 只接`AlertDialogParamWithConfirm`/
    `WithButtons`（至primary+secondary 两钮）。改 `ActionSheet.show`（title +
    必填 `message`（RN 无正文，给空串）+ confirm「取消 sheets 照片/文件两项），
    交互语义RN 原生 ActionSheet 一致（RN iOS 本就ActionSheet）
 3. **transfer-hold 不移植（T026 决策重申*：其唯一作用是推RN 后台 60s 断链
    我方 TeamStore 无后台断链逻辑，`queueStagedSend`（StagedSend.ets）不hold
 4. **DraftAttachment 落位 `common/FilePick.ets`**：RN DraftAttachment/Handle 定义
    `composer.tsx`（view 层）；本`Outgoing.attachments`（data/Outbox.ets）要引用
    该类型，composer 会造成 data→view 反向依赖，故上移FilePick（composer 
    outbox 共同依赖common 层）
 5. **imageLimits 新解析链**：`hello.imageLimits`（RN `connection.ts:214`）此前未建模
    本轮 `ImageLimits` + `TeamState.imageLimits?` + `parseImageLimits`/`mergeBlock`
    整块替换。Composer 上限`team.imageLimits` 缺省回退 `DEFAULT_MAX_IMAGE_BYTES`
    6MB`DEFAULT_MAX_FILE_BYTES`4MB）（RN `composer.tsx:19-20` 同款默认值）
 6. **probe 无平台门**：RN `link.ts:444-451` `probeDocumentStaging` 调用
    `Platform.OS === 'android'` 门；鸿蒙恒为手机端，直接`TeamStore.connect()` 
    `hello` 赋值后探（capabilities `stage-file` 时，supported 且连接未换才写回
    patched Hello）
  7. **失败行加删除*：RN `items.tsx:277-285` 失败行是「发送失败，点按重试 独立
     「删除」双段式；旧实现只有整行点按重试。`onRetry` 签名
     `(item: ChatItem, discard: boolean)`，主文字点按 discard=false（重试）、「删除
     点按 discard=true（abort→abortStagedAttachment→cleanup→移outbox 行）

### D-059：T034 云端登录核心（cloud-auth-core）的平台差异与决

RN `mobile/src/team/cloud-auth-core.ts`95 行）+ `cloud-auth.ts`1 行）落到
`data/CloudAuth.ets` 全量重写（~1650 行）的取舍：

  1. **会话存储的可及性映*：RN expo-secure-store 
     `WHEN_UNLOCKED_THIS_DEVICE_ONLY`；鸿Asset Kit 无逐条 Accessibility 传参
     setSecret（本工程 SecureStore 封装固定 `DEVICE_FIRST_UNLOCKED`），
     `SecureStoreKeyValueStore` 的主路径Asset（首解锁后可读，语义最接近
     THIS_DEVICE_ONLY 的防备份/防同步），写失败回退 preferences（键名前缀隔离）
     读路径同Asset 优先、失败回退 —RN「主存储可用性」对齐而非API 对齐
  2. **isWeb 恒为 false**：RN web 变体（sessionStorage pending
     `takeWebAuthCallbackParams` window.location、`HistoryLike` 路由替换）不移植
     —鸿蒙无浏览器宿主。但参数与签名全部保留（`isWeb` 字段、dedupKey `w|n`
     前缀、`takeWebAuthCallbackParams`/`LocationLike`/`HistoryLike` 导出），
     T039 对拍RN web 分支语义可对照，后续若出 web 变体无需改接口
  3. **fetch 抽象差异**：RN `fetchJsonWithTimeout` 依赖标准 `fetch`（res.json()）与
     `AbortController`；鸿蒙用 `CloudFetchFn = (url, CloudFetchRequest) =>
     Promise<CloudFetchReply>` 抽象 —bodyText 由调用方解析（parseJsonBody 统一
     `!json` 语义），abort 信号`LinkAbortSignal` 桥接`@ohos.net.http` 
     request.destroy()。超时不Promise.race（本仓无先例）：executor settled
     标志 + setTimeout 到点abort reject，settle 单出口
  4. **user 对象归一**：RN token 回包 user 字段直接透传（TS 结构类型容忍多余
     字段）；ArkTS 名义类型要求 `cloudUserFromRaw` 逐字typeof 收窄
     （id/name/email string、providers 过滤 string），缺字段按 RN 可选语义置
     undefined —轮换回包 user 缺失时保留旧 session.user（RN `rotated.user ??
     session.user` 同义）
  5. **非空断言的替*：RN `let release!: () => void`（sessionLock Promise executor
     捕获）在 ArkTS `!` —`VoidDeferred`（resolveFn 可选成+ settled 检查）
     替代；`withSessionLock<T>` 泛型方法化，语义不变（同代际互斥、跨代际放行）
  6. **任务描述中的 JWKS 实查不存*：tasks.md T034 描述含「JWKS」，RN v0.4.12
     `mobile/src` 全目grep `jwks/JWKS/.well-known` 零命—描述为推测性表述，
     按「以 RN 源码为准」不实现，此处存照
  7. **Error 传播的类型收*：inflightCompletions 的失败重抛在 ArkTS 
     `arkts-limited-throw` 约束 —回调签名 `(failure: Error)`（本仓既有先例：
     Composer.ets/ImageCache.ets），保证 `throw` 只抛 Error 族

### D-060：T035 CloudSignInPending 视图的映射与补词

RN `mobile/src/screens/CloudSignInPending.tsx`56 行）落到
`view/CloudSignInPending.ets` 的取舍：

  1. **色板就近映射**：tokens-core 新色板（H-17 未落地）按旧 Palette 映射 —
     `ink3→sub`、`main→card`、`accentInk→card`（PairPage 强调按钮同款）
     `hairline.5px line`；RN pressed 态（`p.active` 背景）省略——本工程按钮
     无按压变色做法，保留 submitting 0.5/0.7 透明度
  2. **RN zh 缺词补齐**：`ui/i18n.ts` 5 UI 文案Open again'/'Copy link'/
     'Copied to clipboard'/'Paste'/'Finish sign-in'——RN zh 模式会回落英文）
     2 个错误文案（'Sign-in was cancelled.'/'Sign-in failed. Please try again.'
     cloud-auth-core.ts:635/668 会真实抛出），本工程硬编zh 按语义补
     （重新打开/复制链接/已复制到剪贴粘贴/完成登录/已取消登录登录失败，请重试。）
     其余 7 个错误文案用 i18n.ts:366-373 zh 原词（`signInErrorText` 导出
     AccountPage/Index 复用）
  3. **状态与回调形*：RN `submittingRef`（setState 异步的防重入镜像）并
     `@Local submitting`（ArkTS 赋值同步生效）；`onError?.(null)` 清错用空串哨兵；
     `onCompleted({pendingOffer})` 直传 `pendingOffer`；RN useEffect
     `[authUrl,createdAt,provider]` 重置 `@Monitor('pending')`（父层轮询必换引用）
   4. **平台能力映射**：`Linking.openURL` `want + startAbility`（openExternal
      既有做法，失败展示「无法自动打开浏览器…」）；`expo-clipboard` `pasteboard`
      （getData/getPrimaryText/setData PairPage/ConnectorsPage 先例）

### D-061：T036 AccountPage 与设置入口的映射取舍

RN `mobile/src/screens/Account.tsx`05 行）落到
`pages/settings/AccountPage.ets` + `SettingsHomePage.ets` DS Bot 行的取舍

   1. **authError/linkError 的单字段*：RN `useTeam().{authError, error:
      linkError}` 在本工程`TeamStore.error` 单字段（code，@Trace）
      横幅`error ?? (authError && linkError)` 落为 `bannerText()`：页
      error 非空优先；否`store.error` 命中三条 `ACCOUNT_AUTH_*` code 时给
      对应 zh 文案（i18n.ts:358-360 原词），非账号类链路错误不显示（RN
      条件——RN 也只authError 置位时展linkError）。设置页「DS Bot」行
      `!cloudSession && authError ? p.danger` 同理落为 `isAccountAuthError()`
      判定
   2. **CloudProviderIcon 缺资*：RN `CloudProviderIcon`（icons.tsx 
      SVG 组件）无鸿蒙对应资源，provider 按钮退化为纯文字（label 保留
      `PROVIDER_LABELS[id] ?? entry.label` 语义）
   3. **reload/discover 的时序形*：RN `Promise.all` 两个读端点（均不
      reject）改顺序 await，staleness `reloadSeq`（同 RN `reloadSeqRef`）；
      RN discover 依赖 `computer?.server` 变化重跑——本页生命周期内电脑不会
      切换，挂载时跑一次（TeamStore 新增 `computerServer()` 访问器）
   4. **Settings 行扩*：`MgmtRow` 增可`@Param valueColor`（RN
      `SettingsRow.valueColor` 既有参数，默认空= ink2 不变），供「DS Bot
      danger 着色；RN Settings navigation focus 重载账号省略—
      `onCloudAuthChange` 已覆盖全部会话变更（notifySession 级联，T034）
    5. **UI 词条**：全部用 RN zh 原词（i18n.ts:349-357：账登录/需要登
      已登退出登加载中当前服务器尚未配置可用的登录方式无法自动
      打开浏览器…）；错误文案复T035 `signInErrorText`（含
      'Auth server address must use https://' zh 词条）

### D-062：T037 登录回调深链的冷/热分发形

RN `App.tsx:159-193` `applyDeepLink` 登录回调分支落到鸿蒙的取舍：

   1. **分发管道零新*：冷/热启动的深链分发（`EntryAbility.takeLink` 
      `AppState.deliverLink` `Index.bindLinkHandler`）在配对/通知故事
      就按链接种类无关实现 —`dsbot://auth/callback?…` `onCreate` /
      `onNewWant` 原样投递，无需新代码；本任务落地为
      `DeepLink.ets` `LINK_AUTH_CALLBACK` 常量 + `isAuthCallbackLink`
      前缀粗判（供 Index 分流，真校验`parseMobileAuthCallbackUrl`
      state 缺失code/error 双缺解析null 按未识别处理），以及
      EntryAbility / module.json5 skills 注释更新
   2. **takeWebAuthCallbackParams 不移*：该函数（cloud-auth-core.ts:217
      RN web 专属 —从页URL 查询串剥 `code/state/error` 
      `history.replaceState` 清址；鸿蒙端没有 web 面（isWeb false），
      浏览器重定向直接`dsbot://auth/callback` 深链拉回，走移动路径
      `parseMobileAuthCallbackUrl`
   3. **completeCloudSignIn 的编排位*：RN App.tsx（Ability 层组件）
      里调；本工程按既有架构放 `Index.applyDeepLink`（T038）——深
      处理器统一Index 注册，Ability 不做异步编排

### D-063：T038 Index 登录回调编排

RN `App.tsx:165-193` `applyDeepLink` 登录回调分支落到
`pages/Index.ets` 的取舍：

   1. **分支形*：`parseMobileAuthCallbackUrl(uri)` 命中 
      `completeCloudSignIn(authCb, {isWeb:false})`；失败吞掉（RN
      `.catch(() => null)` try/catch null，AccountPage 
      onCloudAuthUiChange 自刷新）；成功且 `pendingOffer` 非空
      （登录前在配对的场景）→ `pairOffer` 预填 + `pairing = true`
      （RN `setOffer` + `setAdding(true)`，强制回配对页续接）
   2. **pendingOffer 真值口*：RN `finished.pendingOffer` JS
      truthy' 不触发）；本工程`!== null && length > 0`
    3. **签名变化**：`applyDeepLink` void async（completeCloudSignIn
       是网络往返）；唯一调用`bindLinkHandler` 回调 fire-and-forget
       （同 RN `void applyDeepLink(event.url)`），函数内部全捕获不外抛

### D-064：T039 cloud-auth 对拍落地

RN `cloud-auth.test.ts`12 行）`ohosTest/ets/test/CloudAuthParity.test.ets`
1 用例：纯函数边行 2 + 客户端流 9）的取舍

    1. **期望值生成方*：`gen-t039-cloud-auth-parity.mjs`（tmp 生成
       家族）直RN v0.4.12 `cloud-auth-core.ts`，把 10 个用例的**全部**
       输入Node 24 里复刻一遍得到权威期望值（t039-cloud-auth-parity-
       expected.json）；T013（D-017）的差异：本轮调 `createCloudAuthClient`
       客户端流，唯一 import（`randomToken`）用 Node 等价 stub 替换而非
       剥除（randomToken=base64url(randomBytes)，keys.ts:26-28）。纯函数
       真值表已在 LinkParity（D-017），本表只补边行（prefix 路径 auth-info
       `javascript:` issuer fail-closed、`DSBOT://` 大写、userinfo 拒绝
       https 伪装）
    2. **客户端流注入*：`CloudAuthClientDeps` 全依赖注入（内存
       KeyValueStore + 脚本 CloudFetchFn + 可注now 时钟），RN 侧同
       （node:test + fetch）；`held` 延迟应答模式（RN heldSessionClient
       原样移植`HeldCall` + 5ms 轮询 `waitHeld`
    3. **适配出表**：RN L569-601（取消在exchange revoke）、L660-695
       （存储写失败 revoke）、L697-712（取消后迟到拒绝不污染错误位）三
       延迟应答交错revoke 路径，与 L324-355（node:http 停滞 body 超时
       不移植——同一authGen/sessionGen/withSessionLock 守卫机制已被
       登出后迟到回答（L216-225）与新登录后旧刷新（L227-244）两用例等价
       覆盖；web 变体（isWeb=true / takeWebAuthCallbackParams）不移植（D-062）
     4. **实现细节**：RN `Promise.all` 并发单飞 两次顺序 invoke 后分
        await（等价触refreshInFlight 合并，generator 侧仍Promise.all
        对拍，t1===t2、tokenHits=1 一致）04 缓存用例需独立客户
        （共享客户端会被先前 official-404 场景的缓存条目污染，generator
        首版踩过：hits=0）；预置会话用手JSON 串（ArkTS 禁裸对象字面量）

### D-065：T030 相册保存的平台映射（服务层）

RN `save-image.ts` + `save-image-core.ts` + `photo-bytes.ts` 落到
`services/ImageSave.ets` 的服务层映射（查看器 UI 层的差异已在 D-057
此处补齐 04 此前缺登记的服务层部分）

    1. **免权限保存路*：RN Android 10+ expo-media-library
       （MediaStore + 运行时授权）；鸿`WRITE_IMAGEVIDEO` 是受限开
       权限，三方应用拿不到，改走安全组件路径——`SaveButton` 点击即授
       0 秒窗口），窗口内 `photoAccessHelper.MediaAssetChangeRequest.
       createImageAssetRequest(context, fileUri.getUriFromPath(临时文件))`
       + `applyChanges` 落系统相册，**全程免权限弹*
    2. **能力探测口径**：RN `Platform.OS === 'android' && Version >= 29`
       对应鸿蒙 `canIUse('SystemCapability.FileManagement.
       PhotoAccessHelper')`（`canSaveToGallery()`，D-057 1 条消费）
    3. **分享的临时落*：RN 分享前把字节写成 cache 文件再交
       `Share.share`；鸿蒙同构——`cacheDir/shared-photos/{时间戳}-{随机}/`
       + `systemShare.ShareController`（UTD `general.image`、DETAIL 预览
       SINGLE）；成功不删（面板在读）0 分钟 TTL `pruneSharedPhotos`
       惰性清扫，失败 `discardDir` 删半成品
    4. **错误模型 1:1**：`PhotoError`（Error & {code}）
       `photoUnavailable`' 哨兵undefined）、`saveFailure` 三分
       （unsupported-format/unsupported/兜底）、`galleryName`（剥路径
       分隔/控制字符、按 MIME 补扩展名、空回退 'DS Bot'）逐行对齐
       save-image-core.ts；zh 文案内联（RN i18n.ts:144-155）带原文注释
    5. **photo-bytes 归一**：photo-bytes.ts 纯函数层零差异移植（trim
       空抛 empty-photo→Base64Helper.decodeSync→空字节empty-photo），
       对拍T033（US3Parity，D-017 生成器家族）

### D-066：web 平台变体整批不移植（本轮收口确认

RN mobile Expo Web 保留整批 `.web.ts` 平台变体（`git ls-tree` 实查
v0.4.12 14 个）：`confirm-danger.web.ts`、`PairCamera.web.tsx`
`composer.enter.web.ts`、`document-view.web.tsx`、`storage-key.web.ts`
`storage.web.ts`、`BrowserSession.web.tsx`、`app-update-native.web.ts`
`attachment-picker.web.ts`（`prepareWebFiles`/剪贴拖放）
`file-download.web.ts`、`gate.web.ts`、`notifications-native.web.ts`
`save-image.web.ts`、`share-file.web.ts`；另有文件内 `Platform.OS === 'web'`
分支（`Account.tsx`、`Chat.tsx`、`NeedsYou.tsx`、`Pair.tsx`
`context.tsx`、`ui/avatar/host.ts`）*鸿蒙端无 web 面，全部不移*—
只取各文件的原生（`.ts`/`.tsx`）路径；已单独登记过cloud-auth web 变体
D-062，documents.ts 3MB web 单发限制（无分块上传回退）随 D-058
不移植。本条为整批收口确认，防后续误当缺口补

### D-067：扫码配ScanKit 接入（决策先行，实现T044/T045

RN `PairCamera.tsx`5 行瘦封装 `PairCamera.web.tsx`（web 返回
null，D-066）落到鸿`common/Scanner.ets` + `pages/PairPage.ets`

    1. **扫码引擎**：RN expo-camera `CameraView`（barcodeTypes:['qr']
       `onBarcodeScanned` 回调）；鸿蒙对位 `@kit.ScanKit`——相机帧解析
       URI 回调、相机不可用降级均由框架承担，不再自CameraView 等价物
       `busy` RN `onBarcodeScanned` undefined 防重复触发；鸿蒙
       在回调侧同款门控
    2. **权限语义**：RN `useCameraPermissions()` 未授权时整块降级
       「Use the camera」强调按钮（点按请求授权）；鸿蒙对位——未授权/
       拒绝时不出相机画面，给等价的请求入口，拒绝后回退手输/粘贴
       （PairPage 既有输入框不因扫码缺失而失效，RN 同语义）
    3. **识别结果复用**：扫码拿URI 字符串后`data/Pairing.ets` 既有
       解析（`dsbot://pair` 深链同源），扫码层不做二次校验（RN
       `onScan(data)` 同样只透传字符串）
    4. **形状差异**：RN 预览260×260 圆角卡片内嵌配对页；鸿蒙保留
       尺寸/圆角形态，ScanKit 的取景器样式以框架默认为准（对齐 RN 
       自绘扫描框的瘦封装风格）

T041 台账收口时点：`direct-host` 验证边界一项经核对已由 **D-045**
（US5，direct-host.ts/upgrade-reject.ts/socket-close.ts 不移+ 引用
证据）完整覆盖，A-13/A-14/A-15 三行已按 D-045 翻写，本批不重复开条

### D-068：US11 终端拒绝 + 配对页云登录卡（T043，Pair.tsx/link.ts ±200

对齐 RN v0.4.12 `screens/Pair.tsx`（云卡片整段）与 `team/link.ts`
（终端拒重连节流）的收口登记

1. **终端拒绝停一切重*（`TeamStore.ets`）：`connect` catch 撞上
   `NOT_PAIRED`/`PAIRING_REJECTED`（RN `rejected()`，link.ts:71）时—
   清挂起的 retry 定时+ `team = undefined`*不再 scheduleRetry**
   （RN link.ts:542-548 "stop every form of automatic reconnect"）
   revision 刻意不重置：RN `setTeam(null)` 同样只清 team，revision 
   单一 useTeamLink 闭包持有；电脑端状revision 单调，同机重配对
   回退，行为一致
2. **账号错误 30s 节流**：`scheduleRetry(authFailed)` RN
   `reconnectDelayMs`（link.ts:79-82）——authFailed 
   `AUTH_RETRY_MS=30_000`（新增常量，link.ts:22），否则
   `hadLink && failStreak===0 ? 0 : RETRY_MS`；catch 侧以
   `isAccountAuthError(failure)` 判定（CloudAuth.ets 模块级，TeamStore
   CloudAuth 无环）。`handleClose`/hello-null 两处维持无参调用
   （RN `scheduleReconnect()` 同形）
3. **配对页云登录*（`PairPage.ets`）：needsSignIn/authIssuer/
   providers（官方三件套初值）/cloudSession/pendingSignIn/startingSignIn
   六状+ lastOffer(referenced by `lastOfferRef`)；`pair(uri)` 重构
   RN try 形态（Pair.tsx:43-67），catch `isAccountAuthError` 
   lastOffer、空输入框回填、亮卡、`fetchRelayAuthInfo(parsedServer)`
   issuer（Pair.tsx:51-60）；`reload`（挂+ `onCloudAuthUiChange`
   订阅，会待定流顺await，时seq 守卫）登录落定自动续接原
   配对（Pair.tsx:95-101）；`discover`（needsSignIn||pending 
   `fetchCloudAuthProviders`）；`startSignIn`（beginCloudSignIn
   startAbility 拉浏览器，resolvedOffer link||lastOffer||pending
   深链 offer 已在 aboutToAppear editUri/lastOffer，链尾覆盖）
   `handlePendingCompleted` 续接配对；卡片形hover radius.card/
   padding 12/间距 10，已登录行「displayName||email||已登录 退出登
   pill，未登录 Flex wrap provider pills + compact
   `CloudSignInPending`（Pair.tsx:174-215 + styles.cloudCard 一行行对齐）
4. **错误文案收敛**：`pairingErrorText` = RN `errorText`（link.ts:715-722
   ——`ACCOUNT_AUTH_*` 三码zh（i18n.ts:358-360 原词，与 AccountPage
   同源）；`pairingErrorResource` `NOT_PAIRED`/`PAIRING_REJECTED` 
   host_offline 组移rejected 组（error_rejected 诚实文案，R16-B1 
   释保真）。主页面横幅走既`common/Errors.ets`（NOT_PAIRED 已映
   error_rejected），终端拒绝后可读状态由 ChatPage 横幅承载
 5. **已知偏差**：①卡片 provider pills 无品牌图标（RN
    `CloudProviderIcon`，鸿蒙无品牌 SVG 资源，文pill 先行，同
    AccountPage 处理）；②`reload` `t(authErr)` 落为
    `signInErrorText(authErr)`（带兜底文案，AccountPage reload 同形）；
    ③退出登fire-and-forget `.catch` 兜底（RN `void
    signOutCloudAuth()` 裸调，鸿蒙侧重未处理 rejection 防崩）；④RN
    link.ts `subscribeCloudAuth`（云登录态变化触发立即重拨）不在
    T043 范围（spec US11 仅要求终端拒绝停重连 + authError 横幅），如后
    续需要另开任务

### D-069：US12 扫码配对实现映射（T044/T045，按 D-067 决策落地

`common/Scanner.ets`（新建，T044 `pages/PairPage.ets` 扫码入口改接
（T045）的实现登记，决策框架见 D-067

1. **门面而非组件**：RN `PairCamera.tsx` 是页260×260 预览+
   `useCameraPermissions` 降级按钮；鸿`scanBarcode.startScanForResult`
   是全屏模态系统扫码页（相机帧解析/取景识别回调全由框架承担），
   页内无预览帧可嵌——落*模块级门* `scanQrCode()`，形状与
   A-02 已真机验证的既有扫码路径一致（`startScanForResult` 调用点从
   PairPage 内联迁入 Scanner.ets，行为等+ 权限流程补全）
2. **权限流程**：`requestPermissionsFromUser`（RN
   `requestPermission()` 对位；已授权幂等放行，未授权弹系统框
   module.json5 user_grant + camera_reason 既有声明承载 reason/
   usedScene）；拒绝（含「不再询问」）`denied` 哨兵。RN 的独
   「使用相机」降级按钮不单独复刻——权限请求入口就是「扫描二维码
   按钮本身；拒绝后`pair_camera_unavailable`（「相机不可用或权
   被拒，请改用粘贴链接。」）提示并回退手输/粘贴（RN 拒绝时仅保留
   按钮、无文案，此处多给一句提示，属增强不属缺失）
3. **ScanOutcome 哨兵**（判别联合摊平）：`uri`（识别成功，非空即唯一
   「继续配对」信号）/`denied`（权限拒`failed`（上下文未就绪
   相机不可用、拉起失败、用户关闭扫码页）；三者全= 用户取消/
   结果，静默回退。`scanQrCode()` 永不 reject。用户取消静默是
   实现的收敛（旧实现把取消也当「相机不可用」提示，RN 页内预览
   「取消」概念，无对拍源，按不误报收口）
4. **识别结果复用**：扫码只透传 URI 字符串（RN `onScan(data)` 
   形），解析归 `data/Pairing.ets` 既有路径，扫码层零校验（D-067
   3 点兑现）
5. **busy 门控**：RN `busy` 时把 `onBarcodeScanned` undefined；鸿
   `PairPage.scan()` 入口自查 `busy`（系统扫码页模态、一
   resolve，无连发回调可挡）

### D-070：US6 侧栏拖拽重排（T046，TeamList 排序 + 桌面 sidebar 拖拽的移动端落地）

RN 移动端 `TeamList.tsx` v0.4.12 只按 `orderConversations` 展示（拖拽是桌面端
`client/sidebar.js:885-949` 的能力），spec US6 要求把拖拽带到移动抽屉。落地取舍：

1. **纯函数层**：`data/SidebarOrder.ets` 1:1 移植 `ds-bot/src/shared/conversation-order.js`
   （`activityTime`/`comparePinOrder`/`orderConversations`/`reorderIdList`）。`unknown`
   入参按调用点收窄为 `number | undefined`；`reorderIdList` 的 `null` 摊平为 `undefined`；
   排序对象用 `OrderEntry`/`OrderItem` 接口承载，`SidebarList.SidebarEntry` 以
   `implements OrderEntry` 挂接。排序 comparator 首键 `pinned` 恒排前 → 输出天然分区
   （置顶块在前），`SidebarList` 据此切出置顶/未置顶两段。
2. **手势**：走平台原生 `List` + `ForEach(...).onMove`（API 12+）——系统提供长按浮起、
   快照跟手、让位回流、边缘滚动、落位动画；只有**置顶组**的 ForEach 挂 `onMove`，
   未置顶组 / Agent / Main Bot 磁贴不挂 → 不可拖、不可作落点（桌面只有 pinned 行
   `draggable` 同款约束）。**不**自造 LongPressGesture + PanGesture + translate 的组合
   （原生 onMove 语义更稳、与桌面「半行落点」由框架接管）。
3. **落手映射**：`onMove(from, to)` → `target = 拖前置顶组[to]`、`position = to > from
   ? 'after' : 'before'`（splice 展开即桌面 `onDropRow` 的 `dropHalf` 序号化等价物）。
   `reorderIdList` 预校验无效（原地/非法）不发请求（桌面 `if (!next) return`）。
4. **intent-based pin-order 移动**：只发 `MgmtApi.pinOrder(moveId, targetId, position,
   sectionId, baseOrder)`（`pin-order` 端点，桌面 `sidebar.js:929` 的
   `{moveId,targetId,position,sectionId,baseOrder}`），**不写序号**——host 在
   `withSidebarLock` 里按 live 状态重算 `pinOrder` 并事务性 stage/commit 落盘（失败回滚
   由 host 负责），回包 state 经 `callWrite → TeamStore.applyState` 落地。
5. **本地预览与收敛**：`onMove` 动画契约要求数据源同步变更 → 置顶组维护 `@Local
   pinnedRows`（`@Monitor` 盯 `store.revision`/`query` 重建）。落手时本地 splice 只作
   落位预览；host 回包（revision 变化）后重建为权威序自然收敛。发送失败仅 hilog，不弹层
   ——下一轮回包按 live 序自愈回真实序（桌面「无乐观更新」的 onMove 最小等价物）。
6. **跨分区**：拖到别分区行上自动归入目标行所在分区（`sectionId = targetSec`，桌面同款）；
   **重启保留**：顺序持久化在电脑端 roster，手机端无本地顺序。
7. **形状差异**：抽屉是平铺列表（RN 移动端不渲染分区头，分区只影响置顶排序桶），
   因此**分区拖拽（`section-order`）无 UI 载体**——`MgmtApi` 侧保留声明不接 UI。

### D-071：US7 Deep View 0.4.0（T047，ShownView / DeepViewCard / inline-views）

RN v0.4.12 `screens/chat/view.tsx`（±355）+ `ui/DeepViewCard.tsx`（195 新增）+
`screens/chat/inline-views.ts`（±127）落到鸿蒙的取舍：

1. **DeepViewCard 帧**：`view/DeepViewCard.ets`（377 行，T022 已落、本轮核对 1:1）——
   `active`（92%/≤560/阴影+描边/radius12）、`settled`（整列宽/radius16）、`unframed`
   （整列无框）三变体 + 标题行（标题/第二行/徽标/关闭）× 按钮行 × 错误行；
   `accentInkOf` 用同款对比度公式本地算主按钮文字色。与 RN `DeepViewCard.tsx` 逐行对齐。
2. **ShownView 节点补全**（`view/ShownView.ets`，本轮从 ~1796 行扩到 ~2500 行）：
   补齐 RN `Node` switch 里此前缺失的节点 —— `badge`（色随 tone 胶囊）、`image`
   （https 直显/否则 alt 或「在电脑上查看」+caption）、`steps`（状态点 + 标签·时间 + 明细）、
   `tabs`（横滚标签条 + 当前标签内容，新 `BlueprintTabs` 组件）、`input`（单/多行文本域入
   inputs）、`flow`/`math`/`map`（摘要 callout，不在此画图）。`choice` 升级为
   `BlueprintChoice` 组件：支持 `multi` 多选与 `allowCustom` 自定义草稿；`options` 补
   `allowCustom`（提交门 + 自定义文本）。
3. **inline-views helper**：`data/InlineViews.ets` 追加 RN `inline-views.ts:123-190` 五个
   纯函数 —— `toggleOptionSelection`/`applyCustomOptionText`/`effectiveOptionSelection`/
   `applyChoiceCustomDraft`/`initialChoiceCustomDraft`（ArkTS 用 `Set<string>`/`string[]`，
   `null`→`undefined` 哨兵；多选值用 `ViewInputs.setList` 作数组随 `view-reply` 带出）。
4. **已知未完成（诚实登记）**：
   - **markdown deep-view fence 渲染**（`markdown.tsx` 新增 `registerDeepViewFenceRenderer`
     + `compileDeepUiLang`/`checkShownView`）：依赖桌面 deep-view DSL 编译器，本轮**不移植**
     —— ```show_view 围栏在正文里暂按原代码块渲染，ChatItems 的专用 view 行/尾卡不受影响；
   - **markdown 图片 PhotoActions**（`markdown.tsx` 的 fetchMarkdownImage/PhotoActions）：
     跨 image-cache/photo-actions，另属附件故事，本轮不动；
   - **图表 `scatter`/点按固定/「…」菜单**：现有 `BlueprintChart` 用 ArkUI Canvas 自绘
     （柱/横条/折线/面积/环形 + 图例隐藏 + 看表切换），RN 的 scatter 分支与 pinned 菜单
     未加（散点走「带 id 也算控件」的判定保留，见 `viewHasControls`）；
   - **草稿持久化**（RN `usePersistentState`/`useDrafts`）：`ShownViewCard` 的 `ViewInputs`
     仅内存态，重新挂载即丢草稿；RN 按 draftKey 落盘。转写自定义值仍随提交带出。
   以上四项为 T047 之后的补齐项，已在此存照防遗漏。

### D-072：US8 多主题（T048/T049，tokens-core + settings 外观）

RN v0.4.12 把色板引擎拆到 `ui/tokens-core.ts`（87 新增）+ `mobile/App.tsx` 的
`ThemeProvider`，`palette(dark, {theme, accent, themes})` 从**电脑端 team prefs**解析
主题（内置 5 套 + `my-…` 自带），手机只跟随、Settings 外观仍是 system/light/dark 三档：

1. **引擎移植**：`common/ThemePalette.ets`（~360 行）1:1 移植
   `ds-bot/src/shared/theme-palette.js` —— `BUILT_IN_THEMES`（deepseek/mono/paper/
   moonlight/fei × light/dark × 8 色逐字）、`resolveThemes`（内置 + `USER_THEME`
   `/^my-[a-z0-9-]{1,28}$/` 且过 `cleanTheme`）、`cleanTheme`（label 非空 ≤40 + 8 色须
   `#rrggbb`，非法剔除）、`derivePaletteTokens`（ink/ink2/ink3/line/hover/accentInk…）、
   `accentIn`/`darkAccent`（7 个预设主色暗档）/`accentInk`/`rgba`/`luminance`/`contrast`。
2. **旧 Palette 桥接（关键决策，向后兼容）**：RN 新 `Palette` 是 24 字段；本工程既有
   `common/Theme.ets` 的 `Palette` 是全 UI 在用的 30+ 字段旧形状。`themedPalette()` 把新
   token 映射回旧字段（bg←main/ink/ink2/sub←ink3/card/home←sidebar/hover/line/hair←line2/
   bubbleThem←bubble/bubbleMe←user/accent/danger/green/star… 见 `applyTokens`），**不改任何
   既有调用点**，避免全量 `colors().xxx` 重构。
3. **生效口径（灰度）**：`AppState.setTeamTheme(theme,accent,themes)` 仅在电脑端**显式**
   指定了主题名（非空且非 `system`）/ accent / 非空自带主题时置 `teamThemeReady=true`，
   `colors()` 才走 `themedPalette`；否则沿用既有明暗板。理由：RN 默认即 deepseek，
   但本工程既有 UI 建立在旧明暗板上、配色调用点多且无法在本轮逐屏视觉核对，默认切色板
   风险过大 → 采用「电脑端设了才跟随」的灰度，设了即 1:1 跟随（含 my-* 自定义）。
4. **数据接线**：`Models.TeamPrefs` 增 `themes: Record<string,Object>`；`Parse.parseTeamPrefs`
   解析 `themes`（isRecord 才收）；`Merge` 既有 prefs 整块合并已覆盖；`TeamStore.applyState`
   把 `team.prefs` 下发给 `AppState`，断开/换电脑时 `clearTeamTheme()` 复位。
5. **T049 外观区无新增选择器**：RN `Settings.tsx:83-84` 外观仍是三档 `Choice`（system/
   light/dark = 本地明暗偏好）。主题名/accent/自带主题是电脑端团队设置，手机端不设选择器、
   随 `team.prefs` 自动跟随。`SettingsHomePage` 外观区保持三档并加注释说明；
   `persist()` 仍写本地 `Prefs.theme`（明暗）。此项「主题列表/accent 选择」在 RN v0.4.12
   移动端并不存在，按「RN 源码为准」不实现（任务描述为推测）。

### D-073：US9 手机应用更新通道（T050/T051，app-update + app-update-store）

RN `mobile/src/team/app-update.ts`（纯逻辑）+ `app-update-store.ts`（状态机）是 Android
自更新的完整链路（GitHub Release 找 APK → 下载 → sha256 → 系统安装器）。鸿蒙不能自装 HAP
（D-001），落地取舍：

1. **引擎移植**：`services/AppUpdate.ets`（~1200 行）逐段对齐 RN —— semver 解析/比较
   （RN 用 BigInt，这里用「数字串长度 + 字典序」做任意精度比较，结果等价且不引入 bigint）、
   `isEligibleVersion`（stable 拒 prerelease；alpha 收更新 prerelease 与同核 stable 转正）、
   `normalizeUpdateChannel`/`defaultUpdateChannel`、`isSafeUpdateUrl`/`normalizeMirrorBase`、
   `parseSha256Sums`/`parseGitHubDigest`/`parseReleaseMirrorUrl`/`stripDownloadTable`/
   `formatMegabytes`、快照 `parseSnapshot`/`serializeSnapshot`、检查流程
   （镜像清单 → releases API（304=unchanged）→ 非 alpha 的 403/429/5xx 退 latest）。
   `isPrereleaseVersion` 保留 RN 的 `?.pre !== null` 口径（解析失败按 prerelease → 未知版本
   默认 alpha）。
2. **`services/UpdateService.ets` 保持原职责**：它仍是「电脑端 `update-check` 端点 + 跳应用
   市场」的薄封装（页面既有的 DS Bot / DSH 段在用）。手机自身更新引擎另立 `AppUpdate.ets`，
   是因为两者语义完全不同（同 RN 也是两个文件）；`AppUpdatePage` 同时用二者。
3. **安装 → 应用市场**：`AppUpdateStore.install()` 保留 RN 的 `installing` 过渡，但只
   `ports.openStore(release)`（AppGallery/发行页），随即回到 `available`；`downloading`/
   `ready` 在本端不可达（常量保留以对齐 RN 词表）。RN 的 `cached`/`bytesWritten`/
   `progress` 字段同样保留但不推进。
4. **资产名与镜像清单换名**：RN `androidApkName()`/`*-android.json` → 鸿蒙
   `harmonyHapName()`（`DS-Bot-<version>-harmony.hap`）/`latest-harmony.json`、
   `alpha-harmony.json`。GitHub Release 若没有同名 HAP 资产，检查结果为 up-to-date
   （与 RN 找不到 APK 资产时的行为一致）。
5. **网络层**：RN `fetch` → `@kit.NetworkKit` `http.createHttp()`（15s 连接/读取超时、
   `expectDataType: STRING`、读 `etag` 头、`request.destroy()` 收尾）。RN `fetchSafe` 还会
   校验「重定向后的最终 URL」；鸿蒙 http 不回报 final URL → 只校验请求地址（`isSafeUpdateUrl`）
   与清单/notes 里的外链。`fallbackLatestRedirect` 因此用请求地址解析 tag（RN 用 response.url）。
6. **`dismissed` 与 `updatePromptedVersion`（鸿蒙新增）**：RN 没有「不再提示」；任务书要求
   「已提示版本不再弹」。实现为 `AppUpdateStore.dismiss()`：记下当前 release 版本到 prefs
   `updatePromptedVersion`，同版本再检查仍保持 `dismissed`；更新的版本出现则恢复 `available`。
   prefs 里同名前六个键（`updateMirror/updateChannel/autoUpdate/updateCacheVersion/
   updateCheckAt/updateSnapshot`）与 RN 一致，落在 `Prefs` + `Store.ets`。
7. **可注入端口**：`AppUpdatePorts`（readPrefs/writePrefs/checkUpdate/openStore/
   currentVersion/now）让 T052 对拍能在无网络/无真 prefs 下跑状态机（等价 RN 测试的
   `globalThis.__updMocks`）。
8. **页面接线**：`AppUpdatePage.ets` 顶部「手机应用」段改为 RN `AppUpdate.tsx` 的内容
   （当前版本 / 状态 / 主按钮 / 更新内容 / 错误）+「更新偏好」段（自动检查开关、Stable/Alpha
   分段、下载镜像行内编辑、立即检查、打开发行页）；既有的 DS Bot / DSH 段保留（电脑端
   `update-check`，与本页原有的「应用市场」入口）。启动检查在页面 `aboutToAppear`（RN 是
   App 启动的 `startAppUpdateMonitor`；鸿蒙无全局 monitor，页面级触发 + 4h 快照节流等价）。

### D-074：US9 Release Notes（T051，release-notes + ReleaseNotesModal）

1. **语义移植**：`data/ReleaseNotes.ets` —— `RELEASE_NOTES_SEEN_KEY`
   （`dsbot.release-notes.last-seen-version`，落 `SecureStore`/preferences）、`parseSemver`/
   `cleanSemver`/`compareSemver`/`isNewerRelease`、`getReleaseEntry`（精确优先、prerelease
   回退 base）、`pendingReleaseVersions`（同周期 prerelease 回退同一 base 不重复弹）、
   `selectReleaseNotes`（zh-TW→zh→en / zh→en / 其他→精确→base→en→首个）、`safeHttpsUrl`、
   `seedFreshInstallReleaseNotes`、`checkMobileReleaseNotes`（首启静默记版本、升级只弹当前、
   落盘失败保持未见）。
2. **数据生成**：`data/ReleaseNotesData.ets`（36 个版本、zh/en 逐字）由
   `tmp/gen-release-notes-ets.mjs` 从 `ds-bot/src/shared/release-notes-generated.js` 机械
   生成 —— 手抄 49KB 必漂移；重新生成即可跟上 RN 发布说明。
3. **弹层**：`view/ReleaseNotesSheet.ets` 结构 1:1（半透明遮罩 + 居中卡片 maxWidth440/
   maxHeight82%/radius16/0.5px 边 + 标题/日期/× + 滚动正文（intro/圆点列表/outro）+ 赞助块
   （标题 +「赞助」标签 + 正文 + 外链）+ 底栏「完整更新日志 / 知道了」）。RN `<Modal
   transparent animationType="fade">` → 页面 `bindContentCover`（`ModalTransition.ALPHA`）。
4. **任务书与 RN 源码不符之处（按 RN 为准）**：
   - 「按钮（更新/稍后/不再显示）」——RN v0.4.12 弹层只有「完整更新日志」「知道了」；
     没有「稍后/不再显示」按钮，也没有「更新」按钮。「不再显示」的实际机制是
     `checkMobileReleaseNotes` 打开即把 `last-seen-version` 写盘（同一版本不再自动弹）。
   - 「正文 markdown」——RN 弹层渲染的是纯文本列表（`block.items` 直接 `<Text>`），不做
     markdown；保持一致。
   - 「Alpha 预发布标记」——RN 弹层没有单独的预发布徽标；prerelease 与 stable 共用条目
     （`getReleaseEntry` 回退 base）。保持一致。
5. **入口与自动 host**：RN v0.4.12 只在设置「关于」里保留手动入口
   （`settings-pages.tsx:787` `openMobileReleaseNotes`），`checkMobileReleaseNotes` 在移动端
   没有任何调用点（自动 host 未接线）。鸿蒙按任务书「首启/升版弹一次」补接线：`Index`
   启动调 `checkMobileReleaseNotes(selfVersionName(), identity.existed)`，命中则显示弹层；
   手动入口同时保留在「关于」与「应用更新」页。
6. **文案**：RN zh 词典缺 `What's new in v…`/`Sponsored`/`Got it`/`Full changelog`/
   `No release notes…` 五条（实际会回退英文）。按本工程既有做法（T035 同类）补语义中文；
   正文与赞助文案来自生成数据，与 RN 逐字一致。

### D-075：US10 「需要你」页全量对齐（T053，NeedsYou.tsx）

1. **结构 1:1**：「等你处理 / 新回复」分段（带计数）→ 来源药丸（16 头像 + 名字）→ 分组卡流
   （decide/fix/suggest 头：6px 分组点 + 标题 + 剩余计数）→ 卡片（20 头像、名字、中点、
   分组色标签、中点、相对时间；右侧「在聊天中查看」/「已处理」）→ 卡体。
2. **卡体复用**：不重写卡片控件 —— kind 分派到 `view/PendingCards.ets` 的同一批 body
   （Approval/ComputerAsk/Question/ShownView/Secret/Connector/Mail/Handoff/Learning）；
   `room-paused`/`blocked` 用新 `CompactAction`（文本 + 胶囊按钮 + 错误行 + busy 门控），
   走新增的 `UpdateApi.resumeRoomPause(roomId)` / `resume(botId, sessionId, roomId)`。
3. **离开宽限（`useLeaving`）**：被处理掉的条目先以 0.52 透明度原位保留 900ms（右侧显示
   「已处理」+ 摘要单行），随后移除；回来的条目从 gone 撤销。定时器在
   `aboutToDisappear` 清理。
4. **相对时间（`useClock`）**：任一条目 60s 内有更新 → 1s 刷一次，否则 15s；进入/离开
   由 `restartClock()` 统一管理，卸载清 interval。
5. **筛选**：来源 `inboxSourcesOf`；当前来源消失时回落「全部」（RN `activeWho` + effect）。
6. **已读**：新建 `data/Seen.ets` 1:1 移植 `team/seen.ts`（`dsbot.seenAt`、合并写盘、
   dirty 循环 + 单飞 flushing、`version()` 订阅）。`ChatPage.rebuildItems()` 调到
   `markSeen(hostId, chatId, latest)`（latest = max(bot/room lastAt, 条目 time)），
   对应 RN `Chat.tsx:532-541`。「新回复」= `inboxUnreadRepliesOf(team, hostId, isUnread)`。
7. **`inboxTag`/`cleanPreview`/`roomTitle`/`hasOwnAction`**：移植进 `data/Pending.ets`
   （标签中英：RN zh 只有 Approval→审批 / Question→提问，其余回退英文键；`cleanPreview`
   剥 `[Browser handoff]` / `[Answer to question card]` / `[Question card]` /
   `[A long message: …]` 前缀；`roomTitle` 只改写默认名 `You…`）。
8. **平台映射**：`SectionList` → Scroll + Column 分组（条目量小，不追虚拟化）；
   `useSafeAreaInsets` → `AppState.safeBottom`；`KeyboardAvoidingView` 不需要；
   `Haptics.selectionAsync` 不移植（无统一轻反馈封装）；`onOpenConnector` → 覆盖层内
   `pushPathByName('SetConnectors')`（RN 带 `focusId`，鸿蒙 ConnectorsPage 无该参数）。
9. **草稿/擦除**：`drafts Map` + `SensitiveWipeRegistry`，四路擦除：卸载 / 掉线（
   `@Monitor('store.online')`）/ feed `hello` / 退后台（`@Monitor('app.appForeground')`）；
   `keepDrafts` 按 `question:`/`view:` 前缀清理（同 RN effect）。
10. **已知近似**：浏览器 hold 的「有交接」判定用 `callId.length > 0`（RN `callId !==
    undefined`；鸿蒙 `callId` 是 `''` 哨兵，空串按无交处理，避免误报）。

### D-076：T054 文案核对（按 RN i18n 的**实际渲染值**回扫本轮新增串）

1. **核对方法**：不读 `i18n.ts` 的 `MOBILE_ZH` 字面量，而是用 Node 24
   `--experimental-strip-types` 直接 `import` RN `mobile/src/ui/i18n.ts` 并
   `setLang('zh')` 后逐键取值 —— RN 的查找顺序是「`MOBILE_SENSE` 命中 → `MOBILE_ZH`，
   否则 desktop `ZH`，再否则 `MOBILE_ZH`」，**desktop 词典通常覆盖同名移动端条目**
   （例：`Phone app` 渲染成「手机 App」而非 i18n.ts 里写的「手机应用」；`Question`
   渲染成「追问」而非「提问」）。只读源码字面量会把「被覆盖的移动端条目」当成真值。
2. **修正清单（11 处页面文案）**：
   - `pages/settings/AccountPage.ets`：`账号` → `账户`（t('Account')）。
   - `pages/AppUpdatePage.ets`：`手机应用`→`手机 App`；`状态`→`运行状态`（t('Status')）；
     `已是最新`→`已是最新版本`；`{v} 可用（size）`→`有新版本 {v}`；`更新检查失败`→
     `更新失败`；小节 `更新内容`→`新内容`（t('What is new')）；`更新偏好`→`偏好设置`；
     `重置`→`恢复默认`；`立即检查`→`重新检查`；`打开发行页`→`打开发布页`；
     `本版本的发行说明`→`发布说明`（t('Release notes')）。
   - `pages/settings/AboutPage.ets`：`手机应用`→`手机 App`；`发行说明`→`发布说明`；
     小节 `许可与项目`→`许可`（t('Licenses')）；`项目主页`→`仓库`（t('Repository')）。
   - `view/ReleaseNotesSheet.ets`：标题 `v{v} 的新变化`→`v{v} 更新内容`
     （t("What's new in v{version}")）；空态 `这个版本还没有发行说明。`→
     `当前版本暂无更新说明。`；回退标题 `发行说明`→`发布说明`。
   - `pages/NeedsYouPage.ets`：页头 `需要你`→`收件箱`（RN NeedsSheet `t('Inbox')`）；
     空态去掉「还没拿到电脑端的状态」分支，统一 `没有等你处理的事`（RN 不区分在线态）。
   - `data/Pending.ets`：分段 `建议`→`Bot 的建议`（t('Suggestions')）；`inboxTagText`
     由「只译 Approval/Question」改为完整真值表（Approval→审批、Question→追问、
     Form→表单、Secret→密钥、Connector→连接器、Email→邮件、Computer→电脑、
     Hand-off→交接、Goal→目标、Stopped→已终止、No model→未选模型、Paused→已暂停、
     Proposal→提议、Alert→提醒）—— 纠正 D-075 第 7 点「其余回退英文键」的错误结论。
   - `resources/base/element/string.json`：Pair 错误横幅 7 条按 RN zh 重写
     （error_rejected / error_host_offline / error_server_unreachable / error_offline /
     status_update_required / error_invalid_format / error_generic）。
3. **不改的项（RN 原文就不是 zh 词条）**：`FileApi.uploadLegacy` 的超限错误是 RN
   `upload.ts:215` 的裸英文 `Update DS Bot on the computer to send files larger than
   2.8 MB`（不经 `t()`），鸿蒙保持英文 1:1；FilePick 的「20 个文件」与 ChatItems 的
   「文件太大，无法预览」「在电脑上查看」等均与 RN zh 一致。
4. **对既有差异条的更正**：D-074 第 6 点称 Release Notes 五条 zh 词条缺失、回退英文 ——
   实为 desktop 词典已收录（`What's new in v{version}`→「v{version} 更新内容」等），
   按真值改成中文，本条目取代该结论；D-075 第 7 点的标签译文更正见上。

### D-077：T055 图标与标记跟随（icons.tsx v0.4.12 增量）

1. **marks.tsx 本版无图形变更**：v0.4.7→v0.4.12 的 diff 只是 `client/*` → `shared/*`
   的 import 路径（`characters/inks/mark-states`），`Mark/Avatar/RoomAvatar` 的绘制代码
   逐字未变 → 鸿蒙侧无需跟随。（既有的「头像角标（?/工作点/主 Bot 星）」在鸿蒙
   `view/Avatar.ets` 里尚未实现，属更早批次的存量缺口，不在本轮 delta 内，另记风险。）
2. **新建 `view/Icons.ets`**：ArkUI `Shape + Path` 照搬 RN path 数据（`viewPort` 缩放，
   描边宽按 `strokeWidth × size / viewBox` 折算）—— `IconInbox`（托盘）、`IconFile`、
   `IconClose`、`IconPin`（置顶图钉，45°）、`IconGoogle`（四色）、`IconGitHub`、
   `IconZhihu`、`CloudProviderIcon`（provider 分派，暗色知乎蓝 `#5b9cff`）。
3. **落点**：
   - `view/DrawerContent.ets`：头部按 v0.4.12 增加「收件箱」圆钮（`IconInbox` + 计数徽标
     `formatInboxBadge`，`accessibilityText` 用「收件箱，N 件等你处理」），删除旧的
     「需要你」文字行（RN v0.4.12 已收进圆钮）。
   - `pages/NeedsYouPage.ets`：空态图标由系统 `doc_text` 换成 `IconInbox`（RN `InboxIcon` 22）。
   - `pages/settings/AccountPage.ets` / `pages/PairPage.ets`：provider 药丸加
     `CloudProviderIcon`（16 / 15）+ 8 / 6 间距 —— 取代 D-061 第 2 点与 D-068 第 5 点①
     「无品牌图标、纯文字」的临时取舍。
   - `view/Composer.ets`：文件条图标换 `IconFile`；图片/文件移除钮的 `Text('×')` 换
     `IconClose`（RN `CloseIcon` 10）。
   - `view/ReleaseNotesSheet.ets`、`view/DeepViewCard.ets`：关闭钮 `Text('×')` 换
     `IconClose`（18 / 16，RN `CloseIcon`）。
   - `view/SidebarList.ets`：置顶标记 `Text('📌')`（emoji）换 `IconPin`（RN `PinMarkIcon` 12）。
4. **不建 `ImageIcon`**：RN 只在 **iOS** 的 composer 内联附件菜单用它；android 走
   `Alert.alert`、鸿蒙走 ActionSheet，均不带图标 → 无调用点，不引入死组件。
5. **未新增的图标**：RN 没有「更新通道」专用图标（AppUpdate 页只有文字/状态色）；
   扫码入口在 RN 是相机实时预览（无图标），鸿蒙系统扫码页由框架绘制 → 不臆造图标。

### D-078：ArkTS `url.URL` 的两处语义坑（T058~T060 验证期对拍暴露）

对拍用例在设备上暴露了与 WHATWG URL 的语义分叉，均导致 Cloud 登录 / Relay JWT 关键链路
fail-closed 误判，已按平台实际行为修正实现（`data/CloudAuth.ets`）：

1. **`URL.origin` 只读且在解析期定型**：改 `protocol` setter 后再读 `origin` 拿不到新值
   （仍是解析时的 origin）。RN 侧依赖 `new URL(u); u.protocol='https:'; u.origin` 得到
   `https://host`（wss→https 归一），ArkTS 下该结果丢失 → 自托管 relay 的同源判定与
   `trustedRelays` 校验全部失败，`resolveRelayTokenIssuer` 跨域自托管永远解析不出 issuer。
   **修法**：不使用 `parsed.origin`，按 `scheme + '//' + parsed.host` 手工拼装。
2. **`URLParams.get()` 缺键不返回 `null`**：类型声明是 `string | null`，实测缺键返回空串
   或 `undefined`，直接 `!== null` 判断会把「没有 code/error 参数」的回调误判为合法授权回调。
   **修法**：统一 `nonEmptyParam()` 把缺键 / 空串收口为 `null`，对齐 RN 的 `!value` 语义。

> 验证结果：修正后 ohosTest 单测 **118/118 全绿**（此前 6 条失败：4 条属上述实现缺陷，
> 2 条属用例自身写法缺陷——串行 await 冒充并发、fire-and-forget 落盘后过早断言）。
> 横向提示：后续任何 `@kit.*` URL 处理代码都应按「不信任 origin 派生值、参数取值先归一」
> 两条不变式写。

### D-079：多主题默认色板取消灰度，全面对齐 RN deepseek（D-072 第 5 点关闭）

**背景**：D-072 当初为规避「默认切 deepseek 的全 UI 视觉回归」，在 `AppState.colors()` 留了灰度：
只有电脑端显式设了主题名 / accent / 自带主题才走新引擎，否则沿用旧明暗板。这与 RN 不符 ——
RN `palette(dark, prefs?)` 里 `themes[prefs?.theme ?? ''] ?? themes.deepseek`，**无 prefs 时默认就是
deepseek**。按「1:1 复刻」方针本轮取消灰度。

**改动**（`common/AppState.ets`）：

1. `colors()` 无条件走 `themedPalette(dark, teamTheme, teamAccent, teamThemes)`；空主题名在
   `themedPalette` 内部回退 `deepseek`，与 RN 的 `?? themes.deepseek` 同义。
2. 删除 `@Trace teamThemeReady` 灰度开关；`setTeamTheme` 仍写 `teamTheme/teamAccent/teamThemes`
   并 bump `teamThemesRev`（`@Trace`，驱动 UI 重渲染）。
3. **新增 palette 缓存**：`colors()` 在 `build()` 里调用极频繁，而 `themedPalette()` 每次要
   `resolveThemes()` 重建主题表。按 `明暗|主题名|accent|rev` 组 key 缓存同一 `Palette` 实例，
   key 不变直接返回（已确认全工程无 `colors().字段 =` 式改写，缓存安全）。

**验证**：

- 数值对拍：Node 直跑 RN `shared/theme-palette.js` 的 `derivePaletteTokens(BUILT_IN_THEMES.deepseek
  .light/.dark)`，与鸿蒙 `ThemePalette.ets` 的 deepseek 常量逐项一致 —— light `main #fcfcfc` /
  `bubble #eeeeee` / `user #070707` / `accent #4d6bfe` / `card #ffffff` / `sidebar #f7f7f7`，
  dark `main #141414` / `card #1f1f1f` / `sidebar #1b1b1b` / `bubble #262626` / `ink #f2f2f2`，
  `line/line2/tagBg` 的 rgba 也同值。
- 真机：clean 构建 BUILD SUCCESSFUL → 部署 Smoke PASS → 截图分析（浅色底、我方气泡深色
  `#070707`、发送钮 `#4d6bfe`、无白屏/无低对比度区域）。
- ohosTest 118/118 全绿（`colors()` 改动不影响对拍用例——用例都直接断言纯函数）。

**残留风险**：主题影响面广（每个屏的色值都来自 `colors()`），本轮只做了首页/会话页截图走查；
若后续发现某页用旧明暗板硬编码色，按「改用 `app.colors().xxx`」逐个收敛（这类硬编码不属 delta）。

### D-080：头像状态角标与侧栏群行等待点接线（D-077 存量缺口关闭）

1. **依据**：RN `ui/marks.tsx:103-131` Avatar 的 badge 段、`ui/badge.ts:badgeOf`、
   `ui/icons.tsx:83-91` MainStarIcon、`ds-bot/src/shared/mark-states.js:avatarBadge`、
   `screens/TeamList.tsx:110/143/177-182` 与 `team/mark-state.ts:73-108`。
2. **`view/Avatar.ets`**：新增 `state / working / waiting / main / badge / ring / live`
   （默认 `badge=true`、`avatarSize` 默认改 44 对齐 RN）。三种角标 1:1：
   - `alert`：外径 `dot+4`（dot=`round(size*0.27)`）ring 底、右下 -2；内芯 `dot`
     蓝 `#4d6bfe` + 白「?」（fontSize `dot*0.66`、Bold）；
   - `working`：外径 `dot+4` ring 底、右下 0；内芯 `dot*0.67` 绿 `#00c972`；
   - `main`：星 = `round(min(22,max(14,size*0.36)))`，`star+3` 容器右下 -2，
     描边用 ring 色。`badge=false` 三种全不画。
   - `live` 仅保留接口：avatar/LiveMark 动画引擎仍未移植，绘制保持静态角色图。
3. **`view/Icons.ets`**：补 `MainStarIcon`（RN MAIN_STAR path；先画 ring 色
   fill+stroke 2.6/20、再画实心星 `#ff9800`）与 `IconMore`（图表「…」菜单钮）。
4. **`data/WorkMarks.ets`**：移植 `badgeOf`（state/waiting/working → effective；
   admin 在手机上折成「无」）与 `botMarkState`（approvals/computerAsks/secrets/
   connectors/mail/questions/views/handoff/后台任务/失败/activity/未读回复；
   `roomId`/`lastAt` 等用本仓哨兵语义判定）——侧栏/详情/胶囊共用。
5. **调用点**（按 RN 实际传参，不臆造）：
   - `SidebarList` Main 磁贴：`state=botMarkState(team, main, {replied})`、`main`、
     `ring=p.sidebar`、`live`；Bot 行：`state` + `main=mains.has(id)`；
   - `ChatPage` 头部胶囊：`state=botMarkState`、`badge=false`、`ring=card`、`live`；
   - `BotDetailsPage` 头像：`state=botMarkState`、`badge=false`、`live`；
   - `ActionRow`：`state` + `badge=false`（RN 同款）。
   - **`DrawerContent` 头部无头像**：RN `ShellB.tsx:98-119` 抽屉头只有产品名/搜索/
     收件箱/新建四件，没有 Avatar；Main Bot 头像在 `SidebarList` 磁贴（已接）。
     故本文件不添加头像，避免臆造。
6. **侧栏群行等待点**（`SidebarList.roomAvatarCell`）：`roomHasPending(team, room)`
   → 18×18 圆、右下 -2、3px 卡片色描边、12px accent 底 + 白「?」9/600（lineHeight 11）；
   否则 `work.rooms[room.id].length>0` → 8px `#00c972` 绿点。数据来自 `@Trace`
   `store.team`，会话切换/轮询刷新即重算。
7. **顺带修正**：侧栏未读判定由旧的 `lastBotAt>=lastAt` 简化式改为 RN 的
   `team/seen.ts:isUnread`（hostDeviceId + seenAt + 当前会话豁免）。
8. **验证**：`arkts_check` 0 error；`FollowupParity` 对拍 badgeOf 16+48 向量、
   avatarBadge admin 48 向量（期望值 Node 直跑 RN badge.ts / mark-states.js 生成）。

### D-081：Markdown 内嵌图片点按 → 全屏查看 + PhotoActions（D-071 第 2 项关闭）

1. **依据**：RN `screens/chat/markdown.tsx:361-512`（MarkdownImage 的 lightbox +
   `PhotoActions`）与 `chat/photo-actions.tsx:12-68`。
2. **`view/Markdown.ets:MdImage`**：图片加 `onClick → bindContentCover(ALPHA)` 全屏
   查看；底部动作条复用 `services/ImageSave.ets` 的 `saveImageToGallery`/`shareImage`/
   `photoUnavailable`/`saveFailure`/`canSaveToGallery`（与 ChatItems 的
   ChatPhotoViewer 同一套服务与文案，未重复实现保存/分享管线）。
3. **Photo 来源**：`data:` URI（含 `markdown-image` 取回后重新编码的预览图）→
   `photoFromDataUri`；http(s) 远端 → RN 的 `external` 分支（只显示
   「来自链接的图片不能保存或分享」，不出按钮）；`problem`（格式不支持）时同 RN
   只显示问题、不出按钮。
4. **平台映射**：RN 保存走 MediaStore；鸿蒙用安全控件 `SaveButton`
   （`SaveDescription.SAVE_TO_GALLERY`）授权窗口内调 `MediaAssetChangeRequest`；
   「正在保存…」放在说明行（系统按钮文案不可改）。分享走系统分享面板。
5. **已知差异**：RN lightbox 打开时会按需拉原图（`preview:false`）；本端 Markdown
   图片仍沿用既有 `markdown-image` 单档（ImageCache 的完整 `fetchMarkdownImage`
   接入是 C-18 之外的独立收口，不在本次 PhotoActions 范围）。已记入残留。
6. **验证**：`arkts_check` 0 error；构建通过。

### D-082：Deep View 图表补齐（scatter / pinned / 「…」菜单，D-071 第 3 项关闭）

1. **依据**：RN `chat/view.tsx:231-248`（chart 节点，scatter 分支）、`569-647`
   （Chart 的 pinned / legend 隐藏 / 「…」菜单 / CSV）、`view.tsx:20` SERIES。
2. **scatter**：RN 不画散点图 —— 把 `data` 前 20 行按 `[colorKey?, xKey, yKey]`
   画成表格（缺省 `x`/`y`，单元格 `String(row?.[k] ?? '')`），下方 caption。
   鸿蒙 `BlueprintChart.scatterView` 1:1 落地（表头底色/描边/20 行截断）。
3. **pinned**：点画布任意列（透明触点条）固定/取消该列；柱/横条/环形按
   `pinned===-1 || pinned===i ? 1 : 0.25` 淡化其余，类别标签固定项用 ink 色；
   固定时下方出 `类别: 系列 值单位 · …`（donut 只出 `类别 值单位`）。
   折线/面积同 RN：只出读数、不淡化。
4. **「…」菜单**：图表右下 `IconMore` 展开 inline 菜单（非 modal，聊天行内可点）：
   `View as table`（RN zh 缺词条，显示英文）与 `复制为 CSV`（pasteboard）；
   表格视图下方 `View as chart` 返回。CSV 拼接与 RN
   `[columns.join(','), ...rows.map(r=>r.join(','))].join('\n')` 一致。
5. **kind 映射**：`sparkline→line`、`histogram/waterfall→bar`（RN view.tsx:246）。
6. **未做**：deep-view fence（markdown 里的 DSL 卡片）仍依赖不可得的编译产物，
   维持 D-071 记录，不硬造。
7. **验证**：`arkts_check` 0 error；构建通过（图表为 Canvas + 组件，无纯函数对拍）。

### D-083：Deep View 卡片输入/选择草稿持久化（D-071 第 4 项关闭）

1. **依据**：RN `chat/view.tsx:62-65`（`view:${sessionId}:${identity}` +
   `usePersistentState(collectInputs)`）、`477-520`（Options `/picked` `/custom`）、
   `522-535`（Form `/form`）、`91/101`（提交/关闭后 `clearDrafts`）。
2. **`data/DraftState.ets`**：新增 `draftKeyOf(kind, sessionId, identity)`；
   identity 为空 → `''`（RN `key === undefined`，不共享草稿）。
3. **`view/ShownView.ets`**：
   - `ViewInputs` 加 `onChange` 回调，`set/setList` 后写穿；
   - `ViewCtx` 携带 `drafts` 与 `draftKey`；卡片 `rebuildScope` 先读回
     `draftKey` 下的 `inputs`（数字/布尔/字符串/数组），并把 `onChange` 接到
     `drafts.set(draftKey, inputs.toRecord())`；
   - `BlueprintOptions` 读写 `${key}/picked`、`${key}/custom`；
     `BlueprintForm` 读写 `${key}/form`；`BlueprintChoice` 经 `inputs` 自动覆盖；
   - `view-reply` / `dismiss-view` 成功后 `clearDrafts(drafts, draftKey)`
     （clearDrafts 会同时清 `/picked` `/custom` `/form`）。
4. **接线**：`ChatPage`/`NeedsYouPage` 既有 `drafts` Map 下发到 PendingTailCard、
   NeedsYou 卡体与 ChatBubble（新增 `@Param drafts`），全链路写同一份 store；
   离开会话/掉线/退后台仍由既有 wipe/keepDrafts 负责。
5. **验证**：`FollowupParity` 对拍 `draftKeyOf` 4 向量 + clearDrafts/keepDrafts
   5 场景（期望值 Node 直跑 RN draft-state.ts 纯函数段生成）；`arkts_check` 0 error。

### D-084（Deep View DSL 编译器移植 + markdown fence 闭环，D-071 最后一项关闭）

1. **依据**：RN `ds-bot/src/deep-view/`（v0.4.12）mobile 闭包 —— `core-lite.js` 门面、
   `lang/{tokens,lexer,ast,expressions,statements,parser,lower,formula-print}`、
   `core/{registry,formula,views}`；`fence-languages.js`；
   `mobile/src/screens/chat/markdown.tsx:32-47,143-171` 的 fence 分支。
2. **落点**（`entry/src/main/ets/deepview/`，13 文件 ~8100 行 ArkTS）：`DvTypes`、`index`（门面）、
   `lang/{Tokens,Lexer,Ast,Expressions,Statements,Parser,FormulaPrint,Lower}`、
   `core/{Registry,Formula,Views}`。对外 API 与 RN 同名：`compileDeepUiLang(source, strict?)`、
   `checkShownView(title, view)`、`isDeepViewFenceLanguage`、`isDeepViewHtmlFenceLanguage`；
   另加 `compileDeepViewFence(raw)`（RN `compileMobileDeepViewFence` 的直译）与
   `normalizeView` / `validateView` / `parseDeepUiLang`。
3. **ArkTS 适配手法**：① JS 松散对象 → 具名类 + 判别字段（`AstNode.k`、`Formula.FNode.type`、
   `Compiled.state`）；② 「任意 JSON」→ `Object | null`，容器 `Record<string, Object | null>` /
   `(Object|null)[]`（strict 下 `Object` 不含 null，必须显式并集）；③ 禁 `delete` → `withoutKey`
   重建；④ 禁 spread → 显式拷贝；⑤ 闭包工厂（`createStreamParser`、递归下降）→ 类方法与字段；
   ⑥ `Object.hasOwn` → 自有键检查 `hasOwnKey`（**坑**：`rec['__proto__'] !== undefined` 会命中
   继承的原型访问器，导致归一化整段被跳过）；⑦ `Object.entries/fromEntries` → `Object.keys` +
   显式键循环；⑧ 正则非捕获组在 ArkTS 行为不稳 → `isDeepViewFenceLanguage` 手写等价扫描
   （已用谓词对拍验证）。
4. **未移植（与理由）**：`core/views.js` 的 **dagre 分支**（core-lite 不装 dagre，RN 同场景恒走
   内置 rank 排布；内置排布已 1:1 移植，flow 自动 x/y 与 RN 对拍一致）；`createStreamParser.stepStreaming`
   与 `compileDeepUiLang` 的 owner 级增量缓存（整段解析结果等价，仅少增量优化）；`merge.js`
   （patch/withTitleStatement 属写回路径，fence 不需要）、`reply.js` / `tool-schema.js` /
   `answer-text.js` / `legacy.js` / `im-format.js` / `copy.js` / `styles.js` / `react/*`
   （渲染器/导出/摘要与答复文案，鸿蒙 `ShownView.ets` 已自实现渲染与提交）；
   `viewSummary` / `inputsSummary` / `answersSummary` / `validateViewAnswer` 同属答复摘要闭包，
   当前无调用点；`view-keys.js` / `option-keys.js` 是 React hook/i18n 表，不适用。
5. **markdown 接线**（`view/Markdown.ets`）：`deepui-html` → 「在电脑上查看」（RN
   `t('Open it on the computer')` 的 zh 实际值）；`deep-view` 系列 → `compileDeepViewFence`，
   **仅 strict `complete`（或合法 JSON 载荷）**才渲染 `DeepViewCard(variant:'unframed')` +
   `ShownViewCard(bare, readOnly)`（对应 RN `ViewCard readOnly displayOnly unframed`）；
   `invalid`/`partial`/空内容一律退回普通代码块 —— 与 RN `markdown.tsx` 实际分支一致，
   RN 没有单独的 partial/错误块，故不臆造。
6. **对拍**：`tools/parity/gen-deepview-parity.mjs` 在 Node 24 直跑 RN `core-lite.js` +
   `fence-languages.js` → `tools/parity/deepview-parity.json`（唯一来源）+ 机械生成
   `DeepViewParityData.ets`；`DeepViewParity.test.ets`（注册于 `List.test.ets`）比对
   `state/title/error/JSON.stringify(shown)/interactive/JSON.stringify(skeletons)` 与 fence
   谓词+编译结果。覆盖 **36** 条 DSL（简单/表格/图表/scatter/choice 单多选/form/steps/tabs/
   公式/let/三元/非法/截断 strict 与非 strict/未知组件/自引用/重复 id/tone 别名/progress/sources/
   image/flow/math/map/options/confirm/submit/html/校验失败）+ **9** 条 fence（DSL/标题/非法/空/
   JSON 载荷/裸视图/坏 JSON/html/其他语言）。**deep-view 两套全绿**；全量 125 run 中 3 Fail 为
   存量 `FollowupParity`（D-080 批次未提交改动，与本批次无关，已核实）。
7. **已知偏差**：① `Compiled` 用单类承载 RN 多形状返回；`title` 语义统一为 `shown.title`
   （有展示）/ `lowered.title`（partial 无展示）/ `''`；② ArkTS 无「显式 undefined 键」语义，
   lower/normalize 从不写 undefined，`hasKey` 用 `!== undefined` 近似 `Object.hasOwn`；
   ③ JSON 键序由插入顺序保持，对拍按整串比对已通过。
8. **验证**：`arkts_check` 全工程 0 error；`devecocli build` 与
   `devecocli build --modules entry@ohosTest` 均 BUILD SUCCESSFUL。

### D-085：版本号跟「手机 App 实际构建点」，不是仓库 tag（0.4.12 → 0.4.11 校正）

**现象**：本轮同步把基线定为 tag `v0.4.12`，`AppScope/app.json5` 曾写 `0.4.12 / 401299`；
但上游 v0.4.13 发布页的下载表写着
`Android (phone app / 手机 App) — DS-Bot-0.4.11-android.apk *(unchanged since v0.4.11 / 同 v0.4.11)*`。

**根因**（读上游 `.github/workflows/release.yml` 的 `Decide Android APK build scope` +
`app/scripts/release-notes.mjs` 的 `externalPackages` 分支得到）：

1. 发布流程**只在手机相关路径有变更时才重打 APK**。判别式（release.yml 第 213 行）只看
   `mobile/`、`link/`、`.github/gradle/`、`ds-bot/src/shared/`、`ds-bot/src/deep-view/(core|lang)/`、
   deep-view 门面若干文件、`ds-bot/src/client/` 的指定模块；
   并**显式排除** `ds-bot/src/shared/release-notes(-generated\.js|\.json)`（每次发版必变，不能算手机变更）。
2. 未命中 → `build_android=false`，发布页复用上一个带 APK 的版本并在表格里标
   `*(unchanged since vX / 同 vX)*`（`release-notes.mjs` 的 `downloadBlock` 分支）。
3. 实测：`git diff --shortstat v0.4.11 v0.4.12 -- mobile` = **0 文件**；`v0.4.11..v0.4.12` 唯一命中判别式
   路径的是被排除的 release-notes 元数据；`v0.4.12..v0.4.13`（46 提交 / 60 文件）**mobile 同样 0 变更**
   （全是 ds-bot 桌面/host 侧修复）。
4. `mobile/app.config.js` 的版本号来自 `ds-bot/package.json`，因此**APK 在 v0.4.11 那一刻构建**，
   包里就是 `versionName 0.4.11` / `versionCode ((0*1000+4)*1000+11)*100+99 = 401199`。
   v0.4.12 / v0.4.13 两个桌面版本都没有重打手机包。

**结论**：线上手机 App 的版本号是 **0.4.11 / 401199**；`v0.4.12`、`v0.4.13` 是**桌面端版本号**，
手机端二进制自 v0.4.11 起未变。我们复刻的 `mobile/` + `link/` 代码与这个 APK 完全一致
（v0.4.7→v0.4.11 的 mobile 增量已全部落地），差的只是标签。

**处置**：`AppScope/app.json5` 改为 `versionName 0.4.11` / `versionCode 401199` / `buildVersion 0.4.11`，
并在文件注释与 §1 水位里写明「跟随实际构建点」的口径。基线 commit/tag 仍记 `f45bf59c9 / v0.4.12`
（那是我们对照的源码快照），两者不冲突：**源码基线看 tag，版本号看 APK 构建点**。

**后续动作**：上游若在某个版本真正重打了 APK（发布页不再出现 `unchanged since`），
鸿蒙侧版本号要跟到那个 APK 的版本；判别方法就是看发布页下载表那一行的标注。
### D-086：设置页分段控件样式修复（轨道不可见的根因：rgba alpha 缺前导 0）

**现象**：设置 → 外观 / 语言 / 回车发送，鸿蒙侧**只有三行文字**，RN 的浅灰轨道 + 白色选中胶囊完全没有。

**根因**（两层）：

1. **颜色字符串无效**：`derivePaletteTokens` 里 `hover` / `active` 是从 RN 源码**逐字照抄**的字面量
   `'rgba(119,119,119,.09)'`（RN 接受省略前导 0）。ArkUI 的颜色解析不接受这种写法，静默回落成透明 ——
   轨道背景 `bg(hover)` 直接消失；同时 `line/line2/tagBg` 走的是 `rgba()` 函数（生成 `0.08` 这类规范格式），
   所以分割线还看得见，只有 hover/active 失效。**修法**：改走 `rgba('#777777', 0.09)` 等规范格式。
2. **分段控件尺寸与 RN 不一致**：原来是 `fontSize(caption=12)` + `padding 6` + `radius 8/10` 混用、无阴影。

**对齐 RN `screens/settings-primitives.tsx:SettingsChoice`**（`view/MgmtUI.ets:MgmtSegmented`）：

| 项 | RN | 鸿蒙（改后） |
|---|---|---|
| 轨道 | `padding 2` / `radius.row=10` / `bg hover` | 同 |
| 挡位 | `flex 1` / `minHeight 34` / `paddingV 5` / `paddingH 6` / `radius.input=8` | `.height(34)` / `padding{6}` / `Radius.sm` |
| 选中 | `bg card` + `shadow(1)`（y2 / blur8 / 6% 黑） | `.shadow({radius:8, color:'rgba(0,0,0,0.06)', offsetY:2})` |
| 文字 | `type.small` 13/18，选中 `ink` + 600，未选 `ink2` + 400 | `FontSize.small`(新增 13) / `lineHeight(18)` / `fontWeight(600/400)` |
| 块级 | `paddingH 16` / `paddingV 12` / label↔轨道 8 | `SettingsSegmented` 外层补齐（轨道自带上下 8，故上 12 下 4） |

**顺带修的文案**（按 RN `i18n.ts` 实际渲染值）：`回车发送` → **`回车发送消息`**（`t('Enter sends message')`）；
通知摘要 `开` → **`开启`**（`t('On')`），并接入系统权限：未开启或权限被拒（`PERM_DENIED`）→ **`关`**。

**已知差异**：RN android 分支还有 `bgMode` 两档（`instant`→实时保活 / `periodic`→定时同步），
属 Android 后台服务语义；鸿蒙端不做后台同步（D-003），故不显示这两档，统一落「开启」。
所以同一台设备上，RN 与鸿蒙的「通知」右侧文案可能分别是「定时同步」与「开启」——属既定偏离。

**验证**：真机截图 vs 安卓参考图逐项比对，分段控件零差异；`arkts_check` 0 error、build 成功。
### D-087：ArkUI `Path` 三连坑 —— 收件箱图标变成小色块（D-080/D-082 图标修复）

**现象**：抽屉头部「收件箱」圆钮与「收件箱」空态里的托盘图标，显示成**一个几 vp 的深色实心小块**。

**根因**（三条，逐条实测确认）：

1. **`Path.commands` 的坐标单位是 px，不是 vp**（最容易踩）。直接照抄 RN 的 viewBox 数字，
   20 单位的路径在 3.5 密度屏上只有约 4.6vp —— 看上去就是个色点。必须按
   `vp2px(目标尺寸) / viewBox` 缩放指令。
2. **`Shape().viewPort()` 对没有显式尺寸的 `Path` 不生效**：原先的实现（`Shape` + `viewPort`
   + 无尺寸 `Path`）完全不缩放，试着给 `Path` 补 `width/height` 也无效。已彻底放弃 viewPort。
3. **`Path` 默认带黑色填充与黑色描边**：描边图标因此退化成实心块；实心图标（Google/GitHub/图钉/主 Bot 星）
   又会多出一圈 1px 黑边。必须显式 `.fill(Color.Transparent)` / `.fill(color)` + `.strokeWidth(0)`。

**修法**（`view/Icons.ets` 重写）：

- 新增 `scalePathCommands(cmds, k)`：把 viewBox 指令按 k 搬到 px（`A` 命令的 `rot`/两个 flag 不缩放）；
- 新增两个内部组件 `StrokeIcon` / `FillIcon` 收口「缩放 + 填充/描边」；
- 多子路径合并成**同一条** `commands`（否则各自按外接框居中会错位）；多色徽标（Google 四块）
  与「描边 + 实心」组合（主 Bot 星）用 `Stack` 重叠，**不能用 `Column`**（会竖排）；
- 主 Bot 星改为 RN 的**单条 path**：`fill` 橙 + `stroke` ring 色（2.6@20、round join），
  拆成两条 path 会因填充关不掉而多出黑边。

**验证**（模拟器截图逐项核对）：抽屉收件箱 🗂 正常、空态托盘正常、主 Bot 星白描边 + 橙星正常、
Google 四色徽标无黑边、GitHub 图标正常。`arkts_check` 130 文件 0 error、构建与 `aa test` 125/125 全绿。

> 横向提示：**任何从 RN `react-native-svg` 搬来的图标**都按本条目三条坑处理，
> 不要再走 `Shape + viewPort` 的写法（本项目 `view/CharacterMark.ets` 等自绘 Canvas 不受影响）。

### D-088：实况窗（Live View Kit）承载「灵动岛 / Live Activity」的映射与缺口

**背景**：v0.4.14 上游把锁屏实况抽象成纯状态语义（`team/live-activity.ts`：四态 / settle 15s /
单实况 / steps / 等待分组），平台原生实现分三套（iOS ActivityKit、Android 16 Live Updates、小米 Focus）。
鸿蒙用 **Live View Kit 的本地实况窗**（`liveViewManager`，`SystemCapability.LiveView.LiveViewService`）承载。

**映射（已实现，T010~T013）**：

| 上游字段 | 鸿蒙落点 | 说明 |
|---|---|---|
| `kind` 四态 | `LiveView` 卡片标题 + 胶囊文案 | running/waiting/done/failed 的 chip 取上游 zh 实际渲染值 |
| `title` / `text` / `publicText` | `PrimaryData.title` / `content[0].text` | 预览关闭时只出 `publicText`（不泄露会话内容） |
| `chip` / `accentHex` | `TextCapsule.title` / `backgroundColor` | 颜色转 `#AARRGGBB`（系统要求 alpha） |
| `deepLink` | `PrimaryData.clickAction`（WantAgent → EntryAbility，uri=`dsbot://open?...`） | 创建时 clickAction 必填，拿不到就静默不出实况 |
| `badgeCount` / `waitGroups` / `stage` / `steps` | 保留在 `LivePayload`，**暂不呈现** | 系统模板没有等价「步进条 / 多格统计」，只做文字摘要 |
| `character` / `avatarColor` | 保留在模型，**暂不呈现** | Live View Kit 图标只能取 rawfile/应用 icon，不能按会话动态换剪影 |
| settle 15s | `keepTime=15` + `BackgroundPolicy.armSettleTimer` | 到点 `stopLiveView` |

**平台差异（登记，不当作 bug）**：

1. **创建只能在前台**：系统要求应用在前台产生服务合约才能 `startLiveView`；退后台后只能
   `updateLiveView`。因此「用户一开始就在后台、Bot 才开跑」不会新建实况（与上游 iOS 的
   `ActivityKit` 也要求前台启动一致）。
2. **场景权益**：`LiveView.event` 取 `PROGRESS`（进度类）。正式上架前需按华为「实况窗权益说明」
   申请对应场景权益；未获权益时 `startLiveView` 返回错误 → 已按 D1 静默降级，不影响主流程。
3. **文字头像/角标**：系统模板不支持动态角色剪影与多格角标，按上表只保留在模型里。
4. **语言**：`workPhrase`（`data/WorkMarks.ets`）按既有口径固定 zh（D-076）；`LiveActivity` 的
   标题/阶段/等待分组有 zh/en 两套，但步骤短语在 en 下仍是 zh。属既定偏离，待 `common/I18n` 统一。
5. **头像墨色**：上游用 `lookOf(bot).color`（含渐变取中停靠点）；鸿蒙只接受 `Bot.color` 的 6 位 hex，
   非 hex 时不出 `avatarColor`（呈现层回退）。避免为了一个不呈现的字段引入整套 ink 计算。

**验证**：`tools/parity/gen-live-activity-parity.mjs` 直跑上游 16 场景；`LiveActivityParity.test.ets`
逐字段对拍；`arkts_check` 0 error；`devecocli build` 与 `devecocli build --modules entry@ohosTest` 均 BUILD SUCCESSFUL。
真机实况展示（锁屏四态、15s 消失）列入 `07-device-checklist-v0.4.14.md`（T052）。

### D-089：`literalSpans` 只移植「选择器相关」的代码/围栏/链接规则
**背景**：上游 `shared/mentions.js` 的 `literalSpans` 是给 host 路由 + 手机气泡共用的完整
CommonMark 扫描器（含引用标签 `references`、反引号 run 索引、围栏列表/引用前缀）。手机
`composer-picker.ts` 只用它判断「光标是否落在代码/围栏/Markdown 链接里」。
**实现**：`data/ComposerPicker.ets` 移植了围栏（含 `>`/列表前缀）、行内代码（同长度反引号匹配）、
`[...](...)` / `[...][ref]` 链接、转义跳过；**不移植** `referenceSpans`（composer 不传 references）
与反引号 run 索引优化（改为线性查找，输入为单行输入框文本，规模可忽略）。
**影响**：`activeComposerTrigger` / `applyMentionInsert` 在代码/围栏/链接内的行为与上游一致；
引用标签不在输入框路径上，无差异。若后续在气泡渲染复用它，需要补 `referenceSpans`。

### D-090：`/side` 提交在鸿蒙端即时清空输入框，不等异步建旁聊
**背景**：上游 `composer.tsx:544-567` 先 `acquireSideSubmitLock`，`await onSlashAction` 成功后
用 `reconcileSubmittedSlashDraft` 只在「内容未被改动」时清空；失败保留草稿。
**实现**：ArkTS 的 `@Event onSlashAction` 是同步回调，`ChatPage.runSideQuestion` 异步执行
`side-ask`；`Composer.submit()` 在本地指令（含 `/side`）命中时立即清空输入框，
`reconcileSubmittedSlashDraft` 仍以纯函数形式提供（T019 对拍覆盖），但当前 UI 路径未接
「失败回填草稿」。失败通过 `ChatPage.fileError` 显示，草稿已清空。
**影响**：提交成功体验与上游一致（清空 + 自动开侧栏）；`/side` 网络失败时需要用户重输。
待 US7（草稿版本/侧边发送）接入草稿存储后，改为「成功才清、未改动才清」的完整流程。

### D-091：同步代际用纯模型承载，写失败不做本地乐观回滚
**背景**：上游 `link.ts` 在 `call()` 里对 `OPTIMISTIC` 端点先 `optimistic(prev, …)` 显示猜测，
失败时回滚到 `confirmed` 并 `requireFull()`。鸿蒙端各管理动作目前都是「等 host 回包再刷新」，
没有本地乐观猜测层。
**实现**：`data/SyncGeneration.ets` 完整移植 `ask/apply/requireFull/rebuild/handshake/detach/
onRevisionEvent` 的判定（T020 对拍 8 场景）。写入路径 `TeamStore.callRawState` 按端点串行，
写回包带 `askedGen/askedSince`；未被采用的 state 触发 `requireFull + poll`，没带 state 也触发重读。
由于没有乐观猜测，`detach(hadWrites)` 只在确有在途写时要求全量（防止「写可能已到/未到」）。
**影响**：断链/降级 revision/重启/并发写的收敛与上游一致；差别仅在于写失败时不会先显示再回滚
（用户看到的是 host 的最终真相，表现为「慢一拍」而不是「闪回」）。

### D-092：`TextAreaController.caretPosition` 的机型能力提示
**背景**：`Composer` 选中候选后要把光标落到插入文本末尾。ArkUI 用 `TextAreaController`
的 `caretPosition`；构建提示「not supported on all devices」。
**实现**：保留 `TextAreaController`（无替代 API；`TextArea` 的 `text` 绑定已负责内容）。
能力缺失的机型上插入文本仍正确，只是光标可能留在末尾/原处；`estimateCaretAfterEdit`
仍用于触发检测。待真机清单（T052）覆盖一次。

### D-093：实况对拍 harness 补 inbox 空块与单实况断言（X1 修复）
**背景**：设备实测 `LiveActivityParity` 两处失败——`scenesMatchRn`（settle-failed 得到 `waiting` 期望 `failed`）
与 `oneLiveActivityAtATime`。
**根因**：
1. `scenesMatchRn`：测试构造 `TeamState` 时**只在有 inbox 项时**才设 `team.inbox`；生成器
   `toUpstreamTeam` 恒带 `inbox: { items: [] }`。不带 inbox 时 `pendingItemsOf` 走 `fromTeam`，
   把 `bot.blocked` 变成一条 `fix` 待办 → 归约按「优先等待」出 `waiting`；带空 inbox 则空 → 走 settle `failed`。
2. `oneLiveActivityAtATime`：断言 `snapshot.tracked.length <= 1`，但上游 running/waiting 分支
   `nextSnapshot.tracked = activeEntries.map(...)` 本就可多条（用于下一回合 steps 追踪）。
   「只保留一条实况」指的是**呈现层单一 payload**，不是 snapshot 追踪表。
**修法**：`LiveActivityParity.test.ets` 恒构造 `team.inbox`（对齐生成器）；单实况断言改为
「settle 与 tracked 互斥、`payload.active` ⇔ 有其一」。`data/LiveActivity.ets` 无改动——有无 inbox
两种模式都与上游一致，缺陷只在 harness 构造。
**验证**：重跑 `gen-live-activity-parity.mjs` 后 `aa test -s class LiveActivityParity` 全绿（详见提交说明）。

### D-094：模型菜单复用 `state.models`，档位由 `efforts` 端点单独取
**背景**：上游 `ModelItem` 带 `id / providerName / needsKey / reasoning`；鸿蒙 `Parse` 的 `state.models`
只保留 `ref / name / provider / providerName`（`ModelRef`）。
**实现**：`data/ModelPicker.ets` 定义纯 `ModelItem`；菜单从 `ModelRef` 补 `id=ref 末段`、
`provider=ref 前缀`、`efforts/defaultEffort` 由 `mgmt.efforts(currentRef)` 单独取；本机 agent 模型经
`local-agent-models` 并入 `extraModels`。`isLocalRoute` 按 `agent-routes.js` 的 `AGENT_BADGES` 搬（含 `local-acp-*`
与 `@profile`）。
**影响**：分组/过滤/当前组/档位排序/本机 agent 合并与上游一致（T025/T029 对拍）；差别仅是
reasoning 不内嵌在 roster，而是按当前模型单独查询（上游同一时刻也只展示当前档位）。

### D-095（已关闭 D-102）：失败卡「原因行」直接取上游 message，未移植 `cardFailureReasonText`
**背景**：上游 `FailureBody` 用 `cardFailureReasonText(message, code, status)` 决定是否把 message
当作原因行展示；鸿蒙未移植该纯函数。
**实现**：`view/ChatItems.ets:FailureCard` 的 `reason` 直接取 `currentChatFailure(...).message`
（空则不显示）；标题仍由 `data/FailureCopy.failureText` 按 code/status 生成。另：`blockedActions(code, provider)`
以 `provider` 入参参与 topUp 判定（上游用 `blocked.provider`），调用方（含对拍）传同一值，语义等价。
**影响**：原因行在「message 是本地化 detail」时与上游一致；若上游在个别 code 下抑制 message，
鸿蒙会多显示一行原始 message。待补 `cardFailureReasonText` 后 1:1。
**已关闭（2026-12-20，D-102）**：`data/FailureReason.ets` + `data/FailureReasonText.ets` 已完整移植
`cardFailureReasonText` / `failureReasonText`（含 `shouldShowProviderReason` / `extractFailureReason` /
本地 Agent 中文正则表），`ChatPage.failureReason` 改用它生成原因行；`FailureReasonParity` 对拍全绿。

### D-096：草稿 store 由 Composer 驱动，`/side` 锁跨异步持锁
**背景**：RN `composer.tsx` 用 `useEffect + subscribeDraftText` 订阅共享 store，`changeText`
每次写 `keepDraftText`；`/side` 的 `acquireSideSubmitLock` 持有到 `await onSlashAction` 完成，
成功后用 `reconcileSubmittedSlashDraft` 仅在「内容/版本未变」时清草稿。
**实现**：ArkTS 没有 hook：`Composer` 在 `aboutToAppear` 显式 `bindDraft`（读快照 + 订阅），
`@Monitor('chatKey')` 换会话时先退订再绑新键；`changeText()` 统一写穿（含 `estimateCaretAfterEdit`）。
`onSlashAction` 回调类型由 `void` 改为 `Promise<void>`，`/side` 分支在 `.then/.catch/.finally` 中持锁、
补 `clearDraftTextIfUnchanged`。`SidePage` 用同一 store，键为 `side:<botId>:<chatId|new>`，切旁聊
即换草稿；发送走 `sideSendPlan`（new/ask/loading/gone），`sideChatGone` 以 `seenIds` 为证据，
已关闭时保留草稿并提示。
**影响**：主会话与侧栏、以及侧栏内多个旁聊的草稿互不串台；同一会话连点 `/side` 只发一次。
与 RN 的差异仅在「订阅是显式绑定而非 hook 自动清理」，语义一致。

### D-097：通知与实况共用一份归约，节流窗口 = 上游 800ms + FR-003 1s 下限
**背景**：RN 前台由 `syncLiveActivityFromTeam` 归约，后台 keepalive 路径用 `BG_LIVE_DEBOUNCE_MS = 800`
去抖后轮询 `state` 再归约；通知（`deliverSystemNotice`）与实况共享同一份 `NotifyPrefs`。
**实现**：鸿蒙只有 `BackgroundPolicy` 一处归约 + 一处节流；`data/LiveActivity` 新增
`LIVE_DEBOUNCE_MS = 800`、`LIVE_MIN_INTERVAL_MS = 1000` 与纯函数 `liveRefreshDelay`，
`NoticeCenter.setPref(enabled/liveActivity/preview)` 通过 `setLiveHooks` 请求刷新或立即清除，
自己不再另算实况。800ms 取自上游后台去抖；1s 下限是 spec FR-003（「不超过约 1 秒一次」）的
补充约束，属既定偏离（上游前台没有显式最小间隔）。
**影响**：后台状态变化不会高频刷新；关闭总开关/实况开关立即无实况，无第二条判定源。

### D-098：通知设置页保留鸿蒙专属行与「实时活动」开关映射
**背景**：上游 `NotificationsSettings.tsx` 分 iOS/Android 两套：iOS 是「动态岛与实时活动」，
Android 是「实时更新与灵动岛」；另有通知渠道/UnifiedPush/后台模式等平台专属行。
**实现**：鸿蒙页保留「系统权限（系统通知 + 投递情况）」与「静默规则」两块平台专属说明，
提醒类型逐项对齐上游键值（通知 / 等你处理 / 回复与任务完成 / 群聊消息 / 显示消息预览 / 应用内横幅），
实时活动段用上游 iOS 分支的 `Live Activities`（zh=实时活动）；打开实时活动会顺带打开通知总开关
（对齐上游 `notifyEnabled:'on'`）。文案由 `tr(zh,en)` 取上游 `ui/i18n.ts` 的实际渲染值。
**影响**：`Off` 的 zh 取上游实际值「关」（而非「关闭」）；「投递情况」是鸿蒙自有用例行，
上游无对应键，保留中文描述。渠道/UnifiedPush/后台模式按既有 D-015/10-*.md 决策不迁移。

### D-099：v0.4.14 残留清理（T049）
**背景**：沿 D-041 的审计方式扫描未使用 import / 死导出。脚本命中项分两类：
路由 `@Builder`（由 `router_map.json` 的 `buildMethod` 字符串引用）与单测专用导出，均保留。
**删除**（主模块内确认零引用）：`common/Permissions.ets` 的 `LOCAL_AGENT_ENDPOINTS`、
`isLocalAgentEndpoint`、`canReadLocalAgents`；`data/ComposerPicker.ets` 的 `ComposerPickerResult`、
`pickerFor`；`data/LiveActivity.ets` 的 `primaryTracked`、`snapshotActive`、`lastStepOf` 与私有
`lastString`；另删除未使用 import：`data/ModelPicker.ets:EffortChoice`、`view/SignalDot.ets` 的
`FontSize/Space`、`deepview/core/Views.ets` 的 `REMOVED_CHART_KINDS/REMOVED_COMPONENT_TYPES`。
**未动**：其余历史死导出（`data/Activity`、`Pending`、`WorkMarks`、`FileApi`、`deepview`、`link/Frames`
等）不属本轮改造路径，留待独立清理批次，避免扩大回归面。
**验证**：`devecocli build` 与 `--modules entry@ohosTest` 均 BUILD SUCCESSFUL；`arkts_check` 0 error。

### D-100：`sideChatGone` 在全量状态缺该 bot 列表时判定为「已消失」（T056 单测修复）
**背景**：设备运行 `aa test` 全量单测时 `DraftSideSendParity.sideChatGoneTruthTable` 失败：上游
`side-send.ts` 的判定是 `!(Array.isArray(list) && list.some(...))`，即**全量状态里该 bot 的
`sideChats[botId]` 缺失或不是数组时也视为「消失」**；鸿蒙早期实现把这两种情况当「列表还没追上」
返回 `false`（不消失）。
**实现**：`data/SideSend.ets:sideChatGone` 将 `list` 为 `null/undefined/非数组` 的分支由 `return false`
改为 `return true`，与上游 `!(Array.isArray(list) && list.some(...))` 语义完全对齐；其余分支
（列表里有它→false、本次见过→true、数组内逐个比对）不变。
**影响**：旁聊被移除且全量状态已确认不含它时，`SidePage` 能正确进入 `gone` 态并保留草稿提示，
不再误判为 loading/继续发送。修复后重装重跑 `aa test`：Tests run 160 / Failure 0 / Error 0。

### D-101：Live View Kit 创建实况的必填参数（T057 US1 修复，401 错误）
**背景**：设备日志中 `startLiveView` 连续返回 401 系列错误，实况无法创建。对照
`@hms.core.liveview.liveViewManager.d.ts`，`LAYOUT_TYPE_PROGRESS` 场景对若干字段有强制约束。
**实现**（`services/LiveView.ets`）：补齐系统必填字段——`layoutData` 必须是
`ProgressLayout`（`layoutType: LAYOUT_TYPE_PROGRESS`）；`nodeIcons` 必须为 2~5 个节点图标，
缺省补 `[NODE_ICON, NODE_ICON]`；`capsule.icon` 缺失补 `NODE_ICON`；空串字段用 `safeText`/`safeChip`
回退到标题。新增 `resources/rawfile/liveview_node.png` 作为节点/胶囊图标。
**影响**：实况创建成功（日志 `LiveView: startLiveView ok id=4101`），通知中心可见实况卡片
（Bot 名 + 当前阶段），能力不可用或用户关闭时仍按既有逻辑静默降级。

### D-102：移植失败原因提取与卡片原因行，重盘 endpointCount（本轮收尾）
**背景**：上轮遗留两项 —— ① D-095（未移植 `cardFailureReasonText`，原因行直接取原始 message）；
② T047 纪要里 `endpointCount` 未按 §B 端点表重盘（仍停在 88/91）。本轮补齐。
**实现**：
- 新增 `entry/src/main/ets/data/FailureReason.ets`：逐函数 1:1 移植上游 `ds-bot/src/shared/failure-reason.js`——
  `LOCAL_AGENT_FAILURE_CODES` / `LOCAL_AGENT_HOST_REASON_CODES` / `LOCAL_AGENT_DETAIL_WRAPPERS` /
  `LOCAL_AGENT_PROFILE_REMOVED` / `FAILURE_SHORT_LABELS`（`Record`）/ `DETAIL_BEARING_CODES` /
  `isAuthLikeFailure` / `shouldShowProviderReason` / `PROVIDER_REASON_MAX` / `jsonEmbeddedReason` /
  `htmlEmbeddedReason` / `extractEmbeddedReason` / `extractLocalAgentDetail` / `GENERIC_NOISE_MESSAGE` /
  `extractFailureReason`。正则用 `RegExp`，集合用 `Set<string>`，`JSON.parse` 结果经 `asRecord`/`at`
  校验后读取（与 Parse.ets 同手法）；`max: false` 用哨兵 `EXTRACT_UNCAPPED = -1`。
- 新增 `entry/src/main/ets/data/FailureReasonText.ets`：`localAgentHostText` / `knownFailure` /
  `cardFailureReasonText` / `failureReasonText`；`LOCAL_AGENT_HOST_ZH` 逐条搬上游 `zh.js:LOCAL_AGENT_HOST_ERRORS`
  的 37 条正则，`SHORT_LABEL_ZH` 为 `FAILURE_SHORT_LABELS` 英文源串的中文映（含 `autospaced`，与上游 `t()` 一致）；
  en 一律回退英文源串。四个函数末尾新增可选 `lang`（缺省 `zh`），签名前 3 参保持与上游一致。
- 接线 `pages/ChatPage.ets`：新增 `failureReason(failure)` 用 `cardFailureReasonText`（`app.lang`），
  `FailureCard.reason` 改用它；`view/ChatItems.ets:FailureCard` 既有「仅非空显示」分支即满足「原因行非空才显示」，
  180 字截断在 `cardFailureReasonText` 内完成。
- 对拍：`tools/parity/gen-failure-reason-parity.mjs` 直跑上游 `failure-reason.js` 与 `i18n.ts`（`setLang('zh'/'en')`），
  产出 `tools/parity/failure-reason-parity.json` + `FailureReasonParityData.ets`；`FailureReasonParity.test.ets`
  9 个 `it`（auth / shouldShow / JSON / HTML / local-agent detail / extract / card / reason + 外来标记兜底），已在 `List.test.ets` 注册。
- endpointCount：按 §B 逐行重数 B.1=16 · B.2=6 · B.3=3 · B.4=46 · B.5=8 · B.6=20 · B.7=2 = 101 声明位，
  `secret-set` 跨 B.4/B.6 重复 1 → 去重 **100**；写回 `sync-baseline.json` 与 `03-contract-map.md`，D-1 关闭。
**未覆盖（有意保留）**：① 群回合失败行 —— 上游 `settled.ts:roundEventText` 用 `failureReasonText`，
但鸿蒙的会话行 `text` 由 host 预渲染（`item.text ?? item.event`），前端无该拼装路径，故无对应接线点，
`failureReasonText` 仅由对拍覆盖；② 上游 web 端 `diagnostics.js` 的 `extractProviderReason` 另有一套壳，
不在手机端调用链，未移植；③ `LOCAL_AGENT_FAILURE_CODES` 常量随上游导出但手机前端未直接消费（本地化只判
`LOCAL_AGENT_HOST_REASON_CODES`），保留以对齐源文件结构。
**验证**：`arkts_check` 0 error；`devecocli build` + `--modules entry@ohosTest` BUILD SUCCESSFUL；
设备 `aa test` 见本轮报告。


### D-103：合并语义修正 —— Bot 干完活后「工作中」状态不消失（历史 bug）

**现象**：发消息 → 输入框上方出现「工作中」活动行；Bot 干完活后该行**一直不消失**，只有杀进程重启才清。

**根因**：`data/Merge.ets` 里 `activity` / `botTails` 用了**按 key 合并**（`mergeKeyed`，prev 独有的 key 保留），
而上游 `mobile/src/team/mark-state.ts:mergeTeamState` 是**字段级浅覆盖** `{ ...prev, ...next }`
（字段一旦出现就整体替换）。host 的 live 轮询里 `activity` 会**去掉已空闲的 Bot 键**，
我们的合并把旧键 `chief: 'working'` 永久保留 → `ownWorkOf` 走到 `runningActivityOf(activity[botId])` 兜底，
活动行永远显示；重启后从空状态重建才清。

**修法**（`data/Merge.ets`）：
- `activity` / `botTails` / `work` 改为 `mergeBlock`（next 带了就整块替换，没带才保留 prev），
  与上游浅覆盖语义一致；
- 移除 `work.turns` 的按 key 合并（上游同样是整块替换 `work`）。

**回归防护**：新增 `tools/parity/gen-merge-parity.mjs`（Node 直跑上游 `mergeTeamState`，5 类场景：
activity 键消失 / botTails 键消失 / work 清空 / 未带字段保留 / 全量替换）+ `MergeParity.test.ets`
（含一条直接复现该现象的用例）。设备实测 171/171 全绿。

**残留**：`mergeKeyed` 仍保留给其他按 key 增量的块（若后续发现有同样「键消失」语义的 live 字段，
按本条一并改为整块替换）。
### D-104：进入会话停在中间段 —— 贴底改为「窗口内多次滚动」

**现象**：进入某个 Bot 的聊天，消息列表停在中间某段，要自己滑到最底才能看到最新消息。

**根因**：上游是**倒置列表**（`Chat.tsx` 的 `FlatList inverted`，index 0 就在底部），进会话天然就是最新消息。
鸿蒙侧是普通 `List` + 一次 `scrollEdge(Edge.Bottom)`（延迟 60ms），而 `LazyForEach` 的行是**懒测量**的：
第一次滚到的「底部」只是**当时已测量部分**的底部；长历史 / 含图片 / markdown 撑高的会话测量慢，
于是停在中间。从窗口缓存恢复会话时同理（`List` 会从顶部重建）。

**修法**（`pages/ChatPage.ets`）：
- 新增「贴底窗口」：`scrollToBottom()` 在 `0/50/150/300/600ms` 连续贴底，900ms 后停止并交还滚动控制权；
- `startChat()`（打开 / 切换 / 从缓存恢复）**无条件**触发一次贴底（原来只在 `!wasLoaded` 时触发，
  缓存命中就不会贴底）；
- 页面 `aboutToDisappear` 清理贴底定时器。

**验证**：模拟器冷启动进入 Chief 会话 → 直接停在最新一条（04:21）上方即输入框；切到其它 Bot 再切回 Chief → 同样贴底。

**残留**：如果将来把列表改成上游的倒置实现（`List().reverse(true)` 或数据反转），本窗口逻辑可移除；
届时需一并改 `loadOlder`（现在靠 `onReachStart` 触发上翻）与 `jumpToRow` 的索引换算。

### D-105：B-05 聊天窗口 LRU —— 16 页、get 命中提升、`keep` 守卫

**范围**：B-05（`team/chat-cache.ts`）。旧 `pages/ChatPage.ets` 是 8 会话 NRU（写才提升），上限偏小且与上游 16 不一致。

**实现**：新增 `data/ChatCache.ets`（泛型 `ChatCache<E>`）：默认上限 **16**；`keep(chatKey, ownerKey, entry)` 守卫 `chatKey!=='' && ownerKey===chatKey`、写入落队尾、超限淘汰队首（最久未用）；`get()` **命中即提升**到队尾。同文件移植上游纯函数 `roomHeadPart` / `canCarryBackfilledRoomHistory`。`ChatPage` 把 `CHAT_WINDOWS: Map + MAX_CHAT_WINDOWS=8` 换成 `ChatCache<ChatWindowCache>(16)`，`loadChatWindow/saveChatWindow` 改调 `get/keep`，`older/pageItems/cursor/sessionId/pageRead/pageLoaded` 存取字段不变。

**与上游差异（有意）**：上游 `createChatCache.get()` **只读不提升**（只有写提升）；本批按需求与旧 ChatPage 行为改为**真 LRU（读也提升）**。可观察差异仅限「只读不写的切换也刷新新鲜度」，淘汰顺序在纯 `keep` 序列上与上游完全一致。

**对拍**：`tools/parity/gen-chat-cache-parity.mjs` 直跑上游 `createChatCache/roomHeadPart/canCarryBackfilledRoomHistory`，产出 `chat-cache-parity.json` + `ChatCacheParityData.ets`；`ChatCacheParity.test.ets` 6 用例（淘汰顺序、容量边界、命中提升、keep 守卫、roomHeadPart、canCarry），设备 `aa test` 全绿。

**未覆盖**：命中提升是鸿蒙侧真 LRU 的扩展，无法用上游 `get` 直接对拍（上游不提升），改用专门用例断言；`canCarryBackfilledRoomHistory` 目前仅由对拍覆盖 —— 房间回补的 `tip` 组装已在 `data/Outbox.ets`，暂无页面调用点需要它，保留以对齐源文件结构。


### D-106：C-12 其他文档格式预览 —— ArkWeb DocumentView

**范围**：C-12（`chat/document-view.tsx`）。上游 `Chat.tsx:1172` 仅在 `preview.body.kind === 'html'` 时用 `WebView` 渲染文档壳；pdf/office/zip 等在 `file-preview.ts` 里是 `unreadable`（保存而不预览）。本批按需求把「非文本、非 docx」的格式（pdf/office/zip 等）在阅读器里走 ArkWeb 文档视图，而不是纯文本阅读器。

**实现**：新增 `view/DocumentView.ets`：`Web` 组件 + 上游同款 HTML 壳（`documentHtml`：background/ink 取色板并回退 `#ffffff/#222222`、CSP `default-src 'none'` 禁外链脚本、`table{display:block;overflow-x:auto}` 横滚、`code,pre` 等宽、body `margin:20px`）；`javaScriptAccess/domStorageAccess/fileAccess/zoomAccess` 全关，`loadData` 只载本地拼接 HTML，**不联网**（`INTERNET` 权限在本模块不用于外部加载）。`ChatPage.readLong` 判定 `readerIsPlainText('.md/.markdown/.txt')` 为假且非 docx 时置 `readerDocument`，`readerOverlay` 用 `DocumentView` 渲染（正文经 `escapeBodyText` 包 `<pre>`）。

**对拍/验证**：无纯逻辑对拍；`documentHtml` 为纯函数，随构建通过 ArkTS 检查。设备端需真实 pdf/office 附件点「读取全文」观察（本批未纳入自动用例）。

**未覆盖**：上游对 pdf/office/zip 实为「保存不预览」，本批改成文档壳文本预览属**功能增强**（非严格 1:1）；docx 仍走既有 `MarkdownView`（未改成上游 `docxBody`→HTML 路径，避免大改，记此差异）。ArkWeb 渲染真机视觉需人工回归。


### D-107：C-15 传输保持 —— 后台/断链延后关链路

**范围**：C-15（`team/transfer-hold.ts`）。上游在 `link.ts` 的 `callBinary`/`call` 里对 `TRANSFER_ENDPOINTS` 做 `acquireTransferHold`，退后台断链前看是否仍在飞。

**实现**：新增 `data/TransferHold.ets`（`hasActiveTransferHolds` / `onTransferHoldsIdle` / `acquireTransferHold` 幂等释放；用数组+indexOf 替代上游 `Set`，函数相等判定更稳）。接线：`FileFetcher.fetchFile` 分块下载、`FileApi.uploadAttachment` 分块上传（`options.canChunkUpload`）开始 acquire，`finally` release。`BackgroundPolicy`：宽限期 4s 到点改调 `closeLinkOrDefer()` —— 有持有时挂 `onTransferHoldsIdle` **延后**、idle 回调重跑；回前台 `clearTransferWait()` 取消挂单。

**对拍**：`gen-transfer-hold-parity.mjs` 直跑上游模块（操作脚本驱动），`TransferHoldParity.test.ets` 2 用例（计数/幂等/idle 单次/并发多持有/监听顺序），设备全绿。

**未覆盖**：上游把 hold 放在「每个传输端点 RPC」粒度（`TRANSFER_ENDPOINTS` 含 `file-chunk`/`stage-upload-*` 等），鸿蒙侧收敛到「整次 fetchFile / 整次分块 uploadAttachment」粒度（覆盖更粗但语义目标相同：有在飞大传输就不掐链路）。


### D-108：E-11 回补窗口缓冲 live 通知

**范围**：E-11（`team/notices.ts`、`link.ts:512-684`）。上游 catch-up 期间 live `notice` 入 `bufferedLiveNotices`，回补答案到达后先投回补、再按序 drain 缓冲（每条过 `acceptLive`）。

**实现**：新增 `data/NoticeBuffer.ets`（`openWindow/closeWindow/admit`（窗口内入队返回 true、窗口外 false 直通）/`drain(keyOf)` FIFO + 同键去重）。`NoticeCenter`：加 `buffer`；两条传输（`CursorTransport` 异步回补、`PollingTransport` 每轮补拉）在补拉开始 `catchUpHook(true)`、结束/失败 `catchUpHook(false)`；`RoutingTransport` 把 hook 一并挂两条；`NoticeCenter.beginCatchUp/endCatchUp` 开关窗口并在结束 drain 后逐条走 `handle`；`handle` 顶部先 `buffer.admit(item)`，窗口内直接入队不即时投递。

**对拍**：`gen-notice-buffer-parity.mjs`（参考模型逐语句对照上游 catchingUp/bufferedLiveNotices）+ `NoticeBufferParity.test.ets` 2 用例（入队顺序/drain 顺序/去重/窗口外直通/跨窗口去重），设备全绿。

**差异**：上游去重用 `acceptLive` 的 **seq 水位**；本批沿用既有的 `deliveredKeys` **键去重**（`notice:<boot>:<seq>` / `chat:<kind>:<id>:<at>`），效果等价（同一条不重复投递）。上游是「先直接投回补条目、再 drain 缓冲」，鸿蒙因单源（无独立 live 流）改为「回补条目也在窗口内先入队、结束统一 drain」，顺序仍为「回补→期间 live」。

**未覆盖**：无独立 live push 通道（Push Kit 跳过 E-09），窗口内「期间 live」在当前架构下基本为空，缓冲主要作为结构等价与顺序保证；真正的并发 live 交错要等 Push Kit/E-09 接入后才会出现。


### D-109：H-14 错误边界 —— ErrorGuard + Index 整页兜底

**范围**：H-14（`ui/error-boundary.tsx` 的 inline / 整页两种 fallback + onReset）。ArkUI 无组件级 catch。

**实现**：新增 `services/ErrorGuard.ets`（`@ObservedV2` 单例）：`register()` 幂等注册 `errorManager.on('error', { onUnhandledException })`（对象字面量由 `on` 形参提供类型上下文，规避 `ErrorObserver` 未由 kit 导出的类型问题）；`capture()` 记 hilog + 置 `pageError`（截断 400 字）并镜像到 `AppStorage` 的 `pageError/pageErrorAt`；`clear()` 复位。`pages/Index.ets`：`aboutToAppear` 调 `register()`；`pageError` 非空时在 Stack 顶层渲染**整页兜底**（「页面出错了」+ 可滚摘要 + 「重试」→ `guard.clear()` 后重 `bootstrap()`）。`ChatPage`：`refresh`/`deliver` 既有 try/catch 已转 `fileError`/`errorCode` 行内提示；`loadOlder` 的 catch 由静默改为写 `fileError`（行内提示，对应上游 inline 形态）。

**验证**：`ErrorGuard.test.ets` 1 用例（模拟抛错 → `pageError` 置位 + AppStorage 镜像 → `clear()` 恢复），设备全绿。端到端（真实未捕获异常 → Index 整页兜底出现 → 重试恢复）需真机模拟器手测，本批未纳入自动用例。

**未覆盖**：`errorManager` 只收「未捕获异常」这一档，被业务 try/catch 的异常不会触发整页兜底（那是行内提示负责的范围）；上游是**组件树级**边界（可局部包裹），鸿蒙是**应用级**兜底 + 关键路径行内提示，粒度更粗但覆盖同类用户可见故障。


### D-110：图标在盒子内的视觉居中 —— Path 盒子取 0..max，需 translate 补偿

**范围**：`view/Icons.ets` 全部 `Path` 自绘图标（托盘、星标、Pin、Google 徽标等），对应「左侧栏三个圆钮图标未对齐」「收件箱空态图标没居中」。

**问题**：ArkUI 的 `Path` 组件盒子取「(0,0) → 最大坐标」，**不是墨迹包围盒**。托盘墨迹在 20×20 画布里是 3.5..16.5 / 3.7..16.3，落在盒子里天然偏右下。父容器居中只能居中「盒子」，所以视觉上永远偏右下（实测：48vp 圆内偏移 +6/+7px ≈ 1.9vp；三个圆钮里托盘也明显矮半像素级错位）。
另：`Icons.ets` 早期版本的正则 `new RegExp('[a-zA-Z]|-?(?:\\d+…')` 在改写时退化成 `\d`（字符串转义丢失），tokenizer 只吃到命令字母，图标整体消失——本批一并修正。

**实现**：新增 `pathCenterShift(cmds, viewBox, markSize)`：用 SVG 语义（区分绝对/相对命令、H/V 单轴、A 弧参数）求墨迹 bbox，返回 `(盒子中心 − 墨迹中心) × markSize/viewBox`；`StrokeIcon`/`FillIcon`/`MainStarIcon` 在 `Path` 上加 `.translate({...})` 补偿。`Path` 外层 `Stack` 固定为 `markSize` 见方并按中心对齐。

**对齐**：上游 RN 用的是「Svg 画布对齐」，图形在画布里同样偏右下（上游也如此），本批改为**墨迹视觉居中**，属有意差异（用户可见质量优先）。
**实测**：收件箱空态 48vp 圆内偏移 由 (+6, +7)px 收敛到 (+1, +0.5)px；侧栏三圆钮墨迹中心同高（y 全为 240px），水平与圆心的差 ≤2px。
**未覆盖**：`SymbolGlyph` 系统图标不受影响；多 path 图标（Google 徽标）沿用同一补偿；极复杂 path（大量曲线）bbox 用控制点近似，误差对图标不可见。

### D-111：附件选择框改用 ActionMenu（ActionSheet 行高塌陷）

**范围**：`view/Composer.ets` 的 `attach()` —— RN `Alert.alert('添加附件', ['取消','照片','文件'])`。

**问题**：D-058 用 `showActionSheet({ title, message:'', confirm, sheets:[照片,文件] })`，在 emulator（Mate 90 Pro / API 20）上实测 `sheets` 两项**行高塌陷、文字上下叠在一起**，背景留白巨大；`confirm` 的「取消」正常。属 `ActionSheetOptions` 在 `message` 为空且 `sheets` 仅两项时的布局缺陷，非我们用法错误（`message` 是该接口必填项）。

**实现**：改为 `getUIContext().getPromptAction().showActionMenu({ title:'添加附件', buttons:[照片,文件] }, cb)`。`ActionMenuOptions.buttons` 的类型是 `promptAction.Button`（只有 `text` / `color` / `primary?`，**没有 `action`**），选择结果从回调 `(err, data) => data.index` 取，0=照片、1=文件；点弹层外即取消，语义与 RN 三选一一致。

**实测**：弹层为居中卡片（标题 / 照片 / 文件 / 取消），行高正常；点「照片」拉起系统 PhotoPicker（安全访问图库），点「文件」拉起 DocumentPicker（安全访问文件管理），两条分支均验证通过。

**未覆盖**：视觉形态由「底部操作表」变为「居中菜单卡片」，与 RN Android 的 Alert 对话框反而更接近；深色主题下按钮文字用 `palette.ink` 随主题。
### D-112：会话历史窗口的「翻页游标 / epoch」分离 + 行身份去重

**范围**：`pages/ChatPage.ets` 的历史窗口管理（`refresh` / `loadOlder` / `rebuildItems` / 窗口缓存），`data/Outbox.ets` 新增行身份与去重。对应「Bot 回复内容重复出现两次」「时间气泡空白」。

**问题**：会话页把「上翻页（`older`）」与「最新页（`pageItems`）」拼起来渲染（RN 倒置列表 + `history.older` 同构）。但两个缺口让拼接重叠：

1. **翻页游标被刷新覆写**：`refresh()` 每轮把 `cursor = next.cursor`（最新页游标），而 `loadOlder()` 也用同一个 `cursor` 翻更早的页。轮询一刷新就把翻页位置拉回最新页之前，于是同一段历史被反复读进 `older`（`older = page.items.concat(older)`），同一条消息出现两遍。
2. **缺 history epoch**：上游 `Chat.tsx:241-252` 的 `createChatHistory` / `refreshChatHistory` 以 `history.head` 判窗口是否作废——head 变了（换 session / 群翻到新 part）就 `older = []` 重来。我们一直保留，老行与新页同一行并存。

**实现**：

- 拆两个游标：`cursor` = 最新页游标（每轮刷新更新）；新增 `olderCursor` = 翻页游标，只由 `loadOlder` 推进，刷新只在**没记过**时落章（对齐 `refreshChatHistory` 的「只在无游标时写」语义）。
- 新增 `historyEpoch`（存 `historyHead(kind, page)`）：`refresh` 里 head 变化时清空 `older`、复位 `loadingOlder`、`olderCursor` 归位到新页游标。
- 新增 `chatRowIdentity(item)` + `dedupeChatItems(items)`（`data/Outbox.ets`）：按 localId → view 的 `id` → `callId` → `seq` → `steps` 的 turn → `kind+time+正文` 兜底求身份，`rebuildItems` 拼接后折叠重复（保**先出现**的一条，即更早的那份）。同一条消息真的发两遍时 `seq` 不同，仍各渲染一次。
- 窗口缓存（`ChatWindowCache`）增 `olderCursor` / `historyEpoch`：切走再回来不复位翻页位置；旧缓存缺字段时退回最新页游标（等价修复前行为，下一轮刷新重新落章）。

**实测**（Mate 90 Pro / API 20）：进入会话 → 连续上翻至 2026-11-27 首条 → 回到底部等待一轮 15s 轮询 → 再上翻；22 屏滚动扫描（`devecocli ui layout` 全量文本比对）无相邻重复气泡、无空白「只有时间」气泡；时间线跨日期分隔符单调递增（12-05 23:57 → 12-06 → 12-07 …），无断层。

**未覆盖**：`dedupeChatItems` 对「无 seq 且同秒同正文」的两条独立消息会折叠成一条（此处按「分页重叠」优先）；服务端若能在 query 里给稳定序号则不依赖该兜底。

### D-113：v0.4.15 同步范围与不移植项（Android 明文限制 / 桌面端）

**基线**：上游 `v0.4.15` / `e818174f1d48b06150989ee21239c2ed5bf05e66`（2026-12-20），旧基线 `v0.4.14` / `473d9381a`。
`git diff 473d9381a..e818174f1` = 71 提交 / 174 文件（+18830/−1052）。按域：
`mobile/src` 19 文件（+387/−36）、`ds-bot/src/shared` 3 文件（+89/−0，`new-part-syntax.js` 从 `client/` 迁入 + release-notes 元数据）、
`ds-bot/src/client` 20 文件（+419/−92，桌面 web 端）、`app/` 35 文件（桌面端）、`ds-bot/src/host` 为电脑端服务端（不在鸿蒙客户端范围）、`link/` 零变更。

**版本口径**（延续 D-085）：`v0.4.15` 命中 `mobile/src` 19 文件 → 上游 `release.yml` 的 APK 构建范围重打手机 APK；
`ds-bot/package.json` version = `0.4.15`，`((0*1000+4)*1000+15)*100+99 = 401599` → 鸿蒙 `0.4.15 / 401599`。

**手机端实际移植**（K-01～K-06，见 D-114～D-116）：`/new-part` 指令 + Bot 详情「开始新段」+ 发送落点/归档页判定 +
空新段不自动补读 + 命令错误提示；连接器 allowlist 阻断；抽屉新建弹层清错；Release Notes 数据再生成（生成器入库）。

**平台专属不跟（🔵，K-07 / K-08）**：

| 上游改动 | 为什么鸿蒙不跟 |
|---|---|
| `connection.ts:isLocalRelayHost` + `ANDROID_RELAY_TLS_REQUIRED`（`ws://` 只允许 localhost / 私有 IPv4 / 链路本地 / Tailscale 100.64/10） | Android 的 network security config 无法表达 IP 段，只能拨号前拦截；HarmonyOS 无此限制，鸿蒙的 `data/Connection.ets` 仍只校验 `ws/wss + host` 非空。`link.ts:nonRetryableConfigError` / `configBlocked` / `background-task.ts` 的 keepalive 立即退出同理（源头错误码永远不会产生） |
| `markdown.tsx:MarkdownImage` 的 `blockedCleartext`（Android 上 `http://` 图片不加载、回退成可点的链接占位） | 同上，Android cleartext 策略专属；鸿蒙 `view/Markdown.ets:MdImage` 的加载/失败回退语义不变（C-03） |

**未覆盖**：桌面 web 端 `ds-bot/src/client/*`（sidebar / chat-room / connectors-page 等 20 文件）与 `app/`（桌面端）按既定口径不移植；
`ds-bot/src/shared/new-part-syntax.js` 只搬进 `data/NewPart.ets`，不建独立文件（ArkTS 侧一个模块装完）。

### D-114：`/new-part` 换段指令（K-01 / K-02 / K-03）

**依据**：RN v0.4.15 `mobile/src/screens/chat/new-part.ts`（`newPartCommand` / `pageArchived` / `sendPart`）、
`ds-bot/src/shared/new-part-syntax.js`（`parseNewPartLine` / `NEW_PART_ALIASES`）、
`composer.tsx:113,502-516`（`onCommand`）、`Chat.tsx:549-557,703-791,1118-1121,1146-1156,1189`、`manage.tsx:264-270`。

**实现**：

- 新增 `data/NewPart.ets`（纯逻辑，对拍）：`parseNewPartLine`（`/new-part` + 中文别名 `换段` / `新的一段` / `换到新的一段`，大小写不敏感，`/new-partner` 是普通文本）、
  `newPartCommand`（Agent 透传 `none`；群聊拒绝；附件 / 参数 / 浏览器拒绝；否则 `run`）、`pageArchived`、`sendPart`。
  ArkTS 侧把上游判别联合收成单 class + `kind` 字段；`undefined` 代 `null`。拒绝文案英文常量与上游逐字一致，中文经 `newPartRefusalText`
  （取上游 `client/locales/zh.js` + `MOBILE_ZH` 的 4 条：`/new-part 不支持附带附件或引用。` / `单聊中请直接输入 /new-part，不需要附加参数。` / `浏览器不支持此操作。请使用手机 App 或电脑。` / `群聊换段请在电脑上操作。`）。
- `data/api/ChatApi.ets`：新增 `newPart(botId, sessionId)` → `callWrite('new-part', {botId, sessionId?, manual:true, clean:true})` → `value.sessionId`（host `parts.js:recoverNewPart`）。
  03 契约表 B.1 新增该端点（endpointCount 100 → 101）。
- `view/Composer.ets`：新增 `@Event onCommand`（返回 `ComposerCommand`：`none` / `kept` / `run(done)`）；`submit()` 在 `/` 指令判定**之前**先问 `onCommand`：
  `kept` 直接返回（草稿保留）；`run` 先关候选面板、草稿留到 host 接受且内容未改才清（对齐 `composer.tsx:505-514`）。
- `pages/ChatPage.ets`：`command()` 判定 + 发 `new-part`（同会话在途锁 `startingPart`，成功后记 `startedPart` 并补读团队与页面；失败给 `commandError`）；
  `sendSessionId()` 走 `sendPart`（新段 / Bot 当前段 / 页面段），`send()` 用它作 `entry.sessionId`，`deliver()` 把目标 sessionId 透传给 `TeamStore.sendText`（新增可选参数，空则维持旧解析）；
  `refresh()` 补「当前页已是被归档旧段」边沿补读（RN `Chat.tsx:553-557`）；`commandError` 与 `fileError` 共用输入框上方那行提示（`toastText()`）。
- `TeamStore.sendText(..., sessionId = '')`：允许调用方指定落点（此前只认 `sessions` 记忆，新段会被发回旧段）。
- **空新段不自动补读**：`loadOlder` 在 `pageItems` 与 `older` 都空时直接返回（RN `Chat.tsx:1121`），并在列表顶部补了「加载更早」行
  （`showLoadEarlier()` = 有最新页游标且不在加载中；点击 `loadOlder(true)` 绕过守卫）。列表顶部占位行数收成 `topRowCount()`，`listChildCount` / `jumpToRow` 同步。
- `pages/mgmt/BotDetailsPage.ets`：tabs 下方新增「开始新段」行（`MgmtCard` + `MgmtRow`），`runWrite` 门控（busy / 只读），成功后 `store.refresh()` + `nav.pop()`。
  上游用 `canCallEndpoint('new-part', Platform.OS)` 门控：原生恒真，所以鸿蒙常显。

**对拍**：`tools/parity/gen-new-part-parity.mjs` 直跑上游 `new-part-syntax.js` + `new-part.ts` →
`new-part-parity.json` + `NewPartParityData.ets`（parse 19 / command 72 / send 14 向量）；`NewPartParity.test.ets` 5 用例
（别名、parse、command 全网格、4 条拒绝文案均有中文、`pageArchived` + `sendPart` 14 场景）。

**验证**：`arkts_check` 0 error；`devecocli build` + `--modules entry@ohosTest` BUILD SUCCESSFUL；设备 `aa test` 194/194（含本套 5 例）。
模拟器升级首启弹出「v0.4.15 更新内容」（Release Notes 数据生效）。

**未覆盖（诚实登记）**：本轮模拟器所在网络连不上 relay（`bot-link.home.6200199.xyz:8443` 握手超时），拿不到团队状态 →
`/new-part` 真实换段、Bot 详情「开始新段」、群聊拒绝文案的**端到端点击**未实测；逻辑与文案由对拍单测 + 编译覆盖，
真机清单（`06-device-checklist-v0.4.15.md`）列为 P0。另：上游 `command()` 里的 `Haptics.impactAsync` 不移植（D-077 既定：振动交系统默认触感）。

### D-115：连接器远端 MCP allowlist 阻断（K-04）

**依据**：RN v0.4.15 `mobile/src/team/connectors.ts:isAllowlistBlocked`（`(state==='off'||state==='needs-sign-in') && auth.allowlist && !auth.client?.id`）、
`settings-pages.tsx:283`（`Remote MCP unavailable` → `暂不支持远程连接`）、`374-380`（阻断行不给「连接 / 重新登录」，`needs-sign-in` 只留断开）。

**实现**：

- `data/Models.ets`：`ConnectorAuth` 增 `hasAllowlist` / `allowlistLocalUrl` / `allowlistDocsUrl`（对象存在即 `hasAllowlist`，空对象也算，对齐 `Boolean(row.auth?.allowlist)`）。
- `data/Parse.ets:parseConnectorAuth`：解析 `allowlist: { localUrl?, docsUrl? }`。
- 新增 `data/Connectors.ets`：`connectorActionOf`（从 `ConnectorsPage` 内联上移，03 的 L1-15 目标文件）+ `isAllowlistBlocked`。
- `pages/settings/ConnectorsPage.ets`：`statusOf` 在 `connecting` 之后插入阻断分支（「暂不支持远程连接」）；动作区阻断行不给「连接 / 重新登录」，
  仅 `needs-sign-in` 保留断开。RN 的 `focusedId` 分支鸿蒙没有（无深链聚焦连接器），不涉及。

**对拍**：`tools/parity/gen-connector-rules-parity.mjs` 直跑上游 `connectors.ts` → `connector-rules-parity.json` + `ConnectorRulesParityData.ets`
（7 状态 × 13 种 auth 形态 = 91 向量）；`ConnectorRulesParity.test.ets` 2 用例。

**未覆盖**：allowlist 阻断的真实连接器行只在电脑端 `catalog.js` 有 allowlist 标记（如远端 MCP）时才出现；本轮无 host 可连，真机清单 P1。
`auth.allowlist` 的 `localUrl` / `docsUrl` 只解析不展示（上游手机端同样未用这两个字段）。

### D-116：抽屉新建弹层清错 + Release Notes 数据再生成（K-05 / K-06）

**K-05**：RN `nav/ShellB.tsx:118` 打开新建弹层时 `setAddError(null)`，`133` 点遮罩关闭也清。
鸿蒙 `pages/Index.ets`：`onNewSheet` 回调与遮罩 `onClick` 都补 `this.addError = ''`（此前上次「添加 DSH Agent」失败的红字会留到下次打开）。

**K-06**：`data/ReleaseNotesData.ets` 上次生成停在 RN v0.4.12（36 条），v0.4.14 批没重跑（`tmp/gen-release-notes-ets.mjs` 未入库）。
本批把生成器正式放到 `tools/parity/gen-release-notes-ets.mjs`（直读 `ds-bot/src/shared/release-notes-generated.js` 的 `RELEASE_NOTES` 数组），
再生成后 **39 条**（新增 0.4.13 / 0.4.14 / 0.4.15，旧条目逐字不变，diff 仅 +55 行）。`US9Parity` 的捆绑说明条数/最新版本断言同步 36→39、0.4.12→0.4.15。

**验证**：模拟器升级安装后首启弹出「v0.4.15 更新内容 / 2026-12-20」并列出 9 条中文条目（`devecocli ui layout` 实测），点「知道了」关闭；`aa test` 194/194。

**未覆盖**：`release-notes` 的赞助块（ModelGo）本轮上游无变化；`outro` 字段上游数据为空，生成器保留能力但当前不产出。

### D-117：Bot 回复重复的真正根因 —— 流式气泡在流结束后不撤（补贴底跟随）

**现象**：发送消息后，Bot 的回复**出现两份**（一份无时间戳、一份带时间戳），且回复较长时流式期间画面停在开头、落盘时整段跳出来。

**根因**（对 0.4.14 一直存在，与 D-112 无关；D-112 修的是上翻页重叠，不是这个）：

1. `StreamingStore.feed` 在流 `end` 时清空文本，但**只通知活动通道**（`activeListeners`），文本通道不响（上游同语义，RN 靠「流式行随 `streamActive` 移除」兜底）。鸿蒙 `ChatPage` 的流式气泡按 `streamText.length > 0` 渲染，而 `streamText` 停在上一段的完整文本 → 气泡永不撤掉，与落盘行叠成两份。
2. 流式气泡长高时列表不跟随：RN 用倒置列表 + `maintainVisibleContentPosition.autoscrollToTopThreshold: 60` 自动钉底；鸿蒙只在发送/落盘时刻 `scrollToBottom()`（900ms 窗口），token 增长发生在窗口之外 → 用户看到开头一屏不动，落盘时才跳到底部（观感即「回复后不能马上渲染」）。

**实现**（`pages/ChatPage.ets`）：

- 渲染门改 `streamRowVisible()` = `streamActive && streamText.length > 0`（对齐 RN `buildChatRows(…, streamActive)` + `StreamingRow` 的 `text === '' → null`）；`listChildCount` / 空态判定同步（空态用 `!streamActive`）。
- `subscribeActive` 回调里**同步文本快照**（`streamText = getSnapshot()`）：流结束时文本通道不响，这里是唯一的同步点。
- 新增 `followStream()`（80ms 节流）：流式气泡增长且 `streamPinned` 时 `scrollEdge(Bottom)`；`streamPinned` 在流开始时按 `nearEnd || stickBottom` 置位，用户上翻（`onScroll` 负向偏移 >12px）即解除；换会话/卸载清定时器。

**对拍**：`tools/parity/gen-streaming-parity.mjs` 直跑上游 `streaming-store.ts` → `streaming-parity.json` + `StreamingParityData.ets`（9 组事件脚本 × 每步 text/active/两通道通知计数）；`StreamingParity.test.ets` 2 用例 —— 其中 `endClearsTextWithoutNotifyingTextChannel` 直接固化「end 只响 active 通道」这条引发 bug 的语义。

**实测**（Mate 90 Pro / API 20，host 在线）：
- 短回复（hi → 「嗨，在的。…」）：10s 后屏幕上回复仅一份；
- 长回复（350 词作文）：流式期间末段始终贴列表底（`gap=42px`，`bug1_verify.txt` t+2~t+14），全程按序扫描 11 段（秋+冬两篇）**各出现一次**、无任何段落重复（`bug1_verify3.txt`）；
- 修复前同一场景：流式停在开头一屏不动、落盘后流式副本 + 落盘副本并存（`bug1_timeline.txt` / `bug1_verify2.ps1` 前置状态）。

**未覆盖**：`streamPinned` 的解除阈值是「单次滚动偏移 >12px」的近似（RN 是像素级 60px 阈值 + 恒定跟随），长气泡内上翻仍可能被判定为「还在底部」；`scrollEdge` 每帧偏移若被 ArkUI 报成负向会误停跟随（实测未发生，留观察）。

### D-118：sheet 根页漏接系统返回 —— 覆盖层留空白 Navigation（整页白屏）

**现象**：从抽屉打开「收件箱」（及新建 Bot / 新建群）后按**系统返回**，页面变成纯白（布局树还在、`ui layout` 读得到节点，但整屏没有被绘制的内容，只剩状态栏）；「完成」按钮关闭则正常。

**根因**：ArkUI 的系统返回先被覆盖层里的 `Navigation` 消费（默认行为 = 弹出栈顶 `NavDestination`），**不会**走到外层 `Index.onBackPress`。`SettingsHomePage` 早已用 `.onBackPressed` 接住（其注释就是为这个坑写的），但同为 sheet 根页的 **NeedsYouPage / BotNewPage / GroupNewPage 漏接** —— 系统返回只把根页弹走，`sheetOpen` 仍为 true，覆盖层留下一个没有路由内容的空白 `Navigation`（背景 = 主题 `bg`），即用户看到的白屏。

**复现**（修复前，`bug2_flow.ps1`）：收件箱 → 系统返回 → 截图白色占比 99.7% / 暗色 0.0%（新启动的正常画面是 47.0% / 4.4%）；「完成」路径 47.0% / 4.4% 正常。

**实现**：三个 sheet 根页的 `NavDestination` 补 `.onBackPressed`（与 `SettingsHomePage` 同构）：栈里还有子页就 `pop()` 一层，已在根页则关闭覆盖层（`SheetParam.onClose` / `cancel()`）——`NeedsYouPage`（`this.close()`）、`BotNewPage`（`this.cancel()`）、`GroupNewPage`（`this.cancel()`）。

**实测**（修复后，同脚本）：收件箱系统返回 47.0% / 4.4%；新建 Bot、新建群聊系统返回后同样恢复 47.0% / 4.4%（`bug2_tB2_*` / `bug2_tNB_*` / `bug2_tNG_*` 截图）。

**未覆盖**：主栈（Chat/BotDetails 等 `navStack` 路由页）不受影响——它们不是 sheet 根页；若后续新增 `openSheet` 路由，根页必须带 `.onBackPressed`（已在 08 清单 G 组提示）。

### D-119：Bot 详情页按 RN v0.4.15 `manage.tsx:BotDetails` 1:1 重写

**范围**：`pages/mgmt/BotDetailsPage.ets`（原为 v0.4.12 批的 MgmtCard/MgmtRow 风格「重写页」，与上游差异随批次累积：固定三档权限、无模型触发卡、无内联思考档位、用量读错端点、头部是「‹/编辑」文字钮、多了主成员/私密徽章等）。入口不变：会话页顶部标题胶囊/头像 → `BotDetails`。

**对齐**（RN `manage.tsx:217-307` + `model-menu.tsx` 触发卡/EffortBar）：

1. **头部**：两个 40×40 圆钮（hairline 描边、card 底）——左 `ChevronLeftIcon`(20/ink2) 返回、右 `GearIcon`(18/ink2) 进「编辑 Bot」；去掉居中标题与「编辑」文字钮。四个图标按上游 path 数据补进 `view/Icons.ets`（`IconChevronLeft/Right/Down` + `IconGear`，走 D-110 的 scalePathCommands+pathCenterShift 管线）。
2. **身份区**：头像 64、ring=页面底色（RN `ring={p.main}`）；名字 18 + 角色 caption 用 `sub`（RN `p.ink3`）；**删除**鸿蒙自加的「主成员/私密」徽章（上游没有）。
3. **页签**：Details/Browser 改居中、`minWidth 64`、高 32、radius 8（原为铺满整行）。
4. **换段卡**：「开始新段」→ 上游 zh 词典的「**换到新的一段**」；dropdown 卡单行文字、无 chevron、busy 0.6。
5. **模型块**：`DetailTitle`（caption/ink2/上18下8，非 Section 大写小标）+ 触发卡（模型名 w500 + `provider` 副标题 + `ChevronDownIcon`，minHeight 52 radius 12）；无模型时下方提示「选好模型，{name} 就能开工了。」；当前模型带档位时渲染**内联思考强度条**（`思考强度` + `默认` + 当前档 accent + `↺` 回默认 + 离散 Slider；松手提交 `update-bot {effort|null}`，失败打回预览并 bump reset —— 对齐 `EffortBar.commit/saveEffort`）。
6. **权限**：弃用固定三档（D-010 遗留），改读 `team.permissions.options`（host 目录早已解析进状态，`Parse.ets:parsePermissionPreset`）——RN `PermissionPicker` 全语义：>3 档换两列（48% 宽、可两行）、`danger-full-access` 文字用 danger 色、选中 card 底 w500、禁用 0.45；`saved = bot.permission ?? defaultPreset`；`pickPreset` 语义（完全权限先 `confirmDanger`：「使用完全权限？/直接修改文件并运行命令，不再询问。」）；禁用态 = `hello.readOnly || team.readOnly`。
7. **`team.readOnly` 补进状态**（RN `connection.ts:184`，原因串、null 折不写）：`RawTeam.readOnly` + `TeamState.readOnly?: string` + merge；此前只有 `hello.readOnly` 布尔。
8. **工作文件夹**：DetailTitle「工作文件夹」（原「工作目录」）+ dropdown 卡（名 + `⌄`）。
9. **指令**：无指令时显示上游同款英文原文 `Add instructions in Bot settings`（上游词典无 zh 词条，Android 上也是英文；D-119 残留登记）——原为自译「在成员设置里添加指令」。
10. **记忆摘要**：dropdown 卡 = `{count} 条`/`还没有保存内容`/`加载中…` + 右侧「管理」+ `ChevronRightIcon`（原为「N 条记忆/还没有保存任何记忆/记忆读取失败」）；失败保持「加载中…」与 RN `.catch(() => {})` 一致。
11. **用量摘要**：数据源从 `usage-summary.day` 改为 **`run-stats.tokenUsage` 四桶**（RN 同款）；新增 `RunTokenUsage` 模型 + parse；文案同格式 `{tokens} tok · 缓存命中 {hit}%`；为 0 整块隐藏。
12. **定时任务摘要**：只取前 3 条（原全量）；空态文案改 RN zh「还没有定时任务，去添加」/「在设置的插件页启用「自动化任务」。」（原四因细分文案保留在 `SchedulesPage.statusHint`，本页用 RN 汇总语义）；标题 `定时任务` / `定时任务 · N`。
13. **摘要刷新**：RN 三个摘要挂在 `team?.revision` effect 上 → `onTeamChanged` 里重拉 `loadSummaries()`。
14. **工程手法**：可点击下拉卡收成文件内组件 `DetailDropdown`（`@BuilderParam` 尾随闭包）——@Builder 的函数参数在 build 里不可调用、@Builder 也不能链属性（00 台账同坑）；删掉死代码 `PERMISSION_OPTIONS`/`modelGroups`/`effortOptions`/`pickModel`/`modelLabel`/`effortLabel`（D-041 纪律）。

**有意差异（🔵/残留）**：① 模型面板仍是 `ModelMenu` 全屏面板（J-04 既定，RN 为底部滑出 sheet）；② 本机 CLI agent 触发卡不画 `AgentMark` 徽标（本机 agent 图标库未移植）；③ 头像 `pokeable`（戳一戳/抚摸动效）不移植（依赖 LiveMark 动效能力，D-077 系）；④ 思考档位用 ArkUI `Slider`（离散停点、松手提交）近似 RN 自绘拖拽轨。

**验证**：`arkts_check` 0 error；主包/ohosTest 包 BUILD SUCCESSFUL；`aa test` 196/196；模拟器实测页面结构逐段对齐（`details_v0415.png` + `ui layout`：圆钮×2 / 头像+名字+角色 / 页签 / 换段卡 / 模型触发卡（DeepSeek-V4.1-Flash · DeepSeek Account）/ 思考强度条（默认+High+滑杆）/ 权限四档两列 / 工作文件夹卡 / 英文指令链接 / 记忆…）。

**未覆盖**：权限目录为空（`permissions=null`）时整块隐藏 —— 未在无目录的 host 上实测；完全权限确认弹窗真机点击路径待走查（逻辑与 MemoryPage 同款 `showAlertDialog`）。

**追加（同日实测反馈）**：① 聊天页头部移除自造的「模型 chip」（上游头部只有 抽屉钮 / 头像+名字胶囊（点按进详情）/ 侧聊钮，模型入口在详情页触发卡；`modelChipLabel` 死代码一并删除）——`ShellB.tsx:234-275` 的 `Header` 为准；② 详情页页签改为「内容宽 + 整块居中」（原先靠左铺开 448px，`styles.tabs` 是 `alignSelf: 'center'`）；③ 权限两列补 2px 行距（RN `segmentsWrap.rowGap: 2`，Flex 无 rowGap 用底边距替代）。修后布局树复核：胶囊居中（475..805）、页签整块居中（416..864）、权限两行间距 7px。

**追加（视觉美化，按「观感优先」有意偏离上游数值）**：④「换到新的一段」整宽按钮文字**居中** + Medium 字重（照抄左对齐会让右侧整片留白，观感像残缺列表行）；⑤ 工作文件夹卡的字符 `⌄` 换成 `IconChevronDown`（字符图标缺字形/发虚，00 台账同款坑）；⑥ 指令空态从英文原文 `Add instructions in Bot settings` 改为中文「在成员设置里添加指令」+ accent 色（中文界面里整行英文突兀；上游缺 zh 词条是上游的事，H-13 i18n 落地后收敛回词典）；⑦ 模型卡副标题加 2vp 呼吸感；⑧ 思考强度 Slider 高度收紧到 36vp（组件默认触摸区 40vp 显松）。视觉自检：`devecocli ui screenshot` + `recognize_ui_components` 逐项过检 + 布局树复核，`aa test` 196/196。

**附注**：模拟器 faultlogger 里的 appfreeze（`THREAD_BLOCK_6S`，今天 13:58/12:39/18:17、12-20 两条）主线程栈都在 `libark_jsruntime` 的 GC/memset（SharedHeap 370MB，`GC Status … lastType Shared GC`）—— 模拟器 debug 包启动/跑测期偶发长 GC，重启即恢复，与页面改动无关，勿误判为回归。UI 还原走查流程已沉淀进 skill（`rn-to-harmony-replica` §5.5「UI 还原必须装机走查」）。

**追加（第二次 UI 走查，四项整改）**：
1. **思考强度滑杆加粗 + 等级节点**：`trackThickness` 20、`blockSize` 22、`showSteps(true)`；`showSteps` 的刻度点太小且颜色不可控，**再叠一层手工停点圆点**（已过段白点 `#B8FFFFFF`、未过段 `sub` 点，`hitTestBehavior(HitTestMode.None)` 不挡手势）。滑杆抽成共享组件 `view/EffortBar.ets:EffortBarView`（Bot 详情页内联 + 模型面板底部共用，避免两份实现漂移；`resetToken` 驱动失败打回）。
2. **「团队工作区」→「总工作区」**：上游 `t()` 先查桌面词典（`'Team workspace': '总工作区'`），`MOBILE_ZH` 那条「团队工作区」实际不会被命中 —— 之前取错了表。
3. **卡片尾部元素靠右**：`DetailDropdown` 原来把内容包在 `Column(alignItems Start)` 里，尾部箭头/「管理」跟着文字挤在左边；改为内容**直接铺在 Row** 里、首项 `flexGrow(1)` 吃剩余宽 → 箭头与「管理」自然靠右（工作文件夹、记忆两处都修好）。
4. **模型面板改半屏 sheet**：`bindContentCover`（全屏）→ `bindSheet(..., { height: SheetSize.MEDIUM, dragBar: true })`，与 RN 的底部 Modal 同形态；面板底部补 **思考强度滑杆**（`hasEfforts` 时）与 **「模型和服务商…」跳转行**（`hasManage` 门控，跳 `SetProviders`）；ChatPage 失败卡的「换模型」入口同步改半屏。

**实测**：详情页 `ui layout` 复核 —— 换段卡文字居中 `[462..819]`、「总工作区」、滑杆 4 档停点可点；点模型卡 → `SheetPage [0,1132..]`（≈60% 高）内含 模型/本地 Agent 页签 + 搜索 + 供应商分组（DeepSeek Account ▾ / V4.1-Flash ✓ / V4-Pro / 蚂蚁数科 ▸）+ 思考强度（默认/High/滑杆）+ 底部「模型和服务商…」；点该行进入 Providers 页（模型供应商 · 3）。`arkts_check` 0 error、`aa test` 196/196（前两次被模拟器 appfreeze 打断，重跑通过）。

**残留**：面板底部「模型和服务商…」贴屏幕底部时，自动化点击 y≈2747 会误触系统手势区的「小艺对话」引导 —— 手工测试请点行的中上部；`SheetSize.MEDIUM` 是系统默认半屏比例（约 60%），如需 RN 的固定高度需换成显式 `height: '62%'` 之类再对拍。

**追加（第三次走查，两处遮挡）**：
1. **模型半屏面板「完成」与「×」重叠**：`bindSheet` 默认带系统关闭钮 `showClose: true`，与面板自己的「完成」叠在同一角落 → 两处 `bindSheet`（BotDetailsPage / ChatPage）都补 `showClose: false`。实测布局树只剩「完成」一个关闭控件。
2. **记忆编辑弹窗输入框文字被圆角裁切**：`TextArea` / `TextInput` 即使 `backgroundColor(Transparent)` 仍保留 ArkUI **默认圆角**，文字渲染被圆角矩形裁剪（配合 `padding(0)` 首末字符直接缺失）→ 两个输入控件都加 `.borderRadius(0)`，留白改由自身 `padding`（左/右 `Space.lg`、上下 10）提供，并去掉外层 `margin`。实测「添加记忆」与「修改记忆」两种弹窗的中文/长串文本左右留白正常、首末字符完整（截图逐帧核对）。


3. **「换到新的一段」与上方页签间距过小**：RN 的换段卡带 `marginTop: 14`（`style={[styles.dropdown, { marginTop: 14 }]}`），本批重写时漏掉，实测页签底 → 卡片顶只有 ~2vp。补 `.margin({ top: 14 })` 后实测 16vp。
4. **（顺带修掉）应用反复「退回桌面」的真实原因**：`EntryAbility.onWindowStageDestroy` 里 `mainWindow.off('avoidAreaChange', …)` 在窗口已被系统销毁时抛 `1300002 The window is not created or destroyed`，未捕获 → 整个进程 **jscrash**（`faultlogger/jscrash-*.log`，栈指向 `EntryAbility.ets:182`）。之前一度误判为模拟器 GC —— 排查「应用自己没了」必须同时看 **jscrash** 与 appfreeze。修法：`off()` 包 try/catch（窗口监听随窗口消亡，清不掉也无害），失败只记 warn。
5. **「换到新的一段」后历史清空很慢**：`BotDetailsPage.startNewPart` 成功后只 `store.refresh()` + `pop()`，ChatPage 仍停在旧段，要等下一次 15s 轮询才切到新段（RN 靠 `Chat.tsx:553-557` 的 `archived` effect 立刻 `latest()`）。修法：ChatPage 增 `@Monitor('store.team')` → Bot 的 `sessionId` 与页面不一致且页面段已被归档（`pageArchived`）时**立即** `refresh(generation)`；实测点完 1 秒内即显示新段。
6. **新的一段没有任何消息展示、也没有「加载更早」**：空态分支的条件只判 `items/pending/stream/tail` 全空就整块渲染空态，把 List 连同顶部「加载更早」入口一起吞掉（新段的 `cursor` 非空，本可回看上一段）。修法：空态分支加 `&& !hasOlder()`；列表内新增一条空态提示项（「还没有消息」+「这是一段新的开始；往上翻可以继续看之前的内容」），对齐 RN「EmptyChat 绝对定位叠在列表上、Load earlier 仍可见」。实测：新段空态 + 顶部「加载更早」并存，连续点两次分别读回上一段与更早一段。
7. **「加载更早」点一下出消息慢 / 不能分页 / 永远不消失**（走查反馈）：host 一页往往是一整个 part（实测一页 37 条），原来一次全铺进 `LazyForEach` 要重排几十行、主线程卡住；另有两处语义错：① `hasOlder()` 读的是**最新页游标**，翻到底也不消失；② 空段（换段后未说话的 part）在 host 侧是一页空数组 + 游标退一段，只读一次会「点了没反应」。改法：(a) 取回的整页先入 `olderQueue`，每次上滑只露 `OLDER_CHUNK=12` 条、从队尾（离当前可见最近）取，队列空才再发 RPC；(b) 露出后按「露出前视口最上面那条消息」锚回（等价 RN `maintainVisibleContentPosition`），不足一屏自动续露；(c) 空段连读到有内容为止（`OLDER_HOP_LIMIT=8`）；(d) `hasOlder()` 改看翻页游标 + 新增 `olderExhausted`（上游用 `cursor:null` 表示到底，我们的 Parse 把 null 折叠成 undefined，会和「还没记游标」混掉，导致刷新反复重新落章、按钮反复出现并重读同一页）。实测：点一次即出最近一批；连续上滑 12→24→36 条分批露出；到最早一条后按钮消失；此后上滑只走 15s 轮询、不再重读同一页。
8. **低端机内存分档（图片缓存 / 列表预渲染）**：模拟器 4 GB（低档代理）实测 Total PSS 137.9~147.4 MB，其中三份图片 LRU 预算合计 **56 MB base64 全在 ArkTS 堆**、聊天列表 `.cachedCount(5)` 硬编码。新增 `common/DeviceTier.ets`（`hidebug.getSystemMemInfo().totalMem` ≤6 GB→low / 6–8 GB→medium / >8 GB→high，CPU 含 `8000`→low，探测失败退 medium；`byTier(low, mid, high)` 取档位值），图片预算低档 6/8/6 MB（合计 20 MB）、聊天列表 cachedCount 1/2/3。优雅降级：高档维持 1:1 原值，仅低/中档收缩。实测同场景 Total PSS 137.9→120.1 MB、arkts heap 20.3→14.5 MB；aa test 196/196。
9. **内存分档第二批（会话窗口 / 流式 store / 抽屉预渲染 / Web 预览）**：(a) `ChatWindowCache` 的 LRU 容量 16 → 按档位 4/8/16，且后台窗口 `older` 超 `byTier(80,160,400)` 行时**整段丢弃**并把 `olderCursor` 退回最新页 —— 半截裁剪会在翻页链上留下读不到的空洞，整段丢等价「缓存未命中」，宁可多读一次；(b) `StreamingStore.stores` 加容量 `byTier(4,6,8)` + 命中提升，淘汰只挑「文本空且无订阅者」（新增 `attached()`），在途流与页面挂着的实例不淘汰，避免 token 喂到另一个实例；(c) 抽屉 `List` 补 `cachedCount`；(d) `DocumentView.aboutToDisappear` 停掉在途加载（ArkWeb 无显式 destroy，引擎随组件卸载回收）。第二批是上限护栏，常态不可测（新进程 Total PSS 97.6 MB，多会话来回切后 139 MB）；aa test 196/196。

