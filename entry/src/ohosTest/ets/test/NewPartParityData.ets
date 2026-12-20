// 由 `tools/parity/gen-new-part-parity.mjs` 从 RN v0.4.15 源码机械生成。
// **不要手改**：唯一来源是 `tools/parity/new-part-parity.json`。
//
// 约定：`started`/`shown`/`current` 用 `''` 空串代表 RN 的 `undefined`（段 id 非空）。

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

export const NEW_PART_REFUSAL_MESSAGES: string[] = ["/new-part does not take attachments.", "Use /new-part with no arguments in a direct chat.", "Not available from a browser. Use the phone app or the computer.", "Start a new part in a group chat from the computer."];

export const NEW_PART_PARSE_CASES: NewPartParseCase[] = [
  { line: "/new-part", hasParsed: true, token: "/new-part", args: "", bare: true, isAlias: false },
  { line: "  /NEW-PART  ", hasParsed: true, token: "/NEW-PART", args: "", bare: true, isAlias: false },
  { line: "/换段", hasParsed: true, token: "/换段", args: "", bare: true, isAlias: true },
  { line: "/换到新的一段", hasParsed: true, token: "/换到新的一段", args: "", bare: true, isAlias: true },
  { line: "/新的一段", hasParsed: true, token: "/新的一段", args: "", bare: true, isAlias: true },
  { line: "/换段 ", hasParsed: true, token: "/换段", args: "", bare: true, isAlias: true },
  { line: "/换段 now", hasParsed: true, token: "/换段", args: "now", bare: false, isAlias: true },
  { line: "hello", hasParsed: false, token: "", args: "", bare: false, isAlias: false },
  { line: "/new-partner", hasParsed: false, token: "", args: "", bare: false, isAlias: false },
  { line: "please /new-part", hasParsed: false, token: "", args: "", bare: false, isAlias: false },
  { line: "/new-part now", hasParsed: true, token: "/new-part", args: "now", bare: false, isAlias: false },
  { line: "/new-part @Coder", hasParsed: true, token: "/new-part", args: "@Coder", bare: false, isAlias: false },
  { line: "/", hasParsed: false, token: "", args: "", bare: false, isAlias: false },
  { line: "/ ", hasParsed: false, token: "", args: "", bare: false, isAlias: false },
  { line: "/new-part\tx", hasParsed: true, token: "/new-part", args: "x", bare: false, isAlias: false },
  { line: "", hasParsed: false, token: "", args: "", bare: false, isAlias: false },
  { line: "/side", hasParsed: false, token: "", args: "", bare: false, isAlias: false },
  { line: "//new-part", hasParsed: false, token: "", args: "", bare: false, isAlias: false },
  { line: "/New-Part", hasParsed: true, token: "/New-Part", args: "", bare: true, isAlias: false },
];

export const NEW_PART_COMMAND_CASES: NewPartCommandCase[] = [
  { text: "/new-part", chat: "bot", attachments: 0, allowed: true, kind: "run", message: "" },
  { text: "/new-part", chat: "bot", attachments: 0, allowed: false, kind: "refuse", message: "Not available from a browser. Use the phone app or the computer." },
  { text: "/new-part", chat: "bot", attachments: 1, allowed: true, kind: "refuse", message: "/new-part does not take attachments." },
  { text: "/new-part", chat: "bot", attachments: 1, allowed: false, kind: "refuse", message: "/new-part does not take attachments." },
  { text: "/new-part", chat: "group", attachments: 0, allowed: true, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/new-part", chat: "group", attachments: 0, allowed: false, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/new-part", chat: "group", attachments: 1, allowed: true, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/new-part", chat: "group", attachments: 1, allowed: false, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/new-part", chat: "agent", attachments: 0, allowed: true, kind: "none", message: "" },
  { text: "/new-part", chat: "agent", attachments: 0, allowed: false, kind: "none", message: "" },
  { text: "/new-part", chat: "agent", attachments: 1, allowed: true, kind: "none", message: "" },
  { text: "/new-part", chat: "agent", attachments: 1, allowed: false, kind: "none", message: "" },
  { text: "/换段", chat: "bot", attachments: 0, allowed: true, kind: "run", message: "" },
  { text: "/换段", chat: "bot", attachments: 0, allowed: false, kind: "refuse", message: "Not available from a browser. Use the phone app or the computer." },
  { text: "/换段", chat: "bot", attachments: 1, allowed: true, kind: "refuse", message: "/new-part does not take attachments." },
  { text: "/换段", chat: "bot", attachments: 1, allowed: false, kind: "refuse", message: "/new-part does not take attachments." },
  { text: "/换段", chat: "group", attachments: 0, allowed: true, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/换段", chat: "group", attachments: 0, allowed: false, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/换段", chat: "group", attachments: 1, allowed: true, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/换段", chat: "group", attachments: 1, allowed: false, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/换段", chat: "agent", attachments: 0, allowed: true, kind: "none", message: "" },
  { text: "/换段", chat: "agent", attachments: 0, allowed: false, kind: "none", message: "" },
  { text: "/换段", chat: "agent", attachments: 1, allowed: true, kind: "none", message: "" },
  { text: "/换段", chat: "agent", attachments: 1, allowed: false, kind: "none", message: "" },
  { text: "/new-part now", chat: "bot", attachments: 0, allowed: true, kind: "refuse", message: "Use /new-part with no arguments in a direct chat." },
  { text: "/new-part now", chat: "bot", attachments: 0, allowed: false, kind: "refuse", message: "Use /new-part with no arguments in a direct chat." },
  { text: "/new-part now", chat: "bot", attachments: 1, allowed: true, kind: "refuse", message: "/new-part does not take attachments." },
  { text: "/new-part now", chat: "bot", attachments: 1, allowed: false, kind: "refuse", message: "/new-part does not take attachments." },
  { text: "/new-part now", chat: "group", attachments: 0, allowed: true, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/new-part now", chat: "group", attachments: 0, allowed: false, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/new-part now", chat: "group", attachments: 1, allowed: true, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/new-part now", chat: "group", attachments: 1, allowed: false, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/new-part now", chat: "agent", attachments: 0, allowed: true, kind: "none", message: "" },
  { text: "/new-part now", chat: "agent", attachments: 0, allowed: false, kind: "none", message: "" },
  { text: "/new-part now", chat: "agent", attachments: 1, allowed: true, kind: "none", message: "" },
  { text: "/new-part now", chat: "agent", attachments: 1, allowed: false, kind: "none", message: "" },
  { text: "/new-part @Coder", chat: "bot", attachments: 0, allowed: true, kind: "refuse", message: "Use /new-part with no arguments in a direct chat." },
  { text: "/new-part @Coder", chat: "bot", attachments: 0, allowed: false, kind: "refuse", message: "Use /new-part with no arguments in a direct chat." },
  { text: "/new-part @Coder", chat: "bot", attachments: 1, allowed: true, kind: "refuse", message: "/new-part does not take attachments." },
  { text: "/new-part @Coder", chat: "bot", attachments: 1, allowed: false, kind: "refuse", message: "/new-part does not take attachments." },
  { text: "/new-part @Coder", chat: "group", attachments: 0, allowed: true, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/new-part @Coder", chat: "group", attachments: 0, allowed: false, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/new-part @Coder", chat: "group", attachments: 1, allowed: true, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/new-part @Coder", chat: "group", attachments: 1, allowed: false, kind: "refuse", message: "Start a new part in a group chat from the computer." },
  { text: "/new-part @Coder", chat: "agent", attachments: 0, allowed: true, kind: "none", message: "" },
  { text: "/new-part @Coder", chat: "agent", attachments: 0, allowed: false, kind: "none", message: "" },
  { text: "/new-part @Coder", chat: "agent", attachments: 1, allowed: true, kind: "none", message: "" },
  { text: "/new-part @Coder", chat: "agent", attachments: 1, allowed: false, kind: "none", message: "" },
  { text: "hello", chat: "bot", attachments: 0, allowed: true, kind: "none", message: "" },
  { text: "hello", chat: "bot", attachments: 0, allowed: false, kind: "none", message: "" },
  { text: "hello", chat: "bot", attachments: 1, allowed: true, kind: "none", message: "" },
  { text: "hello", chat: "bot", attachments: 1, allowed: false, kind: "none", message: "" },
  { text: "hello", chat: "group", attachments: 0, allowed: true, kind: "none", message: "" },
  { text: "hello", chat: "group", attachments: 0, allowed: false, kind: "none", message: "" },
  { text: "hello", chat: "group", attachments: 1, allowed: true, kind: "none", message: "" },
  { text: "hello", chat: "group", attachments: 1, allowed: false, kind: "none", message: "" },
  { text: "hello", chat: "agent", attachments: 0, allowed: true, kind: "none", message: "" },
  { text: "hello", chat: "agent", attachments: 0, allowed: false, kind: "none", message: "" },
  { text: "hello", chat: "agent", attachments: 1, allowed: true, kind: "none", message: "" },
  { text: "hello", chat: "agent", attachments: 1, allowed: false, kind: "none", message: "" },
  { text: "/new-partner", chat: "bot", attachments: 0, allowed: true, kind: "none", message: "" },
  { text: "/new-partner", chat: "bot", attachments: 0, allowed: false, kind: "none", message: "" },
  { text: "/new-partner", chat: "bot", attachments: 1, allowed: true, kind: "none", message: "" },
  { text: "/new-partner", chat: "bot", attachments: 1, allowed: false, kind: "none", message: "" },
  { text: "/new-partner", chat: "group", attachments: 0, allowed: true, kind: "none", message: "" },
  { text: "/new-partner", chat: "group", attachments: 0, allowed: false, kind: "none", message: "" },
  { text: "/new-partner", chat: "group", attachments: 1, allowed: true, kind: "none", message: "" },
  { text: "/new-partner", chat: "group", attachments: 1, allowed: false, kind: "none", message: "" },
  { text: "/new-partner", chat: "agent", attachments: 0, allowed: true, kind: "none", message: "" },
  { text: "/new-partner", chat: "agent", attachments: 0, allowed: false, kind: "none", message: "" },
  { text: "/new-partner", chat: "agent", attachments: 1, allowed: true, kind: "none", message: "" },
  { text: "/new-partner", chat: "agent", attachments: 1, allowed: false, kind: "none", message: "" },
];

export const NEW_PART_SEND_CASES: NewPartSendCase[] = [
  { name: "afterNewPartFromDetails", started: "", shown: "s-old", current: "s-new", parts: ["s-old"], fallback: "s-old", expectedArchivedShown: true, expectedArchivedStarted: false, expectedSend: "s-new" },
  { name: "pageNewerThanLaggingTeam", started: "", shown: "s-new", current: "s-old", parts: [], fallback: "s-new", expectedArchivedShown: false, expectedArchivedStarted: false, expectedSend: "s-new" },
  { name: "startedPartWinsUntilPageCatchesUp", started: "s-new", shown: "s-old", current: "s-old", parts: [], fallback: "s-old", expectedArchivedShown: false, expectedArchivedStarted: false, expectedSend: "s-new" },
  { name: "samePartNoArchive", started: "", shown: "s-a", current: "s-a", parts: [], fallback: "s-a", expectedArchivedShown: false, expectedArchivedStarted: false, expectedSend: "s-a" },
  { name: "startedArchivedDoesNotWedgeShownCurrent", started: "s-2", shown: "s-3", current: "s-3", parts: ["s-1", "s-2"], fallback: "s-3", expectedArchivedShown: false, expectedArchivedStarted: true, expectedSend: "s-3" },
  { name: "startedArchivedDoesNotWedgeShownOld", started: "s-2", shown: "s-1", current: "s-3", parts: ["s-1", "s-2"], fallback: "s-1", expectedArchivedShown: true, expectedArchivedStarted: true, expectedSend: "s-3" },
  { name: "shownArchivedNoStarted", started: "", shown: "s-1", current: "s-2", parts: ["s-1"], fallback: "s-1", expectedArchivedShown: true, expectedArchivedStarted: false, expectedSend: "s-2" },
  { name: "partsUndefinedNeverArchived", started: "", shown: "s-1", current: "s-2", parts: [], fallback: "s-1", expectedArchivedShown: false, expectedArchivedStarted: false, expectedSend: "s-1" },
  { name: "noPageShownUsesFallback", started: "", shown: "", current: "s-2", parts: ["s-1"], fallback: "s-2", expectedArchivedShown: false, expectedArchivedStarted: false, expectedSend: "s-2" },
  { name: "allIdentical", started: "", shown: "s-1", current: "s-1", parts: ["s-1"], fallback: "s-1", expectedArchivedShown: false, expectedArchivedStarted: false, expectedSend: "s-1" },
  { name: "startedEqualsShownWithLaggingTeam", started: "s-new", shown: "s-new", current: "s-old", parts: [], fallback: "s-new", expectedArchivedShown: false, expectedArchivedStarted: false, expectedSend: "s-new" },
  { name: "startedMatchesCurrentWhilePageOld", started: "s-2", shown: "s-1", current: "s-2", parts: ["s-1"], fallback: "s-1", expectedArchivedShown: true, expectedArchivedStarted: false, expectedSend: "s-2" },
  { name: "noCurrentNeverArchived", started: "", shown: "s-1", current: "", parts: ["s-1"], fallback: "s-1", expectedArchivedShown: false, expectedArchivedStarted: false, expectedSend: "s-1" },
  { name: "startedWinsEvenIfShownArchived", started: "s-new", shown: "s-1", current: "s-new", parts: ["s-1"], fallback: "s-1", expectedArchivedShown: true, expectedArchivedStarted: false, expectedSend: "s-new" },
];
