// 移植自 `deep-view/core/views.js`（v0.4.12）：
// - `normalizeView`：把电脑端/DSL 产出的视图 JSON 归一化（类型别名、集合包一层、
//   数值/布尔串折叠、自动 id、表格列键展开、flow 自动布局等）；
// - `validateView` / `checkShownView`：结构校验与公式校验，负责 `invalid` 判定。
//
// **未移植**（见 D-084）：dagre 自动布局分支（core-lite 无 dagre，RN 同场景也走
// 内置排布）、`viewSummary/inputsSummary/answersSummary/validateViewAnswer` 等
// 摘要与答复校验（鸿蒙 ShownView 不需要，属 reply/answer-text 闭包）。
//
// ArkTS 适配：节点是 `Record<string, Object | null>`；ArkTS 禁 `delete`，统一
// `withoutKey` 重建；`Object.entries/fromEntries` 换成显式键循环。

import {
  DvRec,
  DvVal,
  asRec,
  isNum,
  isRec,
  isScalar,
  listOf,
  setProp,
  withoutKey
} from '../DvTypes';
import {
  ANSWER_TYPES,
  CANONICAL_TYPE,
  CHART_KINDS,
  COMPONENTS,
  CONTAINER_TYPES,
  INPUT_TYPES,
  isInputNode,
  LAYOUT_TYPES,
  NEEDS_AUTO_ID,
  PROPS,
  REMOVED_CHART_KINDS,
  REMOVED_COMPONENT_TYPES
} from './Registry';
import {
  compileFormula,
  createScope,
  evaluate,
  FNode,
  isName,
  MATH_CONSTANTS
} from './Formula';

export { CHART_KINDS };

// ------------------------------------------------------------------ 常量

const SINGLE_SERIES_KINDS: Set<string> = buildSet(['donut', 'waterfall', 'histogram']);
const NON_NEGATIVE_KINDS: Set<string> = buildSet(['histogram']);
const VALUE_AXIS_KINDS: Set<string> = buildSet(['bar', 'hbar', 'line', 'area', 'histogram', 'waterfall']);

const TONES: string[] = ['good', 'warn', 'bad', 'accent'];
const TEXT_TONES: string[] = ['muted'];
const CALLOUT_TONES: string[] = ['info', 'good', 'warn', 'bad'];
const BADGE_TONES: string[] = ['neutral', 'good', 'warn', 'bad', 'accent'];
const TABLE_FORMATS: string[] = ['number', 'currency', 'percent', 'badge', 'bar', 'sparkline'];
const STEP_STATUSES: string[] = ['done', 'active', 'pending', 'blocked'];

const INTERACTIVE: Set<string> = ANSWER_TYPES;
const INPUTS: Set<string> = (() => {
  const out = new Set<string>();
  for (let i = 0; i < INPUT_TYPES.length; i += 1) {
    out.add(INPUT_TYPES[i]);
  }
  return out;
})();
const DISPLAY_TYPES: Set<string> = (() => {
  const out = new Set<string>();
  for (let i = 0; i < LAYOUT_TYPES.length; i += 1) {
    out.add(LAYOUT_TYPES[i]);
  }
  const extra = ['text', 'metric', 'table', 'chart', 'progress', 'callout', 'sources', 'steps', 'badge', 'image'];
  for (let i = 0; i < extra.length; i += 1) {
    out.add(extra[i]);
  }
  return out;
})();

const MAX_DEPTH: number = 8;
const MAX_NORMALIZE_DEPTH: number = 64;
const MAX_NODES: number = 64;
const MAX_CHILDREN: number = 16;
const MAX_TEXT: number = 2000;
const MAX_CELL: number = 400;
const MAX_COLUMNS: number = 8;
const MAX_ROWS: number = 50;
const MAX_OPTIONS: number = 8;
const MAX_FIELDS: number = 6;
const MAX_PANELS: number = 8;
const MAX_STEPS: number = 12;
const FIELD_PROPS: string[] = ['id', 'label', 'placeholder', 'value', 'multiline', 'readOnly'];

const TRUSTED_IMAGE: RegExp = new RegExp('^https://[^\\s]+$', 'i');
const WORKSPACE_IMAGE: RegExp = new RegExp('^(?![/\\\\])(?!.*(?:^|/)\\.\\.(?:/|$))[A-Za-z0-9._-][A-Za-z0-9._/-]*\\.(?:png|jpe?g|gif|webp|avif)$', 'i');

const RESERVED: Set<string> = buildSet(['true', 'false']);
const FORBIDDEN_PROPS: Set<string> = buildSet(['__proto__', 'constructor', 'prototype']);

export const VIEW_BYTE_LIMIT: number = 8192;


const NUMERIC: string[] = ['value', 'percent', 'min', 'max', 'step', 'height'];

const METRIC_TONE_ALIASES: Map<string, string> = buildAliases([
  ['success', 'good'], ['positive', 'good'], ['ok', 'good'],
  ['warning', 'warn'], ['caution', 'warn'],
  ['error', 'bad'], ['danger', 'bad'], ['critical', 'bad'], ['negative', 'bad'],
  ['info', 'accent'], ['primary', 'accent'], ['highlight', 'accent']
]);
const CALLOUT_TONE_ALIASES: Map<string, string> = buildAliases([
  ['neutral', 'info'], ['accent', 'info'], ['primary', 'info'], ['default', 'info'], ['note', 'info'], ['tip', 'info'],
  ['success', 'good'], ['positive', 'good'], ['ok', 'good'],
  ['warning', 'warn'], ['caution', 'warn'],
  ['error', 'bad'], ['danger', 'bad'], ['critical', 'bad']
]);
const FLOW_TONE_ALIASES: Map<string, string> = buildAliases([
  ['good', 'success'], ['positive', 'success'], ['ok', 'success'],
  ['info', 'accent'], ['primary', 'accent'], ['highlight', 'accent'],
  ['warning', 'warn'], ['caution', 'warn'],
  ['error', 'bad'], ['danger', 'bad'], ['critical', 'bad'],
  ['default', 'neutral'], ['muted', 'neutral']
]);
const CHART_KIND_ALIASES: Map<string, string> = buildAliases([
  ['pie', 'donut'], ['column', 'bar'], ['vertical', 'bar'],
  ['horizontal', 'hbar'], ['horizontal-bar', 'hbar'], ['bar-horizontal', 'hbar']
]);
const STEP_STATUS_ALIASES: Map<string, string> = buildAliases([
  ['completed', 'done'], ['complete', 'done'], ['success', 'done'], ['finished', 'done'],
  ['running', 'active'], ['in_progress', 'active'], ['in-progress', 'active'], ['current', 'active'], ['ongoing', 'active'],
  ['todo', 'pending'], ['waiting', 'pending'], ['queued', 'pending'],
  ['error', 'blocked'], ['failed', 'blocked']
]);


const FLOW_NODE_WIDTH: number = 180;
const FLOW_NODE_HEIGHT: number = 64;
const FLOW_GROUP_PADDING: number = 26;
const FLOW_GROUP_LABEL: number = 20;

function buildSet(items: string[]): Set<string> {
  const out = new Set<string>();
  for (let i = 0; i < items.length; i += 1) {
    out.add(items[i]);
  }
  return out;
}

function buildAliases(pairs: string[][]): Map<string, string> {
  const out = new Map<string, string>();
  for (let i = 0; i < pairs.length; i += 1) {
    out.set(pairs[i][0], pairs[i][1]);
  }
  return out;
}

// ------------------------------------------------------------------ 小工具

function quoted(value: DvVal): string {
  const text = JSON.stringify(value);
  return text === undefined ? 'undefined' : text;
}

function allowed(list: string[]): string {
  return list.join(', ');
}

function includesValue(value: DvVal, list: string[]): boolean {
  if (typeof value !== 'string') {
    return false;
  }
  return list.indexOf(value as string) >= 0;
}

function hasOwnKey(rec: DvRec, key: string): boolean {
  return Object.keys(rec).indexOf(key) >= 0;
}

function arrayHas(list: DvVal[], value: DvVal): boolean {
  for (let i = 0; i < list.length; i += 1) {
    if (list[i] === value) {
      return true;
    }
  }
  return false;
}

function utf8Length(text: string): number {
  let bytes = 0;
  for (let i = 0; i < text.length; i += 1) {
    const code = text.charCodeAt(i);
    if (code < 0x80) {
      bytes += 1;
    } else if (code < 0x800) {
      bytes += 2;
    } else if (code >= 0xd800 && code <= 0xdbff) {
      bytes += 4;
      i += 1;
    } else {
      bytes += 3;
    }
  }
  return bytes;
}

/** `{ "=": "a * b" }`：由 inputs 算出的值。 */
export function isFormula(value: DvVal | undefined): boolean {
  if (!isRec(value)) {
    return false;
  }
  const rec = asRec(value);
  const keys = Object.keys(rec);
  return keys.length === 1 && keys[0] === '=' && rec['='] !== undefined;
}

export function viewBytes(title: string | undefined, view: DvVal | undefined): number {
  const viewText = JSON.stringify(view);
  const body = (viewText === undefined ? '' : viewText) + (title === undefined || title === null ? '' : title);
  return utf8Length(body);
}

function numeric(value: DvVal): DvVal {
  if (typeof value === 'string' && (value as string).trim() !== '') {
    const parsed = Number(value as string);
    if (!Number.isNaN(parsed)) {
      return parsed;
    }
  }
  return value;
}

function asArrayValue(value: DvVal): DvVal {
  return isRec(value) ? [value] : value;
}

function booleanValue(value: DvVal): DvVal {
  if (typeof value === 'string') {
    const trimmed = (value as string).trim();
    if (trimmed.toLowerCase() === 'true') {
      return true;
    }
    if (trimmed.toLowerCase() === 'false') {
      return false;
    }
  }
  return value;
}

function coordinatePair(value: DvVal): DvVal {
  if (Array.isArray(value) && (value as (Object | null)[]).length === 2) {
    const list = value as (Object | null)[];
    return [numeric(list[0]), numeric(list[1])];
  }
  return value;
}

type FieldFn = (value: DvVal) => DvVal;

function mapProps(item: DvVal, fields: Map<string, FieldFn>): DvVal {
  if (!isRec(item)) {
    return item;
  }
  const rec = asRec(item);
  if (hasOwnKey(rec, '__proto__')) {
    return item;
  }
  const next: DvRec = {};
  const keys = Object.keys(rec);
  for (let i = 0; i < keys.length; i += 1) {
    const fn = fields.get(keys[i]);
    setProp(next, keys[i], fn === undefined ? rec[keys[i]] : (fn as FieldFn)(rec[keys[i]]));
  }
  return next;
}

function safeIdentifier(raw: DvVal, fallbackPrefix: string, used: Set<string> | undefined): string {
  let cleaned = '';
  if (typeof raw === 'string') {
    cleaned = (raw as string).trim();
    cleaned = cleaned.replace(new RegExp('[^A-Za-z0-9_]+', 'g'), '_');
    cleaned = cleaned.replace(new RegExp('^(\\d)'), '_$1');
    cleaned = cleaned.replace(new RegExp('^_+$'), '');
  }
  let candidate = cleaned !== '' && isSafeId(cleaned) ? cleaned : fallbackPrefix;
  if (used !== undefined) {
    let suffix = 2;
    const base = candidate;
    while (used.has(candidate) || !isSafeId(candidate)) {
      candidate = `${base}_${suffix}`;
      suffix += 1;
    }
    used.add(candidate);
  }
  return candidate;
}

function isSafeId(value: DvVal): boolean {
  return isName(value) && !RESERVED.has(value as string) && !FORBIDDEN_PROPS.has(value as string);
}

function minOf(values: number[]): number {
  let best = values[0];
  for (let i = 1; i < values.length; i += 1) {
    best = Math.min(best, values[i]);
  }
  return best;
}

function maxOf(values: number[]): number {
  let best = values[0];
  for (let i = 1; i < values.length; i += 1) {
    best = Math.max(best, values[i]);
  }
  return best;
}

// ------------------------------------------------------------------ flow 分组

class FlowGroup {
  id: string = '';
  label: string = '';
  nodes: string[] = [];
  hasBox: boolean = false;
  x: number = 0;
  y: number = 0;
  width: number = 0;
  height: number = 0;
}

class FlowPlacement {
  nodes: DvVal = null;
  groups: FlowGroup[] = [];
}

function flowGroupsOf(nodes: DvVal, declared: DvVal): FlowGroup[] {
  const out: FlowGroup[] = [];
  if (!Array.isArray(declared) || (declared as (Object | null)[]).length === 0) {
    return out;
  }
  const declaredList = declared as (Object | null)[];
  const groups = new Map<string, FlowGroup>();
  for (let i = 0; i < declaredList.length; i += 1) {
    const group = declaredList[i];
    if (!isRec(group)) {
      continue;
    }
    const rec = asRec(group);
    const id = rec['id'];
    if (typeof id !== 'string' || id === '') {
      continue;
    }
    const item = new FlowGroup();
    item.id = id as string;
    item.label = typeof rec['label'] === 'string' ? rec['label'] as string : item.id;
    groups.set(item.id, item);
  }
  const member = new Set<string>();
  for (let i = 0; i < declaredList.length; i += 1) {
    const group = declaredList[i];
    if (!isRec(group)) {
      continue;
    }
    const rec = asRec(group);
    const id = rec['id'];
    if (typeof id !== 'string' || id === '') {
      continue;
    }
    const target = groups.get(id as string) as FlowGroup;
    const ids = listOf(rec, 'nodes');
    if (ids !== undefined) {
      for (let j = 0; j < ids.length; j += 1) {
        const nodeId = ids[j];
        if (typeof nodeId !== 'string' || nodeId === '') {
          continue;
        }
        target.nodes.push(nodeId as string);
        member.add(nodeId as string);
      }
    }
  }
  const nodeList = Array.isArray(nodes) ? nodes as (Object | null)[] : [];
  for (let i = 0; i < nodeList.length; i += 1) {
    const item = nodeList[i];
    if (!isRec(item)) {
      continue;
    }
    const rec = asRec(item);
    const id = rec['id'];
    const groupId = rec['group'];
    if (typeof id !== 'string' || typeof groupId !== 'string' || member.has(id as string)) {
      continue;
    }
    const target = groups.get(groupId as string);
    if (target === undefined) {
      continue;
    }
    target.nodes.push(id as string);
    member.add(id as string);
  }
  groups.forEach((group: FlowGroup) => {
    if (group.nodes.length > 0) {
      out.push(group);
    }
  });
  return out;
}

function flowGroupBoxes(groups: FlowGroup[], nodes: DvVal): FlowGroup[] {
  if (groups.length === 0) {
    return groups;
  }
  const nodeList = Array.isArray(nodes) ? nodes as (Object | null)[] : [];
  const byId = new Map<string, DvRec>();
  for (let i = 0; i < nodeList.length; i += 1) {
    if (!isRec(nodeList[i])) {
      continue;
    }
    const rec = asRec(nodeList[i]);
    const id = rec['id'];
    if (typeof id === 'string') {
      byId.set(id as string, rec);
    }
  }
  const out: FlowGroup[] = [];
  for (let i = 0; i < groups.length; i += 1) {
    const group = groups[i];
    const members: DvRec[] = [];
    for (let j = 0; j < group.nodes.length; j += 1) {
      const node = byId.get(group.nodes[j]);
      if (node !== undefined && isNum(node['x']) && isNum(node['y'])) {
        members.push(node);
      }
    }
    if (members.length === 0) {
      out.push(group);
      continue;
    }
    const xs: number[] = [];
    const ys: number[] = [];
    for (let j = 0; j < members.length; j += 1) {
      xs.push(members[j]['x'] as number);
      ys.push(members[j]['y'] as number);
    }
    const boxed = new FlowGroup();
    boxed.id = group.id;
    boxed.label = group.label;
    boxed.nodes = group.nodes;
    boxed.hasBox = true;
    const x = minOf(xs) - FLOW_GROUP_PADDING;
    const y = minOf(ys) - FLOW_GROUP_PADDING - FLOW_GROUP_LABEL;
    boxed.x = Math.round(x);
    boxed.y = Math.round(y);
    boxed.width = Math.round(maxOf(xs) + FLOW_NODE_WIDTH + FLOW_GROUP_PADDING - x);
    boxed.height = Math.round(maxOf(ys) + FLOW_NODE_HEIGHT + FLOW_GROUP_PADDING - y);
    out.push(boxed);
  }
  return out;
}

function flowGroupToRec(group: FlowGroup): DvRec {
  const out: DvRec = {};
  setProp(out, 'id', group.id);
  setProp(out, 'label', group.label);
  const nodes: (Object | null)[] = [];
  for (let i = 0; i < group.nodes.length; i += 1) {
    nodes.push(group.nodes[i]);
  }
  setProp(out, 'nodes', nodes);
  if (group.hasBox) {
    setProp(out, 'x', group.x);
    setProp(out, 'y', group.y);
    setProp(out, 'width', group.width);
    setProp(out, 'height', group.height);
  }
  return out;
}

function cloneNodeWithPosition(node: DvRec, x: number, y: number): DvRec {
  const out: DvRec = {};
  const keys = Object.keys(node);
  for (let i = 0; i < keys.length; i += 1) {
    out[keys[i]] = node[keys[i]];
  }
  setProp(out, 'x', x);
  setProp(out, 'y', y);
  return out;
}

/**
 * RN `autoLayoutFlow` 的 **无 dagre 分支**（core-lite 的 dagreLib 恒为 null）：
 * 按入度做 rank，再按 rank 摆 x/y。dagre 分支未移植（见 D-084）。
 */
function autoLayoutFlow(nodes: DvVal, edges: DvVal, direction: DvVal, groups: FlowGroup[]): FlowPlacement {
  const placement = new FlowPlacement();
  placement.nodes = nodes;
  placement.groups = flowGroupBoxes(groups, nodes);
  if (!Array.isArray(nodes)) {
    return placement;
  }
  const nodeList = nodes as (Object | null)[];
  if (nodeList.length === 0) {
    return placement;
  }
  for (let i = 0; i < nodeList.length; i += 1) {
    if (!isRec(nodeList[i])) {
      return placement;
    }
  }
  let allMissing = true;
  let allZero = nodeList.length > 1;
  let anyBothMissing = false;
  for (let i = 0; i < nodeList.length; i += 1) {
    const rec = asRec(nodeList[i]);
    if (!(rec['x'] === undefined && rec['y'] === undefined)) {
      allMissing = false;
    }
    if (!(rec['x'] === 0 && rec['y'] === 0)) {
      allZero = false;
    }
    if (rec['x'] === undefined && rec['y'] === undefined) {
      anyBothMissing = true;
    }
  }
  if (!allMissing && !allZero && !anyBothMissing) {
    return placement;
  }

  const ids: string[] = [];
  const indexById = new Map<string, number>();
  for (let i = 0; i < nodeList.length; i += 1) {
    const id = asRec(nodeList[i])['id'];
    const text = typeof id === 'string' ? id as string : '';
    ids.push(text);
    indexById.set(text, i);
  }
  const outgoing: number[][] = [];
  const indegree: number[] = [];
  for (let i = 0; i < nodeList.length; i += 1) {
    outgoing.push([]);
    indegree.push(0);
  }
  if (Array.isArray(edges)) {
    const edgeList = edges as (Object | null)[];
    for (let i = 0; i < edgeList.length; i += 1) {
      if (!isRec(edgeList[i])) {
        continue;
      }
      const edge = asRec(edgeList[i]);
      const u = indexById.get(edge['source'] as string);
      const v = indexById.get(edge['target'] as string);
      if (u === undefined || v === undefined || u === v) {
        continue;
      }
      outgoing[u].push(v);
      indegree[v] += 1;
    }
  }
  const rank: number[] = [];
  const remaining: number[] = [];
  const settled: boolean[] = [];
  for (let i = 0; i < nodeList.length; i += 1) {
    rank.push(0);
    remaining.push(indegree[i]);
    settled.push(false);
  }
  let processed = 0;
  while (processed < nodeList.length) {
    const queue: number[] = [];
    for (let index = 0; index < nodeList.length; index += 1) {
      if (!settled[index] && remaining[index] <= 0) {
        queue.push(index);
      }
    }
    if (queue.length === 0) {
      let next = -1;
      for (let index = 0; index < nodeList.length; index += 1) {
        if (!settled[index]) {
          next = index;
          break;
        }
      }
      if (next >= 0) {
        queue.push(next);
      }
    }
    for (let q = 0; q < queue.length; q += 1) {
      const u = queue[q];
      settled[u] = true;
      processed += 1;
      const targets = outgoing[u];
      for (let t = 0; t < targets.length; t += 1) {
        const v = targets[t];
        if (!settled[v]) {
          rank[v] = Math.max(rank[v], Math.min(nodeList.length - 1, rank[u] + 1));
        }
        remaining[v] -= 1;
      }
    }
  }
  let rankdir = 'LR';
  if (direction === 'LR' || direction === 'TB') {
    rankdir = direction as string;
  } else {
    rankdir = maxOf(rank) >= 4 ? 'TB' : 'LR';
  }

  const byRank = new Map<number, number[]>();
  for (let index = 0; index < nodeList.length; index += 1) {
    const key = rank[index];
    const existing = byRank.get(key);
    if (existing === undefined) {
      byRank.set(key, [index]);
    } else {
      existing.push(index);
    }
  }
  const placed: (Object | null)[] = [];
  for (let index = 0; index < nodeList.length; index += 1) {
    const item = asRec(nodeList[index]);
    const needs = allMissing || allZero || (item['x'] === undefined && item['y'] === undefined);
    if (!needs) {
      placed.push(item);
      continue;
    }
    const col = rank[index];
    const atRank = byRank.get(col);
    let row = 0;
    if (atRank !== undefined) {
      row = atRank.indexOf(index);
    }
    const x = rankdir === 'TB' ? row * (FLOW_NODE_WIDTH + 44) : col * (FLOW_NODE_WIDTH + 76);
    const y = rankdir === 'TB' ? col * (FLOW_NODE_HEIGHT + 76) : row * (FLOW_NODE_HEIGHT + 44);
    placed.push(cloneNodeWithPosition(item, x, y));
  }
  placement.nodes = placed;
  placement.groups = flowGroupBoxes(groups, placed);
  return placement;
}

// ------------------------------------------------------------------ 归一化

class NormState {
  seq: number = 0;
  ids: Set<string> = new Set<string>();
  nesting: number = 0;
}

class Collections {
  keys: string[] = [];
}

function collectionKeys(type: string, kind: DvVal): string[] {
  if (CONTAINER_TYPES.has(type)) {
    return ['children'];
  }
  if (type === 'table') {
    return ['columns', 'rows'];
  }
  if (type === 'chart') {
    return kind === 'scatter' ? ['data'] : ['categories', 'series', 'annotations'];
  }
  if (type === 'steps' || type === 'sources') {
    return ['items'];
  }
  if (type === 'flow') {
    return ['nodes', 'edges', 'groups'];
  }
  if (type === 'math') {
    return ['mathPoints', 'curves', 'vectors', 'intervals'];
  }
  if (type === 'progress') {
    return ['segments'];
  }
  if (type === 'map') {
    return ['locations', 'routes'];
  }
  if (type === 'choice' || type === 'options') {
    return ['options'];
  }
  if (type === 'form') {
    return ['fields'];
  }
  return [];
}

function normalizeBadgeCell(cell: DvVal): DvVal {
  if (!isRec(cell)) {
    return cell;
  }
  const rec = asRec(cell);
  const typeValue = rec['type'];
  const type = typeof typeValue === 'string' ? CANONICAL_TYPE.get((typeValue as string).trim().toLowerCase()) : undefined;
  if (type !== 'badge') {
    return cell;
  }
  const next: DvRec = {};
  const keys = Object.keys(rec);
  for (let i = 0; i < keys.length; i += 1) {
    const key = keys[i];
    if (key === 'type') {
      setProp(next, 'type', 'badge');
    } else if (key === 'text' && isScalar(rec[key]) && typeof rec[key] !== 'string') {
      setProp(next, 'text', String(rec[key]));
    } else if (key === 'tone' && typeof rec[key] === 'string') {
      const tone = (rec[key] as string).trim().toLowerCase();
      setProp(next, 'tone', METRIC_TONE_ALIASES.has(tone) ? METRIC_TONE_ALIASES.get(tone) as string : tone);
    } else {
      setProp(next, key, rec[key]);
    }
  }
  return next;
}

function normalizeComponent(input: DvRec, depth: number, state: NormState): DvRec {
  let out = input;
  if (hasOwnKey(out, '__proto__')) {
    return out;
  }
  const rawType = out['type'];
  const raw = typeof rawType === 'string' ? (rawType as string).trim() : rawType;
  const type = typeof raw === 'string' ? (CANONICAL_TYPE.has((raw as string).toLowerCase()) ? CANONICAL_TYPE.get((raw as string).toLowerCase()) as string : (raw as string).toLowerCase()) : raw;
  if (type !== out['type']) {
    setProp(out, 'type', type);
  }
  if (typeof type !== 'string' || COMPONENTS.indexOf(type as string) < 0) {
    return out;
  }
  const typeName = type as string;

  if (typeName === 'chart' && typeof out['kind'] === 'string') {
    const foldedKind = (out['kind'] as string).trim().toLowerCase();
    setProp(out, 'kind', CHART_KIND_ALIASES.has(foldedKind) ? CHART_KIND_ALIASES.get(foldedKind) as string : foldedKind);
  }

  const collections = collectionKeys(typeName, out['kind']);
  for (let i = 0; i < collections.length; i += 1) {
    const key = collections[i];
    if (out[key] !== undefined) {
      setProp(out, key, asArrayValue(out[key]));
    }
  }

  const numericKeys = ['delta', 'target'];
  for (let i = 0; i < numericKeys.length; i += 1) {
    if (out[numericKeys[i]] !== undefined) {
      setProp(out, numericKeys[i], numeric(out[numericKeys[i]]));
    }
  }
  const booleanKeys = ['stacked', 'sortable', 'freezeFirstColumn', 'numbered', 'collapsible', 'panZoom'];
  for (let i = 0; i < booleanKeys.length; i += 1) {
    if (out[booleanKeys[i]] !== undefined) {
      setProp(out, booleanKeys[i], booleanValue(out[booleanKeys[i]]));
    }
  }
  if (Array.isArray(out['trend'])) {
    setProp(out, 'trend', mapNumericList(out['trend']));
  }
  if (Array.isArray(out['highlightRows'])) {
    setProp(out, 'highlightRows', mapNumericList(out['highlightRows']));
  }

  if (typeof out['title'] === 'string') {
    const trimmed = (out['title'] as string).trim();
    out = withoutKey(out, 'title');
    const props = PROPS.get(typeName);
    if (depth > 0 && trimmed !== '') {
      if (props !== undefined && props.indexOf('label') >= 0 && out['label'] === undefined) {
        setProp(out, 'label', trimmed);
      } else if (props !== undefined && props.indexOf('caption') >= 0 && out['caption'] === undefined) {
        setProp(out, 'caption', trimmed);
      }
    }
  }

  if (typeof out['tone'] === 'string') {
    if (typeName === 'metric' || typeName === 'progress') {
      if (out['tone'] === 'neutral' || out['tone'] === 'default') {
        out = withoutKey(out, 'tone');
      } else if (METRIC_TONE_ALIASES.has(out['tone'] as string)) {
        setProp(out, 'tone', METRIC_TONE_ALIASES.get(out['tone'] as string) as string);
      }
    } else if (typeName === 'callout') {
      if (CALLOUT_TONE_ALIASES.has(out['tone'] as string)) {
        setProp(out, 'tone', CALLOUT_TONE_ALIASES.get(out['tone'] as string) as string);
      }
    } else if (typeName === 'text') {
      if (out['tone'] === 'default' || out['tone'] === 'neutral') {
        out = withoutKey(out, 'tone');
      } else if (out['tone'] === 'secondary' || out['tone'] === 'subtle') {
        setProp(out, 'tone', 'muted');
      }
    } else if (typeName === 'badge') {
      const tone = (out['tone'] as string).trim().toLowerCase();
      setProp(out, 'tone', METRIC_TONE_ALIASES.has(tone) ? METRIC_TONE_ALIASES.get(tone) as string : tone);
    }
  }

  const needsAutoId = NEEDS_AUTO_ID.has(typeName) || (typeName === 'chart' && out['kind'] === 'scatter');
  if (needsAutoId) {
    const prefix = typeName === 'chart' ? 'scatter' : typeName;
    const id = out['id'];
    if (id === undefined) {
      state.seq += 1;
      setProp(out, 'id', safeIdentifier('', `${prefix}_${state.seq}`, state.ids));
    } else if (typeof id === 'string' && (id as string).trim() !== '' && !isName(id) && !RESERVED.has(id as string)) {
      state.seq += 1;
      setProp(out, 'id', safeIdentifier(id, `${prefix}_${state.seq}`, state.ids));
    } else if (typeof id === 'string' && isName(id)) {
      state.ids.add(id as string);
    }
  } else if (INPUTS.has(typeName) && typeof out['id'] === 'string' && (out['id'] as string).trim() !== ''
    && !isName(out['id']) && !RESERVED.has(out['id'] as string)) {
    state.seq += 1;
    setProp(out, 'id', safeIdentifier(out['id'], `${typeName}_${state.seq}`, state.ids));
  }

  if ((typeName === 'text' || typeName === 'callout' || typeName === 'badge')
    && isScalar(out['text']) && typeof out['text'] !== 'string') {
    setProp(out, 'text', String(out['text']));
  }
  const stringKeys = ['label', 'caption', 'unit'];
  for (let i = 0; i < stringKeys.length; i += 1) {
    if (isScalar(out[stringKeys[i]]) && typeof out[stringKeys[i]] !== 'string') {
      setProp(out, stringKeys[i], String(out[stringKeys[i]]));
    }
  }
  const inputTypes = ['slider', 'number', 'choice', 'toggle', 'input'];
  if (inputTypes.indexOf(typeName) >= 0 && out['label'] === undefined && typeof out['id'] === 'string') {
    setProp(out, 'label', out['id']);
  }

  if (typeName === 'choice' || typeName === 'options') {
    if (out['multi'] !== undefined) {
      setProp(out, 'multi', booleanValue(out['multi']));
    }
    if (out['allowCustom'] !== undefined) {
      setProp(out, 'allowCustom', booleanValue(out['allowCustom']));
    }
    if (isScalar(out['customPlaceholder']) && typeof out['customPlaceholder'] !== 'string') {
      setProp(out, 'customPlaceholder', String(out['customPlaceholder']));
    }
    if (Array.isArray(out['options'])) {
      setProp(out, 'options', normalizeOptions(out['options'], typeName));
    }
    if (typeName === 'choice' && out['multi'] === true && Array.isArray(out['value'])) {
      setProp(out, 'value', mapNumericList(out['value']));
    }
  }
  if (typeName === 'toggle' && out['value'] !== undefined) {
    setProp(out, 'value', booleanValue(out['value']));
  }

  if (typeName === 'table') {
    normalizeTable(out, state);
  } else if (typeName === 'chart') {
    out = normalizeChart(out);
  } else if (typeName === 'progress' && Array.isArray(out['segments'])) {
    const segments = out['segments'] as (Object | null)[];
    const mapped: (Object | null)[] = [];
    const fields = new Map<string, FieldFn>();
    fields.set('value', (value: DvVal): DvVal => numeric(value));
    for (let i = 0; i < segments.length; i += 1) {
      mapped.push(mapProps(segments[i], fields));
    }
    setProp(out, 'segments', mapped);
  } else if (typeName === 'steps' && Array.isArray(out['items'])) {
    setProp(out, 'items', normalizeSteps(out['items']));
  } else if (typeName === 'math') {
    normalizeMath(out);
  } else if (typeName === 'flow') {
    normalizeFlow(out);
  } else if (typeName === 'map') {
    normalizeMap(out);
  } else if (typeName === 'input') {
    if (out['multiline'] !== undefined) {
      setProp(out, 'multiline', booleanValue(out['multiline']));
    }
    if (out['readOnly'] !== undefined) {
      setProp(out, 'readOnly', booleanValue(out['readOnly']));
    }
    if (out['maxLength'] !== undefined) {
      setProp(out, 'maxLength', numeric(out['maxLength']));
    }
    if (isScalar(out['value']) && typeof out['value'] !== 'string') {
      setProp(out, 'value', String(out['value']));
    }
  } else if (typeName === 'form' && Array.isArray(out['fields'])) {
    setProp(out, 'fields', normalizeFields(out['fields']));
  } else if (typeName === 'image') {
    if (isScalar(out['alt']) && typeof out['alt'] !== 'string') {
      setProp(out, 'alt', String(out['alt']));
    }
  }

  if (DISPLAY_TYPES.has(typeName) && !(typeName === 'chart' && out['kind'] === 'scatter')) {
    const props = PROPS.get(typeName);
    const keys = Object.keys(out);
    const kept: DvRec = {};
    for (let i = 0; i < keys.length; i += 1) {
      const key = keys[i];
      if (key === 'type' || (props !== undefined && props.indexOf(key) >= 0) || FORBIDDEN_PROPS.has(key)) {
        kept[key] = out[key];
      }
    }
    out = kept;
  }
  return out;
}

function mapNumericList(value: DvVal): (Object | null)[] {
  const out: (Object | null)[] = [];
  if (Array.isArray(value)) {
    const list = value as (Object | null)[];
    for (let i = 0; i < list.length; i += 1) {
      out.push(numeric(list[i]));
    }
  }
  return out;
}

function normalizeOptions(value: DvVal, type: string): DvVal {
  const out: (Object | null)[] = [];
  const list = value as (Object | null)[];
  for (let i = 0; i < list.length; i += 1) {
    const option = list[i];
    if (isScalar(option)) {
      const cell: DvRec = {};
      setProp(cell, 'label', String(option));
      if (type === 'choice') {
        setProp(cell, 'value', numeric(option));
      }
      out.push(cell);
      continue;
    }
    if (!isRec(option)) {
      out.push(option);
      continue;
    }
    const rec = asRec(option);
    const next: DvRec = {};
    const keys = Object.keys(rec);
    for (let j = 0; j < keys.length; j += 1) {
      const key = keys[j];
      if ((key === 'title' || key === 'name' || key === 'text') && rec['label'] === undefined) {
        setProp(next, 'label', rec[key]);
      } else {
        setProp(next, key, rec[key]);
      }
    }
    if (isScalar(next['label']) && typeof next['label'] !== 'string') {
      setProp(next, 'label', String(next['label']));
    }
    out.push(next);
  }
  return out;
}

function normalizeTable(out: DvRec, state: NormState): void {
  if (out['columns'] === undefined && Array.isArray(out['rows'])) {
    const rows = out['rows'] as (Object | null)[];
    let allRecords = true;
    for (let i = 0; i < rows.length; i += 1) {
      if (!isRec(rows[i]) || isFormula(rows[i])) {
        allRecords = false;
        break;
      }
    }
    if (allRecords) {
      const keys: string[] = [];
      for (let i = 0; i < rows.length; i += 1) {
        const rec = asRec(rows[i]);
        const rowKeys = Object.keys(rec);
        for (let j = 0; j < rowKeys.length; j += 1) {
          if (!FORBIDDEN_PROPS.has(rowKeys[j]) && keys.indexOf(rowKeys[j]) < 0) {
            keys.push(rowKeys[j]);
          }
        }
      }
      if (keys.length > 0) {
        const columns: (Object | null)[] = [];
        for (let i = 0; i < keys.length; i += 1) {
          const column: DvRec = {};
          setProp(column, 'key', keys[i]);
          setProp(column, 'label', keys[i]);
          columns.push(column);
        }
        setProp(out, 'columns', columns);
      }
    }
  }
  if (Array.isArray(out['columns'])) {
    const columns = out['columns'] as (Object | null)[];
    const cols: (Object | null)[] = [];
    for (let idx = 0; idx < columns.length; idx += 1) {
      const col = columns[idx];
      if (typeof col === 'string') {
        const cell: DvRec = {};
        setProp(cell, 'key', `col_${idx}`);
        setProp(cell, 'label', col);
        cols.push(cell);
        continue;
      }
      if (!isRec(col)) {
        cols.push(col);
        continue;
      }
      const rec = asRec(col);
      const keys = Object.keys(rec);
      let simple = true;
      for (let j = 0; j < keys.length; j += 1) {
        if (['key', 'id', 'label', 'title', 'name', 'format', 'currency'].indexOf(keys[j]) < 0) {
          simple = false;
          break;
        }
      }
      if (!simple) {
        cols.push(col);
        continue;
      }
      let label: DvVal = rec['label'];
      if (typeof rec['label'] !== 'string') {
        label = typeof rec['title'] === 'string' ? rec['title'] : (typeof rec['name'] === 'string' ? rec['name'] : rec['label']);
      }
      let key: DvVal = rec['key'];
      if (!(typeof rec['key'] === 'string' && (rec['key'] as string) !== '')) {
        key = typeof rec['id'] === 'string' && (rec['id'] as string) !== '' ? rec['id'] : (typeof label === 'string' ? `col_${idx}` : rec['key']);
      }
      const nextCol: DvRec = {};
      if (key !== undefined) {
        setProp(nextCol, 'key', key);
      }
      if (label !== undefined) {
        setProp(nextCol, 'label', label);
      }
      if (rec['format'] !== undefined) {
        setProp(nextCol, 'format', rec['format']);
      }
      if (rec['currency'] !== undefined) {
        setProp(nextCol, 'currency', rec['currency']);
      }
      cols.push(nextCol);
    }
    setProp(out, 'columns', cols);
    if (Array.isArray(out['rows'])) {
      const rows = out['rows'] as (Object | null)[];
      const mapped: (Object | null)[] = [];
      for (let i = 0; i < rows.length; i += 1) {
        const row = rows[i];
        if (!isRec(row) || isFormula(row)) {
          mapped.push(row);
          continue;
        }
        const rec = asRec(row);
        const cells: (Object | null)[] = [];
        for (let j = 0; j < cols.length; j += 1) {
          const col = cols[j];
          if (isRec(col)) {
            const column = asRec(col);
            const colKey = column['key'];
            const colLabel = column['label'];
            if (typeof colKey === 'string' && rec[colKey as string] !== undefined) {
              cells.push(rec[colKey as string]);
            } else if (typeof colLabel === 'string' && rec[colLabel as string] !== undefined) {
              cells.push(rec[colLabel as string]);
            } else {
              cells.push('');
            }
          } else {
            cells.push('');
          }
        }
        mapped.push(cells);
      }
      setProp(out, 'rows', mapped);
    }
  }
  if (Array.isArray(out['rows'])) {
    const sparklineColumns = new Set<number>();
    if (Array.isArray(out['columns'])) {
      const columns = out['columns'] as (Object | null)[];
      for (let i = 0; i < columns.length; i += 1) {
        if (isRec(columns[i]) && asRec(columns[i])['format'] === 'sparkline') {
          sparklineColumns.add(i);
        }
      }
    }
    const rows = out['rows'] as (Object | null)[];
    const mapped: (Object | null)[] = [];
    for (let i = 0; i < rows.length; i += 1) {
      const row = rows[i];
      if (!Array.isArray(row)) {
        mapped.push(row);
        continue;
      }
      const cells = row as (Object | null)[];
      const nextRow: (Object | null)[] = [];
      for (let j = 0; j < cells.length; j += 1) {
        if (sparklineColumns.has(j) && Array.isArray(cells[j])) {
          nextRow.push(mapNumericList(cells[j]));
        } else {
          nextRow.push(normalizeBadgeCell(cells[j]));
        }
      }
      mapped.push(nextRow);
    }
    setProp(out, 'rows', mapped);
  }
}

function normalizeChart(input: DvRec): DvRec {
  let out = input;
  if (out['kind'] === 'scatter') {
    if (Array.isArray(out['data'])) {
      const data = out['data'] as (Object | null)[];
      const mapped: (Object | null)[] = [];
      for (let i = 0; i < data.length; i += 1) {
        const row = data[i];
        if (!isRec(row)) {
          mapped.push(row);
          continue;
        }
        const rec = asRec(row);
        const next: DvRec = {};
        const keys = Object.keys(rec);
        for (let j = 0; j < keys.length; j += 1) {
          const key = keys[j];
          setProp(next, key, key === out['xKey'] || key === out['yKey'] ? numeric(rec[key]) : rec[key]);
        }
        mapped.push(next);
      }
      setProp(out, 'data', mapped);
    }
    return out;
  }
  if (out['categories'] === undefined && Array.isArray(out['labels'])) {
    setProp(out, 'categories', out['labels']);
    out = withoutKey(out, 'labels');
  }
  if (Array.isArray(out['annotations'])) {
    const annotations = out['annotations'] as (Object | null)[];
    const mapped: (Object | null)[] = [];
    const fields = new Map<string, FieldFn>();
    fields.set('value', (value: DvVal): DvVal => numeric(value));
    for (let i = 0; i < annotations.length; i += 1) {
      mapped.push(mapProps(annotations[i], fields));
    }
    setProp(out, 'annotations', mapped);
  }
  if (Array.isArray(out['series'])) {
    const series = out['series'] as (Object | null)[];
    const mapped: (Object | null)[] = [];
    for (let i = 0; i < series.length; i += 1) {
      const item = series[i];
      if (!isRec(item)) {
        mapped.push(item);
        continue;
      }
      const rec = asRec(item);
      const next: DvRec = {};
      const keys = Object.keys(rec);
      for (let j = 0; j < keys.length; j += 1) {
        const key = keys[j];
        if (key === 'label' && rec['name'] === undefined) {
          setProp(next, 'name', rec[key]);
        } else if (key === 'data' && rec['values'] === undefined && Array.isArray(rec['data'])) {
          setProp(next, 'values', mapNumericList(rec['data']));
        } else {
          setProp(next, key, rec[key]);
        }
      }
      mapped.push(next);
    }
    setProp(out, 'series', mapped);
  }
  return out;
}

function normalizeSteps(value: DvVal): DvVal {
  const items = value as (Object | null)[];
  const out: (Object | null)[] = [];
  for (let i = 0; i < items.length; i += 1) {
    const item = items[i];
    if (!isRec(item)) {
      out.push(item);
      continue;
    }
    const rec = asRec(item);
    const next: DvRec = {};
    const keys = Object.keys(rec);
    for (let j = 0; j < keys.length; j += 1) {
      const key = keys[j];
      if (key === 'title' && rec['label'] === undefined) {
        setProp(next, 'label', rec[key]);
      } else if ((key === 'description' || key === 'text') && rec['detail'] === undefined) {
        setProp(next, 'detail', rec[key]);
      } else if (key === 'status' && typeof rec['status'] === 'string' && STEP_STATUS_ALIASES.has(rec['status'] as string)) {
        setProp(next, 'status', STEP_STATUS_ALIASES.get(rec['status'] as string) as string);
      } else {
        setProp(next, key, rec[key]);
      }
    }
    out.push(next);
  }
  return out;
}

function normalizeMath(out: DvRec): void {
  const pairKeys = ['domain', 'range'];
  for (let i = 0; i < pairKeys.length; i += 1) {
    if (out[pairKeys[i]] !== undefined) {
      setProp(out, pairKeys[i], coordinatePair(out[pairKeys[i]]));
    }
  }
  if (Array.isArray(out['vectors'])) {
    const vectors = out['vectors'] as (Object | null)[];
    const mapped: (Object | null)[] = [];
    const fields = new Map<string, FieldFn>();
    fields.set('from', (value: DvVal): DvVal => coordinatePair(value));
    fields.set('to', (value: DvVal): DvVal => coordinatePair(value));
    for (let i = 0; i < vectors.length; i += 1) {
      mapped.push(mapProps(vectors[i], fields));
    }
    setProp(out, 'vectors', mapped);
  }
  if (Array.isArray(out['intervals'])) {
    const intervals = out['intervals'] as (Object | null)[];
    const mapped: (Object | null)[] = [];
    const fields = new Map<string, FieldFn>();
    fields.set('from', (value: DvVal): DvVal => numeric(value));
    fields.set('to', (value: DvVal): DvVal => numeric(value));
    for (let i = 0; i < intervals.length; i += 1) {
      mapped.push(mapProps(intervals[i], fields));
    }
    setProp(out, 'intervals', mapped);
  }
  if (Array.isArray(out['curves'])) {
    const curves = out['curves'] as (Object | null)[];
    const mapped: (Object | null)[] = [];
    const fields = new Map<string, FieldFn>();
    fields.set('parametric', (value: DvVal): DvVal => {
      if (!isRec(value)) {
        return value;
      }
      const inner = new Map<string, FieldFn>();
      inner.set('t', (item: DvVal): DvVal => coordinatePair(item));
      return mapProps(value, inner);
    });
    for (let i = 0; i < curves.length; i += 1) {
      mapped.push(mapProps(curves[i], fields));
    }
    setProp(out, 'curves', mapped);
  }
  if (Array.isArray(out['mathPoints'])) {
    const points = out['mathPoints'] as (Object | null)[];
    const mapped: (Object | null)[] = [];
    for (let i = 0; i < points.length; i += 1) {
      const point = points[i];
      if (!isRec(point)) {
        mapped.push(point);
        continue;
      }
      const rec = asRec(point);
      const next: DvRec = {};
      const keys = Object.keys(rec);
      for (let j = 0; j < keys.length; j += 1) {
        const key = keys[j];
        setProp(next, key, key === 'x' || key === 'y' ? numeric(rec[key]) : rec[key]);
      }
      mapped.push(next);
    }
    setProp(out, 'mathPoints', mapped);
  }
}

function normalizeFlow(out: DvRec): void {
  const nodeIds = new Set<string>();
  const remap = new Map<string, string>();
  const normalizedNodes: (Object | null)[] = [];
  if (Array.isArray(out['nodes'])) {
    const nodes = out['nodes'] as (Object | null)[];
    for (let idx = 0; idx < nodes.length; idx += 1) {
      const item = nodes[idx];
      if (!isRec(item)) {
        normalizedNodes.push(item);
        continue;
      }
      const rec = asRec(item);
      const next: DvRec = {};
      const keys = Object.keys(rec);
      for (let j = 0; j < keys.length; j += 1) {
        const key = keys[j];
        if (key === 'title' && rec['label'] === undefined) {
          setProp(next, 'label', rec[key]);
        } else if ((key === 'description' || key === 'subtitle') && rec['detail'] === undefined) {
          setProp(next, 'detail', rec[key]);
        } else if (key === 'tone' && typeof rec['tone'] === 'string' && FLOW_TONE_ALIASES.has(rec['tone'] as string)) {
          setProp(next, 'tone', FLOW_TONE_ALIASES.get(rec['tone'] as string) as string);
        } else {
          setProp(next, key, rec[key]);
        }
      }
      const nodeId = next['id'];
      if (typeof nodeId === 'string' && (nodeId as string).trim() !== '') {
        const original = nodeId as string;
        if (!isName(original) || RESERVED.has(original)) {
          const safe = safeIdentifier(original, `node_${idx + 1}`, nodeIds);
          remap.set(original, safe);
          setProp(next, 'id', safe);
        } else {
          nodeIds.add(original);
        }
      } else if (next['id'] === undefined && typeof next['label'] === 'string' && (next['label'] as string).trim() !== '') {
        setProp(next, 'id', safeIdentifier(next['label'], `node_${idx + 1}`, nodeIds));
      }
      if (typeof next['x'] === 'string') {
        setProp(next, 'x', numeric(next['x']));
      }
      if (typeof next['y'] === 'string') {
        setProp(next, 'y', numeric(next['y']));
      }
      if (next['emphasis'] !== undefined) {
        setProp(next, 'emphasis', booleanValue(next['emphasis']));
      }
      normalizedNodes.push(next);
    }
  }
  const hadEdges = Array.isArray(out['edges']);
  let normalizedEdges: (Object | null)[] = [];
  const edgeIds = new Set<string>();
  if (Array.isArray(out['edges'])) {
    const edges = out['edges'] as (Object | null)[];
    for (let idx = 0; idx < edges.length; idx += 1) {
      const edge = edges[idx];
      if (!isRec(edge)) {
        normalizedEdges.push(edge);
        continue;
      }
      const rec = asRec(edge);
      const next: DvRec = {};
      const keys = Object.keys(rec);
      for (let j = 0; j < keys.length; j += 1) {
        const key = keys[j];
        if (key === 'from' && rec['source'] === undefined) {
          setProp(next, 'source', rec[key]);
        } else if (key === 'to' && rec['target'] === undefined) {
          setProp(next, 'target', rec[key]);
        } else if (key === 'tone' && typeof rec['tone'] === 'string' && FLOW_TONE_ALIASES.has(rec['tone'] as string)) {
          setProp(next, 'tone', FLOW_TONE_ALIASES.get(rec['tone'] as string) as string);
        } else if (key === 'width') {
          setProp(next, 'width', numeric(rec[key]));
        } else {
          setProp(next, key, rec[key]);
        }
      }
      if (typeof next['source'] === 'string' && remap.has(next['source'] as string)) {
        setProp(next, 'source', remap.get(next['source'] as string) as string);
      }
      if (typeof next['target'] === 'string' && remap.has(next['target'] as string)) {
        setProp(next, 'target', remap.get(next['target'] as string) as string);
      }
      const edgeId = next['id'];
      if (edgeId === undefined || (typeof edgeId === 'string'
        && (!isName(edgeId) || RESERVED.has(edgeId as string) || edgeIds.has(edgeId as string)))) {
        setProp(next, 'id', safeIdentifier(typeof edgeId === 'string' ? edgeId : '', `edge_${idx + 1}`, edgeIds));
      } else if (typeof edgeId === 'string') {
        edgeIds.add(edgeId as string);
      }
      normalizedEdges.push(next);
    }
  }
  if (hadEdges) {
    setProp(out, 'edges', normalizedEdges);
  }
  const hadGroups = Array.isArray(out['groups']);
  let normalizedGroups: (Object | null)[] = [];
  if (Array.isArray(out['groups'])) {
    const groups = out['groups'] as (Object | null)[];
    const mapped: (Object | null)[] = [];
    const fields = new Map<string, FieldFn>();
    fields.set('nodes', (value: DvVal): DvVal => {
      if (!Array.isArray(value)) {
        return value;
      }
      const ids = value as (Object | null)[];
      const outIds: (Object | null)[] = [];
      for (let i = 0; i < ids.length; i += 1) {
        const id = ids[i];
        if (typeof id === 'string' && remap.has(id as string)) {
          outIds.push(remap.get(id as string) as string);
        } else {
          outIds.push(id);
        }
      }
      return outIds;
    });
    for (let i = 0; i < groups.length; i += 1) {
      mapped.push(mapProps(groups[i], fields));
    }
    normalizedGroups = mapped;
    setProp(out, 'groups', normalizedGroups);
  }
  // RN 在 core（无 dagre）下用内置按 rank 排布。
  const direction: DvVal = out['direction'];
  const edgeSource: DvVal = hadEdges ? normalizedEdges : null;
  const declaredGroups: DvVal = hadGroups ? normalizedGroups : null;
  const laid = autoLayoutFlow(normalizedNodes, edgeSource, direction,
    flowGroupsOf(normalizedNodes, declaredGroups));
  setProp(out, 'nodes', laid.nodes);
  const safeGroupIds: string[] = [];
  let allSafe = hadGroups;
  if (hadGroups) {
    for (let i = 0; i < normalizedGroups.length; i += 1) {
      if (isRec(normalizedGroups[i]) && isSafeId(asRec(normalizedGroups[i])['id'])) {
        safeGroupIds.push(asRec(normalizedGroups[i])['id'] as string);
      } else {
        allSafe = false;
      }
    }
  }
  const uniqueSafe = new Set<string>();
  for (let i = 0; i < safeGroupIds.length; i += 1) {
    uniqueSafe.add(safeGroupIds[i]);
  }
  const groupsUsable = allSafe && safeGroupIds.length === normalizedGroups.length
    && uniqueSafe.size === safeGroupIds.length;
  if (groupsUsable && laid.groups.length > 0) {
    const boxes: (Object | null)[] = [];
    for (let i = 0; i < laid.groups.length; i += 1) {
      boxes.push(flowGroupToRec(laid.groups[i]));
    }
    setProp(out, 'groups', boxes);
  } else if (!groupsUsable && hadGroups) {
    setProp(out, 'groups', normalizedGroups);
  }
}

function normalizeMap(out: DvRec): void {
  if (out['center'] !== undefined) {
    setProp(out, 'center', coordinatePair(out['center']));
  }
  if (out['zoom'] !== undefined) {
    setProp(out, 'zoom', numeric(out['zoom']));
  }
  if (Array.isArray(out['routes'])) {
    const routes = out['routes'] as (Object | null)[];
    const mapped: (Object | null)[] = [];
    for (let i = 0; i < routes.length; i += 1) {
      const route = routes[i];
      if (isRec(route) && Array.isArray(asRec(route)['coordinates'])) {
        const rec = cloneWithCoordinates(asRec(route));
        mapped.push(rec);
      } else {
        mapped.push(route);
      }
    }
    setProp(out, 'routes', mapped);
  }
  if (Array.isArray(out['locations'])) {
    const locIds = new Set<string>();
    const locations = out['locations'] as (Object | null)[];
    const mapped: (Object | null)[] = [];
    for (let idx = 0; idx < locations.length; idx += 1) {
      const loc = locations[idx];
      if (!isRec(loc)) {
        mapped.push(loc);
        continue;
      }
      const rec = asRec(loc);
      const next: DvRec = {};
      const keys = Object.keys(rec);
      for (let j = 0; j < keys.length; j += 1) {
        const key = keys[j];
        if (key === 'name' && rec['label'] === undefined) {
          setProp(next, 'label', rec[key]);
        } else if (key === 'description' && rec['detail'] === undefined) {
          setProp(next, 'detail', rec[key]);
        } else if ((key === 'lat' || key === 'lng' || key === 'lon') && rec['coordinates'] === undefined) {
          continue;
        } else {
          setProp(next, key, rec[key]);
        }
      }
      if (next['coordinates'] !== undefined) {
        setProp(next, 'coordinates', coordinatePair(next['coordinates']));
      }
      if (next['coordinates'] === undefined) {
        const lat = numeric(rec['lat'] === undefined ? null : rec['lat']);
        const lngSource = rec['lng'] === undefined ? rec['lon'] : rec['lng'];
        const lng = numeric(lngSource === undefined ? null : lngSource);
        if (isNum(lat) && isNum(lng)) {
          setProp(next, 'coordinates', [lng, lat]);
        }
      }
      const locId = next['id'];
      if (locId === undefined || (typeof locId === 'string' && (locId as string).trim() !== ''
        && (!isName(locId) || RESERVED.has(locId as string)))) {
        setProp(next, 'id', safeIdentifier(typeof locId === 'string' ? locId : '', `loc_${idx + 1}`, locIds));
      } else if (typeof locId === 'string') {
        locIds.add(locId as string);
      }
      mapped.push(next);
    }
    setProp(out, 'locations', mapped);
  }
}

function cloneWithCoordinates(rec: DvRec): DvRec {
  const out: DvRec = {};
  const keys = Object.keys(rec);
  for (let i = 0; i < keys.length; i += 1) {
    const key = keys[i];
    if (key === 'coordinates') {
      const coords = rec[key];
      const mapped: (Object | null)[] = [];
      if (Array.isArray(coords)) {
        const list = coords as (Object | null)[];
        for (let j = 0; j < list.length; j += 1) {
          mapped.push(coordinatePair(list[j]));
        }
      }
      out['coordinates'] = mapped;
    } else {
      out[key] = rec[key];
    }
  }
  return out;
}

function normalizeFields(value: DvVal): DvVal {
  const fields = value as (Object | null)[];
  const out: (Object | null)[] = [];
  for (let i = 0; i < fields.length; i += 1) {
    const field = fields[i];
    if (!isRec(field)) {
      out.push(field);
      continue;
    }
    const rec = asRec(field);
    const next: DvRec = {};
    const keys = Object.keys(rec);
    for (let j = 0; j < keys.length; j += 1) {
      const key = keys[j];
      if (key === 'multiline' || key === 'readOnly') {
        setProp(next, key, booleanValue(rec[key]));
      } else {
        setProp(next, key, rec[key]);
      }
    }
    out.push(next);
  }
  return out;
}

export function normalizeView(value: DvVal, depth: number = 0, state: NormState | undefined = undefined): DvVal {
  const st = state === undefined ? new NormState() : state;
  return normalizeNode(value, depth, st, true, false);
}

function normalizeNode(value: DvVal, depth: number, state: NormState, asComponent: boolean, inFormFields: boolean): DvVal {
  if (state.nesting > MAX_NORMALIZE_DEPTH) {
    return value;
  }
  state.nesting += 1;
  if (Array.isArray(value)) {
    const list = value as (Object | null)[];
    const out: (Object | null)[] = [];
    for (let i = 0; i < list.length; i += 1) {
      out.push(normalizeNode(list[i], depth, state, asComponent, inFormFields));
    }
    state.nesting -= 1;
    return out;
  }
  if (!isRec(value)) {
    state.nesting -= 1;
    return value;
  }
  let rec = asRec(value);
  const keys = Object.keys(rec);
  if (keys.length === 1 && keys[0] === 'item') {
    let cur: DvVal = rec;
    while (isRec(cur)) {
      const inner = asRec(cur);
      const innerKeys = Object.keys(inner);
      if (innerKeys.length !== 1 || innerKeys[0] !== 'item') {
        break;
      }
      cur = inner['item'];
    }
    if (Array.isArray(cur)) {
      const result = normalizeNode(cur, depth, state, asComponent, inFormFields);
      state.nesting -= 1;
      return result;
    }
  }
  const out: DvRec = {};
  const typeValue = rec['type'];
  const isContainer = asComponent && typeof typeValue === 'string'
    && CONTAINER_TYPES.has((typeValue as string).trim().toLowerCase());
  for (let i = 0; i < keys.length; i += 1) {
    const key = keys[i];
    const nextDepth = isContainer && key === 'children' ? depth + 1 : depth;
    const childComponent = isContainer && key === 'children';
    setProp(out, key, normalizeNode(rec[key], nextDepth, state, childComponent, inFormFields || key === 'fields'));
  }
  const outType = out['type'];
  const textValue = inFormFields || (typeof outType === 'string' && (outType as string).trim().toLowerCase() === 'input');
  for (let i = 0; i < NUMERIC.length; i += 1) {
    const field = NUMERIC[i];
    if ((field !== 'value' || !textValue) && out[field] !== undefined) {
      setProp(out, field, numeric(out[field]));
    }
  }
  if (Array.isArray(out['values'])) {
    setProp(out, 'values', mapNumericList(out['values']));
  }
  const result = asComponent ? normalizeComponent(out, depth, state) : out;
  state.nesting -= 1;
  return result;
}

// ------------------------------------------------------------------ 校验

class LetEntry {
  source: string = '';
  path: string = '';
}

class FormulaUse {
  source: string = '';
  path: string = '';
  kind: string = '';
  nonNegative: boolean = false;
}

class ValCtx {
  ids: Set<string> = new Set<string>();
  nodes: number = 0;
  interactive: boolean = false;
  inputs: Map<string, DvVal> = new Map<string, DvVal>();
  lets: Map<string, LetEntry> = new Map<string, LetEntry>();
  formulas: FormulaUse[] = [];
}

function formulaSource(value: DvVal): string {
  if (isRec(value)) {
    const rec = asRec(value);
    const text = rec['='];
    return typeof text === 'string' ? text as string : '';
  }
  return '';
}

/** `validateView` 的结果。 */
export class ViewCheck {
  ok: boolean = false;
  interactive: boolean = false;
  error: string = '';
}

export function validateView(view: DvVal): ViewCheck {
  const ctx = new ValCtx();
  const error = checkNode(view, 'view', 1, ctx);
  const finalError = error !== '' ? error : checkFormulas(ctx);
  const out = new ViewCheck();
  if (finalError === '') {
    out.ok = true;
    out.interactive = ctx.interactive;
  } else {
    out.ok = false;
    out.error = finalError;
  }
  return out;
}

/** `checkShownView` 的结果：`error` 为空串表示通过。 */
export class ShownCheck {
  error: string = '';
  title: string = '';
  view: DvRec | undefined = undefined;
  interactive: boolean = false;
}

export function checkShownView(title: string | undefined, sent: DvVal): ShownCheck {
  const out = new ShownCheck();
  let bytes = 0;
  try {
    bytes = viewBytes(title, sent);
  } catch (error) {
    out.error = 'The view is not JSON data.';
    return out;
  }
  if (bytes > VIEW_BYTE_LIMIT) {
    out.error = `The view is ${bytes} bytes; the limit is ${VIEW_BYTE_LIMIT}.`;
    return out;
  }
  if (title !== undefined && title !== null && typeof title !== 'string') {
    out.error = 'title: expected a string';
    return out;
  }
  let inlineTitle: string | undefined = undefined;
  if ((title === undefined || title === null || title.trim() === '') && isRec(sent)) {
    const rec = asRec(sent);
    if (typeof rec['type'] === 'string' && typeof rec['title'] === 'string') {
      inlineTitle = rec['title'] as string;
    }
  }
  if (isRec(sent)) {
    const rec = asRec(sent);
    if (rec['title'] !== undefined && rec['title'] !== null && typeof rec['title'] !== 'string') {
      out.error = 'title: expected a string';
      return out;
    }
  }
  const baseTitle = title === undefined || title === null ? '' : title;
  const fallback = inlineTitle === undefined ? '' : inlineTitle;
  const named = (baseTitle !== '' ? baseTitle : fallback).trim();
  let view: DvVal = null;
  let checked: ViewCheck;
  try {
    view = normalizeView(sent);
    checked = validateView(view);
  } catch (error) {
    if (error instanceof RangeError) {
      out.error = 'The view is nested too deeply to check.';
      return out;
    }
    throw error as Error;
  }
  if (!checked.ok) {
    out.error = checked.error;
    return out;
  }
  const normalizedBytes = viewBytes(named, view);
  if (normalizedBytes > VIEW_BYTE_LIMIT) {
    out.error = `After normalization the view is ${normalizedBytes} bytes; the limit is ${VIEW_BYTE_LIMIT}.`;
    return out;
  }
  out.title = named;
  out.view = asRec(view);
  out.interactive = checked.interactive;
  return out;
}

class Kind {
  /** `'number' | 'string' | 'scalar' | 'oneof'`。 */
  name: string = 'scalar';
  list: string[] = [];
}

function kindNumber(): Kind {
  const out = new Kind();
  out.name = 'number';
  return out;
}

function kindString(): Kind {
  const out = new Kind();
  out.name = 'string';
  return out;
}

function kindScalar(): Kind {
  const out = new Kind();
  out.name = 'scalar';
  return out;
}

function kindOneOf(list: string[]): Kind {
  const out = new Kind();
  out.name = 'oneof';
  out.list = list;
  return out;
}

function expected(kind: Kind): string {
  if (kind.name === 'number') {
    return 'expected a number';
  }
  if (kind.name === 'string') {
    return 'expected a string';
  }
  if (kind.name === 'oneof') {
    return `expected one of ${allowed(kind.list)}`;
  }
  return 'expected a string or a number';
}

function checkValue(node: DvRec, key: string, path: string, ctx: ValCtx, kind: Kind, required: boolean = false, max: number = MAX_TEXT): string {
  const value = node[key];
  const at = `${path}.${key}`;
  if (value === undefined) {
    return required ? `${at}: ${expected(kind)}` : '';
  }
  if (isFormula(value)) {
    const use = new FormulaUse();
    use.source = formulaSource(value);
    use.path = at;
    use.kind = kind.name;
    ctx.formulas.push(use);
    return '';
  }
  if (kind.name === 'number') {
    return isNum(value) ? '' : `${at}: ${expected(kind)}`;
  }
  if (kind.name === 'oneof') {
    return includesValue(value, kind.list) ? '' : `${at}: unknown tone ${quoted(value)}; allowed: ${allowed(kind.list)}`;
  }
  if (kind.name === 'string') {
    if (typeof value !== 'string') {
      return `${at}: ${expected(kind)}`;
    }
    return (value as string).length > max ? `${at}: ${(value as string).length} characters exceeds the limit of ${max}` : '';
  }
  if (!isScalar(value)) {
    return `${at}: ${expected(kind)}`;
  }
  return '';
}

function richLabel(value: DvVal, at: string): string {
  if (typeof value !== 'string' || (value as string).trim() === '' || (value as string).length > MAX_TEXT) {
    return `${at}: expected a non-empty label`;
  }
  return '';
}

function childList(node: DvRec): (Object | null)[] {
  const value = node['children'];
  return Array.isArray(value) ? value as (Object | null)[] : [];
}

function propsOf(type: string): string[] {
  const props = PROPS.get(type);
  return props === undefined ? [] : props;
}

function checkNode(value: DvVal, path: string, depth: number, ctx: ValCtx): string {
  if (!isRec(value)) {
    return `${path}: expected a component object`;
  }
  const node = asRec(value);
  if (depth > MAX_DEPTH) {
    return `${path}: ${depth} levels exceeds the limit of ${MAX_DEPTH}`;
  }
  ctx.nodes += 1;
  if (ctx.nodes > MAX_NODES) {
    return `${path}: ${ctx.nodes} components exceeds the limit of ${MAX_NODES}`;
  }
  const type = node['type'];
  if (typeof type !== 'string' || COMPONENTS.indexOf(type as string) < 0) {
    return `${path}.type: unknown component ${quoted(type === undefined ? null : type)}; allowed: ${allowed(COMPONENTS)}`;
  }
  const typeName = type as string;
  if (node['id'] !== undefined && !isInputNode(node) && !INTERACTIVE.has(typeName)) {
    const idError = checkId(node, path, ctx);
    if (idError !== '') {
      return idError;
    }
  }
  const props = propsOf(typeName);
  const keys = Object.keys(node);
  for (let i = 0; i < keys.length; i += 1) {
    const key = keys[i];
    if (key === 'type' || props.indexOf(key) >= 0) {
      continue;
    }
    return `${path}.${key}: unknown property ${quoted(key)}; allowed: ${allowed(props)}`;
  }
  if (INTERACTIVE.has(typeName)) {
    ctx.interactive = true;
  }
  if (typeName === 'stack' || typeName === 'row') {
    return checkLayout(node, path, depth, ctx);
  }
  if (typeName === 'tabs') {
    return checkPanels(node, path, depth, ctx);
  }
  if (typeName === 'text') {
    return checkText(node, path, ctx);
  }
  if (typeName === 'callout') {
    return checkCallout(node, path, ctx);
  }
  if (typeName === 'badge') {
    return checkBadge(node, path, ctx);
  }
  if (typeName === 'metric') {
    return checkMetric(node, path, ctx);
  }
  if (typeName === 'progress') {
    return checkProgress(node, path, ctx);
  }
  if (typeName === 'table') {
    return checkTable(node, path, ctx);
  }
  if (typeName === 'chart') {
    return checkChart(node, path, ctx);
  }
  if (typeName === 'steps') {
    return checkSteps(node, path, ctx);
  }
  if (typeName === 'sources') {
    return checkSources(node, path);
  }
  if (typeName === 'image') {
    return checkImage(node, path, ctx);
  }
  if (typeName === 'html') {
    return checkHtml(node, path);
  }
  if (typeName === 'flow' || typeName === 'math' || typeName === 'map') {
    return checkRichNode(node, path, ctx);
  }
  if (typeName === 'slider' || typeName === 'number') {
    return checkNumberInput(node, path, ctx);
  }
  if (typeName === 'choice') {
    return checkChoice(node, path, ctx);
  }
  if (typeName === 'toggle') {
    return checkToggle(node, path, ctx);
  }
  if (typeName === 'input') {
    return checkTextInput(node, path, ctx);
  }
  if (typeName === 'options') {
    return checkOptions(node, path, ctx);
  }
  if (typeName === 'confirm') {
    return checkConfirm(node, path, ctx);
  }
  if (typeName === 'form') {
    return checkForm(node, path, ctx);
  }
  return checkSubmit(node, path, ctx);
}

function checkLayout(node: DvRec, path: string, depth: number, ctx: ValCtx): string {
  const letValue = node['let'];
  if (letValue !== undefined) {
    if (depth !== 1) {
      return `${path}.let: only the outermost component can define names`;
    }
    if (!isRec(letValue)) {
      return `${path}.let: expected an object of names to formulas`;
    }
    const lets = asRec(letValue);
    const keys = Object.keys(lets);
    for (let i = 0; i < keys.length; i += 1) {
      const name = keys[i];
      const source = lets[name];
      if (!isSafeId(name)) {
        return `${path}.let.${name}: a name is letters, digits and _, and starts with a letter or _`;
      }
      if (typeof source !== 'string') {
        return `${path}.let.${name}: expected a formula string`;
      }
      const entry = new LetEntry();
      entry.source = source as string;
      entry.path = `${path}.let.${name}`;
      ctx.lets.set(name, entry);
    }
  }
  if (node['label'] !== undefined && typeof node['label'] !== 'string') {
    return `${path}.label: expected a string`;
  }
  const children = node['children'];
  if (!Array.isArray(children)) {
    return `${path}.children: expected an array of 1 to ${MAX_CHILDREN} components`;
  }
  const list = children as (Object | null)[];
  if (list.length < 1 || list.length > MAX_CHILDREN) {
    return `${path}.children: expected 1 to ${MAX_CHILDREN} children; got ${list.length}`;
  }
  for (let index = 0; index < list.length; index += 1) {
    const error = checkNode(list[index], `${path}.children[${index}]`, depth + 1, ctx);
    if (error !== '') {
      return error;
    }
  }
  return '';
}

function checkPanels(node: DvRec, path: string, depth: number, ctx: ValCtx): string {
  if (node['label'] !== undefined && typeof node['label'] !== 'string') {
    return `${path}.label: expected a string`;
  }
  const children = node['children'];
  if (!Array.isArray(children)) {
    return `${path}.children: expected an array of 2 to ${MAX_PANELS} panels`;
  }
  const list = children as (Object | null)[];
  if (list.length < 2 || list.length > MAX_PANELS) {
    return `${path}.children: expected 2 to ${MAX_PANELS} panels; got ${list.length}`;
  }
  const labels = new Set<string>();
  for (let index = 0; index < list.length; index += 1) {
    const child = list[index];
    const at = `${path}.children[${index}]`;
    if (!isRec(child)) {
      return `${at}: a panel is a stack or a row carrying a label`;
    }
    const rec = asRec(child);
    if (rec['type'] !== 'stack' && rec['type'] !== 'row') {
      return `${at}: a panel is a stack or a row carrying a label`;
    }
    const label = rec['label'];
    let error = richLabel(label, `${at}.label`);
    if (error === '' && labels.has(label as string)) {
      error = `${at}.label: duplicate label ${quoted(label)}`;
    }
    if (error !== '') {
      return error;
    }
    labels.add(label as string);
    const childError = checkNode(child, at, depth + 1, ctx);
    if (childError !== '') {
      return childError;
    }
  }
  return '';
}

function checkText(node: DvRec, path: string, ctx: ValCtx): string {
  const error = checkValue(node, 'text', path, ctx, kindString(), true);
  return error !== '' ? error : checkValue(node, 'tone', path, ctx, kindOneOf(TEXT_TONES));
}

function checkCallout(node: DvRec, path: string, ctx: ValCtx): string {
  const error = checkValue(node, 'text', path, ctx, kindString(), true);
  return error !== '' ? error : checkValue(node, 'tone', path, ctx, kindOneOf(CALLOUT_TONES));
}

function checkBadge(node: DvRec, path: string, ctx: ValCtx): string {
  const error = checkValue(node, 'text', path, ctx, kindString(), true);
  return error !== '' ? error : checkValue(node, 'tone', path, ctx, kindOneOf(BADGE_TONES));
}

function checkMetric(node: DvRec, path: string, ctx: ValCtx): string {
  if (typeof node['label'] !== 'string') {
    return `${path}.label: expected a string`;
  }
  if (node['value'] === undefined) {
    return `${path}.value: expected a string or a number`;
  }
  if (typeof node['value'] === 'number' && !Number.isFinite(node['value'] as number)) {
    return `${path}.value: expected a finite number`;
  }
  let error = checkValue(node, 'value', path, ctx, kindScalar());
  if (error === '') {
    error = checkValue(node, 'unit', path, ctx, kindString());
  }
  if (error === '') {
    error = checkValue(node, 'tone', path, ctx, kindOneOf(TONES));
  }
  if (error === '') {
    error = checkValue(node, 'caption', path, ctx, kindString());
  }
  if (error === '') {
    error = checkValue(node, 'delta', path, ctx, kindNumber());
  }
  if (error === '') {
    error = checkValue(node, 'deltaLabel', path, ctx, kindString());
  }
  if (error === '') {
    error = checkValue(node, 'deltaTone', path, ctx, kindOneOf(['good', 'bad', 'neutral']));
  }
  if (error === '') {
    error = checkValue(node, 'target', path, ctx, kindNumber());
  }
  if (error === '') {
    error = checkMetricTrend(node, path);
  }
  return error;
}

function checkMetricTrend(node: DvRec, path: string): string {
  const trend = node['trend'];
  if (trend === undefined) {
    return '';
  }
  if (!Array.isArray(trend)) {
    return `${path}.trend: expected 2 to 40 numbers`;
  }
  const list = trend as (Object | null)[];
  if (list.length < 2 || list.length > 40) {
    return `${path}.trend: expected 2 to 40 numbers`;
  }
  for (let index = 0; index < list.length; index += 1) {
    if (!isNum(list[index])) {
      return `${path}.trend[${index}]: expected a number`;
    }
  }
  return '';
}

function checkProgress(node: DvRec, path: string, ctx: ValCtx): string {
  if (node['label'] !== undefined && typeof node['label'] !== 'string') {
    return `${path}.label: expected a string`;
  }
  const variant = node['variant'];
  if (variant !== undefined && !includesValue(variant, ['bar', 'ring'])) {
    return `${path}.variant: expected bar or ring`;
  }
  const segments = node['segments'];
  if (segments !== undefined) {
    if (!Array.isArray(segments)) {
      return `${path}.segments: expected 1 to 8 segments`;
    }
    const list = segments as (Object | null)[];
    if (list.length === 0 || list.length > 8) {
      return `${path}.segments: expected 1 to 8 segments`;
    }
    for (let index = 0; index < list.length; index += 1) {
      const segment = list[index];
      const at = `${path}.segments[${index}]`;
      if (!isRec(segment)) {
        return `${at}: expected { label?, value, tone? }`;
      }
      const rec = asRec(segment);
      const keys = Object.keys(rec);
      for (let j = 0; j < keys.length; j += 1) {
        if (['label', 'value', 'tone'].indexOf(keys[j]) < 0) {
          return `${at}: expected { label?, value, tone? }`;
        }
      }
      if (rec['label'] !== undefined && typeof rec['label'] !== 'string') {
        return `${at}.label: expected a string`;
      }
      const valueError = checkValue(rec, 'value', at, ctx, kindNumber(), true);
      if (valueError !== '') {
        return valueError;
      }
      if (!isFormula(rec['value']) && (rec['value'] as number) < 0) {
        return `${at}.value: expected a number from 0 up`;
      }
      const toneList: string[] = ['neutral'];
      for (let t = 0; t < TONES.length; t += 1) {
        toneList.push(TONES[t]);
      }
      if (rec['tone'] !== undefined && !includesValue(rec['tone'], toneList)) {
        return `${at}.tone: unknown tone ${quoted(rec['tone'])}; allowed: ${allowed(toneList)}`;
      }
    }
  } else if ((node['percent'] === undefined) === (node['value'] === undefined)) {
    return `${path}: give percent (0 to 100), or value with max`;
  }
  const percent = node['percent'];
  if (percent !== undefined && !isFormula(percent)) {
    if (typeof percent !== 'number' || !Number.isFinite(percent as number)
      || (percent as number) < 0 || (percent as number) > 100) {
      return `${path}.percent: expected a number from 0 to 100`;
    }
  }
  if (node['value'] !== undefined && node['max'] === undefined) {
    return `${path}.max: expected a number with value`;
  }
  if (node['value'] === undefined && node['max'] !== undefined) {
    return `${path}.value: expected a number with max`;
  }
  let error = checkValue(node, 'percent', path, ctx, kindNumber());
  if (error === '') {
    error = checkValue(node, 'value', path, ctx, kindNumber());
  }
  if (error === '') {
    error = checkValue(node, 'max', path, ctx, kindNumber());
  }
  if (error === '') {
    error = checkValue(node, 'valueLabel', path, ctx, kindScalar());
  }
  if (error === '') {
    error = checkValue(node, 'tone', path, ctx, kindOneOf(TONES));
  }
  return error;
}

function checkTable(node: DvRec, path: string, ctx: ValCtx): string {
  const columns = node['columns'];
  if (!Array.isArray(columns)) {
    return `${path}.columns: expected an array of at most ${MAX_COLUMNS} columns`;
  }
  const columnList = columns as (Object | null)[];
  if (columnList.length > MAX_COLUMNS) {
    return `${path}.columns: ${columnList.length} columns exceeds the limit of ${MAX_COLUMNS}`;
  }
  for (let index = 0; index < columnList.length; index += 1) {
    const column = columnList[index];
    const at = `${path}.columns[${index}]`;
    if (!isRec(column)) {
      return `${at}: expected a column object`;
    }
    const rec = asRec(column);
    const keys = Object.keys(rec);
    for (let j = 0; j < keys.length; j += 1) {
      const key = keys[j];
      if (key !== 'key' && key !== 'label' && key !== 'format' && key !== 'currency') {
        return `${at}.${key}: unknown property ${quoted(key)}; allowed: key, label, format, currency`;
      }
    }
    if (typeof rec['key'] !== 'string' || rec['key'] === '') {
      return `${at}.key: expected a non-empty string`;
    }
    if (typeof rec['label'] !== 'string') {
      return `${at}.label: expected a string`;
    }
    if (rec['format'] !== undefined && !includesValue(rec['format'], TABLE_FORMATS)) {
      return `${at}.format: unknown format ${quoted(rec['format'])}; allowed: ${allowed(TABLE_FORMATS)}`;
    }
    const currency = rec['currency'];
    if (currency !== undefined && (typeof currency !== 'string' || !new RegExp('^[A-Z]{3}$').test(currency as string))) {
      return `${at}.currency: expected a three-letter ISO code`;
    }
  }
  const rows = node['rows'];
  if (!Array.isArray(rows)) {
    return `${path}.rows: expected an array of at most ${MAX_ROWS} rows`;
  }
  const rowList = rows as (Object | null)[];
  if (rowList.length > MAX_ROWS) {
    return `${path}.rows: ${rowList.length} rows exceeds the limit of ${MAX_ROWS}`;
  }
  for (let row = 0; row < rowList.length; row += 1) {
    if (!Array.isArray(rowList[row])) {
      return `${path}.rows[${row}]: expected an array of cells`;
    }
    const cells = rowList[row] as (Object | null)[];
    for (let column = 0; column < cells.length; column += 1) {
      const at = `${path}.rows[${row}][${column}]`;
      if (isFormula(cells[column])) {
        const use = new FormulaUse();
        use.source = formulaSource(cells[column]);
        use.path = at;
        use.kind = 'scalar';
        ctx.formulas.push(use);
        continue;
      }
      if (column < columnList.length && isRec(columnList[column]) && asRec(columnList[column])['format'] === 'sparkline') {
        const cell = cells[column];
        if (!Array.isArray(cell)) {
          return `${at}: expected 2 to 40 numbers`;
        }
        const numbers = cell as (Object | null)[];
        if (numbers.length < 2 || numbers.length > 40) {
          return `${at}: expected 2 to 40 numbers`;
        }
        for (let k = 0; k < numbers.length; k += 1) {
          if (!isNum(numbers[k])) {
            return `${at}: expected 2 to 40 numbers`;
          }
        }
        continue;
      }
      if (isRec(cells[column]) && asRec(cells[column])['type'] === 'badge') {
        const badge = asRec(cells[column]);
        const badgeProps = PROPS.get('badge');
        const keys = Object.keys(badge);
        for (let k = 0; k < keys.length; k += 1) {
          const key = keys[k];
          if (key !== 'type' && (FORBIDDEN_PROPS.has(key) || badgeProps === undefined || badgeProps.indexOf(key) < 0)) {
            return `${at}.${key}: unknown property ${quoted(key)}; allowed: ${allowed(badgeProps === undefined ? [] : badgeProps)}`;
          }
        }
        const badgeError = checkBadge(badge, at, ctx);
        if (badgeError !== '') {
          return badgeError;
        }
        continue;
      }
      const text = cellText(cells[column]);
      if (text.length > MAX_CELL) {
        return `${at}: ${text.length} characters exceeds the limit of ${MAX_CELL}`;
      }
    }
  }
  if (node['sortable'] !== undefined && typeof node['sortable'] !== 'boolean') {
    return `${path}.sortable: expected a boolean`;
  }
  if (node['freezeFirstColumn'] !== undefined && typeof node['freezeFirstColumn'] !== 'boolean') {
    return `${path}.freezeFirstColumn: expected a boolean`;
  }
  const highlight = node['highlightRows'];
  if (highlight !== undefined) {
    if (!Array.isArray(highlight)) {
      return `${path}.highlightRows: expected at most ${MAX_ROWS} row indexes`;
    }
    const list = highlight as (Object | null)[];
    if (list.length > MAX_ROWS) {
      return `${path}.highlightRows: expected at most ${MAX_ROWS} row indexes`;
    }
    for (let i = 0; i < list.length; i += 1) {
      const row = list[i];
      if (typeof row !== 'number' || !Number.isInteger(row as number)
        || (row as number) < 0 || (row as number) >= rowList.length) {
        return `${path}.highlightRows: expected row indexes within the table`;
      }
    }
  }
  if (node['caption'] !== undefined) {
    return checkValue(node, 'caption', path, ctx, kindString());
  }
  return '';
}

const SCATTER_FORBIDDEN: string[] = ['categories', 'series', 'unit', 'stacked', 'target', 'annotations'];
const STANDARD_CHART_FORBIDDEN: string[] = ['data', 'xKey', 'yKey', 'colorKey', 'select'];

function checkScatterChart(node: DvRec, path: string, ctx: ValCtx): string {
  for (let i = 0; i < SCATTER_FORBIDDEN.length; i += 1) {
    const key = SCATTER_FORBIDDEN[i];
    if (node[key] !== undefined) {
      return `${path}.${key}: a scatter chart does not take ${key}`;
    }
  }
  const idError = richId(node, path, ctx);
  if (idError !== '') {
    return idError;
  }
  if (node['caption'] !== undefined && typeof node['caption'] !== 'string') {
    return `${path}.caption: expected a string`;
  }
  const data = node['data'];
  if (!Array.isArray(data)) {
    return `${path}.data: expected 1 to 200 inline records`;
  }
  const rows = data as (Object | null)[];
  if (rows.length < 1 || rows.length > 200) {
    return `${path}.data: expected 1 to 200 inline records`;
  }
  const axes = ['xKey', 'yKey'];
  for (let i = 0; i < axes.length; i += 1) {
    if (!isName(node[axes[i]])) {
      return `${path}.${axes[i]}: expected a safe field name`;
    }
  }
  if (node['colorKey'] !== undefined && !isName(node['colorKey'])) {
    return `${path}.colorKey: expected a safe field name`;
  }
  if (node['select'] !== undefined && node['select'] !== 'point') {
    return `${path}.select: expected point`;
  }
  for (let index = 0; index < rows.length; index += 1) {
    const row = rows[index];
    if (!isRec(row)) {
      return `${path}.data[${index}]: expected a bounded flat record`;
    }
    const rec = asRec(row);
    const keys = Object.keys(rec);
    if (keys.length > 12) {
      return `${path}.data[${index}]: expected a bounded flat record`;
    }
    for (let k = 0; k < keys.length; k += 1) {
      if (!isName(keys[k])) {
        return `${path}.data[${index}]: expected a bounded flat record`;
      }
    }
    for (let k = 0; k < axes.length; k += 1) {
      const axis = node[axes[k]];
      const cell = typeof axis === 'string' ? rec[axis as string] : undefined;
      if (!isNum(cell) || Math.abs(cell as number) > 1e12) {
        return `${path}.data[${index}].${typeof axis === 'string' ? axis : ''}: expected a finite number`;
      }
    }
    if (node['colorKey'] !== undefined && typeof node['colorKey'] === 'string') {
      const colorValue = rec[node['colorKey'] as string];
      if (!isScalar(colorValue)) {
        return `${path}.data[${index}].${node['colorKey']}: expected a scalar category`;
      }
    }
    for (let k = 0; k < keys.length; k += 1) {
      const cell = rec[keys[k]];
      if (!isScalar(cell) || (typeof cell === 'string' && (cell as string).length > MAX_CELL)) {
        return `${path}.data[${index}]: cells must be bounded scalars`;
      }
    }
  }
  ctx.inputs.set(node['id'] as string, []);
  return '';
}

function checkChart(node: DvRec, path: string, ctx: ValCtx): string {
  const kind = node['kind'];
  if (kind !== undefined && !includesValue(kind, CHART_KINDS)) {
    return `${path}.kind: unknown chart ${quoted(kind)}; allowed: ${allowed(CHART_KINDS)}`;
  }
  if (kind === 'scatter') {
    return checkScatterChart(node, path, ctx);
  }
  for (let i = 0; i < STANDARD_CHART_FORBIDDEN.length; i += 1) {
    if (node[STANDARD_CHART_FORBIDDEN[i]] !== undefined) {
      return `${path}.${STANDARD_CHART_FORBIDDEN[i]}: only a scatter chart takes ${STANDARD_CHART_FORBIDDEN[i]}`;
    }
  }
  if (kind !== undefined && !VALUE_AXIS_KINDS.has(kind as string)
    && (node['target'] !== undefined || node['annotations'] !== undefined)) {
    const names: string[] = [];
    VALUE_AXIS_KINDS.forEach((value: string) => names.push(value));
    return `${path}: a ${kind} chart takes no target or annotations; allowed: ${allowed(names)}`;
  }
  const categories = node['categories'];
  if (!Array.isArray(categories)) {
    return `${path}.categories: expected a non-empty array of labels`;
  }
  const categoryList = categories as (Object | null)[];
  if (categoryList.length === 0) {
    return `${path}.categories: expected a non-empty array of labels`;
  }
  for (let index = 0; index < categoryList.length; index += 1) {
    const label = categoryList[index];
    if (typeof label !== 'string' && !isNum(label)) {
      return `${path}.categories[${index}]: expected a string`;
    }
  }
  const series = node['series'];
  if (!Array.isArray(series)) {
    return `${path}.series: expected a non-empty array of { name?, values }`;
  }
  const seriesList = series as (Object | null)[];
  if (seriesList.length === 0) {
    return `${path}.series: expected a non-empty array of { name?, values }`;
  }
  if (SINGLE_SERIES_KINDS.has(kind as string) && seriesList.length > 1) {
    return `${path}.series: a ${kind} takes one series; got ${seriesList.length}`;
  }
  for (let index = 0; index < seriesList.length; index += 1) {
    const item = seriesList[index];
    const at = `${path}.series[${index}]`;
    if (!isRec(item)) {
      return `${at}: expected a series object`;
    }
    const rec = asRec(item);
    const keys = Object.keys(rec);
    for (let j = 0; j < keys.length; j += 1) {
      const key = keys[j];
      if (key !== 'name' && key !== 'values' && key !== 'type') {
        return `${at}.${key}: unknown property ${quoted(key)}; allowed: name, values, type`;
      }
    }
    if (rec['name'] !== undefined && typeof rec['name'] !== 'string') {
      return `${at}.name: expected a string`;
    }
    if (rec['type'] !== undefined && !includesValue(rec['type'], ['bar', 'line'])) {
      return `${at}.type: expected bar or line`;
    }
    const values = rec['values'];
    if (!Array.isArray(values)) {
      return `${at}.values: expected an array of numbers`;
    }
    const valueList = values as (Object | null)[];
    if (valueList.length !== categoryList.length) {
      return `${at}.values: ${valueList.length} values for ${categoryList.length} categories`;
    }
    for (let k = 0; k < valueList.length; k += 1) {
      const value = valueList[k];
      if (isFormula(value)) {
        const use = new FormulaUse();
        use.source = formulaSource(value);
        use.path = `${at}.values[${k}]`;
        use.kind = 'number';
        use.nonNegative = NON_NEGATIVE_KINDS.has(kind as string);
        ctx.formulas.push(use);
      } else if (!isNum(value)) {
        return `${at}.values[${k}]: expected a number`;
      } else if (NON_NEGATIVE_KINDS.has(kind as string) && (value as number) < 0) {
        return `${at}.values[${k}]: a ${kind} takes values from 0 up`;
      }
    }
  }
  if (node['stacked'] !== undefined && typeof node['stacked'] !== 'boolean') {
    return `${path}.stacked: expected a boolean`;
  }
  if (node['target'] !== undefined && !isNum(node['target'])) {
    return `${path}.target: expected a number`;
  }
  const annotations = node['annotations'];
  if (annotations !== undefined) {
    if (!Array.isArray(annotations)) {
      return `${path}.annotations: expected at most 8 annotations`;
    }
    const list = annotations as (Object | null)[];
    if (list.length > 8) {
      return `${path}.annotations: expected at most 8 annotations`;
    }
    const labels: string[] = [];
    for (let i = 0; i < categoryList.length; i += 1) {
      labels.push(String(categoryList[i]));
    }
    for (let index = 0; index < list.length; index += 1) {
      const annotation = list[index];
      const at = `${path}.annotations[${index}]`;
      if (!isRec(annotation)) {
        return `${at}: expected { label, value?, category? }`;
      }
      const rec = asRec(annotation);
      const keys = Object.keys(rec);
      for (let j = 0; j < keys.length; j += 1) {
        if (['label', 'value', 'category'].indexOf(keys[j]) < 0) {
          return `${at}: expected { label, value?, category? }`;
        }
      }
      if (typeof rec['label'] !== 'string' || (rec['label'] as string).trim() === '') {
        return `${at}.label: expected a non-empty string`;
      }
      if (rec['value'] !== undefined && !isNum(rec['value'])) {
        return `${at}.value: expected a number`;
      }
      if (rec['category'] !== undefined && labels.indexOf(String(rec['category'])) < 0) {
        return `${at}.category: expected a declared category`;
      }
    }
  }
  if (node['unit'] !== undefined && typeof node['unit'] !== 'string') {
    return `${path}.unit: expected a string`;
  }
  if (node['caption'] !== undefined && typeof node['caption'] !== 'string') {
    return `${path}.caption: expected a string`;
  }
  return '';
}

function checkSources(node: DvRec, path: string): string {
  if (node['numbered'] !== undefined && typeof node['numbered'] !== 'boolean') {
    return `${path}.numbered: expected a boolean`;
  }
  const items = node['items'];
  if (!Array.isArray(items)) {
    return `${path}.items: expected a non-empty array of { label, url }`;
  }
  const list = items as (Object | null)[];
  if (list.length === 0) {
    return `${path}.items: expected a non-empty array of { label, url }`;
  }
  for (let index = 0; index < list.length; index += 1) {
    const item = list[index];
    const at = `${path}.items[${index}]`;
    if (!isRec(item)) {
      return `${at}: expected a { label, url } object`;
    }
    const rec = asRec(item);
    const keys = Object.keys(rec);
    for (let j = 0; j < keys.length; j += 1) {
      if (keys[j] !== 'label' && keys[j] !== 'url') {
        return `${at}.${keys[j]}: unknown property ${quoted(keys[j])}; allowed: label, url`;
      }
    }
    if (typeof rec['label'] !== 'string' || (rec['label'] as string).trim() === '') {
      return `${at}.label: expected a non-empty string`;
    }
    if (typeof rec['url'] !== 'string' || !new RegExp('^https?://[^\\s]+$', 'i').test(rec['url'] as string)) {
      return `${at}.url: expected an http(s) address`;
    }
  }
  return '';
}

function checkSteps(node: DvRec, path: string, ctx: ValCtx): string {
  const items = node['items'];
  if (!Array.isArray(items)) {
    return `${path}.items: expected an array of 1 to ${MAX_STEPS} steps`;
  }
  const list = items as (Object | null)[];
  if (list.length === 0) {
    return `${path}.items: expected an array of 1 to ${MAX_STEPS} steps`;
  }
  if (list.length > MAX_STEPS) {
    return `${path}.items: ${list.length} steps exceeds the limit of ${MAX_STEPS}`;
  }
  for (let index = 0; index < list.length; index += 1) {
    const item = list[index];
    const at = `${path}.items[${index}]`;
    if (!isRec(item)) {
      return `${at}: expected a { label, detail?, status? } object`;
    }
    const rec = asRec(item);
    const keys = Object.keys(rec);
    for (let j = 0; j < keys.length; j += 1) {
      if (['label', 'detail', 'status', 'time'].indexOf(keys[j]) < 0) {
        return `${at}.${keys[j]}: unknown property ${quoted(keys[j])}; allowed: label, detail, status, time`;
      }
    }
    if (typeof rec['label'] !== 'string' || (rec['label'] as string).trim() === '') {
      return `${at}.label: expected a non-empty string`;
    }
    let error = checkValue(rec, 'detail', at, ctx, kindScalar());
    if (error === '') {
      error = checkValue(rec, 'status', at, ctx, kindOneOf(STEP_STATUSES));
    }
    if (error === '') {
      error = checkValue(rec, 'time', at, ctx, kindString());
    }
    if (error !== '') {
      return error;
    }
  }
  if (node['collapsible'] !== undefined && typeof node['collapsible'] !== 'boolean') {
    return `${path}.collapsible: expected a boolean`;
  }
  return '';
}

function isTrustedImage(value: DvVal): boolean {
  return typeof value === 'string' && TRUSTED_IMAGE.test(value as string);
}

function isWorkspaceImage(value: DvVal): boolean {
  return typeof value === 'string' && (value as string).length <= 200 && (value as string).indexOf('\\') < 0
    && (value as string).indexOf('\0') < 0 && WORKSPACE_IMAGE.test(value as string);
}

function checkImage(node: DvRec, path: string, ctx: ValCtx): string {
  if (!isTrustedImage(node['src']) && !isWorkspaceImage(node['src'])) {
    return `${path}.src: expected an https address or a workspace image path`;
  }
  if (typeof node['alt'] !== 'string' || (node['alt'] as string).trim() === '') {
    return `${path}.alt: expected a non-empty string`;
  }
  return checkValue(node, 'caption', path, ctx, kindString());
}

function checkHtml(node: DvRec, path: string): string {
  if (typeof node['html'] !== 'string' || (node['html'] as string).trim() === '') {
    return `${path}.html: expected a non-empty string`;
  }
  if (typeof node['summary'] !== 'string' || (node['summary'] as string).trim() === '') {
    return `${path}.summary: expected one line that says what the view shows`;
  }
  const height = node['height'];
  if (height !== undefined && (!isNum(height) || (height as number) <= 0)) {
    return `${path}.height: expected a positive number of pixels`;
  }
  return '';
}

function checkInputId(node: DvRec, path: string, ctx: ValCtx): string {
  const id = node['id'];
  if (id === '__proto__') {
    return `${path}.id: "__proto__" cannot be an id`;
  }
  if (!isSafeId(id)) {
    return `${path}.id: an input id is letters, digits and _, and starts with a letter or _, so formulas can use it`;
  }
  if (ctx.ids.has(id as string)) {
    return `${path}.id: duplicate id ${quoted(id)}`;
  }
  ctx.ids.add(id as string);
  if (ctx.inputs.has(id as string)) {
    return `${path}.id: ${quoted(id)} collides with a math point binding`;
  }
  if (typeof node['label'] !== 'string') {
    return `${path}.label: expected a string`;
  }
  return '';
}

function checkNumberInput(node: DvRec, path: string, ctx: ValCtx): string {
  const idError = checkInputId(node, path, ctx);
  if (idError !== '') {
    return idError;
  }
  const keys = ['min', 'max', 'step'];
  for (let i = 0; i < keys.length; i += 1) {
    if (node[keys[i]] !== undefined && !isNum(node[keys[i]])) {
      return `${path}.${keys[i]}: expected a number`;
    }
  }
  if (node['type'] === 'slider' && (node['min'] === undefined || node['max'] === undefined)) {
    return `${path}: a slider needs min and max`;
  }
  if (node['min'] !== undefined && node['max'] !== undefined && (node['max'] as number) <= (node['min'] as number)) {
    return `${path}.max: expected more than min (${node['min']})`;
  }
  if (node['step'] !== undefined && (node['step'] as number) <= 0) {
    return `${path}.step: expected more than 0`;
  }
  if (!isNum(node['value'])) {
    return `${path}.value: expected a number`;
  }
  const value = node['value'] as number;
  if ((node['min'] !== undefined && value < (node['min'] as number)) || (node['max'] !== undefined && value > (node['max'] as number))) {
    const minText = node['min'] === undefined ? '-∞' : String(node['min']);
    const maxText = node['max'] === undefined ? '∞' : String(node['max']);
    return `${path}.value: expected a number from ${minText} to ${maxText}`;
  }
  if (node['unit'] !== undefined && typeof node['unit'] !== 'string') {
    return `${path}.unit: expected a string`;
  }
  ctx.inputs.set(node['id'] as string, value);
  return '';
}

function choiceValue(option: DvVal): DvVal {
  if (isRec(option)) {
    const rec = asRec(option);
    return rec['value'] !== undefined ? rec['value'] : rec['label'];
  }
  return null;
}

function checkChoice(node: DvRec, path: string, ctx: ValCtx): string {
  const idError = checkInputId(node, path, ctx);
  if (idError !== '') {
    return idError;
  }
  if (node['multi'] !== undefined && typeof node['multi'] !== 'boolean') {
    return `${path}.multi: expected a boolean`;
  }
  if (node['allowCustom'] !== undefined && typeof node['allowCustom'] !== 'boolean') {
    return `${path}.allowCustom: expected a boolean`;
  }
  const customPlaceholder = node['customPlaceholder'];
  if (customPlaceholder !== undefined) {
    if (typeof customPlaceholder !== 'string') {
      return `${path}.customPlaceholder: expected a string`;
    }
    if ((customPlaceholder as string).length > MAX_TEXT) {
      return `${path}.customPlaceholder: ${(customPlaceholder as string).length} characters exceeds the limit of ${MAX_TEXT}`;
    }
  }
  const options = node['options'];
  if (!Array.isArray(options)) {
    return `${path}.options: expected a non-empty array of { label, value }`;
  }
  const list = options as (Object | null)[];
  if (list.length === 0) {
    return `${path}.options: expected a non-empty array of { label, value }`;
  }
  const labels = new Set<string>();
  const values: DvVal[] = [];
  for (let index = 0; index < list.length; index += 1) {
    const option = list[index];
    const at = `${path}.options[${index}]`;
    if (!isRec(option)) {
      return `${at}: expected a { label, value } object`;
    }
    const rec = asRec(option);
    const keys = Object.keys(rec);
    for (let j = 0; j < keys.length; j += 1) {
      if (keys[j] !== 'label' && keys[j] !== 'value') {
        return `${at}.${keys[j]}: unknown property ${quoted(keys[j])}; allowed: label, value`;
      }
    }
    if (typeof rec['label'] !== 'string' || (rec['label'] as string).trim() === '') {
      return `${at}.label: expected a non-empty string`;
    }
    if (labels.has(rec['label'] as string)) {
      return `${at}.label: duplicate label ${quoted(rec['label'])}`;
    }
    labels.add(rec['label'] as string);
    const value = rec['value'] !== undefined ? rec['value'] : rec['label'];
    if (!isScalar(value)) {
      return `${at}.value: expected a string, a number or true/false`;
    }
    if (arrayHas(values, value)) {
      return `${at}.value: duplicate value ${quoted(value)}`;
    }
    values.push(value);
  }
  if (node['multi'] === true) {
    if (node['value'] !== undefined) {
      if (!Array.isArray(node['value'])) {
        return `${path}.value: expected an array of option values`;
      }
      const selected = node['value'] as (Object | null)[];
      const seen: DvVal[] = [];
      let customCount = 0;
      for (let index = 0; index < selected.length; index += 1) {
        const item = selected[index];
        if (!isScalar(item)) {
          return `${path}.value[${index}]: expected a string, a number or true/false`;
        }
        if (arrayHas(seen, item)) {
          return `${path}.value[${index}]: duplicate value ${quoted(item)}`;
        }
        seen.push(item);
        if (!arrayHas(values, item)) {
          if (node['allowCustom'] === true && typeof item === 'string' && (item as string).trim() !== ''
            && (item as string).length <= MAX_TEXT && customCount < 1) {
            customCount += 1;
          } else {
            return `${path}.value[${index}]: expected one of the options' values`;
          }
        }
      }
    }
    const listValue: (Object | null)[] = [];
    if (Array.isArray(node['value'])) {
      const source = node['value'] as (Object | null)[];
      for (let i = 0; i < source.length; i += 1) {
        listValue.push(source[i]);
      }
    }
    ctx.inputs.set(node['id'] as string, listValue);
    return '';
  }
  const chosen = node['value'] !== undefined ? node['value'] : choiceValue(list[0]);
  const validCustom = node['allowCustom'] === true && typeof chosen === 'string' && (chosen as string).trim() !== ''
    && (chosen as string).length <= MAX_TEXT;
  if (!arrayHas(values, chosen) && !validCustom) {
    return `${path}.value: expected one of the options' values`;
  }
  ctx.inputs.set(node['id'] as string, chosen);
  return '';
}

function checkToggle(node: DvRec, path: string, ctx: ValCtx): string {
  const idError = checkInputId(node, path, ctx);
  if (idError !== '') {
    return idError;
  }
  if (node['value'] !== undefined && typeof node['value'] !== 'boolean') {
    return `${path}.value: expected true or false`;
  }
  ctx.inputs.set(node['id'] as string, node['value'] === true);
  return '';
}

function checkTextInput(node: DvRec, path: string, ctx: ValCtx): string {
  const idError = checkInputId(node, path, ctx);
  if (idError !== '') {
    return idError;
  }
  if (node['placeholder'] !== undefined && typeof node['placeholder'] !== 'string') {
    return `${path}.placeholder: expected a string`;
  }
  if (node['value'] !== undefined) {
    if (typeof node['value'] !== 'string') {
      return `${path}.value: expected a string`;
    }
    if ((node['value'] as string).length > MAX_TEXT) {
      return `${path}.value: ${(node['value'] as string).length} characters exceeds the limit of ${MAX_TEXT}`;
    }
  }
  if (node['multiline'] !== undefined && typeof node['multiline'] !== 'boolean') {
    return `${path}.multiline: expected a boolean`;
  }
  if (node['readOnly'] !== undefined && typeof node['readOnly'] !== 'boolean') {
    return `${path}.readOnly: expected a boolean`;
  }
  const maxLength = node['maxLength'];
  if (maxLength !== undefined && (typeof maxLength !== 'number' || !Number.isInteger(maxLength as number)
    || (maxLength as number) < 1 || (maxLength as number) > MAX_TEXT)) {
    return `${path}.maxLength: expected a whole number from 1 to ${MAX_TEXT}`;
  }
  if (maxLength !== undefined && typeof node['value'] === 'string' && (node['value'] as string).length > (maxLength as number)) {
    return `${path}.value: ${(node['value'] as string).length} characters exceeds maxLength ${maxLength}`;
  }
  ctx.inputs.set(node['id'] as string, typeof node['value'] === 'string' ? node['value'] : '');
  return '';
}

function richId(node: DvRec, path: string, ctx: ValCtx): string {
  const id = node['id'];
  if (id === '__proto__') {
    return `${path}.id: "__proto__" cannot be an id`;
  }
  if (!isSafeId(id)) {
    return `${path}.id: an interaction id is letters, digits and _, and starts with a letter or _`;
  }
  if (ctx.ids.has(id as string)) {
    return `${path}.id: duplicate id ${quoted(id)}`;
  }
  ctx.ids.add(id as string);
  if (ctx.inputs.has(id as string)) {
    return `${path}.id: ${quoted(id)} collides with a math point binding`;
  }
  return '';
}

function isPair(value: DvVal): boolean {
  if (!Array.isArray(value)) {
    return false;
  }
  const list = value as (Object | null)[];
  return list.length === 2 && isNum(list[0]) && isNum(list[1])
    && Math.abs(list[0] as number) <= 1e7 && Math.abs(list[1] as number) <= 1e7;
}

function keysOnly(rec: DvRec, allowedKeys: string[]): boolean {
  const keys = Object.keys(rec);
  for (let i = 0; i < keys.length; i += 1) {
    if (allowedKeys.indexOf(keys[i]) < 0) {
      return false;
    }
  }
  return true;
}

function mathDefaults(node: DvRec): DvRec {
  const out: DvRec = {};
  const points = node['mathPoints'];
  if (Array.isArray(points)) {
    const list = points as (Object | null)[];
    for (let i = 0; i < list.length; i += 1) {
      if (!isRec(list[i])) {
        continue;
      }
      const point = asRec(list[i]);
      const id = point['id'];
      if (typeof id === 'string') {
        out[id as string] = [point['x'], point['y']];
      }
    }
  }
  return out;
}

function checkRichNode(node: DvRec, path: string, ctx: ValCtx): string {
  const idError = richId(node, path, ctx);
  if (idError !== '') {
    return idError;
  }
  if (node['caption'] !== undefined && typeof node['caption'] !== 'string') {
    return `${path}.caption: expected a string`;
  }
  if (node['type'] === 'math') {
    const mathError = checkMathNode(node, path, ctx);
    if (mathError !== '') {
      return mathError;
    }
    ctx.inputs.set(node['id'] as string, mathDefaults(node));
    return '';
  }
  if (node['type'] === 'flow') {
    const flowError = checkFlowNode(node, path, ctx);
    if (flowError !== '') {
      return flowError;
    }
    ctx.inputs.set(node['id'] as string, '');
    return '';
  }
  const locations = node['locations'];
  if (!Array.isArray(locations)) {
    return `${path}.locations: expected 1 to 60 locations`;
  }
  const list = locations as (Object | null)[];
  if (list.length < 1 || list.length > 60) {
    return `${path}.locations: expected 1 to 60 locations`;
  }
  const ids = new Set<string>();
  for (let index = 0; index < list.length; index += 1) {
    const location = list[index];
    const at = `${path}.locations[${index}]`;
    if (!isRec(location)) {
      return `${at}.id: expected a unique safe location id`;
    }
    const rec = asRec(location);
    if (!isSafeId(rec['id']) || ids.has(rec['id'] as string)) {
      return `${at}.id: expected a unique safe location id`;
    }
    if (!keysOnly(rec, ['id', 'label', 'detail', 'coordinates'])) {
      return `${at}: unknown location property`;
    }
    let error = richLabel(rec['label'], `${at}.label`);
    if (error === '' && rec['detail'] !== undefined && typeof rec['detail'] !== 'string') {
      error = `${at}.detail: expected a string`;
    }
    if (error === '') {
      const coords = rec['coordinates'];
      if (!isPair(coords)) {
        error = `${at}.coordinates: expected [longitude, latitude]`;
      } else {
        const pairValue = coords as (Object | null)[];
        if (Math.abs(pairValue[0] as number) > 180 || Math.abs(pairValue[1] as number) > 90) {
          error = `${at}.coordinates: expected [longitude, latitude]`;
        }
      }
    }
    if (error !== '') {
      return error;
    }
    ids.add(rec['id'] as string);
  }
  const center = node['center'];
  if (center !== undefined) {
    if (!isPair(center)) {
      return `${path}.center: expected [longitude, latitude]`;
    }
    const pairValue = center as (Object | null)[];
    if (Math.abs(pairValue[0] as number) > 180 || Math.abs(pairValue[1] as number) > 90) {
      return `${path}.center: expected [longitude, latitude]`;
    }
  }
  const zoom = node['zoom'];
  if (zoom !== undefined && (!isNum(zoom) || (zoom as number) < 0 || (zoom as number) > 22)) {
    return `${path}.zoom: expected a number from 0 to 22`;
  }
  const routes = node['routes'];
  if (routes !== undefined) {
    if (!Array.isArray(routes)) {
      return `${path}.routes: expected at most 8 routes`;
    }
    const routeList = routes as (Object | null)[];
    if (routeList.length > 8) {
      return `${path}.routes: expected at most 8 routes`;
    }
    for (let index = 0; index < routeList.length; index += 1) {
      const route = routeList[index];
      if (!isRec(route)) {
        return `${path}.routes[${index}]: expected a route with 2 to 200 coordinates`;
      }
      const rec = asRec(route);
      if (!keysOnly(rec, ['label', 'coordinates']) || !Array.isArray(rec['coordinates'])) {
        return `${path}.routes[${index}]: expected a route with 2 to 200 coordinates`;
      }
      const coords = rec['coordinates'] as (Object | null)[];
      if (coords.length < 2 || coords.length > 200) {
        return `${path}.routes[${index}]: expected a route with 2 to 200 coordinates`;
      }
      for (let j = 0; j < coords.length; j += 1) {
        if (!isPair(coords[j])) {
          return `${path}.routes[${index}]: invalid coordinates`;
        }
        const pairValue = coords[j] as (Object | null)[];
        if (Math.abs(pairValue[0] as number) > 180 || Math.abs(pairValue[1] as number) > 90) {
          return `${path}.routes[${index}]: invalid coordinates`;
        }
      }
    }
  }
  ctx.inputs.set(node['id'] as string, '');
  return '';
}

function checkMathNode(node: DvRec, path: string, ctx: ValCtx): string {
  const points = node['mathPoints'];
  if (!Array.isArray(points)) {
    return `${path}.mathPoints: expected 1 to 8 points`;
  }
  const list = points as (Object | null)[];
  if (list.length < 1 || list.length > 8) {
    return `${path}.mathPoints: expected 1 to 8 points`;
  }
  const ids = new Set<string>();
  for (let index = 0; index < list.length; index += 1) {
    const point = list[index];
    const at = `${path}.mathPoints[${index}]`;
    if (!isRec(point)) {
      return `${at}.id: expected a unique safe point id`;
    }
    const rec = asRec(point);
    if (!isSafeId(rec['id']) || ids.has(rec['id'] as string)) {
      return `${at}.id: expected a unique safe point id`;
    }
    if (!keysOnly(rec, ['id', 'label', 'x', 'y', 'constrain'])) {
      return `${at}: unknown point property`;
    }
    if (!isNum(rec['x']) || !isNum(rec['y']) || Math.abs(rec['x'] as number) > 1e6 || Math.abs(rec['y'] as number) > 1e6) {
      return `${at}: expected finite x/y within ±1000000`;
    }
    if (rec['label'] !== undefined && typeof rec['label'] !== 'string') {
      return `${at}.label: expected a string`;
    }
    if (rec['constrain'] !== undefined && !includesValue(rec['constrain'], ['free', 'horizontal', 'vertical'])) {
      return `${at}.constrain: expected free, horizontal or vertical`;
    }
    ids.add(rec['id'] as string);
    const pointId = rec['id'] as string;
    const bindings = [`${pointId}X`, `${pointId}Y`];
    for (let j = 0; j < bindings.length; j += 1) {
      if (ctx.inputs.has(bindings[j]) || bindings[j] === node['id']) {
        return `${at}: duplicate binding ${bindings[j]}`;
      }
      const endsX = bindings[j].endsWith('X');
      ctx.inputs.set(bindings[j], endsX ? rec['x'] : rec['y']);
    }
  }
  const curves = node['curves'];
  if (curves !== undefined) {
    if (!Array.isArray(curves)) {
      return `${path}.curves: expected at most 4 curves`;
    }
    const curveList = curves as (Object | null)[];
    if (curveList.length > 4) {
      return `${path}.curves: expected at most 4 curves`;
    }
    for (let index = 0; index < curveList.length; index += 1) {
      const curve = curveList[index];
      const at = `${path}.curves[${index}]`;
      if (!isRec(curve)) {
        return `${at}: unknown curve property`;
      }
      const rec = asRec(curve);
      if (!keysOnly(rec, ['label', 'expression', 'parametric'])) {
        return `${at}: unknown curve property`;
      }
      if (rec['label'] !== undefined && typeof rec['label'] !== 'string') {
        return `${at}.label: expected a string`;
      }
      const hasExpression = typeof rec['expression'] === 'string';
      if (hasExpression === (rec['parametric'] !== undefined)) {
        return `${at}: give expression, or parametric { x, y, t? }`;
      }
      if (hasExpression) {
        const expression = rec['expression'] as string;
        if (expression.length > 300) {
          return `${at}.expression: expected a bounded formula`;
        }
        const compiled = compileFormula(expression);
        if (compiled.error !== '') {
          return `${at}.expression: ${compiled.error}`;
        }
        const use = new FormulaUse();
        use.source = expression;
        use.path = `${at}.expression`;
        use.kind = 'curve';
        ctx.formulas.push(use);
      } else {
        const parametric = rec['parametric'];
        if (!isRec(parametric)) {
          return `${at}.parametric: expected { x, y, t? }`;
        }
        const param = asRec(parametric);
        if (!keysOnly(param, ['x', 'y', 't'])) {
          return `${at}.parametric: expected { x, y, t? }`;
        }
        const axes = ['x', 'y'];
        for (let j = 0; j < axes.length; j += 1) {
          const axis = param[axes[j]];
          if (typeof axis !== 'string' || (axis as string).length > 300) {
            return `${at}.parametric.${axes[j]}: expected a bounded formula`;
          }
          const compiled = compileFormula(axis as string);
          if (compiled.error !== '') {
            return `${at}.parametric.${axes[j]}: ${compiled.error}`;
          }
          const use = new FormulaUse();
          use.source = axis as string;
          use.path = `${at}.parametric.${axes[j]}`;
          use.kind = 'parametric';
          ctx.formulas.push(use);
        }
        const t = param['t'];
        if (t !== undefined) {
          if (!isPair(t)) {
            return `${at}.parametric.t: expected two distinct finite numbers`;
          }
          const pairValue = t as (Object | null)[];
          if (pairValue[0] === pairValue[1]) {
            return `${at}.parametric.t: expected two distinct finite numbers`;
          }
        }
      }
    }
  }
  const pairKeys = ['domain', 'range'];
  for (let i = 0; i < pairKeys.length; i += 1) {
    const value = node[pairKeys[i]];
    if (value !== undefined) {
      if (!isPair(value)) {
        return `${path}.${pairKeys[i]}: expected two distinct finite numbers`;
      }
      const pairValue = value as (Object | null)[];
      if (pairValue[0] === pairValue[1]) {
        return `${path}.${pairKeys[i]}: expected two distinct finite numbers`;
      }
    }
  }
  if (node['panZoom'] !== undefined && typeof node['panZoom'] !== 'boolean') {
    return `${path}.panZoom: expected a boolean`;
  }
  const vectors = node['vectors'];
  if (vectors !== undefined) {
    if (!Array.isArray(vectors)) {
      return `${path}.vectors: expected at most 8 vectors`;
    }
    const list2 = vectors as (Object | null)[];
    if (list2.length > 8) {
      return `${path}.vectors: expected at most 8 vectors`;
    }
    for (let index = 0; index < list2.length; index += 1) {
      const vector = list2[index];
      const at = `${path}.vectors[${index}]`;
      if (!isRec(vector)) {
        return `${at}: expected { from, to, label? }`;
      }
      const rec = asRec(vector);
      if (!keysOnly(rec, ['from', 'to', 'label'])) {
        return `${at}: expected { from, to, label? }`;
      }
      if (!isPair(rec['from']) || !isPair(rec['to'])) {
        return `${at}: expected [x, y] for from and to`;
      }
      if (rec['label'] !== undefined && typeof rec['label'] !== 'string') {
        return `${at}.label: expected a string`;
      }
    }
  }
  const intervals = node['intervals'];
  if (intervals !== undefined) {
    if (!Array.isArray(intervals)) {
      return `${path}.intervals: expected at most 8 intervals`;
    }
    const list2 = intervals as (Object | null)[];
    if (list2.length > 8) {
      return `${path}.intervals: expected at most 8 intervals`;
    }
    for (let index = 0; index < list2.length; index += 1) {
      const interval = list2[index];
      const at = `${path}.intervals[${index}]`;
      if (!isRec(interval)) {
        return `${at}: expected { from, to, label? }`;
      }
      const rec = asRec(interval);
      if (!keysOnly(rec, ['from', 'to', 'label'])) {
        return `${at}: expected { from, to, label? }`;
      }
      if (!isNum(rec['from']) || !isNum(rec['to']) || rec['from'] === rec['to']) {
        return `${at}: expected two distinct finite numbers`;
      }
      if (rec['label'] !== undefined && typeof rec['label'] !== 'string') {
        return `${at}.label: expected a string`;
      }
    }
  }
  return '';
}

function checkFlowNode(node: DvRec, path: string, ctx: ValCtx): string {
  const nodes = node['nodes'];
  if (!Array.isArray(nodes)) {
    return `${path}.nodes: expected 1 to 40 nodes`;
  }
  const list = nodes as (Object | null)[];
  if (list.length < 1 || list.length > 40) {
    return `${path}.nodes: expected 1 to 40 nodes`;
  }
  const ids = new Set<string>();
  for (let index = 0; index < list.length; index += 1) {
    const item = list[index];
    const at = `${path}.nodes[${index}]`;
    if (!isRec(item)) {
      return `${at}.id: expected a unique safe node id`;
    }
    const rec = asRec(item);
    if (!isSafeId(rec['id']) || ids.has(rec['id'] as string)) {
      return `${at}.id: expected a unique safe node id`;
    }
    if (!keysOnly(rec, ['id', 'label', 'detail', 'x', 'y', 'tone', 'emphasis', 'group'])) {
      return `${at}: unknown node property`;
    }
    let error = richLabel(rec['label'], `${at}.label`);
    if (error === '' && rec['detail'] !== undefined && typeof rec['detail'] !== 'string') {
      error = `${at}.detail: expected a string`;
    }
    if (error === '' && (!isNum(rec['x']) || !isNum(rec['y']))) {
      error = `${at}: expected finite x/y`;
    }
    if (error !== '') {
      return error;
    }
    const tones = ['neutral', 'accent', 'success', 'warn', 'bad'];
    if (rec['tone'] !== undefined && !includesValue(rec['tone'], tones)) {
      return `${at}.tone: unsupported tone`;
    }
    if (rec['emphasis'] !== undefined && typeof rec['emphasis'] !== 'boolean') {
      return `${at}.emphasis: expected a boolean`;
    }
    ids.add(rec['id'] as string);
  }
  const edges = node['edges'];
  if (edges !== undefined) {
    if (!Array.isArray(edges)) {
      return `${path}.edges: expected at most 80 edges`;
    }
    const edgeList = edges as (Object | null)[];
    if (edgeList.length > 80) {
      return `${path}.edges: expected at most 80 edges`;
    }
    for (let index = 0; index < edgeList.length; index += 1) {
      const edge = edgeList[index];
      const at = `${path}.edges[${index}]`;
      if (!isRec(edge)) {
        return `${at}: expected a safe edge object`;
      }
      const rec = asRec(edge);
      if (!isName(rec['id']) || !keysOnly(rec, ['id', 'source', 'target', 'label', 'tone', 'style', 'flow', 'width'])) {
        return `${at}: expected a safe edge object`;
      }
      if (rec['width'] !== undefined && (!isNum(rec['width']) || (rec['width'] as number) < 1 || (rec['width'] as number) > 6)) {
        return `${at}.width: expected a number from 1 to 6`;
      }
      if (!ids.has(rec['source'] as string) || !ids.has(rec['target'] as string) || rec['source'] === rec['target']) {
        return `${at}: source and target must be distinct declared nodes`;
      }
      if (rec['label'] !== undefined && typeof rec['label'] !== 'string') {
        return `${at}.label: expected a string`;
      }
      const tones = ['neutral', 'accent', 'success', 'warn', 'bad'];
      if (rec['tone'] !== undefined && !includesValue(rec['tone'], tones)) {
        return `${at}.tone: unsupported tone`;
      }
      if (rec['style'] !== undefined && !includesValue(rec['style'], ['solid', 'dashed', 'dotted'])) {
        return `${at}.style: expected solid, dashed or dotted`;
      }
      if (rec['flow'] !== undefined && !includesValue(rec['flow'], ['forward', 'reverse', 'none'])) {
        return `${at}.flow: expected forward, reverse or none`;
      }
    }
  }
  if (node['direction'] !== undefined && !includesValue(node['direction'], ['LR', 'TB'])) {
    return `${path}.direction: expected LR or TB`;
  }
  const groups = node['groups'];
  if (groups !== undefined) {
    if (!Array.isArray(groups)) {
      return `${path}.groups: expected at most 8 groups`;
    }
    const groupList = groups as (Object | null)[];
    if (groupList.length > 8) {
      return `${path}.groups: expected at most 8 groups`;
    }
    const groupIds = new Set<string>();
    const owned = new Set<string>();
    for (let index = 0; index < groupList.length; index += 1) {
      const group = groupList[index];
      const at = `${path}.groups[${index}]`;
      if (!isRec(group)) {
        return `${at}.id: expected a unique safe group id that is not a node id`;
      }
      const rec = asRec(group);
      if (!isSafeId(rec['id']) || groupIds.has(rec['id'] as string) || ids.has(rec['id'] as string)) {
        return `${at}.id: expected a unique safe group id that is not a node id`;
      }
      if (!keysOnly(rec, ['id', 'label', 'nodes', 'x', 'y', 'width', 'height'])) {
        return `${at}: unknown group property`;
      }
      if (rec['label'] !== undefined && typeof rec['label'] !== 'string') {
        return `${at}.label: expected a string`;
      }
      const groupNodes = rec['nodes'];
      if (groupNodes !== undefined) {
        if (!Array.isArray(groupNodes)) {
          return `${at}.nodes: expected declared node ids`;
        }
        const memberIds = groupNodes as (Object | null)[];
        for (let j = 0; j < memberIds.length; j += 1) {
          if (typeof memberIds[j] !== 'string' || !ids.has(memberIds[j] as string)) {
            return `${at}.nodes: expected declared node ids`;
          }
        }
      }
      const members = Array.isArray(groupNodes) ? groupNodes as (Object | null)[] : [];
      for (let j = 0; j < members.length; j += 1) {
        const memberId = members[j];
        if (owned.has(memberId as string)) {
          return `${at}.nodes: ${quoted(memberId)} is already in another group`;
        }
        owned.add(memberId as string);
      }
      groupIds.add(rec['id'] as string);
    }
    for (let i = 0; i < list.length; i += 1) {
      const item = asRec(list[i]);
      if (item['group'] !== undefined && (typeof item['group'] !== 'string' || !groupIds.has(item['group'] as string))) {
        return `${path}.nodes: ${quoted(item['group'])} is not a declared group`;
      }
    }
  } else {
    for (let i = 0; i < list.length; i += 1) {
      if (asRec(list[i])['group'] !== undefined) {
        return `${path}.nodes: declare groups before assigning a node to one`;
      }
    }
  }
  return '';
}

function checkOptions(node: DvRec, path: string, ctx: ValCtx): string {
  const idError = checkId(node, path, ctx);
  if (idError !== '') {
    return idError;
  }
  if (node['multi'] !== undefined && typeof node['multi'] !== 'boolean') {
    return `${path}.multi: expected a boolean`;
  }
  if (node['allowCustom'] !== undefined && typeof node['allowCustom'] !== 'boolean') {
    return `${path}.allowCustom: expected a boolean`;
  }
  const customPlaceholder = node['customPlaceholder'];
  if (customPlaceholder !== undefined) {
    if (typeof customPlaceholder !== 'string') {
      return `${path}.customPlaceholder: expected a string`;
    }
    if ((customPlaceholder as string).length > MAX_TEXT) {
      return `${path}.customPlaceholder: ${(customPlaceholder as string).length} characters exceeds the limit of ${MAX_TEXT}`;
    }
  }
  const options = node['options'];
  if (!Array.isArray(options)) {
    return `${path}.options: expected an array of 1 to ${MAX_OPTIONS} options`;
  }
  const list = options as (Object | null)[];
  if (list.length < 1 || list.length > MAX_OPTIONS) {
    return `${path}.options: expected 1 to ${MAX_OPTIONS} options; got ${list.length}`;
  }
  const labels = new Set<string>();
  for (let index = 0; index < list.length; index += 1) {
    const option = list[index];
    const at = `${path}.options[${index}]`;
    if (!isRec(option)) {
      return `${at}: expected an option object`;
    }
    const rec = asRec(option);
    const keys = Object.keys(rec);
    for (let j = 0; j < keys.length; j += 1) {
      if (keys[j] !== 'label' && keys[j] !== 'description') {
        return `${at}.${keys[j]}: unknown property ${quoted(keys[j])}; allowed: label, description`;
      }
    }
    if (typeof rec['label'] !== 'string' || (rec['label'] as string).trim() === '') {
      return `${at}.label: expected a non-empty string`;
    }
    if (labels.has(rec['label'] as string)) {
      return `${at}.label: duplicate label ${quoted(rec['label'])}`;
    }
    labels.add(rec['label'] as string);
    if (rec['description'] !== undefined && typeof rec['description'] !== 'string') {
      return `${at}.description: expected a string`;
    }
  }
  return '';
}

function checkConfirm(node: DvRec, path: string, ctx: ValCtx): string {
  const idError = checkId(node, path, ctx);
  if (idError !== '') {
    return idError;
  }
  if (node['confirmLabel'] !== undefined && typeof node['confirmLabel'] !== 'string') {
    return `${path}.confirmLabel: expected a string`;
  }
  if (node['cancelLabel'] !== undefined && typeof node['cancelLabel'] !== 'string') {
    return `${path}.cancelLabel: expected a string`;
  }
  return '';
}

function checkForm(node: DvRec, path: string, ctx: ValCtx): string {
  const idError = checkId(node, path, ctx);
  if (idError !== '') {
    return idError;
  }
  if (node['submitLabel'] !== undefined && typeof node['submitLabel'] !== 'string') {
    return `${path}.submitLabel: expected a string`;
  }
  if (node['cancelLabel'] !== undefined && typeof node['cancelLabel'] !== 'string') {
    return `${path}.cancelLabel: expected a string`;
  }
  const fields = node['fields'];
  if (!Array.isArray(fields)) {
    return `${path}.fields: expected an array of at most ${MAX_FIELDS} fields`;
  }
  const list = fields as (Object | null)[];
  if (list.length > MAX_FIELDS) {
    return `${path}.fields: ${list.length} fields exceeds the limit of ${MAX_FIELDS}`;
  }
  const seen = new Set<string>();
  for (let index = 0; index < list.length; index += 1) {
    const field = list[index];
    const at = `${path}.fields[${index}]`;
    if (!isRec(field)) {
      return `${at}: expected a field object`;
    }
    const rec = asRec(field);
    const keys = Object.keys(rec);
    for (let j = 0; j < keys.length; j += 1) {
      if (FIELD_PROPS.indexOf(keys[j]) < 0) {
        return `${at}.${keys[j]}: unknown property ${quoted(keys[j])}; allowed: ${allowed(FIELD_PROPS)}`;
      }
    }
    const fieldId = rec['id'];
    if (typeof fieldId !== 'string' || fieldId === '') {
      return `${at}.id: expected a non-empty string`;
    }
    if (fieldId === '__proto__') {
      return `${at}.id: "__proto__" cannot be an id`;
    }
    if (seen.has(fieldId as string)) {
      return `${at}.id: duplicate field id ${quoted(fieldId)}`;
    }
    seen.add(fieldId as string);
    if (typeof rec['label'] !== 'string') {
      return `${at}.label: expected a string`;
    }
    if (rec['placeholder'] !== undefined && typeof rec['placeholder'] !== 'string') {
      return `${at}.placeholder: expected a string`;
    }
    if (rec['value'] !== undefined) {
      if (typeof rec['value'] !== 'string') {
        return `${at}.value: expected a string`;
      }
      if ((rec['value'] as string).length > MAX_TEXT) {
        return `${at}.value: ${(rec['value'] as string).length} characters exceeds the limit of ${MAX_TEXT}`;
      }
    }
    if (rec['multiline'] !== undefined && typeof rec['multiline'] !== 'boolean') {
      return `${at}.multiline: expected a boolean`;
    }
    if (rec['readOnly'] !== undefined && typeof rec['readOnly'] !== 'boolean') {
      return `${at}.readOnly: expected a boolean`;
    }
  }
  return '';
}

function checkSubmit(node: DvRec, path: string, ctx: ValCtx): string {
  const idError = checkId(node, path, ctx);
  if (idError !== '') {
    return idError;
  }
  if (node['label'] !== undefined && typeof node['label'] !== 'string') {
    return `${path}.label: expected a string`;
  }
  return '';
}

function checkId(node: DvRec, path: string, ctx: ValCtx): string {
  const id = node['id'];
  if (typeof id !== 'string' || id === '') {
    return `${path}.id: expected a non-empty string`;
  }
  if (id === '__proto__') {
    return `${path}.id: "__proto__" cannot be an id`;
  }
  if (ctx.ids.has(id as string)) {
    return `${path}.id: duplicate id ${quoted(id)}`;
  }
  ctx.ids.add(id as string);
  return '';
}

function checkFormulas(ctx: ValCtx): string {
  const userNames: string[] = [];
  ctx.inputs.forEach((value: DvVal, key: string) => userNames.push(key));
  ctx.lets.forEach((value: LetEntry, key: string) => userNames.push(key));
  const known = new Set<string>();
  for (let i = 0; i < userNames.length; i += 1) {
    known.add(userNames[i]);
  }
  MATH_CONSTANTS.forEach((value: DvVal, key: string) => known.add(key));
  const lets = new Map<string, FNode>();
  const letNames: string[] = [];
  ctx.lets.forEach((entry: LetEntry, name: string) => letNames.push(name));
  for (let i = 0; i < letNames.length; i += 1) {
    const name = letNames[i];
    const entry = ctx.lets.get(name) as LetEntry;
    if (ctx.inputs.has(name)) {
      return `${entry.path}: ${quoted(name)} is already an input id`;
    }
    const compiled = compileFormula(entry.source);
    if (compiled.error !== '') {
      return `${entry.path}: ${compiled.error}`;
    }
    for (let j = 0; j < compiled.names.length; j += 1) {
      if (!known.has(compiled.names[j])) {
        return `${entry.path}: unknown name ${quoted(compiled.names[j])}; known: ${allowed(userNames) || '(none)'}`;
      }
    }
    if (compiled.tree !== undefined) {
      lets.set(name, compiled.tree);
    }
  }
  const lookup = createScope(ctx.inputs, lets);
  let formulaError = '';
  for (let i = 0; i < letNames.length; i += 1) {
    const name = letNames[i];
    const entry = ctx.lets.get(name) as LetEntry;
    const tree = lets.get(name);
    if (tree === undefined) {
      continue;
    }
    const result = evaluate(tree, lookup);
    if (result.error !== '' && formulaError === '') {
      formulaError = `${entry.path}: ${result.error}`;
    }
  }
  if (formulaError !== '') {
    return formulaError;
  }
  for (let i = 0; i < ctx.formulas.length; i += 1) {
    const formula = ctx.formulas[i];
    const compiled = compileFormula(formula.source);
    if (compiled.error !== '') {
      return `${formula.path}: ${compiled.error}`;
    }
    if (formula.kind === 'curve' || formula.kind === 'parametric') {
      const free = formula.kind === 'curve' ? 'x' : 't';
      const knownList: string[] = [free];
      for (let k = 0; k < userNames.length; k += 1) {
        knownList.push(userNames[k]);
      }
      for (let j = 0; j < compiled.names.length; j += 1) {
        const item = compiled.names[j];
        if (item !== free && !known.has(item)) {
          return `${formula.path}: unknown name ${quoted(item)}; known: ${allowed(knownList)}`;
        }
      }
      continue;
    }
    for (let j = 0; j < compiled.names.length; j += 1) {
      if (!known.has(compiled.names[j])) {
        return `${formula.path}: unknown name ${quoted(compiled.names[j])}; known: ${allowed(userNames) || '(none)'}`;
      }
    }
    if (compiled.tree === undefined) {
      continue;
    }
    const result = evaluate(compiled.tree, lookup);
    if (result.error !== '') {
      return `${formula.path}: ${result.error}`;
    }
    const kindIssue = kindProblem(result.value, formula.kind);
    if (kindIssue !== '') {
      return `${formula.path}: the formula gives ${quoted(result.value)}; ${kindIssue}`;
    }
    if (formula.nonNegative && isNum(result.value) && (result.value as number) < 0) {
      return `${formula.path}: the formula gives ${quoted(result.value)}; expected a number from 0 up`;
    }
  }
  return '';
}

function kindProblem(value: DvVal, kind: string): string {
  if (kind === 'number') {
    return isNum(value) ? '' : 'expected a number';
  }
  if (kind === 'string') {
    return isScalar(value) ? '' : 'expected text';
  }
  return isScalar(value) ? '' : 'expected a string or a number';
}

function cellText(value: DvVal): string {
  if (typeof value === 'string') {
    return value as string;
  }
  const text = JSON.stringify(value);
  return text === undefined ? '' : text;
}
