// 从侧栏页发送时该做什么（`mobile/src/screens/chat/side-send.ts` v0.4.14 的移植）。
//
// 只有「当前没开任何旁聊」的页面才新建一个；已打开但还没进列表的旁聊要等；
// 已关闭或被删除的旁聊则拒绝 —— 草稿绝不能被发到别处去。
//
// 「会话消失」只在**有证据**时成立：之前见过它，或打开它之后取得的全量状态里
// 仍没有它（host 先建会话再返回 id）。只是列表还没追上（loading）不算证据。

/** 侧栏列表里的一项（RN `SideChatLike`）。 */
export class SideChatLike {
  chatId?: string;
  id?: string;
}

/** 旁聊 id：优先 `chatId`，否则旧的 `id`，都没有 → `''`。 */
export function sideChatIdOf(chat: SideChatLike): string {
  // `??` 语义：只有 `undefined`/`null` 才回退，空串 `''` 原样返回。
  if (chat.chatId !== undefined) {
    return chat.chatId;
  }
  if (chat.id !== undefined) {
    return chat.id;
  }
  return '';
}

/** 发送计划种类（RN 联合类型改具名常量）。 */
export const SIDE_PLAN_NEW: string = 'new';
export const SIDE_PLAN_ASK: string = 'ask';
export const SIDE_PLAN_LOADING: string = 'loading';
export const SIDE_PLAN_GONE: string = 'gone';

/** 发送计划：`kind` + 仅 `ask` 时有意义的 `chatId`。 */
export class SideSendPlan {
  kind: string = SIDE_PLAN_NEW;
  chatId: string = '';
}

/** `sideSendPlan` 的入参（RN 的对象字面量参数）。 */
export class SideSendInput {
  /** 当前打开的旁聊 id；没开 → `undefined`（对应 RN 的 `null`）。 */
  openId?: string;
  chats: SideChatLike[] = [];
  gone: boolean = false;
}

/**
 * 决定这次发送走哪条路（RN `sideSendPlan`）：
 * 没开旁聊 → 新建；列表里有它 → 直接问；已判定消失 → 拒绝；否则 → 等列表。
 */
export function sideSendPlan(input: SideSendInput): SideSendPlan {
  const plan = new SideSendPlan();
  const openId = input.openId;
  if (openId === undefined) {
    plan.kind = SIDE_PLAN_NEW;
    return plan;
  }
  for (let i = 0; i < input.chats.length; i += 1) {
    if (sideChatIdOf(input.chats[i]) === openId) {
      plan.kind = SIDE_PLAN_ASK;
      plan.chatId = openId;
      return plan;
    }
  }
  plan.kind = input.gone ? SIDE_PLAN_GONE : SIDE_PLAN_LOADING;
  return plan;
}

/** `sideChatGone` 的入参（RN 的对象字面量参数）。 */
export class SideChatGoneInput {
  openId?: string;
  chats: SideChatLike[] = [];
  /** 本次打开以来见过的旁聊 id。 */
  seen: Set<string> = new Set<string>();
  botId: string = '';
  /** 打开该旁聊之后取得的全量状态（`{ sideChats: { [botId]: SideChatLike[] } }`）。 */
  fresh?: Object;
}

/**
 * 该旁聊是否已消失（RN `sideChatGone`）。列表里有它 → 没消失；之前见过 → 消失；
 * 全量状态里有 `sideChats` 记录但不含它 → 消失；否则只是列表没追上 → 没消失。
 */
export function sideChatGone(input: SideChatGoneInput): boolean {
  const openId = input.openId;
  if (openId === undefined) {
    return false;
  }
  for (let i = 0; i < input.chats.length; i += 1) {
    if (sideChatIdOf(input.chats[i]) === openId) {
      return false;
    }
  }
  if (input.seen.has(openId)) {
    return true;
  }
  const fresh = input.fresh;
  if (fresh === undefined) {
    return false;
  }
  const outer = fresh as Record<string, Object>;
  const sideChats = outer['sideChats'];
  if (sideChats === null || sideChats === undefined || typeof sideChats !== 'object') {
    return false;
  }
  const byBot = sideChats as Record<string, Object>;
  const list = byBot[input.botId];
  // 上游 `!(Array.isArray(list) && list.some(...))`：该 bot 的列表缺失/不是数组
  // 一律算「消失」（全量状态里确实没有它），不能当作「列表还没追上」。
  if (list === null || list === undefined || !Array.isArray(list)) {
    return true;
  }
  const arr = list as Object[];
  for (let i = 0; i < arr.length; i += 1) {
    const chat = arr[i];
    if (chat !== null && chat !== undefined && typeof chat === 'object') {
      if (sideChatIdOf(chat as SideChatLike) === openId) {
        return false;
      }
    }
  }
  return true;
}
