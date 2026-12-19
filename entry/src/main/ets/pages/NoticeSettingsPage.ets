// 通知设置。
// 语义来源：`mobile/src/screens/NotificationsSettings.tsx`（系统权限 + Alerts 分组）
// 与 `mobile/src/team/notifications.ts:27-100`（`NotifyPrefs`）。
//
// 鸿蒙差异：没有通知渠道（channel）与 UnifiedPush，所以 RN 的
// 「Needs you channel / Replies channel / 后台投递 / 离线推送 / 测试通知」几行不迁移；
// 权限改成 `notificationManager.requestEnableNotification`，被拒时页面提示降级，
// 其余开关照旧可用（不崩、不静默失效）。

import { AppState } from '../common/AppState';
import { TeamStore } from '../data/TeamStore';
import { Prefs } from '../data/Models';
import { writePrefs } from '../data/Store';
import { FontSize, Space } from '../common/Theme';
import {
  MgmtCard,
  MgmtDivider,
  MgmtHeader,
  MgmtRow,
  MgmtSectionTitle,
  MgmtSwitchRow
} from '../view/MgmtUI';
import { NoticeCenter, NoticePrefs, PERM_DENIED, PERM_GRANTED } from '../services/NoticeCenter';

@ComponentV2
export struct NoticeSettingsPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local notifyEnabled: boolean = true;
  @Local needsYou: boolean = true;
  @Local replies: boolean = true;
  @Local groups: boolean = true;
  @Local preview: boolean = true;
  @Local liveActivity: boolean = true;

  aboutToAppear(): void {
    const center = NoticeCenter.instance;
    // 幂等启动：本批只有这一处入口，全应用生效需要 EntryAbility 里再加一行（见交付报告）。
    center.start();
    // 等落盘的偏好读完再回填开关，避免先渲染成默认值。
    center.ensurePrefs().then((snapshot: NoticePrefs) => {
      this.notifyEnabled = snapshot.enabled;
      this.needsYou = snapshot.needsYou;
      this.replies = snapshot.replies;
      this.groups = snapshot.groups;
      this.preview = snapshot.preview;
      this.liveActivity = snapshot.liveActivity;
    }).catch((): void => undefined);
    center.refreshPermission();
  }

  /** 整份写回本地偏好（与 `SettingsHomePage.persist` 一致）。 */
  private persist(): void {
    const prefs = new Prefs();
    prefs.theme = this.app.themeMode;
    prefs.lang = this.app.lang;
    prefs.enterToSend = this.app.enterToSend;
    prefs.debugMode = this.app.debugMode;
    prefs.animationEnabled = this.app.animationEnabled;
    prefs.useColorNames = this.app.useColorNames;
    prefs.banners = this.app.banners;
    writePrefs(prefs);
  }

  private setBanners(on: boolean): void {
    this.app.banners = on;
    this.persist();
  }

  /** `key` 与 `NoticeCenter.setPref` 的键一致。 */
  private setPref(key: string, value: boolean): void {
    NoticeCenter.instance.setPref(key, value);
    if (key === 'enabled') {
      this.notifyEnabled = value;
      // 首次启用：先要系统授权，被拒也照常保存（页面显示「未开启」，不阻断其它开关）。
      if (value && NoticeCenter.instance.permission !== PERM_GRANTED) {
        this.askPermission();
      }
    } else if (key === 'needsYou') {
      this.needsYou = value;
    } else if (key === 'replies') {
      this.replies = value;
    } else if (key === 'groups') {
      this.groups = value;
    } else if (key === 'preview') {
      this.preview = value;
    } else if (key === 'liveActivity') {
      this.liveActivity = value;
      // 上游：打开实况会顺带打开通知总开关（没有总开关就没有实况）。
      if (value && !this.notifyEnabled) {
        this.notifyEnabled = true;
        NoticeCenter.instance.setPref('enabled', true);
      }
    }
  }

  /** 文案：zh 用上游中文逐字值，en 用上游英文原文（`ui/i18n.ts` 键）。 */
  private tr(zh: string, en: string): string {
    return this.app.lang === 'en' ? en : zh;
  }

  private async askPermission(): Promise<void> {
    await NoticeCenter.instance.requestPermission();
    await NoticeCenter.instance.refreshPermission();
  }

  /**
   * 子项 hint：总开关关着时补一句原因，避免用户以为开关坏了。
   * （`MgmtSwitchRow` 的 disabled 只是 `.enabled(false)` + 0.45 透明度，光靠视觉不够明确。）
   */
  private hintFor(base: string): string {
    if (this.notifyEnabled) {
      return base;
    }
    return base + this.tr('；先开启上方「通知」总开关', '; turn on Notifications above first');
  }

  private permissionText(): string {
    const permission = NoticeCenter.instance.permission;
    if (permission === PERM_GRANTED) {
      return this.tr('已允许', 'Allowed');
    }
    if (permission === PERM_DENIED) {
      return this.tr('关', 'Off');
    }
    return this.tr('未申请', 'Not asked');
  }

  private permissionHint(): string {
    const permission = NoticeCenter.instance.permission;
    if (permission === PERM_GRANTED) {
      return this.tr('系统通知已开启，点这里可重新检查', 'System notifications are on; tap to check again');
    }
    if (permission === PERM_DENIED) {
      return this.tr('系统通知权限未开启：本地通知不会弹出，点这里去开启（其余功能不受影响）',
        'System notifications are off: local notices will not show. Tap to enable (everything else keeps working)');
    }
    return this.tr('点这里申请系统通知权限', 'Tap to ask for system notification permission');
  }

  private deliveredText(): string {
    return this.tr('本次运行已投递 ' + NoticeCenter.instance.delivered + ' 条',
      'Delivered this run: ' + NoticeCenter.instance.delivered);
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({
          title: this.tr('通知', 'Notifications'), onBack: () => {
            this.nav.pop();
          }
        })

        Scroll() {
          Column() {
            MgmtSectionTitle({ label: this.tr('系统权限', 'System permission') })
            MgmtCard() {
              Column() {
                MgmtRow({
                  label: this.tr('系统通知', 'System notifications'),
                  hint: this.permissionHint(),
                  value: this.permissionText(),
                  showChevron: true,
                  onTap: () => {
                    this.askPermission();
                  }
                })
                MgmtDivider()
                MgmtRow({
                  label: this.tr('投递情况', 'Delivery'),
                  hint: this.tr('仅在应用后台或非会话页时弹出', 'Only while the app is in the background or away from the chat'),
                  value: this.deliveredText()
                })
              }
              .width('100%')
            }

            MgmtSectionTitle({ label: this.tr('提醒类型', 'Alerts') })
            MgmtCard() {
              Column() {
                MgmtSwitchRow({
                  label: this.tr('通知', 'Notifications'),
                  hint: this.tr('总开关：关掉后不再弹出任何提醒', 'Master switch: turns off every alert'),
                  on: this.notifyEnabled,
                  onChange: (next: boolean) => {
                    this.setPref('enabled', next);
                  }
                })

                // 子项在总开关关闭时**保留可见但禁用**（不隐藏）：隐藏会让用户以为功能丢了，
                // 禁用态 + hint 说明才能表达「因为总开关关着」。
                MgmtDivider()
                MgmtSwitchRow({
                  label: this.tr('等你处理', 'Needs you'),
                  hint: this.hintFor(this.tr('审批、提问、密钥、连接器等需要你处理的待办', 'Approvals, questions, keys and connectors that need you')),
                  on: this.needsYou,
                  disabled: !this.notifyEnabled,
                  onChange: (next: boolean) => {
                    this.setPref('needsYou', next);
                  }
                })
                MgmtDivider()
                MgmtSwitchRow({
                  label: this.tr('回复与任务完成', 'Replies & completions'),
                  hint: this.hintFor(this.tr('Bot 的新回复与任务完成', 'New replies and finished tasks from your Bots')),
                  on: this.replies,
                  disabled: !this.notifyEnabled,
                  onChange: (next: boolean) => {
                    this.setPref('replies', next);
                  }
                })
                MgmtDivider()
                MgmtSwitchRow({
                  label: this.tr('群聊消息', 'Group messages'),
                  hint: this.hintFor(this.tr('群聊里的新消息', 'New messages in group chats')),
                  on: this.groups,
                  disabled: !this.notifyEnabled,
                  onChange: (next: boolean) => {
                    this.setPref('groups', next);
                  }
                })
                MgmtDivider()
                MgmtSwitchRow({
                  label: this.tr('显示消息预览', 'Show message preview'),
                  hint: this.hintFor(this.tr('关掉后通知只显示「你有一条新提醒」', 'Hides the message text in notifications')),
                  on: this.preview,
                  disabled: !this.notifyEnabled,
                  onChange: (next: boolean) => {
                    this.setPref('preview', next);
                  }
                })

                MgmtDivider()
                MgmtSwitchRow({
                  label: this.tr('应用内横幅', 'In-app banners'),
                  hint: this.tr('关掉后完全不弹通知，但仍会继续同步状态', 'Turns off every in-app banner; syncing continues'),
                  on: this.app.banners,
                  onChange: (next: boolean) => {
                    this.setBanners(next);
                  }
                })
              }
              .width('100%')
            }

            MgmtSectionTitle({ label: this.tr('实时活动', 'Live Activities') })
            MgmtCard() {
              Column() {
                MgmtSwitchRow({
                  label: this.tr('实时活动', 'Live Activities'),
                  hint: this.hintFor(this.tr('在锁屏与状态栏实时显示 Bot 进度与待办提醒',
                    'Show Bot progress and urgent requests on the lock screen and status bar')),
                  on: this.liveActivity,
                  disabled: !this.notifyEnabled,
                  onChange: (next: boolean) => {
                    this.setPref('liveActivity', next);
                  }
                })
              }
              .width('100%')
            }

            MgmtSectionTitle({ label: this.tr('静默规则', 'Silence rules') })
            MgmtCard() {
              Column() {
                MgmtRow({
                  label: this.tr('会话页在前台时不弹', 'Silent while the chat is open'),
                  hint: this.tr('正在看会话时，新消息由会话自己展示，不重复打扰', 'The open chat already shows the message'),
                  value: this.tr('已生效', 'On'),
                  disabled: true
                })
                MgmtDivider()
                MgmtRow({
                  label: this.tr('同一待办只提醒一次', 'Each item alerts once'),
                  hint: this.tr('按会话与待办 id 去重，轮询不会重复弹', 'Deduped by chat and item id'),
                  value: this.tr('已生效', 'On'),
                  disabled: true
                })
              }
              .width('100%')
            }

            Text(this.tr(
              '后台投递与离线推送在鸿蒙侧走通知服务，本版未接入；关掉「应用内横幅」后本地通知也会静默。',
              'Background delivery and offline push use HarmonyOS notifications; this build does not wire them. Turning off in-app banners also silences local notices.'))
              .fontSize(FontSize.caption)
              .fontColor(this.app.colors().ink2)
              .width('100%')
              .padding({ left: Space.lg, right: Space.lg, top: Space.md })

            Column().height(Space.xxl)
          }
          .width('100%')
          .padding({ left: Space.md, right: Space.md })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
    }
    .title(this.tr('通知', 'Notifications'))
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
    })
  }
}

@Builder
export function SetNoticesBuilder(name: string, param: Object) {
  NoticeSettingsPage()
}
