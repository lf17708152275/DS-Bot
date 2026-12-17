// D-084 对拍：Deep View DSL 编译器 + markdown fence 入口。
//
// 期望值由 `tools/parity/gen-deepview-parity.mjs` 在 Node 24 下**直跑 RN v0.4.12
// 源码**（`ds-bot/src/deep-view/core-lite.js` + `fence-languages.js`）生成，
// `tools/parity/deepview-parity.json` 是唯一来源；本文件只消费机械生成的
// `DeepViewParityData.ets`（与 T052/US9 同一机制，ohosTest 沙箱读不到工作区 JSON）。
//
// 比对口径（D-084）：`state` / `title` / `error` 逐字比对；视图结构用
// `JSON.stringify(shown)` 整串比对（键序由插入顺序保持，RN 与 ArkTS 同源同序）；
// 骨架用 `JSON.stringify(skeletons)` 比对；fence 比对谓词 + 编译成功性 + 视图 JSON。

import { describe, it, expect } from '@ohos/hypium';
import {
  Compiled,
  FenceResult,
  compileDeepUiLang,
  compileDeepViewFence,
  isDeepViewFenceLanguage,
  isDeepViewHtmlFenceLanguage
} from '../../../main/ets/deepview/index';
import { DV_FENCE_CASES, DV_PARITY_CASES, DvFenceCase, DvParityCase } from './DeepViewParityData';

export default function deepViewParityTest() {
  describe('DeepViewParity', () => {
    it('compileDeepUiLangCases', 0, () => {
      expect(DV_PARITY_CASES.length >= 25).assertTrue();
      for (let i = 0; i < DV_PARITY_CASES.length; i += 1) {
        const row: DvParityCase = DV_PARITY_CASES[i];
        const out: Compiled = compileDeepUiLang(row.source, row.strict);
        expect(`${row.name}|${out.state}`).assertEqual(`${row.name}|${row.state}`);
        expect(`${row.name}|${out.title}`).assertEqual(`${row.name}|${row.title}`);
        expect(`${row.name}|${out.error}`).assertEqual(`${row.name}|${row.error}`);
        expect(`${row.name}|${out.shown === undefined ? '' : JSON.stringify(out.shown)}`).assertEqual(`${row.name}|${row.shownJson}`);
        expect(`${row.name}|${out.interactive}`).assertEqual(`${row.name}|${row.interactive}`);
        expect(`${row.name}|${JSON.stringify(out.skeletons)}`).assertEqual(`${row.name}|${row.skeletonsJson}`);
      }
    });

    it('fenceLanguagesAndCompile', 0, () => {
      for (let i = 0; i < DV_FENCE_CASES.length; i += 1) {
        const row: DvFenceCase = DV_FENCE_CASES[i];
        expect(`${row.name}|${isDeepViewFenceLanguage(row.lang)}`).assertEqual(`${row.name}|${row.deep}`);
        expect(`${row.name}|${isDeepViewHtmlFenceLanguage(row.lang)}`).assertEqual(`${row.name}|${row.html}`);
        // 非 deep-view 语言不会走编译器（RN 直接渲染普通代码块 / HTML 提示）。
        if (row.deep) {
          const result: FenceResult = compileDeepViewFence(row.raw);
          expect(`${row.name}|${result.ok}`).assertEqual(`${row.name}|${row.ok}`);
          expect(`${row.name}|${result.title}`).assertEqual(`${row.name}|${row.title}`);
          expect(`${row.name}|${result.view === undefined ? '' : JSON.stringify(result.view)}`).assertEqual(`${row.name}|${row.viewJson}`);
        }
      }
    });
  });
}
