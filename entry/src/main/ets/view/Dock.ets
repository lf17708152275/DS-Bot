// 输入框上方的待办 Dock：手风琴折叠容器 + 卡片派发。
//
// 来源：`mobile/src/screens/chat/dock.tsx` 的 `Dock`（45-123）与 `AccordionCard`（30-43）。
//
// 顺序（`dock.tsx:64-105` 的 `order`）：
//   0 学习提案 / 审批 · 1 提问 · 2 密钥 / 连接器 / 邮件 · 3 浏览器交接 · 4 视图卡片 · 5 旁支
// 默认展开「第一条需要你」的卡片；点标题手动展开，再点收起。
// 高度超过窗口 52% 时内部滚动（RN 同一阈值）。
//
// `bare === true`：容器无外框/无高度上限（嵌在消息流里时用），卡片自带外框。

import {
  Approval,
  BtwCard,
  ConnectorRequest,
  LearningProposal,
  MailRequest,
  Question,
  SecretRequest,
  ShownView,
  TeamState
} from '../data/Models';
import { Palette, FontSize, Space } from '../common/Theme';
import { TeamStore } from '../data/TeamStore';
import {
  ApprovalCard,
  BtwCardView,
  ConnectorRequestCard,
  HandoffCard,
  LearningCard,
  MailRequestCard,
  QuestionCard,
  SecretCard
} from './DockCards';
import { ShownViewCard } from './ShownView';
import { display } from '@kit.ArkUI';

/** 一张待办卡片的描述。实体字段全部给默认值，渲染时按 `kind` 只取对应的那一个。 */
class DockEntry {
  key: string = '';
  title: string = '';
  needs: boolean = true;
  order: number = 0;
  kind: string = '';
  sessionId: string = '';
  refId: string = '';
  question: Question = new Question();
  approval: Approval = new Approval();
  secret: SecretRequest = new SecretRequest();
  connector: ConnectorRequest = new ConnectorRequest();
  mail: MailRequest = new MailRequest();
  learning: LearningProposal = new LearningProposal();
  btw: BtwCard = new BtwCard();
  view: ShownView = new ShownView();
}

@ComponentV2
export struct Dock {
  @Param store: TeamStore = TeamStore.instance;
  @Param palette: Palette = new Palette();
  /** `bot` / `room` / `agent`（与 `ChatRouteParam.kind` 一致）。 */
  @Param kind: string = 'bot';
  /** Bot id 或群 id。 */
  @Param chatId: string = '';
  /** 当前会话 id（提问/视图/旁支按 sessionId 存）。 */
  @Param sessionId: string = '';
  @Param bare: boolean = false;
  /** 从「需要你」点进来时要预展开的卡片 key（空 = 自动选）。 */
  @Param focusKey: string = '';
  @Event onOpenConnector: (connectorId: string) => void = (connectorId: string) => undefined;
  @Event onViewBrowser: (botId: string) => void = (botId: string) => undefined;
  @Local entries: DockEntry[] = [];
  @Local expandedKey: string = '';
  /**
   * 用户是否**手点过**标题行。
   *
   * `expandedKey === ''` 同时能表示「还没手选」和「手选后收起」，两者靠这个标记区分
   * （RN 用 `expanded: string | null` 的 `null` 表示前者，`''` 是它的等价物）。
   * 没有它，`activeKey()` 会把「刚收起」当成「没手选」，立刻自动展开第一条需要你的卡片
   * —— 表现为标题行点了没反应、弹窗收不起来。
   */
  @Local manual: boolean = false;

  aboutToAppear(): void {
    this.expandedKey = this.focusKey;
    this.manual = this.focusKey.length > 0;
    this.rebuild();
  }

  @Monitor('store.team')
  onTeamChanged(): void {
    this.rebuild();
  }

  @Monitor('sessionId')
  onSessionChanged(): void {
    this.rebuild();
  }

  @Monitor('focusKey')
  onFocusChanged(): void {
    this.expandedKey = this.focusKey;
    this.manual = this.focusKey.length > 0;
  }

  // ------------------------------------------------ 数据派生

  private botId(): string {
    if (this.kind === 'bot' || this.kind === 'agent') {
      return this.chatId;
    }
    return this.botIdOfSession();
  }

  private botIdOfSession(): string {
    const at = this.sessionId.indexOf(':');
    return at > 0 ? this.sessionId.substring(0, at) : this.sessionId;
  }

  private botName(): string {
    const team = this.store.team;
    if (team === undefined) {
      return '';
    }
    const botId = this.botId();
    for (let i = 0; i < team.bots.length; i += 1) {
      if (team.bots[i].id === botId) {
        return team.bots[i].name;
      }
    }
    return '';
  }

  private rebuild(): void {
    const team = this.store.team;
    const out: DockEntry[] = [];
    if (team === undefined) {
      this.entries = out;
      return;
    }
    const botId = this.botId();
    const botName = this.botName();

    // order 0：学习提案
    const learning = team.learning;
    if (learning !== undefined) {
      const list = learning.get(botId);
      if (list !== undefined) {
        for (let i = 0; i < list.length; i += 1) {
          const proposal = list[i];
          const entry = new DockEntry();
          entry.kind = 'learning';
          entry.key = 'learning-' + proposal.id;
          entry.refId = proposal.id;
          entry.needs = true;
          entry.order = 0;
          entry.learning = proposal;
          entry.title = proposal.kind === 'agents'
            ? 'AGENTS.md 更新'
            : (proposal.action === 'update' ? '技能更新' : '新技能') + ' · ' + proposal.name;
          out.push(entry);
        }
      }
    }

    // order 0：审批
    const work = team.work;
    if (work !== undefined) {
      for (let i = 0; i < work.approvals.length; i += 1) {
        const approval = work.approvals[i];
        if (!this.belongsToChat(approval)) {
          continue;
        }
        const entry = new DockEntry();
        entry.kind = 'approval';
        entry.key = 'approval-' + approval.id;
        entry.refId = approval.id;
        entry.sessionId = approval.sessionId;
        entry.needs = true;
        entry.order = 0;
        entry.approval = approval;
        entry.title = approval.tool.length > 0 ? approval.tool : '审批';
        out.push(entry);
      }
    }

    // order 1：提问
    const questions = team.questions;
    if (questions !== undefined && this.sessionId.length > 0) {
      const question = questions.get(this.sessionId);
      if (question !== undefined) {
        const entry = new DockEntry();
        entry.kind = 'question';
        entry.key = question.id.length > 0 ? 'question-' + question.id : 'question-' + this.sessionId;
        entry.refId = question.id;
        entry.sessionId = this.sessionId;
        entry.needs = true;
        entry.order = 1;
        entry.question = question;
        const title = question.question.length > 0 ? question.question : '提问';
        entry.title = botName.length > 0 ? botName + ' · ' + title : title;
        out.push(entry);
      }
    }

    // order 2：密钥 / 连接器 / 邮件
    const secrets = team.secretRequests;
    if (secrets !== undefined) {
      const list = secrets.get(botId);
      if (list !== undefined) {
        for (let i = 0; i < list.length; i += 1) {
          const secret = list[i];
          const entry = new DockEntry();
          entry.kind = 'secret';
          entry.key = 'secret-' + secret.id;
          entry.refId = secret.id;
          entry.needs = true;
          entry.order = 2;
          entry.secret = secret;
          entry.title = secret.scope.length > 0
            ? '允许使用 ' + secret.name
            : (secret.name.length > 0 ? secret.name + ' 需要密钥' : '需要一个密钥');
          out.push(entry);
        }
      }
    }

    const connectors = team.connectorRequests;
    if (connectors !== undefined) {
      const list = connectors.get(botId);
      if (list !== undefined) {
        for (let i = 0; i < list.length; i += 1) {
          const request = list[i];
          const entry = new DockEntry();
          entry.kind = 'connector';
          entry.key = 'connector-' + request.id;
          entry.refId = request.id;
          entry.needs = true;
          entry.order = 2;
          entry.connector = request;
          const name = request.name.length > 0 ? request.name : request.connectorId;
          entry.title = (botName.length > 0 ? botName : 'Bot') + ' 需要 ' + name;
          out.push(entry);
        }
      }
    }

    const mailRequests = team.mailRequests;
    if (mailRequests !== undefined) {
      const list = mailRequests.get(botId);
      if (list !== undefined) {
        for (let i = 0; i < list.length; i += 1) {
          const request = list[i];
          const entry = new DockEntry();
          entry.kind = 'mail';
          entry.key = 'mail-' + request.id;
          entry.refId = request.id;
          entry.needs = true;
          entry.order = 2;
          entry.mail = request;
          entry.title = request.subject.length > 0 ? request.subject : '发送邮件';
          out.push(entry);
        }
      }
    }

    // order 3：浏览器交接
    const holds = team.browserHolds;
    if (holds !== undefined) {
      const hold = holds.get(botId);
      if (hold !== undefined && hold.callId.length > 0) {
        const entry = new DockEntry();
        entry.kind = 'handoff';
        entry.key = 'handoff';
        entry.refId = hold.callId;
        entry.needs = true;
        entry.order = 3;
        entry.title = '浏览器交接';
        out.push(entry);
        // 交接内容（note/reason）在渲染时按 botId 从 store 再取一次，见 handoffNote()。
      }
    }

    // order 4：视图卡片
    const views = team.views;
    if (views !== undefined && this.sessionId.length > 0) {
      const view = views.get(this.sessionId);
      if (view !== undefined) {
        const entry = new DockEntry();
        entry.kind = 'view';
        entry.key = 'view-' + (view.id.length > 0 ? view.id : this.sessionId);
        entry.refId = view.id;
        entry.sessionId = this.sessionId;
        entry.needs = true;
        entry.order = 4;
        entry.view = view;
        entry.title = view.title.length > 0 ? view.title : '卡片';
        out.push(entry);
      }
    }

    // order 5：旁支问答（不参与「默认展开」）
    const btwCards = team.btwCards;
    if (btwCards !== undefined && this.sessionId.length > 0) {
      const list = btwCards.get(this.sessionId);
      if (list !== undefined) {
        for (let i = 0; i < list.length; i += 1) {
          const card = list[i];
          const entry = new DockEntry();
          entry.kind = 'btw';
          entry.key = 'btw-' + card.id;
          entry.refId = card.id;
          entry.sessionId = this.sessionId;
          entry.needs = false;
          entry.order = 5;
          entry.btw = card;
          entry.title = card.question.length > 0 ? card.question : '旁支';
          out.push(entry);
        }
      }
    }

    this.entries = this.sorted(out);
  }

  /** 审批归属：会话 id 命中，或群/Bot 命中。 */
  private belongsToChat(approval: Approval): boolean {
    if (this.sessionId.length > 0 && approval.sessionId === this.sessionId) {
      return true;
    }
    if (this.kind === 'room') {
      return approval.roomId !== undefined && approval.roomId === this.chatId;
    }
    return approval.botId === this.chatId;
  }

  private sorted(list: DockEntry[]): DockEntry[] {
    const out: DockEntry[] = [];
    for (let i = 0; i < list.length; i += 1) {
      out.push(list[i]);
    }
    // 插入排序：稳定，且卡片数量是个位数。
    for (let i = 1; i < out.length; i += 1) {
      const current = out[i];
      let j = i - 1;
      while (j >= 0 && out[j].order > current.order) {
        out[j + 1] = out[j];
        j -= 1;
      }
      out[j + 1] = current;
    }
    return out;
  }

  // ------------------------------------------------ 展开状态

  /**
   * 当前展开的卡片 key，空串 = **全部收起**。
   *
   * - 手选过（`manual`）：用 `expandedKey`，它可能指向已消失的卡片 —— 那就当全收起；
   * - 没手选过：自动选第一条「需要你」，再不行选第一条（RN 的 `chosen ?? needs ?? cards[0]`）。
   */
  private activeKey(): string {
    if (this.manual) {
      for (let i = 0; i < this.entries.length; i += 1) {
        if (this.entries[i].key === this.expandedKey) {
          return this.expandedKey;
        }
      }
      return '';
    }
    for (let i = 0; i < this.entries.length; i += 1) {
      if (this.entries[i].needs) {
        return this.entries[i].key;
      }
    }
    return this.entries.length > 0 ? this.entries[0].key : '';
  }

  private isExpanded(key: string): boolean {
    return this.activeKey() === key;
  }

  /**
   * 点标题：已展开 → 收起全部；否则展开这条。
   *
   * RN 的做法是「再点回到自动」，而自动又会选中第一条需要你的卡片，等于点不动
   * （`dock.tsx:119` 的 `onExpand(... null)`）。这里按用户 12-06 的反馈改成**真能收起**，
   * 差异记在 `docs/migration/04-divergence-log.md D-026`。
   */
  private toggle(key: string): void {
    const open = this.isExpanded(key);
    this.manual = true;
    this.expandedKey = open ? '' : key;
  }

  private capHeight(): number {
    let height = 640;
    try {
      height = px2vp(display.getDefaultDisplaySync().height);
    } catch (error) {
      height = 640;
    }
    return Math.round(height * 0.52);
  }

  private handoffNote(): string {
    const team = this.store.team;
    if (team === undefined) {
      return '';
    }
    const holds = team.browserHolds;
    if (holds === undefined) {
      return '';
    }
    const hold = holds.get(this.botId());
    if (hold === undefined) {
      return '';
    }
    return hold.note.length > 0 ? hold.note : hold.reason;
  }

  private handoffCallId(): string {
    const team = this.store.team;
    if (team === undefined) {
      return '';
    }
    const holds = team.browserHolds;
    if (holds === undefined) {
      return '';
    }
    const hold = holds.get(this.botId());
    return hold === undefined ? '' : hold.callId;
  }

  // ------------------------------------------------ 渲染

  @Builder
  cardBody(entry: DockEntry) {
    if (entry.kind === 'learning') {
      LearningCard({ store: this.store, palette: this.palette, proposal: entry.learning, bare: true })
    } else if (entry.kind === 'approval') {
      ApprovalCard({ store: this.store, palette: this.palette, approval: entry.approval, bare: true })
    } else if (entry.kind === 'question') {
      QuestionCard({ store: this.store, palette: this.palette, question: entry.question,
        sessionId: entry.sessionId, bare: true })
    } else if (entry.kind === 'secret') {
      SecretCard({ store: this.store, palette: this.palette, secret: entry.secret, bare: true })
    } else if (entry.kind === 'connector') {
      ConnectorRequestCard({ store: this.store, palette: this.palette, request: entry.connector,
        botName: this.botName(), canConnect: this.canConnect(entry.connector.connectorId), bare: true,
        onOpenConnector: (connectorId: string) => {
          this.onOpenConnector(connectorId);
        } })
    } else if (entry.kind === 'mail') {
      MailRequestCard({ store: this.store, palette: this.palette, request: entry.mail, bare: true })
    } else if (entry.kind === 'handoff') {
      HandoffCard({ store: this.store, palette: this.palette, botId: this.botId(),
        callId: this.handoffCallId(), note: this.handoffNote(), reason: '',
        canView: true, bare: true,
        onViewBrowser: () => {
          this.onViewBrowser(this.botId());
        } })
    } else if (entry.kind === 'view') {
      ShownViewCard({ store: this.store, palette: this.palette, sessionId: entry.sessionId,
        viewId: entry.view.id, title: entry.view.title, root: entry.view.view, bare: true })
    } else if (entry.kind === 'btw') {
      BtwCardView({ store: this.store, palette: this.palette, card: entry.btw,
        sessionId: entry.sessionId, bare: true })
    }
  }

  /** `mail` 连接器只能在电脑端配（RN `connectorCanConnectOnMobile`）。 */
  private canConnect(connectorId: string): boolean {
    return connectorId !== 'mail';
  }

  @Builder
  accordion(entry: DockEntry) {
    Column() {
      Row({ space: Space.sm }) {
        Text(entry.title)
          .fontSize(FontSize.body)
          .fontWeight(600)
          .fontColor(this.palette.ink)
          .layoutWeight(1)
          .maxLines(this.isExpanded(entry.key) ? 4 : 1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (entry.needs && !this.isExpanded(entry.key) && !this.manual) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(4)
            .backgroundColor(this.palette.accent)
        }
        // 待核实：sys.symbol.chevron_right 在各 API 版本的系统符号集里是否都存在
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(FontSize.caption)
          .fontColor([this.palette.sub])
          .rotate({ angle: this.isExpanded(entry.key) ? 90 : 0 })
          .accessibilityLevel('no')
      }
      .width('100%')
      .constraintSize({ minHeight: 46 })
      .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
      .onClick(() => {
        this.toggle(entry.key);
      })
      .accessibilityText(entry.title)
      .accessibilityDescription(this.isExpanded(entry.key) ? '已展开' : '已折叠')

      if (this.isExpanded(entry.key)) {
        Column() {
          this.cardBody(entry)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: Space.lg, right: Space.lg, bottom: Space.md })
      }
    }
    .width('100%')
    .backgroundColor(this.palette.card)
    .borderRadius(16)
    .border({ width: 1, color: this.palette.line, radius: 16 })
    .margin({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.xs })
    .clip(true)
  }

  build() {
    Column() {
      if (this.entries.length > 0) {
        if (this.bare) {
          ForEach(this.entries, (entry: DockEntry) => {
            this.accordion(entry)
          }, (entry: DockEntry) => entry.key)
        } else {
          Scroll() {
            Column() {
              ForEach(this.entries, (entry: DockEntry) => {
                this.accordion(entry)
              }, (entry: DockEntry) => entry.key)
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxHeight: this.capHeight() })
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
        }
      }
    }
    .width('100%')
    .backgroundColor(this.bare ? Color.Transparent : this.palette.bg)
  }
}

