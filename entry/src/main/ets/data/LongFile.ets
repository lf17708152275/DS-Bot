// 长文（`whole` / `file`）相关的纯函数。
//
// 单独成文件的原因有两条：
//   1. 这些规则在 RN 里是纯函数（`screens/chat/settled.ts`、`items.tsx:99`），
//      放进 `view/ChatItems.ets` 会被 ArkUI 依赖裹住，单测无法直接导入；
//   2. 会话页（`ChatPage`）与气泡（`ChatItems`）都要用同一套判定，放一处不会走偏。
//
// 对齐来源：`mobile/src/screens/chat/settled.ts:23`（`stripLongNote`）、
// `mobile/src/screens/chat/items.tsx:99`（`wholeFile`）、`team/file-preview.ts:35`（`fileTarget`）。

import { ChatFileRef, ChatItem } from './Models';
import { ChatFileTarget } from './api/FileApi';

/**
 * 长文被截断时，正文开头会留一行说明标记：
 * `[A long message: 1234 characters. …]`。
 * RN 在显示前把它剥掉，否则气泡里会先出现一串英文方括号提示。
 */
export function stripLongNote(text: string): string {
  return text.replace(/^\[A long message: \d+ characters\.[^\]\n]*\]\r?\n/, '');
}

/**
 * 这条消息对应的「整份文件」：先看 `item.file`，再看 `whole.file`（解析成 `item.wholeFile`），
 * **两者都必须带 `attachmentId`**。只有 `seq` 的旧数据在 RN 里也不给「读取全文」入口。
 */
export function wholeFileOf(item: ChatItem): ChatFileRef | undefined {
  const direct = item.file;
  if (direct !== undefined && direct.attachmentId !== undefined && direct.attachmentId.length > 0) {
    return direct;
  }
  const whole = item.wholeFile;
  if (whole !== undefined && whole.attachmentId !== undefined && whole.attachmentId.length > 0) {
    return whole;
  }
  return undefined;
}

/** 把 `ChatFileRef` 摊成 `file-text` / `file-download` 认的 target（RN `fileTarget`）。 */
export function fileTargetOf(ref: ChatFileRef, sessionId: string): ChatFileTarget {
  const target = new ChatFileTarget();
  target.name = ref.name;
  const sid = ref.sessionId !== undefined && ref.sessionId.length > 0 ? ref.sessionId : sessionId;
  if (sid.length > 0) {
    target.sessionId = sid;
  }
  if (ref.attachmentId !== undefined && ref.attachmentId.length > 0) {
    target.attachmentId = ref.attachmentId;
  } else {
    target.seq = ref.seq;
    target.index = ref.index;
  }
  return target;
}
