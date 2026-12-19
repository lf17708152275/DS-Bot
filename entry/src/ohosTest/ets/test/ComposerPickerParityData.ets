// 由 `tools/parity/gen-composer-picker-parity.mjs` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 `tools/parity/composer-picker-parity.json`。

export class PickTrigger {
  kind: string = '';
  start: number = 0;
  end: number = 0;
  query: string = '';
}

export class PickItem {
  key: string = '';
  kind: string = '';
  label: string = '';
  description: string = '';
  insertText: string = '';
  command: string = '';
  badge: string = '';
  everyone: boolean = false;
  aliasesCsv: string = '';
}

export class PickBotSeed {
  id: string = '';
  name: string = '';
  role: string = '';
  hidden: boolean = false;
  capabilitiesCsv: string = '';
}

export class PickCapSeed {
  name: string = '';
  kind: string = '';
  approved: boolean = true;
  status: string = '';
  description: string = '';
  itemsCsv: string = '';
}

export class PickTriggerCase {
  name: string = '';
  text: string = '';
  caret: number = 0;
  mentionNamesCsv: string = '';
  expected: PickTrigger = new PickTrigger();
  expectedKey: string = '';
}

export class PickMentionCase {
  name: string = '';
  chatKind: string = 'bot';
  botId: string = '';
  roomMembersCsv: string = '';
  query: string = '';
  expected: PickItem[] = [];
}

export class PickSlashCase {
  name: string = '';
  chatKind: string = 'bot';
  botId: string = '';
  roomMembersCsv: string = '';
  canSide: boolean = false;
  canSchedules: boolean = false;
  canDetails: boolean = false;
  canMemory: boolean = false;
  query: string = '';
  noCapabilities: boolean = false;
  expected: PickItem[] = [];
}

export class PickInsertCase {
  name: string = '';
  mode: string = 'trigger';
  text: string = '';
  start: number = 0;
  end: number = 0;
  insertText: string = '';
  mentionNamesCsv: string = '';
  expectedText: string = '';
  expectedCaret: number = 0;
}

export class PickCaretCase {
  name: string = '';
  prev: string = '';
  next: string = '';
  prevCaret: number = 0;
  expected: number = 0;
}

export class PickLocalCase {
  name: string = '';
  raw: string = '';
  chatKind: string = 'bot';
  botId: string = '';
  roomMembersCsv: string = '';
  canSide: boolean = false;
  canSchedules: boolean = false;
  canDetails: boolean = false;
  canMemory: boolean = false;
  hasAttachments: boolean = false;
  expectedKind: string = '';
  expectedText: string = '';
  expectedMessage: string = '';
}

export class PickDraftCase {
  name: string = '';
  mounted: boolean = true;
  submitted: string = '';
  submittedVersion: number = 0;
  currentText: string = '';
  currentVersion: number = 0;
  storedDraft: string = '';
  storedVersion: number = 0;
  expectedResult: string = '';
  expectedMountedCleared: boolean = false;
  expectedStoredCleared: boolean = false;
}

export class PickSideOpenCase {
  name: string = '';
  mounted: boolean = true;
  focused: boolean = true;
  activeKey: string = '';
  latestKey: string = '';
  expected: boolean = false;
}

export const PICK_EVERYONE_LABEL: string = "所有人";
export const PICK_ERROR_SIDE_PRIVATE: string = "旁聊仅支持在 Bot 私聊中使用。";
export const PICK_ERROR_SIDE_ATTACH: string = "/side 不支持发送附件。";
export const PICK_ERROR_SIDE_QUESTION: string = "请在 /side 后面输入问题。";

export const PICK_BOT_SEEDS: PickBotSeed[] = [
  { id: "b1", name: "Coder", role: "Writes code", hidden: false, capabilitiesCsv: "review,deploy" },
  { id: "b2", name: "Alice Smith", role: "Reviews", hidden: false, capabilitiesCsv: "" },
  { id: "b3", name: "Alice", role: "", hidden: false, capabilitiesCsv: "" },
  { id: "b4", name: "Writer", role: "", hidden: true, capabilitiesCsv: "" },
  { id: "b5", name: "小王", role: "助理", hidden: false, capabilitiesCsv: "" },
];

export const PICK_CAP_SEEDS: PickCapSeed[] = [
  { name: "review", kind: "skill", approved: true, status: "approved", description: "Review the diff", itemsCsv: "" },
  { name: "deploy", kind: "skill", approved: true, status: "approved", description: "Ship it", itemsCsv: "" },
  { name: "secret", kind: "skill", approved: false, status: "approved", description: "Not approved", itemsCsv: "" },
  { name: "waiting", kind: "skill", approved: true, status: "needs-approval", description: "Needs approval", itemsCsv: "" },
  { name: "pack", kind: "pack", approved: true, status: "approved", description: "Pack", itemsCsv: "review,deploy" },
];

export const PICK_TRIGGER_CASES: PickTriggerCase[] = [
  { name: "slash-empty", text: "/", caret: 1, mentionNamesCsv: "Coder,Alice", expected: { kind: "command", start: 0, end: 1, query: "" }, expectedKey: "command:0" },
  { name: "slash-token", text: "/sch", caret: 4, mentionNamesCsv: "Coder", expected: { kind: "command", start: 0, end: 4, query: "sch" }, expectedKey: "command:0" },
  { name: "slash-space-closes", text: "/side hi", caret: 8, mentionNamesCsv: "Coder", expected: { kind: "", start: 0, end: 0, query: "" }, expectedKey: "" },
  { name: "slash-completes-ascii", text: "/sch", caret: 3, mentionNamesCsv: "Coder", expected: { kind: "command", start: 0, end: 4, query: "sc" }, expectedKey: "command:0" },
  { name: "mention-at", text: "@", caret: 1, mentionNamesCsv: "Coder,Alice Smith,Alice", expected: { kind: "mention", start: 0, end: 1, query: "" }, expectedKey: "mention:0" },
  { name: "mention-prefix", text: "@Ali", caret: 4, mentionNamesCsv: "Coder,Alice Smith,Alice", expected: { kind: "mention", start: 0, end: 4, query: "Ali" }, expectedKey: "mention:0" },
  { name: "mention-midword-negated", text: "mail me@home", caret: 12, mentionNamesCsv: "Coder", expected: { kind: "", start: 0, end: 0, query: "" }, expectedKey: "" },
  { name: "mention-space-bound", text: "hi @Cod", caret: 7, mentionNamesCsv: "Coder", expected: { kind: "mention", start: 3, end: 7, query: "Cod" }, expectedKey: "mention:3" },
  { name: "mention-multiworld-span", text: "@Alice Smith please", caret: 12, mentionNamesCsv: "Alice Smith,Alice", expected: { kind: "mention", start: 0, end: 12, query: "Alice Smith" }, expectedKey: "mention:0" },
  { name: "mention-inside-code", text: "`@Cod`", caret: 5, mentionNamesCsv: "Coder", expected: { kind: "", start: 0, end: 0, query: "" }, expectedKey: "" },
  { name: "mention-other-bot-prefix", text: "@Alic", caret: 5, mentionNamesCsv: "Alice Smith,Alice", expected: { kind: "mention", start: 0, end: 5, query: "Alic" }, expectedKey: "mention:0" },
  { name: "mention-after-comma", text: "hello,@Cod", caret: 11, mentionNamesCsv: "Coder", expected: { kind: "", start: 0, end: 0, query: "" }, expectedKey: "" },
  { name: "mention-cjk-no-space", text: "请@小王看看", caret: 5, mentionNamesCsv: "小王", expected: { kind: "", start: 0, end: 0, query: "" }, expectedKey: "" },
];

export const PICK_MENTION_CASES: PickMentionCase[] = [
  { name: "room-all", chatKind: "room", botId: "", roomMembersCsv: "b1,b2,b3", query: "", expected: [{ key: "bot:b1", kind: "mention", label: "Coder", description: "Writes code", insertText: "@Coder ", command: "", badge: "", everyone: false, aliasesCsv: "" }, { key: "bot:b2", kind: "mention", label: "Alice Smith", description: "Reviews", insertText: "@Alice Smith ", command: "", badge: "", everyone: false, aliasesCsv: "" }, { key: "bot:b3", kind: "mention", label: "Alice", description: "", insertText: "@Alice ", command: "", badge: "", everyone: false, aliasesCsv: "" }, { key: "everyone", kind: "mention", label: "所有人", description: "3 members", insertText: "@所有人 ", command: "", badge: "", everyone: true, aliasesCsv: "" }] },
  { name: "room-filter", chatKind: "room", botId: "", roomMembersCsv: "b1,b2,b3", query: "ali", expected: [{ key: "bot:b2", kind: "mention", label: "Alice Smith", description: "Reviews", insertText: "@Alice Smith ", command: "", badge: "", everyone: false, aliasesCsv: "" }, { key: "bot:b3", kind: "mention", label: "Alice", description: "", insertText: "@Alice ", command: "", badge: "", everyone: false, aliasesCsv: "" }] },
  { name: "room-everyone-filter", chatKind: "room", botId: "", roomMembersCsv: "b1,b2,b3", query: "所", expected: [{ key: "everyone", kind: "mention", label: "所有人", description: "3 members", insertText: "@所有人 ", command: "", badge: "", everyone: true, aliasesCsv: "" }] },
  { name: "room-single-member-no-everyone", chatKind: "room", botId: "", roomMembersCsv: "b1", query: "", expected: [{ key: "bot:b1", kind: "mention", label: "Coder", description: "Writes code", insertText: "@Coder ", command: "", badge: "", everyone: false, aliasesCsv: "" }] },
  { name: "bot-others-visible", chatKind: "bot", botId: "b1", roomMembersCsv: "", query: "", expected: [{ key: "bot:b2", kind: "mention", label: "Alice Smith", description: "Reviews", insertText: "@Alice Smith ", command: "", badge: "", everyone: false, aliasesCsv: "" }, { key: "bot:b3", kind: "mention", label: "Alice", description: "", insertText: "@Alice ", command: "", badge: "", everyone: false, aliasesCsv: "" }, { key: "bot:b5", kind: "mention", label: "小王", description: "助理", insertText: "@小王 ", command: "", badge: "", everyone: false, aliasesCsv: "" }] },
  { name: "bot-filter-exact-rank", chatKind: "bot", botId: "b1", roomMembersCsv: "", query: "alice", expected: [{ key: "bot:b3", kind: "mention", label: "Alice", description: "", insertText: "@Alice ", command: "", badge: "", everyone: false, aliasesCsv: "" }, { key: "bot:b2", kind: "mention", label: "Alice Smith", description: "Reviews", insertText: "@Alice Smith ", command: "", badge: "", everyone: false, aliasesCsv: "" }] },
  { name: "agent-none", chatKind: "agent", botId: "b1", roomMembersCsv: "", query: "", expected: [] },
];

export const PICK_SLASH_CASES: PickSlashCase[] = [
  { name: "bot-all-commands", chatKind: "bot", botId: "b1", roomMembersCsv: "", canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: "", noCapabilities: false, expected: [{ key: "cmd:side", kind: "command", label: "旁聊", description: "Ask without interrupting", insertText: "/side ", command: "/side", badge: "", everyone: false, aliasesCsv: "side" }, { key: "cmd:scheduled-task", kind: "command", label: "定时任务", description: "打开当前对话的定时任务", insertText: "/scheduled-task ", command: "/scheduled-task", badge: "", everyone: false, aliasesCsv: "schedule,scheduled-task,cron" }, { key: "cmd:details", kind: "command", label: "详情", description: "View conversation details", insertText: "/details ", command: "/details", badge: "", everyone: false, aliasesCsv: "details,info" }, { key: "cmd:memory", kind: "command", label: "记忆", description: "查看和编辑已保存的记忆", insertText: "/memory ", command: "/memory", badge: "", everyone: false, aliasesCsv: "memory" }, { key: "skill:review", kind: "command", label: "review", description: "Review the diff", insertText: "/review ", command: "/review", badge: "技能", everyone: false, aliasesCsv: "" }, { key: "skill:deploy", kind: "command", label: "deploy", description: "Ship it", insertText: "/deploy ", command: "/deploy", badge: "技能", everyone: false, aliasesCsv: "" }] },
  { name: "room-commands", chatKind: "room", botId: "", roomMembersCsv: "b1", canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: "", noCapabilities: false, expected: [{ key: "cmd:details", kind: "command", label: "详情", description: "View conversation details", insertText: "/details ", command: "/details", badge: "", everyone: false, aliasesCsv: "details,info" }, { key: "cmd:memory", kind: "command", label: "记忆", description: "查看和编辑已保存的记忆", insertText: "/memory ", command: "/memory", badge: "", everyone: false, aliasesCsv: "memory" }, { key: "skill:review", kind: "command", label: "review", description: "Review the diff", insertText: "/review ", command: "/review", badge: "技能", everyone: false, aliasesCsv: "" }, { key: "skill:deploy", kind: "command", label: "deploy", description: "Ship it", insertText: "/deploy ", command: "/deploy", badge: "技能", everyone: false, aliasesCsv: "" }] },
  { name: "agent-none", chatKind: "agent", botId: "b1", roomMembersCsv: "", canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: "", noCapabilities: false, expected: [] },
  { name: "filter-prefix", chatKind: "bot", botId: "b1", roomMembersCsv: "", canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: "sch", noCapabilities: false, expected: [{ key: "cmd:scheduled-task", kind: "command", label: "定时任务", description: "打开当前对话的定时任务", insertText: "/scheduled-task ", command: "/scheduled-task", badge: "", everyone: false, aliasesCsv: "schedule,scheduled-task,cron" }] },
  { name: "filter-alias-cron", chatKind: "bot", botId: "b1", roomMembersCsv: "", canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: "cron", noCapabilities: false, expected: [{ key: "cmd:scheduled-task", kind: "command", label: "定时任务", description: "打开当前对话的定时任务", insertText: "/scheduled-task ", command: "/scheduled-task", badge: "", everyone: false, aliasesCsv: "schedule,scheduled-task,cron" }] },
  { name: "filter-description", chatKind: "bot", botId: "b1", roomMembersCsv: "", canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: "memory", noCapabilities: false, expected: [{ key: "cmd:memory", kind: "command", label: "记忆", description: "查看和编辑已保存的记忆", insertText: "/memory ", command: "/memory", badge: "", everyone: false, aliasesCsv: "memory" }] },
  { name: "skills-enabled", chatKind: "bot", botId: "b1", roomMembersCsv: "", canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: "rev", noCapabilities: false, expected: [{ key: "skill:review", kind: "command", label: "review", description: "Review the diff", insertText: "/review ", command: "/review", badge: "技能", everyone: false, aliasesCsv: "" }] },
  { name: "no-capabilities", chatKind: "bot", botId: "b1", roomMembersCsv: "", canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: "", noCapabilities: true, expected: [{ key: "cmd:side", kind: "command", label: "旁聊", description: "Ask without interrupting", insertText: "/side ", command: "/side", badge: "", everyone: false, aliasesCsv: "side" }, { key: "cmd:scheduled-task", kind: "command", label: "定时任务", description: "打开当前对话的定时任务", insertText: "/scheduled-task ", command: "/scheduled-task", badge: "", everyone: false, aliasesCsv: "schedule,scheduled-task,cron" }, { key: "cmd:details", kind: "command", label: "详情", description: "View conversation details", insertText: "/details ", command: "/details", badge: "", everyone: false, aliasesCsv: "details,info" }, { key: "cmd:memory", kind: "command", label: "记忆", description: "查看和编辑已保存的记忆", insertText: "/memory ", command: "/memory", badge: "", everyone: false, aliasesCsv: "memory" }] },
];

export const PICK_INSERT_CASES: PickInsertCase[] = [
  { name: "trigger-plain", mode: "trigger", text: "/sch", start: 0, end: 4, insertText: "/scheduled-task ", mentionNamesCsv: "", expectedText: "/scheduled-task ", expectedCaret: 16 },
  { name: "trigger-collapse-space", mode: "trigger", text: "/details next", start: 0, end: 8, insertText: "/details ", mentionNamesCsv: "", expectedText: "/details next", expectedCaret: 9 },
  { name: "mention-basic", mode: "mention", text: "@Ali please", start: 0, end: 4, insertText: "@Alice Smith ", mentionNamesCsv: "Coder,Alice Smith,Alice", expectedText: "@Alice Smith please", expectedCaret: 13 },
  { name: "mention-keeps-tail-word", mode: "mention", text: "@Ali Smith hi", start: 0, end: 4, insertText: "@Alice Smith ", mentionNamesCsv: "Coder,Alice Smith,Alice", expectedText: "@Alice Smith Smith hi", expectedCaret: 13 },
  { name: "mention-room-all", mode: "mention", text: "@all please", start: 0, end: 4, insertText: "@所有人 ", mentionNamesCsv: "Coder,Alice", expectedText: "@所有人 please", expectedCaret: 5 },
  { name: "mention-inside-code", mode: "mention", text: "`@Ali`", start: 1, end: 5, insertText: "@Alice ", mentionNamesCsv: "Alice", expectedText: "`@Ali`", expectedCaret: 5 },
  { name: "mention-cjk-tail", mode: "mention", text: "@小王请检查", start: 0, end: 3, insertText: "@小王 ", mentionNamesCsv: "小王", expectedText: "@小王 请检查", expectedCaret: 4 },
];

export const PICK_CARET_CASES: PickCaretCase[] = [
  { name: "append", prev: "ab", next: "abc", prevCaret: 2, expected: 3 },
  { name: "insert-middle", prev: "ab", next: "axb", prevCaret: 1, expected: 2 },
  { name: "delete-middle", prev: "axb", next: "ab", prevCaret: 2, expected: 1 },
  { name: "replace-selection", prev: "hello", next: "heyo", prevCaret: 2, expected: 3 },
  { name: "clamped-prev", prev: "ab", next: "ab!", prevCaret: 9, expected: 3 },
];

export const PICK_LOCAL_CASES: PickLocalCase[] = [
  { name: "side-ok", raw: "/side 看一下进展", chatKind: "bot", botId: "b1", roomMembersCsv: "", canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false, expectedKind: "side", expectedText: "看一下进展", expectedMessage: "" },
  { name: "side-no-question", raw: "/side", chatKind: "bot", botId: "b1", roomMembersCsv: "", canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false, expectedKind: "error", expectedText: "", expectedMessage: "请在 /side 后面输入问题。" },
  { name: "side-room-refused", raw: "/side hi", chatKind: "room", botId: "", roomMembersCsv: "b1", canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false, expectedKind: "error", expectedText: "", expectedMessage: "旁聊仅支持在 Bot 私聊中使用。" },
  { name: "side-attachments", raw: "/side hi", chatKind: "bot", botId: "b1", roomMembersCsv: "", canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: true, expectedKind: "error", expectedText: "", expectedMessage: "/side 不支持发送附件。" },
  { name: "schedules-ok", raw: "/scheduled-task", chatKind: "bot", botId: "b1", roomMembersCsv: "", canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false, expectedKind: "schedules", expectedText: "", expectedMessage: "" },
  { name: "schedules-unavailable", raw: "/scheduled-task", chatKind: "bot", botId: "b1", roomMembersCsv: "", canSide: true, canSchedules: false, canDetails: true, canMemory: true, hasAttachments: false, expectedKind: "error", expectedText: "", expectedMessage: "/scheduled-task 在当前对话中不可用。" },
  { name: "details-ok", raw: "/details", chatKind: "room", botId: "", roomMembersCsv: "b1", canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false, expectedKind: "details", expectedText: "", expectedMessage: "" },
  { name: "details-no-args", raw: "/details x", chatKind: "bot", botId: "b1", roomMembersCsv: "", canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false, expectedKind: "error", expectedText: "", expectedMessage: "/details 不接受额外参数。" },
  { name: "memory-attachments", raw: "/memory", chatKind: "room", botId: "", roomMembersCsv: "b1", canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: true, expectedKind: "error", expectedText: "", expectedMessage: "/memory 不支持发送附件。" },
  { name: "agent-passthrough", raw: "/side hi", chatKind: "agent", botId: "b1", roomMembersCsv: "", canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false, expectedKind: "", expectedText: "", expectedMessage: "" },
  { name: "host-command-passthrough", raw: "/help me", chatKind: "bot", botId: "b1", roomMembersCsv: "", canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false, expectedKind: "", expectedText: "", expectedMessage: "" },
];

export const PICK_DRAFT_CASES: PickDraftCase[] = [
  { name: "mounted-clear", mounted: true, submitted: "/details", submittedVersion: 2, currentText: "/details", currentVersion: 2, storedDraft: "", storedVersion: -1, expectedResult: "cleared-mounted", expectedMountedCleared: true, expectedStoredCleared: false },
  { name: "mounted-edited", mounted: true, submitted: "/details", submittedVersion: 2, currentText: "/details plus", currentVersion: 3, storedDraft: "", storedVersion: -1, expectedResult: "kept", expectedMountedCleared: false, expectedStoredCleared: false },
  { name: "unmounted-clear", mounted: false, submitted: "/side hi", submittedVersion: 4, currentText: "", currentVersion: 0, storedDraft: "/side hi", storedVersion: 4, expectedResult: "cleared-stored", expectedMountedCleared: false, expectedStoredCleared: true },
  { name: "unmounted-edited", mounted: false, submitted: "/side hi", submittedVersion: 4, currentText: "", currentVersion: 0, storedDraft: "/side hi more", storedVersion: 5, expectedResult: "kept", expectedMountedCleared: false, expectedStoredCleared: false },
];

export const PICK_SIDE_OPEN_CASES: PickSideOpenCase[] = [
  { name: "open-now", mounted: true, focused: true, activeKey: "bot:b1", latestKey: "bot:b1", expected: true },
  { name: "switched-chat", mounted: true, focused: true, activeKey: "bot:b1", latestKey: "bot:b2", expected: false },
  { name: "unmounted", mounted: false, focused: true, activeKey: "bot:b1", latestKey: "bot:b1", expected: false },
  { name: "unfocused", mounted: true, focused: false, activeKey: "bot:b1", latestKey: "bot:b1", expected: false },
];

export const PICK_EMPTY_ITEMS: PickItem[] = [];
