// J-02 / T019 对拍：`data/ComposerPicker.ets` ↔ RN v0.4.14 `screens/chat/composer-picker.ts`。
//
// 期望值由 `tools/parity/gen-composer-picker-parity.mjs` 在 Node 24 里真实跑上游源码
// 生成（`composer-picker-parity.json` → `ComposerPickerParityData.ets`）。本文件只
// 负责把同一批场景还原成 ArkTS 模型并逐字段比对：触发检测、提及/指令候选过滤与排序、
// 插入与光标、本地 `/` 指令、提交后清理。

import { describe, it, expect } from '@ohos/hypium';
import { Bot, CapabilityItem } from '../../../main/ets/data/Models';
import {
  ComposerContext, ComposerPickerItem, EditResult, LocalSlashAction, LocalSlashErrors,
  activeComposerTrigger, applyMentionInsert, applyTriggerText, buildMentionItems, buildSlashItems,
  composerTriggerKey, estimateCaretAfterEdit, parseLocalSlashSubmit, reconcileSubmittedSlashDraft,
  shouldOpenSideAfterSubmit
} from '../../../main/ets/data/ComposerPicker';
import {
  PICK_BOT_SEEDS, PICK_CAP_SEEDS, PICK_CARET_CASES, PICK_DRAFT_CASES, PICK_INSERT_CASES,
  PICK_LOCAL_CASES, PICK_MENTION_CASES, PICK_SIDE_OPEN_CASES, PICK_SLASH_CASES,
  PICK_TRIGGER_CASES, PickBotSeed, PickCapSeed, PickItem
} from './ComposerPickerParityData';

function splitCsv(csv: string): string[] {
  return csv.length === 0 ? [] : csv.split(',');
}

function botsFromSeeds(): Bot[] {
  const bots: Bot[] = [];
  for (let i = 0; i < PICK_BOT_SEEDS.length; i += 1) {
    const seed: PickBotSeed = PICK_BOT_SEEDS[i];
    const bot = new Bot();
    bot.id = seed.id;
    bot.name = seed.name;
    if (seed.role.length > 0) {
      bot.role = seed.role;
    }
    bot.hidden = seed.hidden;
    bot.capabilities = splitCsv(seed.capabilitiesCsv);
    bots.push(bot);
  }
  return bots;
}

function capsFromSeeds(): CapabilityItem[] {
  const caps: CapabilityItem[] = [];
  for (let i = 0; i < PICK_CAP_SEEDS.length; i += 1) {
    const seed: PickCapSeed = PICK_CAP_SEEDS[i];
    const cap = new CapabilityItem();
    cap.name = seed.name;
    cap.kind = seed.kind;
    cap.approved = seed.approved;
    cap.status = seed.status;
    cap.description = seed.description;
    cap.items = splitCsv(seed.itemsCsv);
    caps.push(cap);
  }
  return caps;
}

function itemCsv(item: ComposerPickerItem): string {
  return item.key + '\u0001' + item.kind + '\u0001' + item.label + '\u0001' + item.description
    + '\u0001' + item.insertText + '\u0001' + item.command + '\u0001' + item.badge
    + '\u0001' + (item.everyone ? '1' : '0') + '\u0001' + item.aliases.join(',');
}

function expectedCsv(item: PickItem): string {
  return item.key + '\u0001' + item.kind + '\u0001' + item.label + '\u0001' + item.description
    + '\u0001' + item.insertText + '\u0001' + item.command + '\u0001' + item.badge
    + '\u0001' + (item.everyone ? '1' : '0') + '\u0001' + item.aliasesCsv;
}

function assertItems(actual: ComposerPickerItem[], expected: PickItem[], label: string): void {
  expect(actual.length).assertEqual(expected.length);
  for (let i = 0; i < expected.length; i += 1) {
    expect(itemCsv(actual[i])).assertEqual(expectedCsv(expected[i]));
  }
  expect(label.length >= 0).assertTrue();
}

function baseCtx(chatKind: string, botId: string, roomMembersCsv: string): ComposerContext {
  const ctx = new ComposerContext();
  ctx.chatKind = chatKind;
  ctx.botId = botId;
  ctx.roomMembers = splitCsv(roomMembersCsv);
  ctx.bots = botsFromSeeds();
  ctx.capabilities = capsFromSeeds();
  return ctx;
}

export default function composerPickerParityTest() {
  describe('ComposerPickerParity', () => {
    it('activeComposerTriggerAndKey', 0, () => {
      for (let i = 0; i < PICK_TRIGGER_CASES.length; i += 1) {
        const c = PICK_TRIGGER_CASES[i];
        const names = splitCsv(c.mentionNamesCsv);
        const trigger = activeComposerTrigger(c.text, c.caret, names);
        expect(trigger === undefined ? '' : trigger.kind).assertEqual(c.expected.kind);
        expect(trigger === undefined ? 0 : trigger.start).assertEqual(c.expected.start);
        expect(trigger === undefined ? 0 : trigger.end).assertEqual(c.expected.end);
        expect(trigger === undefined ? '' : trigger.query).assertEqual(c.expected.query);
        expect(composerTriggerKey(trigger)).assertEqual(c.expectedKey);
      }
    });

    it('buildMentionItems', 0, () => {
      for (let i = 0; i < PICK_MENTION_CASES.length; i += 1) {
        const c = PICK_MENTION_CASES[i];
        const ctx = baseCtx(c.chatKind, c.botId, c.roomMembersCsv);
        assertItems(buildMentionItems(ctx, c.query), c.expected, c.name);
      }
    });

    it('buildSlashItems', 0, () => {
      for (let i = 0; i < PICK_SLASH_CASES.length; i += 1) {
        const c = PICK_SLASH_CASES[i];
        const ctx = baseCtx(c.chatKind, c.botId, c.roomMembersCsv);
        ctx.canSide = c.canSide;
        ctx.canSchedules = c.canSchedules;
        ctx.canDetails = c.canDetails;
        ctx.canMemory = c.canMemory;
        if (c.noCapabilities) {
          ctx.capabilities = [];
        }
        assertItems(buildSlashItems(ctx, c.query), c.expected, c.name);
      }
    });

    it('applyInsertAndCaret', 0, () => {
      for (let i = 0; i < PICK_INSERT_CASES.length; i += 1) {
        const c = PICK_INSERT_CASES[i];
        let applied: EditResult;
        if (c.mode === 'mention') {
          applied = applyMentionInsert(c.text, c.start, c.end, c.insertText, splitCsv(c.mentionNamesCsv));
        } else {
          applied = applyTriggerText(c.text, c.start, c.end, c.insertText);
        }
        expect(applied.text).assertEqual(c.expectedText);
        expect(applied.caret).assertEqual(c.expectedCaret);
      }
      for (let i = 0; i < PICK_CARET_CASES.length; i += 1) {
        const c = PICK_CARET_CASES[i];
        expect(estimateCaretAfterEdit(c.prev, c.next, c.prevCaret)).assertEqual(c.expected);
      }
    });

    it('parseLocalSlashSubmit', 0, () => {
      const errors = new LocalSlashErrors();
      for (let i = 0; i < PICK_LOCAL_CASES.length; i += 1) {
        const c = PICK_LOCAL_CASES[i];
        const ctx = baseCtx(c.chatKind, c.botId, c.roomMembersCsv);
        ctx.canSide = c.canSide;
        ctx.canSchedules = c.canSchedules;
        ctx.canDetails = c.canDetails;
        ctx.canMemory = c.canMemory;
        const action: LocalSlashAction | undefined =
          parseLocalSlashSubmit(c.raw, ctx, c.hasAttachments, errors);
        expect(action === undefined ? '' : action.kind).assertEqual(c.expectedKind);
        expect(action === undefined ? '' : action.text).assertEqual(c.expectedText);
        expect(action === undefined ? '' : action.message).assertEqual(c.expectedMessage);
      }
    });

    it('draftReconcileAndSideOpen', 0, () => {
      for (let i = 0; i < PICK_DRAFT_CASES.length; i += 1) {
        const c = PICK_DRAFT_CASES[i];
        let mountedCleared = false;
        let storedCleared = false;
        const result = reconcileSubmittedSlashDraft(c.mounted, c.submitted, c.submittedVersion,
          c.currentText, c.currentVersion, c.storedDraft, c.storedVersion,
          (): void => {
            mountedCleared = true;
          }, (): void => {
            storedCleared = true;
          });
        expect(result).assertEqual(c.expectedResult);
        expect(mountedCleared).assertEqual(c.expectedMountedCleared);
        expect(storedCleared).assertEqual(c.expectedStoredCleared);
      }
      for (let i = 0; i < PICK_SIDE_OPEN_CASES.length; i += 1) {
        const c = PICK_SIDE_OPEN_CASES[i];
        expect(shouldOpenSideAfterSubmit(c.mounted, c.focused, c.activeKey, c.latestKey)).assertEqual(c.expected);
      }
    });
  });
}
