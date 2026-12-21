// `state` 逐块合并（ADR-2）。
//
// 替换 Demo 里 `TeamStore.mergeTeam`（旧实现只在 `unchanged === true` 时保留 7 个字段，
// 其余 20 多块被静默丢成空 —— 表现是“审批卡片闪一下就消失”）。
//
// 语义：
// - `next.X === undefined` → 本次没带 → 用 `prev.X`（增量轮询与 unchanged 轮询同一条规则）；
// - `next.X` 是空 Map/空数组 → host 明确清空 → 用空值；
// - `activity` / `botTails` / `work.turns` → **按 key 覆盖**，不整块替换；
// - 合并完把 `botTails` 投影到 `bots[]`（RN `team/mark-state.ts:mergeTeamState` 的行为）。

import { BotTail, TeamState } from './Models';

/** 通用：next 未定义 → 保留 prev；否则用 next（含空 Map）。 */
function mergeBlock<T>(prev: T | undefined, next: T | undefined): T | undefined {
  return next === undefined ? prev : next;
}

/** 通用：按 key 覆盖（next 的 key 覆盖 prev 的同名项，prev 独有的 key 保留）。 */
function mergeKeyed<T>(prev: Map<string, T> | undefined, next: Map<string, T> | undefined): Map<string, T> | undefined {
  if (next === undefined) {
    return prev;
  }
  if (prev === undefined) {
    return next;
  }
  const out = new Map<string, T>();
  prev.forEach((value: T, key: string) => {
    out.set(key, value);
  });
  next.forEach((value: T, key: string) => {
    out.set(key, value);
  });
  return out;
}

/**
 * `botTails`：**整块替换**（next 带了就用 next，没带才保留 prev）。
 *
 * 与上游 `mergeTeamState` 的 `{ ...prev, ...next }` 语义一致 —— 上游是字段级浅覆盖，
 * `next.botTails` 一旦出现就整体替换。早先这里按 key 合并，导致「尾巴消失的会话」
 * 会一直保留旧的 `preview/lastAt`（D-103）。
 */
export function mergeBotTails(prev: Map<string, BotTail> | undefined, next: Map<string, BotTail> | undefined): Map<string, BotTail> | undefined {
  return mergeBlock<Map<string, BotTail>>(prev, next);
}

/**
 * 把 `botTails` 的实时尾巴投影到 `bots[]`：`lastAt/lastBotAt/latestTurn/preview`
 * 只在尾巴带了该字段时才覆盖（RN 用 `??`，这里用 `!== undefined`）。
 */
function projectBotTails(state: TeamState): TeamState {
  const tails = state.botTails;
  if (tails === undefined || tails.size === 0 || state.bots.length === 0) {
    return state;
  }
  for (let i = 0; i < state.bots.length; i += 1) {
    const bot = state.bots[i];
    const tail = tails.get(bot.id);
    if (tail === undefined) {
      continue;
    }
    if (tail.lastAt !== undefined) {
      bot.lastAt = tail.lastAt;
    }
    if (tail.lastBotAt !== undefined) {
      bot.lastBotAt = tail.lastBotAt;
    }
    if (tail.latestTurn !== undefined) {
      bot.latestTurn = tail.latestTurn;
    }
    if (tail.preview !== undefined) {
      bot.preview = tail.preview;
    }
  }
  return state;
}

export function mergeTeamState(prev: TeamState | undefined, next: TeamState): TeamState {
  if (prev === undefined) {
    next.botsCarried = true;
    return projectBotTails(next);
  }
  const merged = next;

  // T1 基线
  if (!merged.botsCarried) {
    merged.bots = prev.bots;
  }
  merged.rooms = mergeBlock(prev.rooms, next.rooms);
  merged.agents = mergeBlock(prev.agents, next.agents);
  // 侧栏分区（US6）：没带保留上一份，带了整块替换（`[]` = host 明确清空）。
  merged.sections = mergeBlock(prev.sections, next.sections);
  merged.mainBotId = mergeBlock(prev.mainBotId, next.mainBotId);
  merged.mainBotIds = mergeBlock(prev.mainBotIds, next.mainBotIds);
  merged.models = mergeBlock(prev.models, next.models);
  merged.defaultModel = mergeBlock(prev.defaultModel, next.defaultModel);
  merged.memory = mergeBlock(prev.memory, next.memory);
  merged.prefs = mergeBlock(prev.prefs, next.prefs);
  merged.workspace = mergeBlock(prev.workspace, next.workspace);
  merged.dataPath = mergeBlock(prev.dataPath, next.dataPath);
  merged.version = mergeBlock(prev.version, next.version);
  // 权限三档目录（RN `manage.tsx:233`）：没带就保留上一份，带了就整块替换。
  merged.permissions = mergeBlock(prev.permissions, next.permissions);
  merged.readOnly = mergeBlock(prev.readOnly, next.readOnly);
  // 附件大小上限（RN `connection.ts:214` `team.imageLimits`）：没带保留，带了整块替换。
  merged.imageLimits = mergeBlock(prev.imageLimits, next.imageLimits);

  // T2 卡片块
  merged.questions = mergeBlock(prev.questions, next.questions);
  merged.views = mergeBlock(prev.views, next.views);
  merged.secretRequests = mergeBlock(prev.secretRequests, next.secretRequests);
  // 管理页「密钥」列表（RN `team.secrets`）：没带就保留上一份，带了空数组就是清空。
  merged.secrets = mergeBlock(prev.secrets, next.secrets);
  merged.connectorRequests = mergeBlock(prev.connectorRequests, next.connectorRequests);
  merged.mailRequests = mergeBlock(prev.mailRequests, next.mailRequests);
  merged.learning = mergeBlock(prev.learning, next.learning);
  merged.btwCards = mergeBlock(prev.btwCards, next.btwCards);
  merged.sideChats = mergeBlock(prev.sideChats, next.sideChats);
  merged.browserHolds = mergeBlock(prev.browserHolds, next.browserHolds);
  merged.capabilities = mergeBlock(prev.capabilities, next.capabilities);
  merged.connectors = mergeBlock(prev.connectors, next.connectors);
  merged.inbox = mergeBlock(prev.inbox, next.inbox);
  merged.capabilityStatusesByName = mergeBlock(prev.capabilityStatusesByName, next.capabilityStatusesByName);
  merged.capabilityStatusesByBot = mergeBlock(prev.capabilityStatusesByBot, next.capabilityStatusesByBot);

  // T3 工作态
  merged.computerLive = mergeBlock(prev.computerLive, next.computerLive);
  // `work` 整块替换（上游 `{ ...prev, ...next }` 是字段级浅覆盖，`work` 整个换掉）。
  // 早先这里对 `turns` 做了按 key 合并、对 `activity`/`botTails` 也按 key 合并，
  // 会让「已结束」的条目永远留在本地 —— 典型症状是会话页输入框上方的
  // 「工作中」状态在 Bot 干完活后不消失，只有杀进程重启才清（D-103）。
  merged.work = mergeBlock(prev.work, next.work);
  merged.activity = mergeBlock(prev.activity, next.activity);
  merged.botTails = mergeBotTails(prev.botTails, next.botTails);
  merged.exchangeTurns = mergeBlock(prev.exchangeTurns, next.exchangeTurns);

  // 合并后的 merged 就是完整快照，下一轮不必再回退。
  merged.botsCarried = true;
  return projectBotTails(merged);
}

