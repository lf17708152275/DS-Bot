// 聊天尾部待办卡的纯数据模型（`mobile/src/screens/chat/tail-model.ts` v0.4.12 的移植）：
// 最新消息下面挂哪些卡、按什么顺序、用什么 key，以及倒序列表的行怎么排。
// ChatPage 把这些 spec 映射成组件；这里不碰任何 UI。
//
// RN 的 `TailCardSpec` 是 13 个判别联合分支；ArkTS 没有联合类型，收成单个
// `TailCard` 类 + `kind` 判别 + 按 kind 只取对应载荷（载荷字段给默认占位实例，
// 读取方按 kind 只取对应字段）。
//
// 入参里的 questions/views/computerAsks 复用 `data/Pending.ets` 的
// `ChatQuestion` / `ChatViewEntry` / `ChatComputerAsk`（RN 侧是结构相同的独立
// interface，ArkTS 名义类型下合并成一份）。

import {
  Approval,
  Bot,
  BtwCard,
  ConnectorRequest,
  LearningProposal,
  MailRequest,
  Question,
  SecretRequest,
  ShownView
} from './Models';
import { ChatComputerAsk, ChatQuestion, ChatViewEntry } from './Pending';

// ---------------------------------------------------------------- 输入形状

/** blocked 卡的输入（RN `TailInput.blocked`）。`providerName` 为 `''` = RN 未带。 */
export class TailBlocked {
  bot: Bot = new Bot();
  providerName: string = '';
}

/** 电脑接管的 hold 文案（RN `TailComputerHold`）。 */
export class TailComputerHold {
  reason: string = '';
  note: string = '';
}

/** `TailInput.computerHold`：hold 文案 + 归属 Bot。 */
export class TailComputerHoldInput {
  hold: TailComputerHold = new TailComputerHold();
  botId: string = '';
}

/** 浏览器交接（RN `TailBrowserHandoff`）。 */
export class TailBrowserHandoff {
  callId: string = '';
  reason: string = '';
  note: string = '';
}

/** 内联视图卡不贴着最新一行时的「跳转提醒」行（RN `TailInput.jumpRows` 项）。 */
export class TailJumpRow {
  rowKey: string = '';
  label: string = '';
  viewId: string = '';
  sessionId: string = '';
}

/** `buildTailCards` 的全部输入。对象字段为 `undefined` = RN 没带该块。 */
export class TailInput {
  blocked?: TailBlocked;
  computerAsks: ChatComputerAsk[] = [];
  computerHold?: TailComputerHoldInput;
  learning: LearningProposal[] = [];
  approvals: Approval[] = [];
  questions: ChatQuestion[] = [];
  secrets: SecretRequest[] = [];
  /** Bot 名（secret/connector 卡标题用）。 */
  botName: string = '';
  connectorRequests: ConnectorRequest[] = [];
  mailRequests: MailRequest[] = [];
  handoff?: TailBrowserHandoff;
  /** `''` = RN 的 `undefined` → 回退 `sessionId` 首段。 */
  handoffBotId: string = '';
  views: ChatViewEntry[] = [];
  jumpRows: TailJumpRow[] = [];
  btw: BtwCard[] = [];
  sessionId: string = '';
}

// ---------------------------------------------------------------- 卡片 spec

/** 一张尾部卡（RN `TailCardSpec`）。按 `kind` 只取对应载荷，其余是占位默认值。 */
export class TailCard {
  /** `'blocked' | 'computer-ask' | 'computer-hold' | 'learning' | 'approval' | 'question' | 'secret' | 'connector' | 'mail' | 'handoff' | 'view' | 'view-jump' | 'btw'`。 */
  kind: string = '';
  id: string = '';
  focusKey: string = '';
  bot: Bot = new Bot();
  providerName: string = '';
  ask: ChatComputerAsk = new ChatComputerAsk();
  hold: TailComputerHold = new TailComputerHold();
  /** computer-hold / handoff 的归属 Bot。 */
  botId: string = '';
  proposal: LearningProposal = new LearningProposal();
  approval: Approval = new Approval();
  /** question / view / btw 的会话。 */
  sessionId: string = '';
  question: Question = new Question();
  /** question / secret / connector 标题里的 Bot 名。 */
  botName: string = '';
  secret: SecretRequest = new SecretRequest();
  connector: ConnectorRequest = new ConnectorRequest();
  mail: MailRequest = new MailRequest();
  handoff: TailBrowserHandoff = new TailBrowserHandoff();
  view: ShownView = new ShownView();
  /** view-jump 跳到的消息行。 */
  rowKey: string = '';
  /** view-jump 的提示文案。 */
  label: string = '';
  card: BtwCard = new BtwCard();
}

/**
 * 尾部卡的视觉顺序（新的在上）：先挡住 Bot 的（卡死/电脑/审批/决策），
 * 再电脑与浏览器交接，再打开的视图卡、跳转提醒，被动旁支垫底。id 带会话段，
 * 群里两个成员问同形问题也不会共享 key；最后一趟按先来先去重。
 */
export function buildTailCards(input: TailInput): TailCard[] {
  const cards: TailCard[] = [];
  if (input.blocked !== undefined) {
    const card = new TailCard();
    card.kind = 'blocked';
    card.id = 'blocked';
    card.focusKey = 'blocked';
    card.bot = input.blocked.bot;
    card.providerName = input.blocked.providerName;
    cards.push(card);
  }
  for (let i = 0; i < input.computerAsks.length; i += 1) {
    const ask = input.computerAsks[i];
    const card = new TailCard();
    card.kind = 'computer-ask';
    card.id = 'computer-ask:' + ask.id;
    card.focusKey = card.id;
    card.ask = ask;
    cards.push(card);
  }
  if (input.computerHold !== undefined) {
    const card = new TailCard();
    card.kind = 'computer-hold';
    card.id = 'handoff:computer';
    card.focusKey = 'handoff:computer';
    card.hold = input.computerHold.hold;
    card.botId = input.computerHold.botId;
    cards.push(card);
  }
  for (let i = 0; i < input.learning.length; i += 1) {
    const proposal = input.learning[i];
    const card = new TailCard();
    card.kind = 'learning';
    card.id = 'learning:' + proposal.id;
    card.focusKey = card.id;
    card.proposal = proposal;
    cards.push(card);
  }
  for (let i = 0; i < input.approvals.length; i += 1) {
    const approval = input.approvals[i];
    const card = new TailCard();
    card.kind = 'approval';
    card.id = 'approval:' + approval.id;
    card.focusKey = card.id;
    card.approval = approval;
    cards.push(card);
  }
  for (let i = 0; i < input.questions.length; i += 1) {
    const entry = input.questions[i];
    const card = new TailCard();
    card.kind = 'question';
    card.id = 'question:' + entry.sessionId + ':' + entry.question.id;
    card.focusKey = card.id;
    card.sessionId = entry.sessionId;
    card.question = entry.question;
    card.botName = entry.botName;
    cards.push(card);
  }
  for (let i = 0; i < input.secrets.length; i += 1) {
    const secret = input.secrets[i];
    const card = new TailCard();
    card.kind = 'secret';
    card.id = 'secret:' + secret.id;
    card.focusKey = card.id;
    card.secret = secret;
    card.botName = input.botName;
    cards.push(card);
  }
  for (let i = 0; i < input.connectorRequests.length; i += 1) {
    const request = input.connectorRequests[i];
    const card = new TailCard();
    card.kind = 'connector';
    card.id = 'connector:' + request.id;
    card.focusKey = card.id;
    card.connector = request;
    card.botName = input.botName;
    cards.push(card);
  }
  for (let i = 0; i < input.mailRequests.length; i += 1) {
    const request = input.mailRequests[i];
    const card = new TailCard();
    card.kind = 'mail';
    card.id = 'mail:' + request.id;
    card.focusKey = card.id;
    card.mail = request;
    cards.push(card);
  }
  if (input.handoff !== undefined) {
    const card = new TailCard();
    card.kind = 'handoff';
    card.id = 'handoff:browser';
    card.focusKey = 'handoff:browser';
    card.handoff = input.handoff;
    card.botId = input.handoffBotId.length > 0 ? input.handoffBotId
      : input.sessionId.split(':')[0];
    cards.push(card);
  }
  for (let i = 0; i < input.views.length; i += 1) {
    const entry = input.views[i];
    const vid = entry.view.id.length > 0 ? entry.view.id : entry.view.callId;
    const card = new TailCard();
    card.kind = 'view';
    card.id = 'view:' + entry.sessionId + ':' + vid;
    card.focusKey = card.id;
    card.sessionId = entry.sessionId;
    card.view = entry.view;
    cards.push(card);
  }
  for (let i = 0; i < input.jumpRows.length; i += 1) {
    const jump = input.jumpRows[i];
    const card = new TailCard();
    card.kind = 'view-jump';
    card.id = 'view-jump:' + jump.sessionId + ':' + jump.viewId;
    card.focusKey = card.id;
    card.rowKey = jump.rowKey;
    card.label = jump.label;
    cards.push(card);
  }
  for (let i = 0; i < input.btw.length; i += 1) {
    const btwCard = input.btw[i];
    const card = new TailCard();
    card.kind = 'btw';
    card.id = 'btw:' + btwCard.id;
    card.focusKey = card.id;
    card.card = btwCard;
    card.sessionId = input.sessionId;
    cards.push(card);
  }
  const seen: Set<string> = new Set<string>();
  const out: TailCard[] = [];
  for (let i = 0; i < cards.length; i += 1) {
    if (seen.has(cards[i].id)) {
      continue;
    }
    seen.add(cards[i].id);
    out.push(cards[i]);
  }
  return out;
}

// ---------------------------------------------------------------- 列表行

/**
 * 倒序列表的三种行互不共享 key：消息行带 `msg:` 前缀的 transcript key，
 * 流式接缝行带 `stream:` 前缀的会话 id，尾部卡带 `tail:` 前缀的 spec id。
 */
export class ChatRow<T> {
  /** `'tail' | 'streaming' | 'message'`。 */
  kind: string = 'message';
  key: string = '';
  /** message 行的原始 transcript key（不含前缀）。 */
  rawKey: string = '';
  /** tail 行的 focus key。 */
  focusKey: string = '';
  /** message 行的时间戳（`''` = RN 的 `undefined`，不显示）。 */
  stamp: string = '';
  /** tail 行的卡片 spec。 */
  card?: TailCard;
  /** message 行的载荷。 */
  item?: T;
}

/** `buildChatRows` 的消息行输入。 */
export class MessageRowInput<T> {
  rawKey: string = '';
  key: string = '';
  stamp: string = '';
  item: T;

  constructor(item: T) {
    this.item = item;
  }
}

/**
 * 倒序列表的数据（index 0 = 屏幕底部）。视觉上自上而下是：旧消息 … 新消息 …
 * 流式接缝 … 尾部卡，所以数据先倒序走尾部，再接缝，再最新在前的消息。
 */
export function buildChatRows<T>(messageRows: MessageRowInput<T>[], tailCards: TailCard[],
  streamActive: boolean, sessionId: string): ChatRow<T>[] {
  const messages: ChatRow<T>[] = [];
  for (let i = 0; i < messageRows.length; i += 1) {
    const row = messageRows[i];
    const rawKey = row.rawKey.length > 0 ? row.rawKey : row.key;
    const chatRow = new ChatRow<T>();
    chatRow.kind = 'message';
    chatRow.key = 'msg:' + rawKey;
    chatRow.rawKey = rawKey;
    chatRow.item = row.item;
    chatRow.stamp = row.stamp;
    messages.push(chatRow);
  }
  const tail: ChatRow<T>[] = [];
  for (let i = 0; i < tailCards.length; i += 1) {
    const card = tailCards[i];
    const chatRow = new ChatRow<T>();
    chatRow.kind = 'tail';
    chatRow.key = 'tail:' + card.id;
    chatRow.focusKey = card.focusKey;
    chatRow.card = card;
    tail.push(chatRow);
  }
  if (tail.length === 0 && !streamActive) {
    return messages;
  }
  const out: ChatRow<T>[] = [];
  for (let i = tail.length - 1; i >= 0; i -= 1) {
    out.push(tail[i]);
  }
  if (streamActive) {
    const seam = new ChatRow<T>();
    seam.kind = 'streaming';
    seam.key = 'stream:' + sessionId;
    out.push(seam);
  }
  for (let i = 0; i < messages.length; i += 1) {
    out.push(messages[i]);
  }
  return out;
}

/**
 * 空态蒙层绝不能盖住待办卡或进行中的流：只有 transcript、尾部和流全部为空
 * 时才显示。
 */
export function emptyOf(pageLoaded: boolean, messageCount: number, tailCount: number,
  streamActive: boolean): boolean {
  return pageLoaded && messageCount === 0 && tailCount === 0 && !streamActive;
}

/** `tailScrollDecision` 的结果。 */
export class ScrollDecision {
  scroll: boolean = false;
  next: Set<string> = new Set<string>();
}

/**
 * 只有真正**新增**的尾部卡（不是已答复或已消失的）才把列表拉到底，且仅当
 * 用户本来就在底部、没有 focus 跳转在途。`prev` 传 `null` 表示刚切会话，
 * 恢复滚动位置优先。
 */
export function tailScrollDecision(prev: Set<string> | null, nextKeys: string[],
  offset: number, focusJumping: boolean): ScrollDecision {
  const next = new Set<string>();
  for (let i = 0; i < nextKeys.length; i += 1) {
    next.add(nextKeys[i]);
  }
  const decision = new ScrollDecision();
  decision.next = next;
  if (prev === null) {
    return decision;
  }
  let added = false;
  for (let i = 0; i < nextKeys.length; i += 1) {
    if (!prev.has(nextKeys[i])) {
      added = true;
      break;
    }
  }
  decision.scroll = added && offset <= 80 && !focusJumping;
  return decision;
}

// ---------------------------------------------------------------- focus 定位

/** transcript 内联视图卡的定位信息。`viewId` 为 `undefined` = RN 未带。 */
export class InlineFocusEntry {
  focusKey: string = '';
  rowKey: string = '';
  viewId?: string;
}

/** `resolveFocusTarget` 的尾部行输入。 */
export class FocusRow {
  key: string = '';
  focusKey: string = '';
}

/** focus 落点。 */
export class FocusTarget {
  rowKey: string = '';
  /** `'inline' | 'tail'`。 */
  kind: string = '';
}

/**
 * 「需要你」的 focus 落在哪：transcript 的内联卡优先于尾部卡（活卡压过它的
 * 幽影）；transcript 还没载入视图的工具调用时退到尾部行。inbox 不带会话 id 的
 * 老 host 产生 `question::q1` 这类旧 key，按后缀命中带命名空间的尾部卡。
 */
export function resolveFocusTarget(focus: string, inlineEntries: InlineFocusEntry[],
  tailRows: FocusRow[]): FocusTarget | undefined {
  for (let i = 0; i < inlineEntries.length; i += 1) {
    if (inlineEntries[i].focusKey === focus) {
      const target = new FocusTarget();
      target.rowKey = inlineEntries[i].rowKey;
      target.kind = 'inline';
      return target;
    }
  }
  for (let i = 0; i < tailRows.length; i += 1) {
    if (tailRows[i].focusKey === focus) {
      const target = new FocusTarget();
      target.rowKey = tailRows[i].key;
      target.kind = 'tail';
      return target;
    }
  }
  // 旧 key 缺会话段：`question::q1` 命中 `question:s1:q1`，
  // 裸 `view::v1` 也可能落在 transcript 的内联视图上。
  const legacy = /^(question|view)::(.+)$/.exec(focus);
  if (legacy !== null) {
    const kind = legacy[1];
    const ref = legacy[2];
    if (kind === 'view') {
      for (let i = 0; i < inlineEntries.length; i += 1) {
        const entry = inlineEntries[i];
        if (entry.viewId === ref || entry.focusKey === 'view::' + ref ||
          entry.focusKey.endsWith(':' + ref)) {
          const target = new FocusTarget();
          target.rowKey = entry.rowKey;
          target.kind = 'inline';
          return target;
        }
      }
    }
    for (let i = 0; i < tailRows.length; i += 1) {
      const row = tailRows[i];
      if (row.focusKey === kind + '::' + ref ||
        (row.focusKey.endsWith(':' + ref) && row.focusKey.startsWith(kind + ':'))) {
        const target = new FocusTarget();
        target.rowKey = row.key;
        target.kind = 'tail';
        return target;
      }
    }
  }
  return undefined;
}

/** `focusSettled` 的上一次落点记录。 */
export class FocusRecord {
  focus: string = '';
  /** `'inline' | 'tail'`。 */
  kind: string = '';
}

/**
 * 落在尾部幽灵上的 focus 跳转不是终点：transcript 载入后同一个 focus 会解析
 * 成内联卡，跳转可以再跑一次。只有内联落点才把 focus 锁死。
 */
export function focusSettled(prev: FocusRecord | undefined, focus: string,
  kind: string): boolean {
  if (prev === undefined || prev.focus !== focus) {
    return false;
  }
  return prev.kind === 'inline' || kind !== 'inline';
}
