// T038 / J-06 对拍：失败文案与动作 `data/FailureCopy.ets` ↔ RN v0.4.14 `chat/failure-copy.ts`。
//
// 期望值由 `tools/parity/gen-failure-copy-parity.mjs` 在 Node 24 里 setLang('zh') 后
// 真实跑上游源码生成（`tools/parity/failure-copy-parity.json` → `FailureCopyParityData.ets`）。

import { describe, it, expect } from '@ohos/hypium';
import { BotBlocked, BotFailure } from '../../../main/ets/data/Models';
import {
  blockedActions, blockedFailureMessage, ChatFailure, currentChatFailure, failureCardActions,
  failureText, offersModelFix
} from '../../../main/ets/data/FailureCopy';
import {
  FAILURE_BLOCKED_CASES, FAILURE_BLOCKED_MSG_CASES, FAILURE_CARD_ACTION_CASES, FAILURE_CURRENT_CASES,
  FAILURE_MODEL_FIX_CASES, FAILURE_TEXT_CASES
} from './FailureCopyParityData';

/** 5 字段：`sessionId~turn~code~message~at`。 */
function failureMap5(csv: string): Map<string, BotFailure> {
  const map: Map<string, BotFailure> = new Map<string, BotFailure>();
  if (csv.length === 0) {
    return map;
  }
  const rows = csv.split('|');
  for (let i = 0; i < rows.length; i += 1) {
    const parts = rows[i].split('~');
    const failure = new BotFailure();
    failure.turn = Number(parts[1]);
    failure.code = parts[2];
    failure.message = parts[3];
    failure.at = Number(parts[4]);
    map.set(parts[0], failure);
  }
  return map;
}

/** 6 字段：`sessionId~turn~code~message~at~provider`。 */
function failureMap6(csv: string): Map<string, BotFailure> {
  const map: Map<string, BotFailure> = new Map<string, BotFailure>();
  if (csv.length === 0) {
    return map;
  }
  const rows = csv.split('|');
  for (let i = 0; i < rows.length; i += 1) {
    const parts = rows[i].split('~');
    const failure = new BotFailure();
    failure.turn = Number(parts[1]);
    failure.code = parts[2];
    failure.message = parts[3];
    failure.at = Number(parts[4]);
    failure.provider = parts.length > 5 ? parts[5] : '';
    map.set(parts[0], failure);
  }
  return map;
}

function blockedOf(code: string, sessionId: string, at: number): BotBlocked {
  const blocked = new BotBlocked();
  blocked.code = code;
  if (sessionId.length > 0) {
    blocked.sessionId = sessionId;
  }
  blocked.at = at;
  return blocked;
}

export default function failureCopyParityTest(): void {
  describe('FailureCopyParity', () => {
    it('failureTextMatchesRn', 0, () => {
      for (let i = 0; i < FAILURE_TEXT_CASES.length; i += 1) {
        const c = FAILURE_TEXT_CASES[i];
        const status = c.status > 0 ? c.status : undefined;
        const got = failureText(c.code, c.nameArg, c.provider, status, c.canContinue);
        expect(`${c.name}=${got}`).assertEqual(`${c.name}=${c.expected}`);
      }
    });

    it('blockedActionsMatchRn', 0, () => {
      for (let i = 0; i < FAILURE_BLOCKED_CASES.length; i += 1) {
        const c = FAILURE_BLOCKED_CASES[i];
        const actions = blockedActions(c.code, c.provider);
        expect(`${c.name}=${actions.key},${actions.topUp},${actions.newPart},${actions.keyLabel}`)
          .assertEqual(`${c.name}=${c.expectedKey},${c.expectedTopUp},${c.expectedNewPart},${c.expectedKeyLabel}`);
      }
    });

    it('offersModelFixMatchesRn', 0, () => {
      for (let i = 0; i < FAILURE_MODEL_FIX_CASES.length; i += 1) {
        const c = FAILURE_MODEL_FIX_CASES[i];
        expect(`${c.name}=${offersModelFix(c.code)}`).assertEqual(`${c.name}=${c.expected}`);
      }
    });

    it('failureCardActionsMatchRn', 0, () => {
      for (let i = 0; i < FAILURE_CARD_ACTION_CASES.length; i += 1) {
        const c = FAILURE_CARD_ACTION_CASES[i];
        const actions = failureCardActions(c.code, c.platformOs);
        expect(`${c.name}=${actions.modelFix},${actions.resume}`)
          .assertEqual(`${c.name}=${c.expectedModelFix},${c.expectedResume}`);
      }
    });

    it('blockedFailureMessageMatchesRn', 0, () => {
      for (let i = 0; i < FAILURE_BLOCKED_MSG_CASES.length; i += 1) {
        const c = FAILURE_BLOCKED_MSG_CASES[i];
        const blocked = blockedOf(c.blockedCode, c.blockedSessionId, c.blockedAt);
        const got = blockedFailureMessage(blocked, failureMap5(c.failuresCsv));
        expect(`${c.name}=${got === undefined ? '' : got}`).assertEqual(`${c.name}=${c.expected}`);
      }
    });

    it('currentChatFailureMatchesRn', 0, () => {
      for (let i = 0; i < FAILURE_CURRENT_CASES.length; i += 1) {
        const c = FAILURE_CURRENT_CASES[i];
        const blocked: BotBlocked | undefined = c.blockedCode.length === 0
          ? undefined : blockedOf(c.blockedCode, c.blockedSessionId, c.blockedAt);
        const latestTurn = c.latestTurn >= 0 ? c.latestTurn : undefined;
        const hostSessionId = c.hostSessionId.length === 0 ? undefined : c.hostSessionId;
        const got: ChatFailure | undefined = currentChatFailure(failureMap6(c.failuresCsv), c.sessionId,
          latestTurn, blocked, hostSessionId);
        let serialized = '';
        if (got !== undefined) {
          serialized = `${got.code}|${got.message}|${got.provider}|${got.hasStatus ? got.status : -1}`;
        }
        expect(`${c.name}=${serialized}`).assertEqual(`${c.name}=${c.expected}`);
      }
    });
  });
}
