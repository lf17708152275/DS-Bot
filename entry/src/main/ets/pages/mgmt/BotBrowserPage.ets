// Bot 浏览器（`mobile/src/screens/manage.tsx:1266-1312` 的 `BotBrowser`）。
//
// 端点（`data/api/UpdateApi.ets:169-202`，通过 `store.updates` 取用，都已强类型 / 无回包）：
//   `browser-frame`（读：一帧 JPEG base64 + title + url）· `browser-takeover`（写）·
//   `browser-give-back`（写）· `browser-stop`（写）。
//
// 版式与 RN 一致：一张画面（`aspect 0.62`，contain）、标题、网址、错误/交接说明、
// 一排胶囊按钮（完成/跳过 或 交还 或 接管，加一个停止）。**页面在前台时每 2s 重拉一帧**
// （`manage.tsx:1273-1280`），`onHidden` 立刻停。
//
// 帧解码：RN 直接把 base64 塞进 `<Image source={{uri:'data:image/jpeg;base64,…'}}>`；
// 鸿蒙侧走 `util.Base64Helper` + `image.createImageSource` → `PixelMap`，比 data URI 稳
// （不依赖 ArkUI 对 data URI 的支持），换帧时释放上一张，避免大图堆积。
//
// `outcome` 语义（`channel.js:1667-1692`）：
//   卡片上的「完成」= `done`、「跳过」= `skip`（都带 `callId`）；
//   面板上的「交还」= 不带 outcome，电脑端折成 `returned` —— 这里显式传 `returned`
//   （`parts.js:97` 的 `handoffReply` 对 `undefined` 和 `returned` 是同一结果，且校验列表里允许 `returned`）。
//   `browser-stop` 电脑端不看 `outcome`，传空串。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { BrowserFrame, BrowserHold } from '../../data/Models';
import { FontSize, Radius, Space } from '../../common/Theme';
import { MgmtHeader } from '../../view/MgmtUI';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';

/** RN `refresh` 的节拍：2s（`manage.tsx:1278`）。 */
const FRAME_MS: number = 2000;

@ComponentV2
export struct BotBrowserPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local botId: string = '';
  @Local busy: boolean = false;
  @Local errorText: string = '';
  @Local frameTitle: string = '';
  @Local frameUrl: string = '';
  @Local pixel: image.PixelMap | undefined = undefined;
  @Local browsersOff: boolean = false;
  @Local holdBy: string = '';
  @Local holdNote: string = '';
  @Local holdCallId: string = '';

  private started: boolean = false;
  private timer: number = -1;
  /** 解码序号：换帧/离开页面时丢弃过期结果。 */
  private frameSeq: number = 0;

  /** 状态轮询（15s）会替换 `team`，持有者可能因此变化 → 就地刷新（不重新拉帧）。 */
  @Monitor('store.team')
  onTeamChanged(): void {
    this.syncHold();
  }

  aboutToDisappear(): void {
    this.stopTimer();
    this.releasePixel();
  }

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
  }

  // ------------------------------------------------------------ 状态

  /** `browserHolds[botId]`（`connection.ts:178`）。 */
  private syncHold(): void {
    const team = this.store.team;
    this.holdBy = '';
    this.holdNote = '';
    this.holdCallId = '';
    if (team === undefined || team.browserHolds === undefined) {
      return;
    }
    const hold: BrowserHold | undefined = team.browserHolds.get(this.botId);
    if (hold === undefined) {
      return;
    }
    this.holdBy = hold.by;
    this.holdNote = hold.note.length > 0 ? hold.note : hold.reason;
    this.holdCallId = hold.callId;
  }

  private startTimer(): void {
    if (this.timer !== -1) {
      return;
    }
    this.timer = setInterval(() => {
      this.refresh();
    }, FRAME_MS);
  }

  private stopTimer(): void {
    if (this.timer !== -1) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  private releasePixel(): void {
    const old = this.pixel;
    this.pixel = undefined;
    if (old !== undefined) {
      old.release();
    }
  }

  private async decode(data: string): Promise<image.PixelMap | undefined> {
    if (data.length === 0) {
      return undefined;
    }
    const helper = new util.Base64Helper();
    const bytes = helper.decodeSync(data);
    const source = image.createImageSource(bytes.buffer as ArrayBuffer);
    try {
      return await source.createPixelMap();
    } finally {
      source.release();
    }
  }

  private async refresh(): Promise<void> {
    if (this.botId.length === 0) {
      this.errorText = '没有拿到 Bot（路由参数缺 botId）';
      return;
    }
    this.frameSeq += 1;
    const seq = this.frameSeq;
    try {
      const frame: BrowserFrame = await this.store.updates.browserFrame(this.botId);
      if (seq !== this.frameSeq) {
        return;
      }
      this.frameTitle = frame.title;
      this.frameUrl = frame.url;
      this.browsersOff = false;
      this.errorText = '';
      const next = await this.decode(frame.data);
      if (seq !== this.frameSeq) {
        if (next !== undefined) {
          next.release();
        }
        return;
      }
      const old = this.pixel;
      this.pixel = next;
      if (old !== undefined) {
        old.release();
      }
    } catch (failure) {
      if (seq !== this.frameSeq) {
        return;
      }
      this.releasePixel();
      const code = this.errorCode(failure);
      if (code === 'bot/browser-off') {
        this.browsersOff = true;
      }
      if (code === 'bot/not-found') {
        this.errorText = '这个 Bot 没有打开的浏览器';
      } else {
        this.errorText = failure instanceof Error ? failure.message : '读取浏览器状态失败';
      }
    }
    this.syncHold();
  }

  private errorCode(failure: Object): string {
    const record = failure as Record<string, Object>;
    const code = record['code'];
    return typeof code === 'string' ? code as string : '';
  }

  // ------------------------------------------------------------ 操作

  private async act(kind: string, outcome: string): Promise<void> {
    if (this.busy || this.botId.length === 0) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      if (kind === 'takeover') {
        await this.store.updates.browserTakeover(this.botId);
      } else if (kind === 'giveBack') {
        await this.store.updates.browserGiveBack(this.botId, outcome, this.holdCallId);
      } else {
        await this.store.updates.browserStop(this.botId, '', this.holdCallId);
      }
      await this.refresh();
    } catch (failure) {
      const code = this.errorCode(failure);
      if (code === 'bot/forbidden') {
        this.errorText = '这个浏览器现在不在用户手上，无法交还。';
      } else if (code === 'bot/stale') {
        this.errorText = '这次交接已经结束，刷新后再试。';
      } else {
        this.errorText = failure instanceof Error ? failure.message : '操作失败';
      }
    }
    this.busy = false;
  }

  // ------------------------------------------------------------ 视图

  @Builder
  pill(label: string, background: string, color: string, onTap: () => void) {
    Text(label)
      .fontSize(FontSize.body)
      .fontWeight(label === '完成' || label === '交还' ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(color)
      .textAlign(TextAlign.Center)
      .constraintSize({ minHeight: 40 })
      .padding({ left: 18, right: 18, top: Space.sm, bottom: Space.sm })
      .backgroundColor(background)
      .borderRadius(20)
      .opacity(this.busy ? 0.5 : 1)
      .onClick(() => {
        onTap();
      })
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({
          title: '浏览器', onBack: () => {
            this.nav.pop();
          }
        })

        Scroll() {
          Column() {
            if (this.pixel !== undefined) {
              Image(this.pixel)
                .width('100%')
                .aspectRatio(0.62)
                .objectFit(ImageFit.Contain)
                .borderRadius(Radius.md)
                .backgroundColor(this.app.colors().hover)
            }

            if (this.frameTitle.length > 0) {
              Text(this.frameTitle)
                .fontSize(FontSize.body)
                .fontColor(this.app.colors().ink)
                .width('100%')
                .margin({ top: 10 })
            }

            if (this.frameUrl.length > 0) {
              Text(this.frameUrl)
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().sub)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
                .margin({ top: 2 })
            }

            if (this.errorText.length > 0) {
              Text(this.errorText)
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().danger)
                .width('100%')
                .margin({ top: 12 })
            }

            if (this.holdNote.length > 0) {
              Text(this.holdNote)
                .fontSize(FontSize.caption)
                .fontColor(this.app.colors().ink2)
                .width('100%')
                .margin({ top: 12 })
            }

            // 电脑端关掉 Bot 浏览器时没有可接管/可停止的会话（`manage.tsx:1298`）。
            if (!this.browsersOff) {
              Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                if (this.holdCallId.length > 0) {
                  this.pill('完成', this.app.colors().accent, this.app.colors().card, () => {
                    this.act('giveBack', 'done');
                  })
                  Column().width(10)
                  this.pill('跳过', this.app.colors().hover, this.app.colors().ink, () => {
                    this.act('giveBack', 'skip');
                  })
                } else if (this.holdBy === 'user') {
                  this.pill('交还', this.app.colors().accent, this.app.colors().card, () => {
                    this.act('giveBack', 'returned');
                  })
                } else {
                  this.pill('接管', this.app.colors().hover, this.app.colors().ink, () => {
                    this.act('takeover', '');
                  })
                }
                Column().width(10)
                this.pill('停止', this.app.colors().hover, this.app.colors().danger, () => {
                  this.act('stop', '');
                })
              }
              .width('100%')
              .margin({ top: 16 })
            }

            Column().height(Space.xxl)
          }
          .width('100%')
          .padding(14)
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
    }
    .title('浏览器')
    .hideTitleBar(true)
    .backgroundColor(this.app.colors().bg)
    .onShown(() => {
      this.refresh();
      this.startTimer();
    })
    .onHidden(() => {
      this.stopTimer();
    })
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
        this.syncHold();
        this.refresh();
        this.startTimer();
      }
    })
  }
}

/** 路由入口（`router_map.json` 的 `BotBrowserBuilder`，名字不能改）。 */
@Builder
export function BotBrowserBuilder(name: string, param: Object) {
  BotBrowserPage()
}
