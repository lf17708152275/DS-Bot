// 由 `tools/parity/gen-deepview-parity.mjs` 从 RN v0.4.12 源码机械生成（D-084）。
// **不要手改**：唯一来源是 `tools/parity/deepview-parity.json`，重跑生成器即可更新。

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
  { name: "simple", source: "title = \"Hello\"\nroot = Text(\"Hello world\")", strict: true, state: "complete", title: "Hello", error: "", shownJson: "{\"type\":\"text\",\"text\":\"Hello world\"}", shownTitle: "Hello", interactive: false, skeletonsJson: "[]" },
  { name: "stack-metric", source: "root = Stack([Text(\"Intro\"), Metric(\"Users\", 1200)])", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"stack\",\"children\":[{\"type\":\"text\",\"text\":\"Intro\"},{\"type\":\"metric\",\"label\":\"Users\",\"value\":1200}]}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "table", source: "root = Table([Col({key: \"name\", label: \"Name\"}), Col({key: \"age\", label: \"Age\"})], [[\"Ann\", 31], [\"Bob\", 24]])", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"table\",\"columns\":[{\"key\":\"name\",\"label\":\"Name\"},{\"key\":\"age\",\"label\":\"Age\"}],\"rows\":[[\"Ann\",31],[\"Bob\",24]]}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "chart-bar", source: "root = Chart(\"bar\", [\"A\", \"B\"], [Series({name: \"S1\", values: [3, 5]})])", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"chart\",\"kind\":\"bar\",\"categories\":[\"A\",\"B\"],\"series\":[{\"name\":\"S1\",\"values\":[3,5]}]}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "chart-scatter", source: "root = Chart({kind: \"scatter\", data: [{x: 1, y: 2, c: \"a\"}], xKey: \"x\", yKey: \"y\", colorKey: \"c\"})", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"chart\",\"kind\":\"scatter\",\"data\":[{\"x\":1,\"y\":2,\"c\":\"a\"}],\"xKey\":\"x\",\"yKey\":\"y\",\"colorKey\":\"c\",\"id\":\"root\"}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "choice-single", source: "root = Choice(\"Pick\", [Option({label: \"One\", value: \"one\"}), Option({label: \"Two\", value: \"two\"})], \"one\")", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"choice\",\"label\":\"Pick\",\"options\":[{\"label\":\"One\",\"value\":\"one\"},{\"label\":\"Two\",\"value\":\"two\"}],\"value\":\"one\",\"id\":\"root\"}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "choice-multi", source: "root = Choice({label: \"Pick\", options: [Option({label: \"One\", value: \"one\"}), Option({label: \"Two\", value: \"two\"})], multi: true, value: [\"one\"]})", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"choice\",\"label\":\"Pick\",\"options\":[{\"label\":\"One\",\"value\":\"one\"},{\"label\":\"Two\",\"value\":\"two\"}],\"multi\":true,\"value\":[\"one\"],\"id\":\"root\"}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "form-input", source: "root = Form([{id: \"a\", label: \"A\", value: \"x\"}], \"Send\")", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"form\",\"fields\":[{\"id\":\"a\",\"label\":\"A\",\"value\":\"x\"}],\"submitLabel\":\"Send\",\"id\":\"root\"}", shownTitle: "", interactive: true, skeletonsJson: "[]" },
  { name: "steps", source: "root = Steps([Step(\"One\", \"done\"), Step(\"Two\", \"running\")])", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"steps\",\"items\":[{\"label\":\"One\",\"status\":\"done\"},{\"label\":\"Two\",\"status\":\"active\"}]}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "tabs", source: "root = Tabs(\"L\", [Stack({label: \"A\", children: [Text(\"a\")]}), Stack({label: \"B\", children: [Text(\"b\")]})])", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"tabs\",\"label\":\"L\",\"children\":[{\"type\":\"stack\",\"label\":\"A\",\"children\":[{\"type\":\"text\",\"text\":\"a\"}]},{\"type\":\"stack\",\"label\":\"B\",\"children\":[{\"type\":\"text\",\"text\":\"b\"}]}]}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "formula-input", source: "root = Stack({children: [Slider({id: \"x\", label: \"X\", min: 0, max: 10, value: 5}), Metric({label: \"Double\", value: {\"=\": \"x * 2\"}})]})", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"stack\",\"children\":[{\"type\":\"slider\",\"id\":\"x\",\"label\":\"X\",\"min\":0,\"max\":10,\"value\":5},{\"type\":\"metric\",\"label\":\"Double\",\"value\":{\"=\":\"x * 2\"}}]}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "let-formula", source: "root = Stack({let: {d: \"x * 2\"}, children: [Slider({id: \"x\", label: \"X\", min: 0, max: 10, value: 5}), Metric({label: \"D\", value: {\"=\": \"d\"}})]})", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"stack\",\"let\":{\"d\":\"x * 2\"},\"children\":[{\"type\":\"slider\",\"id\":\"x\",\"label\":\"X\",\"min\":0,\"max\":10,\"value\":5},{\"type\":\"metric\",\"label\":\"D\",\"value\":{\"=\":\"d\"}}]}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "ternary-text", source: "root = Text(1 > 0 ? \"yes\" : \"no\")", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"text\",\"text\":{\"=\":\"(1 > 0) ? \\\"yes\\\" : \\\"no\\\"\"}}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "invalid-syntax", source: "root = Text(", strict: true, state: "invalid", title: "", error: "no root statement", shownJson: "", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "partial-trunc", source: "root = Stack([Text(\"a\"), Text(", strict: false, state: "partial", title: "", error: "", shownJson: "", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "partial-trunc-strict", source: "root = Stack([Text(\"a\"), Text(", strict: true, state: "invalid", title: "", error: "no root statement", shownJson: "", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "unknown-component", source: "root = Frobnicate()", strict: true, state: "invalid", title: "", error: "unknown component Frobnicate (line 1)", shownJson: "", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "self-ref", source: "root = root", strict: true, state: "invalid", title: "", error: "\"root\" refers to itself (line 1); unknown name root (line 1)", shownJson: "", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "dup-id", source: "root = Stack({children: [Choice({label: \"A\", id: \"x\", options: [Option({label: \"One\"})]}), Choice({label: \"B\", id: \"x\", options: [Option({label: \"Two\"})]})]})", strict: true, state: "invalid", title: "", error: "view.children[1].id: duplicate id \"x\"", shownJson: "", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "badge-tone-alias", source: "root = Badge(\"New\", \"positive\")", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"badge\",\"text\":\"New\",\"tone\":\"good\"}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "callout-tone-alias", source: "root = Callout(\"Careful\", \"warning\")", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"callout\",\"text\":\"Careful\",\"tone\":\"warn\"}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "progress", source: "root = Progress(\"Done\", 42)", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"progress\",\"label\":\"Done\",\"percent\":42}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "sources", source: "root = Sources([Source(\"Docs\", \"https://example.com/a\")])", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"sources\",\"items\":[{\"label\":\"Docs\",\"url\":\"https://example.com/a\"}]}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "image", source: "root = Image(\"https://example.com/a.png\", \"A\")", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"image\",\"src\":\"https://example.com/a.png\",\"alt\":\"A\"}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "flow-autolayout", source: "root = Flow([{id: \"start\", label: \"Start\"}, {id: \"end\", label: \"End\"}], [Edge(\"start\", \"end\")])", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"flow\",\"nodes\":[{\"id\":\"start\",\"label\":\"Start\",\"x\":0,\"y\":0},{\"id\":\"end\",\"label\":\"End\",\"x\":256,\"y\":0}],\"edges\":[{\"source\":\"start\",\"target\":\"end\",\"id\":\"edge_1\"}],\"id\":\"root\"}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "math", source: "root = Math({mathPoints: [{id: \"a\", label: \"A\", x: 0, y: 0}]})", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"math\",\"mathPoints\":[{\"id\":\"a\",\"label\":\"A\",\"x\":0,\"y\":0}],\"id\":\"root\"}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "map", source: "root = Map({locations: [{id: \"home\", label: \"Home\", coordinates: [10, 20]}]})", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"map\",\"locations\":[{\"id\":\"home\",\"label\":\"Home\",\"coordinates\":[10,20]}],\"id\":\"root\"}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "options", source: "root = Options([{label: \"Yes\"}, {label: \"No\"}], true)", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"options\",\"options\":[{\"label\":\"Yes\"},{\"label\":\"No\"}],\"multi\":true,\"id\":\"root\"}", shownTitle: "", interactive: true, skeletonsJson: "[]" },
  { name: "confirm", source: "root = Confirm(\"Yes\")", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"confirm\",\"confirmLabel\":\"Yes\",\"id\":\"root\"}", shownTitle: "", interactive: true, skeletonsJson: "[]" },
  { name: "submit", source: "root = Submit(\"Go\")", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"submit\",\"label\":\"Go\",\"id\":\"root\"}", shownTitle: "", interactive: true, skeletonsJson: "[]" },
  { name: "html", source: "root = Html(\"<b>x</b>\", \"demo\")", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"html\",\"html\":\"<b>x</b>\",\"summary\":\"demo\"}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "tabs-too-few", source: "root = Tabs(\"L\", [Stack({label: \"A\", children: [Text(\"a\")]})])", strict: true, state: "invalid", title: "", error: "view.children: expected 2 to 8 panels; got 1", shownJson: "", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "scatter-forbidden", source: "root = Chart({kind: \"scatter\", categories: [\"A\"], series: [Series({values: [1]})], data: [{x: 1, y: 2}], xKey: \"x\", yKey: \"y\"})", strict: true, state: "invalid", title: "", error: "view.categories: a scatter chart does not take categories", shownJson: "", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "progress-no-max", source: "root = Progress({label: \"D\", value: 5})", strict: true, state: "invalid", title: "", error: "view.max: expected a number with value", shownJson: "", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "row-layout", source: "root = Row([Text(\"L\"), Text(\"R\")])", strict: true, state: "complete", title: "", error: "", shownJson: "{\"type\":\"row\",\"children\":[{\"type\":\"text\",\"text\":\"L\"},{\"type\":\"text\",\"text\":\"R\"}]}", shownTitle: "", interactive: false, skeletonsJson: "[]" },
  { name: "table-bad-columns", source: "root = Table([Col({key: \"n\", label: \"N\", bogus: 1})], [[\"a\"]])", strict: true, state: "invalid", title: "", error: "view.columns[0].bogus: unknown property \"bogus\"; allowed: key, label, format, currency", shownJson: "", shownTitle: "", interactive: false, skeletonsJson: "[]" },
];

export const DV_FENCE_CASES: DvFenceCase[] = [
  { name: "dsl-simple", lang: "deep-view", raw: "root = Text(\"hi\")", deep: true, html: false, ok: true, title: "", viewJson: "{\"type\":\"text\",\"text\":\"hi\"}" },
  { name: "dsl-title", lang: "deepview", raw: "title = \"T\"\nroot = Text(\"hi\")", deep: true, html: false, ok: true, title: "T", viewJson: "{\"type\":\"text\",\"text\":\"hi\"}" },
  { name: "dsl-invalid", lang: "deep-ui", raw: "root = Text(", deep: true, html: false, ok: false, title: "", viewJson: "" },
  { name: "dsl-empty", lang: "deep_view", raw: "   ", deep: true, html: false, ok: false, title: "", viewJson: "" },
  { name: "json-payload", lang: "deepview", raw: "{\"title\":\"J\",\"view\":{\"type\":\"text\",\"text\":\"hi\"}}", deep: true, html: false, ok: true, title: "J", viewJson: "{\"type\":\"text\",\"text\":\"hi\"}" },
  { name: "json-direct-view", lang: "deepui", raw: "{\"type\":\"text\",\"text\":\"hi\"}", deep: true, html: false, ok: true, title: "", viewJson: "{\"type\":\"text\",\"text\":\"hi\"}" },
  { name: "json-malformed", lang: "deep-view", raw: "{oops", deep: true, html: false, ok: false, title: "", viewJson: "" },
  { name: "html-fence", lang: "deepui-html", raw: "root = Text(\"hi\")", deep: false, html: true, ok: false, title: "", viewJson: "" },
  { name: "other-fence", lang: "javascript", raw: "root = Text(\"hi\")", deep: false, html: false, ok: false, title: "", viewJson: "" },
];
