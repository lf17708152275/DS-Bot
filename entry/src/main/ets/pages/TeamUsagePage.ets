// 团队用量：1:1 复刻 `mobile/src/screens/usage.tsx` + `mobile/src/team/usage.ts`
// + `ds-bot/src/client/usage-data.js`（D-037）。
//
// 版式与 RN 一致（自上而下）：
//   ① 横向滚动的时间范围胶囊  ② 总量卡（hero + 2×2 指标）  ③ 堆叠柱状图
//   （By Bot / By model、网格线、可点柱子的 tip、图例）  ④ Bots / Other / Models 排行
//   ⑤ 活动热力格（53 周 × 7 天 + 图例）。
// 旧版自造的「按类型」段与「明细」表已移除（RN 无对应物）。
//
// 口径：`summarize` 的桶边界、`tokensOf = input+cacheRead+cacheWrite+output`、
// 缓存写入计入 input、`usageChart` 的 7 系列上限与 More/Other 合并、`usageActivity`
// 的 364 天窗口，全部照 `usage-data.js` / `team/usage.ts` 实现。
//
// 平台降级（见 04-divergence-log.md D-037）：
//   1. RN 的 `BotMark` 角色图形与 `ModelLogo` 厂商 SVG 换成「32×32 圆角方块 + 名称首字」，
//      颜色仍取 `inkColor`；RN 的 `entry.glyph ?? 方块` 本身就有这个 fallback。
//   2. `team.prefs.usageModelColors`（用户自定义模型配色）鸿蒙侧未接入，统一按
//      `MODEL_INKS[id % 7]` 取色。
//   3. X 轴刻度由 RN 的百分比绝对定位改为等宽 Row 均匀分布；`Chart` 网格线由
//      absolute bottom 改为 Column 等分。视觉等价，命中位置差 <1 列宽。
//   4. RN 传 `Intl.DateTimeFormat().resolvedOptions().timeZone`，ArkTS 未启用全局
//      `Intl`，沿用空串（host 按自己时区归桶）。
//
// 端点：`usage`（`data/api/MgmtApi.ets`），回包 `UsageView` 已强类型。
// 轮询：20s（scanning 时 3s），与 RN 同节奏。

import { AppState } from '../common/AppState';
import { TeamStore } from '../data/TeamStore';
import { Bot, UsageRow, UsageView } from '../data/Models';
import { FontSize, Space } from '../common/Theme';
import { MgmtHeader } from '../view/MgmtUI';

const HOUR_MS: number = 3600000;
const DAY_MS: number = 86400000;
const POLL_MS: number = 20000;
const POLL_SCANNING_MS: number = 3000;
const CHART_LIMIT: number = 7;
const CHART_HEIGHT: number = 156;

/** RN `MODEL_INKS`（`usage.tsx:17`）。 */
const MODEL_INKS: string[] = ['deepseek', 'tangerine', 'green', 'violet', 'sky', 'rose', 'yellow'];

/**
 * `inkColor`（`mobile/src/ui/tokens.ts:62` + `ds-bot/src/client/inks.js`）：
 * 命名墨色取 [浅色, 深色] 两档；`#rrggbb` 原样返回；其余回退 gray。
 */
function inkColor(id: string, dark: boolean): string {
  let light = '#8A8F98';
  let deep = '#6E737B';
  if (id === 'deepseek') {
    light = '#4D6BFE'; deep = '#6A84FF';
  } else if (id === 'tangerine') {
    light = '#FF6900'; deep = '#FF8A2E';
  } else if (id === 'green') {
    light = '#10B981'; deep = '#059669';
  } else if (id === 'violet') {
    light = '#8B5CF6'; deep = '#7C3AED';
  } else if (id === 'sky') {
    light = '#0AA8D6'; deep = '#2EE6E0';
  } else if (id === 'rose') {
    light = '#EC2F6B'; deep = '#FF5A7A';
  } else if (id === 'yellow') {
    light = '#FFB020'; deep = '#F59E0B';
  } else if (id === 'cobalt') {
    light = '#082DFF'; deep = '#5C78FF';
  } else if (id === 'gray') {
    light = '#8A8F98'; deep = '#6E737B';
  } else if (id.length === 7 && id.charAt(0) === '#') {
    return id;
  }
  return dark ? deep : light;
}

// ---------------------------------------------------------------- 数据类

/** `RANGES`（`usage-data.js:13`）。 */
class RangeSpec {
  id: string = '';
  unit: string = '';
  count: number = 1;
  stride: number = 1;

  constructor(id: string, unit: string, count: number, stride: number) {
    this.id = id;
    this.unit = unit;
    this.count = count;
    this.stride = stride;
  }
}

const RANGES: RangeSpec[] = [
  new RangeSpec('24h', 'hour', 24, 6),
  new RangeSpec('7d', 'day', 7, 1),
  new RangeSpec('30d', 'day', 30, 5),
  new RangeSpec('12w', 'week', 12, 2),
  new RangeSpec('12m', 'month', 12, 1)
];

/** 一组计数（`addRow` 的口径：cacheWrite 计入 input）。 */
class SumCell {
  input: number = 0;
  cacheRead: number = 0;
  output: number = 0;
  calls: number = 0;
  total: number = 0;
}

/** `UsageBucket`（`team/usage.ts`）：key/start/sum/stacks。 */
class Bucket extends SumCell {
  key: string = '';
  start: number = 0;
  /** 映射后的堆叠值，长度 = chartSeries.length。 */
  stacks: number[] = [];
}

/** `Series`（`usage.tsx:48`）。 */
class Series {
  name: string = '';
  color: string = '';
  sub: string = '';
}

/** 堆叠段（给柱子用，倒序）。 */
class StackSeg {
  key: string = '';
  name: string = '';
  color: string = '';
  value: number = 0;

  constructor(key: string, name: string, color: string, value: number) {
    this.key = key;
    this.name = name;
    this.color = color;
    this.value = value;
  }
}

/** `Ranking` 的一行。 */
class RankLine {
  key: string = '';
  name: string = '';
  sub: string = '';
  color: string = '';
  tokens: number = 0;
  share: string = '';
  barWidth: string = '0%';
}

class HeatDay {
  level: number = 0;
  outside: boolean = false;
}

class HeatWeek {
  days: HeatDay[] = [];
}

// ---------------------------------------------------------------- 时间键
// 时间键是「墙钟时间」字符串（UTC 语义读），与电脑端一致。

function pad2(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString();
}

function isoDay(ms: number): string {
  const d = new Date(ms);
  return d.getUTCFullYear().toString() + '-' + pad2(d.getUTCMonth() + 1) + '-' + pad2(d.getUTCDate());
}

function isoHour(ms: number): string {
  const d = new Date(ms);
  return isoDay(ms) + ' ' + pad2(d.getUTCHours());
}

/** `hourMs(key)`：接受 'YYYY-MM-DD HH' 或 'YYYY-MM-DD'。 */
function hourMsOf(key: string): number {
  if (key.length < 10) {
    return 0;
  }
  const year = Number(key.slice(0, 4));
  const month = Number(key.slice(5, 7)) - 1;
  const day = Number(key.slice(8, 10));
  const hour = key.length >= 13 ? Number(key.slice(11, 13)) : 0;
  return Date.UTC(year, month, day, hour);
}

function mondayOf(ms: number): number {
  const weekday = new Date(ms).getUTCDay();
  return ms - ((weekday + 6) % 7) * DAY_MS;
}

// ---------------------------------------------------------------- 数字格式

function trimmed(value: number): string {
  let text = value.toFixed(2);
  if (value >= 100) {
    text = value.toFixed(0);
  } else if (value >= 10) {
    text = value.toFixed(1);
  }
  if (text.indexOf('.') >= 0) {
    return text.replace(/\.?0+$/, '');
  }
  return text;
}

function compact(count: number): string {
  if (count >= 1e9 * 0.9995) {
    return trimmed(count / 1e9) + 'B';
  }
  if (count >= 1e6 * 0.9995) {
    return trimmed(count / 1e6) + 'M';
  }
  if (count >= 1e3 * 0.9995) {
    return trimmed(count / 1e3) + 'K';
  }
  return Math.round(count).toString();
}

/** RN `full()`：`Math.round(value).toLocaleString()`。 */
function full(value: number): string {
  const text = Math.round(value).toString();
  let out = '';
  let count = 0;
  for (let i = text.length - 1; i >= 0; i -= 1) {
    out = text.charAt(i) + out;
    count += 1;
    if (count % 3 === 0 && i > 0) {
      out = ',' + out;
    }
  }
  return out;
}

function percentText(part: number, whole: number): string {
  if (!(whole > 0) || !(part > 0)) {
    return '0';
  }
  const value = part / whole * 100;
  return value < 1 ? '<1' : Math.round(value).toString();
}

function rowTokens(row: UsageRow): number {
  return row.input + row.cacheRead + row.cacheWrite + row.output;
}

/** `addRow`（`usage-data.js:93`）：缓存写入按输入计费。 */
function addRow(sum: SumCell, row: UsageRow): void {
  sum.input += row.input + row.cacheWrite;
  sum.cacheRead += row.cacheRead;
  sum.output += row.output;
  sum.calls += row.calls;
  sum.total += rowTokens(row);
}

/** `rankUsage`：按 total 降序的索引数组，过滤 0。 */
function rankSums(sums: SumCell[]): number[] {
  const ids: number[] = [];
  for (let i = 0; i < sums.length; i += 1) {
    if (sums[i].total > 0) {
      ids.push(i);
    }
  }
  ids.sort((a: number, b: number) => sums[b].total - sums[a].total);
  return ids;
}

// ---------------------------------------------------------------- 胶囊选择

/** RN `Choice`（`usage.tsx:40`）：必须是组件，selected 才能跟随状态刷新。 */
@ComponentV2
struct UsageChoice {
  @Param app: AppState = AppState.instance;
  @Param label: string = '';
  @Param selected: boolean = false;
  @Param onTap: () => void = () => undefined;

  build() {
    Text(this.label)
      .fontSize(13)
      .fontColor(this.selected ? this.app.colors().card : this.app.colors().ink2)
      .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Normal)
      .maxLines(1)
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .borderRadius(9999)
      .backgroundColor(this.selected ? this.app.colors().accent : this.app.colors().hover)
      .onClick(() => this.onTap())
  }
}

/** RN `Card`（`usage.tsx:29`）：cardHead（标题 + 右侧 aside）+ 正文。 */
@ComponentV2
struct UsageCard {
  @Param app: AppState = AppState.instance;
  @Param title: string = '';
  @Param aside: string = '';
  /** 卡片间距走参数：带 `@BuilderParam` 的自定义组件不能链式挂 `.margin()`。 */
  @Param topMargin: number = 0;
  @Param bottomMargin: number = 0;
  @BuilderParam content: () => void;

  build() {
    Column() {
      if (this.title.length > 0) {
        Row() {
          Text(this.title)
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.app.colors().ink)
            .layoutWeight(1)
          if (this.aside.length > 0) {
            Text(this.aside)
              .fontSize(12)
              .fontColor(this.app.colors().sub)
          }
        }
        .width('100%')
        .margin({ bottom: 18 })
      }
      this.content()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(18)
    .backgroundColor(this.app.colors().card)
    .border({ width: 0.5, color: this.app.colors().line })
    .borderRadius(16)
    .margin({ top: this.topMargin, bottom: this.bottomMargin })
  }
}

// ---------------------------------------------------------------- 页面

@ComponentV2
export struct TeamUsagePage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local hasView: boolean = false;
  @Local hasRows: boolean = false;
  @Local loading: boolean = true;
  @Local scanning: boolean = false;
  @Local errorText: string = '';
  @Local rangeId: string = '7d';
  @Local by: string = 'bot';
  @Local picked: number = -1;

  @Local total: SumCell = new SumCell();
  @Local previous: number = 0;
  @Local buckets: Bucket[] = [];
  @Local chartSeries: Series[] = [];
  @Local topTokens: number = 1;
  @Local botRanks: RankLine[] = [];
  @Local otherRanks: RankLine[] = [];
  @Local modelRanks: RankLine[] = [];
  @Local heatWeeks: HeatWeek[] = [];
  @Local activeDays: number = 0;

  private view: UsageView = new UsageView();
  private timer: number = -1;
  private started: boolean = false;

  aboutToDisappear(): void {
    this.stopTimer();
  }

  private stopTimer(): void {
    if (this.timer >= 0) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
  }

  private armTimer(delay: number): void {
    this.stopTimer();
    this.timer = setTimeout(() => {
      this.timer = -1;
      this.load();
    }, delay);
  }

  private async load(): Promise<void> {
    try {
      // 空串 = 由电脑端按自己的时区归桶（见文件头降级 4）。
      const next = await this.store.mgmt.usage('');
      this.view = next;
      this.hasView = true;
      this.hasRows = next.rows.length > 0;
      this.loading = false;
      this.errorText = '';
      this.scanning = next.scanning;
      this.computeAll();
      this.armTimer(next.scanning ? POLL_SCANNING_MS : POLL_MS);
    } catch (failure) {
      this.loading = false;
      this.errorText = failure instanceof Error ? failure.message : '读取用量失败';
      this.armTimer(POLL_MS);
    }
  }

  private range(): RangeSpec {
    for (let i = 0; i < RANGES.length; i += 1) {
      if (RANGES[i].id === this.rangeId) {
        return RANGES[i];
      }
    }
    return RANGES[1];
  }

  private rangeLabel(id: string): string {
    if (id === '24h') {
      return '24 小时';
    }
    if (id === '7d') {
      return '7 天';
    }
    if (id === '30d') {
      return '30 天';
    }
    if (id === '12w') {
      return '12 周';
    }
    return '12 月';
  }

  private unitName(): string {
    const unit = this.range().unit;
    if (unit === 'hour') {
      return '每小时';
    }
    if (unit === 'day') {
      return '每天';
    }
    if (unit === 'week') {
      return '每周';
    }
    return '每月';
  }

  /** `keyOf`（`usage-data.js:111`）：把行小时键归到桶键。 */
  private bucketKeyOf(hour: string, unit: string): string {
    if (unit === 'hour') {
      return hour;
    }
    if (unit === 'day') {
      return hour.slice(0, 10);
    }
    if (unit === 'month') {
      return hour.slice(0, 7);
    }
    return isoDay(mondayOf(hourMsOf(hour.slice(0, 10))));
  }

  private botById(id: string): Bot | undefined {
    const team = this.store.team;
    if (team === undefined) {
      return undefined;
    }
    for (let i = 0; i < team.bots.length; i += 1) {
      if (team.bots[i].id === id) {
        return team.bots[i];
      }
    }
    return undefined;
  }

  /** `ownerSeries`（`usage.tsx:231`）：名称 / 颜色 / 副标题三级兜底。 */
  private ownerSeries(): Series[] {
    const list: Series[] = [];
    const dark = this.app.isDark();
    for (let i = 0; i < this.view.owners.length; i += 1) {
      const owner = this.view.owners[i];
      const bot = this.botById(owner.id);
      const s = new Series();
      if (bot !== undefined && bot.name.length > 0) {
        s.name = bot.name;
      } else if (owner.name.length > 0) {
        s.name = owner.name;
      } else if (owner.kind === 'bot') {
        s.name = '已删除的 Bot';
      } else if (owner.kind === 'room') {
        s.name = '已删除的群聊';
      } else {
        s.name = '其他';
      }
      const colorId = (bot !== undefined && bot.color !== undefined && bot.color.length > 0)
        ? bot.color : (owner.kind === 'bot' ? MODEL_INKS[i % MODEL_INKS.length] : 'gray');
      s.color = inkColor(colorId, dark);
      if (owner.deleted) {
        s.sub = '已删除';
      } else if (bot !== undefined && bot.role !== undefined && bot.role.length > 0) {
        s.sub = bot.role;
      } else if (owner.kind === 'room') {
        s.sub = '群聊';
      } else {
        s.sub = '';
      }
      list.push(s);
    }
    return list;
  }

  /** `modelSeries`（`usage.tsx:236`）。 */
  private modelSeries(): Series[] {
    const list: Series[] = [];
    const dark = this.app.isDark();
    for (let i = 0; i < this.view.models.length; i += 1) {
      const model = this.view.models[i];
      const s = new Series();
      s.name = model.name.length > 0 ? model.name : (model.model.length > 0 ? model.model : '未知模型');
      s.color = inkColor(MODEL_INKS[i % MODEL_INKS.length], dark);
      s.sub = model.providerName.length > 0 ? model.providerName : model.provider;
      list.push(s);
    }
    return list;
  }

  /**
   * `usageReport` + `summarize` + `usageChart` + `usageActivity` 的合并实现。
   * 每次 load / 切范围 / 切分组都重算，产出 @Local 供 build 直接渲染。
   */
  private computeAll(): void {
    const spec = this.range();
    const now = hourMsOf(this.view.now);
    const today = now - (now % DAY_MS);

    // bucketsOf：2×count 个桶，最老 → 最新。
    const all: Bucket[] = [];
    for (let back = spec.count * 2 - 1; back >= 0; back -= 1) {
      let start = 0;
      if (spec.unit === 'hour') {
        start = now - back * HOUR_MS;
      } else if (spec.unit === 'day') {
        start = today - back * DAY_MS;
      } else if (spec.unit === 'week') {
        start = mondayOf(today) - back * 7 * DAY_MS;
      } else {
        const d = new Date(now);
        start = Date.UTC(d.getUTCFullYear(), d.getUTCMonth() - back, 1);
      }
      const b = new Bucket();
      b.start = start;
      b.key = spec.unit === 'hour' ? isoHour(start)
        : spec.unit === 'month' ? isoDay(start).slice(0, 7) : isoDay(start);
      all.push(b);
    }
    const current: Bucket[] = all.slice(spec.count);
    const from = isoHour(all[spec.count].start);
    const to = this.view.now;
    const before = isoHour(all[0].start);

    const total = new SumCell();
    let previous = 0;
    const ownerSums: SumCell[] = [];
    for (let i = 0; i < this.view.owners.length; i += 1) {
      ownerSums.push(new SumCell());
    }
    const modelSums: SumCell[] = [];
    for (let i = 0; i < this.view.models.length; i += 1) {
      modelSums.push(new SumCell());
    }
    const botSet: boolean[] = [];
    for (let i = 0; i < this.view.owners.length; i += 1) {
      const kind = this.view.owners[i].kind;
      botSet.push(kind === 'bot' || kind === 'agent');
    }

    for (let r = 0; r < this.view.rows.length; r += 1) {
      const row = this.view.rows[r];
      const hour = row.hour;
      if (hour < before || hour > to) {
        continue;
      }
      const tokens = rowTokens(row);
      if (hour < from) {
        previous += tokens;
        continue;
      }
      const key = this.bucketKeyOf(hour, spec.unit);
      let at = -1;
      for (let i = 0; i < current.length; i += 1) {
        if (current[i].key === key) {
          at = i;
          break;
        }
      }
      if (at < 0) {
        continue;
      }
      const bucket = current[at];
      addRow(bucket, row);
      addRow(total, row);
      const series = this.by === 'bot' ? row.owner : row.model;
      while (bucket.stacks.length <= series) {
        bucket.stacks.push(0);
      }
      bucket.stacks[series] += tokens;
      if (row.owner >= 0 && row.owner < ownerSums.length) {
        addRow(ownerSums[row.owner], row);
      }
      if (row.model >= 0 && row.model < modelSums.length) {
        addRow(modelSums[row.model], row);
      }
    }

    // usageChart：前 7 个系列，其余合并成 -1（More），非 Bot owner 合并成 -2（Other）。
    const baseSums = this.by === 'bot' ? ownerSums : modelSums;
    const ranked = rankSums(baseSums);
    const filtered: number[] = [];
    for (let i = 0; i < ranked.length; i += 1) {
      const id = ranked[i];
      if (this.by === 'model' || (id < botSet.length && botSet[id])) {
        filtered.push(id);
      }
    }
    const ids: number[] = filtered.slice(0, CHART_LIMIT);
    const more = filtered.length > CHART_LIMIT;
    let other = false;
    if (this.by === 'bot') {
      for (let i = 0; i < ranked.length; i += 1) {
        const id = ranked[i];
        if (id >= botSet.length || !botSet[id]) {
          other = true;
          break;
        }
      }
    }
    const chartIds: number[] = [];
    for (let i = 0; i < ids.length; i += 1) {
      chartIds.push(ids[i]);
    }
    if (more) {
      chartIds.push(-1);
    }
    if (other) {
      chartIds.push(-2);
    }
    const shown: boolean[] = [];
    for (let i = 0; i < baseSums.length; i += 1) {
      shown.push(false);
    }
    for (let i = 0; i < ids.length; i += 1) {
      if (ids[i] >= 0 && ids[i] < shown.length) {
        shown[ids[i]] = true;
      }
    }
    for (let bi = 0; bi < current.length; bi += 1) {
      const bucket = current[bi];
      const next: number[] = [];
      for (let i = 0; i < chartIds.length; i += 1) {
        next.push(0);
      }
      for (let sid = 0; sid < bucket.stacks.length; sid += 1) {
        const value = bucket.stacks[sid];
        if (value <= 0) {
          continue;
        }
        let key = -1;
        if (this.by === 'bot' && (sid >= botSet.length || !botSet[sid])) {
          key = -2;
        } else if (sid < shown.length && shown[sid]) {
          key = sid;
        }
        const pos = chartIds.indexOf(key);
        if (pos >= 0) {
          next[pos] += value;
        }
      }
      bucket.stacks = next;
    }

    const owners = this.ownerSeries();
    const models = this.modelSeries();
    const series: Series[] = [];
    for (let i = 0; i < chartIds.length; i += 1) {
      const id = chartIds[i];
      const s = new Series();
      if (id === -1) {
        s.name = this.by === 'bot' ? '更多 Bot' : '更多模型';
        s.color = this.app.colors().ink2;
      } else if (id === -2) {
        s.name = '其他';
        s.color = this.app.colors().sub;
      } else {
        const src = (this.by === 'bot' ? owners : models)[id];
        if (src !== undefined) {
          s.name = src.name;
          s.color = src.color;
          s.sub = src.sub;
        } else {
          s.name = '—';
          s.color = this.app.colors().sub;
        }
      }
      series.push(s);
    }

    let top = 1;
    for (let i = 0; i < current.length; i += 1) {
      if (current[i].total > top) {
        top = current[i].total;
      }
    }

    this.total = total;
    this.previous = previous;
    this.topTokens = top;
    this.buckets = current;
    this.chartSeries = series;
    this.botRanks = this.makeRanks(ownerSums, owners, botSet, 1, total.total);
    this.otherRanks = this.makeRanks(ownerSums, owners, botSet, 2, total.total);
    this.modelRanks = this.makeRanks(modelSums, models, botSet, 0, total.total);
    this.computeActivity();
  }

  /** filter: 0=不过滤 / 1=仅 Bot / 2=仅非 Bot。 */
  private makeRanks(sums: SumCell[], series: Series[], botSet: boolean[], filter: number,
    total: number): RankLine[] {
    const ids = rankSums(sums);
    const list: RankLine[] = [];
    for (let i = 0; i < ids.length; i += 1) {
      const id = ids[i];
      const isBot = id < botSet.length && botSet[id];
      if (filter === 1 && !isBot) {
        continue;
      }
      if (filter === 2 && isBot) {
        continue;
      }
      const s: Series | undefined = id < series.length ? series[id] : undefined;
      const line = new RankLine();
      line.key = id.toString();
      line.name = s !== undefined ? s.name : '—';
      line.sub = s !== undefined ? s.sub : '';
      line.color = s !== undefined ? s.color : this.app.colors().sub;
      line.tokens = sums[id].total;
      line.share = percentText(sums[id].total, total) + '%';
      line.barWidth = (total > 0 ? sums[id].total / total * 100 : 0).toString() + '%';
      list.push(line);
    }
    return list;
  }

  /** `usageActivity`（`team/usage.ts:67`）：最近 364 天、53 周 × 7 天。 */
  private computeActivity(): void {
    const today = hourMsOf(this.view.now.slice(0, 10));
    const first = mondayOf(today - 364 * DAY_MS);
    const days = new Map<string, number>();
    let max = 1;
    for (let i = 0; i < this.view.rows.length; i += 1) {
      const row = this.view.rows[i];
      const date = row.hour.slice(0, 10);
      const at = hourMsOf(date);
      if (at < today - 364 * DAY_MS || at > today) {
        continue;
      }
      const prev = days.get(date);
      const value = (prev === undefined ? 0 : prev) + rowTokens(row);
      days.set(date, value);
      if (value > max) {
        max = value;
      }
    }
    let active = 0;
    days.forEach((value: number) => {
      if (value > 0) {
        active += 1;
      }
    });

    const weeks: HeatWeek[] = [];
    for (let w = 0; w < 53; w += 1) {
      const week = new HeatWeek();
      for (let d = 0; d < 7; d += 1) {
        const at = first + (w * 7 + d) * DAY_MS;
        const value = days.get(isoDay(at));
        const tokens = value === undefined ? 0 : value;
        const day = new HeatDay();
        day.level = tokens > 0 ? Math.max(1, Math.ceil(tokens / max * 4)) : 0;
        day.outside = at > today || at < today - 364 * DAY_MS;
        week.days.push(day);
      }
      weeks.push(week);
    }
    this.heatWeeks = weeks;
    this.activeDays = active;
  }

  // ------------------------------------------------------------ 展示值

  private tokensIn(): number {
    return this.total.input + this.total.cacheRead;
  }

  private changeText(): string {
    if (this.previous <= 0) {
      return '';
    }
    const change = Math.round((this.total.total - this.previous) / this.previous * 100);
    const arrow = change >= 0 ? '↑ ' : '↓ ';
    return arrow + Math.abs(change).toString() + '%，较前一个「' + this.rangeLabel(this.rangeId) + '」';
  }

  private emptyTitle(): string {
    return this.scanning ? '正在读取聊天记录…' : '还没有用量';
  }

  /** `bucketLabel`（`usage.tsx:21`）。 */
  private bucketLabel(bucket: Bucket, detail: boolean): string {
    const d = new Date(bucket.start);
    const day = (d.getUTCMonth() + 1).toString() + '/' + d.getUTCDate().toString();
    const unit = this.range().unit;
    if (unit === 'hour') {
      return (detail ? day + ' ' : '') + pad2(d.getUTCHours()) + ':00';
    }
    if (unit === 'month') {
      return detail ? d.getUTCFullYear().toString() + '/' + (d.getUTCMonth() + 1).toString()
        : (d.getUTCMonth() + 1).toString();
    }
    return day;
  }

  private showTick(index: number): boolean {
    const count = this.buckets.length;
    const step = Math.max(1, Math.ceil(count / 5));
    return index % step === 0 || index === count - 1;
  }

  /** 柱子高度百分比（RN：total>0 取 max(1, total/top*100)%，否则 3px）。 */
  private columnHeight(bucket: Bucket): string {
    if (bucket.total <= 0) {
      return '2%';
    }
    return Math.max(1, bucket.total / this.topTokens * 100).toString() + '%';
  }

  /** 堆叠段倒序：Column 从上到下 → 第一个 series 落在底部（RN column-reverse）。 */
  private stackSegments(bucket: Bucket): StackSeg[] {
    const list: StackSeg[] = [];
    for (let i = this.chartSeries.length - 1; i >= 0; i -= 1) {
      const value = i < bucket.stacks.length ? bucket.stacks[i] : 0;
      if (value > 0) {
        const s = this.chartSeries[i];
        list.push(new StackSeg(i.toString(), s.name, s.color, value));
      }
    }
    return list;
  }

  private initialOf(name: string): string {
    return name.length > 0 ? name.charAt(0).toUpperCase() : '?';
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({
          title: '用量', onBack: () => {
            this.nav.pop();
          }
        })

        Scroll() {
          Column() {
            if (this.errorText.length > 0) {
              Row() {
                Text(this.errorText)
                  .fontSize(FontSize.caption)
                  .fontColor(this.app.colors().danger)
                  .layoutWeight(1)
                UsageChoice({
                  app: this.app, label: '重试', selected: false, onTap: () => {
                    this.loading = true;
                    this.load();
                  }
                })
              }
              .width('100%')
              .padding(Space.md)
              .backgroundColor(this.app.colors().hover)
              .borderRadius(12)
              .margin({ bottom: Space.md })
            }

            if (!this.hasView && this.loading) {
              Text('正在读取用量…')
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().ink2)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: Space.xxl, bottom: Space.xxl })
            }

            if (this.hasView && !this.hasRows) {
              Column() {
                Text(this.emptyTitle())
                  .fontSize(FontSize.body)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.app.colors().ink)
                Text('模型被调用之后，Token 用量会出现在这里。')
                  .fontSize(FontSize.caption)
                  .fontColor(this.app.colors().ink2)
                  .textAlign(TextAlign.Center)
                  .margin({ top: Space.sm })
              }
              .width('100%')
              .padding({ top: Space.xxl, bottom: Space.xxl })
              .alignItems(HorizontalAlign.Center)
            }

            if (this.hasView && this.hasRows) {
              // ---------------------------------------------- ① 时间范围胶囊
              Scroll() {
                Row() {
                  ForEach(RANGES, (spec: RangeSpec) => {
                    UsageChoice({
                      app: this.app, label: this.rangeLabel(spec.id),
                      selected: this.rangeId === spec.id, onTap: () => {
                        this.rangeId = spec.id;
                        this.picked = -1;
                        this.computeAll();
                      }
                    })
                      .margin({ right: 6 })
                  }, (spec: RangeSpec) => spec.id)
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')

              if (this.scanning) {
                Text('还在读取更早的聊天记录，总量还会增长。')
                  .fontSize(FontSize.caption)
                  .fontColor(this.app.colors().ink2)
                  .width('100%')
                  .padding({ top: Space.sm, bottom: Space.sm })
              }

              // ---------------------------------------------- ② 总量卡
              UsageCard({ app: this.app, topMargin: Space.md, bottomMargin: Space.md }) {
                Column() {
                  Text('最近 ' + this.rangeLabel(this.rangeId))
                    .fontSize(13)
                    .fontColor(this.app.colors().ink2)
                  Row() {
                    Text(compact(this.total.total))
                      .fontSize(44)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.app.colors().ink)
                    Text(' tokens')
                      .fontSize(16)
                      .fontColor(this.app.colors().sub)
                  }
                  .margin({ top: 4 })

                  if (this.previous > 0) {
                    Text(this.changeText())
                      .fontSize(FontSize.caption)
                      .fontColor(this.app.colors().accent)
                      .margin({ top: 4 })
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding({ bottom: 20 })

                Row() {
                  Column() {
                    Text('Tokens in')
                      .fontSize(FontSize.caption)
                      .fontColor(this.app.colors().ink2)
                    Text(compact(this.tokensIn()))
                      .fontSize(22)
                      .fontColor(this.app.colors().ink)
                      .margin({ top: 5 })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Column() {
                    Text('Output')
                      .fontSize(FontSize.caption)
                      .fontColor(this.app.colors().ink2)
                    Text(compact(this.total.output))
                      .fontSize(22)
                      .fontColor(this.app.colors().ink)
                      .margin({ top: 5 })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .width('100%')
                .padding({ top: 16 })
                .border({ width: { top: 0.5 }, color: { top: this.app.colors().line } })

                Row() {
                  Column() {
                    Text('缓存命中')
                      .fontSize(FontSize.caption)
                      .fontColor(this.app.colors().ink2)
                    Text(percentText(this.total.cacheRead, this.tokensIn()) + '%')
                      .fontSize(22)
                      .fontColor(this.app.colors().ink)
                      .margin({ top: 5 })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  .padding({ top: 16 })

                  Column() {
                    Text('调用次数')
                      .fontSize(FontSize.caption)
                      .fontColor(this.app.colors().ink2)
                    Text(compact(this.total.calls))
                      .fontSize(22)
                      .fontColor(this.app.colors().ink)
                      .margin({ top: 5 })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  .padding({ top: 16 })
                }
                .width('100%')
              }
              // card spacing now comes from topMargin / bottomMargin

              // ---------------------------------------------- ③ 堆叠柱状图
              UsageCard({ app: this.app, bottomMargin: Space.md, title: '用量趋势', aside: this.unitName() }) {
                Row() {
                  UsageChoice({
                    app: this.app, label: '按 Bot', selected: this.by === 'bot', onTap: () => {
                      this.by = 'bot';
                      this.picked = -1;
                      this.computeAll();
                    }
                  })
                    .margin({ right: 6 })
                  UsageChoice({
                    app: this.app, label: '按模型', selected: this.by === 'model', onTap: () => {
                      this.by = 'model';
                      this.picked = -1;
                      this.computeAll();
                    }
                  })
                }
                .width('100%')
                .margin({ bottom: 30 })

                // 图表：左侧 Y 轴标签 + 右侧网格线/柱子
                Row() {
                  Column() {
                    Text(compact(this.topTokens))
                      .fontSize(10)
                      .fontColor(this.app.colors().sub)
                      .height(16)
                    Blank().layoutWeight(1)
                    Text(compact(this.topTokens * 0.5))
                      .fontSize(10)
                      .fontColor(this.app.colors().sub)
                      .height(16)
                    Blank().layoutWeight(1)
                    Text('0')
                      .fontSize(10)
                      .fontColor(this.app.colors().sub)
                      .height(16)
                  }
                  .width(38)
                  .height(CHART_HEIGHT)

                  Stack({ alignContent: Alignment.TopStart }) {
                    Column() {
                      Row().width('100%').height(0.5).backgroundColor(this.app.colors().line)
                      Blank().layoutWeight(1)
                      Row().width('100%').height(0.5).backgroundColor(this.app.colors().line)
                      Blank().layoutWeight(1)
                      Row().width('100%').height(0.5).backgroundColor(this.app.colors().line)
                    }
                    .width('100%')
                    .height('100%')

                    Row() {
                      ForEach(this.buckets, (bucket: Bucket, index: number) => {
                        Column() {
                          Column() {
                            ForEach(this.stackSegments(bucket), (seg: StackSeg) => {
                              Row()
                                .width('100%')
                                .layoutWeight(seg.value)
                                .backgroundColor(seg.color)
                            }, (seg: StackSeg) => seg.key)
                          }
                          .width('100%')
                          .height(this.columnHeight(bucket))
                          .backgroundColor(this.app.colors().hover)
                          .borderRadius({ topLeft: 4, topRight: 4 })
                          .clip(true)
                        }
                        .width('100%')
                        .height('100%')
                        .justifyContent(FlexAlign.End)
                        .layoutWeight(1)
                        .margin({ left: index > 0 ? 3 : 0 })
                        .opacity(this.picked >= 0 && this.picked !== index ? 0.35 : 1)
                        .onClick(() => {
                          this.picked = this.picked === index ? -1 : index;
                        })
                      }, (bucket: Bucket, index: number) => bucket.key + index.toString())
                    }
                    .width('100%')
                    .height('100%')
                  }
                  .layoutWeight(1)
                  .height(CHART_HEIGHT)
                }
                .width('100%')

                // X 轴刻度
                Row() {
                  ForEach(this.buckets, (bucket: Bucket, index: number) => {
                    if (this.showTick(index)) {
                      Text(this.bucketLabel(bucket, false))
                        .fontSize(9)
                        .fontColor(this.app.colors().sub)
                        .maxLines(1)
                        .textAlign(TextAlign.Center)
                        .layoutWeight(1)
                    } else {
                      Blank().layoutWeight(1)
                    }
                  }, (bucket: Bucket, index: number) => bucket.key + 't' + index.toString())
                }
                .width('100%')
                .height(24)
                .margin({ left: 38, top: 10 })

                // 选中柱子的 tip
                if (this.picked >= 0 && this.picked < this.buckets.length) {
                  Column() {
                    Text(this.bucketLabel(this.buckets[this.picked], true) + ' · ' +
                      full(this.buckets[this.picked].total) + ' tokens')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.app.colors().ink)
                    Text('Tokens in: ' + full(this.buckets[this.picked].input +
                      this.buckets[this.picked].cacheRead) + ' · Output: ' +
                      full(this.buckets[this.picked].output))
                      .fontSize(FontSize.caption)
                      .fontColor(this.app.colors().ink2)
                      .margin({ top: 5 })
                    ForEach(this.chartSeries, (s: Series, si: number) => {
                      if (si < this.buckets[this.picked].stacks.length &&
                        this.buckets[this.picked].stacks[si] > 0) {
                        Text(s.name + ': ' + full(this.buckets[this.picked].stacks[si]))
                          .fontSize(FontSize.caption)
                          .fontColor(this.app.colors().ink2)
                          .margin({ top: 2 })
                      }
                    }, (s: Series, si: number) => s.name + si.toString())
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                  .padding(12)
                  .backgroundColor(this.app.colors().hover)
                  .borderRadius(8)
                  .margin({ top: 8 })
                }

                if (this.total.total === 0) {
                  Text('这个区间没有用量。')
                    .fontSize(13)
                    .fontColor(this.app.colors().sub)
                    .width('100%')
                    .textAlign(TextAlign.Center)
                    .padding({ top: 16, bottom: 16 })
                }

                // 图例
                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(this.chartSeries, (s: Series) => {
                    Row() {
                      Row()
                        .width(7)
                        .height(7)
                        .borderRadius(9999)
                        .backgroundColor(s.color)
                      Text(s.name)
                        .fontSize(FontSize.caption)
                        .fontColor(this.app.colors().ink2)
                        .maxLines(1)
                        .margin({ left: 6 })
                    }
                    .margin({ right: 12, bottom: 4 })
                  }, (s: Series, index: number) => s.name + index.toString())
                }
                .width('100%')
                .margin({ top: 12 })
              }
              // card spacing now comes from bottomMargin

              // ---------------------------------------------- ④ 排行
              UsageCard({ app: this.app, bottomMargin: Space.md, title: 'Bot', aside: this.botRanks.length.toString() }) {
                Column() {
                  if (this.botRanks.length === 0) {
                    Text('这个区间没有用量。')
                      .fontSize(13)
                      .fontColor(this.app.colors().sub)
                      .width('100%')
                      .textAlign(TextAlign.Center)
                      .padding({ top: 16, bottom: 16 })
                  }
                  ForEach(this.botRanks, (line: RankLine, index: number) => {
                    Column() {
                      if (index > 0) {
                        Row().width('100%').height(0.5).backgroundColor(this.app.colors().line)
                      }
                      this.rankRow(line)
                    }
                    .width('100%')
                  }, (line: RankLine) => 'b' + line.key)
                }
                .width('100%')
              }
              // card spacing now comes from bottomMargin

              if (this.otherRanks.length > 0) {
                UsageCard({ app: this.app, bottomMargin: Space.md, title: '其他', aside: this.otherRanks.length.toString() }) {
                  Column() {
                    ForEach(this.otherRanks, (line: RankLine, index: number) => {
                      Column() {
                        if (index > 0) {
                          Row().width('100%').height(0.5).backgroundColor(this.app.colors().line)
                        }
                        this.rankRow(line)
                      }
                      .width('100%')
                    }, (line: RankLine) => 'o' + line.key)
                  }
                  .width('100%')
                }
                // card spacing now comes from bottomMargin
              }

              UsageCard({ app: this.app, bottomMargin: Space.md, title: '模型', aside: this.modelRanks.length.toString() }) {
                Column() {
                  if (this.modelRanks.length === 0) {
                    Text('这个区间没有用量。')
                      .fontSize(13)
                      .fontColor(this.app.colors().sub)
                      .width('100%')
                      .textAlign(TextAlign.Center)
                      .padding({ top: 16, bottom: 16 })
                  }
                  ForEach(this.modelRanks, (line: RankLine, index: number) => {
                    Column() {
                      if (index > 0) {
                        Row().width('100%').height(0.5).backgroundColor(this.app.colors().line)
                      }
                      this.rankRow(line)
                    }
                    .width('100%')
                  }, (line: RankLine) => 'm' + line.key)
                }
                .width('100%')
              }
              // card spacing now comes from bottomMargin

              // ---------------------------------------------- ⑤ 活动热力格
              UsageCard({ app: this.app, bottomMargin: Space.md, title: '活跃度' }) {
                Text('过去一年有 ' + this.activeDays.toString() + ' 天活跃')
                  .fontSize(FontSize.caption)
                  .fontColor(this.app.colors().ink2)
                  .width('100%')
                  .margin({ bottom: 14 })

                Scroll() {
                  Row() {
                    ForEach(this.heatWeeks, (week: HeatWeek, wi: number) => {
                      Column() {
                        ForEach(week.days, (day: HeatDay, di: number) => {
                          Row()
                            .width(8)
                            .height(8)
                            .borderRadius(2)
                            .backgroundColor(day.level > 0 ? this.app.colors().accent : this.app.colors().hover)
                            .opacity(day.outside ? 0 : (day.level > 0 ? 0.25 + day.level * 0.1875 : 1))
                            .margin({ bottom: 3 })
                        }, (day: HeatDay, di: number) => wi.toString() + '-' + di.toString())
                      }
                      .margin({ right: 3 })
                    }, (week: HeatWeek, wi: number) => wi.toString())
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')
                .height(77)

                Row() {
                  Text('少')
                    .fontSize(FontSize.caption)
                    .fontColor(this.app.colors().sub)
                  ForEach([0, 1, 2, 3, 4], (level: number) => {
                    Row()
                      .width(8)
                      .height(8)
                      .borderRadius(2)
                      .backgroundColor(level === 0 ? this.app.colors().hover : this.app.colors().accent)
                      .opacity(level === 0 ? 1 : 0.25 + level * 0.1875)
                      .margin({ left: 4 })
                  }, (level: number) => level.toString())
                  Text('多')
                    .fontSize(FontSize.caption)
                    .fontColor(this.app.colors().sub)
                    .margin({ left: 4 })
                }
                .width('100%')
                .justifyContent(FlexAlign.End)
                .margin({ top: 12 })
              }
            }

            Column().height(Space.xxl)
          }
          .width('100%')
          .padding({ left: Space.md, right: Space.md, top: Space.md })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
    }
    .title('用量')
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
      if (!this.started) {
        this.started = true;
        this.load();
      }
    })
  }

  /** `Ranking` 的一行（glyph + 名称/值 + 进度条 + 副标题/占比）。 */
  @Builder
  rankRow(line: RankLine) {
    Row() {
      Column() {
        Text(this.initialOf(line.name))
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(line.color)
      }
      .width(32)
      .height(32)
      .borderRadius(10)
      .backgroundColor(this.app.colors().hover)
      .justifyContent(FlexAlign.Center)

      Column() {
        Row() {
          Text(line.name)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.app.colors().ink)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(compact(line.tokens))
            .fontSize(13)
            .fontColor(this.app.colors().ink)
            .margin({ left: 12 })
        }
        .width('100%')

        Row() {
          Row()
            .height(4)
            .width(line.barWidth)
            .backgroundColor(line.color)
            .borderRadius(2)
          Blank()
        }
        .width('100%')
        .height(4)
        .backgroundColor(this.app.colors().hover)
        .borderRadius(2)
        .margin({ top: 6, bottom: 6 })

        Row() {
          Text(line.sub)
            .fontSize(FontSize.caption)
            .fontColor(this.app.colors().sub)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(line.share)
            .fontSize(FontSize.caption)
            .fontColor(this.app.colors().ink2)
            .margin({ left: 12 })
        }
        .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 12 })
    }
    .width('100%')
    .padding({ top: 14, bottom: 14 })
  }
}

/** 路由入口（`router_map.json` 的 `TeamUsageBuilder`，名字不能改）。 */
@Builder
export function TeamUsageBuilder(name: string, param: Object) {
  TeamUsagePage()
}
