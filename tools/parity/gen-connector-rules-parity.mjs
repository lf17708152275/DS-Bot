// v0.4.15 对拍期望值生成器：连接器行推导（K-04，D-115）。
//
// 直跑上游 RN v0.4.15 `mobile/src/team/connectors.ts`：
//   - `connectorActionOf(row)`：点「连接」走哪条路；
//   - `isAllowlistBlocked(row)`：远端 MCP 受 allowlist 限制时手机端不能连。
//
// 产出：`tools/parity/connector-rules-parity.json` + `entry/src/ohosTest/ets/test/ConnectorRulesParityData.ets`

import { DEFAULT_RN_ROOT, etsString, importUpstream, writeFileEnsured } from './lib/upstream.mjs';

const rnRoot = process.argv[2] ?? DEFAULT_RN_ROOT;
const jsonOut = process.argv[3] ?? 'tools/parity/connector-rules-parity.json';
const etsOut = process.argv[4] ?? 'entry/src/ohosTest/ets/test/ConnectorRulesParityData.ets';

const { connectorActionOf, isAllowlistBlocked } = await importUpstream(rnRoot, 'mobile/src/team/connectors.ts');

const states = ['off', 'needs-sign-in', 'ready', 'error', 'connecting', 'needs-client', ''];
const authSpecs = [
  { name: 'none', kind: 'none', clientId: '', token: false, hasAllowlist: false },
  { name: 'key', kind: 'key', clientId: '', token: false, hasAllowlist: false },
  { name: 'oauthNoClientNoToken', kind: 'oauth', clientId: '', token: false, hasAllowlist: false },
  { name: 'oauthClient', kind: 'oauth', clientId: 'cid', token: false, hasAllowlist: false },
  { name: 'oauthTokenNoClient', kind: 'oauth', clientId: '', token: true, hasAllowlist: false },
  { name: 'oauthTokenClient', kind: 'oauth', clientId: 'cid', token: true, hasAllowlist: false },
  { name: 'allowlistOauthNoClient', kind: 'oauth', clientId: '', token: false, hasAllowlist: true },
  { name: 'allowlistOauthTokenNoClient', kind: 'oauth', clientId: '', token: true, hasAllowlist: true },
  { name: 'allowlistOauthClient', kind: 'oauth', clientId: 'cid', token: false, hasAllowlist: true },
  { name: 'allowlistKey', kind: 'key', clientId: '', token: false, hasAllowlist: true },
  { name: 'allowlistNone', kind: 'none', clientId: '', token: false, hasAllowlist: true },
  { name: 'unknownKind', kind: 'weird', clientId: '', token: false, hasAllowlist: false },
  { name: 'emptyAuth', kind: '', clientId: '', token: false, hasAllowlist: false },
];

function rowOf(state, spec) {
  const auth = { kind: spec.kind };
  if (spec.token) auth.token = true;
  if (spec.clientId !== '') auth.client = { id: spec.clientId };
  if (spec.hasAllowlist) auth.allowlist = { localUrl: 'http://127.0.0.1:3000', docsUrl: 'https://docs.example.test' };
  return { id: 'c1', name: 'C1', state, auth };
}

const cases = [];
for (const state of states) {
  for (const spec of authSpecs) {
    const row = rowOf(state, spec);
    cases.push({
      name: `${state === '' ? 'noState' : state}_${spec.name}`,
      state,
      kind: spec.kind,
      clientId: spec.clientId,
      token: spec.token,
      hasAllowlist: spec.hasAllowlist,
      expectedAction: connectorActionOf(row),
      expectedBlocked: isAllowlistBlocked(row),
    });
  }
}

const payload = {
  rnRoot,
  generatedBy: 'tools/parity/gen-connector-rules-parity.mjs',
  cases,
};
writeFileEnsured(jsonOut, JSON.stringify(payload, null, 2) + '\n');

const q = etsString;
let ets = `// 由 \`tools/parity/gen-connector-rules-parity.mjs\` 从 RN v0.4.15 \`mobile/src/team/connectors.ts\` 机械生成。
// **不要手改**：唯一来源是 \`tools/parity/connector-rules-parity.json\`。

export class ConnectorRuleCase {
  name: string = '';
  state: string = '';
  kind: string = '';
  clientId: string = '';
  token: boolean = false;
  hasAllowlist: boolean = false;
  expectedAction: string = '';
  expectedBlocked: boolean = false;
}

export const CONNECTOR_RULE_CASES: ConnectorRuleCase[] = [
`;
for (const c of cases) {
  ets += `  { name: ${q(c.name)}, state: ${q(c.state)}, kind: ${q(c.kind)}, clientId: ${q(c.clientId)}, token: ${c.token}, hasAllowlist: ${c.hasAllowlist}, expectedAction: ${q(c.expectedAction)}, expectedBlocked: ${c.expectedBlocked} },\n`;
}
ets += '];\n';

writeFileEnsured(etsOut, ets);
process.stdout.write(`wrote ${jsonOut} and ${etsOut} (cases ${cases.length})\n`);
