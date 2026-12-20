// v0.4.15 对拍：`/new-part` 换段指令（K-01 / K-03，D-114）。
//
// 期望值由 `tools/parity/gen-new-part-parity.mjs` 直跑上游 v0.4.15
// `ds-bot/src/shared/new-part-syntax.js` + `mobile/src/screens/chat/new-part.ts` 生成
// （`NewPartParityData.ets` 是唯一期望来源）。
import { describe, it, expect } from '@ohos/hypium';
import {
  NEW_PART_ALIASES, NewPartRequest, newPartCommand, newPartRefusalText, pageArchived,
  parseNewPartLine, sendPart, SendPartInput
} from '../../../main/ets/data/NewPart';
import {
  NEW_PART_COMMAND_CASES, NEW_PART_PARSE_CASES, NEW_PART_REFUSAL_MESSAGES, NEW_PART_SEND_CASES
} from './NewPartParityData';

/** 数据文件约定：`''` 空串 = RN 的 `undefined`（段 id 非空）。 */
function opt(value: string): string | undefined {
  return value.length > 0 ? value : undefined;
}

export default function newPartParityTest(): void {
  describe('NewPartParity', () => {
    it('aliasesMatchUpstream', 0, () => {
      expect(NEW_PART_ALIASES.join(',')).assertEqual('换段,新的一段,换到新的一段');
    });

    it('parseNewPartLineMatchesUpstream', 0, () => {
      for (let i = 0; i < NEW_PART_PARSE_CASES.length; i += 1) {
        const testCase = NEW_PART_PARSE_CASES[i];
        const parsed = parseNewPartLine(testCase.line);
        if (!testCase.hasParsed) {
          expect(parsed === undefined).assertTrue();
          continue;
        }
        expect(parsed !== undefined).assertTrue();
        if (parsed === undefined) {
          continue;
        }
        expect(parsed.token).assertEqual(testCase.token);
        expect(parsed.args).assertEqual(testCase.args);
        expect(parsed.bare).assertEqual(testCase.bare);
        expect(parsed.isAlias).assertEqual(testCase.isAlias);
      }
    });

    it('newPartCommandMatchesUpstream', 0, () => {
      for (let i = 0; i < NEW_PART_COMMAND_CASES.length; i += 1) {
        const testCase = NEW_PART_COMMAND_CASES[i];
        const request = new NewPartRequest();
        request.chat = testCase.chat;
        request.attachments = testCase.attachments;
        request.allowed = testCase.allowed;
        const result = newPartCommand(testCase.text, request);
        expect(result.kind).assertEqual(testCase.kind);
        expect(result.message).assertEqual(testCase.message);
      }
    });

    it('refusalTextsAreChinese', 0, () => {
      for (let i = 0; i < NEW_PART_REFUSAL_MESSAGES.length; i += 1) {
        const message = NEW_PART_REFUSAL_MESSAGES[i];
        const zh = newPartRefusalText(message);
        expect(zh === message).assertFalse();
        expect(zh.length > 0).assertTrue();
      }
    });

    it('pageArchivedAndSendPartMatchUpstream', 0, () => {
      for (let i = 0; i < NEW_PART_SEND_CASES.length; i += 1) {
        const testCase = NEW_PART_SEND_CASES[i];
        const started = opt(testCase.started);
        const shown = opt(testCase.shown);
        const current = opt(testCase.current);
        expect(pageArchived(shown, current, testCase.parts)).assertEqual(testCase.expectedArchivedShown);
        expect(pageArchived(started, current, testCase.parts)).assertEqual(testCase.expectedArchivedStarted);
        const input = new SendPartInput();
        input.started = started;
        input.shown = shown;
        input.current = current;
        input.parts = testCase.parts;
        input.fallback = testCase.fallback;
        expect(sendPart(input)).assertEqual(testCase.expectedSend);
      }
    });
  });
}
