// Release Notes 数据生成器（v0.4.15，D-116）。
//
// 直读上游 `<rnRoot>/ds-bot/src/shared/release-notes-generated.js` 里的 `RELEASE_NOTES`
// 数组（JSON 字面量），机械生成 `entry/src/main/ets/data/ReleaseNotesData.ets`。
// 只搬结构、不动文案：zh/en 两套文案与 RN 逐字一致。
//
// 用法：node tools/parity/gen-release-notes-ets.mjs [RN_ROOT] [ETS_OUT]

import { DEFAULT_RN_ROOT, etsString, readUpstream, writeFileEnsured } from './lib/upstream.mjs';

const rnRoot = process.argv[2] ?? DEFAULT_RN_ROOT;
const etsOut = process.argv[3] ?? 'entry/src/main/ets/data/ReleaseNotesData.ets';

const source = readUpstream(rnRoot, 'ds-bot/src/shared/release-notes-generated.js');
const start = source.indexOf('[');
const end = source.lastIndexOf(']');
if (start < 0 || end < start) {
  throw new Error('RELEASE_NOTES array not found in release-notes-generated.js');
}
const releases = JSON.parse(source.slice(start, end + 1));

const q = etsString;
let ets = `// 由 \`tools/parity/gen-release-notes-ets.mjs\` 从 RN v0.4.15
// \`ds-bot/src/shared/release-notes-generated.js\` 生成。**不要手改**：
// 重跑生成器即可跟上 RN 的发布说明。
//
// 生成器只搬结构、不动文案：zh/en 两套文案与 RN 逐字一致。

/** 赞助块（RN \`ReleaseSponsorNote\`）。可选字段用 \`''\` 空串哨兵。 */
export class ReleaseSponsorNote {
  title: string = '';
  body: string = '';
  provider: string = '';
  url: string = '';
  ctaLabel: string = '';
  setupLabel: string = '';
}

/** 一个语言下的发布说明（RN \`ReleaseLocaleNotes\`）。 */
export class ReleaseNoteBlock {
  intro: string = '';
  items: string[] = [];
  outro: string = '';
  sponsor?: ReleaseSponsorNote;
}

/** 一个版本的发布说明（RN \`ReleaseNotesEntry\`）。 */
export class ReleaseNotesEntry {
  version: string = '';
  date: string = '';
  notes: Map<string, ReleaseNoteBlock> = new Map<string, ReleaseNoteBlock>();
}

/** RELEASE_NOTES（新版本在前，与 RN 同序）。 */
export function releaseNotesData(): ReleaseNotesEntry[] {
  const out: ReleaseNotesEntry[] = [];
`;

for (const entry of releases) {
  ets += `  {\n`;
  ets += `    const entry = new ReleaseNotesEntry();\n`;
  ets += `    entry.version = ${q(entry.version)};\n`;
  ets += `    entry.date = ${q(entry.date ?? '')};\n`;
  for (const [locale, block] of Object.entries(entry.notes ?? {})) {
    ets += `    {\n`;
    ets += `    const block = new ReleaseNoteBlock();\n`;
    if (typeof block.intro === 'string' && block.intro.length > 0) {
      ets += `    block.intro = ${q(block.intro)};\n`;
    }
    if (Array.isArray(block.items)) {
      ets += `    block.items = [${block.items.map(q).join(', ')}];\n`;
    }
    if (typeof block.outro === 'string' && block.outro.length > 0) {
      ets += `    block.outro = ${q(block.outro)};\n`;
    }
    if (block.sponsor !== undefined && block.sponsor !== null) {
      ets += `    const sponsor = new ReleaseSponsorNote();\n`;
      ets += `    sponsor.title = ${q(block.sponsor.title ?? '')};\n`;
      ets += `    sponsor.body = ${q(block.sponsor.body ?? '')};\n`;
      if (block.sponsor.provider) ets += `    sponsor.provider = ${q(block.sponsor.provider)};\n`;
      if (block.sponsor.url) ets += `    sponsor.url = ${q(block.sponsor.url)};\n`;
      if (block.sponsor.ctaLabel) ets += `    sponsor.ctaLabel = ${q(block.sponsor.ctaLabel)};\n`;
      if (block.sponsor.setupLabel) ets += `    sponsor.setupLabel = ${q(block.sponsor.setupLabel)};\n`;
      ets += `    block.sponsor = sponsor;\n`;
    }
    ets += `      entry.notes.set(${q(locale)}, block);\n`;
    ets += `    }\n`;
  }
  ets += `    out.push(entry);\n`;
  ets += `  }\n`;
}

ets += `  return out;\n}\n`;

writeFileEnsured(etsOut, ets);
process.stdout.write(`wrote ${etsOut} (${releases.length} versions)\n`);
