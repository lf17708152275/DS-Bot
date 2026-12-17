// D-084 对拍期望值生成器：Deep View DSL 编译器（`compileDeepUiLang` / `checkShownView`）
// 与 markdown fence 入口（`isDeepViewFenceLanguage` / `compileMobileDeepViewFence`）。
//
// 直跑 RN v0.4.12 源码 `ds-bot/src/deep-view/core-lite.js` + `fence-languages.js`，
// 产出 `tools/parity/deepview-parity.json`（唯一来源），并由同一对象机械生成
// `entry/src/ohosTest/ets/test/DeepViewParityData.ets`（与 T052 / US9 同一机制）。
//
// 用法：
//   node tools/parity/gen-deepview-parity.mjs [RN_ROOT] [JSON_OUT] [ETS_OUT]
// 默认：RN_ROOT=E:/ai/ds-bot/DS-Bot，JSON_OUT=tools/parity/deepview-parity.json，
//       ETS_OUT=entry/src/ohosTest/ets/test/DeepViewParityData.ets

import { pathToFileURL } from 'node:url'
import { writeFileSync, mkdirSync } from 'node:fs'
import path from 'node:path'

const rnRoot = process.argv[2] ?? 'E:/ai/ds-bot/DS-Bot'
const jsonOut = process.argv[3] ?? 'tools/parity/deepview-parity.json'
const etsOut = process.argv[4] ?? 'entry/src/ohosTest/ets/test/DeepViewParityData.ets'

const core = await import(pathToFileURL(path.join(rnRoot, 'ds-bot/src/deep-view/core-lite.js')).href)
const fenceLangs = await import(pathToFileURL(path.join(rnRoot, 'ds-bot/src/deep-view/fence-languages.js')).href)

// ------------------------------------------------------------------ DSL 用例
// 语法提醒：组件参数是位置参数 +「最后一个对象字面量」作为具名参数字典；
// 公式值必须嵌在具名字典里（如 `Metric({label: "D", value: {"=": "x * 2"}})`），
// 否则末尾的 `{"=": ...}` 会被当成具名参数字典。
const CASES = [
  ['simple', 'title = "Hello"\nroot = Text("Hello world")', true],
  ['stack-metric', 'root = Stack([Text("Intro"), Metric("Users", 1200)])', true],
  ['table', 'root = Table([Col({key: "name", label: "Name"}), Col({key: "age", label: "Age"})], [["Ann", 31], ["Bob", 24]])', true],
  ['chart-bar', 'root = Chart("bar", ["A", "B"], [Series({name: "S1", values: [3, 5]})])', true],
  ['chart-scatter', 'root = Chart({kind: "scatter", data: [{x: 1, y: 2, c: "a"}], xKey: "x", yKey: "y", colorKey: "c"})', true],
  ['choice-single', 'root = Choice("Pick", [Option({label: "One", value: "one"}), Option({label: "Two", value: "two"})], "one")', true],
  ['choice-multi', 'root = Choice({label: "Pick", options: [Option({label: "One", value: "one"}), Option({label: "Two", value: "two"})], multi: true, value: ["one"]})', true],
  ['form-input', 'root = Form([{id: "a", label: "A", value: "x"}], "Send")', true],
  ['steps', 'root = Steps([Step("One", "done"), Step("Two", "running")])', true],
  ['tabs', 'root = Tabs("L", [Stack({label: "A", children: [Text("a")]}), Stack({label: "B", children: [Text("b")]})])', true],
  ['formula-input', 'root = Stack({children: [Slider({id: "x", label: "X", min: 0, max: 10, value: 5}), Metric({label: "Double", value: {"=": "x * 2"}})]})', true],
  ['let-formula', 'root = Stack({let: {d: "x * 2"}, children: [Slider({id: "x", label: "X", min: 0, max: 10, value: 5}), Metric({label: "D", value: {"=": "d"}})]})', true],
  ['ternary-text', 'root = Text(1 > 0 ? "yes" : "no")', true],
  ['invalid-syntax', 'root = Text(', true],
  ['partial-trunc', 'root = Stack([Text("a"), Text(', false],
  ['partial-trunc-strict', 'root = Stack([Text("a"), Text(', true],
  ['unknown-component', 'root = Frobnicate()', true],
  ['self-ref', 'root = root', true],
  ['dup-id', 'root = Stack({children: [Choice({label: "A", id: "x", options: [Option({label: "One"})]}), Choice({label: "B", id: "x", options: [Option({label: "Two"})]})]})', true],
  ['badge-tone-alias', 'root = Badge("New", "positive")', true],
  ['callout-tone-alias', 'root = Callout("Careful", "warning")', true],
  ['progress', 'root = Progress("Done", 42)', true],
  ['sources', 'root = Sources([Source("Docs", "https://example.com/a")])', true],
  ['image', 'root = Image("https://example.com/a.png", "A")', true],
  ['flow-autolayout', 'root = Flow([{id: "start", label: "Start"}, {id: "end", label: "End"}], [Edge("start", "end")])', true],
  ['math', 'root = Math({mathPoints: [{id: "a", label: "A", x: 0, y: 0}]})', true],
  ['map', 'root = Map({locations: [{id: "home", label: "Home", coordinates: [10, 20]}]})', true],
  ['options', 'root = Options([{label: "Yes"}, {label: "No"}], true)', true],
  ['confirm', 'root = Confirm("Yes")', true],
  ['submit', 'root = Submit("Go")', true],
  ['html', 'root = Html("<b>x</b>", "demo")', true],
  ['tabs-too-few', 'root = Tabs("L", [Stack({label: "A", children: [Text("a")]})])', true],
  ['scatter-forbidden', 'root = Chart({kind: "scatter", categories: ["A"], series: [Series({values: [1]})], data: [{x: 1, y: 2}], xKey: "x", yKey: "y"})', true],
  ['progress-no-max', 'root = Progress({label: "D", value: 5})', true],
  ['row-layout', 'root = Row([Text("L"), Text("R")])', true],
  ['table-bad-columns', 'root = Table([Col({key: "n", label: "N", bogus: 1})], [["a"]])', true],
]

function expectedOf(source, strict) {
  const compiled = core.compileDeepUiLang(source, strict)
  const shown = compiled.shown
  return {
    state: compiled.state,
    // 鸿蒙 `Compiled.title` = shown.title（有展示时）/ lowered.title（partial 无展示时）/ ''
    title: shown ? (shown.title ?? '') : (compiled.title ?? ''),
    error: compiled.error ?? '',
    shownJson: shown ? JSON.stringify(shown.view) : '',
    shownTitle: shown ? (shown.title ?? '') : '',
    interactive: shown ? shown.interactive === true : false,
    skeletonsJson: Array.isArray(compiled.skeletons) ? JSON.stringify(compiled.skeletons) : '[]',
  }
}

const cases = CASES.map(([name, source, strict]) => ({
  name,
  source,
  strict,
  expected: expectedOf(source, strict),
}))

// ------------------------------------------------------------------ fence 用例

// RN `markdown.tsx:compileMobileDeepViewFence` 的逐字复刻（生成端）。
function compileFence(raw) {
  const trimmed = raw.trim()
  if (trimmed === '') return null
  if (trimmed.startsWith('{')) {
    try {
      const payload = JSON.parse(trimmed)
      const hasView = payload !== null && typeof payload === 'object' && !Array.isArray(payload) && Object.hasOwn(payload, 'view')
      const checked = core.checkShownView(hasView ? payload.title : undefined, hasView ? payload.view : payload)
      return 'error' in checked ? null : { title: checked.title, view: checked.view }
    } catch {
      return null
    }
  }
  const compiled = core.compileDeepUiLang(raw, true)
  return compiled.state === 'complete' ? compiled.shown : null
}

const FENCE_CASES = [
  ['dsl-simple', 'deep-view', 'root = Text("hi")'],
  ['dsl-title', 'deepview', 'title = "T"\nroot = Text("hi")'],
  ['dsl-invalid', 'deep-ui', 'root = Text('],
  ['dsl-empty', 'deep_view', '   '],
  ['json-payload', 'deepview', '{"title":"J","view":{"type":"text","text":"hi"}}'],
  ['json-direct-view', 'deepui', '{"type":"text","text":"hi"}'],
  ['json-malformed', 'deep-view', '{oops'],
  ['html-fence', 'deepui-html', 'root = Text("hi")'],
  ['other-fence', 'javascript', 'root = Text("hi")'],
]

const fence = FENCE_CASES.map(([name, lang, raw]) => {
  const deep = fenceLangs.isDeepViewFenceLanguage(lang)
  const html = fenceLangs.isDeepViewHtmlFenceLanguage(lang)
  const compiled = deep ? compileFence(raw) : null
  return {
    name,
    lang,
    raw,
    deep,
    html,
    ok: compiled !== null,
    title: compiled ? (compiled.title ?? '') : '',
    viewJson: compiled ? JSON.stringify(compiled.view) : '',
  }
})

// ------------------------------------------------------------------ 输出

const payload = {
  rnRoot,
  generatedBy: 'tools/parity/gen-deepview-parity.mjs',
  cases,
  fence,
}

mkdirSync(path.dirname(jsonOut), { recursive: true })
writeFileSync(jsonOut, JSON.stringify(payload, null, 2) + '\n')

const q = (value) => JSON.stringify(value)

let ets = `// 由 \`tools/parity/gen-deepview-parity.mjs\` 从 RN v0.4.12 源码机械生成（D-084）。
// **不要手改**：唯一来源是 \`tools/parity/deepview-parity.json\`，重跑生成器即可更新。

export class DvParityCase {
  name: string = '';
  source: string = '';
  strict: boolean = false;
  state: string = '';
  title: string = '';
  error: string = '';
  shownJson: string = '';
  shownTitle: string = '';
  interactive: boolean = false;
  skeletonsJson: string = '[]';
}

export class DvFenceCase {
  name: string = '';
  lang: string = '';
  raw: string = '';
  deep: boolean = false;
  html: boolean = false;
  ok: boolean = false;
  title: string = '';
  viewJson: string = '';
}

export const DV_PARITY_CASES: DvParityCase[] = [
`
for (const item of cases) {
  const e = item.expected
  ets += `  { name: ${q(item.name)}, source: ${q(item.source)}, strict: ${item.strict}, state: ${q(e.state)}, title: ${q(e.title)}, error: ${q(e.error)}, shownJson: ${q(e.shownJson)}, shownTitle: ${q(e.shownTitle)}, interactive: ${e.interactive}, skeletonsJson: ${q(e.skeletonsJson)} },\n`
}
ets += `];

export const DV_FENCE_CASES: DvFenceCase[] = [
`
for (const item of fence) {
  ets += `  { name: ${q(item.name)}, lang: ${q(item.lang)}, raw: ${q(item.raw)}, deep: ${item.deep}, html: ${item.html}, ok: ${item.ok}, title: ${q(item.title)}, viewJson: ${q(item.viewJson)} },\n`
}
ets += `];
`

mkdirSync(path.dirname(etsOut), { recursive: true })
writeFileSync(etsOut, ets)

process.stdout.write(`wrote ${jsonOut} (${cases.length} cases, ${fence.length} fence) and ${etsOut}\n`)
