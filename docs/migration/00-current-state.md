# 00 · 当前状态卡

> 一眼看清「迁到哪了」。事实源只有两份：
> **`04-divergence-log.md`**（差异台账，判断某处算 bug 还是既定偏离）和 **本文**（结构与水位）；
> **`05-feature-parity.md`** 是功能视角的复刻清单（已完成 / 部分 / 未开始 / 平台降级 / 不做），后续安卓迭代先补该表。
> 历史批次报告已删除 —— 结论都收敛进了这两份。

**更新时间**：2026-12-17（GMT+8，v0.4.12 同步批次验证收口） · **方向**：Android（React Native）→ HarmonyOS NEXT（ArkTS/ArkUI）
**当前方针**：**一比一复刻 RN**，不再自造 UI。

> ⚠️ **签名材料不入库**：`build-profile.json5` 的 `signingConfigs` 段已摘掉（它与本机
> `.sign/sign-config.json5` 重复，且含明文 `keyPassword` / `storePassword` 和本机绝对路径
> `C:\Users\long\.ohos\config\…`）。摘掉后构建**照常产出签名包** —— hvigor 在两者同名冲突时以
> `.sign/sign-config.json5` 为准，所以 `build-profile.json5` 那段纯属冗余。
> `.sign/` 已被根 `.gitignore` 忽略；**上架用的正式证书绝不能落在工程目录里**。

---

## 1. 水位

| 项 | 值 |
|---|---|
| 安卓仓库 | `E:/ai/ds-bot/DS-Bot`（不是 `E:/ai/ds-bot`） |
| 基线 commit | `f45bf59c9820616ed0d774d96eb2dc28f51a9288`（tag `v0.4.12`，2026-12-16 起同步批次基线；旧基线 `75ad7f7bd` / `v0.4.7`） |
| 鸿蒙版本号 | **`0.4.11` / `401199`**（2026-12-17 校正：跟随**手机 App 实际构建点**而非仓库 tag —— 安卓发布流程只在 mobile/link 等手机相关代码变更时重打 APK，`v0.4.11→v0.4.12→v0.4.13` 手机端零变更，线上 APK 一直是 v0.4.11 构建的，`pack.info` 实测 `{code=401199; name=0.4.11}`；详见 04 §D-085） |
| 鸿蒙 `entry` | **117** 个 `.ets` / 49234 行（主模块；2026-12-17 验证批次后实测，较 T042 收口时 +9 文件：`view/Icons.ets`/`data/SidebarOrder.ets`/`data/InlineViews.ets`/`data/Seen.ets`/`data/ReleaseNotes.ets`/`data/ReleaseNotesData.ets`/`services/AppUpdate.ets`/`view/ReleaseNotesSheet.ets`/`common/ThemePalette.ets`） |
| 路由（`router_map.json`） | **28 条**（+Account，T036） |
| 单测（`ohosTest`） | **118 个用例**（13 个文件，全静态声明；设备 `aa test` 实测 **118 run / 0 Failure / 0 Error**，2026-12-17 验证批次。分布：Parity 28 / LinkParity 20 / US1Parity 15 / US3Parity 12 / US9Parity 12 / CloudAuthParity 11 / CryptoKAT 7 / LinkCrypto 4 / US2Parity 4 / SidebarOrderParity 4 / AlgorithmProbe 1） |
| 形态 | 可编译、可装模拟器；主链路（配对 → 加密链路 → 团队/会话 → 通知 → 管理台 → 云端登录）已通 |
| 签名 | **已配** `signingConfig: default`（debug profile 来自本机 `.sign/`，产 `entry-default-signed.hap`）；仓库**不含**签名材料 |


---

## 2. 结构（与 RN 一一对应）

```
Index                                  App.tsx:238-244
└─ 未配对 → PairView                     Pair
└─ 已配对 → AppDrawer(Navigation)        ShellB: Drawer + Stack
   ├─ 根内容 = ChatPageInternal          Stack.Screen "Chat"（栈底，不是 tab）
   ├─ 抽屉 = DrawerContent + SidebarList  ShellB DrawerContent + TeamList
   └─ push：BotDetails/BotEdit/GroupDetails/GroupSettings/
            Memory/Schedules/Folder/BotUsage/Secrets/BotBrowser/Side
   └─ 覆盖层（自建 sheet）：Settings / Needs / BotNew / GroupNew
                              Stack.Group presentation:'modal'
```

- **没有底部 tab**。会话是栈底，团队列表在抽屉里（D-018 已废止）。
- **四个 modal 页从底部升起**，各自带 `SheetHeader`（设置 / 需要你：标题 + 完成；
  新建成员 / 新建群聊：取消 + 标题 + 创建）。实现见 `common/SheetParam.ets` +
  `Index.sheetHost()`：独立 `NavPathStack` + `TransitionEffect.move(BOTTOM)`。
- **设置内部是独立栈**（RN `SettingsStack`）：`Settings` 根屏在覆盖层栈上，
  `SetProviders / TeamUsage / Computers …` 往里 push，返回键逐层退。

### 文件分工

| 目录 | 内容 |
|---|---|
| `data/` | `Models` / `Parse` / `Store` / `TeamStore` / `Connection` / `Pending` / `LongFile` / `api/*` |
| `link/` | Noise IK、帧、传输、RPC（与 RN `connection.ts` 对齐） |
| `common/` | `Theme` / `AppState` / `Formula` / `EnterKey` / `SheetParam` / `Characters` / `DeepLink` / `FilePick` / `DocxText` |
| `services/` | `FileFetcher` / `NoticeCenter` / `DocxPreview` / `UpdateService` … |
| `view/` | `AppDrawer` / `DrawerContent` / `SidebarList` / `SheetHeader` / `Composer` / `Dock` / `DockCards` / `ChatItems` / `ShownView` / `Markdown` / `Avatar` / `CharacterMark` / `RoomAvatar` / `MgmtUI` |
| `pages/` | `Index` / `ChatPage` / `PairPage` / `ComputersPage` / `NeedsYouPage` / `SidePage` / `settings/*` / `mgmt/*` |

---

## 3. 差异台账（详见 `04-divergence-log.md`）

| 类别 | 条目 | 处理 |
|---|---|---|
| **平台限制**（鸿蒙做不到） | D-001～D-007 | 已定，安卓更新时**不用跟** |
| **真移植**（不是占位） | D-008 公式引擎 | 已定 |
| **已废止的自造 UI** | D-018/020/021/022/023/024/025 | **全部回滚到 RN 原样**，见台账末尾「一比一复刻回滚」 |
| **本轮补齐** | D-009～D-013、D-015、D-017、D-027、D-028 | **已落**，见 §4 |
| **仍是缺口** | 端到端复验（附件 / 断网回补 / 浏览器画面） | 需电脑端配合，见 §7 |

---

## 4. 本轮补齐的缺口（12-06 第二批 ～ 第四批）

| # | 缺口 | 落点 | 验证 |
|---|---|---|---|
| 1 | **头像图形化**（D-012） | `common/Characters.ets`（23 个角色表 + 形状/颜色派生 + fnv1a）+ `view/CharacterMark.ets`（Canvas 重画 SVG 剪影，眼睛 `destination-out` 挖真透明）+ `view/RoomAvatar.ets`（群头像拼座） | 装机截图：抽屉 / 成员页 5×4 形状格 / 群头像 |
| 2 | **Markdown 表格 / 图片 / 内联**（D-010） | `view/Markdown.ets` 重写：GFM 表格、独立图片（`markdown-image` → data URI）、任务列表、`~~删除线~~`、`***粗斜***`、嵌套列表 `• ◦ ▪`、有序列表按起点重排 | 自检块逐项截图（已删）+ `MarkdownParity` 单测 |
| 3 | **附件三端点接上调用点**（D-013） | 选图 → `stage-image` → `send(images)`（Composer/ChatPage）；附件点按 → `file-text`「读取全文」→ 阅读器；markdown 图片 → `markdown-image` | 编译 + `LongFileParity` 单测；端到端待电脑端发文件 |
| 4 | **docx 预览**（D-009） | `common/DocxText.ets`（WordprocessingML → Markdown 纯函数）+ `services/DocxPreview.ets`（`zlib.decompressFile` 解 zip）；阅读器对 `.docx` 走 `MarkdownView` | **真机管线单测**（造 zip → 解压 → 读正文） |
| 5 | **深链**（D-011） | `module.json5` 注册 `dsbot` scheme；`common/DeepLink.ets` + `EntryAbility.onCreate/onNewWant` + `AppState.deliverLink` 回调直投（避开 `@Monitor` 不响应 `onNewWant` 的坑） | 冷/热启动 `aa start -U dsbot://open?kind=needs` 均直达 |
| 6 | **已读游标持久化**（D-015） | `services/NoticeCenter.ets`：`SecureStore` 存 `SEEN_KEY`，节流 3s 落盘，启动先恢复再轮询 | 编译 + 逻辑注释；重启回归待电脑端 |
| 7 | **对拍单测**（D-017） | `ohosTest/.../Parity.test.ets`（25 例）：角色派生 23 行、墨色 19×2、深链 12 条、回车矩阵、长文标记、Markdown 块/行内。期望值由 **Node 直接跑 RN 源码**生成 | `aa test` 51/51 通过 |
| 8 | **管理页逐页核对** | `BotEdit` 去掉 RN 放在详情页的「权限 / 工作目录」，分组顺序改成 RN 的 资料→形状→颜色→照片→模型→指令→隐私→主成员→能力→成员；`BotDetails` 去掉自造的「能力 / 浏览器 / 危险操作」三组；`GroupDetails` 去掉「进入群聊」按钮、成员行箭头，空公告改居中文案；`GroupSettings` 「群工作目录」→「工作目录」 | 编译 + 与 `manage.tsx` 逐段对读 |
| 9 | **「添加 DSH Agent」失败回显**（D-016 / `03 §D-5`） | `pages/Index.ets` 的新建弹层：入口原本就在，补上 RN 的两处细节 —— 失败**不关弹层**并在底部留红字（原来 `catch` 是空的）、进行中行置灰 + 行尾 `LoadingProgress` | 编译 + 装机启动正常；失败分支需电脑端拒绝才复现，按 Code Review 收 |

### 本轮修掉的（12-06 第三批：配对成功后的联调）

| # | 现象 | 落点 | 验证 |
|---|---|---|---|
| 10 | **问询卡片收不起来** | `view/Dock.ets` 加 `manual` 标记（`''` 既能表示「没手选」也能表示「已收起」，靠它区分）；点已展开的标题 = 真的收起 | 真机：点标题三选项收起、再点展开 |
| 11 | **发送按钮空白** | `view/Composer.ets`：`Button('↑')` → `Stack + SymbolGlyph(sys.symbol.arrow_up)`；忙线态 `ellipsis_message` | 真机截图：箭头可见，空草稿时 0.35 透明 |
| 12 | **「＋」改文件系统** | 新建 `common/FilePick.ets`（`DocumentViewPicker` + 分块读，上限 16 MB）；图片压 2048 JPEG → `stage-image`，其余 → `stage-file` → `send.files[]`；删除 `common/ImagePick.ets` | 真机：`attach-test.txt` 与 `test-shot.png` 各发一条，回显正常 |
| 13 | **附件图恒为空**（三个叠加 bug） | ① `parseImageBlob` 补读 `data`（`image` 端点字段名与 `markdown-image` 不同）；② `PhotoCell`/`FileCell` 改 `@ObservedV2` + `@Trace`；③ `ChatBubble` 补 `sessionId` 参数并从 `ChatPage` 传入（原来一直空） | 真机：缩略图、点开原图、分享/打开/收起全通 |
| 14 | **用户气泡里的附件白卡溢出** | `view/ChatItems.ets`：附件行/大图/按钮行去掉百分比宽度，改内容宽 + `constraintSize` 上限；白卡固定 `card` 底 + `line` 描边（RN `items.tsx:105`） | 真机截图：白卡与气泡左右对齐 |

| 15 | **通知回补**（D-015 的另一半） | `services/NoticeCenter.ets`：新增 `CursorTransport`（`notices` 按 `{boot, since}` 拉回补、处理 `reset`/换 `boot`、按电脑持久化 `dsbot.notice.cursor`）+ `RoutingTransport`（有 `notices` 能力走回补，否则/连续失败退回状态轮询，两者互斥） | 装机：日志 `notice transport: notices catch-up`，`call notices ok` 每 5s 一次；重启后游标从盘上恢复（`boot=8213… seq=1`） |
| 16 | **管理八页视觉对齐**（D-027） | Memory（居中弹层编辑、去掉自造标题/页脚、`N 条`、`×` 走确认弹窗）/ Folder（统一「工作文件夹」、RN 文案、去掉自造说明）/ Schedules（「定时任务」、36 圆星期钮、CTA 出卡、删除不二次确认）/ Secrets（「密钥/添加」、确认弹窗、CTA 出卡）/ BotUsage（三组立即可见、`—` 占位）/ BotBrowser（**恢复真实画面**：PixelMap + 2s）/ BotNew（去掉头像下名字、名字/形象/颜色）/ GroupNew（成员组无计数、圆形勾选） | `assembleHap` + 逐段对读 `manage.tsx`；`aa test` 51/51 |
| 17 | **Gate 收敛** | `memory-add/edit/forget`、`schedule-create/delete/pause` 不再走指纹门控 —— RN `team/gated.ts` 的 `GATED` 集合里没有这些端点；密钥相关保留 | 同上（编译 + 单测） |

| 18 | **版本号与功能复刻台账**（D-028） | `AppScope/app.json5` 对齐安卓 `0.4.7 / 400799`（算法同 `mobile/app.config.js`）；新建 `05-feature-parity.md`，按 9 个域登记 100+ 功能点，标清已完成/部分/未开始/平台降级/不做，并给出 P0/P1/P2 Backlog 与安卓迭代同步流程 | `app.json5` 静态核对；后续每轮安卓迭代先更新 05，再改契约与代码 |
| 19 | **状态栏/底部与页面背景不融合**（D-031） | 系统栏由透明改**实色跟随顶层页面**（`AppState.surface` / `systemBarColor()`）；`EntryAbility` 增 `onConfigurationUpdate` 处理系统深浅色，`Index` 增 `syncSurface()` 跟随主题/抽屉开合；根布局背景同色 | 像素采样：浅色抽屉、深色会话、深色抽屉、深色设置四种场景，状态栏·主体·底部三段同色；`aa test` 51/51（详见 04 §5） |
| 20 | **抽屉底部手势区暗带**（D-032） | `view/AppDrawer.ets` 移除面板 `.shadow(radius:24)` —— 全向高斯扩散向下溢出 `safeBottom`，叠在手势区实色上成一条渐隐暗带；层次改由 RN 的 32% 遮罩承担 | 逐行像素采样：浅色抽屉偏离行 19→**0**（全屏 `#F0F1F5`）、深色抽屉 `y=5…2823` 恒定 `#1B1F28`；`aa test` 51/51（详见 04 §6） |
| 21 | **设置页交互收口**（D-033 / D-034） | 分段行 `@Builder` → `@ComponentV2 SettingsSegmented`（`@Param value` 直接读 `@Trace`），修外观/语言/回车发送选中色块不刷新；「电脑」路由回传 `SheetParam`，`addComputer()` 置 `app.pairing` 后收起覆盖层，修「添加电脑」无响应 | 像素：切浅色后选中块 `#171A21(深色档) → #FFFFFF(浅色档)`；控件树：添加电脑后进入配对页、取消回会话页；`uitest` 逐个点开设置页 **11 个入口**全部有响应；`aa test` 51/51（详见 04 §7） |
| 22 | **设置页输入框 + 服务商色块 + 用量页 1:1**（D-035 / D-036 / D-037） | ① `ProvidersPage` 的 `chip` / `textAction` 组件化，修「已知服务商点击色块不刷新 / 添加按钮不亮」；② 输入控件统一 RN `LabeledInput` 版式并显式 `placeholderColor(sub)`，修深色 placeholder 暗纹；③ `TeamUsagePage` 按 `usage.tsx` 重写，补回堆叠柱状图 / 53 周热力格 / Bots·Other·Models 排行，删除自造的「按类型」「明细」 | `assembleHap` BUILD SUCCESSFUL；**22:11 装机复验通过**：色块 `#23262D→#69A4B4` +「添加」亮青可用、深色输入框 1px 边框 + 清晰 placeholder、用量页柱状图/热力格/排行齐且范围与 By 切换均刷新；`aa test` 51/51、hilog 无 error（详见 04 §8） |
| 23 | **设置其余入口输入框暗纹**（D-038） | D-036 只覆盖了 3 处，其余 12 处输入控件全漏 `placeholderColor`。脚本审计全工程 25 处输入控件后补齐：`mgmt/{SecretsPage×2, MemoryPage×3, SchedulesPage×6, FolderPage×1, BotNewPage×1}` + `PairPage` / `Composer` 的 `ink2`→`sub`。RN 侧这些本就是**无边框行内输入**，只需 `placeholderTextColor={p.ink3}`，**不加边框** | `assembleHap` BUILD SUCCESSFUL；深色实测四页占位文字像素主色 密钥 `#9299A3` / 定时 `#9097A1` / 记忆 `#8F95A1` / 新建成员 `#8F96A0`，均贴合 `sub` 深色值 `#8E98A6`；卡片底恒 `#171A21` 无暗纹；`aa test` 51/51、hilog 无 error（详见 04 §9） |
| 24 | **侧聊页顶部双层标题 / 暗字**（D-039） | `SidePage` 已自绘头部却仍叠 `.title('侧聊')` —— `NavDestination` 原生标题栏**不跟应用内主题**，深色下标题文字与背景同处 `#101115` 级。删 `.title()`、加 `.hideTitleBar(true)`（项目里其他自绘头部页都这么写，本页唯一漏）、补 RN 的返回箭头（`ink2` 40×40）与 Bot 头像（`AvatarView` 28） | 改前原生栏文字区**亮像素 0**（完全不可分）；改后头部上方空白带纯 `#171A21` 无残留，箭头 `#959DA8`=ink2、`Chief` `#E8EBF2`=ink、副标题 `#9197A7`=sub；返回箭头点按实测回到会话页；`aa test` 51/51、hilog 无 error（详见 04 §10） |
| 25 | **设置-电脑页返回图标与侧聊页不统一**（D-040） | `ComputersPage.backRow()` 用 `SymbolGlyph(chevron_left)` + `FontSize.body`(17) + 仅 `constraintSize` 下限 44 + 头部左右 `Space.sm`，与 D-039 刚按 RN 补齐的侧聊页 `Text('‹')` 不是同一套。改为 `Text('‹')` + `fontSize(28)` + 固定 `40×40` + `textAlign(Center)` + `ink2`，头部左右 `Space.sm`→`Space.lg`、右侧占位 `44`→`40` | 控件树实测：两页箭头框**同为 `x=56..196`、140×140**（= 40vp，density 3.5），横向左缘与大小完全一致；电脑页箭头字形 `x=112..139` 主色 `#9DA7B1`=ink2；纵向差 7px 来自两页头部高度不同（自适应 56vp vs 固定 52），不影响横向对齐；点 `[126,227]` 实测回到设置首页；`aa test` 51/51（详见 04 §11） |
| 26 | **全仓静态检查与冗余清理**（D-041） | 工程**非 git 仓库**，先备份到 `E:\ai\DS_Bot_backup_20261206_2313`。清理：未使用 import 21 处、纯别名包装 4、未用工具函数 11、自检链 4、死类 4、死常量 12、死私有成员 6、死组件 `ChipDot`、死文件 4（`I18n.ets` / `QR.ets` / `QRTest` / 模板 `Ability.test`）、`testTag` 模板残留 17 处、死资源 151 项、连带死符号 4。**「完整实现但无人调用」逐个对照 RN 区分死代码与漏接入口**（如 `toggleMain` RN 侧在编辑页、鸿蒙已实现 → 冗余） | `assembleHap` BUILD SUCCESSFUL；三轮扫描收敛（未使用 import 21→0、死导出 51→0、未使用私有 6→0）；`aa test` **40/40**；装机深色会话页正常、通知轮询正常。规模 91→**89** 文件 / 36515→**35448** 行，资源 227→**42** 项（详见 04 §12） |
| 27 | **非代码文档与配置审计**（D-042） | 只读盘点后按用户决策动手。**台账过期 10 处**（水位 91→89、单测 51→40、签名「未配」→已配、`common/QR` 残留、`I18n.ets` 目标、`§A.3` 组件数、`§D-10` 关闭、H-13/H-15、backlog、占位包名）；**`.shared` 残留 12 项**（调试输出 / 脚本 / 截图 / 空目录）+ README 两处指向不存在文件；`deviceTypes` 去掉 `wearable`；`allowToBackupRestore` → false（防配对密钥随备份迁移）；两个 `oh-package.json5` 填描述；删空 `local.properties`；`.gitignore` 补 `/.sign` `/.shared` `/.workbuddy`；**应用图标改用安卓品牌蓝鲸**（删 `entry` 侧重复份，统一到 AppScope） | 主模块与 ohosTest 均 BUILD SUCCESSFUL；`aa test` **40/40**；装包启动正常；打包产物核对 `deviceTypes: ["phone","tablet"]`、`allowToBackupRestore: false`；桌面实见蓝鲸图标。**代码零改动**（89 / 35448 不变）（详见 04 §13） |
> 判断某处算 bug 还是既定偏离：先看台账的「决策」列。写 `平台限制` 的不用跟；
> 写 `产品决策` / `待定` 的每轮复核。

---

## 5. 构建 / 装机

```bash
cd E:/ai/DS_Bot
DEVECO_SDK_HOME="D:/Program Files/Huawei/DevEco Studio/sdk" \
node "D:/Program Files/Huawei/DevEco Studio/tools/hvigor/bin/hvigorw.js" \
  assembleHap --mode module -p product=default --no-daemon

HDC="D:/Program Files/Huawei/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe"
"$HDC" install -r entry/build/default/outputs/default/entry-default-unsigned.hap
"$HDC" shell "aa force-stop io.github.fei2411.dsbot; aa start -a EntryAbility -b io.github.fei2411.dsbot"
"$HDC" shell "uitest dumpLayout -p /data/local/tmp/x.json"   # 真实 bounds
"$HDC" shell "snapshot_display -f /data/local/tmp/s.jpeg"    # 截图
```

**取截图 / 布局文件**：`base64 /data/local/tmp/x.jpeg` 后必须 `tr -d '\r\n'` 再 `base64 -d`。
或在 `MSYS2_ARG_CONV_EXCL="*"` 下用相对路径 `hdc file recv /data/local/tmp/s.jpeg s.jpeg`。
**装包**一律用 `entry-default-signed.hap`：先装过签名包后，再装 unsigned 会报
`install sign info inconsistent`，而 `uninstall` 会连带清掉配对数据（**别轻易卸载**）。
若新包 `versionCode` 低于已装包（如本次从 `1000000` 对齐到 `400799`），`hdc install -r` 会报
`install version downgrade`；用底层 `bm install -r -d` 允许降级覆盖，**保留应用数据**：

```bash
export MSYS2_ARG_CONV_EXCL="*"   # 避免 /data/local/tmp 被 MSYS 改写
hdc file send entry-default-signed.hap /data/local/tmp/entry-default-signed.hap
hdc shell "bm install -r -d -p /data/local/tmp/entry-default-signed.hap"
```

### 跑单测

```bash
"$HDC" install -r entry/build/default/outputs/ohosTest/entry-ohosTest-signed.hap
"$HDC" shell "aa test -b io.github.fei2411.dsbot -m entry_test -s unittest OpenHarmonyTestRunner -s timeout 180000"
```

期望末行：`Tests run: 118, Failure: 0, Error: 0, Pass: 118`（2026-12-17 验证批次实测口径；历史值：T042 收口 102、D-041 清理后 40、再早 51）。

---

## 6. 踩坑记录（ArkUI）

- **自绘图标别用 `Shape`+`viewPort`**（D-087）：`Path.commands` 的坐标单位是 **px**（不是 vp），
  照抄 SVG 的 viewBox 数字会小到像色点；`Path` 默认还带黑色填充与 1px 黑描边。
  正确做法：`scalePathCommands(cmds, vp2px(size)/viewBox)` + 描边图标 `.fill(Color.Transparent)`、
  实心图标 `.strokeWidth(0)`；多色/多层用 `Stack` 重叠（`Column` 会竖排）。
  统一封装在 `view/Icons.ets`（`StrokeIcon` / `FillIcon`）。
- **`rgba()` 的 alpha 必须带前导 0**：`rgba(119,119,119,.09)`（RN 常见写法）ArkUI 不认，会**静默回落成透明**，
  表现为「背景/轨道整块消失」而不报错。RN 源码里照抄的颜色字面量要统一过一遍 `rgba(hex, 0.09)` 规范化（D-086）。
- **弃用 API 一律用 UIContext 版本**（2026-12-17 全量清理，构建弃用告警归零）：全局 `px2vp()` → `this.getUIContext().px2vp()`；模块级/Ability 内无 `this` 时用 `display.getDefaultDisplaySync()` 的 `width / densityPixels` 等价换算（Ability 内封装 `toVp()`）；全局 `animateTo()` → `this.getUIContext().animateTo()`；`getContext(this)` → `this.getUIContext().getHostContext()`（可能 undefined，必须判空）；`AlertDialog.show()` → `this.getUIContext().showAlertDialog()`；`ActionSheet.show()` → `this.getUIContext().showActionSheet()`；`resourceManager.getStringSync(Resource)` → `getStringSync(r.id)`。
- `Stack` 不支持 `.justifyContent()`。
- V2 组件的 `@Param width` 与内置 `width` 属性冲突 → 改名（如 `panelWidth`）。
- `LengthMetrics` 必须从 `@kit.ArkUI` 显式导入。
- `Scroll` 默认把内容按 **Center** 放置，不足一屏会垂直居中 → 需要 `.align(Alignment.Top)`。
- `Grid` 只给 `columnsTemplate` + 固定高度，会把一行拉满整块高度 → 改用 `Flex({ wrap: Wrap })` + `aspectRatio(1)`。
- 自带头部的 `NavDestination` 必须 `.hideTitleBar(true)`，否则系统标题栏 + 自绘头部 = 双头。
- `@Styles` 里不能读 `this` 的状态；需要主题色时直接内联属性。
- 折叠 `for` 里 `if` 的 `ForEach` 索引参数要显式声明 `(item, index)`，否则 `index` 不可用。
- `buildContentCover`/`bindContentCover` 的 `isShow` 用普通 `@Local` 也能闭合，靠 `onDisappear` 回写即可。
- `zlib.decompressFile` 两个坑：**只认 `.zip` 扩展名**（`.docx` 要先复制成 `.zip`）；**目标目录必须已存在**，否则报 `BusinessError 900002`。
- `fs.mkdirSync(path, true)` 对已存在目录可能抛 `File exists`；`fs.accessSync` 判存在不可靠 → 直接 `try { mkdirSync(path, true) } catch {}`。
- `@Monitor` 在 `onNewWant`（热启动）时机不触发：跨进程事件用「回调直投」（`AppState.bindLinkHandler`）而不是状态监听。
- `parseImageBlob`：`image` 端点回的是 `{mime, data}`、`markdown-image` 回的是 `{mime, bytes, size, rev}` —— **两个字段名都要认**，只读 `bytes` 会让附件图恒为空串（症状是气泡里只有「…」或空白）。
- `ForEach` 的 key 不变就不会重建 item：状态类（`PhotoCell` / `FileCell`）必须是 `@ObservedV2` + `@Trace`，否则「异步到货」的字段（缩略图、下载进度）改了也不重绘。
- 百分比宽度（`width('100%')`）在「宽度由内容撑」的容器里会退化成**父级可用宽**，并绕过外层 `constraintSize(maxWidth)` —— 用户气泡曾被附件行顶到比气泡还宽。这类子项一律改「内容宽 + 显式上限」（`constraintSize({maxWidth: N})` 或 `bubbleInnerWidth()`）。
- `Button('↑')` 这类**字符图标**在设备字体缺字形时会画成空白，图标一律走 `SymbolGlyph($r('sys.symbol.xxx'))`（`arrow_up` / `doc_text` / `ellipsis_message` 都在 `sys.symbol` 里）。
- `DocumentViewPicker`（`@kit.CoreFileKit`）返回的是 `file://docs/...` uri，可直接 `fs.openSync(uri, READ_ONLY)`；大文件要**循环 `readSync` 分块读**，`fs.statSync(file.fd).size` 拿长度。
- 自定义组件（`MgmtCard() { … }`）后面**不能**直接链通用属性（`.width()` 会被当成找不到的标识符）：要么把属性写在组件根上，要么外面再包一层 `Column`。
- `ClickEvent` **没有** `stopPropagation()`；想做「点遮罩关闭」得用 `Stack` 分层（上层卡片吃掉点击），或只留显式「取消」按钮。
- `Palette` 只有 `ink / ink2 / sub`，**没有 `ink3`**（RN 的 `p.ink3` 对应这里的 `sub`）；写错会在编译期报 `Property 'ink3' does not exist`。
- `bindContentCover` 挂在 `NavDestination` 上（挂在内部 `Column` 上会把 `.title()` / `.scrollBar()` 这类属性接到错误的节点，编译器报一堆「Property does not exist on ColumnAttribute」）。
- 命令行 `hvigorw` 必须先有 `DEVECO_SDK_HOME=D:/Program Files/Huawei/DevEco Studio/sdk`，否则 `00303217 Invalid value of 'DEVECO_SDK_HOME'`。
- `feedListeners` 只回调**事件名**（`(event: string) => void`），拿不到 payload —— 所以通知不能靠 live `notice` 事件，v3.0 改为 `notices` 端点主动拉取。
- 沉浸式的状态栏（0–136px）和底部手势区是**系统窗口层**，应用根 `Stack` 从 `y=137` 才起：`expandSafeArea` 只影响绘制，改不了应用布局边界。透明系统栏露出的是**系统颜色模式**的窗口底色，而主题是**应用内**设置的，两者不同步就会在深色页留下浅色/黑色带；系统栏底色必须取应用主题实色，并随主题/系统深浅色/抽屉开合刷新（D-031）。
- ArkUI `.shadow(radius)` 是**全向**高斯扩散，不是 RN/Android 那种只朝右+底部的 elevation：沉浸式下它会向下溢出 `safeBottom`，在系统栏实色上叠出一条渐隐暗带（D-032）。`clip` 对独立绘制层的 shadow 不保证生效，别指望靠裁剪保留阴影。
- 沉浸式验收别只取 `0.002 / 0.03 / 0.5 / 0.98 / 0.997` 这类稀疏比例点 —— D-031 就是因为采样点全跳过了 `y≈2729–2755` 这条 20~30px 带子，误判「三段同色」。底部安全区要**逐行扫描**主色。
- ArkUI V2 的 `@Builder` **基本类型参数按值传递**：把 `app.themeMode` 之类 `@Trace` 字段当成 `@Builder` 的 `string` 参数传进去，字段变化不会刷新该 Builder 内部 UI（D-033）。需要随状态刷新的值，一律做成 `@ComponentV2` 的 `@Param`，由父 `build()` 直接求值；只有常量标签才能走 `@Builder` 参数。
- `Index` 的设置/配对等 `sheetHost` 是**不透明全屏覆盖层**：子页里想切到根层页面（如配对页），必须同时调 `SheetParam.onClose()` 收起覆盖层，只改 `hasComputer` / `pairing` 会被盖住，表现成「点了没反应」（D-034）。
- `TextInput` / `TextArea` **不显式设 `placeholderColor` 时**，深色模式下系统默认 placeholder 色暗到几乎看不见，看起来就是一条「暗纹」；叠加 `MgmtField` 原本「label 常驻 + 同文 placeholder」的无边框 `TextArea`，深色下等于两行暗字。修法：显式 `.placeholderColor(sub)`、补 1px 边框/圆角/内边距，并按 RN `LabeledInput` 语义「有值才浮 label」（D-036）。鸿蒙 `sub` 对应 RN `p.ink3`，**不要新增 `ink3` 字段**。
- 带 `@BuilderParam` 尾随闭包的自定义组件**不能链式挂 `.margin()` / `.width()` 等通用属性**（编译报 `Declaration or statement expected` / `Cannot find name 'margin'`）。卡片间距要么包一层容器，要么改成 `@Param` 传进去（D-037）。
- `@Param` 命名要避开 `CustomComponent` 的通用属性名：`enabled` 会编译报 `Property 'enabled' ... base type 'CustomComponent'`，改名 `usable` 之类（D-035）。
- D-033 的 `@Builder` 按值传参坑同样命中 `chip(selected)` / `textAction(enabled)`：任何随 `@Trace` 变化的**选中态/可用态**都必须走 `@ComponentV2` 的 `@Param`，不能走 Builder 参数（D-035）。
- **修一处漏十处**：D-036 只改了 `MgmtField` / `SecretField` / `ConnectorsPage` 三处就报「已修」，实际全工程 25 处输入控件里有 12 处缺 `placeholderColor`。凡涉及「统一某类控件样式」的改动，收尾必须**脚本全量审计**而不是逐处手改（D-038）。
- RN 的行内输入（`manage.tsx` 各 `TextInput`）**本来就是无边框**的，只靠 `placeholderTextColor={p.ink3}`；鸿蒙侧补边框反而偏离原版。先读 RN 原样再决定加不加（D-038）。
- hdc 传绝对路径会被拼到当前工作目录上（`E:/ai/...` → `e:\ai\DS_Bot\E:/ai/...`），要么 `cd` 到工程根用相对路径，要么加 `MSYS_NO_PATHCONV=1`；`file pull` 在新版 hdc 里是 `file recv`。
- 会话页顶部**标题胶囊**才是 Bot 详情页入口（`ChatPage.openDetail`，对应 RN `ShellB.tsx:227` 的 `onPill`）；抽屉里点 Bot 名只是切会话。
- **`NavDestination.title()` 不跟应用内主题**：标题文字取系统默认色，主题是应用内设置时两者不同步，深色下标题会与背景同色变成一条看不见的暗字（D-039，与 D-031 系统栏同类）。凡自绘头部的页面一律 `.hideTitleBar(true)`，不要用 `.title()` —— 项目里 8 个页面都这么写，`SidePage` 是唯一漏的。
- 补 `AvatarView` 时注意参数名是 `avatarSize` 不是 `size`，且 `name` / `shape` / `color` / `tint` / `dark` 都要给；`lookShape(id, storedShape(bot.avatar))` / `lookColor(id, storedColor(bot.color))` 是项目既有取法。`bot()` 可能返回 `undefined`，字段要安全取值。

---

## 7. 还等决定的事（用户侧）

| 项 | 现状 | 需要什么 |
|---|---|---|
| 真机签名 | **已配** debug `signingConfig`（`.sign/sign-config.json5`），产签名 HAP；上架仍需正式证书 | 上架前换正式签名 |
| Push Kit | 挂待办 | 是否接华为推送换取离线秒级推送 |
| 附件端到端 | 三个端点都有调用点，单测覆盖了 docx 管线 | 电脑端发图/发文件再走一遍 |
| 通知回补端到端 | `notices` 已在真机每 5s 调用成功、游标重启可恢复 | 需要电脑端在手机断网/退后台时**造一条通知**，回来确认补弹且不重复 |
| 浏览器画面 | BotBrowser 已改为 PixelMap + 2s 刷新 | 需要电脑端有开着的 Bot 浏览器会话才能看到画面 |
| 配对数据 | 12-06 17:24 重装时被清（签名不一致 → 卸载重装） | 电脑端重新扫一次码，之后的端到端验证都依赖它 |
