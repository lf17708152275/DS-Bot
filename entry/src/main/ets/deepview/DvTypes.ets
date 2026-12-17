// Deep View DSL 编译器 —— ArkTS 共享值模型。
//
// 移植自 `ds-bot/src/deep-view/`（RN 权威源，v0.4.12），按 D-084 登记：
// JS 侧「任意 JSON 值」在 ArkTS 里落成 `Object | null`（null 必须显式建模，
// ArkTS strict 下 `Object` 不含 null；`Record<string, Object | null>` 已用
// `arkts_check` 验证可用）。数组是 `(Object | null)[]`，对象是
// `Record<string, Object | null>` —— 与 RN 的 `normalizeView` 输出逐字段同形，
// 便于对拍直接 JSON 比对。
//
// 这里只放「值」层面的纯函数；AST/Token 等类型在 lang/ 下。

/** 一个 Deep View 值：标量（string/number/boolean）、数组、对象或 null。 */
export type DvVal = Object | null;
/** 一个归一化后的视图节点 / 任意 JSON 对象。 */
export type DvRec = Record<string, DvVal>;
/** 一个 JSON 数组。 */
export type DvList = (Object | null)[];

/** RN `isRecord`：非 null、非数组的 object。 */
export function isRec(value: DvVal | undefined): boolean {
  return value !== undefined && value !== null && typeof value === 'object' && !Array.isArray(value);
}

/** 显式断言成对象（调用方已用 `isRec` 判过）。 */
export function asRec(value: DvVal | undefined): DvRec {
  return value as DvRec;
}

/** 读一个键（缺键与「值为 undefined」不可分；lower/normalize 从不写 undefined）。 */
export function get(rec: DvRec, key: string): DvVal | undefined {
  return rec[key];
}

/** RN `Object.hasOwn` 的等价：显式写过的键（含 null）都算有。 */
export function hasKey(rec: DvRec, key: string): boolean {
  return rec[key] !== undefined;
}

/** RN `setOwn`：直接写自有键（本工程无原型链顾虑）。 */
export function setProp(rec: DvRec, key: string, value: DvVal): void {
  rec[key] = value;
}

/** 取对象字段（对象才返回，否则 undefined）。 */
export function recOf(rec: DvRec, key: string): DvRec | undefined {
  const value = rec[key];
  return isRec(value) ? asRec(value) : undefined;
}

/** 取数组字段（数组才返回，否则 undefined）。 */
export function listOf(rec: DvRec, key: string): DvList | undefined {
  const value = rec[key];
  return Array.isArray(value) ? value as DvList : undefined;
}

/** 取字符串字段（严格 string）。 */
export function strOf(rec: DvRec, key: string, fallback: string): string {
  const value = rec[key];
  return typeof value === 'string' ? value as string : fallback;
}

/** 取数字字段（严格有限 number）。 */
export function numOf(rec: DvRec, key: string, fallback: number): number {
  const value = rec[key];
  return typeof value === 'number' && Number.isFinite(value) ? value as number : fallback;
}

/** 复制一个对象（浅拷贝，保持键序）。 */
export function cloneRec(rec: DvRec): DvRec {
  const out: DvRec = {};
  const keys = Object.keys(rec);
  for (let i = 0; i < keys.length; i += 1) {
    out[keys[i]] = rec[keys[i]];
  }
  return out;
}

/** 复制并去掉一个键（ArkTS 禁 `delete`，统一用重建）。 */
export function withoutKey(rec: DvRec, key: string): DvRec {
  const out: DvRec = {};
  const keys = Object.keys(rec);
  for (let i = 0; i < keys.length; i += 1) {
    if (keys[i] !== key) {
      out[keys[i]] = rec[keys[i]];
    }
  }
  return out;
}

/** RN `isNumber`：有限数字。 */
export function isNum(value: DvVal | undefined): boolean {
  return typeof value === 'number' && Number.isFinite(value as number);
}

/** RN `isScalar`：string / boolean / 有限 number。 */
export function isScalar(value: DvVal | undefined): boolean {
  return typeof value === 'string' || typeof value === 'boolean' || isNum(value);
}

/** `Array.isArray` 后转成 JSON 数组。 */
export function asList(value: DvVal | undefined): DvList {
  return Array.isArray(value) ? value as DvList : [];
}
