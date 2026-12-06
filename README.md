# DS Bot · HarmonyOS NEXT 客户端

> 电脑端 [DS Bot](https://github.com/Fei-Craft/DS-Bot) 的**手机远程控制器**，HarmonyOS NEXT（ArkTS / ArkUI）原生实现。

![版本](https://img.shields.io/badge/版本-v0.4.7-blue) ![SDK](https://img.shields.io/badge/HarmonyOS-API_26-4D6BFE) ![许可](https://img.shields.io/badge/许可-Apache_2.0-green)

扫码与电脑端配对后，通过端到端加密链路（Noise IK）在手机上查看和指挥你的 Bot 团队：会话、群聊、定时任务、记忆、密钥、用量、通知。

---

## 与原项目的关系

**本项目是 [Fei-Craft/DS-Bot](https://github.com/Fei-Craft/DS-Bot) 的 HarmonyOS 移植版（衍生作品），不是官方发布，也不是 DeepSeek 官方产品。**

| | |
|---|---|
| 本仓库 | <https://github.com/lf17708152275/DS-Bot> |
| 原项目 | <https://github.com/Fei-Craft/DS-Bot> |
| 原项目许可 | Apache License 2.0 |
| 移植基线 | commit `75ad7f7bd45573c1ed2c9b58dcd41f790c9eb104`（tag `v0.4.7`） |
| 本项目许可 | **Apache License 2.0**（与原项目一致，见 [LICENSE](LICENSE) / [NOTICE](NOTICE)） |
| 包名 | `io.github.fei2411.dsbot` |
| 版本 | `0.4.7` / `400799`（对齐安卓端） |

需要说清楚的几点：

- **代码是重写的，不是拷贝的。** 原项目手机端是 React Native；本项目用 ArkTS / ArkUI 按同一套协议与同一套 UI 规格重新实现，**没有逐字复制原项目源码文件**。原实现是本项目的规格说明书。
- **协议与数据模型必须一致。** Noise IK 握手、帧格式、RPC 端点、模型字段都与安卓端对齐，否则无法与电脑端通信。协议实现的正确性由 `ohosTest` 里的密码学已知答案测试（KAT）和对拍测试保证。
- **应用图标沿用原项目品牌资源**（蓝鲸），来自 `mobile/assets/android-icon-*`，同样以 Apache 2.0 授权。
- **功能以原项目为准。** 本项目不做原项目没有的 UI；平台差异与降级都记在 `docs/migration/` 台账里。
- 原项目是独立社区项目，**与 DeepSeek 没有隶属、认可或赞助关系**；"DeepSeek"、"DeepSeek Harness"、"DSH" 是各自所有者的商标。

如果你只想用 DS Bot，请去原项目下载桌面应用或 DSH 插件——本仓库只提供鸿蒙手机端。

---

## 状态

| 项 | 值 |
|---|---|
| 主模块 | 89 个 `.ets` / 约 3.5 万行 |
| 路由 | 27 条（`router_map.json`） |
| 单测 | 40 个用例全绿（`ohosTest`） |
| 形态 | 可编译、可装模拟器；主链路（配对 → 加密链路 → 团队/会话 → 通知 → 管理台）已通 |
| 签名 | 仓库**不含**签名材料；需自行配置（见下） |

已实现：配对（扫码 / 深链）、Noise IK 加密链路与中转、团队与群聊、会话与附件、Markdown 渲染、docx 预览、通知轮询与回补、设置与八个管理页、深浅色主题、生物识别闸门。

尚未接入：Push Kit（当前是应用存活期内的轮询 + 本地通知，无离线推送）。

迁移进度、差异决策与功能复刻清单见 [`docs/migration/`](docs/migration/)：
`00-current-state.md`（水位与现状）、`03-contract-map.md`（契约对照）、`04-divergence-log.md`（差异台账）、`05-feature-parity.md`（功能复刻清单）、`10-platform-gaps-and-background.md`（平台限制与后台策略）。

---

## 构建

需要 [DevEco Studio](https://developer.huawei.com/consumer/cn/devenv/studio) 与 HarmonyOS SDK（API 26）。

```bash
# 命令行构建（Windows）
DEVECO_SDK_HOME="D:/Program Files/Huawei/DevEco Studio/sdk" \
node "D:/Program Files/Huawei/DevEco Studio/tools/hvigor/bin/hvigorw.js" \
  assembleHap --mode module -p product=default --no-daemon
```

产物：`entry/build/default/outputs/default/entry-default-signed.hap`

装包与启动：

```bash
HDC="D:/Program Files/Huawei/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe"
"$HDC" install -r entry/build/default/outputs/default/entry-default-signed.hap
"$HDC" shell "aa start -a EntryAbility -b io.github.fei2411.dsbot"
```

跑单测：

```bash
"$HDC" install -r entry/build/default/outputs/ohosTest/entry-ohosTest-signed.hap
"$HDC" shell "aa test -b io.github.fei2411.dsbot -m entry_test -s unittest OpenHarmonyTestRunner -s timeout 180000"
```

期望末行：`Tests run: 40, Failure: 0, Error: 0, Pass: 40`。

### 签名

仓库**不包含任何签名材料**。`build-profile.json5` 里的 `signingConfigs` 段已摘掉（它与本机 `.sign/sign-config.json5` 重复，且含明文口令与绝对路径）。

要产出签名包，二选一：

1. **DevEco 自动签名**（推荐）：`File → Project Structure → Signing Configs` 勾选 *Automatically generate signature*，登录华为账号。
2. **自备证书**：把 `signingConfigs` 写回 `build-profile.json5`，或放在本机 `.sign/sign-config.json5`（已被 `.gitignore` 忽略）。

> ⚠️ 签名口令、证书、profile 绝不能提交到版本库。上架用的正式证书同理。

---

## 结构

```
AppScope/                      应用级配置与图标
entry/src/main/ets/
  entryability/                EntryAbility（深链、主题、系统栏）
  link/                        Noise IK、帧、传输、RPC（对齐安卓 connection.ts）
  data/                        Models / Parse / Store / Connection / api/*
  services/                    NoticeCenter / FileFetcher / DocxPreview / UpdateService
  common/                      Theme / AppState / Formula / SheetParam / DeepLink / FilePick …
  view/                        AppDrawer / Composer / Dock / ChatItems / Markdown / Avatar …
  pages/                       Index / ChatPage / PairPage / settings/* / mgmt/*
entry/src/ohosTest/            密码学 KAT、链路、算法探针、对拍测试
docs/migration/                迁移台账（差异决策与功能复刻清单）
spec/                          早期 MVP 规格（历史文档）
```

UI 结构与安卓 RN 版一一对应：会话是栈底、团队列表在抽屉、四个 modal 页从底部升起、设置内部是独立栈。

---

## CI 与侧载

`.github/workflows/build.yml` 在每次推送 `main`、PR 和打 `v*` tag 时编译 HAP；打 tag 时自动发 Release。

**产出的未签名包无法直接安装** —— 这是鸿蒙的信任模型决定的，不是本项目的取舍：

- hdc 侧载只认「调试证书 + 调试 Profile」
- 调试 Profile **绑定包名和设备 UDID**，须登录华为账号在 AGC 生成
- 因此 CI 无法为任意设备预生成 Profile；发布证书签的包只能上架应用市场，hdc 同样被拒

### 自行签名安装

1. 从 [Releases](https://github.com/lf17708152275/DS-Bot/releases) 下载 `*-unsigned.hap`
2. 用 [hap-installer](https://github.com/amw1933/hap-installer) 打开，登录华为账号后自动注册设备、生成 Profile、重签并安装
3. 或用 DevEco Studio 打开本工程，勾选自动签名后自行编译

签名环节请**关闭系统代理** —— 华为签名服务器拦截非中国大陆 IP。

> ⚠️ 别下错包：`-signed.hap` 若是发布证书则只能上架；若是他人调试证书则绑的是别人设备 UDID，hdc 必拒（`9568322 not trusted app source`）。侧载只认 `unsigned`。

### 工具链说明

鸿蒙官方 Command Line Tools 有 Linux 版，但下载中心需登录，CI 无法自动获取。workflow 用
`ErBWs/setup-ohos@v2` 拉取 Linux 版 Command Line Tools **26.0.0.821（API 26）**，
与工程的 `modelVersion: 26.0.0` 配套。注意工具链版本必须与工程 `modelVersion` 对齐：
旧社区镜像 `harmony-next-pipeline-docker` 固定 API 12 工具链，只认 `modelVersion 6.0.2`，会报
`00303028 Configuration Error`。若该 action 不可用，可改为自托管 runner 预装一次工具链。

---

## 许可

[Apache License 2.0](LICENSE)。按"原样"提供，不附带任何担保。

本项目沿用原项目的 Apache 2.0 许可；第三方代码与商标声明见 [NOTICE](NOTICE)。

---

## 声明

- 本项目是**社区移植版**，与原项目作者及 DeepSeek 均无隶属或背书关系。
- Bot 会消耗你自己的模型额度，也会按你的要求读写文件、运行命令。重要操作请自行确认。
- 端到端加密链路的实现细节见 `entry/src/main/ets/link/`；协议正确性由 `ohosTest` 的已知答案测试保证，但本项目未经过独立安全审计。
