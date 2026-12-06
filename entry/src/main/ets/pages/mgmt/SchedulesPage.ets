// 定时任务（`mobile/src/screens/manage.tsx:898-1007` 的 `Schedules` 重写）。
//
// 端点（`data/api/MgmtApi.ets:388-414`）：`schedules`（读）· `schedule-create` ·
// `schedule-pause` · `schedule-delete`（写）。
//
// **回包结构：已由 data 层解析成强类型**（`SchedulesView` / `ScheduleTaskView`，
// 依据 `ds-bot/src/host/schedules.js:380-443` 的 `schedulesView`）：
//   { available, canPause, tasks: [{ id, sessionId, botId?, roomId?, title, prompt,
//     kind: 'at'|'after'|'every'|'daily'|'weekly'|'cron'|'rrule', status, state, scheduledAt,
//     time?, timeZone?, everySeconds?, weekdays?, expression? }],
//     canEnable?, reason?, error?, pending?, restartRequired? }
// 形状知识只在 `data/Parse.ets`（`parseSchedulesView`）一处，本页不再自带 `Record<string, Object>` 解析。
//
// `available: false` 有四种成因，措辞必须分开（`schedules.js:376` / `:413-421`）：
//   `restartRequired: true`（电脑端更新后需重启 DSH）/ `reason:'disabled'`（插件被关）/
//   `reason:'error'`（带 `error` 诊断）/ `pending`（插件加载中）。RN 移动端统一成一句
//   「去插件页打开」，这里按成因分开，避免把「需要重启」误导成「插件没开」。见 `statusHint`。
//   注：`parseSchedulesView` 把**缺失**的 `available` 读成 `false`，而 RN 空态文案用
//   `available === false`（缺失按「还没有定时任务」）；电脑端三条返回路径都显式带 `available`，
//   故差异只在异常/旧版电脑端出现——真要严格对齐，得让 parser 保留「缺失」这一态。
//
// 新建表单的 `when` 形状照 `selectorOf`（`schedules.js:148-178`）：`{kind:'at', at: ISO}` /
// `{kind:'daily', time, timeZone}` / `{kind:'weekly', time, timeZone, weekdays[1..7]}` /
// `{kind:'every', minutes}`。`target` 是 Bot 或群聊的 id 字符串（`body.target`，不是对象）。
//
// 时区：RN 用 `Intl.DateTimeFormat().resolvedOptions().timeZone`；ArkTS 工程未启用全局 `Intl`，
// 这里用 `@ohos.i18n` 的日历拿系统时区（拿不到则空串 = 电脑端按 UTC）。
//
// 门控：**不过 Gate**。RN 的 `GATED` 集合（`team/gated.ts`）不含 `schedule-create` /
// `schedule-delete` / `schedule-pause`，这些写入本来就不需要设备解锁；早前版本多加了
// 指纹确认，属于对 RN 的偏离，已移除。删除也不做二次确认 —— RN 点 `×` 直接发
// `schedule-delete`（`manage.tsx:950`）。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { ScheduleTaskView, SchedulesView } from '../../data/Models';
import { FontSize, Space } from '../../common/Theme';
import {
  MgmtCard, MgmtDivider, MgmtHeader, MgmtRow, MgmtSectionTitle, MgmtSegmented, SegOption
} from '../../view/MgmtUI';
import { i18n } from '@kit.LocalizationKit';

const WEEKDAY_LABELS: string[] = ['一', '二', '三', '四', '五', '六', '日'];

/** 新建表单的 `when`（四种之一，形状见文件头）。 */
class WhenAt {
  kind: string = 'at';
  at: string = '';
}

class WhenClock {
  kind: string = 'daily';
  time: string = '';
  timeZone: string = '';
}

class WhenWeekly {
  kind: string = 'weekly';
  time: string = '';
  timeZone: string = '';
  weekdays: number[] = [];
}

class WhenEvery {
  kind: string = 'every';
  minutes: number = 0;
}

// ---------------------------------------------------------------- 时间工具

function pad2(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString();
}

function isoUtc(ms: number): string {
  const d = new Date(ms);
  return d.getUTCFullYear().toString() + '-' + pad2(d.getUTCMonth() + 1) + '-' + pad2(d.getUTCDate()) +
    'T' + pad2(d.getUTCHours()) + ':' + pad2(d.getUTCMinutes()) + ':00.000Z';
}

function todayText(): string {
  const d = new Date();
  return d.getFullYear().toString() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate());
}

/** `YYYY-MM-DD` + `HH:MM` → 本地时间戳；解析不出来返回 NaN。 */
function localStamp(dateText: string, timeText: string): number {
  const date = dateText.trim();
  const time = timeText.trim();
  if (date.length !== 10 || time.length < 4) {
    return Number.NaN;
  }
  const year = Number(date.slice(0, 4));
  const month = Number(date.slice(5, 7)) - 1;
  const day = Number(date.slice(8, 10));
  const colon = time.indexOf(':');
  if (colon < 1) {
    return Number.NaN;
  }
  const hour = Number(time.slice(0, colon));
  const minute = Number(time.slice(colon + 1, colon + 3));
  if (Number.isNaN(year) || Number.isNaN(month) || Number.isNaN(day) ||
    Number.isNaN(hour) || Number.isNaN(minute)) {
    return Number.NaN;
  }
  return new Date(year, month, day, hour, minute, 0).getTime();
}

/** 系统时区 ID（`Asia/Shanghai` 之类）；拿不到就交空串，电脑端按 UTC（`schedules.js:148`）。 */
function systemZone(): string {
  try {
    return i18n.getCalendar('en-US', 'gregory').getTimeZone();
  } catch (error) {
    return '';
  }
}

function shortTime(ms: number): string {
  if (ms <= 0) {
    return '';
  }
  const d = new Date(ms);
  return (d.getMonth() + 1).toString() + '月' + d.getDate().toString() + '日 ' +
    pad2(d.getHours()) + ':' + pad2(d.getMinutes());
}

@ComponentV2
export struct SchedulesPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local botId: string = '';
  @Local sessionId: string = '';
  @Local ownerName: string = '';
  @Local loading: boolean = true;
  @Local errorText: string = '';
  @Local available: boolean = true;
  @Local canPause: boolean = false;
  /** `available === false` 的三种成因，分开措辞（见 `statusHint`）。 */
  @Local restartRequired: boolean = false;
  @Local unavailableReason: string = '';
  @Local unavailableError: string = '';
  @Local unavailablePending: boolean = false;
  @Local tasks: ScheduleTaskView[] = [];
  @Local busy: boolean = false;

  @Local title: string = '';
  @Local prompt: string = '';
  @Local kind: string = 'daily';
  @Local clock: string = '09:00';
  @Local atDate: string = todayText();
  @Local atTime: string = '09:00';
  @Local weekdays: number[] = [1, 2, 3, 4, 5];
  @Local count: string = '1';
  @Local unit: string = 'hours';

  private started: boolean = false;

  // ------------------------------------------------------------ 路由参数

  private readParamText(param: Object, key: string): string {
    const record = param as Record<string, Object>;
    const value = record[key] as Object | null;
    if (value === undefined || value === null) {
      return '';
    }
    return typeof value === 'string' ? value as string : '';
  }

  private applyParam(source: Object): void {
    this.botId = this.readParamText(source, 'botId');
    this.sessionId = this.readParamText(source, 'sessionId');
    const name = this.readParamText(source, 'name');
    this.ownerName = name.length > 0 ? name : this.lookupOwnerName();
  }

  private lookupOwnerName(): string {
    const team = this.store.team;
    if (team !== undefined && this.botId.length > 0) {
      for (let i = 0; i < team.bots.length; i += 1) {
        if (team.bots[i].id === this.botId) {
          return team.bots[i].name;
        }
      }
    }
    return '定时任务';
  }

  // ------------------------------------------------------------ 读

  private async reload(): Promise<void> {
    try {
      // `MgmtApi.schedules` 现在直接回 `SchedulesView`，不要再 parse 一遍。
      const view: SchedulesView = await this.store.mgmt.schedules();
      this.available = view.available;
      this.canPause = view.canPause;
      this.restartRequired = view.restartRequired;
      this.unavailableReason = view.reason;
      this.unavailableError = view.error;
      this.unavailablePending = view.pending;
      const list: ScheduleTaskView[] = [];
      for (let i = 0; i < view.tasks.length; i += 1) {
        const task = view.tasks[i];
        // 只列当前 Bot 的任务；没有指定 Bot（独立打开）时列全部。
        if (this.botId.length === 0 || task.botId.length === 0 || task.botId === this.botId) {
          list.push(task);
        }
      }
      this.tasks = list;
      this.errorText = '';
      this.loading = false;
    } catch (failure) {
      this.loading = false;
      this.errorText = failure instanceof Error ? failure.message : '读取定时任务失败';
    }
  }

  // ------------------------------------------------------------ 文案

  /** `whenText`（`manage.tsx:874-895`）。 */
  private whenText(task: ScheduleTaskView): string {
    if (task.kind === 'at' || task.kind === 'after') {
      return '一次，' + shortTime(task.scheduledAt);
    }
    if (task.kind === 'every') {
      const seconds = task.everySeconds;
      if (seconds >= 86400 && seconds % 86400 === 0) {
        const days = seconds / 86400;
        return days === 1 ? '每天' : '每 ' + days.toFixed(0) + ' 天';
      }
      if (seconds >= 3600 && seconds % 3600 === 0) {
        const hours = seconds / 3600;
        return hours === 1 ? '每小时' : '每 ' + hours.toFixed(0) + ' 小时';
      }
      return '每 ' + Math.round(seconds / 60).toString() + ' 分钟';
    }
    if (task.kind === 'daily') {
      return '每天 ' + task.time;
    }
    if (task.kind === 'weekly') {
      const days = task.weekdays.join(',');
      if (days === '1,2,3,4,5') {
        return '每个工作日 ' + task.time;
      }
      if (days === '6,7') {
        return '每周末 ' + task.time;
      }
      if (days === '1,2,3,4,5,6,7') {
        return '每天 ' + task.time;
      }
      let labels = '';
      for (let i = 0; i < task.weekdays.length; i += 1) {
        const day = task.weekdays[i];
        const raw = day >= 1 && day <= 7 ? WEEKDAY_LABELS[day - 1] : day.toString();
        const label = day >= 1 && day <= 7 ? '周' + raw : raw;
        labels = labels.length === 0 ? label : labels + '、' + label;
      }
      return '每 ' + labels + ' ' + task.time;
    }
    if (task.kind === 'cron' || task.kind === 'rrule') {
      return '按表达式 ' + task.expression;
    }
    return task.kind;
  }

  private taskLine(task: ScheduleTaskView): string {
    const when = this.whenText(task);
    if (task.status === 'paused') {
      return when + ' · 已暂停';
    }
    if (task.state === 'overdue') {
      return when + ' · 已过期未执行';
    }
    if (task.status === 'finished' || task.status === 'ended') {
      return when + ' · 已结束';
    }
    return when;
  }

  /** `pausable`（`manage.tsx:930-931`）：只有 Host 支持暂停、状态可切换、且不是过期的一次性任务。 */
  private pausable(task: ScheduleTaskView): boolean {
    if (!this.canPause) {
      return false;
    }
    if (task.status !== 'active' && task.status !== 'paused') {
      return false;
    }
    if (task.kind === 'at' || task.kind === 'after') {
      return task.scheduledAt > Date.now();
    }
    return true;
  }

  /**
   * `available: false` 在电脑端有四种互不相同的原因（`schedules.js:376` / `:413-421`）：
   * 需重启（`restartRequired`）/ 插件被关（`reason:'disabled'`）/ 插件报错（`reason:'error'` + `error` 诊断）
   * / 插件加载中（`pending`）。RN 移动端把它们统一成一句「去插件页打开」；这里按原因分开说，
   * 避免把「需要重启」「正在加载」说成「插件没开」——用户按错误提示去插件页找，找不到就卡死。
   */
  private statusHint(): string {
    if (this.restartRequired) {
      return '电脑端刚更新过 DSH，定时任务要等电脑端重启后才会恢复；重启后点「刷新」。';
    }
    if (!this.available && this.unavailableError.length > 0) {
      return '电脑端的定时任务插件报错：' + this.unavailableError + '。请到电脑端插件页处理后刷新。';
    }
    if (!this.available && this.unavailableReason === 'disabled') {
      return '电脑端把「自动化任务」插件关掉了；在电脑端「设置 → 插件」里启用后刷新。';
    }
    if (!this.available && this.unavailablePending) {
      return '电脑端的「自动化任务」插件正在加载，定时任务暂时列不出来；稍后点「刷新」。';
    }
    if (!this.available) {
      return '电脑端的自动化任务插件没有打开，定时任务列表为空；可在电脑端设置里启用。';
    }
    if (!this.canPause) {
      return '这个电脑端的定时任务不支持暂停/恢复，只能新建和删除。';
    }
    return '';
  }

  /**
   * 列表为空时的行文案。**不能**在 `available === false` 时说「还没有定时任务」——
   * 那样会和上方的 `statusHint()`（「插件没打开/需重启/正在加载/报错」）同屏矛盾：
   * 一句说"你还没建"，一句说"根本读不到"。两种状态必须分开说。
   */
  private emptyTasksLabel(): string {
    // RN 空态统一是 `Nothing saved yet`（i18n 中文：还没有保存的内容）；
    // 「读不到」由上面的 `statusHint()` 说明，不在这一行重复。
    return '还没有保存的内容';
  }

  private kindOptions(): SegOption[] {
    return [new SegOption('at', '一次'), new SegOption('daily', '每天'),
      new SegOption('weekly', '每周'), new SegOption('every', '重复')];
  }

  private unitOptions(): SegOption[] {
    return [new SegOption('minutes', '分钟'), new SegOption('hours', '小时'), new SegOption('days', '天')];
  }

  private canCreate(): boolean {
    return this.title.trim().length > 0 && this.prompt.trim().length > 0 && !this.busy;
  }

  // ------------------------------------------------------------ 写

  private async togglePause(task: ScheduleTaskView): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const active = task.status !== 'active';
      const session = task.sessionId.length > 0 ? task.sessionId : this.sessionId;
      await this.store.mgmt.schedulePause(session, task.id, active);
      await this.reload();
    } catch (failure) {
      this.errorText = failure instanceof Error ? failure.message : '切换任务状态失败';
    }
    this.busy = false;
  }

  private async removeTask(task: ScheduleTaskView): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      const session = task.sessionId.length > 0 ? task.sessionId : this.sessionId;
      await this.store.mgmt.scheduleDelete(session, task.id);
      await this.reload();
    } catch (failure) {
      this.errorText = failure instanceof Error ? failure.message : '删除任务失败';
    }
    this.busy = false;
  }

  /** 把表单折成 `when`；给不出合法值时返回 `undefined`（错误文案已写好）。 */
  private whenPayload(): Object | undefined {
    if (this.kind === 'at') {
      const stamp = localStamp(this.atDate, this.atTime);
      if (Number.isNaN(stamp)) {
        this.errorText = '请填日期（YYYY-MM-DD）和时间（HH:MM）';
        return undefined;
      }
      if (stamp <= Date.now()) {
        this.errorText = '一次性任务的时间要晚于现在';
        return undefined;
      }
      const when = new WhenAt();
      when.at = isoUtc(stamp);
      return when;
    }
    if (this.kind === 'every') {
      const value = Number(this.count.trim());
      if (Number.isNaN(value) || value < 1) {
        this.errorText = '重复间隔要大于 0';
        return undefined;
      }
      let minutes = value;
      if (this.unit === 'hours') {
        minutes = value * 60;
      } else if (this.unit === 'days') {
        minutes = value * 1440;
      }
      const rounded = Math.round(minutes);
      if (rounded < 1 || rounded > 7 * 24 * 60) {
        this.errorText = '重复间隔要在 1 分钟到 7 天之间';
        return undefined;
      }
      const when = new WhenEvery();
      when.minutes = rounded;
      return when;
    }
    const clockText = this.clock.trim();
    if (clockText.length < 4 || clockText.indexOf(':') < 1) {
      this.errorText = '时间请填 HH:MM';
      return undefined;
    }
    if (this.kind === 'weekly') {
      if (this.weekdays.length === 0) {
        this.errorText = '每周任务至少要选一天';
        return undefined;
      }
      const when = new WhenWeekly();
      when.time = clockText;
      when.timeZone = systemZone();
      when.weekdays = this.weekdays;
      return when;
    }
    const when = new WhenClock();
    when.kind = 'daily';
    when.time = clockText;
    when.timeZone = systemZone();
    return when;
  }

  private async createTask(): Promise<void> {
    if (!this.canCreate()) {
      this.errorText = '任务名和要它做的事都要填';
      return;
    }
    const target = this.botId.length > 0 ? this.botId : this.roomIdOfSession();
    if (target.length === 0) {
      this.errorText = '这个页面没有拿到 Bot 或群聊，无法新建任务';
      return;
    }
    const when = this.whenPayload();
    if (when === undefined) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      await this.store.mgmt.scheduleCreate(target as Object, this.title.trim(), this.prompt.trim(), when);
      this.title = '';
      this.prompt = '';
      await this.reload();
    } catch (failure) {
      this.errorText = failure instanceof Error ? failure.message : '新建任务失败';
    }
    this.busy = false;
  }

  /** 没有 `botId` 时用群聊 id（`schedule-create` 的 `target` 是 Bot 或群聊的 id 字符串）。 */
  private roomIdOfSession(): string {
    const team = this.store.team;
    if (team === undefined || this.sessionId.length === 0 || team.rooms === undefined) {
      return '';
    }
    const rooms = team.rooms;
    for (let i = 0; i < rooms.length; i += 1) {
      if (rooms[i].sessionId === this.sessionId) {
        return rooms[i].id;
      }
    }
    return '';
  }

  private toggleWeekday(day: number): void {
    const next: number[] = [];
    let found = false;
    for (let i = 0; i < this.weekdays.length; i += 1) {
      if (this.weekdays[i] === day) {
        found = true;
      } else {
        next.push(this.weekdays[i]);
      }
    }
    if (!found) {
      next.push(day);
      next.sort((a: number, b: number) => a - b);
    }
    this.weekdays = next;
  }

  private weekdayOn(day: number): boolean {
    for (let i = 0; i < this.weekdays.length; i += 1) {
      if (this.weekdays[i] === day) {
        return true;
      }
    }
    return false;
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({
          title: '定时任务', onBack: () => {
            this.nav.pop();
          }
        })

        Scroll() {
          Column() {
            Text(this.ownerName)
              .fontSize(FontSize.caption)
              .fontColor(this.app.colors().ink2)
              .width('100%')
              .padding({ left: Space.lg, right: Space.lg, bottom: Space.sm })

            if (this.errorText.length > 0) {
              Text(this.errorText)
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().danger)
                .width('100%')
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
            }

            if (this.statusHint().length > 0) {
              Text(this.statusHint())
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().ink2)
                .width('100%')
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
            }

            MgmtSectionTitle({ label: '定时任务' })
            MgmtCard() {
              Column() {
                if (this.tasks.length === 0) {
                  MgmtRow({ label: this.emptyTasksLabel(), disabled: true })
                }
                ForEach(this.tasks, (task: ScheduleTaskView, index: number) => {
                  Column() {
                    if (index > 0) {
                      MgmtDivider()
                    }
                    Row() {
                      Column() {
                        Text(task.title.length > 0 ? task.title : '（未命名任务）')
                          .fontSize(FontSize.body)
                          .fontColor(this.app.colors().ink)
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(this.taskLine(task))
                          .fontSize(FontSize.caption)
                          .fontColor(this.app.colors().ink2)
                          .margin({ top: 2 })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      if (this.pausable(task)) {
                        Text(task.status === 'active' ? '暂停' : '恢复')
                          .fontSize(FontSize.caption)
                          .fontColor(this.app.colors().ink2)
                          .padding({ left: Space.sm, right: Space.sm, top: Space.xs, bottom: Space.xs })
                          .onClick(() => {
                            this.togglePause(task);
                          })
                      }

                      Text('×')
                        .fontSize(17)
                        .fontColor(this.app.colors().sub)
                        .padding({ left: Space.md, right: Space.sm })
                        .onClick(() => {
                          this.removeTask(task);
                        })
                    }
                    .width('100%')
                    .padding({ left: Space.lg, right: Space.lg, top: Space.md, bottom: Space.md })
                  }
                  .width('100%')
                }, (task: ScheduleTaskView) => task.id)
              }
              .width('100%')
            }

            MgmtSectionTitle({ label: '新建任务' })
            MgmtCard() {
              Column() {
                Row() {
                  TextInput({ text: this.title, placeholder: '任务名，例如「早间简报」' })
                    .fontSize(FontSize.body)
                    .fontColor(this.app.colors().ink)
                    .placeholderColor(this.app.colors().sub)
                    .backgroundColor(Color.Transparent)
                    .padding(0)
                    .layoutWeight(1)
                    .onChange((next: string) => {
                      this.title = next;
                    })
                }
                .width('100%')
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })

                MgmtDivider()

                TextArea({ text: this.prompt, placeholder: '要它做什么，例如「总结昨天的变化和今天要处理的事」' })
                  .fontSize(FontSize.body)
                  .fontColor(this.app.colors().ink)
                  .placeholderColor(this.app.colors().sub)
                  .backgroundColor(Color.Transparent)
                  .padding(0)
                  .constraintSize({ minHeight: 84 })
                  .width('100%')
                  .margin({ left: Space.lg, right: Space.lg })
                  .onChange((next: string) => {
                    this.prompt = next;
                  })

                MgmtDivider()

                Text('什么时候')
                  .fontSize(FontSize.caption)
                  .fontColor(this.app.colors().ink2)
                  .width('100%')
                  .padding({ left: Space.lg, right: Space.lg, top: Space.md })

                MgmtSegmented({
                  options: this.kindOptions(), value: this.kind, onPick: (id: string) => {
                    this.kind = id;
                  }
                })

                if (this.kind === 'at') {
                  Row() {
                    TextInput({ text: this.atDate, placeholder: 'YYYY-MM-DD' })
                      .fontSize(FontSize.body)
                      .fontColor(this.app.colors().ink)
                      .placeholderColor(this.app.colors().sub)
                      .backgroundColor(Color.Transparent)
                      .padding(0)
                      .layoutWeight(1)
                      .onChange((next: string) => {
                        this.atDate = next;
                      })
                    TextInput({ text: this.atTime, placeholder: 'HH:MM' })
                      .fontSize(FontSize.body)
                      .fontColor(this.app.colors().ink)
                      .placeholderColor(this.app.colors().sub)
                      .backgroundColor(Color.Transparent)
                      .padding(0)
                      .width(80)
                      .onChange((next: string) => {
                        this.atTime = next;
                      })
                  }
                  .width('100%')
                  .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
                }

                if (this.kind === 'daily' || this.kind === 'weekly') {
                  Row() {
                    Text('时间')
                      .fontSize(FontSize.body)
                      .fontColor(this.app.colors().ink2)
                      .layoutWeight(1)
                    TextInput({ text: this.clock, placeholder: 'HH:MM' })
                      .fontSize(FontSize.body)
                      .fontColor(this.app.colors().ink)
                      .placeholderColor(this.app.colors().sub)
                      .backgroundColor(Color.Transparent)
                      .padding(0)
                      .width(80)
                      .textAlign(TextAlign.End)
                      .onChange((next: string) => {
                        this.clock = next;
                      })
                  }
                  .width('100%')
                  .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
                }

                if (this.kind === 'weekly') {
                  // RN `styles.dayBtn`：36×36 圆形，选中填强调色、未选描边。
                  Row({ space: Space.sm }) {
                    ForEach(WEEKDAY_LABELS, (label: string, index: number) => {
                      Text(label)
                        .fontSize(FontSize.caption)
                        .fontColor(this.weekdayOn(index + 1) ? this.app.colors().card : this.app.colors().ink2)
                        .textAlign(TextAlign.Center)
                        .width(36)
                        .height(36)
                        .borderRadius(18)
                        .backgroundColor(this.weekdayOn(index + 1) ? this.app.colors().accent : Color.Transparent)
                        .border({
                          width: 1,
                          color: this.weekdayOn(index + 1) ? this.app.colors().accent : this.app.colors().line
                        })
                        .onClick(() => {
                          this.toggleWeekday(index + 1);
                        })
                    }, (label: string) => label)
                  }
                  .width('100%')
                  .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
                }

                if (this.kind === 'every') {
                  Row() {
                    Text('每隔')
                      .fontSize(FontSize.body)
                      .fontColor(this.app.colors().ink2)
                      .layoutWeight(1)
                    TextInput({ text: this.count, placeholder: '1' })
                      .fontSize(FontSize.body)
                      .fontColor(this.app.colors().ink)
                      .placeholderColor(this.app.colors().sub)
                      .backgroundColor(Color.Transparent)
                      .padding(0)
                      .width(72)
                      .textAlign(TextAlign.Center)
                      .type(InputType.Number)
                      .onChange((next: string) => {
                        this.count = next;
                      })
                  }
                  .width('100%')
                  .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.xs })

                  MgmtSegmented({
                    options: this.unitOptions(), value: this.unit, onPick: (id: string) => {
                      this.unit = id;
                    }
                  })
                }

              }
              .width('100%')
            }

            // RN 的 CTA 在卡片外，左右 18、独立胶囊（`manage.tsx:996-1001`）。
            Row() {
              Text(this.busy ? '处理中…' : '新建任务')
                .fontSize(FontSize.body)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.canCreate() ? this.app.colors().card : this.app.colors().ink2)
                .textAlign(TextAlign.Center)
                .width('100%')
                .padding({ top: Space.md, bottom: Space.md })
                .backgroundColor(this.canCreate() ? this.app.colors().accent : this.app.colors().hover)
                .borderRadius(9999)
                .opacity(this.canCreate() ? 1 : 0.5)
                .onClick(() => {
                  this.createTask();
                })
            }
            .width('100%')
            .padding({ left: Space.lg, right: Space.lg, top: Space.md })

            Column().height(Space.xxl)
          }
          .width('100%')
          .padding({ left: Space.md, right: Space.md, top: Space.sm })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
    }
    .title('定时任务')
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
      if (!this.started) {
        this.started = true;
        const raw: Object | undefined = context.pathInfo.param as Object | undefined;
        if (raw !== undefined && raw !== null) {
          this.applyParam(raw);
        } else {
          this.applyParam(this.param);
        }
        this.reload();
      }
    })
  }
}

/** 路由入口（`router_map.json` 的 `SchedulesBuilder`，名字不能改）。 */
@Builder
export function SchedulesBuilder(name: string, param: Object) {
  SchedulesPage()
}
