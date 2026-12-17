// 移植自 `deep-view/core/registry.js`：活跃 Deep View 组件、图表种类、退役类型。
//
// 顺序必须与 RN 一致（错误信息里的 `allowed: ...` 按注册顺序列出）。

/** 一个组件的签名。 */
export class ComponentSig {
  type: string = '';
  dslName: string = '';
  params: string[] = [];
  props: string[] = [];
  required: string[] = [];
  category: string = '';
  skeleton: string = '';
  autoId: boolean = false;
  tabular: boolean = false;
  framed: boolean = false;
}

/** DSL 名字 → 类型与位置参数名。 */
export class DslSig {
  type: string = '';
  params: string[] = [];

  static of(type: string, params: string[]): DslSig {
    const sig = new DslSig();
    sig.type = type;
    sig.params = params;
    return sig;
  }
}

function sig(type: string, dslName: string, params: string[], props: string[], required: string[], category: string): ComponentSig {
  const item = new ComponentSig();
  item.type = type;
  item.dslName = dslName;
  item.params = params;
  item.props = props;
  item.required = required;
  item.category = category;
  return item;
}

class Registry {
  sigs: ComponentSig[] = [];

  constructor() {
    this.add(sig('stack', 'Stack', ['children'], ['id', 'children', 'let', 'label'], ['children'], 'layout'));
    this.add(sig('row', 'Row', ['children'], ['id', 'children', 'let', 'label'], ['children'], 'layout'));
    this.add(sig('tabs', 'Tabs', ['label', 'children'], ['id', 'label', 'children'], ['children'], 'container'));
    this.add(sig('text', 'Text', ['text', 'tone'], ['id', 'text', 'tone'], ['text'], 'display'));
    this.add(sig('callout', 'Callout', ['text', 'tone'], ['id', 'text', 'tone'], ['text'], 'display'));
    this.add(sig('badge', 'Badge', ['text', 'tone'], ['id', 'text', 'tone'], ['text'], 'display'));
    const metric = sig('metric', 'Metric', ['label', 'value', 'unit', 'tone', 'caption'],
      ['id', 'label', 'value', 'unit', 'tone', 'caption', 'delta', 'deltaLabel', 'deltaTone', 'trend', 'target'],
      ['label', 'value'], 'display');
    metric.skeleton = 'metric';
    this.add(metric);
    this.add(sig('progress', 'Progress', ['label', 'percent', 'tone'],
      ['id', 'label', 'percent', 'value', 'max', 'valueLabel', 'tone', 'segments', 'variant'],
      ['percent', 'value', 'max', 'segments'], 'display'));
    const table = sig('table', 'Table', ['columns', 'rows', 'caption'],
      ['id', 'columns', 'rows', 'caption', 'sortable', 'highlightRows', 'freezeFirstColumn'],
      ['columns', 'rows'], 'display');
    table.tabular = true;
    table.skeleton = 'rows';
    this.add(table);
    const chart = sig('chart', 'Chart', ['kind', 'categories', 'series', 'unit', 'caption'],
      ['id', 'kind', 'categories', 'series', 'unit', 'caption', 'stacked', 'target', 'annotations', 'data', 'xKey', 'yKey', 'colorKey', 'select'],
      ['categories', 'series'], 'display');
    chart.tabular = true;
    chart.skeleton = 'chart';
    this.add(chart);
    this.add(sig('steps', 'Steps', ['items'], ['id', 'items', 'collapsible'], ['items'], 'display'));
    this.add(sig('sources', 'Sources', ['items'], ['id', 'items', 'numbered'], ['items'], 'display'));
    this.add(sig('image', 'Image', ['src', 'alt', 'caption'], ['id', 'src', 'alt', 'caption'], ['src', 'alt'], 'display'));
    this.add(sig('html', 'Html', ['html', 'summary', 'height'], ['id', 'html', 'summary', 'height'], ['html', 'summary'], 'display'));
    const flow = sig('flow', 'Flow', ['nodes', 'edges', 'caption'],
      ['id', 'nodes', 'edges', 'caption', 'direction', 'groups'], ['nodes'], 'input');
    flow.autoId = true;
    this.add(flow);
    const math = sig('math', 'Math', [],
      ['id', 'mathPoints', 'curves', 'domain', 'range', 'caption', 'panZoom', 'vectors', 'intervals'],
      ['mathPoints'], 'input');
    math.autoId = true;
    math.framed = true;
    this.add(math);
    const map = sig('map', 'Map', [],
      ['id', 'center', 'zoom', 'locations', 'routes', 'caption'], ['locations'], 'input');
    map.autoId = true;
    this.add(map);
    const slider = sig('slider', 'Slider', ['label', 'min', 'max', 'value', 'step', 'unit'],
      ['id', 'label', 'min', 'max', 'step', 'value', 'unit'], ['min', 'max', 'value'], 'input');
    slider.autoId = true;
    slider.framed = true;
    this.add(slider);
    const number = sig('number', 'Number', ['label', 'value', 'min', 'max', 'step', 'unit'],
      ['id', 'label', 'min', 'max', 'step', 'value', 'unit'], ['value'], 'input');
    number.autoId = true;
    number.framed = true;
    this.add(number);
    const choice = sig('choice', 'Choice', ['label', 'options', 'value'],
      ['id', 'label', 'options', 'value', 'multi', 'allowCustom', 'customPlaceholder'], ['options'], 'input');
    choice.autoId = true;
    choice.framed = true;
    this.add(choice);
    const toggle = sig('toggle', 'Toggle', ['label', 'value'], ['id', 'label', 'value'], [], 'input');
    toggle.autoId = true;
    toggle.framed = true;
    this.add(toggle);
    const input = sig('input', 'Input', ['label', 'placeholder', 'value'],
      ['id', 'label', 'placeholder', 'value', 'multiline', 'readOnly', 'maxLength'], ['label'], 'input');
    input.autoId = true;
    input.framed = true;
    this.add(input);
    const options = sig('options', 'Options', ['options', 'multi'],
      ['id', 'options', 'multi', 'allowCustom', 'customPlaceholder'], ['options'], 'answer');
    options.autoId = true;
    options.framed = true;
    this.add(options);
    const confirm = sig('confirm', 'Confirm', ['confirmLabel', 'cancelLabel'],
      ['id', 'confirmLabel', 'cancelLabel'], [], 'answer');
    confirm.autoId = true;
    confirm.framed = true;
    this.add(confirm);
    const form = sig('form', 'Form', ['fields', 'submitLabel', 'cancelLabel'],
      ['id', 'fields', 'submitLabel', 'cancelLabel'], ['fields'], 'answer');
    form.autoId = true;
    form.framed = true;
    this.add(form);
    const submit = sig('submit', 'Submit', ['label'], ['id', 'label'], [], 'answer');
    submit.autoId = true;
    submit.framed = true;
    this.add(submit);
  }

  private add(item: ComponentSig): void {
    this.sigs.push(item);
  }
}

const REGISTRY = new Registry();

function buildComponentList(): string[] {
  const out: string[] = [];
  for (let i = 0; i < REGISTRY.sigs.length; i += 1) {
    out.push(REGISTRY.sigs[i].type);
  }
  return out;
}

function buildDsl(): Map<string, DslSig> {
  const out = new Map<string, DslSig>();
  for (let i = 0; i < REGISTRY.sigs.length; i += 1) {
    const item = REGISTRY.sigs[i];
    out.set(item.dslName, DslSig.of(item.type, item.params));
  }
  return out;
}

function buildProps(): Map<string, string[]> {
  const out = new Map<string, string[]>();
  for (let i = 0; i < REGISTRY.sigs.length; i += 1) {
    out.set(REGISTRY.sigs[i].type, REGISTRY.sigs[i].props);
  }
  return out;
}

function buildRequired(): Map<string, string[]> {
  const out = new Map<string, string[]>();
  for (let i = 0; i < REGISTRY.sigs.length; i += 1) {
    const item = REGISTRY.sigs[i];
    if (item.required.length > 0) {
      out.set(item.type, item.required);
    }
  }
  return out;
}

function buildSkeletons(): Map<string, string> {
  const out = new Map<string, string>();
  for (let i = 0; i < REGISTRY.sigs.length; i += 1) {
    const item = REGISTRY.sigs[i];
    if (item.skeleton !== '') {
      out.set(item.type, item.skeleton);
    }
  }
  return out;
}

function buildByCategory(category: string): string[] {
  const out: string[] = [];
  for (let i = 0; i < REGISTRY.sigs.length; i += 1) {
    const item = REGISTRY.sigs[i];
    if (item.category === category) {
      out.push(item.type);
    }
  }
  return out;
}

function buildCategories(categories: string[]): Set<string> {
  const out = new Set<string>();
  for (let i = 0; i < REGISTRY.sigs.length; i += 1) {
    const item = REGISTRY.sigs[i];
    if (categories.indexOf(item.category) >= 0) {
      out.add(item.type);
    }
  }
  return out;
}

function buildFlag(flag: string): Set<string> {
  const out = new Set<string>();
  for (let i = 0; i < REGISTRY.sigs.length; i += 1) {
    const item = REGISTRY.sigs[i];
    if (flag === 'autoId' && item.autoId) {
      out.add(item.type);
    } else if (flag === 'tabular' && item.tabular) {
      out.add(item.type);
    } else if (flag === 'framed' && item.framed) {
      out.add(item.type);
    }
  }
  return out;
}

function buildCanonical(components: string[]): Map<string, string> {
  const out = new Map<string, string>();
  for (let i = 0; i < components.length; i += 1) {
    out.set(components[i].toLowerCase(), components[i]);
  }
  return out;
}

function buildInputSet(inputs: string[]): Set<string> {
  const out = new Set<string>();
  for (let i = 0; i < inputs.length; i += 1) {
    out.add(inputs[i]);
  }
  return out;
}

export const COMPONENTS: string[] = buildComponentList();
export const DSL_COMPONENTS: Map<string, DslSig> = buildDsl();
export const PROPS: Map<string, string[]> = buildProps();
export const REQUIRED_PROPS: Map<string, string[]> = buildRequired();
export const SKELETON_SHAPES: Map<string, string> = buildSkeletons();
export const LAYOUT_TYPES: string[] = buildByCategory('layout');
export const CONTAINER_TYPES: Set<string> = buildCategories(['layout', 'container']);
export const INPUT_TYPES: string[] = buildByCategory('input');
export const INPUT_SET: Set<string> = buildInputSet(INPUT_TYPES);
export const ANSWER_TYPES: Set<string> = buildCategories(['answer']);
export const NEEDS_AUTO_ID: Set<string> = buildFlag('autoId');
export const TABULAR_TYPES: Set<string> = buildFlag('tabular');
export const FRAMED_TYPES: Set<string> = buildFlag('framed');
export const CANONICAL_TYPE: Map<string, string> = buildCanonical(COMPONENTS);

export const CHART_KINDS: string[] = ['bar', 'hbar', 'line', 'area', 'donut', 'scatter', 'sparkline', 'histogram', 'waterfall'];

export const REMOVED_COMPONENT_TYPES: string[] = [
  'grid', 'accordion', 'wizard', 'carousel', 'gauge', 'compare', 'decision',
  'timeline', 'tree', 'kanban', 'diff', 'entity', 'gallery', 'beforeAfter',
  'calendar', 'mermaid', 'explore', 'rank', 'range', 'rating', 'date',
  'likert', 'actions', 'suggestions', 'quiz', 'flashcard', 'stepper',
];

export const REMOVED_CHART_KINDS: string[] = ['funnel', 'boxplot', 'radar', 'heatmap', 'sankey', 'gantt'];

/** 一个节点是否是输入组件（含 scatter 图表）。 */
export function isInputNode(node: Record<string, Object | null> | undefined): boolean {
  if (node === undefined) {
    return false;
  }
  const type = node['type'];
  if (typeof type !== 'string') {
    return false;
  }
  if (INPUT_SET.has(type as string)) {
    return true;
  }
  return type === 'chart' && node['kind'] === 'scatter';
}
