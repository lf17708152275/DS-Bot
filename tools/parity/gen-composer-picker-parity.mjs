// T015 / J-02 对拍期望值生成器：@ 提及与 / 指令选择（`composer-picker.ts`）。
//
// 直跑 RN v0.4.14 `mobile/src/screens/chat/composer-picker.ts`（Node 24 原生剥类型），
// 用同一批场景驱动上游纯函数，产出：
//   - `tools/parity/composer-picker-parity.json`（唯一来源，便于人查）；
//   - `entry/src/ohosTest/ets/test/ComposerPickerParityData.ets`（机械生成的 ETS 数据）。
//
// 覆盖：触发检测、提及/指令候选过滤与排序、插入与光标、本地 `/` 指令、提交后清理。
//
// 用法：node tools/parity/gen-composer-picker-parity.mjs [RN_ROOT] [JSON_OUT] [ETS_OUT]

import { DEFAULT_RN_ROOT, etsString, importUpstream, writeFileEnsured } from './lib/upstream.mjs';

const rnRoot = process.argv[2] ?? DEFAULT_RN_ROOT;
const jsonOut = process.argv[3] ?? 'tools/parity/composer-picker-parity.json';
const etsOut = process.argv[4] ?? 'entry/src/ohosTest/ets/test/ComposerPickerParityData.ets';

const picker = await importUpstream(rnRoot, 'mobile/src/screens/chat/composer-picker.ts');

// ------------------------------------------------------------------ 词表 / 标签
const EVERYONE_LABEL = '所有人';
const membersLabel = count => `${count} members`;
const LABELS = {
  sideLabel: '旁聊',
  sideDesc: 'Ask without interrupting',
  scheduleLabel: '定时任务',
  scheduleDesc: '打开当前对话的定时任务',
  detailsLabel: '详情',
  detailsDesc: 'View conversation details',
  memoryLabel: '记忆',
  memoryDesc: '查看和编辑已保存的记忆',
  skillBadge: '技能',
};
const ERRORS = {
  sidePrivateOnly: '旁聊仅支持在 Bot 私聊中使用。',
  sideNoAttachments: '/side 不支持发送附件。',
  sideNeedsQuestion: '请在 /side 后面输入问题。',
  commandUnavailable: command => `${command} 在当前对话中不可用。`,
  commandNoAttachments: command => `${command} 不支持发送附件。`,
  commandNoArgs: command => `${command} 不接受额外参数。`,
};

// ------------------------------------------------------------------ 数据种子
const BOT_SEEDS = [
  { id: 'b1', name: 'Coder', role: 'Writes code', hidden: false, capabilitiesCsv: 'review,deploy' },
  { id: 'b2', name: 'Alice Smith', role: 'Reviews', hidden: false, capabilitiesCsv: '' },
  { id: 'b3', name: 'Alice', role: '', hidden: false, capabilitiesCsv: '' },
  { id: 'b4', name: 'Writer', role: '', hidden: true, capabilitiesCsv: '' },
  { id: 'b5', name: '小王', role: '助理', hidden: false, capabilitiesCsv: '' },
];

const CAP_SEEDS = [
  { name: 'review', kind: 'skill', approved: true, status: 'approved', description: 'Review the diff' },
  { name: 'deploy', kind: 'skill', approved: true, status: 'approved', description: 'Ship it' },
  { name: 'secret', kind: 'skill', approved: false, status: 'approved', description: 'Not approved' },
  { name: 'waiting', kind: 'skill', approved: true, status: 'needs-approval', description: 'Needs approval' },
  { name: 'pack', kind: 'pack', approved: true, status: 'approved', description: 'Pack', itemsCsv: 'review,deploy' },
];

function botOf(seed) {
  return {
    id: seed.id,
    name: seed.name,
    role: seed.role === '' ? undefined : seed.role,
    hidden: seed.hidden,
    capabilities: seed.capabilitiesCsv === '' ? [] : seed.capabilitiesCsv.split(','),
  };
}
function botsOf() { return BOT_SEEDS.map(botOf); }
function botById(id) { return BOT_SEEDS.filter(s => s.id === id).map(botOf)[0]; }
function capOf(seed) {
  return {
    name: seed.name,
    kind: seed.kind,
    approved: seed.approved,
    status: seed.status,
    description: seed.description,
    items: seed.itemsCsv === undefined || seed.itemsCsv === '' ? [] : seed.itemsCsv.split(','),
  };
}
function capsOf() { return CAP_SEEDS.map(capOf); }
function roomOf(membersCsv) {
  return { id: 'r1', name: 'Group', members: membersCsv === '' ? [] : membersCsv.split(',') };
}

// ------------------------------------------------------------------ 场景
const TRIGGER_CASES = [
  { name: 'slash-empty', text: '/', caret: 1, mentionNamesCsv: 'Coder,Alice' },
  { name: 'slash-token', text: '/sch', caret: 4, mentionNamesCsv: 'Coder' },
  { name: 'slash-space-closes', text: '/side hi', caret: 8, mentionNamesCsv: 'Coder' },
  { name: 'slash-completes-ascii', text: '/sch', caret: 3, mentionNamesCsv: 'Coder' },
  { name: 'mention-at', text: '@', caret: 1, mentionNamesCsv: 'Coder,Alice Smith,Alice' },
  { name: 'mention-prefix', text: '@Ali', caret: 4, mentionNamesCsv: 'Coder,Alice Smith,Alice' },
  { name: 'mention-midword-negated', text: 'mail me@home', caret: 12, mentionNamesCsv: 'Coder' },
  { name: 'mention-space-bound', text: 'hi @Cod', caret: 7, mentionNamesCsv: 'Coder' },
  { name: 'mention-multiworld-span', text: '@Alice Smith please', caret: 12, mentionNamesCsv: 'Alice Smith,Alice' },
  { name: 'mention-inside-code', text: '`@Cod`', caret: 5, mentionNamesCsv: 'Coder' },
  { name: 'mention-other-bot-prefix', text: '@Alic', caret: 5, mentionNamesCsv: 'Alice Smith,Alice' },
  { name: 'mention-after-comma', text: 'hello,@Cod', caret: 11, mentionNamesCsv: 'Coder' },
  { name: 'mention-cjk-no-space', text: '请@小王看看', caret: 5, mentionNamesCsv: '小王' },
];

const MENTION_CASES = [
  { name: 'room-all', chatKind: 'room', botId: '', roomMembersCsv: 'b1,b2,b3', query: '' },
  { name: 'room-filter', chatKind: 'room', botId: '', roomMembersCsv: 'b1,b2,b3', query: 'ali' },
  { name: 'room-everyone-filter', chatKind: 'room', botId: '', roomMembersCsv: 'b1,b2,b3', query: '所' },
  { name: 'room-single-member-no-everyone', chatKind: 'room', botId: '', roomMembersCsv: 'b1', query: '' },
  { name: 'bot-others-visible', chatKind: 'bot', botId: 'b1', roomMembersCsv: '', query: '' },
  { name: 'bot-filter-exact-rank', chatKind: 'bot', botId: 'b1', roomMembersCsv: '', query: 'alice' },
  { name: 'agent-none', chatKind: 'agent', botId: 'b1', roomMembersCsv: '', query: '' },
];

const SLASH_CASES = [
  { name: 'bot-all-commands', chatKind: 'bot', botId: 'b1', roomMembersCsv: '', canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: '' },
  { name: 'room-commands', chatKind: 'room', botId: '', roomMembersCsv: 'b1', canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: '' },
  { name: 'agent-none', chatKind: 'agent', botId: 'b1', roomMembersCsv: '', canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: '' },
  { name: 'filter-prefix', chatKind: 'bot', botId: 'b1', roomMembersCsv: '', canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: 'sch' },
  { name: 'filter-alias-cron', chatKind: 'bot', botId: 'b1', roomMembersCsv: '', canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: 'cron' },
  { name: 'filter-description', chatKind: 'bot', botId: 'b1', roomMembersCsv: '', canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: 'memory' },
  { name: 'skills-enabled', chatKind: 'bot', botId: 'b1', roomMembersCsv: '', canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: 'rev' },
  { name: 'no-capabilities', chatKind: 'bot', botId: 'b1', roomMembersCsv: '', canSide: true, canSchedules: true, canDetails: true, canMemory: true, query: '', capabilities: false },
];

const INSERT_CASES = [
  { name: 'trigger-plain', mode: 'trigger', text: '/sch', start: 0, end: 4, insertText: '/scheduled-task ', mentionNamesCsv: '' },
  { name: 'trigger-collapse-space', mode: 'trigger', text: '/details next', start: 0, end: 8, insertText: '/details ', mentionNamesCsv: '' },
  { name: 'mention-basic', mode: 'mention', text: '@Ali please', start: 0, end: 4, insertText: '@Alice Smith ', mentionNamesCsv: 'Coder,Alice Smith,Alice' },
  { name: 'mention-keeps-tail-word', mode: 'mention', text: '@Ali Smith hi', start: 0, end: 4, insertText: '@Alice Smith ', mentionNamesCsv: 'Coder,Alice Smith,Alice' },
  { name: 'mention-room-all', mode: 'mention', text: '@all please', start: 0, end: 4, insertText: '@所有人 ', mentionNamesCsv: 'Coder,Alice' },
  { name: 'mention-inside-code', mode: 'mention', text: '`@Ali`', start: 1, end: 5, insertText: '@Alice ', mentionNamesCsv: 'Alice' },
  { name: 'mention-cjk-tail', mode: 'mention', text: '@小王请检查', start: 0, end: 3, insertText: '@小王 ', mentionNamesCsv: '小王' },
];

const CARET_CASES = [
  { name: 'append', prev: 'ab', next: 'abc', prevCaret: 2 },
  { name: 'insert-middle', prev: 'ab', next: 'axb', prevCaret: 1 },
  { name: 'delete-middle', prev: 'axb', next: 'ab', prevCaret: 2 },
  { name: 'replace-selection', prev: 'hello', next: 'heyo', prevCaret: 2 },
  { name: 'clamped-prev', prev: 'ab', next: 'ab!', prevCaret: 9 },
];

const LOCAL_CASES = [
  { name: 'side-ok', raw: '/side 看一下进展', chatKind: 'bot', botId: 'b1', roomMembersCsv: '', canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false },
  { name: 'side-no-question', raw: '/side', chatKind: 'bot', botId: 'b1', roomMembersCsv: '', canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false },
  { name: 'side-room-refused', raw: '/side hi', chatKind: 'room', botId: '', roomMembersCsv: 'b1', canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false },
  { name: 'side-attachments', raw: '/side hi', chatKind: 'bot', botId: 'b1', roomMembersCsv: '', canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: true },
  { name: 'schedules-ok', raw: '/scheduled-task', chatKind: 'bot', botId: 'b1', roomMembersCsv: '', canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false },
  { name: 'schedules-unavailable', raw: '/scheduled-task', chatKind: 'bot', botId: 'b1', roomMembersCsv: '', canSide: true, canSchedules: false, canDetails: true, canMemory: true, hasAttachments: false },
  { name: 'details-ok', raw: '/details', chatKind: 'room', botId: '', roomMembersCsv: 'b1', canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false },
  { name: 'details-no-args', raw: '/details x', chatKind: 'bot', botId: 'b1', roomMembersCsv: '', canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false },
  { name: 'memory-attachments', raw: '/memory', chatKind: 'room', botId: '', roomMembersCsv: 'b1', canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: true },
  { name: 'agent-passthrough', raw: '/side hi', chatKind: 'agent', botId: 'b1', roomMembersCsv: '', canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false },
  { name: 'host-command-passthrough', raw: '/help me', chatKind: 'bot', botId: 'b1', roomMembersCsv: '', canSide: true, canSchedules: true, canDetails: true, canMemory: true, hasAttachments: false },
];

const DRAFT_CASES = [
  { name: 'mounted-clear', mounted: true, submitted: '/details', submittedVersion: 2, currentText: '/details', currentVersion: 2, storedDraft: '', storedVersion: -1 },
  { name: 'mounted-edited', mounted: true, submitted: '/details', submittedVersion: 2, currentText: '/details plus', currentVersion: 3, storedDraft: '', storedVersion: -1 },
  { name: 'unmounted-clear', mounted: false, submitted: '/side hi', submittedVersion: 4, currentText: '', currentVersion: 0, storedDraft: '/side hi', storedVersion: 4 },
  { name: 'unmounted-edited', mounted: false, submitted: '/side hi', submittedVersion: 4, currentText: '', currentVersion: 0, storedDraft: '/side hi more', storedVersion: 5 },
];

const SIDE_OPEN_CASES = [
  { name: 'open-now', mounted: true, focused: true, activeKey: 'bot:b1', latestKey: 'bot:b1' },
  { name: 'switched-chat', mounted: true, focused: true, activeKey: 'bot:b1', latestKey: 'bot:b2' },
  { name: 'unmounted', mounted: false, focused: true, activeKey: 'bot:b1', latestKey: 'bot:b1' },
  { name: 'unfocused', mounted: true, focused: false, activeKey: 'bot:b1', latestKey: 'bot:b1' },
];

// ------------------------------------------------------------------ 驱动上游

function triggerOut(t) {
  return t === null ? { kind: '', start: 0, end: 0, query: '' } : { kind: t.kind, start: t.start, end: t.end, query: t.query };
}
function itemOut(item) {
  return {
    key: item.key,
    kind: item.kind,
    label: item.label,
    description: item.description,
    insertText: item.insertText,
    command: item.kind === 'command' ? item.command : '',
    badge: item.kind === 'command' && item.badge !== undefined ? item.badge : '',
    everyone: item.kind === 'mention' && item.everyone === true,
    aliasesCsv: item.kind === 'command' && Array.isArray(item.aliases) ? item.aliases.join(',') : '',
  };
}

const triggerCases = TRIGGER_CASES.map(c => {
  const trigger = picker.activeComposerTrigger(c.text, c.caret, {
    mentionBots: c.mentionNamesCsv === '' ? [] : c.mentionNamesCsv.split(',').map(name => ({ name })),
  });
  const key = picker.composerTriggerKey(trigger);
  return { scene: c, expected: triggerOut(trigger), expectedKey: key === null ? '' : key };
});

const mentionCases = MENTION_CASES.map(c => {
  const items = picker.buildMentionItems({
    chatKind: c.chatKind,
    bot: c.botId === '' ? undefined : botById(c.botId),
    room: c.chatKind === 'room' ? roomOf(c.roomMembersCsv) : undefined,
    bots: botsOf(),
    query: c.query,
    everyoneLabel: EVERYONE_LABEL,
    membersLabel,
  });
  return { scene: c, expected: items.map(itemOut) };
});

const slashCases = SLASH_CASES.map(c => {
  const items = picker.buildSlashItems({
    chatKind: c.chatKind,
    bot: c.botId === '' ? undefined : botById(c.botId),
    room: c.chatKind === 'room' ? roomOf(c.roomMembersCsv) : undefined,
    bots: botsOf(),
    capabilities: c.capabilities === false ? [] : capsOf(),
    canSide: c.canSide, canSchedules: c.canSchedules, canDetails: c.canDetails, canMemory: c.canMemory,
    query: c.query,
    labels: LABELS,
  });
  return { scene: c, expected: items.map(itemOut) };
});

const insertCases = INSERT_CASES.map(c => {
  const names = c.mentionNamesCsv === '' ? [] : c.mentionNamesCsv.split(',');
  const applied = c.mode === 'mention'
    ? picker.applyMentionInsert(c.text, { start: c.start, end: c.end }, c.insertText, names.map(name => ({ name })))
    : picker.applyTriggerText(c.text, { start: c.start, end: c.end }, c.insertText);
  return { scene: c, expected: { text: applied.text, caret: applied.caret } };
});

const caretCases = CARET_CASES.map(c => ({
  scene: c,
  expected: picker.estimateCaretAfterEdit(c.prev, c.next, c.prevCaret),
}));

const localCases = LOCAL_CASES.map(c => {
  const action = picker.parseLocalSlashSubmit(c.raw, {
    chatKind: c.chatKind,
    bot: c.botId === '' ? undefined : botById(c.botId),
    room: c.chatKind === 'room' ? roomOf(c.roomMembersCsv) : undefined,
    bots: botsOf(),
    capabilities: capsOf(),
    hasAttachments: c.hasAttachments,
    canSide: c.canSide, canSchedules: c.canSchedules, canDetails: c.canDetails, canMemory: c.canMemory,
    errors: ERRORS,
  });
  return {
    scene: c,
    expected: action === null
      ? { kind: '', text: '', message: '' }
      : { kind: action.kind, text: action.kind === 'side' ? action.text : '', message: action.kind === 'error' ? action.message : '' },
  };
});

const draftCases = DRAFT_CASES.map(c => {
  let mountedCleared = false;
  let storedCleared = false;
  const result = picker.reconcileSubmittedSlashDraft({
    mounted: c.mounted,
    submitted: c.submitted,
    submittedVersion: c.submittedVersion,
    currentText: c.currentText,
    currentVersion: c.currentVersion,
    storedDraft: c.storedDraft,
    storedVersion: c.storedVersion,
    clearMounted: () => { mountedCleared = true },
    clearStored: () => { storedCleared = true },
  });
  return { scene: c, expected: { result, mountedCleared, storedCleared } };
});

const sideOpenCases = SIDE_OPEN_CASES.map(c => ({
  scene: c,
  expected: picker.shouldOpenSideAfterSubmit({ mounted: c.mounted, focused: c.focused, activeKey: c.activeKey, latestKey: c.latestKey }),
}));

// ------------------------------------------------------------------ JSON
const payload = {
  rnRoot,
  generatedBy: 'tools/parity/gen-composer-picker-parity.mjs',
  labels: LABELS,
  errors: {
    sidePrivateOnly: ERRORS.sidePrivateOnly,
    sideNoAttachments: ERRORS.sideNoAttachments,
    sideNeedsQuestion: ERRORS.sideNeedsQuestion,
  },
  botSeeds: BOT_SEEDS,
  capSeeds: CAP_SEEDS,
  triggerCases, mentionCases, slashCases, insertCases, caretCases, localCases, draftCases, sideOpenCases,
};
writeFileEnsured(jsonOut, JSON.stringify(payload, null, 2) + '\n');

// ------------------------------------------------------------------ ETS
const q = etsString;
let ets = `// 由 \`tools/parity/gen-composer-picker-parity.mjs\` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 \`tools/parity/composer-picker-parity.json\`。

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

export const PICK_EVERYONE_LABEL: string = ${q(EVERYONE_LABEL)};
export const PICK_ERROR_SIDE_PRIVATE: string = ${q(ERRORS.sidePrivateOnly)};
export const PICK_ERROR_SIDE_ATTACH: string = ${q(ERRORS.sideNoAttachments)};
export const PICK_ERROR_SIDE_QUESTION: string = ${q(ERRORS.sideNeedsQuestion)};

export const PICK_BOT_SEEDS: PickBotSeed[] = [
`;
for (const b of BOT_SEEDS) {
  ets += `  { id: ${q(b.id)}, name: ${q(b.name)}, role: ${q(b.role)}, hidden: ${b.hidden}, capabilitiesCsv: ${q(b.capabilitiesCsv)} },\n`;
}
ets += '];\n\nexport const PICK_CAP_SEEDS: PickCapSeed[] = [\n';
for (const c of CAP_SEEDS) {
  ets += `  { name: ${q(c.name)}, kind: ${q(c.kind)}, approved: ${c.approved}, status: ${q(c.status)}, description: ${q(c.description)}, itemsCsv: ${q(c.itemsCsv ?? '')} },\n`;
}
ets += '];\n\n';

function itemsLiteral(items) {
  return '[' + items.map(item => `{ key: ${q(item.key)}, kind: ${q(item.kind)}, label: ${q(item.label)}, description: ${q(item.description)}, insertText: ${q(item.insertText)}, command: ${q(item.command)}, badge: ${q(item.badge)}, everyone: ${item.everyone}, aliasesCsv: ${q(item.aliasesCsv)} }`).join(', ') + ']';
}

ets += 'export const PICK_TRIGGER_CASES: PickTriggerCase[] = [\n';
for (const c of triggerCases) {
  ets += `  { name: ${q(c.scene.name)}, text: ${q(c.scene.text)}, caret: ${c.scene.caret}, mentionNamesCsv: ${q(c.scene.mentionNamesCsv)}, expected: { kind: ${q(c.expected.kind)}, start: ${c.expected.start}, end: ${c.expected.end}, query: ${q(c.expected.query)} }, expectedKey: ${q(c.expectedKey)} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_MENTION_CASES: PickMentionCase[] = [\n';
for (const c of mentionCases) {
  ets += `  { name: ${q(c.scene.name)}, chatKind: ${q(c.scene.chatKind)}, botId: ${q(c.scene.botId)}, roomMembersCsv: ${q(c.scene.roomMembersCsv)}, query: ${q(c.scene.query)}, expected: ${itemsLiteral(c.expected)} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_SLASH_CASES: PickSlashCase[] = [\n';
for (const c of slashCases) {
  ets += `  { name: ${q(c.scene.name)}, chatKind: ${q(c.scene.chatKind)}, botId: ${q(c.scene.botId)}, roomMembersCsv: ${q(c.scene.roomMembersCsv)}, canSide: ${c.scene.canSide}, canSchedules: ${c.scene.canSchedules}, canDetails: ${c.scene.canDetails}, canMemory: ${c.scene.canMemory}, query: ${q(c.scene.query)}, noCapabilities: ${c.scene.capabilities === false}, expected: ${itemsLiteral(c.expected)} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_INSERT_CASES: PickInsertCase[] = [\n';
for (const c of insertCases) {
  ets += `  { name: ${q(c.scene.name)}, mode: ${q(c.scene.mode)}, text: ${q(c.scene.text)}, start: ${c.scene.start}, end: ${c.scene.end}, insertText: ${q(c.scene.insertText)}, mentionNamesCsv: ${q(c.scene.mentionNamesCsv)}, expectedText: ${q(c.expected.text)}, expectedCaret: ${c.expected.caret} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_CARET_CASES: PickCaretCase[] = [\n';
for (const c of caretCases) {
  ets += `  { name: ${q(c.scene.name)}, prev: ${q(c.scene.prev)}, next: ${q(c.scene.next)}, prevCaret: ${c.scene.prevCaret}, expected: ${c.expected} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_LOCAL_CASES: PickLocalCase[] = [\n';
for (const c of localCases) {
  ets += `  { name: ${q(c.scene.name)}, raw: ${q(c.scene.raw)}, chatKind: ${q(c.scene.chatKind)}, botId: ${q(c.scene.botId)}, roomMembersCsv: ${q(c.scene.roomMembersCsv)}, canSide: ${c.scene.canSide}, canSchedules: ${c.scene.canSchedules}, canDetails: ${c.scene.canDetails}, canMemory: ${c.scene.canMemory}, hasAttachments: ${c.scene.hasAttachments}, expectedKind: ${q(c.expected.kind)}, expectedText: ${q(c.expected.text)}, expectedMessage: ${q(c.expected.message)} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_DRAFT_CASES: PickDraftCase[] = [\n';
for (const c of draftCases) {
  ets += `  { name: ${q(c.scene.name)}, mounted: ${c.scene.mounted}, submitted: ${q(c.scene.submitted)}, submittedVersion: ${c.scene.submittedVersion}, currentText: ${q(c.scene.currentText)}, currentVersion: ${c.scene.currentVersion}, storedDraft: ${q(c.scene.storedDraft)}, storedVersion: ${c.scene.storedVersion}, expectedResult: ${q(c.expected.result)}, expectedMountedCleared: ${c.expected.mountedCleared}, expectedStoredCleared: ${c.expected.storedCleared} },\n`;
}
ets += '];\n\n';

ets += 'export const PICK_SIDE_OPEN_CASES: PickSideOpenCase[] = [\n';
for (const c of sideOpenCases) {
  ets += `  { name: ${q(c.scene.name)}, mounted: ${c.scene.mounted}, focused: ${c.scene.focused}, activeKey: ${q(c.scene.activeKey)}, latestKey: ${q(c.scene.latestKey)}, expected: ${c.expected} },\n`;
}
ets += '];\n';
// emitItems 保留给后续扩展，避免未使用告警：直接引用一次空数组。
ets += '\nexport const PICK_EMPTY_ITEMS: PickItem[] = [];\n';

writeFileEnsured(etsOut, ets);
process.stdout.write(`wrote ${jsonOut} (${triggerCases.length}+${mentionCases.length}+${slashCases.length}+${insertCases.length}+${caretCases.length}+${localCases.length}+${draftCases.length}+${sideOpenCases.length} cases) and ${etsOut}\n`);
