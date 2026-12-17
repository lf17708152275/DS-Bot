// Cloud 账号认证（L3 全量，T034）——对齐 `mobile/src/team/cloud-auth-core.ts` v0.4.12
// + `cloud-auth.ts` 默认客户端装配。
//
// 结构：
// - 纯 URL 函数（白名单/归一化/回调解析）：WHATWG URL 解析（`@ohos.url`），异常一律
//   收敛为 `null`/`false`，与 RN 的 try/catch 同构（T011 落地，此处保持）；
// - `CloudAuthClient`（RN `createCloudAuthClient`）：issuer 绑定校验、PKCE S256、
//   `/v1/auth-info` 有界超时探测（5 分钟缓存，404/405 也缓存）、issuer 侧
//   `/v1/providers` trustedRelays、pending 流程（10 分钟 TTL）、`completeCloudSignIn`
//   代际（authGen/sessionGen）+ 会话锁 + 去重（inflight/recentSuccess）、
//   `getCloudAccessToken` 单飞刷新与静默轮换、`signOutCloudAuth` 登出吊销；
// - 模块级默认客户端（RN `cloud-auth.ts`）：SecureStore（Asset Store，密钥级）作
//   `KeyValueStore`，`httpFetch`（`@ohos.net.http`）作 fetch，cryptoFramework SHA-256
//   作 PKCE 摘要。
//
// 平台映射（与 RN 行为等价或登记差异）：
// - fetch：RN 用 WHATWG fetch/Response.json()；鸿蒙用 `http.createHttp` 封装成
//   `CloudFetchFn`（`{ok, status, bodyText}`），JSON 解析移到 `fetchJsonWithTimeout`
//   统一做（RN 是 `res.json().catch(() => null)`），语义一致；
// - 有界超时：RN 是 AbortController + Promise.race；鸿蒙是 `LinkAbortSignal` +
//   setTimeout + settle 单出口（本仓无 Promise.race 先例），到点先 `abort()` 再拒绝，
//   上游 signal 同样桥接进去（底层请求 destroy）；
// - 存储：RN SecureStore keychain（WHEN_UNLOCKED_THIS_DEVICE_ONLY）；鸿蒙走
//   `SecureStore.putSecret/getSecret`（Asset Store，DEVICE_FIRST_UNLOCKED，带
//   preferences 回退）——可及性档位略宽，D-059；
// - `isWeb` 恒 false：web 变体（sessionStorage 暂存 pending、web redirect）不移植，
//   参数保留只为签名 1:1（D-059）；
// - 会话 user 字段：RN 原样透传服务端对象；鸿蒙按 `CloudAuthUser` 逐字段 typeof
//   归一（非法字段丢弃），序列化键名一致（D-059）；
// - 回包 JSON 一律先 cast 到命名 Raw 模型再逐字段收窄（arkts-no-untyped-obj-literals）。

import { url } from '@kit.ArkTS';
import { http } from '@kit.NetworkKit';
import { LinkAbortSignal } from '../link/Abort';
import { sha256, utf8 } from '../link/Crypto';
import { randomToken, toBase64Url } from '../link/Keys';
import { SecureStore } from './SecureStore';

export const DEFAULT_CLOUD_AUTH_ISSUER: string = 'https://auth.dsbot.app';
export const MOBILE_AUTH_REDIRECT_URI: string = 'dsbot://auth/callback';
/** RN `CLOUD_AUTH_PROVIDERS`（`['google','github','zhihu'] as const`）。 */
export const CLOUD_AUTH_PROVIDERS: string[] = ['google', 'github', 'zhihu'];

const SESSION_KEY: string = 'dsbot.cloudAuth';
const PENDING_KEY: string = 'dsbot.cloudAuthPending';
const TOKEN_REFRESH_MARGIN_MS: number = 60000;
const PENDING_TTL_MS: number = 10 * 60000;
const DEFAULT_AUTH_INFO_TIMEOUT_MS: number = 5000;
const DEFAULT_TOKEN_TIMEOUT_MS: number = 15000;
/** auth-info / trustedRelays 缓存时长（RN `AUTH_INFO_CACHE_MS`）。 */
export const AUTH_INFO_CACHE_MS: number = 5 * 60000;

/** RN `CloudAuthUser`。 */
export class CloudAuthUser {
  id: string = '';
  displayName: string | null = null;
  avatarUrl: string | null = null;
  email: string | null = null;
  providers?: string[];
}

/** RN `StoredCloudSession`（持久化于 SecureStore 密钥存储）。 */
export class StoredCloudSession {
  issuer: string = '';
  refreshToken: string = '';
  user: CloudAuthUser | null = null;
  updatedAt: number = 0;
}

/** RN `RelayAuthInfo`（`/v1/auth-info` 探测结果）。 */
export class RelayAuthInfo {
  authMode: string = 'off';
  authIssuer?: string;
}

/** RN `PendingCloudSignIn`（待定登录态，UI 轮询消费）。 */
export class PendingCloudSignIn {
  provider: string = '';
  issuer: string = '';
  authUrl: string = '';
  pendingOffer: string | null = null;
  createdAt: number = 0;
  expiresAt: number = 0;
}

/** RN `parseMobileAuthCallbackUrl` 的回包，也是 `completeCloudSignIn` 的回调入参。 */
export class MobileAuthCallback {
  state: string = '';
  code?: string;
  error?: string;
}

/** RN 判别联合 `CompleteCloudSignInResult` 摊平为单类（ok 位 + 可选字段）。 */
export class CompleteCloudSignInResult {
  ok: boolean = false;
  session?: StoredCloudSession;
  error?: string;
  pendingOffer: string | null = null;
}

/** `fetchCloudAuthProviders` 的一个 provider 项。 */
export class CloudAuthProviderEntry {
  id: string = '';
  label: string = '';
}

/** `fetchCloudAuthProviders` 的回包。 */
export class CloudAuthProvidersResult {
  providers: CloudAuthProviderEntry[] = [];
  reachable: boolean = false;
}

/** RN `takeWebAuthCallbackParams` 的回包（web 回调参数剥离）。 */
export class WebAuthCallbackParams {
  code?: string;
  error?: string;
  state: string = '';
}

// ---------------------------------------------------------------- 函数类型 / 注入

/** SHA-256 摘要注入（PKCE S256）。 */
export type DigestSha256Fn = (data: Uint8Array) => Promise<Uint8Array>;

/** fetch 注入：`(url, init) => { ok, status, bodyText }`（RN `typeof fetch` 的窄化）。 */
export type CloudFetchFn = (requestUrl: string, init: CloudFetchRequest) => Promise<CloudFetchReply>;

export type NowFn = () => number;
export type CloudAuthListener = () => void;
export type UnsubscribeFn = () => void;

/** fetch 请求（RN `RequestInit` 的窄化：只用 method/headers/body/signal）。 */
export class CloudFetchRequest {
  method: string = 'GET';
  headers?: Record<string, string>;
  body?: string;
  signal?: LinkAbortSignal;
}

/** fetch 回包（RN `Response` 的窄化：ok/status + 原文，JSON 统一在客户端解析）。 */
export class CloudFetchReply {
  ok: boolean = false;
  status: number = 0;
  bodyText: string = '';
}

/** RN `KeyValueStore`（安全存储的最小接口，测试注入内存实现）。 */
export interface KeyValueStore {
  getItemAsync(key: string): Promise<string | null>;
  setItemAsync(key: string, value: string): Promise<void>;
  deleteItemAsync(key: string): Promise<void>;
}

/** `resolveRelayTokenIssuer` / `probeRelayAuthInfo` 的可选项（RN 的 `{ bypassCache, fetchFn, sessionIssuer, signal }`）。 */
export class ResolveRelayTokenIssuerOptions {
  bypassCache: boolean = false;
  fetchFn?: CloudFetchFn;
  sessionIssuer?: string;
  signal?: LinkAbortSignal;
}

/** RN `beginCloudSignIn` 的入参。 */
export class BeginCloudSignInOptions {
  provider: string = '';
  issuer?: string;
  isWeb: boolean = false;
  webRedirectUri?: string;
  pendingOffer?: string | null;
}

/** RN `completeCloudSignIn` 的第二参。 */
export class CompleteCloudSignInOptions {
  isWeb: boolean = false;
  fetchFn?: CloudFetchFn;
}

/** RN `getCloudAccessToken` 的入参（模块级包装保持 `(issuer, forceRefresh)` 旧签名）。 */
export class CloudAccessTokenOptions {
  issuer?: string;
  forceRefresh: boolean = false;
  fetchFn?: CloudFetchFn;
}

/** RN `createCloudAuthClient` 的 deps（`store` 必填）。 */
export class CloudAuthClientDeps {
  store: KeyValueStore | undefined = undefined;
  digestSha256?: DigestSha256Fn;
  fetchFn?: CloudFetchFn;
  now?: NowFn;
  authInfoTimeoutMs?: number;
  tokenTimeoutMs?: number;
}

// ---------------------------------------------------------------- 纯 URL 函数（T011 落地，保持）

function parseUrl(raw: string): url.URL | undefined {
  try {
    return url.URL.parseURL(raw);
  } catch (error) {
    return undefined;
  }
}

/** ArkTS `url.URLParams.get` 对不存在的键实测返回的并非 `null`（可能为 `''`/`undefined`，
 * 声明才是 `string | null`）；RN 侧 `params.get()` 返回 `null` 且以 `!value` 把空串当缺省，
 * 这里统一收口成 `null`。 */
function nonEmptyParam(value: string | null | undefined): string | null {
  if (value === null || value === undefined || value === '') {
    return null;
  }
  return value;
}

export function isLoopbackHostname(hostname: string): boolean {
  const bare = hostname.toLowerCase();
  return bare === '127.0.0.1' || bare === 'localhost' || bare === '[::1]' || bare === '::1';
}

export function normalizeCloudAuthIssuer(raw: string | undefined): string | null {
  if (typeof raw !== 'string' || raw.trim() === '') {
    return null;
  }
  const parsed = parseUrl(raw.trim());
  if (parsed === undefined) {
    return null;
  }
  if (parsed.username !== '' || parsed.password !== '' || parsed.hash !== '') {
    return null;
  }
  const isHttps = parsed.protocol === 'https:';
  const isLoopbackHttp = parsed.protocol === 'http:' && isLoopbackHostname(parsed.hostname);
  if (!isHttps && !isLoopbackHttp) {
    return null;
  }
  return parsed.origin;
}

export function canSendCloudTokenToRelay(relayWsUrl: string): boolean {
  const parsed = parseUrl(relayWsUrl);
  if (parsed === undefined) {
    return false;
  }
  if (parsed.username !== '' || parsed.password !== '') {
    return false;
  }
  if (parsed.protocol === 'wss:') {
    return parsed.host.length > 0;
  }
  if (parsed.protocol === 'ws:') {
    return isLoopbackHostname(parsed.hostname);
  }
  return false;
}

export function isOfficialRelayUrl(relayWsUrl: string): boolean {
  const parsed = parseUrl(relayWsUrl);
  if (parsed === undefined) {
    return false;
  }
  if (parsed.protocol !== 'wss:' || parsed.username !== '' || parsed.password !== '') {
    return false;
  }
  if (parsed.hostname.toLowerCase() !== 'relay.dsbot.app') {
    return false;
  }
  if (parsed.port !== '' && parsed.port !== '443') {
    return false;
  }
  return parsed.pathname === '/v1/link' || parsed.pathname === '/v1/link/';
}

export function relayHttpOrigin(relayWsUrl: string): string | null {
  if (!canSendCloudTokenToRelay(relayWsUrl)) {
    return null;
  }
  const parsed = parseUrl(relayWsUrl);
  if (parsed === undefined) {
    return null;
  }
  // ArkTS `url.URL.origin` 是**只读**且在解析时定型，`protocol` setter 不会让它跟着变
  // （实测 wss→https 后 origin 仍返回 `wss://…`），故这里按 scheme + host 手工拼装。
  const scheme = parsed.protocol === 'wss:' ? 'https:' : 'http:';
  return `${scheme}//${parsed.host}`;
}

export function isRelayTrustedForIssuer(relayWsUrl: string, authIssuer: string | undefined,
  trustedRelayOrigins: string[] = []): boolean {
  const normalizedIssuer = normalizeCloudAuthIssuer(authIssuer);
  const relayOrigin = relayHttpOrigin(relayWsUrl);
  if (normalizedIssuer === null || relayOrigin === null) {
    return false;
  }
  if (normalizedIssuer === DEFAULT_CLOUD_AUTH_ISSUER) {
    if (isOfficialRelayUrl(relayWsUrl)) {
      return true;
    }
  } else {
    const relayParsed = parseUrl(relayOrigin);
    const issuerParsed = parseUrl(normalizedIssuer);
    if (relayParsed !== undefined && issuerParsed !== undefined &&
      isLoopbackHostname(relayParsed.hostname) && isLoopbackHostname(issuerParsed.hostname)) {
      return true;
    }
    if (relayOrigin === normalizedIssuer) {
      return true;
    }
  }
  for (let i = 0; i < trustedRelayOrigins.length; i += 1) {
    const normalized = normalizeCloudAuthIssuer(trustedRelayOrigins[i]);
    if (normalized !== null && normalized === relayOrigin) {
      return true;
    }
  }
  return false;
}

export function relayAuthInfoUrl(relayWsUrl: string): string | null {
  const parsed = parseUrl(relayWsUrl);
  if (parsed === undefined) {
    return null;
  }
  if (parsed.protocol !== 'ws:' && parsed.protocol !== 'wss:') {
    return null;
  }
  if (parsed.protocol === 'ws:' && !isLoopbackHostname(parsed.hostname)) {
    return null;
  }
  parsed.protocol = parsed.protocol === 'wss:' ? 'https:' : 'http:';
  parsed.pathname = parsed.pathname.replace(/\/v1\/link\/?$/, '') + '/v1/auth-info';
  parsed.search = '';
  parsed.hash = '';
  return parsed.toString();
}

export function parseMobileAuthCallbackUrl(rawUrl: string): MobileAuthCallback | null {
  const trimmed = typeof rawUrl === 'string' ? rawUrl.trim() : '';
  if (trimmed === '') {
    return null;
  }
  const parsed = parseUrl(trimmed);
  if (parsed === undefined) {
    return null;
  }
  if (parsed.username !== '' || parsed.password !== '') {
    return null;
  }
  if (parsed.protocol.toLowerCase() !== 'dsbot:' || parsed.host.toLowerCase() !== 'auth') {
    return null;
  }
  if (parsed.pathname !== '/callback' && parsed.pathname !== '/callback/') {
    return null;
  }
  const state = nonEmptyParam(parsed.params.get('state'));
  const code = nonEmptyParam(parsed.params.get('code'));
  const errorParam = nonEmptyParam(parsed.params.get('error'));
  if (state === null || (code === null && errorParam === null)) {
    return null;
  }
  const out = new MobileAuthCallback();
  out.state = state;
  if (code !== null) {
    out.code = code;
  }
  if (errorParam !== null) {
    out.error = errorParam;
  }
  return out;
}

export function isAccountAuthError(error: Object): boolean {
  const rawCode = (error as Record<string, Object>).code;
  return rawCode === 'ACCOUNT_AUTH_REQUIRED' || rawCode === 'ACCOUNT_AUTH_EXPIRED' ||
    rawCode === 'ACCOUNT_AUTH_INVALID';
}

// ---------------------------------------------------------------- PKCE / web 回调剥离

/** RN `pkceChallengeS256`：SHA-256 → base64url（无填充，`link/Keys.toBase64Url` 同源）。 */
export async function pkceChallengeS256(verifier: string, digestSha256?: DigestSha256Fn): Promise<string> {
  const data = utf8(verifier);
  if (digestSha256 !== undefined) {
    return toBase64Url(await digestSha256(data));
  }
  return toBase64Url(sha256(data));
}

/** RN `takeWebAuthCallbackParams`：从 web 地址剥离 code/state/error 并 replaceState。
 * 鸿蒙端仅签名 1:1 保留（web 变体不移植）；`LocationLike`/`HistoryLike` 由调用方注入。 */
export class LocationLike {
  pathname: string = '';
  search: string = '';
  hash: string = '';
}

export interface HistoryLike {
  replaceState(data: Object, unused: string, url: string): void;
}

export function takeWebAuthCallbackParams(locationLike: LocationLike,
  historyLike: HistoryLike): WebAuthCallbackParams | null {
  const params = new url.URLParams(locationLike.search);
  const state = nonEmptyParam(params.get('state'));
  const code = nonEmptyParam(params.get('code'));
  const error = nonEmptyParam(params.get('error'));
  if (state === null || (code === null && error === null)) {
    return null;
  }
  params.delete('code');
  params.delete('state');
  params.delete('error');
  const rest = params.toString();
  historyLike.replaceState(new Object(), '', `${locationLike.pathname}${rest !== '' ? `?${rest}` : ''}${locationLike.hash}`);
  const out = new WebAuthCallbackParams();
  out.state = state;
  if (code !== null) {
    out.code = code;
  }
  if (error !== null) {
    out.error = error;
  }
  return out;
}

// ---------------------------------------------------------------- fetch 抽象

/** 真实 fetch（RN 缺省 `fetch` 的鸿蒙等价）：`@ohos.net.http` 一次性请求。 */
async function httpFetch(requestUrl: string, init: CloudFetchRequest): Promise<CloudFetchReply> {
  const session = http.createHttp();
  const signal = init.signal;
  const destroyOnAbort = (): void => {
    session.destroy();
  };
  if (signal !== undefined) {
    if (signal.aborted) {
      session.destroy();
      throw new Error('Request aborted');
    }
    signal.addEventListener(destroyOnAbort);
  }
  try {
    const headerRecord: Record<string, string> = {};
    if (init.headers !== undefined) {
      const keys = Object.keys(init.headers);
      for (let i = 0; i < keys.length; i += 1) {
        headerRecord[keys[i]] = init.headers[keys[i]];
      }
    }
    const options: http.HttpRequestOptions = {
      method: init.method === 'POST' ? http.RequestMethod.POST : http.RequestMethod.GET,
      header: headerRecord,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 30000,
      readTimeout: 30000
    };
    if (init.body !== undefined) {
      options.extraData = init.body;
    }
    const response = await session.request(requestUrl, options);
    const reply = new CloudFetchReply();
    reply.status = response.responseCode;
    reply.ok = response.responseCode >= 200 && response.responseCode <= 299;
    reply.bodyText = typeof response.result === 'string' ? response.result : '';
    return reply;
  } finally {
    if (signal !== undefined) {
      signal.removeEventListener(destroyOnAbort);
    }
    session.destroy();
  }
}

/** `fetchJsonWithTimeout` 的回包（RN `{ ok, status, json: T | null }`）。 */
class JsonReply {
  ok: boolean = false;
  status: number = 0;
  json?: Object;
}

/** 回包 JSON 解析：空/解析失败/falsy 值（null、false、0、''）一律按 RN `!json` 语义收敛为 undefined。 */
function parseJsonBody(bodyText: string): Object | undefined {
  const trimmed = bodyText.trim();
  if (trimmed === '') {
    return undefined;
  }
  let parsed: Object | null | undefined = undefined;
  try {
    parsed = JSON.parse(trimmed);
  } catch (error) {
    return undefined;
  }
  if (parsed === null || parsed === undefined) {
    return undefined;
  }
  if (typeof parsed === 'boolean' && parsed === false) {
    return undefined;
  }
  if (typeof parsed === 'number' && parsed === 0) {
    return undefined;
  }
  if (typeof parsed === 'string' && parsed === '') {
    return undefined;
  }
  return parsed;
}

/**
 * 有界超时 fetch（RN `fetchJsonWithTimeout`）：
 * - `timeoutMs > 0`：到点先 `abort()`（底层请求 destroy）再拒绝 `Error('Request timed out')`；
 * - 上游 signal 桥接进超时 signal（RN upstream → controller.abort()）；
 * - settle 单出口（本仓无 Promise.race 先例），完成/超时/上游取消互斥一次。
 */
function fetchJsonWithTimeout(fetchFn: CloudFetchFn, requestUrl: string, init: CloudFetchRequest,
  timeoutMs: number): Promise<JsonReply> {
  return new Promise<JsonReply>((resolve: (value: JsonReply) => void, reject: (reason: Object) => void) => {
    const useTimeout = timeoutMs > 0;
    const combined = new LinkAbortSignal();
    const upstream = init.signal;
    let timerId = -1;
    let settled = false;
    const onUpstreamAbort = (): void => {
      combined.abort();
    };
    if (upstream !== undefined) {
      if (upstream.aborted) {
        combined.abort();
      } else {
        upstream.addEventListener(onUpstreamAbort);
      }
    }
    const cleanup = (): void => {
      if (timerId !== -1) {
        clearTimeout(timerId);
        timerId = -1;
      }
      if (upstream !== undefined) {
        upstream.removeEventListener(onUpstreamAbort);
      }
    };
    const settleResolve = (reply: JsonReply): void => {
      if (settled) {
        return;
      }
      settled = true;
      cleanup();
      resolve(reply);
    };
    const settleReject = (failure: Object): void => {
      if (settled) {
        return;
      }
      settled = true;
      cleanup();
      reject(failure);
    };
    const request = new CloudFetchRequest();
    request.method = init.method;
    request.headers = init.headers;
    request.body = init.body;
    if (useTimeout) {
      request.signal = combined;
      timerId = setTimeout(() => {
        combined.abort();
        settleReject(new Error('Request timed out'));
      }, timeoutMs);
    } else {
      request.signal = upstream;
    }
    fetchFn(requestUrl, request).then((reply: CloudFetchReply) => {
      const out = new JsonReply();
      out.ok = reply.ok;
      out.status = reply.status;
      out.json = parseJsonBody(reply.bodyText);
      settleResolve(out);
    }, (failure: Object) => {
      settleReject(failure);
    });
  });
}

// ---------------------------------------------------------------- 回包 Raw 模型与归一

interface RawStoredSession {
  issuer?: string;
  refreshToken?: string;
  user?: Object;
  updatedAt?: number;
}

interface RawPendingFlow {
  provider?: string;
  issuer?: string;
  state?: string;
  codeVerifier?: string;
  redirectUri?: string;
  authUrl?: string;
  pendingOffer?: string;
  createdAt?: number;
}

interface RawTokenReply {
  access_token?: string;
  refresh_token?: string;
  expires_in?: number;
  user?: Object;
}

/** 服务端 user 对象 → `CloudAuthUser`（逐字段 typeof 归一；RN 原样透传，见头注平台映射）。 */
function cloudUserFromRaw(rawUser: Object | undefined): CloudAuthUser | null {
  if (rawUser === undefined || rawUser === null) {
    return null;
  }
  const record = rawUser as Record<string, Object>;
  const user = new CloudAuthUser();
  const id = record['id'];
  user.id = typeof id === 'string' ? id : '';
  const displayName = record['displayName'];
  user.displayName = typeof displayName === 'string' ? displayName : null;
  const avatarUrl = record['avatarUrl'];
  user.avatarUrl = typeof avatarUrl === 'string' ? avatarUrl : null;
  const email = record['email'];
  user.email = typeof email === 'string' ? email : null;
  const providers = record['providers'];
  if (Array.isArray(providers)) {
    const list: string[] = [];
    const arr = providers as Object[];
    for (let i = 0; i < arr.length; i += 1) {
      const entry = arr[i];
      if (typeof entry === 'string') {
        list.push(entry as string);
      }
    }
    user.providers = list;
  }
  return user;
}

/** 保存前的 pending 流程（RN `PendingAuthFlow`）。 */
class PendingAuthFlow {
  provider: string = '';
  issuer: string = '';
  state: string = '';
  codeVerifier: string = '';
  redirectUri: string = '';
  authUrl?: string;
  pendingOffer?: string | null;
  createdAt: number = 0;
}

class AuthInfoCacheEntry {
  at: number = 0;
  ok: boolean = false;
  info: RelayAuthInfo = new RelayAuthInfo();
}

class TrustedRelaysCacheEntry {
  at: number = 0;
  relays: string[] = [];
}

class CachedAccess {
  issuer: string = '';
  token: string = '';
  expiresAt: number = 0;
}

class RecentSuccess {
  key: string = '';
  result: CompleteCloudSignInResult = new CompleteCloudSignInResult();
  at: number = 0;
}

/** `probeRelayAuthInfo` 的回包（RN `{ ok, info }`）。 */
class ProbeReply {
  ok: boolean = false;
  info: RelayAuthInfo = new RelayAuthInfo();
}

/** 会话锁的释放句柄（RN `let release!: () => void` 的非空断言等价物）。 */
class VoidDeferred {
  private resolveFn: (() => void) | undefined = undefined;
  readonly promise: Promise<void> = new Promise<void>((resolve: (value: void) => void) => {
    this.resolveFn = (): void => {
      resolve();
    };
  });

  resolve(): void {
    const fn = this.resolveFn;
    if (fn !== undefined) {
      fn();
    }
  }
}

/** 30 秒内重复回调的去重记忆（RN `recentSuccess`，`completeCloudSignIn` 头部）。 */
const RECENT_SUCCESS_TTL_MS: number = 30000;

// ---------------------------------------------------------------- CloudAuthClient

/**
 * RN `createCloudAuthClient` 的类化移植。监听器分两档：
 * - session 档（`onCloudAuthChange`）：仅在会话真正变化（登录提交/退出/401 过期）时触发，
 *   `useTeamLink` 在此拆链；
 * - UI 档（`onCloudAuthUiChange`）：pending/错误横幅等轻量刷新。
 */
export class CloudAuthClient {
  private readonly store: KeyValueStore;
  private readonly digestSha256: DigestSha256Fn | undefined;
  private readonly defaultFetch: CloudFetchFn;
  private readonly authInfoTimeoutMs: number;
  private readonly tokenTimeoutMs: number;
  private readonly now: NowFn;
  private readonly sessionListeners: Set<CloudAuthListener> = new Set<CloudAuthListener>();
  private readonly uiListeners: Set<CloudAuthListener> = new Set<CloudAuthListener>();
  private readonly authInfoCache: Map<string, AuthInfoCacheEntry> = new Map<string, AuthInfoCacheEntry>();
  private readonly trustedRelaysCache: Map<string, TrustedRelaysCacheEntry> =
    new Map<string, TrustedRelaysCacheEntry>();
  private readonly inflightCompletions: Map<string, Promise<CompleteCloudSignInResult>> =
    new Map<string, Promise<CompleteCloudSignInResult>>();
  private cachedAccess: CachedAccess | undefined = undefined;
  private refreshInFlight: Promise<string | undefined> | undefined = undefined;
  /** 会话代际：登录/退出时 +1，在途刷新带旧会话，其回答不得覆盖新会话。 */
  private sessionGen: number = 0;
  /** 流程代际：开始/取消登录或会话清空时 +1，被取消的在途 code exchange 不得落盘。 */
  private authGen: number = 0;
  private lastAuthError: string | null = null;
  private sessionLock: Promise<void> = Promise.resolve();
  private recentSuccess: RecentSuccess | undefined = undefined;

  constructor(deps: CloudAuthClientDeps) {
    const store = deps.store;
    if (store === undefined) {
      throw new Error('CloudAuthClient requires a KeyValueStore.');
    }
    this.store = store;
    this.digestSha256 = deps.digestSha256;
    const fetchFn = deps.fetchFn;
    this.defaultFetch = fetchFn !== undefined ? fetchFn : httpFetch;
    const nowFn = deps.now;
    this.now = nowFn !== undefined ? nowFn : (): number => Date.now();
    this.authInfoTimeoutMs = deps.authInfoTimeoutMs !== undefined ? deps.authInfoTimeoutMs : DEFAULT_AUTH_INFO_TIMEOUT_MS;
    this.tokenTimeoutMs = deps.tokenTimeoutMs !== undefined ? deps.tokenTimeoutMs : DEFAULT_TOKEN_TIMEOUT_MS;
  }

  onCloudAuthChange(listener: CloudAuthListener): UnsubscribeFn {
    this.sessionListeners.add(listener);
    return (): void => {
      this.sessionListeners.delete(listener);
    };
  }

  onCloudAuthUiChange(listener: CloudAuthListener): UnsubscribeFn {
    this.uiListeners.add(listener);
    return (): void => {
      this.uiListeners.delete(listener);
    };
  }

  getLastCloudAuthError(): string | null {
    return this.lastAuthError;
  }

  clearCloudAuthError(): void {
    if (this.lastAuthError === null) {
      return;
    }
    this.lastAuthError = null;
    this.notifyUi();
  }

  invalidateRelayAuthInfo(relayWsUrl: string): void {
    const infoUrl = relayAuthInfoUrl(relayWsUrl);
    if (infoUrl !== null) {
      this.authInfoCache.delete(infoUrl);
    }
  }

  async fetchRelayAuthInfo(relayWsUrl: string, fetchFn?: CloudFetchFn): Promise<RelayAuthInfo> {
    const options = new ResolveRelayTokenIssuerOptions();
    if (fetchFn !== undefined) {
      options.fetchFn = fetchFn;
    }
    const probed = await this.probeRelayAuthInfo(relayWsUrl, options);
    return probed.info;
  }

  async resolveRelayTokenIssuer(relayWsUrl: string, options?: ResolveRelayTokenIssuerOptions): Promise<string | null> {
    const opts = options !== undefined ? options : new ResolveRelayTokenIssuerOptions();
    if (!canSendCloudTokenToRelay(relayWsUrl)) {
      return null;
    }
    let normalizedSession: string | null = null;
    if (opts.sessionIssuer !== undefined) {
      normalizedSession = normalizeCloudAuthIssuer(opts.sessionIssuer);
      if (normalizedSession === null) {
        return null;
      }
    }
    const probed = await this.probeRelayAuthInfo(relayWsUrl, opts);
    if (probed.ok) {
      const info = probed.info;
      if ((info.authMode === 'optional' || info.authMode === 'required') && info.authIssuer !== undefined) {
        const advertisedIssuer = info.authIssuer;
        if (normalizedSession !== null && advertisedIssuer !== normalizedSession) {
          return null;
        }
        if (isRelayTrustedForIssuer(relayWsUrl, advertisedIssuer)) {
          return advertisedIssuer;
        }
        const trustedRelays = await this.fetchIssuerTrustedRelays(advertisedIssuer, opts);
        if (isRelayTrustedForIssuer(relayWsUrl, advertisedIssuer, trustedRelays)) {
          return advertisedIssuer;
        }
        return null;
      }
      return null;
    }
    if (isOfficialRelayUrl(relayWsUrl) && (normalizedSession === null || normalizedSession === DEFAULT_CLOUD_AUTH_ISSUER)) {
      return DEFAULT_CLOUD_AUTH_ISSUER;
    }
    return null;
  }

  async fetchCloudAuthProviders(rawIssuer?: string, fetchFn?: CloudFetchFn): Promise<CloudAuthProvidersResult> {
    const fetchCall = fetchFn !== undefined ? fetchFn : this.defaultFetch;
    const issuerArg = rawIssuer !== undefined ? rawIssuer : DEFAULT_CLOUD_AUTH_ISSUER;
    const safeIssuer = normalizeCloudAuthIssuer(issuerArg);
    const fallback = fallbackProviders();
    const result = new CloudAuthProvidersResult();
    if (safeIssuer === null) {
      result.providers = fallback;
      result.reachable = false;
      return result;
    }
    const request = new CloudFetchRequest();
    request.headers = { 'accept': 'application/json' };
    try {
      const res = await fetchJsonWithTimeout(fetchCall, `${safeIssuer}/v1/providers`, request, this.authInfoTimeoutMs);
      if (!res.ok || res.json === undefined) {
        result.providers = fallback;
        result.reachable = false;
        return result;
      }
      const items: CloudAuthProviderEntry[] = [];
      const record = res.json as Record<string, Object>;
      const rawProviders = record['providers'];
      if (Array.isArray(rawProviders)) {
        const arr = rawProviders as Object[];
        for (let i = 0; i < arr.length; i += 1) {
          const entry = arr[i];
          if (entry === null || entry === undefined) {
            continue;
          }
          const entryRecord = entry as Record<string, Object>;
          const id = entryRecord['id'];
          if (typeof id !== 'string') {
            continue;
          }
          if (!CLOUD_AUTH_PROVIDERS.includes(id)) {
            continue;
          }
          const label = entryRecord['label'];
          const provider = new CloudAuthProviderEntry();
          provider.id = id;
          provider.label = typeof label === 'string' && label !== '' ? label : id;
          items.push(provider);
        }
      }
      result.providers = items;
      result.reachable = true;
      return result;
    } catch (error) {
      result.providers = fallback;
      result.reachable = false;
      return result;
    }
  }

  async loadCloudSession(): Promise<StoredCloudSession | null> {
    try {
      const raw = await this.store.getItemAsync(SESSION_KEY);
      if (raw === null || raw === '') {
        return null;
      }
      const parsed: Object | null = JSON.parse(raw);
      if (parsed === null || parsed === undefined) {
        return null;
      }
      const record = parsed as RawStoredSession;
      const safeIssuer = normalizeCloudAuthIssuer(typeof record.issuer === 'string' ? record.issuer : undefined);
      if (safeIssuer === null || typeof record.refreshToken !== 'string' || record.refreshToken === '') {
        return null;
      }
      const out = new StoredCloudSession();
      out.issuer = safeIssuer;
      out.refreshToken = record.refreshToken;
      out.user = cloudUserFromRaw(record.user);
      out.updatedAt = typeof record.updatedAt === 'number' ? record.updatedAt : this.now();
      return out;
    } catch (error) {
      return null;
    }
  }

  async clearCloudSession(): Promise<void> {
    this.sessionGen += 1;
    this.cachedAccess = undefined;
    this.recentSuccess = undefined;
    await this.withSessionLock(async (): Promise<void> => {
      try {
        await this.store.deleteItemAsync(SESSION_KEY);
      } catch (error) {
        // Ignore.
      }
    });
    this.notifySession();
  }

  async loadPendingCloudSignIn(isWeb: boolean): Promise<PendingCloudSignIn | null> {
    const readGen = this.authGen;
    const pending = await this.loadPending(isWeb);
    if (pending === null) {
      return null;
    }
    const createdAt = typeof pending.createdAt === 'number' ? pending.createdAt : 0;
    if (this.now() - createdAt > PENDING_TTL_MS) {
      if (this.authGen === readGen) {
        await this.clearPending(isWeb);
      }
      return null;
    }
    const out = new PendingCloudSignIn();
    out.provider = pending.provider;
    out.issuer = pending.issuer;
    out.authUrl = typeof pending.authUrl === 'string' ? pending.authUrl : '';
    out.pendingOffer = typeof pending.pendingOffer === 'string' ? pending.pendingOffer : null;
    out.createdAt = createdAt;
    out.expiresAt = createdAt + PENDING_TTL_MS;
    return out;
  }

  async cancelCloudSignIn(isWeb: boolean): Promise<void> {
    this.authGen += 1;
    this.lastAuthError = null;
    this.recentSuccess = undefined;
    await this.clearPending(isWeb);
    this.notifyUi();
  }

  async beginCloudSignIn(options: BeginCloudSignInOptions): Promise<string> {
    const issuer = normalizeCloudAuthIssuer(
      options.issuer !== undefined && options.issuer !== '' ? options.issuer : DEFAULT_CLOUD_AUTH_ISSUER);
    if (issuer === null) {
      throw new Error('Auth server address must use https://');
    }
    this.authGen += 1;
    const myGen = this.authGen;
    this.lastAuthError = null;
    this.recentSuccess = undefined;
    const state = randomToken(24);
    const codeVerifier = randomToken(48);
    const codeChallenge = await pkceChallengeS256(codeVerifier, this.digestSha256);
    const redirectUri = options.isWeb
      ? (options.webRedirectUri !== undefined && options.webRedirectUri !== '' ? options.webRedirectUri : 'https://relay.dsbot.app/web/')
      : MOBILE_AUTH_REDIRECT_URI;

    const startUrl = url.URL.parseURL(`${issuer}/v1/oauth/${options.provider}/start`);
    startUrl.params.set('client_type', options.isWeb ? 'web' : 'mobile');
    startUrl.params.set('redirect_uri', redirectUri);
    startUrl.params.set('code_challenge', codeChallenge);
    startUrl.params.set('code_challenge_method', 'S256');
    startUrl.params.set('client_state', state);
    const authUrl = startUrl.toString();

    if (this.authGen !== myGen) {
      return authUrl;
    }
    const flow = new PendingAuthFlow();
    flow.provider = options.provider;
    flow.issuer = issuer;
    flow.state = state;
    flow.codeVerifier = codeVerifier;
    flow.redirectUri = redirectUri;
    flow.authUrl = authUrl;
    flow.pendingOffer = options.pendingOffer !== undefined ? options.pendingOffer : null;
    flow.createdAt = this.now();
    await this.savePending(flow, options.isWeb);
    if (this.authGen === myGen) {
      this.notifyUi();
    }
    return authUrl;
  }

  completeCloudSignIn(callback: MobileAuthCallback,
    options: CompleteCloudSignInOptions): Promise<CompleteCloudSignInResult> {
    const dedupKey = `${options.isWeb ? 'w' : 'n'}:${callback.state}:${callback.code ?? ''}:${callback.error ?? ''}`;
    const recent = this.recentSuccess;
    if (recent !== undefined && recent.key === dedupKey && this.now() - recent.at < RECENT_SUCCESS_TTL_MS) {
      const out = new CompleteCloudSignInResult();
      out.ok = true;
      out.session = recent.result.session;
      out.pendingOffer = null;
      return Promise.resolve(out);
    }
    const existing = this.inflightCompletions.get(dedupKey);
    if (existing !== undefined) {
      return existing;
    }
    const run = this.runCloudSignInCompletion(callback, options, dedupKey);
    this.inflightCompletions.set(dedupKey, run);
    const settled = run.then((value: CompleteCloudSignInResult): CompleteCloudSignInResult => {
      this.inflightCompletions.delete(dedupKey);
      return value;
    }, (failure: Error): CompleteCloudSignInResult => {
      this.inflightCompletions.delete(dedupKey);
      throw failure;
    });
    return settled;
  }

  async completeCloudSignInFromUrl(rawUrl: string,
    options?: CompleteCloudSignInOptions): Promise<CompleteCloudSignInResult> {
    const parsed = parseMobileAuthCallbackUrl(rawUrl);
    if (parsed === null) {
      const out = new CompleteCloudSignInResult();
      out.ok = false;
      out.error = 'That is not a DS Bot sign-in callback link.';
      out.pendingOffer = null;
      return out;
    }
    return this.completeCloudSignIn(parsed, options !== undefined ? options : new CompleteCloudSignInOptions());
  }

  async getCloudAccessToken(options: CloudAccessTokenOptions): Promise<string | undefined> {
    const fetchFn = options.fetchFn !== undefined ? options.fetchFn : this.defaultFetch;
    // 在读会话之前取代际，读取期间登出仍按旧会话计。
    const gen = this.sessionGen;
    const session = await this.loadCloudSession();
    if (session === null) {
      return undefined;
    }
    const expectedIssuer = options.issuer !== undefined ? options.issuer.replace(/\/+$/, '') : undefined;
    if (expectedIssuer !== undefined && session.issuer !== expectedIssuer) {
      return undefined;
    }
    if (options.forceRefresh !== true && this.cachedAccess !== undefined &&
      this.cachedAccess.issuer === session.issuer &&
      this.now() + TOKEN_REFRESH_MARGIN_MS < this.cachedAccess.expiresAt) {
      return this.cachedAccess.token;
    }
    if (this.refreshInFlight !== undefined) {
      return this.refreshInFlight;
    }
    const refresh = this.runAccessTokenRefresh(session, gen, fetchFn);
    this.refreshInFlight = refresh;
    return refresh;
  }

  async signOutCloudAuth(fetchFn?: CloudFetchFn): Promise<void> {
    const fetchCall = fetchFn !== undefined ? fetchFn : this.defaultFetch;
    this.authGen += 1;
    this.sessionGen += 1;
    this.lastAuthError = null;
    const session = await this.loadCloudSession();
    await this.clearCloudSession();
    if (session !== null) {
      const body: Record<string, Object> = { 'refresh_token': session.refreshToken };
      const request = new CloudFetchRequest();
      request.method = 'POST';
      request.headers = { 'content-type': 'application/json', 'accept': 'application/json' };
      request.body = JSON.stringify(body);
      try {
        await fetchJsonWithTimeout(fetchCall, `${session.issuer}/v1/logout`, request, this.tokenTimeoutMs);
      } catch (error) {
        // Ignore.
      }
    }
  }

  // ---------------------------------------------------------------- 内部

  private async withSessionLock<T>(fn: () => Promise<T>): Promise<T> {
    const prev = this.sessionLock;
    const release = new VoidDeferred();
    this.sessionLock = release.promise;
    await prev;
    try {
      return await fn();
    } finally {
      release.resolve();
    }
  }

  private notifyUi(): void {
    this.uiListeners.forEach((listener: CloudAuthListener) => {
      listener();
    });
  }

  private notifySession(): void {
    this.sessionListeners.forEach((listener: CloudAuthListener) => {
      listener();
    });
    this.notifyUi();
  }

  private async probeRelayAuthInfo(relayWsUrl: string,
    options: ResolveRelayTokenIssuerOptions): Promise<ProbeReply> {
    const fetchFn = options.fetchFn !== undefined ? options.fetchFn : this.defaultFetch;
    const infoUrl = relayAuthInfoUrl(relayWsUrl);
    if (infoUrl === null) {
      return new ProbeReply();
    }
    if (!options.bypassCache) {
      const cached = this.authInfoCache.get(infoUrl);
      if (cached !== undefined && this.now() - cached.at < AUTH_INFO_CACHE_MS) {
        const out = new ProbeReply();
        out.ok = cached.ok;
        out.info = cached.info;
        return out;
      }
    }
    const request = new CloudFetchRequest();
    request.headers = { 'accept': 'application/json' };
    if (options.signal !== undefined) {
      request.signal = options.signal;
    }
    try {
      const res = await fetchJsonWithTimeout(fetchFn, infoUrl, request, this.authInfoTimeoutMs);
      if (!res.ok || res.json === undefined) {
        if (res.status === 404 || res.status === 405) {
          const entry = new AuthInfoCacheEntry();
          entry.at = this.now();
          entry.ok = false;
          entry.info = new RelayAuthInfo();
          this.authInfoCache.set(infoUrl, entry);
        }
        return new ProbeReply();
      }
      const record = res.json as Record<string, Object>;
      const rawMode = record['authMode'];
      const mode = rawMode === 'required' || rawMode === 'optional' ? rawMode as string : 'off';
      const rawIssuer = record['authIssuer'];
      const safeIssuer = normalizeCloudAuthIssuer(typeof rawIssuer === 'string' ? rawIssuer : undefined);
      const info = new RelayAuthInfo();
      info.authMode = mode;
      if (safeIssuer !== null) {
        info.authIssuer = safeIssuer;
      }
      const entry = new AuthInfoCacheEntry();
      entry.at = this.now();
      entry.ok = true;
      entry.info = info;
      this.authInfoCache.set(infoUrl, entry);
      const out = new ProbeReply();
      out.ok = true;
      out.info = info;
      return out;
    } catch (error) {
      return new ProbeReply();
    }
  }

  private async fetchIssuerTrustedRelays(authIssuer: string,
    options: ResolveRelayTokenIssuerOptions): Promise<string[]> {
    const fetchFn = options.fetchFn !== undefined ? options.fetchFn : this.defaultFetch;
    if (!options.bypassCache) {
      const cached = this.trustedRelaysCache.get(authIssuer);
      if (cached !== undefined && this.now() - cached.at < AUTH_INFO_CACHE_MS) {
        return cached.relays;
      }
    }
    const request = new CloudFetchRequest();
    request.headers = { 'accept': 'application/json' };
    if (options.signal !== undefined) {
      request.signal = options.signal;
    }
    try {
      const res = await fetchJsonWithTimeout(fetchFn, `${authIssuer}/v1/providers`, request, this.authInfoTimeoutMs);
      if (!res.ok) {
        return [];
      }
      const relays: string[] = [];
      const json = res.json;
      if (json !== undefined) {
        const record = json as Record<string, Object>;
        const rawRelays = record['trustedRelays'];
        if (Array.isArray(rawRelays)) {
          const arr = rawRelays as Object[];
          for (let i = 0; i < arr.length; i += 1) {
            const entry = arr[i];
            if (typeof entry === 'string') {
              const normalized = normalizeCloudAuthIssuer(entry as string);
              if (normalized !== null) {
                relays.push(normalized);
              }
            }
          }
        }
      }
      const entry = new TrustedRelaysCacheEntry();
      entry.at = this.now();
      entry.relays = relays;
      this.trustedRelaysCache.set(authIssuer, entry);
      return relays;
    } catch (error) {
      return [];
    }
  }

  private async savePending(flow: PendingAuthFlow, isWeb: boolean): Promise<void> {
    const serialized = JSON.stringify(flow);
    await this.store.setItemAsync(PENDING_KEY, serialized);
  }

  private async loadPending(isWeb: boolean): Promise<PendingAuthFlow | null> {
    try {
      const raw = await this.store.getItemAsync(PENDING_KEY);
      if (raw === null || raw === '') {
        return null;
      }
      const parsed: Object | null = JSON.parse(raw);
      if (parsed === null || parsed === undefined) {
        return null;
      }
      const record = parsed as RawPendingFlow;
      if (typeof record.state !== 'string' || typeof record.codeVerifier !== 'string' ||
        typeof record.issuer !== 'string' || typeof record.redirectUri !== 'string') {
        return null;
      }
      const flow = new PendingAuthFlow();
      flow.provider = typeof record.provider === 'string' ? record.provider : '';
      flow.issuer = record.issuer;
      flow.state = record.state;
      flow.codeVerifier = record.codeVerifier;
      flow.redirectUri = record.redirectUri;
      if (typeof record.authUrl === 'string') {
        flow.authUrl = record.authUrl;
      }
      if (typeof record.pendingOffer === 'string') {
        flow.pendingOffer = record.pendingOffer;
      } else {
        flow.pendingOffer = null;
      }
      flow.createdAt = typeof record.createdAt === 'number' ? record.createdAt : 0;
      return flow;
    } catch (error) {
      return null;
    }
  }

  private async clearPending(isWeb: boolean): Promise<void> {
    try {
      await this.store.deleteItemAsync(PENDING_KEY);
    } catch (error) {
      // Ignore.
    }
  }

  private cancelledSignInResult(): CompleteCloudSignInResult {
    const out = new CompleteCloudSignInResult();
    out.ok = false;
    out.error = 'Sign-in was cancelled.';
    out.pendingOffer = null;
    return out;
  }

  private failSignIn(myGen: number, error: string, pendingOffer: string | null): CompleteCloudSignInResult {
    if (this.authGen === myGen) {
      this.lastAuthError = error;
      this.notifyUi();
    }
    const out = new CompleteCloudSignInResult();
    out.ok = false;
    out.error = error;
    out.pendingOffer = pendingOffer;
    return out;
  }

  private async clearPendingIfCurrent(myGen: number, isWeb: boolean): Promise<void> {
    if (this.authGen === myGen) {
      await this.clearPending(isWeb);
    }
  }

  /** `completeCloudSignIn` 的主体（RN run IIFE 的方法化移植）。 */
  private async runCloudSignInCompletion(callback: MobileAuthCallback, options: CompleteCloudSignInOptions,
    dedupKey: string): Promise<CompleteCloudSignInResult> {
    // 在任何 await 之前取 authGen：与 cancel/begin 竞争时，过期完成不得提交或覆盖状态。
    const myGen = this.authGen;
    const fetchFn = options.fetchFn !== undefined ? options.fetchFn : this.defaultFetch;

    const pending = await this.loadPending(options.isWeb);
    if (this.authGen !== myGen) {
      return this.cancelledSignInResult();
    }
    if (pending === null) {
      // 已登录设备收到无流程的重复/过期回调：不弹伪错误横幅（RN 同款防抖）。
      const existingSession = await this.loadCloudSession();
      if (existingSession !== null) {
        return this.cancelledSignInResult();
      }
      return this.failSignIn(myGen, 'Sign-in could not be verified. Please try again.', null);
    }
    if (this.now() - pending.createdAt > PENDING_TTL_MS) {
      await this.clearPendingIfCurrent(myGen, options.isWeb);
      return this.failSignIn(myGen, 'Sign-in expired. Please try again.',
        pending.pendingOffer !== undefined ? pending.pendingOffer : null);
    }
    // 先验 state 再清 pending：伪造/未请求的回调不能取消在途的合法流程。
    if (pending.state !== callback.state) {
      return this.failSignIn(myGen, 'Sign-in could not be verified. Please try again.', null);
    }

    const safeIssuer = normalizeCloudAuthIssuer(pending.issuer);
    const pendingOffer = pending.pendingOffer !== undefined ? pending.pendingOffer : null;
    if (safeIssuer === null) {
      await this.clearPendingIfCurrent(myGen, options.isWeb);
      return this.failSignIn(myGen, 'Auth server address must use https://', pendingOffer);
    }
    if (callback.error !== undefined && callback.error !== '') {
      await this.clearPendingIfCurrent(myGen, options.isWeb);
      const errorMessage = callback.error === 'access_denied'
        ? 'Sign-in was cancelled.'
        : callback.error === 'expired_state'
          ? 'Sign-in expired. Please try again.'
          : 'Sign-in failed. Please try again.';
      return this.failSignIn(myGen, errorMessage, pendingOffer);
    }
    if (callback.code === undefined || callback.code === '') {
      await this.clearPendingIfCurrent(myGen, options.isWeb);
      return this.failSignIn(myGen, 'Missing authorization code.', pendingOffer);
    }

    let res: JsonReply | undefined = undefined;
    try {
      const body: Record<string, Object> = {
        'grant_type': 'authorization_code',
        'code': callback.code,
        'redirect_uri': pending.redirectUri,
        'code_verifier': pending.codeVerifier,
        'device_label': options.isWeb ? 'Web remote' : 'Mobile app'
      };
      const request = new CloudFetchRequest();
      request.method = 'POST';
      request.headers = { 'content-type': 'application/json', 'accept': 'application/json' };
      request.body = JSON.stringify(body);
      res = await fetchJsonWithTimeout(fetchFn, `${safeIssuer}/v1/token`, request, this.tokenTimeoutMs);
    } catch (error) {
      if (this.authGen !== myGen) {
        return this.cancelledSignInResult();
      }
      // 瞬时网络错误保留 pending 流程，用户可重试。
      return this.failSignIn(myGen, 'Could not reach the sign-in server. Check your network and try again.', pendingOffer);
    }

    const json = res.json !== undefined ? res.json as RawTokenReply : undefined;
    if (this.authGen !== myGen) {
      if (res.ok && json !== undefined && typeof json.refresh_token === 'string') {
        this.revokeDiscardedRefreshToken(fetchFn, safeIssuer, json.refresh_token);
      }
      return this.cancelledSignInResult();
    }
    if (!res.ok) {
      if (res.status >= 500 || res.status === 429) {
        return this.failSignIn(myGen, 'Could not reach the sign-in server. Check your network and try again.', pendingOffer);
      }
      await this.clearPendingIfCurrent(myGen, options.isWeb);
      return this.failSignIn(myGen, 'Could not finish signing in. Please try again.', pendingOffer);
    }
    if (json === undefined || typeof json.access_token !== 'string' || typeof json.refresh_token !== 'string') {
      await this.clearPendingIfCurrent(myGen, options.isWeb);
      return this.failSignIn(myGen, 'Could not finish signing in. Please try again.', pendingOffer);
    }

    const accessToken: string = json.access_token;
    const refreshToken: string = json.refresh_token;
    const ttlSec = json.expires_in !== undefined && typeof json.expires_in === 'number' &&
      Number.isFinite(json.expires_in) ? json.expires_in : 900;
    const session = new StoredCloudSession();
    session.issuer = pending.issuer;
    session.refreshToken = refreshToken;
    session.user = cloudUserFromRaw(json.user);
    session.updatedAt = this.now();
    const success = new CompleteCloudSignInResult();
    success.ok = true;
    success.session = session;
    success.pendingOffer = pendingOffer;
    let commitState: string = 'cancelled';
    try {
      commitState = await this.withSessionLock<string>(async (): Promise<string> => {
        if (this.authGen !== myGen) {
          return 'cancelled';
        }
        let previousRaw: string | null = null;
        try {
          previousRaw = await this.store.getItemAsync(SESSION_KEY);
        } catch (readError) {
          previousRaw = null;
        }
        if (this.authGen !== myGen) {
          return 'cancelled';
        }
        // 先落盘再改内存代际：存储失败不产生半写状态。
        await this.store.setItemAsync(SESSION_KEY, JSON.stringify(session));
        if (this.authGen !== myGen) {
          try {
            if (previousRaw !== null) {
              await this.store.setItemAsync(SESSION_KEY, previousRaw);
            } else {
              await this.store.deleteItemAsync(SESSION_KEY);
            }
          } catch (restoreError) {
            // 恢复失败按 RN 同样吞掉（.catch(() => {})）。
          }
          return 'cancelled';
        }
        this.sessionGen += 1;
        const access = new CachedAccess();
        access.issuer = pending.issuer;
        access.token = accessToken;
        access.expiresAt = this.now() + ttlSec * 1000;
        this.cachedAccess = access;
        await this.clearPending(options.isWeb);
        this.lastAuthError = null;
        const recent = new RecentSuccess();
        recent.key = dedupKey;
        recent.result = success;
        recent.at = this.now();
        this.recentSuccess = recent;
        return 'committed';
      });
    } catch (commitError) {
      this.revokeDiscardedRefreshToken(fetchFn, safeIssuer, refreshToken);
      return this.failSignIn(myGen, 'Could not finish signing in. Please try again.', pendingOffer);
    }
    if (commitState !== 'committed') {
      this.revokeDiscardedRefreshToken(fetchFn, safeIssuer, refreshToken);
      return this.cancelledSignInResult();
    }
    this.notifySession();
    return success;
  }

  private revokeDiscardedRefreshToken(fetchFn: CloudFetchFn, issuer: string, refreshToken: string): void {
    const body: Record<string, Object> = { 'refresh_token': refreshToken };
    const request = new CloudFetchRequest();
    request.method = 'POST';
    request.headers = { 'content-type': 'application/json', 'accept': 'application/json' };
    request.body = JSON.stringify(body);
    fetchJsonWithTimeout(fetchFn, `${issuer}/v1/logout`, request, this.tokenTimeoutMs)
      .then((): void => {
      }, (): void => {
      });
  }

  /** 访问令牌刷新主体（RN `refreshInFlight` IIFE 的方法化移植）。
   * 静默轮换不触发 session 监听（不拆在途链路）；400/401 清会话并通知。 */
  private runAccessTokenRefresh(session: StoredCloudSession, gen: number,
    fetchFn: CloudFetchFn): Promise<string | undefined> {
    const run = (async (): Promise<string | undefined> => {
      const body: Record<string, Object> = { 'grant_type': 'refresh_token', 'refresh_token': session.refreshToken };
      const request = new CloudFetchRequest();
      request.method = 'POST';
      request.headers = { 'content-type': 'application/json', 'accept': 'application/json' };
      request.body = JSON.stringify(body);
      const res = await fetchJsonWithTimeout(fetchFn, `${session.issuer}/v1/token`, request, this.tokenTimeoutMs);
      const json = res.json !== undefined ? res.json as RawTokenReply : undefined;
      if (gen !== this.sessionGen) {
        return undefined;
      }
      if (!res.ok) {
        if (res.status === 400 || res.status === 401) {
          const cleared = await this.withSessionLock<boolean>(async (): Promise<boolean> => {
            if (gen !== this.sessionGen) {
              return false;
            }
            this.sessionGen += 1;
            this.cachedAccess = undefined;
            this.recentSuccess = undefined;
            try {
              await this.store.deleteItemAsync(SESSION_KEY);
            } catch (error) {
              // Ignore.
            }
            return true;
          });
          if (cleared) {
            this.notifySession();
          }
        }
        return undefined;
      }
      if (json === undefined || typeof json.access_token !== 'string' || typeof json.refresh_token !== 'string') {
        return undefined;
      }
      // 窄化结果提为常量：闭包内不再享受外层 typeof 收窄。
      const accessToken: string = json.access_token;
      const refreshToken: string = json.refresh_token;
      const ttlSec = json.expires_in !== undefined && typeof json.expires_in === 'number' &&
        Number.isFinite(json.expires_in) ? json.expires_in : 900;
      // 轮换 refresh token 不改登录会话：通知 session 监听会拆掉在途 relay 链路（RN 注释同义）。
      const saved = await this.withSessionLock<boolean>(async (): Promise<boolean> => {
        if (gen !== this.sessionGen) {
          return false;
        }
        const nextSession = new StoredCloudSession();
        nextSession.issuer = session.issuer;
        nextSession.refreshToken = refreshToken;
        const rotatedUser = cloudUserFromRaw(json.user);
        nextSession.user = rotatedUser !== null ? rotatedUser : session.user;
        nextSession.updatedAt = this.now();
        await this.store.setItemAsync(SESSION_KEY, JSON.stringify(nextSession));
        if (gen !== this.sessionGen) {
          return false;
        }
        const access = new CachedAccess();
        access.issuer = session.issuer;
        access.token = accessToken;
        access.expiresAt = this.now() + ttlSec * 1000;
        this.cachedAccess = access;
        return true;
      });
      if (!saved || gen !== this.sessionGen) {
        return undefined;
      }
      return accessToken;
    })();
    const settled = run.then((value: string | undefined): string | undefined => {
      this.refreshInFlight = undefined;
      return value;
    }, (failure: Object): string | undefined => {
      this.refreshInFlight = undefined;
      return undefined;
    });
    return settled;
  }
}

function fallbackProviders(): CloudAuthProviderEntry[] {
  const out: CloudAuthProviderEntry[] = [];
  for (let i = 0; i < CLOUD_AUTH_PROVIDERS.length; i += 1) {
    const id = CLOUD_AUTH_PROVIDERS[i];
    const entry = new CloudAuthProviderEntry();
    entry.id = id;
    entry.label = id === 'github' ? 'GitHub' : id === 'zhihu' ? 'Zhihu' : 'Google';
    out.push(entry);
  }
  return out;
}

// ---------------------------------------------------------------- 默认客户端（RN cloud-auth.ts）

/** SecureStore（Asset Store + preferences 回退）适配 RN `KeyValueStore`。 */
class SecureStoreKeyValueStore implements KeyValueStore {
  async getItemAsync(key: string): Promise<string | null> {
    const value = await SecureStore.getSecret(key);
    return value !== undefined ? value : null;
  }

  async setItemAsync(key: string, value: string): Promise<void> {
    await SecureStore.putSecret(key, value);
  }

  async deleteItemAsync(key: string): Promise<void> {
    await SecureStore.deleteSecret(key);
  }
}

let defaultCloudAuthClient: CloudAuthClient | undefined = undefined;

function cloudAuthClient(): CloudAuthClient {
  const existing = defaultCloudAuthClient;
  if (existing !== undefined) {
    return existing;
  }
  const deps = new CloudAuthClientDeps();
  deps.store = new SecureStoreKeyValueStore();
  deps.fetchFn = httpFetch;
  const client = new CloudAuthClient(deps);
  defaultCloudAuthClient = client;
  return client;
}

// 模块级 API（RN `cloud-auth.ts` 的默认客户端解构导出；`getCloudAccessToken` 保持
// `(issuer, forceRefresh)` 旧签名供 `Connection.ets` 使用，语义同 RN options 形态）。

export function onCloudAuthChange(listener: CloudAuthListener): UnsubscribeFn {
  return cloudAuthClient().onCloudAuthChange(listener);
}

export function onCloudAuthUiChange(listener: CloudAuthListener): UnsubscribeFn {
  return cloudAuthClient().onCloudAuthUiChange(listener);
}

export function getLastCloudAuthError(): string | null {
  return cloudAuthClient().getLastCloudAuthError();
}

export function clearCloudAuthError(): void {
  cloudAuthClient().clearCloudAuthError();
}

export function invalidateRelayAuthInfo(relayWsUrl: string): void {
  cloudAuthClient().invalidateRelayAuthInfo(relayWsUrl);
}

export async function fetchRelayAuthInfo(relayWsUrl: string): Promise<RelayAuthInfo> {
  return cloudAuthClient().fetchRelayAuthInfo(relayWsUrl);
}

export async function resolveRelayTokenIssuer(relayWsUrl: string,
  options?: ResolveRelayTokenIssuerOptions): Promise<string | null> {
  return cloudAuthClient().resolveRelayTokenIssuer(relayWsUrl, options);
}

export async function fetchCloudAuthProviders(rawIssuer?: string): Promise<CloudAuthProvidersResult> {
  return cloudAuthClient().fetchCloudAuthProviders(rawIssuer);
}

export async function loadCloudSession(): Promise<StoredCloudSession | null> {
  return cloudAuthClient().loadCloudSession();
}

export async function clearCloudSession(): Promise<void> {
  await cloudAuthClient().clearCloudSession();
}

export async function loadPendingCloudSignIn(isWeb: boolean): Promise<PendingCloudSignIn | null> {
  return cloudAuthClient().loadPendingCloudSignIn(isWeb);
}

export async function cancelCloudSignIn(isWeb: boolean): Promise<void> {
  await cloudAuthClient().cancelCloudSignIn(isWeb);
}

export async function beginCloudSignIn(options: BeginCloudSignInOptions): Promise<string> {
  return cloudAuthClient().beginCloudSignIn(options);
}

export async function completeCloudSignIn(callback: MobileAuthCallback,
  options: CompleteCloudSignInOptions): Promise<CompleteCloudSignInResult> {
  return cloudAuthClient().completeCloudSignIn(callback, options);
}

export async function completeCloudSignInFromUrl(rawUrl: string): Promise<CompleteCloudSignInResult> {
  return cloudAuthClient().completeCloudSignInFromUrl(rawUrl);
}

export async function getCloudAccessToken(issuer: string, forceRefresh: boolean): Promise<string | undefined> {
  const options = new CloudAccessTokenOptions();
  options.issuer = issuer;
  options.forceRefresh = forceRefresh;
  return cloudAuthClient().getCloudAccessToken(options);
}

export async function signOutCloudAuth(): Promise<void> {
  await cloudAuthClient().signOutCloudAuth();
}
