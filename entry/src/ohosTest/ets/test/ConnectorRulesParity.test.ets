// v0.4.15 对拍：连接器行推导（K-04，D-115）。
//
// 期望值由 `tools/parity/gen-connector-rules-parity.mjs` 直跑上游 v0.4.15
// `mobile/src/team/connectors.ts` 生成（`ConnectorRulesParityData.ets` 是唯一期望来源）。
import { describe, it, expect } from '@ohos/hypium';
import { ConnectorAuth, ConnectorClient, ConnectorRow } from '../../../main/ets/data/Models';
import { connectorActionOf, isAllowlistBlocked } from '../../../main/ets/data/Connectors';
import { CONNECTOR_RULE_CASES, ConnectorRuleCase } from './ConnectorRulesParityData';

function rowOf(testCase: ConnectorRuleCase): ConnectorRow {
  const row = new ConnectorRow();
  row.id = 'c1';
  row.name = 'C1';
  row.state = testCase.state;
  const auth = new ConnectorAuth();
  auth.kind = testCase.kind;
  auth.token = testCase.token;
  if (testCase.clientId.length > 0) {
    const client = new ConnectorClient();
    client.id = testCase.clientId;
    auth.client = client;
  }
  auth.hasAllowlist = testCase.hasAllowlist;
  row.auth = auth;
  return row;
}

export default function connectorRulesParityTest(): void {
  describe('ConnectorRulesParity', () => {
    it('connectorActionOfMatchesUpstream', 0, () => {
      for (let i = 0; i < CONNECTOR_RULE_CASES.length; i += 1) {
        const testCase = CONNECTOR_RULE_CASES[i];
        expect(connectorActionOf(rowOf(testCase))).assertEqual(testCase.expectedAction);
      }
    });

    it('isAllowlistBlockedMatchesUpstream', 0, () => {
      for (let i = 0; i < CONNECTOR_RULE_CASES.length; i += 1) {
        const testCase = CONNECTOR_RULE_CASES[i];
        expect(isAllowlistBlocked(rowOf(testCase))).assertEqual(testCase.expectedBlocked);
      }
    });
  });
}
