// 手机端崩溃日志采集。
//
// 为什么需要：三方应用**读不到** `/data/log/faultlog/faultlogger/`（那是系统目录，
// 只能靠 hdc / DevEco FaultLog 面板取）。客户手上没有 hdc，崩溃了就把包甩给开发者，
// 定位全靠猜。官方给的通道是 HiAppEvent：
//   1. 应用订阅 `APP_CRASH` 事件；
//   2. 崩溃发生时 DFX 把完整故障日志（jscrash / cppcrash，含堆栈、页面切换轨迹、
//      hilog 尾部）写进**应用自己的沙箱**；
//   3. 事件 params 的 `external_log` 给出沙箱路径，应用有权限读；
//   4. 崩溃后进程已死，事件要等**下次启动**才回调。
//
// 这里把每次收到的崩溃日志转存到 `filesDir/crash/` 长期保留（external_log 目录
// 有 4 MB 上限且系统会清理，不能当仓库用），导出诊断包时再一起打包。
//
// 与 RN 的关系：RN 侧没有对应实现（Expo 走的是自己的崩溃上报），属于平台差异，
// 见 `docs/migration/04-divergence-log.md` D-0xx。

import { hiAppEvent, hilog } from '@kit.PerformanceAnalysisKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { Globals } from '../common/Globals';

const DOMAIN: number = 0x4453;
const TAG: string = 'CrashLog';

/** 转存目录名（挂在 `filesDir` 下）。 */
const CRASH_DIR: string = 'crash';
/** 最多保留几份崩溃日志，超出删最旧的。 */
const MAX_CRASH_FILES: number = 20;
/** 单份日志读取上限，异常大的（cppcrash 带全量 VMA）截断到这个尺寸。 */
const MAX_LOG_BYTES: number = 512 * 1024;
/** watcher 名：只能字母数字下划线，字母开头。 */
const WATCHER_NAME: string = 'dsbot_crash_watcher';

/** 一份已转存的崩溃记录。 */
export class CrashRecord {
  /** 文件名（`crash-<时间戳>.log`）。 */
  name: string = '';
  /** 完整沙箱路径。 */
  path: string = '';
  /** 崩溃时刻（毫秒时间戳，取自事件 `time`）。 */
  time: number = 0;
  /** 字节数。 */
  bytes: number = 0;
  /** 事件里的 `crash_type`（`JsError` / `NativeCrash` …）。 */
  kind: string = '';
}

/**
 * 崩溃日志采集器。
 *
 * `install()` 在 `EntryAbility.onCreate` 里调一次即可（幂等）：
 * 既注册本次运行期的事件订阅，也把上次崩溃遗留的日志转存掉。
 */
export class CrashLog {
  private static started: boolean = false;
  private static holder: hiAppEvent.AppEventPackageHolder | undefined = undefined;

  /** 幂等：重复调用不会重复注册。 */
  static install(): void {
    if (CrashLog.started) {
      return;
    }
    CrashLog.started = true;
    // 页面切换轨迹（`Page switch history`）默认关着，而它是定位「从哪个页面跳过来」
    // 的关键 —— 之前查新建 Bot 崩溃就是靠它看到 `/ets/pages/Index:BotNew`。
    // 只在本次运行期生效，重启要重设，所以放在 install 里每次启动都设一遍。
    hiAppEvent.configEventPolicy({
      appCrashPolicy: {
        pageSwitchLogEnable: true
      }
    }).catch((error: Error) => {
      hilog.warn(DOMAIN, TAG, 'configEventPolicy failed: %{public}s', error.message);
    });
    CrashLog.subscribe();
  }

  private static subscribe(): void {
    const watcher: hiAppEvent.Watcher = {
      name: WATCHER_NAME,
      appEventFilters: [
        {
          domain: hiAppEvent.domain.OS,
          names: [hiAppEvent.event.APP_CRASH]
        }
      ],
      // 同进程内上报的异常（进程没死）走这里实时回调。
      onReceive: (domain: string, groups: hiAppEvent.AppEventGroup[]): void => {
        for (let i = 0; i < groups.length; i += 1) {
          const infos = groups[i].appEventInfos;
          for (let j = 0; j < infos.length; j += 1) {
            CrashLog.absorb(infos[j]);
          }
        }
      }
    };
    try {
      CrashLog.holder = hiAppEvent.addWatcher(watcher);
      hilog.info(DOMAIN, TAG, 'crash watcher installed');
      // 上次运行崩溃时进程已死，`onReceive` 不会再为那次崩溃触发 —— 历史事件只能
      // 靠 holder 主动拉。文档明确说「主动获取可能查询为空（事件未生成 / 日志未抓完）」，
      // 所以延后并重试几轮，不能只拉一次就当没有。
      CrashLog.drain();
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'addWatcher failed: %{public}s', (error as Error).message);
    }
  }

  /**
   * 主动拉取订阅事件包。
   *
   * 崩溃日志由 DFX 异步写入沙箱，启动瞬间可能还没就绪，因此分几轮拉，
   * 间隔递增。每轮都把拿到的转存掉，避免重复处理（转存按时间戳命名，天然幂等）。
   */
  private static drain(): void {
    const delays: number[] = [1500, 4000, 9000];
    for (let i = 0; i < delays.length; i += 1) {
      setTimeout((): void => {
        CrashLog.drainOnce();
      }, delays[i]);
    }
  }

  private static drainOnce(): void {
    const holder = CrashLog.holder;
    if (holder === undefined) {
      return;
    }
    try {
      // `takeNext()` 拉完所有事件后返回 null；这里每轮都拉到底。
      for (let guard = 0; guard < 32; guard += 1) {
        const pack = holder.takeNext();
        if (pack === null || pack === undefined) {
          break;
        }
        for (let i = 0; i < pack.appEventInfos.length; i += 1) {
          CrashLog.absorb(pack.appEventInfos[i]);
        }
      }
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'drain failed: %{public}s', (error as Error).message);
    }
  }

  /** 把一条崩溃事件对应的故障日志转存到 `filesDir/crash/`。 */
  private static absorb(info: hiAppEvent.AppEventInfo): void {
    const params = info.params as Record<string, Object>;
    const time = CrashLog.numberOf(params['time']);
    const kind = CrashLog.stringOf(params['crash_type']);
    const logs = params['external_log'];
    if (!Array.isArray(logs)) {
      hilog.warn(DOMAIN, TAG, 'crash event without external_log');
      return;
    }
    const paths = logs as string[];
    for (let i = 0; i < paths.length; i += 1) {
      const source = paths[i];
      if (typeof source !== 'string' || source.length === 0) {
        continue;
      }
      const text = CrashLog.readText(source);
      if (text.length === 0) {
        continue;
      }
      const stamp = time > 0 ? time : Date.now();
      const name = 'crash-' + stamp + (i > 0 ? '-' + i : '') + '.log';
      CrashLog.write(CrashLog.dir() + '/' + name, text);
      hilog.info(DOMAIN, TAG, 'saved %{public}s (%{public}d bytes)', name, text.length);
    }
    CrashLog.rotate();
  }

  /** 读文本，失败或超限返回空串（读不到就不留半截文件）。 */
  private static readText(path: string): string {
    try {
      const size = fs.statSync(path).size;
      if (size <= 0) {
        return '';
      }
      if (size > MAX_LOG_BYTES) {
        // 超限只留头部：定位靠的是开头的堆栈与页面轨迹，尾部是成片的 hilog。
        const head = fs.readTextSync(path, { offset: 0, length: MAX_LOG_BYTES });
        return head + '\n\n… [日志被截断，原文件 ' + size + ' 字节]\n';
      }
      return fs.readTextSync(path);
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'read %{public}s failed: %{public}s', path, (error as Error).message);
      return '';
    }
  }

  private static write(path: string, text: string): void {
    let file: fs.File | undefined = undefined;
    try {
      file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
      fs.writeSync(file.fd, text);
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'write %{public}s failed: %{public}s', path, (error as Error).message);
    } finally {
      if (file !== undefined) {
        try {
          fs.closeSync(file);
        } catch (error) {
          // 同上。
        }
      }
    }
  }

  /** 崩溃日志目录（不存在就建）。拿不到 context 时返回空串。 */
  static dir(): string {
    const context = Globals.context;
    if (context === undefined) {
      return '';
    }
    const dir = context.filesDir + '/' + CRASH_DIR;
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir);
      }
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'mkdir failed: %{public}s', (error as Error).message);
    }
    return dir;
  }

  /** 已转存的崩溃记录，新的在前。 */
  static list(): CrashRecord[] {
    const dir = CrashLog.dir();
    if (dir.length === 0) {
      return [];
    }
    const out: CrashRecord[] = [];
    try {
      const names = fs.listFileSync(dir);
      for (let i = 0; i < names.length; i += 1) {
        const name = names[i];
        if (!name.startsWith('crash-') || !name.endsWith('.log')) {
          continue;
        }
        const path = dir + '/' + name;
        const record = new CrashRecord();
        record.name = name;
        record.path = path;
        record.time = CrashLog.stampOf(name);
        try {
          record.bytes = fs.statSync(path).size;
        } catch (error) {
          record.bytes = 0;
        }
        record.kind = CrashLog.kindOf(path);
        out.push(record);
      }
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'list failed: %{public}s', (error as Error).message);
      return [];
    }
    out.sort((a: CrashRecord, b: CrashRecord): number => b.time - a.time);
    return out;
  }

  /** 读一份已转存的日志全文（导出时用）。 */
  static content(path: string): string {
    return CrashLog.readText(path);
  }

  /** 超出 `MAX_CRASH_FILES` 时删最旧的。 */
  private static rotate(): void {
    const records = CrashLog.list();
    for (let i = MAX_CRASH_FILES; i < records.length; i += 1) {
      try {
        fs.unlinkSync(records[i].path);
      } catch (error) {
        hilog.warn(DOMAIN, TAG, 'rotate unlink failed: %{public}s', (error as Error).message);
      }
    }
  }

  /** 从 `crash-<时间戳>[-n].log` 里取时间戳。 */
  private static stampOf(name: string): number {
    const body = name.substring('crash-'.length, name.length - '.log'.length);
    const dash = body.indexOf('-');
    const digits = dash >= 0 ? body.substring(0, dash) : body;
    const value = Number.parseInt(digits, 10);
    return Number.isNaN(value) ? 0 : value;
  }

  /** 抓 `Reason:` / `Error name:` 一行当类型标签，列表里好认。 */
  private static kindOf(path: string): string {
    const head = CrashLog.readText(path);
    if (head.length === 0) {
      return '';
    }
    const lines = head.split('\n');
    for (let i = 0; i < lines.length && i < 40; i += 1) {
      const line = lines[i].trim();
      if (line.startsWith('Error name:')) {
        return line.substring('Error name:'.length).trim();
      }
      if (line.startsWith('Reason:')) {
        return line.substring('Reason:'.length).trim();
      }
    }
    return '';
  }

  private static numberOf(value: Object | undefined): number {
    return typeof value === 'number' ? (value as number) : 0;
  }

  private static stringOf(value: Object | undefined): string {
    return typeof value === 'string' ? (value as string) : '';
  }
}
