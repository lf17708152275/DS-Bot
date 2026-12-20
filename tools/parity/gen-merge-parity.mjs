// D-103 回归对拍：`mergeTeamState` 的「live 字段整块替换」语义必须与上游一致。
//
// 直跑上游 `mobile/src/team/mark-state.ts:mergeTeamState`（Node 24 strip-types），
// 覆盖「activity 键消失 / botTails 键消失 / work 清空 / 未带的字段保留 / 全量替换」五类，
// 产出 `tools/parity/merge-parity.json`，由 `MergeParity.test.ets` 断言。
//
// 用法：node tools/parity/gen-merge-parity.mjs [RN_ROOT] [OUT]
import { writeFileSync, mkdirSync } from 'node:fs'
import path from 'node:path'
import { pathToFileURL } from 'node:url'

const rnRoot = process.argv[2] ?? 'E:/ai/ds-bot/DS-Bot'
const out = process.argv[3] ?? path.join('tools/parity', 'merge-parity.json')

const mod = await import(pathToFileURL(path.join(rnRoot, 'mobile/src/team/mark-state.ts')).href)
const mergeTeamState = mod.mergeTeamState

const prevBase = () => ({
  revision: 10,
  bots: [{ id: 'chief', name: 'Chief' }, { id: 'dsh', name: 'DSH' }],
  activity: { chief: 'working', dsh: 'thinking' },
  botTails: { chief: { lastAt: 100, preview: '跑着呢' }, dsh: { lastAt: 90, preview: '旧尾巴' } },
  work: { bots: { chief: { sessionId: 's1', since: 1, roomId: undefined } }, rooms: {}, turns: { chief: 3 } },
})

const cases = []

// 1) live 轮询：Bot 干完活 → activity 里 chief 键消失（必须整块替换掉，不能保留旧值）
{
  const prev = prevBase()
  const next = { revision: 10, unchanged: true, activity: { dsh: 'thinking' } }
  const merged = mergeTeamState(prev, next)
  cases.push({ name: 'activityKeyRemoved', prev, next, expect: { activityKeys: Object.keys(merged.activity ?? {}) } })
}

// 2) live 轮询：会话尾巴消失 → botTails 整块替换
{
  const prev = prevBase()
  const next = { revision: 10, unchanged: true, botTails: { dsh: { lastAt: 95, preview: '新尾巴' } } }
  const merged = mergeTeamState(prev, next)
  cases.push({ name: 'botTailsKeyRemoved', prev, next, expect: { tailKeys: Object.keys(merged.botTails ?? {}) } })
}

// 3) live 轮询：work 清空（bots/rooms 都空）→ 工作中状态必须消失
{
  const prev = prevBase()
  const next = { revision: 10, unchanged: true, work: { bots: {}, rooms: {}, turns: {} } }
  const merged = mergeTeamState(prev, next)
  cases.push({ name: 'workCleared', prev, next, expect: { workBotKeys: Object.keys(merged.work?.bots ?? {}) } })
}

// 4) live 轮询：只有 liveKey（没带任何 live 字段）→ 保留上一份
{
  const prev = prevBase()
  const next = { revision: 10, unchanged: true, liveKey: 'k2' }
  const merged = mergeTeamState(prev, next)
  cases.push({
    name: 'absentFieldsKept',
    prev, next,
    expect: { activityKeys: Object.keys(merged.activity ?? {}), tailKeys: Object.keys(merged.botTails ?? {}) },
  })
}

// 5) 全量应答（unchanged 不为 true）→ 直接采用 next
{
  const prev = prevBase()
  const next = { revision: 11, activity: { dsh: 'idle' }, botTails: {} }
  const merged = mergeTeamState(prev, next)
  cases.push({
    name: 'fullReplaces',
    prev, next,
    expect: { activityKeys: Object.keys(merged.activity ?? {}), tailKeys: Object.keys(merged.botTails ?? {}) },
  })
}

mkdirSync(path.dirname(out), { recursive: true })
const payload = { cases }
writeFileSync(out, `${JSON.stringify(payload, null, 2)}\n`)

// 机械生成 ohosTest 侧的数据文件（唯一期望值来源，避免手抄）。
const dataEts = path.join('entry/src/ohosTest/ets/test', 'MergeParityData.ets')
const literal = JSON.stringify(payload)
  .replace(/\\/g, '\\\\')
  .replace(/'/g, "\\'")
  .replace(/\u2028/g, '\\u2028')
  .replace(/\u2029/g, '\\u2029')
mkdirSync(path.dirname(dataEts), { recursive: true })
writeFileSync(dataEts, [
  '// 由 tools/parity/gen-merge-parity.mjs 机械生成，请勿手改。',
  '// 期望值来源：Node 直跑上游 mobile/src/team/mark-state.ts:mergeTeamState。',
  `export const MERGE_PARITY_JSON: string = '${literal}';`,
  '',
].join('\n'))
console.log(`wrote ${out} (${cases.length} cases) + ${dataEts}`)
