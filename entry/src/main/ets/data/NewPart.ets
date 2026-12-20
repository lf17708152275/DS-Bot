// `/new-part` 换段指令（v0.4.15，D-114）—— 1:1 移植：
//   - `ds-bot/src/shared/new-part-syntax.js`：`parseNewPartLine` / `NEW_PART_ALIASES`
//   - `mobile/src/screens/chat/new-part.ts`：`newPartCommand` / `pageArchived` / `sendPart`
//
// 纯逻辑，无平台依赖：Composer 在提交时先问这里（`onCommand`），ChatPage 负责执行与提示。
// 上游用判别联合（`{kind:'none'} | {kind:'refuse', message} | {kind:'run'}`），
// ArkTS 侧收成单 class + `kind` 判别字段；`undefined` 代 RN 的 `null`。

/** 中文别名（`NEW_PART_ALIASES`）：`/换段` `/新的一段` `/换到新的一段`。 */
export const NEW_PART_ALIASES: string[] = ['换段', '新的一段', '换到新的一段'];

/** 拒绝文案（英文是上游 `t()` 的 key；中文见 `newPartRefusalText`）。 */
export const NEW_PART_ATTACHMENT_REFUSAL: string = '/new-part does not take attachments.';
export const NEW_PART_ARGS_REFUSAL: string = 'Use /new-part with no arguments in a direct chat.';
export const NEW_PART_BROWSER_REFUSAL: string = 'Not available from a browser. Use the phone app or the computer.';
export const NEW_PART_GROUP_REFUSAL: string = 'Start a new part in a group chat from the computer.';

/**
 * 拒绝文案的中文（RN `t()`：`client/locales/zh.js` + `MOBILE_ZH`）。
 * 鸿蒙侧界面文案硬编码中文（H-13 i18n 未抽表），所以这里直接给出 zh 文本。
 */
export function newPartRefusalText(message: string): string {
  if (message === NEW_PART_ATTACHMENT_REFUSAL) {
    return '/new-part 不支持附带附件或引用。';
  }
  if (message === NEW_PART_ARGS_REFUSAL) {
    return '单聊中请直接输入 /new-part，不需要附加参数。';
  }
  if (message === NEW_PART_BROWSER_REFUSAL) {
    return '浏览器不支持此操作。请使用手机 App 或电脑。';
  }
  if (message === NEW_PART_GROUP_REFUSAL) {
    return '群聊换段请在电脑上操作。';
  }
  return message;
}

/** `parseNewPartLine` 的结果（`undefined` 代 RN 的 `null`）。 */
export class NewPartLine {
  token: string = '';
  args: string = '';
  bare: boolean = false;
  isAlias: boolean = false;
}

/**
 * 解析行首的 `/new-part`（或本地化别名）；不是这条指令回 `undefined`。
 * `/new-partner` 之类是普通文本。与上游同：大小写不敏感、只看第一个空白前的 token。
 */
export function parseNewPartLine(line: string): NewPartLine | undefined {
  const trimmed = line.trim();
  if (!trimmed.startsWith('/')) {
    return undefined;
  }
  const gap = trimmed.search(/\s/);
  const token = gap === -1 ? trimmed : trimmed.substring(0, gap);
  const rawName = token.substring(1);
  if (rawName.length === 0) {
    return undefined;
  }
  const lower = rawName.toLowerCase();
  const isCanonical = lower === 'new-part';
  let isAlias = false;
  if (!isCanonical) {
    for (let i = 0; i < NEW_PART_ALIASES.length; i += 1) {
      if (NEW_PART_ALIASES[i].toLowerCase() === lower) {
        isAlias = true;
        break;
      }
    }
  }
  if (!isCanonical && !isAlias) {
    return undefined;
  }
  const args = gap === -1 ? '' : trimmed.substring(gap + 1);
  const parsed = new NewPartLine();
  parsed.token = token;
  parsed.args = args;
  parsed.bare = args.trim().length === 0;
  parsed.isAlias = isAlias;
  return parsed;
}

/** 一条输入的判定：`kind` = `none`（普通消息）/ `refuse`（拒绝，草稿保留）/ `run`（执行换段）。 */
export class NewPartCommand {
  kind: string = 'none';
  /** 仅 `refuse` 时非空：上游英文常量（中文经 `newPartRefusalText`）。 */
  message: string = '';
}

/** `newPartCommand` 的入参（RN 解构 `{ chat, attachments, allowed }`）。 */
export class NewPartRequest {
  /** `'bot'`（单聊）/ `'group'`（群聊）/ `'agent'`（DSH Agent）。 */
  chat: string = 'bot';
  attachments: number = 0;
  allowed: boolean = true;
}

function refuse(message: string): NewPartCommand {
  const out = new NewPartCommand();
  out.kind = 'refuse';
  out.message = message;
  return out;
}

/**
 * 指令判定（`newPartCommand`）：
 * - Agent 会话一律透传（`none`）：`/new-part` 交给 DSH 自己处理；
 * - 群聊：手机端还没有 `group-new-part`，拒绝且不发进群（草稿保留）；
 * - 单聊：带附件 / 带参数 / 平台不允许（浏览器）→ 拒绝；否则 `run`。
 */
export function newPartCommand(text: string, request: NewPartRequest): NewPartCommand {
  if (request.chat === 'agent') {
    return new NewPartCommand();
  }
  const parsed = parseNewPartLine(text);
  if (parsed === undefined) {
    return new NewPartCommand();
  }
  if (request.chat === 'group') {
    return refuse(NEW_PART_GROUP_REFUSAL);
  }
  if (request.attachments > 0) {
    return refuse(NEW_PART_ATTACHMENT_REFUSAL);
  }
  if (!parsed.bare) {
    return refuse(NEW_PART_ARGS_REFUSAL);
  }
  if (!request.allowed) {
    return refuse(NEW_PART_BROWSER_REFUSAL);
  }
  const run = new NewPartCommand();
  run.kind = 'run';
  return run;
}

/**
 * 屏幕上的这一页是否已经是「被归档的旧段」：Bot 已经往前走（`current` 不同）且
 * 这一页的段在 `parts`（归档列表）里。`pageArchived`。
 */
export function pageArchived(shown: string | undefined, current: string | undefined,
  parts: string[] | undefined): boolean {
  if (shown === undefined || current === undefined || shown === current) {
    return false;
  }
  const list = parts === undefined ? [] : parts;
  return list.indexOf(shown) >= 0;
}

/** `sendPart` 的入参（RN 解构 `{ started, shown, current, parts, fallback }`）。 */
export class SendPartInput {
  /** 本会话刚发起的换段返回的 sessionId（还没在页面上显示出来）。 */
  started: string | undefined = undefined;
  /** 当前页面的 sessionId（`page.sessionId`）。 */
  shown: string | undefined = undefined;
  /** Bot 当前的 sessionId（`bot.sessionId`，team 状态）。 */
  current: string | undefined = undefined;
  /** Bot 的归档段列表（`bot.parts`）。 */
  parts: string[] | undefined = undefined;
  /** 兜底：页面定位 id（`Chat.tsx:365` 的 sessionId）。 */
  fallback: string = '';
}

/**
 * 新消息发到哪一段（`sendPart`）：
 * 1. 本会话刚换出来的段优先，直到页面显示它（或它已被归档、Bot 又往前走了）；
 * 2. 页面已是被归档的旧段 → 发到 Bot 当前段（team 状态比页面新）；
 * 3. 否则发到页面上的段（team 状态可能滞后）。
 */
export function sendPart(input: SendPartInput): string {
  if (input.started !== undefined && !pageArchived(input.started, input.current, input.parts)) {
    return input.started;
  }
  if (pageArchived(input.shown, input.current, input.parts)) {
    // pageArchived 为真时 current 一定非 undefined。
    return input.current === undefined ? input.fallback : input.current;
  }
  return input.fallback;
}
