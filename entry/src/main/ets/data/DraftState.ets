// 草稿与交互卡草稿的存放处。
//
// 两个来源合一：
// 1) **输入框草稿**（`mobile/src/screens/chat/draft-text.ts` v0.4.14 的移植）：
//    按会话键（`kind:chatId`）隔离的文本 + 版本号 + `/side` 在途锁 + 订阅通知。
//    主会话与侧栏会话的键不同 → 草稿天然互不影响；同一会话只允许一个 `/side`
//    在途提交（锁存在共享 store 里，切走再回来重建的输入框也要认得它）。
// 2) **交互卡草稿**（`mobile/src/screens/chat/draft-state.ts` v0.4.12 的移植）：
//    虚拟化聊天行里没填完的输入，按卡片身份隔离，滚动卸载不丢。
//
// ArkUI 适配说明：RN 用 React Context（`DraftProvider`/`useDrafts`）+ `usePersistentState`
// hook 把卡片状态镜像进 Map。ArkTS 没有 hook/Context：ChatPage 持有一个普通
// `Map<string, Object>`（即 RN 的 `Drafts`）传给各卡片；卡片自己的 `@Local`
// 状态负责渲染，值变化时手动 `drafts.set(key, value)` 镜像进去，挂载时读回 ——
// 语义与 `usePersistentState` 的「读初始值 → 写穿到 drafts」一致。
// 纯函数（`clearDrafts` / `keepDrafts` / 草稿版本判定）与 RN 逐行对齐，供对拍单测直接覆盖。

// ---------------------------------------------------------------- 交互卡草稿（v0.4.12）

/** `key` 是否落在 `prefix` 之下（等于，或 `prefix/` 子键）。RN 的私有 `under`。 */
export function draftUnder(key: string, prefix: string): boolean {
  return key === prefix || key.startsWith(prefix + '/');
}

/**
 * 一张交互卡的草稿键（RN `view.tsx:62-63`：`view:${sessionId}:${identity}`）。
 * `identity` 为空（既没有 view id 也没有 transcript 的 draftId）→ `''`，
 * 表示这张卡不共享草稿（RN `key === undefined`）。
 */
export function draftKeyOf(kind: string, sessionId: string, identity: string): string {
  if (identity.length === 0) {
    return '';
  }
  return kind + ':' + sessionId + ':' + identity;
}

/**
 * 清掉 `prefix` 之下（含 `prefix` 本身与 `prefix/…` 子键）的全部草稿。
 * `drafts` 传 `undefined`（还没建）或 `prefix` 传 `undefined`（卡片没有身份）
 * 时不动任何东西 —— 与 RN `clearDrafts` 的空保护一致。
 */
export function clearDrafts(drafts: Map<string, Object> | undefined,
  prefix: string | undefined): void {
  if (drafts === undefined || prefix === undefined) {
    return;
  }
  const keys: string[] = [];
  drafts.forEach((value: Object, key: string) => {
    keys.push(key);
  });
  for (let i = 0; i < keys.length; i += 1) {
    if (draftUnder(keys[i], prefix)) {
      drafts.delete(keys[i]);
    }
  }
}

/**
 * 丢掉某一类里请求已经不在等待的草稿：key 以 `kind` 开头、且不落在任何
 * `waiting` 前缀之下的被删除。还在等的保持原样（RN `keepDrafts`）。
 */
export function keepDrafts(drafts: Map<string, Object>, kind: string,
  waiting: string[]): void {
  const keys: string[] = [];
  drafts.forEach((value: Object, key: string) => {
    keys.push(key);
  });
  for (let i = 0; i < keys.length; i += 1) {
    const key = keys[i];
    if (!key.startsWith(kind)) {
      continue;
    }
    let kept = false;
    for (let j = 0; j < waiting.length; j += 1) {
      if (draftUnder(key, waiting[j])) {
        kept = true;
        break;
      }
    }
    if (!kept) {
      drafts.delete(key);
    }
  }
}

// ---------------------------------------------------------------- 输入框草稿（v0.4.14）

/** 一次草稿快照（RN `DraftSnapshot`）。 */
export class DraftSnapshot {
  text: string = '';
  version: number = 0;
}

/** 订阅回调：新快照 + 可选的「期望文本」（清理时用来判断本机内容是否已被改）。 */
export type DraftListener = (snapshot: DraftSnapshot, expectedText: string | undefined) => void;

/** 一个会话的草稿记录。只有非空文本或有在途 `/side` 时才占位。 */
class DraftEntry {
  text: string = '';
  version: number = 0;
  inFlightSide: number = 0;
}

/** `/side` 提交锁：拿到时带当前版本，用完 `release()`。 */
export class SideSubmitLock {
  version: number = 0;
  release: () => void = (): void => undefined;
}

// 每个 chatKey 一条记录，且只在值当的时候留着：草稿为空且没有在途 `/side` 就整条
// 丢弃，避免用户开过的每个会话都永久占一份。版本号来自一个**全局**计数器而不是
// 每会话自增，删掉记录后再出现也不会与清理前捕获的旧版本号撞车。
const draftEntries: Map<string, DraftEntry> = new Map<string, DraftEntry>();
const draftListeners: Map<string, Set<DraftListener>> = new Map<string, Set<DraftListener>>();
let nextDraftVersion: number = 0;

function draftEntryOf(chatKey: string): DraftEntry | undefined {
  return draftEntries.get(chatKey);
}

function pruneDraftEntry(chatKey: string): void {
  const entry = draftEntries.get(chatKey);
  if (entry !== undefined && entry.text === '' && entry.inFlightSide === 0) {
    draftEntries.delete(chatKey);
  }
}

function notifyDraft(chatKey: string, snapshot: DraftSnapshot, expectedText: string | undefined): void {
  const set = draftListeners.get(chatKey);
  if (set === undefined) {
    return;
  }
  const current: DraftListener[] = [];
  set.forEach((listener: DraftListener) => {
    current.push(listener);
  });
  for (let i = 0; i < current.length; i += 1) {
    current[i](snapshot, expectedText);
  }
}

/** 当前会话草稿文本（无记录 → `''`）。 */
export function draftTextOf(chatKey: string): string {
  const entry = draftEntryOf(chatKey);
  return entry !== undefined ? entry.text : '';
}

/** 当前会话草稿版本号（无记录 → `0`）。 */
export function draftVersionOf(chatKey: string): number {
  const entry = draftEntryOf(chatKey);
  return entry !== undefined ? entry.version : 0;
}

/** 当前会话草稿快照。 */
export function draftSnapshotOf(chatKey: string): DraftSnapshot {
  const snapshot = new DraftSnapshot();
  snapshot.text = draftTextOf(chatKey);
  snapshot.version = draftVersionOf(chatKey);
  return snapshot;
}

/** 测试可见性：该会话是否还占着一条记录。 */
export function draftEntryExists(chatKey: string): boolean {
  return draftEntries.has(chatKey);
}

/**
 * 写入草稿文本，返回 **新版本号**；文本与现值相同则不递增、直接返回旧版本
 * （RN `keepDraftText`）。写空后若没有在途锁会顺手丢掉记录。
 */
export function keepDraftText(chatKey: string, text: string): number {
  const current = draftEntryOf(chatKey);
  if (current !== undefined && text === current.text) {
    return current.version;
  }
  nextDraftVersion += 1;
  const version = nextDraftVersion;
  if (current === undefined) {
    const created = new DraftEntry();
    created.text = text;
    created.version = version;
    draftEntries.set(chatKey, created);
  } else {
    current.text = text;
    current.version = version;
  }
  if (text === '') {
    pruneDraftEntry(chatKey);
  }
  const snapshot = new DraftSnapshot();
  snapshot.text = text;
  snapshot.version = version;
  notifyDraft(chatKey, snapshot, undefined);
  return version;
}

/**
 * 仅当存储里的草稿仍是「提交时的文本 + 版本」时才清空（RN `clearDraftTextIfUnchanged`）。
 * 用户在等待期间又改了草稿 → 返回 false，不动它。
 */
export function clearDraftTextIfUnchanged(chatKey: string, expectedText: string,
  expectedVersion: number | undefined): boolean {
  const current = draftEntryOf(chatKey);
  const currentText = current !== undefined ? current.text : '';
  if (currentText !== expectedText) {
    return false;
  }
  if (expectedVersion !== undefined) {
    const currentVersion = current !== undefined ? current.version : 0;
    if (currentVersion !== expectedVersion) {
      return false;
    }
  }
  nextDraftVersion += 1;
  const version = nextDraftVersion;
  if (current !== undefined) {
    current.text = '';
    current.version = version;
  }
  pruneDraftEntry(chatKey);
  const snapshot = new DraftSnapshot();
  snapshot.text = '';
  snapshot.version = version;
  notifyDraft(chatKey, snapshot, expectedText);
  return true;
}

/**
 * 取得 `/side` 提交锁。锁按 chatKey 存、不挂在输入框实例上：切走再切回来会重建
 * 输入框，新实例也必须尊重上一个实例已经发出的提交。已有在途提交时返回
 * `undefined`（调用方直接不提交）。锁一直持有到 side-ask 回包结束，期间空草稿
 * 也不会把记录 prune 掉（版本连续性）。
 */
export function acquireSideSubmitLock(chatKey: string): SideSubmitLock | undefined {
  const existing = draftEntryOf(chatKey);
  if (existing !== undefined && existing.inFlightSide > 0) {
    return undefined;
  }
  let entry = existing;
  if (entry === undefined) {
    entry = new DraftEntry();
    draftEntries.set(chatKey, entry);
  }
  const held = entry;
  held.inFlightSide += 1;
  const lock = new SideSubmitLock();
  lock.version = held.version;
  let active = true;
  lock.release = (): void => {
    // 单次且绑定到签发时的记录：迟到的（或重复的）release 绝不能撤掉之后取得的
    // 新锁。
    if (!active) {
      return;
    }
    active = false;
    if (draftEntryOf(chatKey) !== held || held.inFlightSide === 0) {
      return;
    }
    held.inFlightSide -= 1;
    pruneDraftEntry(chatKey);
  };
  return lock;
}

/** 该会话是否有 `/side` 提交在途。 */
export function sideSubmitInFlight(chatKey: string): boolean {
  const entry = draftEntryOf(chatKey);
  return (entry !== undefined ? entry.inFlightSide : 0) > 0;
}

/** 订阅某会话草稿变化，返回退订闭包（RN `subscribeDraftText`）。 */
export function subscribeDraftText(chatKey: string, listener: DraftListener): () => void {
  let set = draftListeners.get(chatKey);
  if (set === undefined) {
    set = new Set<DraftListener>();
    draftListeners.set(chatKey, set);
  }
  set.add(listener);
  return (): void => {
    const current = draftListeners.get(chatKey);
    if (current === undefined) {
      return;
    }
    current.delete(listener);
    if (current.size === 0) {
      draftListeners.delete(chatKey);
    }
  };
}

/** 清空全部草稿记录与订阅（单测隔离用；运行期不调用）。 */
export function resetDraftStoreForTest(): void {
  draftEntries.clear();
  draftListeners.clear();
  nextDraftVersion = 0;
}
