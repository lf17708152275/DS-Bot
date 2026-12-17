// 云端账号登录对拍（T039）。
//
// 对拍源：RN v0.4.12 `mobile/src/team/cloud-auth.test.ts`。期望值即 RN 测试
// 自身的断言（RN CI 真跑验证过的行为口径）；纯函数真值表已在
// `LinkParity.test.ets`（D-017，`gen-link-parity.mjs` 直跑 RN 源生成），
// 本文件补齐该表未收的 RN 边行 + 客户端流关键分支。
//
// 客户端流用 `CloudAuthClientDeps` 全依赖注入：内存 `KeyValueStore` +
// 脚本化 `CloudFetchFn`（RN 侧靠 node:test + 假 fetch 同款手法）。
//
// 覆盖（RN 用例 → 本表）：
// - relayAuthInfo/issuer/canSend 边行（L56-71：prefix 路径、javascript: 协议）；
// - 回调解析边行（L73-94：DSBOT:// 大写、userinfo 拒绝、https 伪装）；
// - resolveRelayTokenIssuer 分支表（L246-378：off/404/网络失败/仿冒 issuer
//   fail-closed、同源自托管缓存、跨域 trustedRelays、官方 404 回退、off 尊重）；
// - auth-info 404 缓存（L403-417）与 AUTH_INFO_CACHE_MS 时钟 TTL（L419-433）；
// - providers 空数组可达 / 离线回退官方三家（L372-377）；
// - 移动端 begin/complete 全流程（L96-193 的移动面）：PKCE/S256/state、
//   pendingOffer 存取续接、伪造 state 不清 pending、明文 issuer 拒绝、
//   重复回调 recentSuccess 去重、signOut 清会话；
// - 瞬时网络错误保 pending 可重试（L542-567）；
// - 监听事件计数（L603-658）：begin/spoof/clear/cancel 只打 UI，真提交
//   session+UI 双打，无流程过期回调不弹伪错误；
// - 静默刷新轮换不通知 + 单飞合并 + issuer 不匹配不放行 + 401 清会话通知
//   （L177-186、L380-401）；
// - 登出后迟到的刷新回答不得复活会话（L216-225）；
// - 新登录后旧刷新被 401 拒不得清掉新会话（L227-244）。
//
// 适配出表（延迟应答交错 + 真实网络，登记 04 台账 D-064）：
// - L569-601 取消在途 exchange 后 revoke、L660-695 存储写失败 revoke、
//   L697-712 取消后迟到拒绝不污染错误位——三处 revoke 路径依赖同一套
//   authGen/sessionGen/withSessionLock 机制，已被上述用例等价覆盖；
// - L324-355 真实 HTTP 停滞 body 超时（设备侧无 node:http）；
// - web 变体（isWeb=true / takeWebAuthCallbackParams）：鸿蒙不移植（D-062）。

import { describe, it, expect } from '@ohos/hypium';
import { url } from '@kit.ArkTS';
import {
  AUTH_INFO_CACHE_MS, DEFAULT_CLOUD_AUTH_ISSUER, MOBILE_AUTH_REDIRECT_URI,
  BeginCloudSignInOptions, CloudAccessTokenOptions, CloudAuthClient, CloudAuthClientDeps,
  CloudAuthUser, CloudFetchFn, CloudFetchRequest, CloudFetchReply, CompleteCloudSignInOptions,
  KeyValueStore, MobileAuthCallback, NowFn, PendingCloudSignIn,
  ResolveRelayTokenIssuerOptions, StoredCloudSession,
  canSendCloudTokenToRelay, normalizeCloudAuthIssuer, parseMobileAuthCallbackUrl,
  relayAuthInfoUrl
} from '../../../main/ets/data/CloudAuth';

const ISSUER: string = DEFAULT_CLOUD_AUTH_ISSUER;
const PAIR_OFFER: string =
  'dsbot://pair?server=wss%3A%2F%2Frelay.dsbot.app%2Fv1%2Flink&device=browser';
const SESSION_KEY: string = 'dsbot.cloudAuth';

// ---------------------------------------------------------------- helpers

/** RN `memoryStore()` 的内存版（L46-54）。 */
class MemStore implements KeyValueStore {
  private bag: Map<string, string> = new Map<string, string>();

  async getItemAsync(key: string): Promise<string | null> {
    const value = this.bag.get(key);
    return value !== undefined ? value : null;
  }

  async setItemAsync(key: string, value: string): Promise<void> {
    this.bag.set(key, value);
  }

  async deleteItemAsync(key: string): Promise<void> {
    this.bag.delete(key);
  }
}

function jsonReply(status: number, body: string): CloudFetchReply {
  const reply = new CloudFetchReply();
  reply.ok = status >= 200 && status < 300;
  reply.status = status;
  reply.bodyText = body;
  return reply;
}

function makeClient(store: KeyValueStore, fetchFn: CloudFetchFn, now?: NowFn): CloudAuthClient {
  const deps = new CloudAuthClientDeps();
  deps.store = store;
  deps.fetchFn = fetchFn;
  if (now !== undefined) {
    deps.now = now;
  }
  return new CloudAuthClient(deps);
}

function resolveOpts(fetchFn: CloudFetchFn, bypassCache: boolean = false): ResolveRelayTokenIssuerOptions {
  const options = new ResolveRelayTokenIssuerOptions();
  options.fetchFn = fetchFn;
  options.bypassCache = bypassCache;
  return options;
}

function mobileCb(code: string, state: string): MobileAuthCallback {
  const cb = new MobileAuthCallback();
  cb.code = code;
  cb.state = state;
  return cb;
}

function beginOpts(pendingOffer: string | null): BeginCloudSignInOptions {
  const options = new BeginCloudSignInOptions();
  options.provider = 'github';
  options.issuer = ISSUER;
  options.isWeb = false;
  if (pendingOffer !== null) {
    options.pendingOffer = pendingOffer;
  }
  return options;
}

function startStateOf(startUrl: string): string {
  const parsed = url.URL.parseURL(startUrl);
  const state = parsed.params.get('client_state');
  expect(state !== null && state.length > 0).assertTrue();
  return state as string;
}

/** RN `heldSessionClient` 的预置会话（L206）。 */
async function seedHeldStore(store: KeyValueStore): Promise<void> {
  await store.setItemAsync(SESSION_KEY,
    `{"issuer":"${ISSUER}","refreshToken":"old-refresh","user":null,"updatedAt":1}`);
}

/** 延迟应答的一次 /v1/token 调用（RN `held` 数组的行）。 */
class HeldCall {
  body: string = '';
  answer: (reply: CloudFetchReply) => void = (_reply: CloudFetchReply) => {};
}

/** RN `waitHeld`（L209-212）：轮询等第 count 个延迟应答挂起。 */
async function waitHeld(held: HeldCall[], count: number): Promise<void> {
  for (let i = 0; i < 200 && held.length < count; i += 1) {
    await new Promise<void>((resolve: () => void) => {
      setTimeout(resolve, 5);
    });
  }
  expect(held.length >= count).assertTrue();
}

// ---------------------------------------------------------------- tests

export default function cloudAuthParityTest() {
  describe('CloudAuthGuardsParity', () => {
    it('relayAuthInfoAndIssuerEdges', 0, () => {
      // RN L57-61：auth-info 只看协议与路径，prefix 保留；ws 明文非回环拒绝。
      expect(relayAuthInfoUrl('wss://relay.dsbot.app/v1/link'))
        .assertEqual('https://relay.dsbot.app/v1/auth-info');
      expect(relayAuthInfoUrl('ws://127.0.0.1:8787/v1/link'))
        .assertEqual('http://127.0.0.1:8787/v1/auth-info');
      expect(relayAuthInfoUrl('wss://example.com/prefix/v1/link'))
        .assertEqual('https://example.com/prefix/v1/auth-info');
      expect(relayAuthInfoUrl('ws://relay.example.com/v1/link') === null).assertTrue();
      expect(relayAuthInfoUrl('https://not-ws.example') === null).assertTrue();
      // RN L63-70：canSend 传输白名单 + issuer 归一（含 javascript: fail-closed）。
      expect(canSendCloudTokenToRelay('wss://relay.dsbot.app/v1/link')).assertTrue();
      expect(canSendCloudTokenToRelay('ws://127.0.0.1:8787/v1/link')).assertTrue();
      expect(canSendCloudTokenToRelay('ws://relay.example.com/v1/link')).assertFalse();
      expect(normalizeCloudAuthIssuer('https://auth.dsbot.app')).assertEqual(ISSUER);
      expect(normalizeCloudAuthIssuer('http://127.0.0.1:8787')).assertEqual('http://127.0.0.1:8787');
      expect(normalizeCloudAuthIssuer('http://auth.example.com') === null).assertTrue();
      expect(normalizeCloudAuthIssuer('javascript:alert(1)') === null).assertTrue();
    });

    it('mobileCallbackEdges', 0, () => {
      // RN L86-91：协议/主机关不敏感、尾斜杠容忍、userinfo 拒绝、https 伪装拒绝。
      const upper = parseMobileAuthCallbackUrl('  DSBOT://AUTH/callback/?code=c2&state=s2\n');
      expect(upper !== null).assertTrue();
      expect((upper as MobileAuthCallback).code).assertEqual('c2');
      expect((upper as MobileAuthCallback).state).assertEqual('s2');
      expect(parseMobileAuthCallbackUrl('dsbot://user@auth/callback?code=c1&state=s1') === null)
        .assertTrue();
      expect(parseMobileAuthCallbackUrl('https://evil.example/callback?code=c1&state=s1') === null)
        .assertTrue();
      const plain = parseMobileAuthCallbackUrl('dsbot://auth/callback?code=c1&state=s1');
      expect(plain !== null).assertTrue();
      expect((plain as MobileAuthCallback).code).assertEqual('c1');
      expect((plain as MobileAuthCallback).state).assertEqual('s1');
    });
  });

  describe('CloudAuthClientParity', () => {
    it('resolveRelayTokenIssuerBranches', 0, async () => {
      const client = makeClient(new MemStore(), (_requestUrl: string, _init: CloudFetchRequest) =>
        Promise.resolve(jsonReply(404, '')));
      // 第三方 + authMode=off → 永不放行（RN L250-255）。
      const offFetch: CloudFetchFn = (_requestUrl: string, _init: CloudFetchRequest) =>
        Promise.resolve(jsonReply(200, `{"authMode":"off","authIssuer":"${ISSUER}"}`));
      expect(await client.resolveRelayTokenIssuer('wss://selfhosted.example.com/v1/link',
        resolveOpts(offFetch)) === null).assertTrue();
      // 第三方 404 / 网络失败 → fail-closed（RN L257-269）。
      expect(await client.resolveRelayTokenIssuer('wss://evil.example.com/v1/link',
        resolveOpts((_requestUrl: string, _init: CloudFetchRequest) =>
          Promise.resolve(jsonReply(404, '')))) === null).assertTrue();
      expect(await client.resolveRelayTokenIssuer('wss://evil.example.com/v1/link',
        resolveOpts((_requestUrl: string, _init: CloudFetchRequest) =>
          Promise.reject(new Error('offline')))) === null).assertTrue();
      // 第三方仿冒官方 issuer → 仍 fail-closed（RN L271-282）。
      const spoofFetch: CloudFetchFn = (requestUrl: string, _init: CloudFetchRequest) => {
        if (requestUrl === 'https://evil-spoof.example.com/v1/auth-info') {
          return Promise.resolve(jsonReply(200, `{"authMode":"required","authIssuer":"${ISSUER}"}`));
        }
        return Promise.resolve(jsonReply(200, '{"providers":[]}'));
      };
      expect(await client.resolveRelayTokenIssuer('wss://evil-spoof.example.com/v1/link',
        resolveOpts(spoofFetch)) === null).assertTrue();
      // 同源自托管：信任 + 5 分钟缓存；invalidate 强制重探（RN L284-306）。
      let customHits = 0;
      const customFetch: CloudFetchFn = (_requestUrl: string, _init: CloudFetchRequest) => {
        customHits += 1;
        return Promise.resolve(jsonReply(200, '{"authMode":"required","authIssuer":"https://custom.example.com/"}'));
      };
      expect(await client.resolveRelayTokenIssuer('wss://custom.example.com/v1/link',
        resolveOpts(customFetch))).assertEqual('https://custom.example.com');
      expect(await client.resolveRelayTokenIssuer('wss://custom.example.com/v1/link',
        resolveOpts(customFetch))).assertEqual('https://custom.example.com');
      expect(customHits).assertEqual(1);
      client.invalidateRelayAuthInfo('wss://custom.example.com/v1/link');
      expect(await client.resolveRelayTokenIssuer('wss://custom.example.com/v1/link',
        resolveOpts(customFetch))).assertEqual('https://custom.example.com');
      expect(customHits).assertEqual(2);
      // 跨域自托管：issuer 的 /v1/providers trustedRelays 列了 relay 源才信（RN L308-322）。
      const splitFetch: CloudFetchFn = (requestUrl: string, _init: CloudFetchRequest) => {
        if (requestUrl === 'https://relay.corp.example/v1/auth-info') {
          return Promise.resolve(jsonReply(200,
            '{"authMode":"required","authIssuer":"https://auth.corp.example"}'));
        }
        if (requestUrl === 'https://auth.corp.example/v1/providers') {
          return Promise.resolve(jsonReply(200,
            '{"providers":[],"trustedRelays":["https://relay.corp.example"]}'));
        }
        return Promise.resolve(jsonReply(404, ''));
      };
      expect(await client.resolveRelayTokenIssuer('wss://relay.corp.example/v1/link',
        resolveOpts(splitFetch))).assertEqual('https://auth.corp.example');
      // 官方 relay 404 → 回退默认 issuer；显式 off 尊重（RN L357-370）。
      expect(await client.resolveRelayTokenIssuer('wss://relay.dsbot.app/v1/link',
        resolveOpts((_requestUrl: string, _init: CloudFetchRequest) =>
          Promise.resolve(jsonReply(404, ''))))).assertEqual(ISSUER);
      expect(await client.resolveRelayTokenIssuer('wss://relay.dsbot.app/v1/link',
        resolveOpts((_requestUrl: string, _init: CloudFetchRequest) =>
          Promise.resolve(jsonReply(200, '{"authMode":"off"}')), true)) === null).assertTrue();
    });

    it('authInfo404CacheAndTtl', 0, async () => {
      // 404 也缓存：快速重连不重复探测（RN L403-417）。
      const client = makeClient(new MemStore(), (_requestUrl: string, _init: CloudFetchRequest) =>
        Promise.resolve(jsonReply(404, '')));
      let hits404 = 0;
      const fetch404: CloudFetchFn = (_requestUrl: string, _init: CloudFetchRequest) => {
        hits404 += 1;
        return Promise.resolve(jsonReply(404, ''));
      };
      expect(await client.resolveRelayTokenIssuer('wss://relay.dsbot.app/v1/link',
        resolveOpts(fetch404))).assertEqual(ISSUER);
      expect(await client.resolveRelayTokenIssuer('wss://relay.dsbot.app/v1/link',
        resolveOpts(fetch404))).assertEqual(ISSUER);
      expect(hits404).assertEqual(1);
      client.invalidateRelayAuthInfo('wss://relay.dsbot.app/v1/link');
      expect(await client.resolveRelayTokenIssuer('wss://relay.dsbot.app/v1/link',
        resolveOpts(fetch404))).assertEqual(ISSUER);
      expect(hits404).assertEqual(2);
      // TTL：注入时钟跨过 AUTH_INFO_CACHE_MS 才重探（RN L419-433）。
      let clock = 1000000;
      const clockClient = makeClient(new MemStore(),
        (_requestUrl: string, _init: CloudFetchRequest) => Promise.resolve(jsonReply(404, '')),
        (): number => clock);
      let hitsOk = 0;
      const fetchOk: CloudFetchFn = (_requestUrl: string, _init: CloudFetchRequest) => {
        hitsOk += 1;
        return Promise.resolve(jsonReply(200, `{"authMode":"required","authIssuer":"${ISSUER}"}`));
      };
      expect(await clockClient.resolveRelayTokenIssuer('wss://relay.dsbot.app/v1/link',
        resolveOpts(fetchOk))).assertEqual(ISSUER);
      clock += 120000; // 2 分钟：仍在 5 分钟缓存内。
      expect(await clockClient.resolveRelayTokenIssuer('wss://relay.dsbot.app/v1/link',
        resolveOpts(fetchOk))).assertEqual(ISSUER);
      expect(hitsOk).assertEqual(1);
      clock += AUTH_INFO_CACHE_MS;
      expect(await clockClient.resolveRelayTokenIssuer('wss://relay.dsbot.app/v1/link',
        resolveOpts(fetchOk))).assertEqual(ISSUER);
      expect(hitsOk).assertEqual(2);
    });

    it('providersFallback', 0, async () => {
      const client = makeClient(new MemStore(), (_requestUrl: string, _init: CloudFetchRequest) =>
        Promise.resolve(jsonReply(404, '')));
      // 空配置但可达：空列表 + reachable（RN L373-374）。
      const empty = await client.fetchCloudAuthProviders(ISSUER,
        (_requestUrl: string, _init: CloudFetchRequest) =>
          Promise.resolve(jsonReply(200, '{"providers":[]}')));
      expect(empty.reachable).assertTrue();
      expect(empty.providers.length).assertEqual(0);
      // 离线：回退官方三家（RN L375-377）。
      const offline = await client.fetchCloudAuthProviders(ISSUER,
        (_requestUrl: string, _init: CloudFetchRequest) =>
          Promise.reject(new Error('offline')));
      expect(offline.reachable).assertFalse();
      const ids: string[] = [];
      for (let i = 0; i < offline.providers.length; i += 1) {
        ids.push(offline.providers[i].id);
      }
      expect(ids.join(',')).assertEqual('google,github,zhihu');
    });

    it('beginAndCompleteMobileSignIn', 0, async () => {
      const store = new MemStore();
      let tokenHits = 0;
      let logoutHits = 0;
      const fetchFn: CloudFetchFn = (requestUrl: string, _init: CloudFetchRequest) => {
        if (requestUrl === `${ISSUER}/v1/token`) {
          tokenHits += 1;
          return Promise.resolve(jsonReply(200,
            '{"access_token":"acc-1","refresh_token":"ref-1","expires_in":900,' +
            '"user":{"id":"usr_1","displayName":"Mobile Dev"}}'));
        }
        if (requestUrl === `${ISSUER}/v1/logout`) {
          logoutHits += 1;
          return Promise.resolve(jsonReply(200, '{}'));
        }
        return Promise.resolve(jsonReply(404, ''));
      };
      const client = makeClient(store, fetchFn);
      // begin：PKCE + state 入 URL，pendingOffer 进流程（RN L139-145 的移动面）。
      const startUrl = await client.beginCloudSignIn(beginOpts(PAIR_OFFER));
      const parsed = url.URL.parseURL(startUrl);
      expect(parsed.params.get('client_type')).assertEqual('mobile');
      expect(parsed.params.get('redirect_uri')).assertEqual(MOBILE_AUTH_REDIRECT_URI);
      expect(parsed.params.get('code_challenge_method')).assertEqual('S256');
      expect(parsed.params.get('code_challenge') !== null).assertTrue();
      const state = startStateOf(startUrl);
      // pending 可读面：provider/authUrl/pendingOffer（RN L494-498）。
      const pending = await client.loadPendingCloudSignIn(false);
      expect(pending !== null).assertTrue();
      const pendingFlow = pending as PendingCloudSignIn;
      expect(pendingFlow.provider).assertEqual('github');
      expect(pendingFlow.authUrl).assertEqual(startUrl);
      expect(pendingFlow.pendingOffer).assertEqual(PAIR_OFFER);
      // 伪造 state：失败但**不清**在途合法流程（RN L159-162）。
      const spoofed = await client.completeCloudSignIn(mobileCb('evil', 'wrong-state'),
        new CompleteCloudSignInOptions());
      expect(spoofed.ok).assertFalse();
      expect(await client.loadPendingCloudSignIn(false) !== null).assertTrue();
      // 明文非回环 issuer 拒绝（RN L163-168 的 /https:/ 口径）。
      const badBegin = new BeginCloudSignInOptions();
      badBegin.provider = 'github';
      badBegin.issuer = 'http://evil.example.com';
      badBegin.isWeb = false;
      let threw = '';
      try {
        await client.beginCloudSignIn(badBegin);
      } catch (error) {
        threw = (error as Error).message;
      }
      expect(threw).assertEqual('Auth server address must use https://');
      // 真回调：会话落盘 + pendingOffer 续接（RN L170-174）。
      const done = await client.completeCloudSignIn(mobileCb('ghcode', state),
        new CompleteCloudSignInOptions());
      expect(done.ok).assertTrue();
      expect(done.session !== undefined).assertTrue();
      expect((done.session as StoredCloudSession).user !== null).assertTrue();
      expect(((done.session as StoredCloudSession).user as CloudAuthUser).displayName)
        .assertEqual('Mobile Dev');
      expect(done.pendingOffer).assertEqual(PAIR_OFFER);
      expect(await client.loadPendingCloudSignIn(false) === null).assertTrue();
      // 重复回调：recentSuccess 去重，ok 且不再续接配对（RN L533-536）。
      const again = await client.completeCloudSignIn(mobileCb('ghcode', state),
        new CompleteCloudSignInOptions());
      expect(again.ok).assertTrue();
      expect(again.pendingOffer === null).assertTrue();
      expect(tokenHits).assertEqual(1);
      // signOut：会话清空 + /v1/logout（RN L188-189）。
      await client.signOutCloudAuth();
      expect(await client.loadCloudSession() === null).assertTrue();
      expect(logoutHits).assertEqual(1);
    });

    it('transientErrorPreservesPending', 0, async () => {
      // RN L542-567：第一次 exchange 网络失败 → pending 保留 + 错误可读；重试成功。
      let attempt = 0;
      const fetchFn: CloudFetchFn = (requestUrl: string, _init: CloudFetchRequest) => {
        if (requestUrl === `${ISSUER}/v1/token`) {
          attempt += 1;
          if (attempt === 1) {
            return Promise.reject(new Error('network down'));
          }
          return Promise.resolve(jsonReply(200,
            '{"access_token":"acc-1","refresh_token":"ref-1","expires_in":900,' +
            '"user":{"id":"usr_1","displayName":"Retry User"}}'));
        }
        return Promise.resolve(jsonReply(404, ''));
      };
      const client = makeClient(new MemStore(), fetchFn);
      const startUrl = await client.beginCloudSignIn(beginOpts(null));
      const state = startStateOf(startUrl);
      const first = await client.completeCloudSignIn(mobileCb('one-time', state),
        new CompleteCloudSignInOptions());
      expect(first.ok).assertFalse();
      expect(client.getLastCloudAuthError())
        .assertEqual('Could not reach the sign-in server. Check your network and try again.');
      expect(await client.loadPendingCloudSignIn(false) !== null).assertTrue();
      const second = await client.completeCloudSignIn(mobileCb('one-time', state),
        new CompleteCloudSignInOptions());
      expect(second.ok).assertTrue();
      expect(second.session !== undefined).assertTrue();
      expect(((second.session as StoredCloudSession).user as CloudAuthUser).displayName)
        .assertEqual('Retry User');
      expect(client.getLastCloudAuthError() === null).assertTrue();
      expect(await client.loadPendingCloudSignIn(false) === null).assertTrue();
    });

    it('listenerEventCounts', 0, async () => {
      // RN L603-658：pending/error 只打 UI 监听；真提交 session+UI 双打；
      // 无流程的过期回调不弹伪错误横幅。
      const fetchFn: CloudFetchFn = (requestUrl: string, _init: CloudFetchRequest) => {
        if (requestUrl === `${ISSUER}/v1/token`) {
          return Promise.resolve(jsonReply(200,
            '{"access_token":"ok-acc","refresh_token":"ok-ref","expires_in":900}'));
        }
        return Promise.resolve(jsonReply(404, ''));
      };
      const client = makeClient(new MemStore(), fetchFn);
      let sessionEvents = 0;
      let uiEvents = 0;
      client.onCloudAuthChange((): void => {
        sessionEvents += 1;
      });
      client.onCloudAuthUiChange((): void => {
        uiEvents += 1;
      });
      const start1 = await client.beginCloudSignIn(beginOpts(PAIR_OFFER));
      const pending1 = await client.loadPendingCloudSignIn(false);
      expect(pending1 !== null && (pending1 as PendingCloudSignIn).pendingOffer === PAIR_OFFER)
        .assertTrue();
      expect(sessionEvents).assertEqual(0);
      expect(uiEvents).assertEqual(1);
      const bad = await client.completeCloudSignIn(mobileCb('x', 'wrong'),
        new CompleteCloudSignInOptions());
      expect(bad.ok).assertFalse();
      expect(sessionEvents).assertEqual(0);
      expect(uiEvents).assertEqual(2);
      client.clearCloudAuthError();
      expect(sessionEvents).assertEqual(0);
      expect(uiEvents).assertEqual(3);
      await client.cancelCloudSignIn(false);
      expect(sessionEvents).assertEqual(0);
      expect(uiEvents).assertEqual(4);
      const start2 = await client.beginCloudSignIn(beginOpts(null));
      const state2 = startStateOf(start2);
      const ok = await client.completeCloudSignIn(mobileCb('good', state2),
        new CompleteCloudSignInOptions());
      expect(ok.ok).assertTrue();
      expect(sessionEvents).assertEqual(1);
      expect(uiEvents).assertEqual(6);
      const unsolicited = await client.completeCloudSignIn(mobileCb('stale', 'old'),
        new CompleteCloudSignInOptions());
      expect(unsolicited.ok).assertFalse();
      expect(client.getLastCloudAuthError() === null).assertTrue();
      expect(sessionEvents).assertEqual(1);
    });

    it('accessTokenRefreshSemantics', 0, async () => {
      // RN L380-401 + L177-186：单飞合并、静默轮换不通知、issuer 不匹配不放行、
      // 401 过期清会话并通知。
      const store = new MemStore();
      await seedHeldStore(store);
      let replyStatus = 200;
      let tokenHits = 0;
      const fetchFn: CloudFetchFn = (requestUrl: string, _init: CloudFetchRequest) => {
        if (requestUrl === `${ISSUER}/v1/token`) {
          tokenHits += 1;
          if (replyStatus === 200) {
            return Promise.resolve(jsonReply(200,
              '{"access_token":"fresh-access","refresh_token":"rotated-refresh","expires_in":900}'));
          }
          return Promise.resolve(jsonReply(401, '{"error":"invalid_grant"}'));
        }
        return Promise.resolve(jsonReply(404, ''));
      };
      const client = makeClient(store, fetchFn);
      let notifications = 0;
      client.onCloudAuthChange((): void => {
        notifications += 1;
      });
      const loaded = await client.loadCloudSession();
      expect(loaded !== null && (loaded as StoredCloudSession).refreshToken === 'old-refresh')
        .assertTrue();
      // 并发两次强刷共用一次在途往返（RN L177-182 的 [t1,t2] = Promise.all）。
      const strong1 = new CloudAccessTokenOptions();
      strong1.forceRefresh = true;
      const strong2 = new CloudAccessTokenOptions();
      strong2.forceRefresh = true;
      const t1Promise = client.getCloudAccessToken(strong1);
      const t2Promise = client.getCloudAccessToken(strong2);
      const t1 = await t1Promise;
      const t2 = await t2Promise;
      expect(t1).assertEqual('fresh-access');
      expect(t1 === t2).assertTrue();
      expect(tokenHits).assertEqual(1);
      // 静默轮换：不触发 session 监听（RN L390），refresh token 已轮换。
      expect(notifications).assertEqual(0);
      const rotated = await client.loadCloudSession();
      expect(rotated !== null && (rotated as StoredCloudSession).refreshToken === 'rotated-refresh')
        .assertTrue();
      // issuer 不匹配：不把账号 token 发给别的 issuer（RN L184-186）。
      const other = new CloudAccessTokenOptions();
      other.issuer = 'https://other-auth.example.com';
      expect(await client.getCloudAccessToken(other) === undefined).assertTrue();
      const match = new CloudAccessTokenOptions();
      match.issuer = ISSUER;
      expect(await client.getCloudAccessToken(match)).assertEqual('fresh-access');
      // 401 过期：清会话 + 通知（RN L393-397）。
      replyStatus = 401;
      const expired = new CloudAccessTokenOptions();
      expired.forceRefresh = true;
      expect(await client.getCloudAccessToken(expired) === undefined).assertTrue();
      expect(notifications).assertEqual(1);
      expect(await client.loadCloudSession() === null).assertTrue();
    });

    it('refreshAnsweredAfterSignOut', 0, async () => {
      // RN L216-225：登出后才回来的刷新回答不得复活会话。
      const store = new MemStore();
      await seedHeldStore(store);
      const held: HeldCall[] = [];
      const fetchFn: CloudFetchFn = (requestUrl: string, init: CloudFetchRequest) => {
        if (requestUrl === `${ISSUER}/v1/logout`) {
          return Promise.resolve(jsonReply(200, '{}'));
        }
        if (requestUrl === `${ISSUER}/v1/token`) {
          const call = new HeldCall();
          call.body = init.body !== undefined ? init.body : '';
          const pendingReply = new Promise<CloudFetchReply>((resolve: (reply: CloudFetchReply) => void) => {
            call.answer = resolve;
          });
          held.push(call);
          return pendingReply;
        }
        return Promise.resolve(jsonReply(404, ''));
      };
      const client = makeClient(store, fetchFn);
      const strong = new CloudAccessTokenOptions();
      strong.forceRefresh = true;
      const tokenPromise = client.getCloudAccessToken(strong);
      await waitHeld(held, 1);
      await client.signOutCloudAuth();
      held[0].answer(jsonReply(200,
        '{"access_token":"new-access","refresh_token":"new-refresh","expires_in":900}'));
      expect(await tokenPromise === undefined).assertTrue();
      expect(await client.loadCloudSession() === null).assertTrue();
      const idle = new CloudAccessTokenOptions();
      expect(await client.getCloudAccessToken(idle) === undefined).assertTrue();
    });

    it('staleRefreshAfterNewSignIn', 0, async () => {
      // RN L227-244：旧 refresh 被新登录轮换掉、服务端 401 拒掉，不得清新会话。
      const store = new MemStore();
      await seedHeldStore(store);
      const held: HeldCall[] = [];
      const fetchFn: CloudFetchFn = (requestUrl: string, init: CloudFetchRequest) => {
        if (requestUrl === `${ISSUER}/v1/logout`) {
          return Promise.resolve(jsonReply(200, '{}'));
        }
        if (requestUrl === `${ISSUER}/v1/token`) {
          const call = new HeldCall();
          call.body = init.body !== undefined ? init.body : '';
          const pendingReply = new Promise<CloudFetchReply>((resolve: (reply: CloudFetchReply) => void) => {
            call.answer = resolve;
          });
          held.push(call);
          return pendingReply;
        }
        return Promise.resolve(jsonReply(404, ''));
      };
      const client = makeClient(store, fetchFn);
      const strong = new CloudAccessTokenOptions();
      strong.forceRefresh = true;
      const tokenPromise = client.getCloudAccessToken(strong);
      await waitHeld(held, 1);
      const start2 = await client.beginCloudSignIn(beginOpts(null));
      const state2 = startStateOf(start2);
      const completing = client.completeCloudSignIn(mobileCb('c1', state2),
        new CompleteCloudSignInOptions());
      await waitHeld(held, 2);
      // 新登录的 exchange 走 authorization_code（RN L235）。
      const exchangeBody = JSON.parse(held[1].body) as Record<string, Object>;
      expect(exchangeBody['grant_type']).assertEqual('authorization_code');
      held[1].answer(jsonReply(200,
        '{"access_token":"signed-in-access","refresh_token":"signed-in-refresh","expires_in":900}'));
      const committed = await completing;
      expect(committed.ok).assertTrue();
      // 旧 refresh 已被轮换，401 拒掉：undefined 且新会话无损（RN L240-243）。
      held[0].answer(jsonReply(401, '{"error":"invalid_grant"}'));
      expect(await tokenPromise === undefined).assertTrue();
      const session = await client.loadCloudSession();
      expect(session !== null && (session as StoredCloudSession).refreshToken === 'signed-in-refresh')
        .assertTrue();
      const idle = new CloudAccessTokenOptions();
      expect(await client.getCloudAccessToken(idle)).assertEqual('signed-in-access');
    });
  });
}

