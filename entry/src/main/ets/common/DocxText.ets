// docx 正文（`word/document.xml`）→ Markdown。
//
// 对齐 RN `mobile/src/team/file-preview.ts:121-179` 的 `docxBody()`：
// 解压后只读 `word/document.xml`，按 `w:p` / `w:tbl` 渲染成块，标题按 `w:pStyle`
// 的 `Heading1..6` 映射，段落里的 `w:br` 转换行、`w:tab` 转空格。
//
// 为什么输出 Markdown 而不是 HTML：鸿蒙侧没有 `DocumentView`（RN 用 WebView 渲染
// HTML），但已经有 `view/Markdown.ets`。生成 Markdown 直接复用同一套排版，
// 视觉与 RN 的「标题 / 正文 / 表格」一致，且不必为一个预览页引入 Web 组件。
//
// 这里是**纯函数**：不碰文件系统、不碰 zlib，解压与读文件在 `services/DocxPreview.ets`。

/** 一段 docx 正文之内的最大字符数上限（RN `MAX_TEXT` = 2 MB）。 */
export const MAX_DOCX_TEXT: number = 2 * 1024 * 1024;

const XML_ENTITIES: Map<string, string> = new Map<string, string>([
  ['amp', '&'], ['lt', '<'], ['gt', '>'], ['quot', '"'], ['apos', "'"], ['nbsp', ' ']
]);

function unescapeXml(text: string): string {
  if (text.indexOf('&') < 0) {
    return text;
  }
  let out = '';
  let i = 0;
  while (i < text.length) {
    const amp = text.indexOf('&', i);
    if (amp < 0) {
      out += text.substring(i);
      break;
    }
    out += text.substring(i, amp);
    const semi = text.indexOf(';', amp);
    if (semi < 0 || semi - amp > 12) {
      out += '&';
      i = amp + 1;
      continue;
    }
    const body = text.substring(amp + 1, semi);
    if (body.startsWith('#x') || body.startsWith('#X')) {
      const code = parseInt(body.substring(2), 16);
      out += Number.isNaN(code) ? '' : String.fromCharCode(code);
    } else if (body.startsWith('#')) {
      const code = parseInt(body.substring(1), 10);
      out += Number.isNaN(code) ? '' : String.fromCharCode(code);
    } else {
      const named = XML_ENTITIES.get(body);
      out += named !== undefined ? named : ('&' + body + ';');
    }
    i = semi + 1;
  }
  return out;
}

/** `w:` / `ns0:` 之类的命名空间前缀（取根元素的，取不到就按 `w`）。 */
function prefixOf(xml: string): string {
  const match = /<([A-Za-z_][\w.-]*):document[\s>]/.exec(xml);
  return match !== null ? match[1] + ':' : 'w:';
}

/** `<w:body …>` 与 `</w:body>` 之间的内容；缺标签时回退为整篇。 */
function bodyOf(xml: string, prefix: string): string {
  const open = xml.indexOf('<' + prefix + 'body');
  const close = xml.indexOf('</' + prefix + 'body>');
  if (open < 0 || close <= open) {
    return xml;
  }
  const head = xml.indexOf('>', open);
  if (head < 0 || head > close) {
    return xml;
  }
  return xml.substring(head + 1, close);
}

/**
 * 从 `at` 起找第一个 `tag`（如 `w:p`）的完整块，连同它的匹配结束标签。
 * 同名标签会嵌套（表格里的段落、单元格里的表格），所以按深度配对。
 */
function blockAt(xml: string, tag: string, at: number): string {
  const openTag = '<' + tag;
  const start = xml.indexOf(openTag, at);
  if (start < 0) {
    return '';
  }
  const closeTag = '</' + tag + '>';
  let depth = 0;
  let cursor = start;
  for (;;) {
    const nextOpen = xml.indexOf(openTag, cursor);
    const nextClose = xml.indexOf(closeTag, cursor);
    if (nextClose < 0) {
      return xml.substring(start);
    }
    // 只有真正的起始标签才算一层（`<w:pPr` 不该算 `w:p`）。
    const isRealOpen = nextOpen >= 0 && nextOpen < nextClose && startsTag(xml, nextOpen, tag);
    if (isRealOpen) {
      depth += 1;
      cursor = nextOpen + openTag.length;
      continue;
    }
    depth -= 1;
    if (depth <= 0) {
      return xml.substring(start, nextClose + closeTag.length);
    }
    cursor = nextClose + closeTag.length;
  }
}

/** `pos` 处的 `<tag` 后面是不是分隔符（避免把 `w:p` 当成 `w:pPr`）。 */
function startsTag(xml: string, pos: number, tag: string): boolean {
  const after = xml.charAt(pos + 1 + tag.length);
  return after === '' || after === '>' || after === ' ' || after === '\t' ||
    after === '\r' || after === '\n' || after === '/';
}

/** 段落 / 单元格里的可见文字：`w:t` 取文本，`w:br` 换行，`w:tab` 空格。 */
function textOf(block: string, prefix: string): string {
  let out = '';
  let i = 0;
  const textOpen = '<' + prefix + 't';
  const textClose = '</' + prefix + 't>';
  const brTag = '<' + prefix + 'br';
  const tabTag = '<' + prefix + 'tab';
  while (i < block.length) {
    const nextText = block.indexOf(textOpen, i);
    const nextBr = block.indexOf(brTag, i);
    const nextTab = block.indexOf(tabTag, i);
    let pick = -1;
    if (nextText >= 0) {
      pick = nextText;
    }
    if (nextBr >= 0 && (pick < 0 || nextBr < pick)) {
      pick = nextBr;
    }
    if (nextTab >= 0 && (pick < 0 || nextTab < pick)) {
      pick = nextTab;
    }
    if (pick < 0) {
      break;
    }
    if (pick === nextText) {
      if (!startsTag(block, nextText, prefix + 't')) {
        // `<w:tbl>` / `<w:txbxContent>` 之类，不是文字节点，跳过。
        i = nextText + textOpen.length;
        continue;
      }
      const contentStart = block.indexOf('>', nextText);
      const contentEnd = block.indexOf(textClose, contentStart);
      if (contentStart < 0 || contentEnd < 0) {
        i = nextText + textOpen.length;
        continue;
      }
      out += unescapeXml(block.substring(contentStart + 1, contentEnd));
      i = contentEnd + textClose.length;
      continue;
    }
    if (pick === nextBr) {
      out += '\n';
      const end = block.indexOf('>', nextBr);
      i = end < 0 ? nextBr + brTag.length : end + 1;
      continue;
    }
    out += ' ';
    const end = block.indexOf('>', nextTab);
    i = end < 0 ? nextTab + tabTag.length : end + 1;
  }
  return out;
}

/** `Heading1..6` → 1..6；不是标题回 0。 */
function headingLevelOf(block: string, prefix: string): number {
  const styles = block.indexOf('<' + prefix + 'pStyle');
  if (styles < 0) {
    return 0;
  }
  const tail = block.substring(styles, Math.min(block.length, styles + 200));
  const end = tail.indexOf('>');
  const head = end >= 0 ? tail.substring(0, end) : tail;
  const match = /(?:[\w.-]+:)?val\s*=\s*"([^"]*)"/.exec(head);
  if (match === null) {
    return 0;
  }
  const heading = /^heading([1-6])$/i.exec(match[1]);
  return heading !== null ? parseInt(heading[1], 10) : 0;
}

/** 表格单元格里的文字压成一行，并把 `|` 转义掉（否则会破坏 Markdown 表格）。 */
function cellOf(cellBlock: string, prefix: string): string {
  const pieces: string[] = [];
  let at = 0;
  for (;;) {
    const block = blockAt(cellBlock, prefix + 'p', at);
    if (block.length === 0) {
      break;
    }
    const text = textOf(block, prefix).replace(/\s*\n\s*/g, ' ').trim();
    if (text.length > 0) {
      pieces.push(text);
    }
    at = cellBlock.indexOf(block, at) + block.length;
  }
  return pieces.join(' ').replace(/\|/g, '\\|');
}

function tableOf(tableBlock: string, prefix: string): string {
  const rows: string[][] = [];
  let at = 0;
  for (;;) {
    const row = blockAt(tableBlock, prefix + 'tr', at);
    if (row.length === 0) {
      break;
    }
    const cells: string[] = [];
    let cursor = 0;
    for (;;) {
      const cell = blockAt(row, prefix + 'tc', cursor);
      if (cell.length === 0) {
        break;
      }
      cells.push(cellOf(cell, prefix));
      cursor = row.indexOf(cell, cursor) + cell.length;
    }
    if (cells.length > 0) {
      rows.push(cells);
    }
    at = tableBlock.indexOf(row, at) + row.length;
  }
  if (rows.length === 0) {
    return '';
  }
  // 列数取第一行（docx 的表格可能短行），**不能**用渲染后的管道符去数 ——
  // 单元格里的 `\|` 会让计数偏大。
  const width = rows[0].length;
  const lines: string[] = [];
  for (let r = 0; r < rows.length; r += 1) {
    const cells = rows[r];
    const padded: string[] = [];
    for (let c = 0; c < width; c += 1) {
      padded.push(c < cells.length ? cells[c] : '');
    }
    lines.push('| ' + padded.join(' | ') + ' |');
    if (r === 0) {
      const divider: string[] = [];
      for (let c = 0; c < width; c += 1) {
        divider.push('---');
      }
      lines.push('| ' + divider.join(' | ') + ' |');
    }
  }
  return lines.join('\n');
}

/**
 * 整篇 docx 正文 → Markdown。
 *
 * 输出约定（与 RN 的 HTML 渲染一致）：块之间一个空行；标题 `#`..`######`；
 * 表格用 GFM 管道表；纯空段落丢掉。
 */
export function docxBodyToMarkdown(xml: string): string {
  if (xml.length === 0) {
    return '';
  }
  const prefix = prefixOf(xml);
  const body = bodyOf(xml, prefix);
  const blocks: string[] = [];
  let at = 0;
  while (at < body.length) {
    const nextParagraph = body.indexOf('<' + prefix + 'p', at);
    const nextTable = body.indexOf('<' + prefix + 'tbl', at);
    let pick = -1;
    if (nextParagraph >= 0) {
      pick = nextParagraph;
    }
    if (nextTable >= 0 && (pick < 0 || nextTable < pick)) {
      pick = nextTable;
    }
    if (pick < 0) {
      break;
    }
    if (pick === nextTable) {
      const table = blockAt(body, prefix + 'tbl', pick);
      if (table.length === 0) {
        break;
      }
      const rendered = tableOf(table, prefix);
      if (rendered.length > 0) {
        blocks.push(rendered);
      }
      at = pick + table.length;
      continue;
    }
    const paragraph = blockAt(body, prefix + 'p', pick);
    if (paragraph.length === 0) {
      break;
    }
    const text = textOf(paragraph, prefix).trim();
    if (text.length > 0) {
      const level = headingLevelOf(paragraph, prefix);
      if (level > 0) {
        const marks: string[] = [];
        for (let i = 0; i < level; i += 1) {
          marks.push('#');
        }
        blocks.push(marks.join('') + ' ' + text.replace(/\n+/g, ' '));
      } else {
        blocks.push(text);
      }
    }
    at = pick + paragraph.length;
  }
  return blocks.join('\n\n');
}
