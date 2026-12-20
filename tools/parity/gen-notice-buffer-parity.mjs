// T-E11 对拍期望值生成器：回补窗口缓冲（窗口内入队顺序 / drain 顺序 / 去重 / 窗口外直通）。
//
// 上游把「catchingUp 期间 bufferedLiveNotices.push → 回补完成后按序 drain」写在
// `mobile/src/team/link.ts:512-684` 的闭包里（无法单独 import），本生成器用一份
// **逐语句对照上游**的参考模型产出期望：
//   - 窗口开（`catchingUp=true`）时到达的条目入队；
//   - 窗口外到达的条目即时投递；
//   - drain 按到达顺序出队，同键只留一次（对应上游 `acceptLive` 的 seq 水位 +
//     我方 `NoticeCenter.deliveredKeys`）；
//   - 跨窗口重复由 deliveredKeys 丢弃。
// ETS 侧 `NoticeBufferParity.test.ets` 用 `data/NoticeBuffer.ets` + 同样的 treatedKeys
// 逻辑驱动，逐字段比对。
//
// 产出：`tools/parity/notice-buffer-parity.json` + `entry/src/ohosTest/ets/test/NoticeBufferParityData.ets`

import { writeFileEnsured, etsString } from './lib/upstream.mjs';

const jsonOut = process.argv[2] ?? 'tools/parity/notice-buffer-parity.json';
const etsOut = process.argv[3] ?? 'entry/src/ohosTest/ets/test/NoticeBufferParityData.ets';

function runScenario(ops) {
  let open = false;
  let queue = [];
  const deliveredKeys = new Set();
  const delivered = [];
  const handle = (key) => {
    if (deliveredKeys.has(key)) return;
    deliveredKeys.add(key);
    delivered.push(key);
  };
  for (const op of ops) {
    if (op === 'open') open = true;
    else if (op === 'close') open = false;
    else if (op.startsWith('admit:')) {
      const key = op.slice('admit:'.length);
      if (open) queue.push(key);
      else handle(key);
    } else if (op === 'drain') {
      const unique = [];
      const seen = new Set();
      for (const k of queue) {
        if (seen.has(k)) continue;
        seen.add(k);
        unique.push(k);
      }
      queue = [];
      for (const k of unique) handle(k);
    } else {
      throw new Error('unknown op: ' + op);
    }
  }
  return delivered;
}

const scenarios = [
  { name: 'windowOrder', ops: ['open', 'admit:a', 'admit:b', 'admit:c', 'drain'] },
  { name: 'dedupInWindow', ops: ['open', 'admit:a', 'admit:b', 'admit:a', 'admit:c', 'drain'] },
  { name: 'passThroughClosed', ops: ['admit:x', 'admit:y'] },
  { name: 'mixed', ops: ['admit:a', 'open', 'admit:b', 'admit:c', 'admit:b', 'drain'] },
  { name: 'crossWindowDedup', ops: ['open', 'admit:a', 'drain', 'open', 'admit:a', 'drain'] },
  { name: 'drainTwiceEmpty', ops: ['open', 'admit:a', 'drain', 'drain'] },
  { name: 'twoWindowsSeparate', ops: ['open', 'admit:a', 'close', 'admit:b', 'open', 'admit:c', 'drain', 'drain'] },
];

const cases = scenarios.map(s => ({ name: s.name, ops: s.ops, expected: runScenario(s.ops) }));

const payload = {
  generatedBy: 'tools/parity/gen-notice-buffer-parity.mjs',
  reference: 'mobile/src/team/link.ts:512-684 (catchingUp/bufferedLiveNotices)',
  cases,
};
writeFileEnsured(jsonOut, JSON.stringify(payload, null, 2) + '\n');

const q = etsString;
let ets = `// 由 \`tools/parity/gen-notice-buffer-parity.mjs\` 生成。
// **不要手改**：唯一来源是 \`tools/parity/notice-buffer-parity.json\`。
// 参考模型逐语句对照上游 \`team/link.ts\` 的 catchingUp / bufferedLiveNotices 逻辑。

export class NoticeBufferCase {
  name: string = '';
  ops: string[] = [];
  expected: string[] = [];
}

export const NOTICE_BUFFER_CASES: NoticeBufferCase[] = [
`;
for (const c of cases) {
  ets += `  { name: ${q(c.name)}, ops: [${c.ops.map(q).join(', ')}], expected: [${c.expected.map(q).join(', ')}] },\n`;
}
ets += '];\n';

writeFileEnsured(etsOut, ets);
process.stdout.write(`wrote ${jsonOut} and ${etsOut} (cases${cases.length})\n`);
