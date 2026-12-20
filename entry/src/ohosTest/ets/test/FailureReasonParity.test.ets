// D-102 对拍：失败原因提取与卡片原因行 `data/FailureReason(.Text).ets`
//   ↔ RN v0.4.14 `ds-bot/src/shared/failure-reason.js` + `mobile/src/ui/i18n.ts`。
//
// 期望值由 `tools/parity/gen-failure-reason-parity.mjs` 在 Node 24 里直跑上游源码生成
// （`tools/parity/failure-reason-parity.json` → `FailureReasonParityData.ets`）。

import { describe, it, expect } from '@ohos/hypium';
import {
  extractEmbeddedReason, extractFailureReason, extractLocalAgentDetail, htmlEmbeddedReason,
  isAuthLikeFailure, jsonEmbeddedReason, shouldShowProviderReason
} from '../../../main/ets/data/FailureReason';
import { cardFailureReasonText, failureReasonText } from '../../../main/ets/data/FailureReasonText';
import {
  REF_AUTH_CASES, REF_CARD_CASES, REF_DETAIL_CASES, REF_EXTRACT_CASES, REF_HTML_CASES,
  REF_JSON_CASES, REF_REASON_CASES, REF_SHOW_CASES
} from './FailureReasonParityData';

function optCode(code: string): string | undefined {
  return code === '' ? undefined : code;
}

function optStatus(status: number): number | undefined {
  return status < 0 ? undefined : status;
}

function boolText(value: boolean): string {
  return value ? 'true' : 'false';
}

export default function failureReasonParityTest(): void {
  describe('FailureReasonParity', () => {
    it('isAuthLikeFailureMatchesRn', 0, () => {
      for (let i = 0; i < REF_AUTH_CASES.length; i += 1) {
        const c = REF_AUTH_CASES[i];
        const got = boolText(isAuthLikeFailure(optCode(c.code), optStatus(c.status)));
        expect(`${c.name}=${got}`).assertEqual(`${c.name}=${boolText(c.expected)}`);
      }
    });

    it('shouldShowProviderReasonMatchesRn', 0, () => {
      for (let i = 0; i < REF_SHOW_CASES.length; i += 1) {
        const c = REF_SHOW_CASES[i];
        const got = boolText(shouldShowProviderReason(optCode(c.code), optStatus(c.status), c.message));
        expect(`${c.name}=${got}`).assertEqual(`${c.name}=${boolText(c.expected)}`);
      }
    });

    it('jsonEmbeddedReasonMatchesRn', 0, () => {
      for (let i = 0; i < REF_JSON_CASES.length; i += 1) {
        const c = REF_JSON_CASES[i];
        expect(`${c.name}=${jsonEmbeddedReason(c.text)}`).assertEqual(`${c.name}=${c.expected}`);
      }
    });

    it('htmlEmbeddedReasonMatchesRn', 0, () => {
      for (let i = 0; i < REF_HTML_CASES.length; i += 1) {
        const c = REF_HTML_CASES[i];
        expect(`${c.name}=${htmlEmbeddedReason(c.text)}`).assertEqual(`${c.name}=${c.expected}`);
      }
    });

    it('extractLocalAgentDetailMatchesRn', 0, () => {
      for (let i = 0; i < REF_DETAIL_CASES.length; i += 1) {
        const c = REF_DETAIL_CASES[i];
        const got = extractLocalAgentDetail(c.message);
        const text = got === undefined ? '' : got;
        expect(`${c.name}=${text}`).assertEqual(`${c.name}=${c.expected}`);
      }
    });

    it('extractFailureReasonMatchesRn', 0, () => {
      for (let i = 0; i < REF_EXTRACT_CASES.length; i += 1) {
        const c = REF_EXTRACT_CASES[i];
        const got = extractFailureReason(c.raw, optCode(c.code));
        expect(`${c.name}=${got}`).assertEqual(`${c.name}=${c.expected}`);
      }
    });

    it('cardFailureReasonTextMatchesRn', 0, () => {
      for (let i = 0; i < REF_CARD_CASES.length; i += 1) {
        const c = REF_CARD_CASES[i];
        const got = cardFailureReasonText(c.message, optCode(c.code), optStatus(c.status), c.lang);
        expect(`${c.name}=${got}`).assertEqual(`${c.name}=${c.expected}`);
      }
    });

    it('failureReasonTextMatchesRn', 0, () => {
      for (let i = 0; i < REF_REASON_CASES.length; i += 1) {
        const c = REF_REASON_CASES[i];
        const got = failureReasonText(c.text, optCode(c.code), optStatus(c.status), c.lang);
        expect(`${c.name}=${got}`).assertEqual(`${c.name}=${c.expected}`);
      }
    });

    it('extractEmbeddedReasonKeepsForeignMarker', 0, () => {
      const cuda = extractEmbeddedReason('CUDA: out of memory', undefined);
      expect(cuda).assertEqual('CUDA: out of memory');
      const json = extractEmbeddedReason('400 {"error":{"message":"Bad model"}}', undefined);
      expect(json).assertEqual('Bad model');
    });
  });
}
