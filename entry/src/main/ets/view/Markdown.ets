import { common, Want } from '@kit.AbilityKit';
import { Palette, FontSize, Space } from '../common/Theme';
import { Globals } from '../common/Globals';
import { TeamStore } from '../data/TeamStore';
import { BlueprintNode, ImageBlob, Photo } from '../data/Models';
import { parseBlueprintNode } from '../data/Parse';
import {
  compileDeepViewFence,
  isDeepViewFenceLanguage,
  isDeepViewHtmlFenceLanguage,
  FenceResult
} from '../deepview/index';
import { DeepViewCard } from './DeepViewCard';
import { ShownViewCard } from './ShownView';
import {
  PHOTO_UNAVAILABLE_EXTERNAL,
  PHOTO_UNAVAILABLE_NOT_AN_IMAGE,
  PHOTO_UNAVAILABLE_TOO_LARGE,
  PhotoRead,
  photoFromDataUri
} from '../data/api/FileApi';
import {
  canSaveToGallery,
  photoUnavailable,
  saveFailure,
  saveImageToGallery,
  shareImage
} from '../services/ImageSave';

/**
 * 会话里的 Markdown —— 对齐 RN `screens/chat/markdown.tsx` + `marked@18` 的产出。
 *
 * RN 用 marked 解析成 token 树再逐 token 渲染；这里是手写 tokenizer，覆盖 LLM
 * 实际会吐的那部分语法：
 * 代码块、标题、引用、有序/无序/任务列表、**GFM 表格**、分隔线、**独立图片**、
 * 段落（软换行折叠），内联粗体 / 斜体 / 删除线 / 行内代码 / 链接。
 *
 * 视觉规格照抄 RN：标题 1.4 倍行高、代码块 13/19 等宽、表格 1px 描边 + 表头底色、
 * 引用左侧 3px 竖线、分隔线 1px。
 */

/** 表格里一行多格的拼接符（ArkTS 的二维数组在 ForEach 里不好用，改扁平 + 分隔）。 */
const CELL_SEP: string = '\u0002';

export class MdBlock {
  /** para / heading / code / quote / item / table / hr / image */
  type: string = 'para';
  text: string = '';
  level: number = 0;
  lang: string = '';
  /** 列表项前缀（`•` / `◦` / `▪` / `1.` / `☐` / `☑`）。 */
  marker: string = '';
  /** 列表嵌套层级（0 起），对齐 RN `markdown-model.ts:113` 的 `depth`。 */
  depth: number = 0;
  isTask: boolean = false;
  checked: boolean = false;
  /** 表格表头单元格。 */
  header: string[] = [];
  /** 表格数据行，每行内部用 `CELL_SEP` 连接。 */
  rows: string[] = [];
  cols: number = 0;
  /** 图片：`href` 为会话内相对路径或 http(s)。 */
  href: string = '';
  alt: string = '';
  /**
   * deep-view fence 的预编译结果（RN `markdown.tsx` 的 fence 分支）：
   * `''` = 普通代码块；`'card'` = 渲染 DeepViewCard；`'html'` = 「在电脑上查看」。
   */
  dvKind: string = '';
  dvTitle: string = '';
  dvRoot: BlueprintNode | undefined = undefined;
}

export class InlineSeg {
  text: string = '';
  bold: boolean = false;
  italic: boolean = false;
  code: boolean = false;
  strike: boolean = false;
  link: string = '';
}

// ---------------------------------------------------------------- 块级

function isHeading(line: string): boolean {
  return line.startsWith('#');
}

function headingLevel(line: string): number {
  let level = 0;
  while (level < line.length && line.charAt(level) === '#' && level < 6) {
    level += 1;
  }
  return level;
}

/** `---` / `***` / `___`（整行同一字符，≥3 个）。 */
function isRule(line: string): boolean {
  const t = line.trim();
  if (t.length < 3) {
    return false;
  }
  const ch = t.charAt(0);
  if (ch !== '-' && ch !== '*' && ch !== '_') {
    return false;
  }
  for (let i = 0; i < t.length; i += 1) {
    if (t.charAt(i) !== ch) {
      return false;
    }
  }
  return true;
}

function isListLine(line: string): boolean {
  const t = line.trimStart();
  if (t.startsWith('- ') || t.startsWith('* ') || t.startsWith('+ ')) {
    return true;
  }
  const dot = t.indexOf('. ');
  if (dot <= 0) {
    return false;
  }
  for (let i = 0; i < dot; i += 1) {
    const code = t.charCodeAt(i);
    if (code < 48 || code > 57) {
      return false;
    }
  }
  return true;
}

/** 去掉首尾的 `|` 再按列切。 */
function splitCells(line: string): string[] {
  let t = line.trim();
  if (t.startsWith('|')) {
    t = t.substring(1);
  }
  if (t.endsWith('|')) {
    t = t.substring(0, t.length - 1);
  }
  const raw = t.split('|');
  const cells: string[] = [];
  for (let i = 0; i < raw.length; i += 1) {
    cells.push(raw[i].trim());
  }
  return cells;
}

/** `|---|---:|:---:|` 这种分隔行。 */
function isTableDivider(line: string): boolean {
  if (line.indexOf('|') < 0) {
    return false;
  }
  const cells = splitCells(line);
  if (cells.length === 0) {
    return false;
  }
  for (let i = 0; i < cells.length; i += 1) {
    let cell = cells[i];
    if (cell.startsWith(':')) {
      cell = cell.substring(1);
    }
    if (cell.endsWith(':')) {
      cell = cell.substring(0, cell.length - 1);
    }
    if (cell.length === 0) {
      return false;
    }
    for (let j = 0; j < cell.length; j += 1) {
      if (cell.charAt(j) !== '-') {
        return false;
      }
    }
  }
  return true;
}

/** 整段只有一张图 `![alt](href)`。 */
function soleImage(text: string): MdBlock | undefined {
  const t = text.trim();
  if (!t.startsWith('![')) {
    return undefined;
  }
  const mid = t.indexOf('](');
  if (mid < 0) {
    return undefined;
  }
  const end = t.indexOf(')', mid + 2);
  if (end !== t.length - 1) {
    return undefined;
  }
  const block = new MdBlock();
  block.type = 'image';
  block.alt = t.substring(2, mid).trim();
  block.href = t.substring(mid + 2, end).trim();
  return block;
}

export function tokenizeBlocks(input: string): MdBlock[] {
  const blocks: MdBlock[] = [];
  const lines = input.replaceAll('\r\n', '\n').split('\n');
  let i = 0;
  while (i < lines.length) {
    const line = lines[i].trim();
    if (line.length === 0) {
      i += 1;
      continue;
    }
    if (line.startsWith('```')) {
      const lang = line.substring(3).trim();
      const body: string[] = [];
      i += 1;
      while (i < lines.length && !lines[i].trim().startsWith('```')) {
        body.push(lines[i]);
        i += 1;
      }
      i += 1;
      const block = new MdBlock();
      block.type = 'code';
      block.lang = lang;
      block.text = body.join('\n');
      blocks.push(block);
      continue;
    }
    if (isRule(line)) {
      const block = new MdBlock();
      block.type = 'hr';
      blocks.push(block);
      i += 1;
      continue;
    }
    if (isHeading(line)) {
      const block = new MdBlock();
      block.type = 'heading';
      block.level = headingLevel(line);
      block.text = line.substring(block.level).trim();
      blocks.push(block);
      i += 1;
      continue;
    }
    // GFM 表格：当前行有 `|`，下一行是分隔行。
    if (line.indexOf('|') >= 0 && i + 1 < lines.length && isTableDivider(lines[i + 1])) {
      const block = new MdBlock();
      block.type = 'table';
      block.header = splitCells(line);
      block.cols = block.header.length;
      i += 2;
      while (i < lines.length && lines[i].trim().length > 0 && lines[i].indexOf('|') >= 0) {
        const cells = splitCells(lines[i]);
        const padded: string[] = [];
        for (let c = 0; c < block.cols; c += 1) {
          padded.push(c < cells.length ? cells[c] : '');
        }
        block.rows.push(padded.join(CELL_SEP));
        i += 1;
      }
      blocks.push(block);
      continue;
    }
    if (line.startsWith('>')) {
      const body: string[] = [];
      while (i < lines.length && lines[i].trim().startsWith('>')) {
        body.push(lines[i].trim().substring(1).trim());
        i += 1;
      }
      const block = new MdBlock();
      block.type = 'quote';
      block.text = body.join(' ');
      blocks.push(block);
      continue;
    }
    if (isListLine(line)) {
      // 有序列表的编号按「列表起点 + 序号」算（RN `listItemInfo`），
      // 所以同一串有序项里作者写的 `1. 1. 1.` 会显示成 `1. 2. 3.`。
      let orderedNext = 1;
      while (i < lines.length && isListLine(lines[i])) {
        const raw = lines[i].trimStart();
        const indent = lines[i].length - raw.length;
        const depth = Math.min(3, Math.floor(indent / 2));
        const block = new MdBlock();
        block.type = 'item';
        block.depth = depth;
        if (raw.startsWith('- [ ] ')) {
          block.isTask = true;
          block.checked = false;
          block.marker = '☐';
          block.text = raw.substring(6);
        } else if (raw.startsWith('- [x] ') || raw.startsWith('- [X] ')) {
          block.isTask = true;
          block.checked = true;
          block.marker = '☑';
          block.text = raw.substring(6);
        } else if (raw.startsWith('- ') || raw.startsWith('* ') || raw.startsWith('+ ')) {
          block.marker = depth <= 0 ? '•' : (depth === 1 ? '◦' : '▪');
          block.text = raw.substring(2);
          orderedNext = 1;
        } else {
          const dot = raw.indexOf('. ');
          const start = parseInt(raw.substring(0, dot), 10);
          if (orderedNext <= 1) {
            orderedNext = Number.isNaN(start) ? 1 : start;
          }
          block.marker = orderedNext.toString() + '.';
          block.text = raw.substring(dot + 2);
          orderedNext += 1;
        }
        blocks.push(block);
        i += 1;
      }
      continue;
    }
    // 段落：收集到空行 / 另一个块级语法为止（软换行按空格折叠，同 RN）。
    const para: string[] = [];
    while (i < lines.length) {
      const current = lines[i].trim();
      if (current.length === 0 || current.startsWith('#') || current.startsWith('>') ||
        current.startsWith('```') || isListLine(current) || isRule(current)) {
        break;
      }
      if (current.indexOf('|') >= 0 && i + 1 < lines.length && isTableDivider(lines[i + 1])) {
        break;
      }
      para.push(current);
      i += 1;
    }
    if (para.length === 0) {
      i += 1;
      continue;
    }
    const joined = para.join(' ');
    const image = soleImage(joined);
    if (image !== undefined) {
      blocks.push(image);
    } else {
      const block = new MdBlock();
      block.type = 'para';
      block.text = joined;
      blocks.push(block);
    }
  }
  return blocks;
}

// ---------------------------------------------------------------- 内联

/** `***x***` / `**x**` / `*x*` / `~~x~~` / `` `x` `` / `[x](url)`。 */
export function tokenizeInline(text: string): InlineSeg[] {
  const segs: InlineSeg[] = [];
  let buffer = '';
  let i = 0;
  const pushBuffer = (): void => {
    if (buffer.length > 0) {
      const seg = new InlineSeg();
      seg.text = buffer;
      segs.push(seg);
      buffer = '';
    }
  };
  while (i < text.length) {
    const ch = text.charAt(i);
    if (ch === '`') {
      const end = text.indexOf('`', i + 1);
      if (end > i) {
        pushBuffer();
        const seg = new InlineSeg();
        seg.text = text.substring(i + 1, end);
        seg.code = true;
        segs.push(seg);
        i = end + 1;
        continue;
      }
    }
    if (ch === '~' && text.charAt(i + 1) === '~') {
      const end = text.indexOf('~~', i + 2);
      if (end > i) {
        pushBuffer();
        const seg = new InlineSeg();
        seg.text = text.substring(i + 2, end);
        seg.strike = true;
        segs.push(seg);
        i = end + 2;
        continue;
      }
    }
    if (ch === '*' && text.charAt(i + 1) === '*' && text.charAt(i + 2) === '*') {
      const end = text.indexOf('***', i + 3);
      if (end > i) {
        pushBuffer();
        const seg = new InlineSeg();
        seg.text = text.substring(i + 3, end);
        seg.bold = true;
        seg.italic = true;
        segs.push(seg);
        i = end + 3;
        continue;
      }
    }
    if (ch === '*' && text.charAt(i + 1) === '*') {
      const end = text.indexOf('**', i + 2);
      if (end > i) {
        pushBuffer();
        const seg = new InlineSeg();
        seg.text = text.substring(i + 2, end);
        seg.bold = true;
        segs.push(seg);
        i = end + 2;
        continue;
      }
    }
    if (ch === '*') {
      const end = text.indexOf('*', i + 1);
      if (end > i + 1) {
        pushBuffer();
        const seg = new InlineSeg();
        seg.text = text.substring(i + 1, end);
        seg.italic = true;
        segs.push(seg);
        i = end + 1;
        continue;
      }
    }
    if (ch === '[') {
      const mid = text.indexOf('](', i + 1);
      const end = mid > 0 ? text.indexOf(')', mid + 2) : -1;
      if (mid > 0 && end > mid) {
        pushBuffer();
        const seg = new InlineSeg();
        seg.text = text.substring(i + 1, mid);
        seg.link = text.substring(mid + 2, end);
        segs.push(seg);
        i = end + 1;
        continue;
      }
    }
    buffer += ch;
    i += 1;
  }
  pushBuffer();
  if (segs.length === 0) {
    const seg = new InlineSeg();
    seg.text = text;
    segs.push(seg);
  }
  return segs;
}

/** 只放行 web 与 mailto（Bot 文本不可信，`intent:` / `file:` 一律当纯文本）。 */
function safeExternal(url: string): boolean {
  const lower = url.toLowerCase();
  return lower.startsWith('http://') || lower.startsWith('https://') || lower.startsWith('mailto:');
}

function openExternal(url: string): void {
  const ctx = Globals.context;
  if (ctx === undefined || url.length === 0 || !safeExternal(url)) {
    return;
  }
  try {
    const want: Want = { action: 'ohos.want.action.viewData', uri: url };
    ctx.startAbility(want).catch((): void => undefined);
  } catch (error) {
    // Ignore a failed external open.
  }
}

// ---------------------------------------------------------------- 图片

/**
 * Markdown 内嵌图：会话内的相对路径走 `markdown-image` 端点取回（D-013 的调用点），
 * 远端链接直接交给 Image。取不到就退回 alt 文本块（RN 的 `imgFallback`）。
 */
@ComponentV2
struct MdImage {
  @Param href: string = '';
  @Param alt: string = '';
  @Param sessionId: string = '';
  @Param botId: string = '';
  @Param palette: Palette = new Palette();
  @Param mdMax: number = 300;
  @Local uri: string = '';
  @Local failed: boolean = false;
  // ---- 点图后的全屏查看 + PhotoActions（RN markdown.tsx:492-508）----
  @Local open: boolean = false;
  @Local busy: string = '';
  @Local status: string = '';

  aboutToAppear(): void {
    this.load();
  }

  @Monitor('href')
  onHrefChanged(): void {
    this.open = false;
    this.busy = '';
    this.status = '';
    this.load();
  }

  private isRemote(): boolean {
    const lower = this.href.toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://') || lower.startsWith('data:');
  }

  private async load(): Promise<void> {
    this.uri = '';
    this.failed = false;
    if (this.href.length === 0) {
      this.failed = true;
      return;
    }
    if (this.isRemote()) {
      this.uri = this.href;
      return;
    }
    if (this.sessionId.length === 0) {
      this.failed = true;
      return;
    }
    try {
      const blob: ImageBlob = await TeamStore.instance.files.markdownImage(this.sessionId, this.href, this.botId, '');
      if (blob.bytes.length === 0 || blob.mime === 'image/svg+xml') {
        // 鸿蒙 Image 不解 SVG（RN 那边走 SvgXml），退回占位。
        this.failed = true;
        return;
      }
      const mime = blob.mime.length > 0 ? blob.mime : 'image/png';
      this.uri = 'data:' + mime + ';base64,' + blob.bytes;
    } catch (error) {
      this.failed = true;
    }
  }

  /** 当前显示图能不能保存/分享（RN `photo` + `unavailable` 的两分支）。 */
  private photoRead(): PhotoRead {
    if (this.uri.length === 0) {
      return new PhotoRead();
    }
    // http(s) 远端图：RN 明说「来自链接的图片不能保存或分享」（不落内存字节）。
    if (!this.uri.startsWith('data:')) {
      const read = new PhotoRead();
      read.unavailable = PHOTO_UNAVAILABLE_EXTERNAL;
      return read;
    }
    return photoFromDataUri(this.uri);
  }

  private photo(): Photo | undefined {
    return this.photoRead().photo;
  }

  /** RN `unavailableText`：只有保存/分享不了时才出说明。 */
  private unavailableText(reason: string): string {
    if (reason === PHOTO_UNAVAILABLE_TOO_LARGE) {
      return '这张图片太大，无法保存或分享';
    }
    if (reason === PHOTO_UNAVAILABLE_NOT_AN_IMAGE) {
      return '这个链接不是图片';
    }
    if (reason === PHOTO_UNAVAILABLE_EXTERNAL) {
      return '来自链接的图片不能保存或分享';
    }
    return 'This image cannot be saved or shared';
  }

  /** RN `problem`：图片本身保存/分享不了时的说明（'' = 出按钮）。 */
  private problem(): string {
    const photo = this.photo();
    if (photo === undefined) {
      return '';
    }
    return photoUnavailable(photo);
  }

  private note(): string {
    const read = this.photoRead();
    if (read.unavailable.length === 0) {
      return '';
    }
    return this.unavailableText(read.unavailable);
  }

  /** 说明行：问题 > 保存中 > 结果，与 `photo-actions.tsx:47` 同序。 */
  private bottomNote(): string {
    if (this.problem().length > 0) {
      return this.problem();
    }
    if (this.busy === 'save') {
      return '正在保存…';
    }
    return this.status;
  }

  private async sharePhoto(): Promise<void> {
    const photo = this.photo();
    if (photo === undefined || this.busy.length > 0) {
      return;
    }
    this.busy = 'share';
    this.status = '';
    try {
      const host = this.getUIContext().getHostContext();
      if (host === undefined) {
        this.status = '分享这张图片失败';
        return;
      }
      await shareImage(host as common.UIAbilityContext, photo);
    } catch (error) {
      this.status = '分享这张图片失败';
    }
    this.busy = '';
  }

  private async savePhoto(): Promise<void> {
    const photo = this.photo();
    if (photo === undefined || this.busy.length > 0) {
      return;
    }
    this.busy = 'save';
    this.status = '';
    try {
      const host = this.getUIContext().getHostContext();
      if (host === undefined) {
        this.status = '保存这张图片失败';
        return;
      }
      await saveImageToGallery(host as common.UIAbilityContext, photo);
      this.status = '已保存到相册';
    } catch (error) {
      this.status = saveFailure(error as Object);
    }
    this.busy = '';
  }

  /** 全屏查看 + 底部动作条（保存到相册 / 分享）。复用 `services/ImageSave` 与
   *  `ChatPhotoViewer` 的同一套文案/安全控件口径（D-080）。 */
  @Builder
  viewerBuilder() {
    Stack({ alignContent: Alignment.Bottom }) {
      Image(this.uri)
        .width('100%')
        .height('100%')
        .objectFit(ImageFit.Contain)
        .onClick(() => {
          this.open = false;
        })
      Column() {
        Row() {
          Blank()
          Text('完成')
            .fontSize(FontSize.body)
            .fontColor(Color.White)
            .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
            .onClick(() => {
              this.open = false;
            })
        }
        .width('100%')
        .padding({ top: Space.sm })

        Blank()

        Column({ space: Space.xs }) {
          Text(this.bottomNote())
            .fontSize(FontSize.caption)
            .fontColor(Color.White)
            .maxLines(2)
            .textAlign(TextAlign.Center)
          if (this.problem().length === 0 && this.note().length === 0) {
            Row({ space: Space.sm }) {
              Text(this.busy === 'share' ? '正在分享…' : '分享')
                .fontSize(FontSize.body)
                .fontColor(Color.White)
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
                .borderRadius(22)
                .backgroundColor('rgba(255,255,255,0.16)')
                .opacity(this.photo() === undefined ? 0.5 : 1)
                .onClick(() => {
                  this.sharePhoto();
                })
              if (canSaveToGallery()) {
                SaveButton({ text: SaveDescription.SAVE_TO_GALLERY, buttonType: ButtonType.Capsule })
                  .onClick((event: ClickEvent, result: SaveButtonOnClickResult) => {
                    if (result === SaveButtonOnClickResult.SUCCESS) {
                      this.savePhoto();
                    }
                  })
              }
            }
            .justifyContent(FlexAlign.Center)
          }
        }
        .width('100%')
        .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.lg })
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Black)
  }

  build() {
    Column() {
      if (this.uri.length > 0) {
        Image(this.uri)
          .width('100%')
          .constraintSize({ maxHeight: 280, minHeight: 72 })
          .objectFit(ImageFit.Contain)
          .borderRadius(8)
          .accessibilityText(this.alt.length > 0 ? this.alt : '图片')
          .onError(() => {
            this.failed = true;
            this.uri = '';
          })
          .onClick(() => {
            this.open = true;
          })
      } else {
        Text(this.alt.length > 0 ? this.alt : (this.failed ? '图片无法显示' : '图片'))
          .fontSize(FontSize.caption)
          .fontColor(this.palette.sub)
          .padding({ left: 10, right: 10, top: 8, bottom: 8 })
          .width('100%')
          .borderRadius(10)
          .border({ width: 0.5, color: this.palette.line })
          .backgroundColor(this.palette.home)
      }
    }
    .constraintSize({ maxWidth: this.mdMax })
    .bindContentCover(this.open, this.viewerBuilder(), {
      modalTransition: ModalTransition.ALPHA,
      onDisappear: () => {
        this.open = false;
      }
    })
  }
}

// ---------------------------------------------------------------- 视图

@ComponentV2
export struct MarkdownView {
  @Param text: string = '';
  @Param palette: Palette = new Palette();
  @Param mdMax: number = 200;
  /** 图片取回要用的上下文；为空则图只显示 alt。 */
  @Param sessionId: string = '';
  @Param botId: string = '';
  @Local blocks: MdBlock[] = [];
  @Local inlines: InlineSeg[][] = [];

  aboutToAppear(): void {
    this.rebuild();
  }

  @Monitor('text')
  onTextChanged(): void {
    this.rebuild();
  }

  private rebuild(): void {
    const parsed = tokenizeBlocks(this.text);
    const inlineLists: InlineSeg[][] = [];
    for (let i = 0; i < parsed.length; i += 1) {
      const block = parsed[i];
      if (block.type === 'table' || block.type === 'hr' || block.type === 'image') {
        inlineLists.push([]);
      } else {
        inlineLists.push(tokenizeInline(block.text));
      }
      if (block.type === 'code') {
        this.attachFence(block);
      }
    }
    this.blocks = parsed;
    this.inlines = inlineLists;
  }

  /**
   * RN `markdown.tsx` 的 fence 分支：
   * - `deepui-html` → 一句「在电脑上查看」；
   * - `deep-view` 系列 → `compileMobileDeepViewFence`，只有成功（strict complete /
   *   合法 JSON 载荷）才渲染卡片，否则退回普通代码块（RN 没有单独的 partial/错误块）。
   */
  private attachFence(block: MdBlock): void {
    if (isDeepViewHtmlFenceLanguage(block.lang)) {
      block.dvKind = 'html';
      return;
    }
    if (!isDeepViewFenceLanguage(block.lang)) {
      return;
    }
    const result: FenceResult = compileDeepViewFence(block.text);
    if (!result.ok || result.view === undefined) {
      return;
    }
    block.dvKind = 'card';
    block.dvTitle = result.title;
    block.dvRoot = parseBlueprintNode(result.view);
  }

  private cellsOf(row: string): string[] {
    return row.split(CELL_SEP);
  }

  @Builder
  inlineBuilder(segs: InlineSeg[], fontSize: number, bold: boolean, maxWidth: number) {
    Text() {
      ForEach(segs, (seg: InlineSeg) => {
        Span(seg.text)
          .fontSize(seg.code ? Math.max(12.5, fontSize - 2.5) : fontSize)
          .fontColor(seg.link.length > 0 && safeExternal(seg.link) ? this.palette.accent : this.palette.ink)
          .fontWeight((seg.bold || bold) ? FontWeight.Bold : FontWeight.Normal)
          .fontStyle(seg.italic ? FontStyle.Italic : FontStyle.Normal)
          .fontFamily(seg.code ? 'monospace' : 'HarmonyOS Sans')
          .decoration({
            type: seg.link.length > 0 && safeExternal(seg.link) ? TextDecorationType.Underline
              : (seg.strike ? TextDecorationType.LineThrough : TextDecorationType.None),
            color: seg.link.length > 0 ? this.palette.accent : this.palette.ink2
          })
      }, (seg: InlineSeg, index: number) => `${index}:${seg.text}`)
    }
    .constraintSize({ maxWidth: maxWidth })
    .lineHeight(fontSize + 7)
    // 长按进入选择模式：可拖动手柄选择性复制部分文本（LocalDevice 允许粘到应用外）。
    .copyOption(CopyOptions.LocalDevice)
    .accessibilityText(segs.map((seg: InlineSeg): string => seg.text).join(''))
    .onClick(() => {
      const first = segs.find((seg: InlineSeg): boolean => seg.link.length > 0);
      if (first !== undefined) {
        openExternal(first.link);
      }
    })
  }

  /** deep-view fence 的卡片（RN `ViewCard ... displayOnly unframed`）。 */
  @Builder
  fenceCard(block: MdBlock) {
    DeepViewCard({ variant: 'unframed', title: block.dvTitle, palette: this.palette }) {
      ShownViewCard({
        root: block.dvRoot,
        palette: this.palette,
        sessionId: this.sessionId,
        bare: true,
        readOnly: true
      })
    }
  }

  @Builder
  tableBlock(block: MdBlock) {
    Column() {
      Row() {
        ForEach(block.header, (cell: string, ci: number) => {
          Column() {
            this.inlineBuilder(tokenizeInline(cell), FontSize.caption, true,
              this.mdMax / Math.max(1, block.cols) - 20)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 10, right: 10, top: 8, bottom: 8 })
          .border({ width: { left: ci > 0 ? 0.5 : 0 }, color: { left: this.palette.line } })
        }, (cell: string, ci: number) => `h:${ci}:${cell}`)
      }
      .backgroundColor(this.palette.home)

      ForEach(block.rows, (row: string, ri: number) => {
        Row() {
          ForEach(this.cellsOf(row), (cell: string, ci: number) => {
            Column() {
              this.inlineBuilder(tokenizeInline(cell), FontSize.caption, false,
                this.mdMax / Math.max(1, block.cols) - 20)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            .padding({ left: 10, right: 10, top: 7, bottom: 7 })
            .border({ width: { left: ci > 0 ? 0.5 : 0 }, color: { left: this.palette.line } })
          }, (cell: string, ci: number) => `c:${ri}:${ci}:${cell}`)
        }
        .border({ width: { top: 1 }, color: { top: this.palette.line } })
      }, (row: string, ri: number) => `r:${ri}:${row}`)
    }
    .width('100%')
    .constraintSize({ maxWidth: this.mdMax })
    .border({ width: 1, color: this.palette.line, radius: 10 })
    .borderRadius(10)
    .clip(true)
  }

  build() {
    Column({ space: Space.sm }) {
      ForEach(this.blocks, (block: MdBlock, index: number) => {
        if (block.type === 'code') {
          if (block.dvKind === 'html') {
            Text('在电脑上查看')
              .fontSize(FontSize.caption)
              .fontColor(this.palette.sub)
              .margin({ top: 6, bottom: 6 })
          } else if (block.dvKind === 'card') {
            this.fenceCard(block)
          } else {
            Scroll() {
              Text(block.text)
                .fontSize(13)
                .lineHeight(19)
                .fontFamily('monospace')
                .fontColor(this.palette.ink2)
                // 代码块同样支持长按选择复制。
                .copyOption(CopyOptions.LocalDevice)
                .padding({ left: 12, right: 12, top: 9, bottom: 9 })
            }
            .scrollable(ScrollDirection.Horizontal)
            .constraintSize({ maxWidth: this.mdMax })
            .width('100%')
            // Scroll 默认把内容按 Center 放，代码要顶到左上角。
            .align(Alignment.TopStart)
            .backgroundColor(this.palette.home)
            .border({ width: 1, color: this.palette.line })
            .borderRadius(10)
          }
        } else if (block.type === 'heading') {
          this.inlineBuilder(this.inlines[index],
            block.level <= 1 ? FontSize.title : (block.level === 2 ? 19 : 16), true, this.mdMax)
        } else if (block.type === 'quote') {
          // 竖线挂在文本块自身的左边框上，高度跟着内容走（用 Row + height('100%') 会撑满整屏）。
          Column() {
            this.inlineBuilder(this.inlines[index], 14, false, this.mdMax - 16)
          }
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 10 })
          .border({ width: { left: 3 }, color: { left: this.palette.line } })
          .constraintSize({ maxWidth: this.mdMax })
        } else if (block.type === 'item') {
          Row() {
            Text(block.marker)
              .fontSize(15)
              .fontColor(block.checked ? this.palette.accent : this.palette.sub)
              .constraintSize({ minWidth: block.marker === '•' || block.marker === '◦' || block.marker === '▪' ? 18 : 26 })
              .padding({ right: block.marker === '•' || block.marker === '◦' || block.marker === '▪' ? 4 : 6 })
              .textAlign(TextAlign.Start)
            Column() {
              this.inlineBuilder(this.inlines[index], 15, false, this.mdMax - 34)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .alignItems(VerticalAlign.Top)
          .constraintSize({ maxWidth: this.mdMax })
          // 嵌套层级：每层缩进 14（RN 用嵌套 `<ul>` 的 padding，视觉等价）。
          .padding({ left: block.depth * 14 })
        } else if (block.type === 'table') {
          this.tableBlock(block)
        } else if (block.type === 'hr') {
          Divider()
            .strokeWidth(1)
            .color(this.palette.line)
            .constraintSize({ maxWidth: this.mdMax })
            .margin({ top: 10, bottom: 10 })
        } else if (block.type === 'image') {
          MdImage({
            href: block.href,
            alt: block.alt,
            sessionId: this.sessionId,
            botId: this.botId,
            palette: this.palette,
            mdMax: this.mdMax
          })
        } else {
          this.inlineBuilder(this.inlines[index], 15, false, this.mdMax)
        }
      }, (block: MdBlock, index: number) => `${index}:${block.type}:${block.text.length}`)
    }
    .alignItems(HorizontalAlign.Start)
    .constraintSize({ maxWidth: this.mdMax })
  }
}
