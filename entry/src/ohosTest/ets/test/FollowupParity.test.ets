// D-080 对拍：头像角标（badgeOf / avatarBadge）与视图卡草稿键规则。
//
// 期望值由 `tools/parity/gen-followup-parity.mjs` 在 Node 24
// `--experimental-strip-types` 下**直跑 RN v0.4.12 源码**生成：
//   - `mobile/src/ui/badge.ts`（真实 import `ds-bot/src/shared/mark-states.js`）
//   - `mobile/src/screens/chat/draft-state.ts`（剥 React hook 头，保留纯函数）
// 生成物 `tools/parity/followup-parity.json` 是本表期望值的唯一来源；下面的
// 扁平数组按生成器的遍历顺序（state→main→badge；waiting→working→main→badge）
// 原样展开，`''` 代表 RN 的 `null`。
//
// 覆盖：
//   - badgeOf：state=undefined 时 waiting/working 的推导 + 显式 state 全表；
//   - avatarBadge：admin 真值表（手机 badgeOf 把 admin 折成 null）；
//   - draftKeyOf：`view:${sessionId}:${identity}` 与 `/picked` `/custom` `/form`；
//   - clearDrafts / keepDrafts 的 view:/question: 场景。
//
// 已知等价差异：RN 返回 `null`，鸿蒙字符串函数用 `''` 哨兵（仅表示「没有」）。
import { describe, it, expect } from '@ohos/hypium';
import { avatarBadge, badgeOf } from '../../../main/ets/data/WorkMarks';
import { clearDrafts, draftKeyOf, keepDrafts } from '../../../main/ets/data/DraftState';

const BADGE_STATES: string[] = ['idle', 'thinking', 'searching', 'working', 'sending', 'orbit',
  'done', 'waiting', 'background', 'alert', 'failed', 'replied'];

// 生成器 badge[] 里 state===null 的 16 项（waiting→working→main→badge 顺序）。
const DERIVED_EXPECTED: string[] = [
  '', '', 'main', '',
  'working', '', 'working', '',
  'alert', '', 'alert', '',
  'alert', '', 'alert', ''
];

// 生成器 badge[] 里 waiting=false、working=false 的 48 项（state→main→badge 顺序）。
const STATE_EXPECTED: string[] = [
  '', '', 'main', '', // idle
  'working', '', 'working', '', // thinking
  'working', '', 'working', '', // searching
  'working', '', 'working', '', // working
  'working', '', 'working', '', // sending
  'working', '', 'working', '', // orbit
  'working', '', 'working', '', // done
  '', '', 'main', '', // waiting
  '', '', 'main', '', // background
  'alert', '', 'alert', '', // alert
  '', '', 'main', '', // failed
  '', '', 'main', '' // replied
];

// avatarBadge(state, { main, admin:true, badge })：state→main→badge。
const ADMIN_EXPECTED: string[] = [
  'admin', '', 'admin', '', // idle
  'working', '', 'working', '', // thinking
  'working', '', 'working', '', // searching
  'working', '', 'working', '', // working
  'working', '', 'working', '', // sending
  'working', '', 'working', '', // orbit
  'working', '', 'working', '', // done
  'admin', '', 'admin', '', // waiting
  'admin', '', 'admin', '', // background
  'alert', '', 'alert', '', // alert
  'admin', '', 'admin', '', // failed
  'admin', '', 'admin', '' // replied
];

class DraftKeyCase {
  kind: string;
  sessionId: string;
  identity: string;
  key: string;
  picked: string;
  custom: string;
  form: string;

  constructor(kind: string, sessionId: string, identity: string, key: string,
    picked: string, custom: string, form: string) {
    this.kind = kind;
    this.sessionId = sessionId;
    this.identity = identity;
    this.key = key;
    this.picked = picked;
    this.custom = custom;
    this.form = form;
  }
}

const KEY_CASES: DraftKeyCase[] = [
  new DraftKeyCase('view', 'sess-1', 'v-1', 'view:sess-1:v-1',
    'view:sess-1:v-1/picked', 'view:sess-1:v-1/custom', 'view:sess-1:v-1/form'),
  new DraftKeyCase('view', 'room:7', 'v-2', 'view:room:7:v-2',
    'view:room:7:v-2/picked', 'view:room:7:v-2/custom', 'view:room:7:v-2/form'),
  new DraftKeyCase('view', '', '', '', '', '', ''),
  new DraftKeyCase('view', '', 'v-3', 'view::v-3',
    'view::v-3/picked', 'view::v-3/custom', 'view::v-3/form')
];

const DRAFT_BASE: string[] = ['view:s:v', 'view:s:v/picked', 'view:s:v/custom', 'view:s:v/form',
  'view:s:v2', 'view:s:v2/picked', 'question:q:x', 'other'];

function makeDrafts(): Map<string, Object> {
  const drafts = new Map<string, Object>();
  for (let i = 0; i < DRAFT_BASE.length; i += 1) {
    drafts.set(DRAFT_BASE[i], i);
  }
  return drafts;
}

function keysOf(drafts: Map<string, Object>): string {
  const keys: string[] = [];
  drafts.forEach((value: Object, key: string) => {
    keys.push(key);
  });
  keys.sort();
  return keys.join(',');
}

export default function followupParityTest() {
  describe('FollowupParity', () => {
    it('badgeOfDerivedMatchesRn', 0, () => {
      let index = 0;
      for (let waiting = 0; waiting < 2; waiting += 1) {
        for (let working = 0; working < 2; working += 1) {
          for (let main = 0; main < 2; main += 1) {
            for (let badge = 1; badge >= 0; badge -= 1) {
              const out = badgeOf('', waiting === 1, working === 1, main === 1, badge === 1);
              expect(out).assertEqual(DERIVED_EXPECTED[index]);
              index += 1;
            }
          }
        }
      }
      expect(index).assertEqual(16);
    });

    it('badgeOfStateTableMatchesRn', 0, () => {
      let index = 0;
      for (let s = 0; s < BADGE_STATES.length; s += 1) {
        for (let main = 0; main < 2; main += 1) {
          for (let badge = 1; badge >= 0; badge -= 1) {
            const out = badgeOf(BADGE_STATES[s], false, false, main === 1, badge === 1);
            expect(out).assertEqual(STATE_EXPECTED[index]);
            index += 1;
          }
        }
      }
      expect(index).assertEqual(48);
    });

    it('avatarBadgeAdminTableMatchesRn', 0, () => {
      let index = 0;
      for (let s = 0; s < BADGE_STATES.length; s += 1) {
        for (let main = 0; main < 2; main += 1) {
          for (let badge = 1; badge >= 0; badge -= 1) {
            const out = avatarBadge(BADGE_STATES[s], main === 1, true, badge === 1);
            expect(out).assertEqual(ADMIN_EXPECTED[index]);
            index += 1;
          }
        }
      }
      expect(index).assertEqual(48);
    });

    it('draftKeyRuleMatchesRn', 0, () => {
      for (let i = 0; i < KEY_CASES.length; i += 1) {
        const item = KEY_CASES[i];
        const key = draftKeyOf(item.kind, item.sessionId, item.identity);
        expect(key).assertEqual(item.key);
        expect(key.length === 0 ? '' : key + '/picked').assertEqual(item.picked);
        expect(key.length === 0 ? '' : key + '/custom').assertEqual(item.custom);
        expect(key.length === 0 ? '' : key + '/form').assertEqual(item.form);
      }
    });

    it('draftStateClearKeepMatchesRn', 0, () => {
      const clearView = makeDrafts();
      clearDrafts(clearView, 'view:s:v');
      expect(keysOf(clearView)).assertEqual('other,question:q:x,view:s:v2,view:s:v2/picked');

      const clearUndefined = makeDrafts();
      clearDrafts(clearUndefined, undefined);
      expect(keysOf(clearUndefined)).assertEqual(
        'other,question:q:x,view:s:v,view:s:v/custom,view:s:v/form,view:s:v/picked,view:s:v2,view:s:v2/picked');

      const keepPending = makeDrafts();
      keepDrafts(keepPending, 'view:', ['view:s:v']);
      expect(keysOf(keepPending)).assertEqual('other,question:q:x,view:s:v,view:s:v/custom,view:s:v/form,view:s:v/picked');

      const keepNone = makeDrafts();
      keepDrafts(keepNone, 'view:', []);
      expect(keysOf(keepNone)).assertEqual('other,question:q:x');

      const keepQuestion = makeDrafts();
      keepDrafts(keepQuestion, 'question:', ['view:s:v']);
      expect(keysOf(keepQuestion)).assertEqual(
        'other,view:s:v,view:s:v/custom,view:s:v/form,view:s:v/picked,view:s:v2,view:s:v2/picked');
    });
  });
}
