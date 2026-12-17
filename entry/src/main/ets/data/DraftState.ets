// 交互卡活在虚拟化的聊天行里。它们没填完的输入保存在内存里、每个打开的聊天
// 一份 store，滚动时被卸载的行不会丢输入。离开聊天或换电脑时整份丢弃。
// （`mobile/src/screens/chat/draft-state.ts` v0.4.12 的移植。）
//
// ArkUI 适配说明：RN 用 React Context（`DraftProvider`/`useDrafts`）+ `usePersistentState`
// hook 把卡片状态镜像进 Map。ArkTS 没有 hook/Context：ChatPage 持有一个普通
// `Map<string, Object>`（即 RN 的 `Drafts`）传给各卡片；卡片自己的 `@Local`
// 状态负责渲染，值变化时手动 `drafts.set(key, value)` 镜像进去，挂载时读回 ——
// 语义与 `usePersistentState` 的「读初始值 → 写穿到 drafts」一致。
// 纯函数（`clearDrafts` / `keepDrafts`）与 RN 逐行对齐，供对拍单测直接覆盖。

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
