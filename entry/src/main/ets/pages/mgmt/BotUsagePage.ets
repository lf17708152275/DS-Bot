// 单个 Bot 的用量（`mobile/src/screens/manage.tsx:1101-1138` 的 `Usage` 重写）。
//
// 端点（`data/api/MgmtApi.ets:532-543`）：
//   `usage-summary`（`{botId}` → `UsageSummary{day,week,month,models[]}`，已强类型）
//   `run-stats`（`{botId}` → `RunStats{sessionStats{turns,steps}, contextPressure{pressureTokens,contextWindow}}`）
//
// 口径与 RN 一致：一组计数 = `input + cacheRead + cacheWrite + output`（`manage.tsx:1119`），
// 上下文占用 = `pressureTokens / contextWindow`；缺值时显示 `—`。
//
// 与团队用量页（`TeamUsagePage.ets`）不共享代码：按任务约束各自实现（两份页面互不依赖）。
//
// 只读页面，无写操作，不涉及门控。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { Bot, UsageModelTotals, UsageSummary, UsageTotals } from '../../data/Models';
import { FontSize, Space } from '../../common/Theme';
import { MgmtCard, MgmtDivider, MgmtHeader, MgmtRow, MgmtSectionTitle } from '../../view/MgmtUI';

function compact(count: number): string {
  if (count >= 1e9 * 0.9995) {
    return trimNumber(count / 1e9) + 'B';
  }
  if (count >= 1e6 * 0.9995) {
    return trimNumber(count / 1e6) + 'M';
  }
  if (count >= 1e3 * 0.9995) {
    return trimNumber(count / 1e3) + 'K';
  }
  return Math.round(count).toString();
}

function trimNumber(value: number): string {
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

/** `Totals` 的一组计数（`manage.tsx:1105`）。 */
function sumOf(totals: UsageTotals | undefined): number {
  if (totals === undefined) {
    return -1;
  }
  return totals.input + totals.cacheRead + totals.cacheWrite + totals.output;
}

function totalText(totals: UsageTotals | undefined): string {
  const sum = sumOf(totals);
  if (sum < 0) {
    return '—';
  }
  return compact(sum);
}

function modelSum(model: UsageModelTotals): number {
  return model.input + model.cacheRead + model.cacheWrite + model.output;
}

@ComponentV2
export struct BotUsagePage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local botId: string = '';
  @Local ownerName: string = '';
  @Local loading: boolean = true;
  @Local errorText: string = '';
  @Local loaded: boolean = false;
  @Local summary: UsageSummary = new UsageSummary();
  @Local turns: string = '—';
  @Local steps: string = '—';
  @Local contextText: string = '—';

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
    if (this.botId.length === 0) {
      this.botId = this.readParamText(source, 'id');
    }
    const name = this.readParamText(source, 'name');
    this.ownerName = name.length > 0 ? name : this.lookupName();
  }

  private lookupName(): string {
    const team = this.store.team;
    if (team !== undefined) {
      const bots: Bot[] = team.bots;
      for (let i = 0; i < bots.length; i += 1) {
        if (bots[i].id === this.botId) {
          return bots[i].name;
        }
      }
    }
    return this.botId.length > 0 ? this.botId : '用量';
  }

  // ------------------------------------------------------------ 读

  private async reload(): Promise<void> {
    if (this.botId.length === 0) {
      this.loading = false;
      this.errorText = '没有拿到 Bot（路由参数缺 botId）';
      return;
    }
    let failureText = '';
    try {
      const summary = await this.store.mgmt.usageSummary(this.botId);
      this.summary = summary;
      this.loaded = true;
    } catch (failure) {
      failureText = failure instanceof Error ? failure.message : '读取用量失败';
    }
    try {
      const stats = await this.store.mgmt.runStats(this.botId);
      const session = stats.sessionStats;
      this.turns = session !== undefined ? session.turns.toString() : '—';
      this.steps = session !== undefined ? session.steps.toString() : '—';
      const pressure = stats.contextPressure;
      if (pressure !== undefined && pressure.contextWindow > 0) {
        const percent = Math.round(pressure.pressureTokens / pressure.contextWindow * 100);
        this.contextText = percent.toString() + '%';
      } else {
        this.contextText = '—';
      }
    } catch (failure) {
      if (failureText.length === 0) {
        failureText = failure instanceof Error ? failure.message : '读取运行统计失败';
      }
    }
    this.errorText = failureText;
    this.loading = false;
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

            // RN 不等读取完成：三个分组立刻出现，缺值就是 `—`（`manage.tsx:1121-1137`）。
            MgmtSectionTitle({ label: '用量' })
              MgmtCard() {
                Column() {
                  MgmtRow({ label: '今天', value: totalText(this.summary.day) })
                  MgmtDivider()
                  MgmtRow({ label: '本周', value: totalText(this.summary.week) })
                  MgmtDivider()
                  MgmtRow({ label: '本月', value: totalText(this.summary.month) })
                }
                .width('100%')
              }

              MgmtSectionTitle({ label: '模型' })
              MgmtCard() {
                Column() {
                  ForEach(this.summary.models, (model: UsageModelTotals, index: number) => {
                    Column() {
                      if (index > 0) {
                        MgmtDivider()
                      }
                      MgmtRow({
                        label: model.name.length > 0 ? model.name : (model.key.length > 0 ? model.key : '未知模型'),
                        value: compact(modelSum(model))
                      })
                    }
                    .width('100%')
                  }, (model: UsageModelTotals) => model.key.length > 0 ? model.key : model.name)
                }
                .width('100%')
              }

              MgmtSectionTitle({ label: '运行' })
              MgmtCard() {
                Column() {
                  MgmtRow({ label: '轮次', value: this.turns })
                  MgmtDivider()
                  MgmtRow({ label: '步数', value: this.steps })
                  MgmtDivider()
                  MgmtRow({ label: '上下文占用', value: this.contextText })
                }
                .width('100%')
              }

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
    .title('用量')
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

/** 路由入口（`router_map.json` 的 `BotUsageBuilder`，名字不能改）。 */
@Builder
export function BotUsageBuilder(name: string, param: Object) {
  BotUsagePage()
}
