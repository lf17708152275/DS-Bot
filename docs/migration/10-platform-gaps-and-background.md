# 10 · 平台能力缺口与后台策略（决策 + 实测记录）

> 本文件记录**鸿蒙与 Android 无法一一对应**的地方、每处的决定与代价。
> 目的：后人迁移新功能时先看这里有没有既有结论，不要重新踩一遍。
> 结论都标注了依据（SDK 声明 / 真机日志），没有依据的不写。

## 1. 后台保活：评估了四条路，只留第一条

### 1.1 事实源（Android 侧怎么做的）

- `mobile/src/team/link.ts` 的 `BACKGROUND_DISCONNECT_MS = 4000`：**RN 一进后台 4 秒就主动断开**，
  回前台重连。它**不**在后台维持长连。
- 真正的后台能力在 `plugins/android-native/`（Kotlin）：`remoteMessaging` 前台服务（常驻通知 +
  保链路）、`SyncJob`（定时同步）、`HeadlessRunner`。那是 Android 的**前台服务特权**。
- 鸿蒙**没有**等价物：进程被冻结/回收后 WebSocket 必断，没有 API 能豁免。

### 1.2 四条路与决定

| 方案 | 能力 | 决定 | 理由 |
|---|---|---|---|
| ① 退后台断链 + 回前台重连 | 与 RN 完全一致 | **采用** | 零代价、最省电、不会出现"显示在线但收不到"的假象 |
| 短时任务 `requestSuspendDelay` | 让退后台那一刻正在飞的 RPC 收尾 | **采用**（配合①） | 实测 `budget=180000ms`（3 分钟，低电量 1 分钟），无副作用 |
| ② 延迟任务 `workScheduler` | 每 20 分钟唤醒拉一次 | **放弃**（曾实现，已移除） | 三方周期任务下限 20 分钟量级，聊天场景等 20 分钟才响一次不如手动打开；多一个扩展进程、第二条通知路径，且扩展里取不到 `Globals.context` |
| ③ 持续任务 `startBackgroundRunning` | 退后台仍保链路 | **放弃**（曾实现并实测通过，已整体移除） | 见 §1.3，代价大于收益 |
| ④ Push Kit 统一推送 | 应用没运行也能收到 | **待办**（用户决定暂不实现） | 唯一真正解法，但需 AGC + 电脑端改造，见 §1.5 |

> ②③ 属于"绕着系统限制做"，用户明确拍板不做。代码里已清理干净：
> `BackgroundPolicy.ets` 从 488 行降到 176 行，`module.json5` 撤掉
> `KEEP_BACKGROUND_RUNNING` 与 `backgroundModes`，`Prefs.keepOnline` 与设置页开关一并删除。
> 决策记录留在这里，不是为了复活它们，是为了**避免后人再评估一遍**。

### 1.3 为什么放弃了持续任务（③）—— 曾经实现并通过实测

先纠正一个常见误判：`ohos.permission.KEEP_BACKGROUND_RUNNING` **不是**受限权限。
SDK `toolchains/lib/PermissionDefinitions.json` 里是 `grantMode=system_grant`、
`availableLevel=normal` —— 安装即授予、不弹授权框。

真正的阻碍是**模式没有对应项**：

- `DATA_TRANSFER`：要求 10 分钟内更新一次进度，否则系统直接取消任务。
- `VOIP`：官方限定「带音视频服务的聊天应用在音视频通话期间」。
- `TASK_KEEPING`：限定杀毒类应用。

没有"聊天保链路"这个模式。当时的实现是 `DATA_TRANSFER` + 每 4 分钟
`updateBackgroundRunning` 续进度，实测确实能用：

```
continuous task granted (dataTransfer), reason=ds-bot: keep link to computer
通知栏常驻通知：「DS Bot / 正在运行数据传输任务，删除通知后任…」
30 秒后无断链日志，团队页底部「在线 1 · 断开 0」
回前台：transient released → continuous stopped → link resumed
```

放弃原因：要常驻一条用户可见的通知、每 4 分钟续一次进度、且随时可能被系统以
"场景不符"回收 —— 换来的是一个随时会断的假在线。不如老实断开，把离线消息交给推送。

### 1.4 现在的实现（`services/BackgroundPolicy.ets`，176 行）

- `onAppBackground()`：申请短时任务 → 4 秒后 `store.stop()`。
- `onAppForeground()`：清定时器 → 归还短时任务 → `start(computer, identity)` 重连。
- `describe()`：一行状态供诊断。
- 所有失败只 `hilog`，不向调用方抛（调用点在 `EntryAbility` 的生命周期钩子里）。

实测（模拟器 Mate 90 Pro）：

```
background: request transient task, disconnect after grace
transient task granted: id=2 budget=180000ms
link closed after 4000ms background grace          ← 4 秒，符合预期
transient task released id=2
foreground: link resumed for Fei
团队页：在线 1 · 断开 0 · rtt 272ms · 加密链路
```

### 1.5 Push Kit 待办（④）

触发条件：出现"应用关掉后收不到消息"的实际反馈时启动。

需要准备（按依赖顺序）：

1. AGC 创建项目并登记应用（需要正式包名 + 签名证书；包名已定为 `io.github.fei2411.dsbot`，签名目前是 debug profile）。
2. 客户端：申请 push token 上报给电脑端（**需新增一个 RPC 端点**，例如 `push-token-set`）。
3. 服务端（`ds-bot/src/host/`）：消息到达时调华为 Push API，用 token 推送。
4. 客户端：`PushMessageAbility` 接收并转本地通知，复用 `NoticeCenter` 的投递闸门（去重/抑制）。

> 第 2 步要新增端点，意味着**电脑端也要改**。这是它无法只在迁移侧完成的原因。

## 2. 其它平台缺口

| 能力 | Android 原实现 | 鸿蒙做法 | 代价/限制 |
|---|---|---|---|
| 应用自更新 | 下载 APK 自装 | 检查版本后**跳应用市场**（`services/UpdateService.ets`） | 三方应用不能自装 HAP；未上架时降级打开 `notesUrl`/`repoUrl` |
| 统一推送 | UnifiedPush + `remoteMessaging` | 轮询 + 本地通知（`services/NoticeCenter.ets`） | 见 §1.5；`NoticeTransport` 接口已留出替换点 |
| 通用文件预览 | `ACTION_VIEW` 调外部应用 | 图片/文本**内联**预览；其它给「已保存到…」+ 分享 | 无通用预览器；外部打开做成用户主动点的入口，失败要提示 |
| 分享 | 系统分享 Intent | `@kit.ShareKit` 的 `systemShare` | 注意：**不在** `BasicServicesKit` |
| 生物识别门控 | RN 侧密钥写入有门控 | `common/Gate.ets`（`@kit.UserAuthenticationKit`） | 设备不支持/调用失败**放行**，用户取消才拒绝 |

## 3. 踩过的坑（给后来人）

1. **`hdc install` 在 Windows 上会把参数当相对路径拼 cwd** → 先 `cd` 到产物目录再用文件名。
2. **`hdc file recv` 同理会被拼接破坏** → 用 `hdc shell "base64 <远端路径>" | tr -d '\r' | base64 -d`。
3. **不要按截图比例估点击坐标**：按 488×1081 的截图估 1280×2832 的物理坐标会偏上百像素，
   曾因此误判"开关坏了"。正确做法：`hdc shell "uitest dumpLayout -p /data/local/tmp/x.json"`
   拿真实 `bounds` 再点。
4. **`uinput -K -d 3 -u 3` 发 HOME 键无效**（本机实测），改用
   `hdc shell "uitest uiInput keyEvent Home"`。
5. **多 agent 并发构建会撞打包阶段**（`10010001 Execute packing tool failed` / 输出包被占用）→
   不改源码，等 20 秒重跑。CI 里必须串行。
