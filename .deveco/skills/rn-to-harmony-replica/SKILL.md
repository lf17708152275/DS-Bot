---
name: rn-to-harmony-replica
description: DS-Bot 安卓（React Native）→ 鸿蒙（ArkTS/ArkUI）1:1 复刻的标准流程。当用户说「原始安卓项目更新了，继续复刻」「对齐新版安卓」「同步 0.4.x 到鸿蒙」「RN 迁移鸿蒙」「补功能缺口」或要求复刻/对拍/核对版本号时使用。含基线锁定、台账先行、ArkTS 适配手法、Node 直跑 RN 生成对拍期望值、构建与设备验证、版本号口径、分批提交规范。
---

# RN → HarmonyOS 1:1 复刻流程

本流程已在 DS-Bot 工程跑通（v0.4.7 → v0.4.12 全量同步，130 文件 / 58071 行 / 125 对拍用例）。
**照做即可保证不同 agent 产出同构、可验证、可回溯。**

## 0. 术语与路径

| 概念 | 值 |
|---|---|
| 鸿蒙工程根 | `E:/ai/DS_Bot`（`PROJECT_ROOT`） |
| 原安卓仓（**只读，绝不修改**） | `E:/ai/ds-bot/DS-Bot` |
| RN 手机端源码 | `<原仓>/mobile/src/` |
| RN 协议层 | `<原仓>/link/src/` |
| RN 桌面/共享 | `<原仓>/ds-bot/src/`（`shared/`、`deep-view/`、`client/`） |
| 台账 | `E:/ai/DS_Bot/docs/migration/`（00~06） |
| 规格 | `E:/ai/DS_Bot/spec/<feature>/`（spec/plan/tasks） |
| 对拍生成器 | `E:/ai/DS_Bot/tools/parity/gen-*.mjs`（+ 产出的 `*.json`） |
| hdc | `D:/Program Files/Huawei/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe`（**不在 PATH，必须用全路径**） |

## 1. 基线锁定（每次同步第一步，不可跳）

```powershell
cd E:\ai\ds-bot\DS-Bot
git log --oneline -1; git describe --tags
git show <tag>:ds-bot/package.json    # 取该 tag 的真实 version
git tag --list "v0.4.*" | Sort-Object
```

三件事必须分别记录，**不要混为一谈**：

1. **源码基线** = tag + commit（例：`v0.4.12` / `f45bf59c9`）→ 写进 `00-current-state` §1 与 `spec/`.
2. **手机 App 实际版本** = **APK 构建点**，不是 tag（见 §7）。
3. **旧基线** = 上次同步的 tag/commit（写进 `05-feature-parity` §1 基线历史与 `sync-baseline.notes`）。

判增量：`git rev-list --count <old>..<new>`、`git diff --shortstat <old> <new> -- mobile/src`，
并**按路径分域**统计（`mobile/`、`link/`、`ds-bot/src/shared/`、`ds-bot/src/deep-view/`、`ds-bot/src/client/`、`app/`）。
`app/` 是桌面端，与手机无关时可整批跳过，但要在 04 台账写明「不移植」。

## 2. 台账先行（先写文档，后写代码）

顺序固定：`05-feature-parity`（功能视角登记新行，标安卓引入版本）→ `03-contract-map`（新端点/深链/模块映射）→ 再动代码。
每实现一块，把 05 对应行翻状态并**写证据**（单测名 / 真机截图 / 对拍数），并在 `04-divergence-log` 追加 `D-0xx`。

`D-0xx` 条目格式（必须能独立回答「这是 bug 还是既定偏离」）：

```
### D-0xx：<一句话结论>
1. **依据**：RN 源文件:行号（关键实现点）
2. **差异**：鸿蒙做了什么、为什么不 1:1（平台限制 / 死代码 / 服务端模块）
3. **处置**：落在哪个文件、用什么手法
4. **验证**：单测 / 对拍 / 真机
5. **残留风险**：没验到的部分要诚实写
```

## 3. ArkTS 适配手法（RN → ArkTS 必用清单）

| RN / TS 写法 | ArkTS 写法 |
|---|---|
| `type A = B \| C`（判别联合） | 单 class + `kind: string` 判别字段；或同名 interface 分开 |
| 匿名对象字面量 | 具名 `class`（字段带默认值），或 `interface` + 显式类型变量 |
| `{ok:true}\|{error:string}` | class + `kind` 字段 + 工厂静态方法 |
| `obj as X` 取载荷 | 先转具名 Raw 类型 → 逐字段 `typeof` 校验 → 拷进严格模型 |
| `undefined` 作为键存在性 | 可选字段 / `''` 哨兵（要在文件头注明哨兵语义） |
| `index signature` / `obj[key]` | `Record<string, T>` + 带引号键 |
| 解构 / 展开 | 显式逐字段赋值 |
| 函数表达式 / 嵌套函数 | 提到文件作用域或 `static` 方法 |
| `@Component` 里的 getter | 普通方法（getter 会被 ArkTS 变换丢弃，运行时崩） |
| `useEffect` / `Animated` | `@Monitor` + `this.getUIContext().animateTo()` |
| React Context 的「注册/擦除」 | 普通 class 单例 + 显式调用的 registry（构造注入，别用 Context） |
| 图标（emoji/字符/`📌`） | `view/Icons.ets` 里 `Shape + Path` 自绘，或 `SymbolGlyph` |
| `getContext(this)` | `this.getUIContext().getHostContext()`（可能 undefined，判空） |
| `px2vp()` / `animateTo()` / `AlertDialog.show()` / `ActionSheet.show()` | `getUIContext().px2vp()` / `.animateTo()` / `.showAlertDialog()` / `.showActionSheet()` |
| `getStringSync(Resource)` | `getStringSync(r.id)` |
| 模块级函数里需要 px→vp | `display.getDefaultDisplaySync()` 的 `width / densityPixels` |

State 管理：**一个 struct 只用一个世代**。V1（`@Component` + `@State/@Prop/@Link`）与 V2（`@ComponentV2` + `@Local/@Param/@Event/@Monitor`）**绝不混用**。
高频调用的颜色/尺寸派生（如 `colors()`）必须做 key 缓存，否则 `build()` 里会重复重建数据表。

## 4. 对拍单测（唯一可信的 1:1 证据）

**做法：Node 直接跑 RN 源码产出期望值，鸿蒙侧只做断言。**

```
tools/parity/gen-<domain>-parity.mjs   # Node 24 直跑 <原仓>/mobile/src/**.ts(x) / ds-bot/src/shared/*.js
tools/parity/<domain>-parity.json      # 生成物（唯一期望值来源，入库）
entry/src/ohosTest/ets/test/<Domain>Parity.test.ets        # 断言
entry/src/ohosTest/ets/test/<Domain>ParityData.ets         # 大表时机械生成
entry/src/ohosTest/ets/test/List.test.ets                  # 必须注册新套件
```

- RN 源若含 React hook：用文本切片剥掉 hook 段，只跑纯函数段（本项目 `US1`/`US9`/`Followup` 都这么干）。
- 生成器要能重复跑：`node tools/parity/gen-xxx.mjs [RN_ROOT] [OUT]`，默认指向原仓与 `tools/parity/xxx.json`。
- **遍历顺序坑**：ArkTS 测试里手写的循环顺序必须与生成器完全一致（尤其布尔维度），
  否则会「期望 main 实际空」。优先做法是让测试按 JSON 记录逐条喂参断言，而不是依赖扁平数组下标。
- 对拍的价值是**发现真 bug**：本项目靠它修出 4 个实现缺陷（能力协商 `every()`、outbox 窗口
  `beforeSeq`、`URL.origin` 只读定型、`URLParams.get` 缺键非 null）。**对拍失败先怀疑实现，再怀疑用例。**

## 5. 构建与验证（固定顺序）

```powershell
# 1 静态检查（快，先跑）
#    arkts_check（fix 默认开）全工程 → 必须 0 error
# 2 构建
devecocli build
devecocli build --modules entry@ohosTest
# 3 部署冒烟
devecocli run --skip-build            # 期望 start ability successfully + Smoke: PASS
# 4 单测
$HDC="D:/Program Files/Huawei/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe"
& $HDC install -r entry\build\default\outputs\ohosTest\entry-ohosTest-signed.hap
& $HDC shell "aa test -b io.github.fei2411.dsbot -m entry_test -s unittest OpenHarmonyTestRunner -s timeout 300000"
# 期望末行：Tests run: <N>, Failure: 0, Error: 0, Pass: <N>
```

- **versionCode 降级会装不上**：若把版本号改小（如 401299 → 401199），先 `hdc uninstall io.github.fei2411.dsbot` 再装，否则 `install -r` 报错。
- 构建告警目标：**弃用类告警必须清零**（px2vp/animateTo/getContext/AlertDialog/ActionSheet/getStringSync）。
  剩余 `Function may throw exceptions` 是 SDK 调用点静态提示，可保留并如实记录，不要为了清零写一堆无意义 try/catch。

## 6. 收口（每次同步必做，缺一不可）

1. `docs/migration/00-current-state.md` §1 水位：**实测**文件数/行数/单测数/路由数/版本号
   （PowerShell 统计 `entry/src/main/ets/**/*.ets`；`it(` 计数用 `\bit\s*\(`）。
2. `docs/migration/sync-baseline.json`：`rnCommit / rnTag / date / demoEtsCount / demoEtsLines /
   routeCount / testCaseCount / appVersion / appVersionCode / notes`（改完用 `node -e JSON.parse` 校验，
   不要用 PowerShell `ConvertFrom-Json` 读中文文件——PS5.1 会按 ANSI 解码报错）。
3. `docs/migration/05-feature-parity.md` 状态位与证据、`04-divergence-log.md` 新 D 条目、`03-contract-map.md` 新端点。
4. `docs/migration/06-device-checklist-<version>.md`：真机用例（分组 + `［P0/P1/P2］` + `［需电脑端］/［需账号］/［需外网］`）。
5. **分批本地提交，默认不推送**（除非用户明确要求）：

```powershell
git add .gitignore tools/parity              # chore(repo)
git add docs spec                            # docs(migration)
git add entry/src/main/ets/link              # feat(link)
git add entry/src/main/ets/data entry/src/main/ets/services entry/src/main/ets/common   # feat(data)
git add entry/src/main/ets/view entry/src/main/ets/pages entry/src/main/ets/entryability entry/src/main/resources entry/src/main/module.json5  # feat(ui)
git add entry/src/ohosTest                   # test(parity)
git add AppScope/app.json5                   # chore(version)
```

提交信息写**为什么**不只写**改了什么**；跨多个 story 的共享文件（ChatPage/Models/Parse/TeamStore）
跟「主批量」一起提交，不要为了切分而拆 hunk。

## 7. 版本号口径（容易搞错，务必照做）

> **源码基线看 tag，版本号看 APK 构建点。**

上游 `release.yml` 的 `Decide Android APK build scope` 只在手机相关路径变更时才重打 APK：
`mobile/ | link/ | .github/gradle/ | ds-bot/src/shared/ | ds-bot/src/deep-view/(core|lang)/ |
deep-view 门面若干 | ds-bot/src/client/指定模块`，且**排除** `release-notes(-generated).json/js`。
未命中则发布页复用旧 APK 并标注 `*(unchanged since vX / 同 vX)*`。

因此：
- 版本号取值 = 下载页那一行**没有** `unchanged since` 的那个版本；
- `versionName` = 该构建点的 `ds-bot/package.json` version；
- `versionCode` = `((major*1000+minor)*1000+patch)*100 + 99`（release 恒 99，pre-release 用序号），
  公式源：`<原仓>/mobile/app.config.js`。
- 实测例：`v0.4.11 → v0.4.12 → v0.4.13` 期间 `mobile/` 零变更，线上 APK 一直是 v0.4.11 构建的，
  手机 App 显示 **0.4.11 / 401199**（详见 04 §D-085）。改版本号时 `AppScope/app.json5` 的
  `versionCode / versionName / buildVersion` 三处一起改，并在注释里写明口径。

## 8. 已知坑（踩过，别再踩）

- **编码**：不要用 PowerShell `Set-Content`/`Out-File` 写含中文的 md/json（会按 ANSI 写出乱码或截断字符，
  本项目 04 台账曾因此丢 2264 个字符）。用 `write`/`edit` 工具，或
  `[System.IO.File]::WriteAllText($p,$c,(New-Object System.Text.UTF8Encoding($false)))`。
- **读中文文件**：PowerShell `Get-Content` 默认 ANSI 会显示乱码，**文件本身可能没问题**；判定损坏看是否含 `U+FFFD`。
- **改 JSON 用索引赋值风险高**：数错一行就会重复键；改完必须 `node -e "JSON.parse(...)"` 验证。
- **ArkTS `url.URL.origin` 只读且解析期定型**：改 `protocol` 后再读 `origin` 拿不到新值 → 手工拼 `scheme + '//' + host`。
- **`URLParams.get()` 缺键不返回 `null`**：可能是空串/undefined → 统一收口成 `null` 再判断。
- **`Canvas`/`Path2D.roundRect` 等会抛异常**：包 try/catch，别让绘制失败拖垮整页。
- **模拟器 hdc 端口**：`devecocli run` 会自动拉起模拟器（如 `127.0.0.1:5555`）；`hdc` 不在 PATH，用全路径。
- **生成器别放仓库根**：统一放 `tools/parity/`，`.cache/` 等本地产物进 `.gitignore`。

## 9. 完成判定（全部满足才算一轮结束）

- [ ] 基线三件套记录完整（源码 tag/commit、旧基线、APK 构建点版本）
- [ ] 05/03/04 台账更新，每个新行为都有对应 D 条目或 ✅ 证据
- [ ] `arkts_check` 全工程 0 error
- [ ] `devecocli build` + `build --modules entry@ohosTest` 均 BUILD SUCCESSFUL
- [ ] 部署 Smoke PASS
- [ ] `aa test` 全绿（Failure 0 / Error 0），新套件已注册进 `List.test`
- [ ] `00-current-state` / `sync-baseline` 水位为**实测值**
- [ ] `06-device-checklist` 覆盖本轮新功能（含 P0 冒烟与外部依赖标注）
- [ ] 工作区干净、按分层分批 commit（未推送）
- [ ] 未移植/未验证项在 04 里写明原因与残留风险

## 10. 反模式（不要做）

- ❌ 改原安卓仓（只读）。
- ❌ 凭记忆写 RN 行为 —— 一律 `git show <tag>:<file>` 或直接读工作区文件核实。
- ❌ 首个提交就把几十个文件混在一起（无法回溯）。
- ❌ 为了「看起来完成」把未移植项写成已完成；D 条目里的诚实度就是后续维护成本。
- ❌ 用 UI 截图代替对拍 —— 截图只能证明「没崩」，等价性靠 Node 跑 RN 的期望值。
- ❌ 在没有设备的情况下声称单测通过。
