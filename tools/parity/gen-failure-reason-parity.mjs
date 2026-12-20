// 对拍期望值生成器：失败原因提取与卡片原因行（D-102）。
//
// 直跑 RN v0.4.14：
//   - `ds-bot/src/shared/failure-reason.js`（纯 JS）
//   - `mobile/src/ui/i18n.ts`（`setLang('zh'/'en')` 后取实际渲染值）
// 产出：
//   - `tools/parity/failure-reason-parity.json`
//   - `entry/src/ohosTest/ets/test/FailureReasonParityData.ets`
//
// 覆盖：auth 类、JSON 内嵌、HTML 内嵌、local-agent 详情包裹、噪声消息、
// 超长截断、zh 本地化表（`cardFailureReasonText` / `failureReasonText` 两套签名）。

import { DEFAULT_RN_ROOT, etsString, importUpstream, writeFileEnsured } from './lib/upstream.mjs';

const rnRoot = process.argv[2] ?? DEFAULT_RN_ROOT;
const jsonOut = process.argv[3] ?? 'tools/parity/failure-reason-parity.json';
const etsOut = process.argv[4] ?? 'entry/src/ohosTest/ets/test/FailureReasonParityData.ets';

const fr = await importUpstream(rnRoot, 'ds-bot/src/shared/failure-reason.js');
const i18n = await importUpstream(rnRoot, 'mobile/src/ui/i18n.ts');

const LONG = 'x'.repeat(260);

// ------------------------------------------------------------------ 场景
const AUTH_CASES = [
  { name: 'auth', code: 'AUTH' },
  { name: 'http-401', code: 'HTTP_401' },
  { name: 'http-403', code: 'HTTP_403' },
  { name: 'content-policy', code: 'CONTENT_POLICY', status: 403 },
  { name: 'content-refused', code: 'CONTENT_REFUSED' },
  { name: 'status-401', code: 'SERVER', status: 401 },
  { name: 'status-403', code: 'HTTP_500', status: 403 },
  { name: 'status-500', code: 'SERVER', status: 500 },
  { name: 'status-string-401', code: 'UNKNOWN', status: '401' },
  { name: 'empty', code: '' },
];

const SHOW_CASES = [
  { name: 'auth-hide', code: 'AUTH', status: 401, message: 'sk-xxx' },
  { name: 'quota-label', code: 'QUOTA', message: 'Insufficient Balance' },
  { name: 'rate-limit-label', code: 'RATE_LIMIT', message: '429 Too Many Requests' },
  { name: 'server-detail', code: 'SERVER', message: 'boom' },
  { name: 'http-code', code: 'HTTP_502', message: 'bad gateway' },
  { name: 'missing-unknown-label', code: 'SOMETHING_UNKNOWN', message: 'why' },
  { name: 'missing-empty', code: '', message: '' },
  { name: 'local-missing-plain', code: 'LOCAL_AGENT_MISSING', message: 'Codex is not installed' },
  { name: 'local-missing-removed', code: 'LOCAL_AGENT_MISSING', message: 'Antigravity stopped: the local agent profile was removed.' },
  { name: 'local-error', code: 'LOCAL_AGENT_ERROR', message: 'Upstream worker is closed.' },
];

const JSON_CASES = [
  { name: 'error-message', text: '400 {"error":{"message":"Bad model"}}' },
  { name: 'errors-array', text: '{"error":{"errors":[{"msg":"nested reason"}]}}' },
  { name: 'prefix-colon', text: 'write EPIPE: {"message":"pipe broke"}' },
  { name: 'plain-text', text: 'no json here' },
  { name: 'truncated-opaque', text: '{"error":{"code":"bad_thing","extra":"' },
  { name: 'truncated-string', text: '{"message":"cut off mid' },
  { name: 'direct-message', text: '{"message":"top level"}' },
];

const HTML_CASES = [
  { name: 'title', text: '502 <html><head><title>Bad Gateway</title></head></html>' },
  { name: 'no-title', text: 'write EPIPE: <html><body><h1>Nginx Error Page</h1></body></html>' },
  { name: 'doctype', text: '<!doctype html><html><body>Server down</body></html>' },
  { name: 'plain-text', text: 'plain text' },
  { name: 'prefix-no-colon', text: '<html><title>Oops</title></html>' },
];

const DETAIL_CASES = [
  { name: 'could-not-start-json', message: 'Claude Code could not start: {"type":"error","error":{"message":"boom"}}' },
  { name: 'exited-code-cuda', message: 'Claude Code exited with code 1: CUDA: out of memory' },
  { name: 'stopped-reading', message: 'Antigravity stopped reading input: write EPIPE: {"type":"error","error":{"message":"Overloaded"}}' },
  { name: 'exited-opaque-json', message: 'Codex exited: {"code":"bad_thing","extra":"zzz' },
  { name: 'no-wrapper', message: 'just a plain message' },
  { name: 'guidance-tail', message: "Claude Code did not switch to the model gpt-5: refused. Pick another model in the Bot's settings." },
];

const EXTRACT_CASES = [
  { name: 'auth-status', raw: '401: {"error":{"message":"bad key"}}', code: 'AUTH' },
  { name: 'json-message', raw: '400 {"error":{"message":"Bad model"}}', code: 'INVALID_REQUEST' },
  { name: 'html-title', raw: '502 <html><title>Bad Gateway</title></html>', code: 'SERVER' },
  { name: 'rethrow-code', raw: 'INVALID_REQUEST 400: {"message":"nope"}', code: 'INVALID_REQUEST' },
  { name: 'class-prefix', raw: 'BadRequestError: 400 {"message":"nope"}', code: 'INVALID_REQUEST' },
  { name: 'foreign-kept', raw: 'CUDA: out of memory', code: 'LOCAL_AGENT_EXIT' },
  { name: 'noise-400', raw: '400 Bad Request', code: 'BAD_REQUEST' },
  { name: 'noise-request-failed', raw: 'Request failed', code: 'SERVER' },
  { name: 'noise-internal', raw: 'Internal Server Error', code: 'SERVER' },
  { name: 'noise-unknown', raw: 'Unknown error', code: 'UNKNOWN' },
  { name: 'opaque-json', raw: '400: {"error":{"code":"bad_thing","extra":"zzz', code: 'INVALID_REQUEST' },
  { name: 'request-id', raw: 'Server exploded (request-id: abc-123)', code: 'SERVER' },
  { name: 'local-start', raw: 'Claude Code could not start: {"type":"error","error":{"message":"boom"}}', code: 'LOCAL_AGENT_EXIT' },
  { name: 'local-exit', raw: 'Claude Code exited with code 1: CUDA: out of memory', code: 'LOCAL_AGENT_EXIT' },
  { name: 'overlong', raw: LONG, code: 'SERVER' },
  { name: 'empty', raw: '   ', code: 'SERVER' },
];

// card / reason 用例：code === '' → undefined；status < 0 → undefined。
const CARD_CASES = [
  { name: 'quota-hidden', message: 'Insufficient Balance', code: 'QUOTA', status: -1, lang: 'zh' },
  { name: 'rate-limit-hidden', message: '429 Too Many Requests', code: 'RATE_LIMIT', status: -1, lang: 'zh' },
  { name: 'auth-hidden', message: 'bad key', code: 'AUTH', status: 401, lang: 'zh' },
  { name: 'server-json', message: '502 {"error":{"message":"Upstream gateway overloaded","detail":"trunc', code: 'SERVER', status: 502, lang: 'zh' },
  { name: 'server-html', message: '502 <html><title>Bad Gateway</title></html>', code: 'SERVER', status: 502, lang: 'zh' },
  { name: 'local-exit-cuda', message: 'Claude Code exited with code 1: CUDA: out of memory', code: 'LOCAL_AGENT_EXIT', status: -1, lang: 'zh' },
  { name: 'local-error-plain', message: 'Upstream worker is closed.', code: 'LOCAL_AGENT_ERROR', status: -1, lang: 'zh' },
  { name: 'local-signin-hidden', message: 'Claude Code needs a sign-in. Run claude login.', code: 'LOCAL_AGENT_SIGNIN', status: -1, lang: 'zh' },
  { name: 'local-missing-plain', message: 'Codex is not installed', code: 'LOCAL_AGENT_MISSING', status: -1, lang: 'zh' },
  { name: 'local-missing-removed', message: 'Antigravity stopped: the local agent profile was removed.', code: 'LOCAL_AGENT_MISSING', status: -1, lang: 'zh' },
  { name: 'local-model-switch', message: 'Claude Code did not switch to the model gpt-5: refused. Pick another model in the Bot\'s settings.', code: 'LOCAL_AGENT_MODEL', status: -1, lang: 'zh' },
  { name: 'local-exit-en', message: 'Claude Code exited with code 1: CUDA: out of memory', code: 'LOCAL_AGENT_EXIT', status: -1, lang: 'en' },
  { name: 'overlong', message: 'Error: ' + LONG, code: 'SERVER', status: 500, lang: 'zh' },
  { name: 'empty-message', message: '   ', code: 'SERVER', status: 500, lang: 'zh' },
];

const REASON_CASES = [
  { name: 'quota-fallback-label', text: 'Insufficient Balance', code: 'QUOTA', status: -1, lang: 'zh' },
  { name: 'auth-fallback', text: 'sk-xxx', code: 'AUTH', status: 401, lang: 'zh' },
  { name: 'server-label', text: undefined, code: 'SERVER', status: -1, lang: 'zh' },
  { name: 'no-adapter-label', text: undefined, code: 'NO_ADAPTER', status: -1, lang: 'zh' },
  { name: 'local-exit-label', text: undefined, code: 'LOCAL_AGENT_EXIT', status: -1, lang: 'zh' },
  { name: 'unknown-code', text: undefined, code: 'SOMETHING_UNKNOWN', status: -1, lang: 'zh' },
  { name: 'unknown-no-code', text: undefined, code: '', status: -1, lang: 'zh' },
  { name: 'detail-wins', text: '502 {"error":{"message":"Upstream down"}}', code: 'SERVER', status: 502, lang: 'zh' },
  { name: 'local-exit-detail', text: 'Claude Code exited with code 1: CUDA: out of memory', code: 'LOCAL_AGENT_EXIT', status: -1, lang: 'zh' },
  { name: 'rate-limit-en', text: '429 Too Many Requests', code: 'RATE_LIMIT', status: -1, lang: 'en' },
  { name: 'server-label-en', text: undefined, code: 'SERVER', status: -1, lang: 'en' },
];

// ------------------------------------------------------------------ 驱动上游
function opt(v) { return v === -1 ? undefined : v; }
function optCode(c) { return c === '' ? undefined : c; }

const authCases = AUTH_CASES.map(c => ({
  name: c.name, code: c.code,
  status: c.status === undefined ? -1 : (typeof c.status === 'number' ? c.status : Number(c.status)),
  expected: fr.isAuthLikeFailure(c.code, c.status),
}));

const showCases = SHOW_CASES.map(c => ({
  name: c.name, code: c.code, status: c.status === undefined ? -1 : c.status, message: c.message,
  expected: fr.shouldShowProviderReason(c.code, c.status, c.message),
}));

const jsonCases = JSON_CASES.map(c => ({ name: c.name, text: c.text, expected: fr.jsonEmbeddedReason(c.text) }));
const htmlCases = HTML_CASES.map(c => ({ name: c.name, text: c.text, expected: fr.htmlEmbeddedReason(c.text) }));
const detailCases = DETAIL_CASES.map(c => {
  const got = fr.extractLocalAgentDetail(c.message);
  return { name: c.name, message: c.message, expected: got === null ? '' : got };
});
const extractCases = EXTRACT_CASES.map(c => ({
  name: c.name, raw: c.raw, code: c.code, expected: fr.extractFailureReason(c.raw, { code: c.code }),
}));

function withLang(lang, fn) {
  i18n.setLang(lang);
  return fn();
}
function restore() { i18n.setLang('zh'); }

const cardCases = CARD_CASES.map(c => {
  const expected = withLang(c.lang, () => i18n.cardFailureReasonText(
    c.message === undefined ? undefined : c.message,
    optCode(c.code === undefined ? '' : c.code),
    opt(c.status === undefined ? -1 : c.status)));
  restore();
  return { name: c.name, message: c.message === undefined ? '' : c.message, code: c.code === undefined ? '' : c.code, status: c.status === undefined ? -1 : c.status, lang: c.lang, expected };
});

const reasonCases = REASON_CASES.map(c => {
  const expected = withLang(c.lang, () => i18n.failureReasonText(
    c.text === undefined ? undefined : c.text,
    optCode(c.code === undefined ? '' : c.code),
    opt(c.status === undefined ? -1 : c.status)));
  restore();
  return { name: c.name, text: c.text === undefined ? '' : c.text, code: c.code === undefined ? '' : c.code, status: c.status === undefined ? -1 : c.status, lang: c.lang, expected };
});

// 穷举所有已知码的 zh 短标签（覆盖 zh.js 字典里的每一条 FAILURE_SHORT_LABELS 翻译）。
for (const code of Object.keys(fr.FAILURE_SHORT_LABELS)) {
  if (REASON_CASES.some(c => c.code === code && c.text === undefined && c.lang === 'zh')) continue;
  const expected = withLang('zh', () => i18n.failureReasonText(undefined, code, undefined));
  restore();
  reasonCases.push({ name: `label-${code}`, text: '', code, status: -1, lang: 'zh', expected });
}

// ------------------------------------------------------------------ JSON
const payload = {
  rnRoot,
  generatedBy: 'tools/parity/gen-failure-reason-parity.mjs',
  authCases, showCases, jsonCases, htmlCases, detailCases, extractCases, cardCases, reasonCases,
};
writeFileEnsured(jsonOut, JSON.stringify(payload, null, 2) + '\n');

// ------------------------------------------------------------------ ETS
const q = etsString;
let ets = `// 由 \`tools/parity/gen-failure-reason-parity.mjs\` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 \`tools/parity/failure-reason-parity.json\`。

export class RefAuthCase {
  name: string = '';
  code: string = '';
  status: number = -1;
  expected: boolean = false;
}

export class RefShowCase {
  name: string = '';
  code: string = '';
  status: number = -1;
  message: string = '';
  expected: boolean = false;
}

export class RefJsonCase {
  name: string = '';
  text: string = '';
  expected: string = '';
}

export class RefHtmlCase {
  name: string = '';
  text: string = '';
  expected: string = '';
}

export class RefDetailCase {
  name: string = '';
  message: string = '';
  expected: string = '';
}

export class RefExtractCase {
  name: string = '';
  raw: string = '';
  code: string = '';
  expected: string = '';
}

export class RefCardCase {
  name: string = '';
  message: string = '';
  code: string = '';
  status: number = -1;
  lang: string = 'zh';
  expected: string = '';
}

export class RefReasonCase {
  name: string = '';
  text: string = '';
  code: string = '';
  status: number = -1;
  lang: string = 'zh';
  expected: string = '';
}

`;
function emit(cls, name, rows, fields) {
  ets += `export const ${name}: ${cls}[] = [\n`;
  for (const r of rows) {
    const parts = fields.map(f => {
      const v = r[f];
      if (typeof v === 'boolean' || typeof v === 'number') return `${f}: ${v}`;
      return `${f}: ${q(v)}`;
    });
    ets += `  { ${parts.join(', ')} },\n`;
  }
  ets += '];\n\n';
}
emit('RefAuthCase', 'REF_AUTH_CASES', authCases, ['name', 'code', 'status', 'expected']);
emit('RefShowCase', 'REF_SHOW_CASES', showCases, ['name', 'code', 'status', 'message', 'expected']);
emit('RefJsonCase', 'REF_JSON_CASES', jsonCases, ['name', 'text', 'expected']);
emit('RefHtmlCase', 'REF_HTML_CASES', htmlCases, ['name', 'text', 'expected']);
emit('RefDetailCase', 'REF_DETAIL_CASES', detailCases, ['name', 'message', 'expected']);
emit('RefExtractCase', 'REF_EXTRACT_CASES', extractCases, ['name', 'raw', 'code', 'expected']);
emit('RefCardCase', 'REF_CARD_CASES', cardCases, ['name', 'message', 'code', 'status', 'lang', 'expected']);
emit('RefReasonCase', 'REF_REASON_CASES', reasonCases, ['name', 'text', 'code', 'status', 'lang', 'expected']);
ets = ets.replace(/\n\n$/, '\n');

writeFileEnsured(etsOut, ets);
process.stdout.write(`wrote ${jsonOut} (auth${authCases.length} show${showCases.length} json${jsonCases.length} html${htmlCases.length} detail${detailCases.length} extract${extractCases.length} card${cardCases.length} reason${reasonCases.length}) and ${etsOut}\n`);
