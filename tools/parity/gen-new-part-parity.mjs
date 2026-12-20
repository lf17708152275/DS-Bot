// v0.4.15 对拍期望值生成器：`/new-part` 换段指令（K-01 / K-03，D-114）。
//
// 直跑上游 RN v0.4.15：
//   - `ds-bot/src/shared/new-part-syntax.js`：`parseNewPartLine`（经 new-part.ts 间接引用）
//   - `mobile/src/screens/chat/new-part.ts`：`newPartCommand` / `pageArchived` / `sendPart`
//
// 产出：`tools/parity/new-part-parity.json` + `entry/src/ohosTest/ets/test/NewPartParityData.ets`

import { DEFAULT_RN_ROOT, etsString, importUpstream, writeFileEnsured } from './lib/upstream.mjs';

const rnRoot = process.argv[2] ?? DEFAULT_RN_ROOT;
const jsonOut = process.argv[3] ?? 'tools/parity/new-part-parity.json';
const etsOut = process.argv[4] ?? 'entry/src/ohosTest/ets/test/NewPartParityData.ets';

const { parseNewPartLine } = await importUpstream(rnRoot, 'ds-bot/src/shared/new-part-syntax.js');
const { newPartCommand, pageArchived, sendPart, NEW_PART_ATTACHMENT_REFUSAL, NEW_PART_ARGS_REFUSAL,
  NEW_PART_BROWSER_REFUSAL, NEW_PART_GROUP_REFUSAL } = await importUpstream(rnRoot, 'mobile/src/screens/chat/new-part.ts');

// ---------------------------------------------------------------- parseNewPartLine

const parseLines = [
  '/new-part', '  /NEW-PART  ', '/换段', '/换到新的一段', '/新的一段', '/换段 ', '/换段 now',
  'hello', '/new-partner', 'please /new-part', '/new-part now', '/new-part @Coder', '/',
  '/ ', '/new-part\tx', '', '/side', '//new-part', '/New-Part',
];

const parseCases = parseLines.map(line => {
  const parsed = parseNewPartLine(line);
  if (parsed === null) {
    return { line, hasParsed: false, token: '', args: '', bare: false, isAlias: false };
  }
  return { line, hasParsed: true, token: parsed.token, args: parsed.args, bare: parsed.bare, isAlias: parsed.isAlias };
});

// ---------------------------------------------------------------- newPartCommand

const texts = ['/new-part', '/换段', '/new-part now', '/new-part @Coder', 'hello', '/new-partner'];
const chats = ['bot', 'group', 'agent'];
const attachmentCounts = [0, 1];
const alloweds = [true, false];

const commandCases = [];
for (const text of texts) {
  for (const chat of chats) {
    for (const attachments of attachmentCounts) {
      for (const allowed of alloweds) {
        const result = newPartCommand(text, { chat, attachments, allowed });
        commandCases.push({
          text, chat, attachments, allowed,
          kind: result.kind,
          message: result.kind === 'refuse' ? result.message : '',
        });
      }
    }
  }
}

// ---------------------------------------------------------------- pageArchived / sendPart

const sendSpecs = [
  { name: 'afterNewPartFromDetails', started: undefined, shown: 's-old', current: 's-new', parts: ['s-old'], fallback: 's-old' },
  { name: 'pageNewerThanLaggingTeam', started: undefined, shown: 's-new', current: 's-old', parts: [], fallback: 's-new' },
  { name: 'startedPartWinsUntilPageCatchesUp', started: 's-new', shown: 's-old', current: 's-old', parts: [], fallback: 's-old' },
  { name: 'samePartNoArchive', started: undefined, shown: 's-a', current: 's-a', parts: [], fallback: 's-a' },
  { name: 'startedArchivedDoesNotWedgeShownCurrent', started: 's-2', shown: 's-3', current: 's-3', parts: ['s-1', 's-2'], fallback: 's-3' },
  { name: 'startedArchivedDoesNotWedgeShownOld', started: 's-2', shown: 's-1', current: 's-3', parts: ['s-1', 's-2'], fallback: 's-1' },
  { name: 'shownArchivedNoStarted', started: undefined, shown: 's-1', current: 's-2', parts: ['s-1'], fallback: 's-1' },
  { name: 'partsUndefinedNeverArchived', started: undefined, shown: 's-1', current: 's-2', parts: undefined, fallback: 's-1' },
  { name: 'noPageShownUsesFallback', started: undefined, shown: undefined, current: 's-2', parts: ['s-1'], fallback: 's-2' },
  { name: 'allIdentical', started: undefined, shown: 's-1', current: 's-1', parts: ['s-1'], fallback: 's-1' },
  { name: 'startedEqualsShownWithLaggingTeam', started: 's-new', shown: 's-new', current: 's-old', parts: [], fallback: 's-new' },
  { name: 'startedMatchesCurrentWhilePageOld', started: 's-2', shown: 's-1', current: 's-2', parts: ['s-1'], fallback: 's-1' },
  { name: 'noCurrentNeverArchived', started: undefined, shown: 's-1', current: undefined, parts: ['s-1'], fallback: 's-1' },
  { name: 'startedWinsEvenIfShownArchived', started: 's-new', shown: 's-1', current: 's-new', parts: ['s-1'], fallback: 's-1' },
];

const sendCases = sendSpecs.map(spec => ({
  name: spec.name,
  started: spec.started,
  shown: spec.shown,
  current: spec.current,
  parts: spec.parts,
  fallback: spec.fallback,
  expectedArchivedShown: pageArchived(spec.shown, spec.current, spec.parts),
  expectedArchivedStarted: pageArchived(spec.started, spec.current, spec.parts),
  expectedSend: sendPart(spec),
}));

const payload = {
  rnRoot,
  generatedBy: 'tools/parity/gen-new-part-parity.mjs',
  refusalMessages: [NEW_PART_ATTACHMENT_REFUSAL, NEW_PART_ARGS_REFUSAL, NEW_PART_BROWSER_REFUSAL, NEW_PART_GROUP_REFUSAL],
  parseCases,
  commandCases,
  sendCases,
};
writeFileEnsured(jsonOut, JSON.stringify(payload, null, 2) + '\n');

// ---------------------------------------------------------------- ETS 数据文件

const q = etsString;
let ets = `// 由 \`tools/parity/gen-new-part-parity.mjs\` 从 RN v0.4.15 源码机械生成。
// **不要手改**：唯一来源是 \`tools/parity/new-part-parity.json\`。
//
// 约定：\`started\`/\`shown\`/\`current\` 用 \`''\` 空串代表 RN 的 \`undefined\`（段 id 非空）。

export class NewPartParseCase {
  line: string = '';
  hasParsed: boolean = false;
  token: string = '';
  args: string = '';
  bare: boolean = false;
  isAlias: boolean = false;
}

export class NewPartCommandCase {
  text: string = '';
  chat: string = '';
  attachments: number = 0;
  allowed: boolean = true;
  kind: string = '';
  message: string = '';
}

export class NewPartSendCase {
  name: string = '';
  started: string = '';
  shown: string = '';
  current: string = '';
  parts: string[] = [];
  fallback: string = '';
  expectedArchivedShown: boolean = false;
  expectedArchivedStarted: boolean = false;
  expectedSend: string = '';
}

export const NEW_PART_REFUSAL_MESSAGES: string[] = [${payload.refusalMessages.map(q).join(', ')}];

export const NEW_PART_PARSE_CASES: NewPartParseCase[] = [
`;
for (const c of parseCases) {
  ets += `  { line: ${q(c.line)}, hasParsed: ${c.hasParsed}, token: ${q(c.token)}, args: ${q(c.args)}, bare: ${c.bare}, isAlias: ${c.isAlias} },\n`;
}
ets += '];\n\nexport const NEW_PART_COMMAND_CASES: NewPartCommandCase[] = [\n';
for (const c of commandCases) {
  ets += `  { text: ${q(c.text)}, chat: ${q(c.chat)}, attachments: ${c.attachments}, allowed: ${c.allowed}, kind: ${q(c.kind)}, message: ${q(c.message)} },\n`;
}
ets += '];\n\nexport const NEW_PART_SEND_CASES: NewPartSendCase[] = [\n';
for (const c of sendCases) {
  ets += `  { name: ${q(c.name)}, started: ${q(c.started ?? '')}, shown: ${q(c.shown ?? '')}, current: ${q(c.current ?? '')}, parts: [${(c.parts ?? []).map(q).join(', ')}], fallback: ${q(c.fallback)}, expectedArchivedShown: ${c.expectedArchivedShown}, expectedArchivedStarted: ${c.expectedArchivedStarted}, expectedSend: ${q(c.expectedSend)} },\n`;
}
ets += '];\n';

writeFileEnsured(etsOut, ets);
process.stdout.write(`wrote ${jsonOut} and ${etsOut} (parse${parseCases.length} command${commandCases.length} send${sendCases.length})\n`);
