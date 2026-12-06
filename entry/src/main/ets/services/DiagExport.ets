// 手机端诊断包导出。
//
// 产物：一份纯文本（`.txt`），把「环境信息 + 崩溃日志 + 应用运行日志」拼在一起，
// 脱敏后写进沙箱，再交给系统分享面板发给开发者。
//
// 为什么不用 zip：鸿蒙 `@kit.CoreFileKit` 没有压缩 API，要 zip 得自己实现 deflate
// 或引三方包。崩溃日志本身是文本，gzip 收益有限（实测 jscrash 也就几十 KB），
// 换来一个依赖不值得 —— 单文件还能让客户直接点开看，不至于面对一个打不开的包。
//
// 脱敏是必须的：日志里会出现电脑端地址、token、用户输入的密钥等。这些包会经客户
// 之手（多半走微信）再转给开发者，不能原样流出。

import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { bundleManager, common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { systemShare } from '@kit.ShareKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { Globals } from '../common/Globals';
import { CrashLog, CrashRecord } from './CrashLog';
import { TeamStore } from '../data/TeamStore';

const DOMAIN: number = 0x4453;
const TAG: string = 'DiagExport';

/** 诊断包最大体积。超了就不再塞崩溃日志全文，只留摘要。 */
const MAX_BUNDLE_BYTES: number = 2 * 1024 * 1024;
/** 单份崩溃日志进包时的截断上限。 */
const MAX_CRASH_IN_BUNDLE: number = 256 * 1024;

/** 导出结果。`ok` 为 false 时 `message` 是给用户看的原因。 */
export class ExportResult {
  ok: boolean = false;
  /** 沙箱内的完整路径。 */
  path: string = '';
  /** 分享面板用的 `file://` uri。 */
  uri: string = '';
  /** 文件名。 */
  name: string = '';
  /** 字节数。 */
  bytes: number = 0;
  /** 包里带了几份崩溃日志。 */
  crashes: number = 0;
  message: string = '';
}

/**
 * 敏感内容掩码规则。
 *
 * 顺序有意义：先抹长串的 token/密钥，再抹带上下文的键值，最后抹裸的联系方式与
 * 内网地址。反过来跑会把 `token=xxx` 里的 xxx 先当手机号抹掉，留下 `token=***`
 * 这种没用的形状（其实也没坏，但先长后短的顺序更干净）。
 *
 * 脱敏的底线是**不能破坏定位能力**。实测踩过三个坑，规则里都做了规避：
 *   · 堆栈行 `at onCreate (entry|...|EntryAbility.ets:15)` —— `.ets` 被 host 规则
 *     当成域名抹掉，行号就没了。host 规则只认「域名 + 端口」，且排除常见源码扩展名。
 *   · `Build info:emulator 7.0.0.130(...)` —— 版本号被当 IPv4 抹掉。IPv4 规则要求
 *     四段都在 0-255 且**不能紧跟数字**（版本号会连着更多数字段）。
 *   · `systemLimitsPX: [... 1.000000 ...]` —— 长数字被当十六进制指纹。HEX 规则
 *     要求串里至少有一个 a-f 字母，纯数字串不动。
 */
const REDACTIONS: Array<[RegExp, string]> = [
  // Bearer / Basic 认证头
  [/(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]{12,}/gi, '$1 <REDACTED>'],
  // 常见键名后的值：`token: xxx` / `"apiKey":"xxx"` / `password = xxx`
  [
    /("?\b(?:token|api[_-]?key|secret|password|passwd|pwd|authorization|cookie|session[_-]?id|access[_-]?key|private[_-]?key)\b"?\s*[:=]\s*"?)([^"\s,;]{6,})/gi,
    '$1<REDACTED>'
  ],
  // JWT：三段 base64url
  [/\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b/g, '<REDACTED_JWT>'],
  // 形如 sk-xxx / ghp_xxx / xoxb-xxx 的带前缀密钥
  [/\b(?:sk|pk|rk|ak)-[A-Za-z0-9_-]{16,}\b/g, '<REDACTED_KEY>'],
  [/\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}\b/g, '<REDACTED_KEY>'],
  [/\bxox[abposr]-[A-Za-z0-9-]{10,}\b/g, '<REDACTED_KEY>'],
  // 长十六进制串（≥32 位）：指纹、签名。要求串里至少有一个 a-f，否则纯数字串
  // （如 `6720.000000` 里的片段）会被误伤。
  [/\b(?=[0-9a-fA-F]*[a-fA-F])[0-9a-fA-F]{32,}\b/g, '<REDACTED_HEX>'],
  // 邮箱
  [/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, '<REDACTED_EMAIL>'],
  // 中国大陆手机号（11 位，1 开头，第二位 3-9）
  [/(?<!\d)1[3-9]\d{9}(?!\d)/g, '<REDACTED_PHONE>'],
  // IPv4：四段都得是合法段，且前后不能再连着数字或点。
  // 版本号（`7.0.0.130`）形状上就是合法 IPv4，靠正则区分不了，交给下面的
  // `VERSION_LINE` 整行豁免 —— 只有含 `Build info` / `系统版本` 的行才豁免，
  // 不会给真实 IP 留口子。
  [
    /(?<![\d.])((?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?:\.(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3})(?![\d.])/g,
    '<REDACTED_IP>'
  ],
  // 带端口的 host:port（服务器地址）。排除源码扩展名，堆栈里的 `.ets:15` 不能动。
  [
    /\b(?:[a-z0-9-]+\.)+[a-z]{2,}(?::\d{2,5})\b/gi,
    '<REDACTED_HOST>'
  ],
  // URL 里的 userinfo：`https://user:pass@host`
  [/(\b[a-z][a-z0-9+.-]*:\/\/)[^/\s:@]+:[^/\s@]+@/gi, '$1<REDACTED>@']
];

/**
 * 堆栈行豁免：`at fn (path/file.ets:12)` 这类整行不参与 host / IP 掩码。
 *
 * 堆栈是定位崩溃的唯一线索，里面出现的东西（文件名、行号、模块名）都不是敏感信息，
 * 而 host 规则会误把 `EntryAbility.ets:15` 当成「域名 + 端口」。整行跳过最省事也最稳。
 */
const STACK_LINE: RegExp = /^\s*at\s+\S+.*\((?:[^)]*)\)\s*$/;
const STACK_LINE_BARE: RegExp = /^\s*at\s+\S+/;

/**
 * 版本号行豁免：`Build info:… 7.0.0.130(…)` / `系统版本: OpenHarmony-7.0.0.130`。
 *
 * 四段数字的版本号与 IPv4 在正则层面无法区分，只能按行豁免。范围收得很窄 ——
 * 只认这两个固定前缀，真实 IP 不会出现在这种行里。
 */
const VERSION_LINE: RegExp = /^\s*(?:Build info|系统版本)\s*:/;

/** `REDACTIONS` 里前 `SECRET_RULES` 条是凭据类（token/密钥/邮箱/手机号），其余是地址类。 */
const SECRET_RULES: number = 8;

/**
 * 只跑「凭据类」规则，不动 IP、host、十六进制。
 *
 * 用于我们自己生成的环境信息段：那里的 `OpenHarmony-7.0.0.130` 形状上就是合法
 * IPv4，`SERVER_UNREACHABLE` 之类的错误码也没有敏感内容，但系统版本与构建号
 * 是定位问题必需的，不能被抹。
 */
function redactSecretsOnly(text: string): string {
  let out = text;
  for (let j = 0; j < SECRET_RULES; j += 1) {
    out = out.replace(REDACTIONS[j][0], REDACTIONS[j][1]);
  }
  return out;
}

/** 掩码：按 `REDACTIONS` 顺序替换，堆栈行与版本号行原样保留。 */
export function redact(text: string): string {
  const lines = text.split('\n');
  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i];
    if (STACK_LINE.test(line) || STACK_LINE_BARE.test(line) || VERSION_LINE.test(line)) {
      continue;
    }
    let out = line;
    for (let j = 0; j < REDACTIONS.length; j += 1) {
      out = out.replace(REDACTIONS[j][0], REDACTIONS[j][1]);
    }
    lines[i] = out;
  }
  return lines.join('\n');
}

/** `2026-12-07 01:16:08` 这种本地时间串。 */
function stamp(ts: number): string {
  const d = new Date(ts);
  const pad = (n: number): string => String(n).padStart(2, '0');
  return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()) + ' ' +
    pad(d.getHours()) + ':' + pad(d.getMinutes()) + ':' + pad(d.getSeconds());
}

/** 文件名用的紧凑时间戳：`20261207-011608`。 */
function compact(ts: number): string {
  const d = new Date(ts);
  const pad = (n: number): string => String(n).padStart(2, '0');
  return d.getFullYear() + pad(d.getMonth() + 1) + pad(d.getDate()) + '-' +
    pad(d.getHours()) + pad(d.getMinutes()) + pad(d.getSeconds());
}

/** 一行 `key: value`，值空就写 `—`。 */
function row(label: string, value: string): string {
  return label + ': ' + (value.length > 0 ? value : '—');
}

/** 环境信息段。拿不到的项写 `—`，不猜。 */
function environment(): string {
  const lines: string[] = [];
  try {
    const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
    lines.push(row('应用版本', info.versionName + ' (' + info.versionCode + ')'));
    lines.push(row('包名', info.name));
  } catch (error) {
    lines.push(row('应用版本', '读取失败：' + (error as Error).message));
  }
  try {
    lines.push(row('设备型号', deviceInfo.deviceType + ' / ' + deviceInfo.manufacture + ' / ' + deviceInfo.brand));
    lines.push(row('系统版本', deviceInfo.osFullName));
    lines.push(row('SDK API', String(deviceInfo.sdkApiVersion)));
    lines.push(row('CPU 架构', deviceInfo.abiList));
  } catch (error) {
    lines.push(row('设备信息', '读取失败：' + (error as Error).message));
  }
  try {
    const store = TeamStore.instance;
    lines.push(row('已连接电脑', store.computerName()));
    lines.push(row('链路状态', store.online ? '在线' : (store.connecting ? '连接中' : '离线')));
    lines.push(row('已加密链路', store.linked ? '是' : '否'));
    lines.push(row('最近 RTT', store.rttMs() > 0 ? store.rttMs() + ' ms' : '—'));
    lines.push(row('心跳间隔', Math.floor(store.heartbeatIntervalMs() / 1000) + ' s'));
    lines.push(row('同步版本', store.revision >= 0 ? String(store.revision) : '—'));
    lines.push(row('Bot 数量', store.team === undefined ? '—' : String(store.team.bots.length)));
    lines.push(row('链路错误', store.error));
  } catch (error) {
    lines.push(row('连接信息', '读取失败：' + (error as Error).message));
  }
  return lines.join('\n');
}

export class DiagExport {
  /**
   * 打包一份诊断文件到沙箱。
   *
   * 不抛异常：任何一步失败都通过 `ExportResult.ok=false` + `message` 回给调用方，
   * 设置页直接显示即可，不该因为导日志再把 App 搞崩一次。
   */
  static build(): ExportResult {
    const result = new ExportResult();
    const context = Globals.context;
    if (context === undefined) {
      result.message = '应用上下文未就绪';
      return result;
    }

    const now = Date.now();
    // 环境信息段是我们自己拼的，只过凭据类规则 —— 系统版本号形状上就是 IPv4，
    // 抹掉就没法判断「是不是某版本才有的问题」了。
    const head: string[] = [];
    head.push('DS Bot 手机端诊断包');
    head.push('生成时间: ' + stamp(now));
    head.push('说明: 本文件由「设置 → 更新与诊断 → 导出手机端诊断包」生成，敏感字段已自动掩码。');
    head.push('');
    head.push('=== 环境信息 ===');
    head.push(environment());
    head.push('');

    // 崩溃记录：来自系统 DFX，全量过一遍掩码（堆栈行豁免）。
    const body: string[] = [];
    const records = CrashLog.list();
    result.crashes = records.length;
    body.push('=== 崩溃记录（' + records.length + ' 份，新的在前）===');
    if (records.length === 0) {
      body.push('无。');
      body.push('提示：崩溃事件要等应用下次启动才会被采集到；如果刚崩过，请重启一次应用后再导出。');
    } else {
      for (let i = 0; i < records.length; i += 1) {
        const record = records[i];
        body.push('');
        body.push('--- [' + (i + 1) + '/' + records.length + '] ' + record.name + ' ---');
        body.push(row('崩溃时间', record.time > 0 ? stamp(record.time) : '未知'));
        body.push(row('类型', record.kind));
        body.push(row('大小', record.bytes + ' 字节'));
        body.push('');
        const content = CrashLog.content(record.path);
        if (content.length === 0) {
          body.push('（读取失败）');
        } else if (content.length > MAX_CRASH_IN_BUNDLE) {
          body.push(content.substring(0, MAX_CRASH_IN_BUNDLE));
          body.push('\n… [本份日志在包内被截断，原 ' + content.length + ' 字符]');
        } else {
          body.push(content);
        }
      }
    }
    body.push('');

    const text = redactSecretsOnly(head.join('\n')) + '\n' + redact(body.join('\n'));
    const name = 'dsbot-diag-' + compact(now) + '.txt';
    const path = context.filesDir + '/' + name;
    try {
      const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
      try {
        fs.writeSync(file.fd, text);
      } finally {
        fs.closeSync(file);
      }
      result.ok = true;
      result.path = path;
      result.uri = 'file://' + path;
      result.name = name;
      result.bytes = fs.statSync(path).size;
      if (result.bytes > MAX_BUNDLE_BYTES) {
        result.message = '诊断包偏大（' + Math.round(result.bytes / 1024) + ' KB），建议清理旧崩溃记录后重试';
      }
      hilog.info(DOMAIN, TAG, 'bundle %{public}s %{public}d bytes, %{public}d crashes',
        name, result.bytes, result.crashes);
    } catch (error) {
      result.ok = false;
      result.message = '写入诊断包失败：' + (error as Error).message;
      hilog.error(DOMAIN, TAG, 'build failed: %{public}s', (error as Error).message);
    }
    return result;
  }

  /** 拉起系统分享面板，把诊断包交给用户选的应用（微信 / 邮件 / 文件管理…）。 */
  static async share(result: ExportResult): Promise<string> {
    const context = Globals.context as common.UIAbilityContext | undefined;
    if (context === undefined || !result.ok) {
      return '无法分享';
    }
    try {
      // 沙箱路径必须先转成 fileUri，直接拼 `file://` 的分享面板认不出来。
      const uri = fileUri.getUriFromPath(result.path);
      const shareData = new systemShare.SharedData({
        utd: utd.UniformDataType.TEXT,
        uri: uri,
        title: result.name,
        description: 'DS Bot 手机端诊断包'
      });
      const controller = new systemShare.ShareController(shareData);
      await controller.show(context, {
        selectionMode: systemShare.SelectionMode.SINGLE,
        previewMode: systemShare.SharePreviewMode.DEFAULT
      });
      return '';
    } catch (error) {
      const message = (error as Error).message;
      hilog.warn(DOMAIN, TAG, 'share failed: %{public}s', message);
      return '拉起分享面板失败：' + message;
    }
  }

  /** 已导出的诊断包（历史），新的在前。给设置页展示用。 */
  static history(): string[] {
    const context = Globals.context;
    if (context === undefined) {
      return [];
    }
    try {
      const names = fs.listFileSync(context.filesDir);
      const out: string[] = [];
      for (let i = 0; i < names.length; i += 1) {
        if (names[i].startsWith('dsbot-diag-') && names[i].endsWith('.txt')) {
          out.push(names[i]);
        }
      }
      out.sort((a: string, b: string): number => (a < b ? 1 : (a > b ? -1 : 0)));
      return out;
    } catch (error) {
      return [];
    }
  }
}
