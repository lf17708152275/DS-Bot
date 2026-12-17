// 学习卡的行模型（`ds-bot/src/shared/learning-card-model.js` v0.4.12 的移植，T022）。
// 纯数据与纯函数，无 UI、无 SDK：`agentEditRows` / `lineDiff` / `answerKeepsCard`
// 由 `view/PendingCards.ets` 的 LearningBody（聊天尾卡）与 US3 的 transcript 学习卡共用。
//
// 范围：本轮先落 T022 有消费方的部分；`proposalPlacement` / `answerFailure` /
// `proposalCards` / `withoutEntry` 的输入（turns 位置记录、失败草稿表）随 US3 的
// transcript 卡片任务（T026+）补齐（差异台账 D-054）。

import { LearningEdit } from './Models';

/** diff 的一行：`kind` 为 `'added' | 'removed' | 'same'`（RN 同名 kind）。 */
export class LearningRow {
  kind: string = 'same';
  line: string = '';
  /** RN `lineDiff` 给 same/added 行编的行号（after 侧）；渲染暂不用，对拍保留。 */
  number?: number;
}

/** RN `fileLines`：掐掉尾部换行后按 `\n` 切（空串 = 空表）。 */
export function fileLines(text: string): string[] {
  const body = text.replace(/\n+$/, '');
  return body.length === 0 ? [] : body.split('\n');
}

/** RN `editLines`：agent 编辑块的 old/text 可能带 `\r`，按 `\r?\n` 切。 */
export function editLines(text: string): string[] {
  return text.split(/\r?\n/);
}

/** RN `agentEditRows`：一条 AGENTS.md 编辑 = 删旧（op≠add）+ 增新（op≠remove）。 */
export function agentEditRows(edit: LearningEdit): LearningRow[] {
  const rows: LearningRow[] = [];
  if (edit.op !== 'add') {
    const old = editLines(edit.old);
    for (let i = 0; i < old.length; i += 1) {
      const row = new LearningRow();
      row.kind = 'removed';
      row.line = old[i];
      rows.push(row);
    }
  }
  if (edit.op !== 'remove') {
    const next = editLines(edit.text);
    for (let i = 0; i < next.length; i += 1) {
      const row = new LearningRow();
      row.kind = 'added';
      row.line = next[i];
      rows.push(row);
    }
  }
  return rows;
}

/** 单元数超过该阈值时 LCS 退化成「全删 + 全增」（RN `DIFF_CELLS`）。 */
const DIFF_CELLS: number = 250000;

/** RN `lineDiff`：先裁掉公共前后缀，中间 LCS；same/added 行带 after 侧行号。 */
export function lineDiff(before: string, after: string): LearningRow[] {
  const a = fileLines(before);
  const b = fileLines(after);
  let start = 0;
  while (start < a.length && start < b.length && a[start] === b[start]) {
    start += 1;
  }
  let tail = 0;
  while (tail < a.length - start && tail < b.length - start &&
    a[a.length - 1 - tail] === b[b.length - 1 - tail]) {
    tail += 1;
  }
  const rows: LearningRow[] = [];
  for (let i = 0; i < start; i += 1) {
    const row = new LearningRow();
    row.kind = 'same';
    row.line = b[i];
    row.number = i + 1;
    rows.push(row);
  }
  const midA = a.slice(start, a.length - tail);
  const midB = b.slice(start, b.length - tail);
  if (midA.length * midB.length > DIFF_CELLS) {
    for (let i = 0; i < midA.length; i += 1) {
      const row = new LearningRow();
      row.kind = 'removed';
      row.line = midA[i];
      rows.push(row);
    }
    for (let j = 0; j < midB.length; j += 1) {
      const row = new LearningRow();
      row.kind = 'added';
      row.line = midB[j];
      row.number = start + j + 1;
      rows.push(row);
    }
  } else {
    const width = midB.length + 1;
    const keep: number[] = [];
    const cells = (midA.length + 1) * width;
    for (let i = 0; i < cells; i += 1) {
      keep.push(0);
    }
    for (let i = midA.length - 1; i >= 0; i -= 1) {
      for (let j = midB.length - 1; j >= 0; j -= 1) {
        const here = i * width + j;
        if (midA[i] === midB[j]) {
          keep[here] = keep[(i + 1) * width + j + 1] + 1;
        } else {
          const down = keep[(i + 1) * width + j];
          const right = keep[i * width + j + 1];
          keep[here] = down >= right ? down : right;
        }
      }
    }
    let i = 0;
    let j = 0;
    while (i < midA.length || j < midB.length) {
      const row = new LearningRow();
      if (i < midA.length && j < midB.length && midA[i] === midB[j]) {
        row.kind = 'same';
        row.line = midB[j];
        row.number = start + j + 1;
        i += 1;
        j += 1;
      } else if (i < midA.length &&
        (j === midB.length || keep[(i + 1) * width + j] >= keep[i * width + j + 1])) {
        row.kind = 'removed';
        row.line = midA[i];
        i += 1;
      } else {
        row.kind = 'added';
        row.line = midB[j];
        row.number = start + j + 1;
        j += 1;
      }
      rows.push(row);
    }
  }
  const offset = b.length - tail;
  for (let i = offset; i < b.length; i += 1) {
    const row = new LearningRow();
    row.kind = 'same';
    row.line = b[i];
    row.number = i + 1;
    rows.push(row);
  }
  return rows;
}

/**
 * RN `answerKeepsCard`：除 `bot/stale`（host 已定案，重试无门）外，一切失败都保卡
 * 可重试。参数收 `ApiError.code`（RN 收整个 failure 对象取 `.code`）。
 */
export function answerKeepsCard(failureCode: string): boolean {
  return failureCode !== 'bot/stale';
}
