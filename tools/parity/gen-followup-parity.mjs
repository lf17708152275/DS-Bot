// D-080 对拍期望值生成器：头像角标 + 草稿键/Badge 真值表。
//
// 直跑 RN v0.4.12 源码：
//   - `mobile/src/ui/badge.ts`（import 真实 `ds-bot/src/shared/mark-states.js`）
//   - `mobile/src/screens/chat/draft-state.ts`（剥掉 React Context/hook 头，保留纯函数）
//
// 用法：
//   node tools/parity/gen-followup-parity.mjs [RN_ROOT] [OUT]
//   默认 RN_ROOT = E:/ai/ds-bot/DS-Bot，OUT = stdout。
import { pathToFileURL } from 'node:url'
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { tmpdir } from 'node:os'
import path from 'node:path'

const rnRoot = process.argv[2] ?? 'E:/ai/ds-bot/DS-Bot'
const outPath = process.argv[3]

const badgePath = path.join(rnRoot, 'mobile/src/ui/badge.ts')
const markStatesPath = path.join(rnRoot, 'ds-bot/src/shared/mark-states.js')
const draftPath = path.join(rnRoot, 'mobile/src/screens/chat/draft-state.ts')

const { badgeOf } = await import(pathToFileURL(badgePath).href)
const markStates = await import(pathToFileURL(markStatesPath).href)

// draft-state.ts 只把 React 用在 hook 部分；纯函数段零依赖。剥掉 import 与
// `DraftProvider/useDrafts/usePersistentState/under` 之前的 hook 实现，保留
// clearDrafts/keepDrafts（与 T020 的 US1 生成器同一手法）。
const draftSource = readFileSync(draftPath, 'utf8')
const keepFrom = draftSource.indexOf('const under =')
const pure = draftSource.slice(keepFrom)
const tempDir = path.join(tmpdir(), 'dsbot-followup-parity')
mkdirSync(tempDir, { recursive: true })
const draftTemp = path.join(tempDir, 'draft-state-pure.ts')
writeFileSync(draftTemp, pure)
const draftModule = await import(pathToFileURL(draftTemp).href)

const states = [
  undefined, 'idle', 'thinking', 'searching', 'working', 'sending', 'orbit',
  'done', 'waiting', 'background', 'alert', 'failed', 'replied'
]

// badgeOf({state, waiting, working, main, badge})
const badge = []
for (const state of states) {
  for (const waiting of [false, true]) {
    for (const working of [false, true]) {
      for (const main of [false, true]) {
        for (const flag of [true, false]) {
          const args = { waiting, working, main, badge: flag }
          if (state !== undefined) args.state = state
          badge.push({
            state: state ?? null,
            waiting,
            working,
            main,
            badge: flag,
            out: badgeOf(args)
          })
        }
      }
    }
  }
}

// mark-states.avatarBadge 真值表（含 admin 分支；手机 badgeOf 把它折成 null）
const avatarBadge = []
for (const state of states.filter(s => s !== undefined)) {
  for (const main of [false, true]) {
    for (const admin of [false, true]) {
      for (const flag of [true, false]) {
        avatarBadge.push({
          state, main, admin, badge: flag,
          out: markStates.avatarBadge(state, { main, admin, badge: flag })
        })
      }
    }
  }
}

// 草稿键规则：RN view.tsx:62-63 的 `view:${sessionId}:${identity}`，
// Options/Form 子键 `/picked` `/custom` `/form`（view.tsx:479/480/524）。
const keyCases = [
  ['view', 'sess-1', 'v-1'],
  ['view', 'room:7', 'v-2'],
  ['view', '', ''],
  ['view', '', 'v-3']
].map(([kind, sessionId, identity]) => ({
  kind, sessionId, identity,
  key: identity === '' ? null : `${kind}:${sessionId}:${identity}`,
  picked: identity === '' ? null : `${kind}:${sessionId}:${identity}/picked`,
  custom: identity === '' ? null : `${kind}:${sessionId}:${identity}/custom`,
  form: identity === '' ? null : `${kind}:${sessionId}:${identity}/form`
}))

const base = ['view:s:v', 'view:s:v/picked', 'view:s:v/custom', 'view:s:v/form', 'view:s:v2', 'view:s:v2/picked', 'question:q:x', 'other']
const runDrafts = (fn) => {
  const map = new Map(base.map((k, i) => [k, i]))
  fn(map)
  return [...map.keys()].sort()
}
const draftState = {
  clearView: runDrafts(m => draftModule.clearDrafts(m, 'view:s:v')),
  clearUndefined: runDrafts(m => draftModule.clearDrafts(m, undefined)),
  keepViewPending: runDrafts(m => draftModule.keepDrafts(m, 'view:', ['view:s:v'])),
  keepViewNone: runDrafts(m => draftModule.keepDrafts(m, 'view:', [])),
  keepQuestion: runDrafts(m => draftModule.keepDrafts(m, 'question:', ['view:s:v']))
}

const payload = { rnRoot, badge, avatarBadge, keyCases, draftState }
const text = JSON.stringify(payload, null, 2)
if (outPath) writeFileSync(outPath, text)
else process.stdout.write(text + '\n')
