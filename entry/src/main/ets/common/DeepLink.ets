/**
 * 深链解析 —— 对齐 RN `team/notifications.ts:198` 的 `parseOpenChatUrl`
 * 与 `App.tsx:159-193` 的 `applyDeepLink`。
 *
 * 三种链接（RN `applyDeepLink` 的分流顺序：pair → 登录回调 → open）：
 * - `dsbot://pair?code=…`  打开配对并预填配对串
 * - `dsbot://auth/callback?code=…&state=…`  云端登录回调（浏览器拉回）；
 *   这里只做前缀粗判供分流，参数校验/解析由 `CloudAuth.parseMobileAuthCallbackUrl`
 *   负责（state 缺失或 code/error 双缺的链接解析为 null，按未识别处理）
 * - `dsbot://open?kind=bot|room&id=…[&host=…]` / `kind=needs[&host=…]`  跳到会话 / 待办
 *
 * 电脑端扫码/通知点按带的是这几种。参数自己拆，不引 `@ohos.url`：
 * 只需要 key/value，手写反而更可控（`code` 里的 `=` 是 base64 填充，不能按 `=` 全切）。
 */

export const LINK_PAIR: string = 'dsbot://pair';
export const LINK_OPEN: string = 'dsbot://open';

export class OpenChatLink {
  /** `bot` / `room` / `needs`。 */
  kind: string = '';
  id: string = '';
  /** 目标电脑（多机时用来切换）。 */
  hostId: string = '';
}

function queryOf(uri: string): string {
  const at = uri.indexOf('?');
  return at >= 0 ? uri.substring(at + 1) : '';
}

/** `dsbot://open/…` 里的 authority 段（到下一个 `/` `?` `#` 为止）。 */
function authorityOf(uri: string): string {
  const rest = uri.substring('dsbot://'.length);
  let end = rest.length;
  const marks = ['/', '?', '#'];
  for (let i = 0; i < marks.length; i += 1) {
    const at = rest.indexOf(marks[i]);
    if (at >= 0 && at < end) {
      end = at;
    }
  }
  return rest.substring(0, end);
}

/** 取查询参数；同名取第一个，值为空也算命中。 */
export function queryParam(uri: string, name: string): string {
  const query = queryOf(uri);
  if (query.length === 0) {
    return '';
  }
  const parts = query.split('&');
  for (let i = 0; i < parts.length; i += 1) {
    const part = parts[i];
    const eq = part.indexOf('=');
    const key = eq >= 0 ? part.substring(0, eq) : part;
    if (key === name) {
      // `URLSearchParams` 口径：`+` 当空格，`%xx` 解码（RN 用的是 `new URL`）。
      const raw = (eq >= 0 ? part.substring(eq + 1) : '').replace(/\+/g, ' ');
      try {
        return decodeURIComponent(raw);
      } catch (error) {
        return raw;
      }
    }
  }
  return '';
}

export function isPairLink(uri: string): boolean {
  return uri.startsWith(LINK_PAIR);
}

export function isOpenLink(uri: string): boolean {
  return uri.startsWith(LINK_OPEN);
}

/**
 * 配对串：**原样返回整条 uri**。RN `App.tsx:136-138` 是 `setOffer(url)`，
 * 配对页再按 `dsbot://pair?v=1&server=…` 自己解析（`pair-input.ts` → `parsePairingUri`）。
 * 只把 `code=` 抽出来交给配对页会丢 `server` / `host` / `key`，配对必然失败。
 */
export function pairOfferOf(uri: string): string {
  return uri;
}

/** 解析 `dsbot://open`；`kind` 不认识、缺 `id`、authority 不是 `open` 时返回 `undefined`。 */
export function parseOpenChatUrl(uri: string): OpenChatLink | undefined {
  if (!isOpenLink(uri) || authorityOf(uri) !== 'open') {
    return undefined;
  }
  const kind = queryParam(uri, 'kind');
  const id = queryParam(uri, 'id');
  const host = queryParam(uri, 'host');
  const link = new OpenChatLink();
  link.hostId = host;
  if (kind === 'needs') {
    link.kind = 'needs';
    return link;
  }
  if ((kind === 'bot' || kind === 'room') && id.length > 0) {
    link.kind = kind;
    link.id = id;
    return link;
  }
  return undefined;
}
