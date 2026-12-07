import { display } from '@kit.ArkUI';
import { common, Want } from '@kit.AbilityKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Palette, FontSize, Space } from '../common/Theme';
import { ChatFileRef, ChatItem } from '../data/Models';
import { FileDownloadParams } from '../data/api/FileApi';
import { stripLongNote, wholeFileOf } from '../data/LongFile';
import { TeamStore } from '../data/TeamStore';
import { MarkdownView } from './Markdown';
import {
  FileFetcher, FetchedFile, FileFetchError, FetchProgress, KIND_TEXT
} from '../services/FileFetcher';

// 气泡可用宽度（vp）：窗口宽 - 气泡行左右留白(4) - 头像(28) - 行内间距(sm*2)，
// 取 82% 后再扣气泡内边距。
// 必须换算成确定数值传给 Markdown，否则内部 width('100%') 会按 List 宽度解析而撑破气泡。
let bubbleInnerCache: number = 0;

/** 用户/对端气泡头像的固定边长。 */
const AVATAR_SIZE: number = 28;

/** 气泡行距屏幕左右边的留白（头像贴边程度）。会话页的 List 容器不再加水平留白，
 * 头像离屏距离就是它——真正贴边由这里一个数字控制。 */
export const EDGE_PAD: number = 12;

export function bubbleInnerWidth(): number {
  if (bubbleInnerCache <= 0) {
    let width = 360;
    try {
      width = px2vp(display.getDefaultDisplaySync().width);
    } catch (error) {
      width = 360;
    }
    const rowWidth = width - EDGE_PAD * 2 - AVATAR_SIZE - Space.sm * 2;
    bubbleInnerCache = Math.floor(rowWidth * 0.82) - Space.md * 2 - 2;
  }
  return bubbleInnerCache;
}

// ---------------------------------------------------------------- 长文（整份文件）
// 判定与转换在 `data/LongFile.ets`（纯函数，单测可直接导入）。

@ComponentV2
export struct ChatBubble {
  @Param item: ChatItem = new ChatItem();
  @Param palette: Palette = new Palette();
  @Param lang: string = 'zh';
  @Param timestamp: string = '';
  @Param showDateSep: boolean = false;
  @Param dateLabel: string = '';
  @Param peerName: string = '';
  /** 页面级会话 id：消息自身没带时用它定位附件（`image` / `file-text` 都要）。 */
  @Param sessionId: string = '';
  @Event onRetry: (item: ChatItem) => void = (item: ChatItem) => undefined;
  /** 点「读取全文」：带上整份文件交给会话页去调 `file-text`。 */
  @Event onReadLong: (file: ChatFileRef) => void = (file: ChatFileRef) => undefined;

  /** 这条消息该用哪个 sessionId：自带的优先，否则用页面传下来的。 */
  private sessionIdOf(): string {
    const own = this.item.sessionId;
    return own !== undefined && own.length > 0 ? own : this.sessionId;
  }

  /** 长文气泡正文：有整份文件时先剥掉开头的 `[A long message: …]` 标记。 */
  private bodyText(): string {
    const text = this.item.text ?? '';
    return wholeFileOf(this.item) !== undefined ? stripLongNote(text) : text;
  }

  private isUser(): boolean {
    return this.item.kind === 'user' || this.item.role === 'user';
  }

  private isMeta(): boolean {
    return this.item.kind === 'event' || this.item.kind === 'divider' || this.item.kind === 'closed' ||
      this.item.kind === 'relay';
  }

  private isRich(): boolean {
    return this.item.kind === 'bot' || this.item.kind === 'post' || this.item.kind === 'answer' ||
      this.item.kind === 'steps' || this.item.kind === 'view' || this.item.kind === '';
  }

  /** 有没有附件（图片 / 文件 / 长文体）。三者都没有就不渲染附件区。 */
  private hasAttachments(): boolean {
    const photos = this.item.photos;
    const files = this.item.files;
    return (photos !== undefined && photos.length > 0) || (files !== undefined && files.length > 0) ||
      this.item.file !== undefined || this.item.wholeFile !== undefined;
  }

  build() {
    Column({ space: Space.xs }) {
      if (this.showDateSep && this.dateLabel.length > 0) {
        Row() {
          Text(this.dateLabel)
            .fontSize(FontSize.caption)
            .fontColor(this.palette.sub)
            .fontFamily('HarmonyOS Sans')
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: Space.sm, bottom: Space.xs })
      }

      if (this.isMeta()) {
        if (this.item.kind === 'divider') {
          Divider().color(this.palette.divider).margin({ top: Space.xs, bottom: Space.xs })
        } else {
          Text(this.item.text ?? this.item.event ?? '')
            .fontSize(FontSize.caption)
            .fontColor(this.palette.sub)
            .textAlign(TextAlign.Center)
        }
      } else if (this.isUser()) {
        Row({ space: Space.sm }) {
          Column() {
            Text(this.bodyText())
              .fontSize(FontSize.body)
              .fontColor(this.palette.card)
              .textAlign(TextAlign.Start)
              // 长按选择复制：可拖手柄选部分文本（LocalDevice 允许粘到应用外）。
              .copyOption(CopyOptions.LocalDevice)
            if (this.hasAttachments()) {
              ChatAttachmentStrip({
                item: this.item,
                palette: this.palette,
                sessionId: this.sessionIdOf(),
                own: true,
                onReadLong: (file: ChatFileRef) => {
                  this.onReadLong(file);
                }
              })
            }
            if (this.timestamp.length > 0) {
              Text(this.timestamp)
                .fontSize(FontSize.caption)
                .fontColor(Color.White)
                .opacity(0.62)
                .fontFamily('HarmonyOS Sans')
                .margin({ top: Space.xs })
                .textAlign(TextAlign.End)
            }
          }
          // 时间戳贴气泡右下角：Column 整体 End 对齐。正文文本框占满气泡宽时
          // 自身 Start 对齐不受影响；时间内容宽小，自然落到右缘。
          .alignItems(HorizontalAlign.End)
          .constraintSize({ maxWidth: '82%' })
          .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
          .backgroundColor(this.palette.bubbleMe)
          .borderRadius({ topLeft: 18, topRight: 18, bottomLeft: 18, bottomRight: 6 })
          .shadow({ radius: 3, color: this.palette.sub, offsetY: 1 })
          Column() {
            Text('我')
              .fontSize(12)
              .fontColor(Color.White)
              .fontWeight(FontWeight.Bold)
              .textAlign(TextAlign.Center)
          }
          .width(AVATAR_SIZE)
          .height(AVATAR_SIZE)
          .borderRadius(AVATAR_SIZE / 2)
          .backgroundColor(this.palette.bubbleMe)
          .justifyContent(FlexAlign.Center)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        .justifyContent(FlexAlign.End)
      } else if (this.isRich()) {
        Row({ space: Space.sm }) {
          Column() {
            Text(this.peerName.length > 0 ? this.peerName.substring(0, 1).toUpperCase() : '?')
              .fontSize(12)
              .fontColor(Color.White)
              .fontWeight(FontWeight.Bold)
              .textAlign(TextAlign.Center)
          }
          .width(AVATAR_SIZE)
          .height(AVATAR_SIZE)
          .borderRadius(AVATAR_SIZE / 2)
          .backgroundColor(this.palette.accent)
          .justifyContent(FlexAlign.Center)
          Column() {
            MarkdownView({ text: this.bodyText(), palette: this.palette, mdMax: bubbleInnerWidth(),
              sessionId: this.sessionIdOf() })
            if (this.hasAttachments()) {
              ChatAttachmentStrip({
                item: this.item,
                palette: this.palette,
                sessionId: this.sessionIdOf(),
                own: false,
                onReadLong: (file: ChatFileRef) => {
                  this.onReadLong(file);
                }
              })
            }
            if (this.timestamp.length > 0) {
              Text(this.timestamp)
                .fontSize(FontSize.caption)
                .fontColor(this.palette.sub)
                .fontFamily('HarmonyOS Sans')
                .margin({ top: Space.xs })
                .textAlign(TextAlign.Start)
            }
          }
          .alignItems(HorizontalAlign.Start)
          .constraintSize({ maxWidth: '82%' })
          .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
          .backgroundColor(this.palette.bubbleThem)
          .borderRadius({ topLeft: 18, topRight: 18, bottomLeft: 6, bottomRight: 18 })
          .shadow({ radius: 3, color: this.palette.sub, offsetY: 1 })
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        .justifyContent(FlexAlign.Start)
      } else {
        Row({ space: Space.sm }) {
          Column() {
            Text(this.peerName.length > 0 ? this.peerName.substring(0, 1).toUpperCase() : '?')
              .fontSize(12)
              .fontColor(Color.White)
              .fontWeight(FontWeight.Bold)
              .textAlign(TextAlign.Center)
          }
          .width(AVATAR_SIZE)
          .height(AVATAR_SIZE)
          .borderRadius(AVATAR_SIZE / 2)
          .backgroundColor(this.palette.accent)
          .justifyContent(FlexAlign.Center)
          Column() {
            Text(this.bodyText())
              .fontSize(FontSize.body)
              .fontColor(this.palette.ink2)
              // 长按选择复制：可拖手柄选部分文本（LocalDevice 允许粘到应用外）。
              .copyOption(CopyOptions.LocalDevice)
            if (this.hasAttachments()) {
              ChatAttachmentStrip({
                item: this.item,
                palette: this.palette,
                sessionId: this.sessionIdOf(),
                own: false,
                onReadLong: (file: ChatFileRef) => {
                  this.onReadLong(file);
                }
              })
            }
            if (this.timestamp.length > 0) {
              Text(this.timestamp)
                .fontSize(FontSize.caption)
                .fontColor(this.palette.sub)
                .fontFamily('HarmonyOS Sans')
                .margin({ top: Space.xs })
                .textAlign(TextAlign.End)
            }
          }
          .constraintSize({ maxWidth: '82%' })
          .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
          .backgroundColor(this.palette.bubbleThem)
          .borderRadius({ topLeft: 18, topRight: 18, bottomLeft: 6, bottomRight: 18 })
          .shadow({ radius: 3, color: this.palette.sub, offsetY: 1 })
        }
        .width('100%')
        .justifyContent(FlexAlign.Start)
      }
      if (this.item.failed === true) {
        Text($r('app.string.chat_send_failed'))
          .fontSize(FontSize.caption)
          .fontColor(this.palette.danger)
          .padding({ left: Space.sm, right: Space.sm, top: Space.sm, bottom: Space.sm })
          .constraintSize({ minHeight: 48 })
          .accessibilityText($r('app.string.chat_send_failed'))
          .onClick(() => {
            this.onRetry(this.item);
          })
      }
    }
    .width('100%')
    .alignItems(this.isUser() ? HorizontalAlign.End : HorizontalAlign.Start)
    // 头像离屏幕边 4vp（EDGE_PAD），省出的宽度让给气泡（最大 82%）。
    .padding({ left: EDGE_PAD, right: EDGE_PAD, top: Space.xs, bottom: Space.xs })
  }
}

// ---------------------------------------------------------------- 附件（图片 / 文件 / 长文全文）

/**
 * 一个图片格子的运行状态。
 *
 * `@ObservedV2` + `@Trace` 是必需的：`ForEach` 的 key 是 `cell.key`，缩略图到货时 key 不变，
 * 普通类的字段变化不会让 item 重建 —— 表现就是「`image` 端点明明回 ok，格子却一直停在 …」。
 */
@ObservedV2
class PhotoCell {
  @Trace key: string = '';
  @Trace attachmentId: string = '';
  @Trace sessionId: string = '';
  @Trace mime: string = 'image/png';
  @Trace name: string = 'image';
  @Trace thumb: string = '';
  @Trace full: string = '';
  @Trace loading: boolean = false;
  @Trace expanded: boolean = false;
  @Trace error: string = '';
  @Trace saved: FetchedFile | undefined = undefined;
  @Trace actionError: string = '';
}

/** 一个文件行的运行状态（同样需要可观察：下载进度靠它刷新）。 */
@ObservedV2
class FileCell {
  @Trace key: string = '';
  @Trace name: string = '';
  @Trace meta: string = '';
  @Trace ref: ChatFileRef = new ChatFileRef();
  @Trace sessionId: string = '';
  @Trace busy: boolean = false;
  /** 0..100；-1 表示电脑端没给总长度（老 host）。 */
  @Trace percent: number = -1;
  @Trace note: string = '';
  @Trace error: string = '';
  @Trace file: FetchedFile | undefined = undefined;
  @Trace text: string = '';
  @Trace actionError: string = '';
}

/**
 * 气泡底部的附件区。
 *
 * 行为（对齐 RN `mobile/src/screens/chat/items.tsx:99-140` 的 chip）：
 *   图片 → 先取 `image(..., preview=true)` 缩略图（直接吃 base64 data URI，不落盘），点开取原图并落盘；
 *   文件 → 点击下载（`FileFetcher` 驱动分块），下完显示「已保存到 …」，可分享 / 用其他应用打开；
 *   文本 → 下完顺带预览前 2 KB。
 * **所有失败都写进对应格子**，不静默。
 */
@ComponentV2
export struct ChatAttachmentStrip {
  @Param item: ChatItem = new ChatItem();
  @Param palette: Palette = new Palette();
  @Param sessionId: string = '';
  /** 用户自己发的气泡：文字用反色。 */
  @Param own: boolean = false;
  /** 「读取全文」：整份文件交给会话页（`file-text`）。 */
  @Event onReadLong: (file: ChatFileRef) => void = (file: ChatFileRef) => undefined;

  @Local photos: PhotoCell[] = [];
  @Local files: FileCell[] = [];
  private builtFor: string = '';

  aboutToAppear(): void {
    this.rebuild();
  }

  @Monitor('item')
  onItemChanged(): void {
    this.rebuild();
  }

  private inkColor(): ResourceColor {
    return this.own ? this.palette.card : this.palette.ink;
  }

  private subColor(): ResourceColor {
    return this.own ? this.palette.card : this.palette.sub;
  }

  private keyOfItem(): string {
    const parts: string[] = [];
    const photos = this.item.photos;
    if (photos !== undefined) {
      for (let i = 0; i < photos.length; i += 1) {
        parts.push('p:' + photos[i].attachmentId);
      }
    }
    const files = this.item.files;
    if (files !== undefined) {
      for (let i = 0; i < files.length; i += 1) {
        parts.push('f:' + (files[i].attachmentId ?? '') + ':' + (files[i].seq ?? -1).toString());
      }
    }
    if (this.item.file !== undefined) {
      parts.push('lf');
    }
    if (this.item.wholeFile !== undefined) {
      parts.push('wf');
    }
    return parts.join('|');
  }

  private rebuild(): void {
    const key = this.keyOfItem();
    if (key === this.builtFor && (this.photos.length > 0 || this.files.length > 0)) {
      // 同一份附件列表：保留已下载/已展开的格子状态，不要因为重渲染清空。
      return;
    }
    this.builtFor = key;
    const nextPhotos: PhotoCell[] = [];
    const photos = this.item.photos;
    if (photos !== undefined) {
      for (let i = 0; i < photos.length; i += 1) {
        const ref = photos[i];
        const cell = new PhotoCell();
        cell.attachmentId = ref.attachmentId;
        cell.key = ref.attachmentId.length > 0 ? ref.attachmentId : 'photo-' + i.toString();
        cell.sessionId = this.sessionId;
        cell.mime = ref.mime !== undefined && ref.mime.length > 0 ? ref.mime : 'image/png';
        cell.name = ref.name !== undefined && ref.name.length > 0 ? ref.name : 'image';
        // 乐观行：本机已有图就直接用，不必（也没法）走 `image` 端点。
        if (ref.local !== undefined && ref.local.length > 0) {
          cell.thumb = ref.local;
          cell.full = ref.local;
        }
        nextPhotos.push(cell);
      }
    }
    const nextFiles: FileCell[] = [];
    const files = this.item.files;
    if (files !== undefined) {
      for (let i = 0; i < files.length; i += 1) {
        nextFiles.push(this.fileCellOf(files[i], 'f' + i.toString()));
      }
    }
    this.photos = nextPhotos;
    this.files = nextFiles;
    // 首屏自动取缩略图（小图，最多 6 张，避免一次拉爆）。
    const auto = Math.min(nextPhotos.length, 6);
    for (let i = 0; i < auto; i += 1) {
      this.loadThumb(i);
    }
  }

  private fileCellOf(ref: ChatFileRef, key: string): FileCell {
    const cell = new FileCell();
    cell.key = key;
    cell.ref = ref;
    cell.name = ref.name.length > 0 ? ref.name : ('附件-' + key);
    cell.meta = this.metaOf(ref);
    cell.sessionId = ref.sessionId !== undefined && ref.sessionId.length > 0 ? ref.sessionId : this.sessionId;
    return cell;
  }

  /** RN 的副行：有 `description` 就用它，否则 `EXT · 12 KB`。 */
  private metaOf(ref: ChatFileRef): string {
    if (ref.description !== undefined && ref.description.length > 0) {
      return ref.description;
    }
    const parts: string[] = [];
    if (ref.mime !== undefined && ref.mime.length > 0) {
      parts.push(ref.mime);
    }
    const dot = ref.name.lastIndexOf('.');
    if (dot >= 0 && dot < ref.name.length - 1) {
      parts.push(ref.name.substring(dot + 1).toUpperCase());
    }
    if (ref.bytes !== undefined && ref.bytes > 0) {
      parts.push(Math.max(1, Math.round(ref.bytes / 1024)).toString() + ' KB');
    }
    return parts.join(' · ');
  }

  private dataUri(mime: string, base64: string): string {
    return 'data:' + (mime.length > 0 ? mime : 'image/png') + ';base64,' + base64;
  }

  private fileFetcher(): FileFetcher {
    const context = getContext(this) as common.Context;
    return FileFetcher.of(TeamStore.instance.files, context.filesDir);
  }

  // ---------------------------------------------------------- 图片

  private async loadThumb(index: number): Promise<void> {
    const cell = this.photos[index];
    if (cell === undefined || cell.loading || cell.thumb.length > 0 || cell.error.length > 0) {
      return;
    }
    if (cell.sessionId.length === 0 || cell.attachmentId.length === 0) {
      this.patchPhoto(index, '这条消息没有会话信息，无法读取图片。');
      return;
    }
    this.mutatePhoto(index, (target: PhotoCell) => {
      target.loading = true;
    });
    try {
      const blob = await TeamStore.instance.files.image(cell.sessionId, cell.attachmentId, true);
      const mime = blob.mime.length > 0 ? blob.mime : cell.mime;
      hilog.debug(0x4453, 'ChatItems', 'thumb id=%{public}s mime=%{public}s bytes=%{public}d',
        cell.attachmentId, mime, blob.bytes.length);
      this.mutatePhoto(index, (target: PhotoCell) => {
        target.loading = false;
        target.mime = mime;
        target.thumb = this.dataUri(mime, blob.bytes);
      });
    } catch (failure) {
      this.mutatePhoto(index, (target: PhotoCell) => {
        target.loading = false;
        target.error = '图片加载失败：' +
          (failure instanceof FileFetchError ? failure.message
            : (failure instanceof Error ? failure.message : '未知原因'));
      });
    }
  }

  private async openFull(index: number): Promise<void> {
    const cell = this.photos[index];
    if (cell === undefined) {
      return;
    }
    if (cell.expanded) {
      this.mutatePhoto(index, (target: PhotoCell) => {
        target.expanded = false;
      });
      return;
    }
    if (cell.sessionId.length === 0 || cell.attachmentId.length === 0) {
      this.patchPhoto(index, '这条消息没有会话信息，无法读取原图。');
      return;
    }
    if (cell.full.length > 0) {
      this.mutatePhoto(index, (target: PhotoCell) => {
        target.expanded = true;
      });
      return;
    }
    this.mutatePhoto(index, (target: PhotoCell) => {
      target.loading = true;
      target.actionError = '';
    });
    try {
      const blob = await TeamStore.instance.files.image(cell.sessionId, cell.attachmentId, false);
      const mime = blob.mime.length > 0 ? blob.mime : cell.mime;
      const fetcher = this.fileFetcher();
      const saved = fetcher.saveBlob(blob.bytes, cell.name, mime, cell.attachmentId);
      this.mutatePhoto(index, (target: PhotoCell) => {
        target.loading = false;
        target.mime = mime;
        target.full = this.dataUri(mime, blob.bytes);
        target.expanded = true;
        target.saved = saved;
        if (target.thumb.length === 0) {
          target.thumb = target.full;
        }
      });
    } catch (failure) {
      this.mutatePhoto(index, (target: PhotoCell) => {
        target.loading = false;
        target.error = '原图读取失败：' +
          (failure instanceof FileFetchError ? failure.message
            : (failure instanceof Error ? failure.message : '未知原因'));
      });
    }
  }

  private mutatePhoto(index: number, change: (target: PhotoCell) => void): void {
    const next = this.photos.slice();
    const target = next[index];
    if (target === undefined) {
      return;
    }
    change(target);
    this.photos = next;
  }

  private patchPhoto(index: number, error: string): void {
    this.mutatePhoto(index, (target: PhotoCell) => {
      target.error = error;
    });
  }

  // ---------------------------------------------------------- 文件

  /**
   * 点文件行（RN `items.tsx:107-113` 的 `onOpenFile` → `Chat.tsx:361-381` 的 `openFile`）：
   *   有 `attachmentId` → 走 `file-text`「读取全文」（预览/文本都由电脑端给）；
   *   只有 `seq` 的老附件 → 直接下下来。
   * 右侧「保存」按钮才是真正的下载 + 分享面板。
   */
  private openCell(index: number): void {
    const cell = this.files[index];
    if (cell === undefined || cell.busy) {
      return;
    }
    if (cell.ref.attachmentId !== undefined && cell.ref.attachmentId.length > 0) {
      this.onReadLong(cell.ref);
      return;
    }
    this.downloadFile(index, true);
  }

  /** 这条消息对应的整份文件（没有就不显示「读取全文」）。 */
  private wholeFile(): ChatFileRef | undefined {
    return wholeFileOf(this.item);
  }

  /** 「保存」：下载完直接弹系统分享面板（RN `saveFile` = `downloadFile` + `shareFile`）。 */
  private saveCell(index: number): void {
    this.downloadFile(index, true);
  }

  private async downloadFile(index: number, thenShare: boolean): Promise<void> {
    const cell = this.files[index];
    if (cell === undefined || cell.busy) {
      return;
    }
    if (cell.file !== undefined) {
      if (thenShare) {
        this.shareFile(cell);
      }
      return;
    }
    const params = new FileDownloadParams();
    if (cell.sessionId.length > 0) {
      params.sessionId = cell.sessionId;
    }
    if (cell.ref.attachmentId !== undefined && cell.ref.attachmentId.length > 0) {
      params.attachmentId = cell.ref.attachmentId;
    } else if (cell.ref.seq !== undefined) {
      // 老 host 的附件只有 `seq`（Session 内序号）+ `index`，`file-download` 认这两个字段。
      params.seq = cell.ref.seq;
      if (cell.ref.index !== undefined) {
        params.index = cell.ref.index;
      }
    } else {
      this.mutateFile(index, (target: FileCell) => {
        target.error = '这个附件没有可用的定位信息，无法下载。';
      });
      return;
    }
    if (cell.sessionId.length === 0) {
      this.mutateFile(index, (target: FileCell) => {
        target.error = '这条消息没有会话信息，无法下载附件。';
      });
      return;
    }
    this.mutateFile(index, (target: FileCell) => {
      target.busy = true;
      target.percent = -1;
      target.error = '';
      target.actionError = '';
    });
    try {
      const fetched = await this.fileFetcher().fetchFile(params, (progress: FetchProgress) => {
        const percent = progress.total > 0
          ? Math.min(99, Math.floor(progress.offset * 100 / progress.total))
          : -1;
        this.mutateFile(index, (target: FileCell) => {
          target.percent = percent;
        });
      });
      const preview = fetched.kind === KIND_TEXT ? this.readHead(fetched.path) : '';
      this.mutateFile(index, (target: FileCell) => {
        target.busy = false;
        target.percent = 100;
        target.file = fetched;
        target.text = preview;
        target.note = '已保存到 ' + fetched.path;
      });
      if (thenShare) {
        this.shareFile(this.files[index]);
      }
    } catch (failure) {
      this.mutateFile(index, (target: FileCell) => {
        target.busy = false;
        target.percent = -1;
        target.error = this.errorText(failure);
      });
    }
  }

  private errorText(failure: Object): string {
    if (failure instanceof FileFetchError) {
      const error = failure as FileFetchError;
      if (error.code === 'file/version-changed') {
        return error.message + ' 点一下重试。';
      }
      return '下载失败：' + error.message;
    }
    if (failure instanceof Error) {
      return '下载失败：' + (failure as Error).message;
    }
    return '下载失败：未知原因。';
  }

  /** 文本附件只读前 2 KB 做预览，别把大文件整份读进内存。 */
  private readHead(path: string): string {
    try {
      return fs.readTextSync(path, { offset: 0, length: 2048 });
    } catch (failure) {
      return '';
    }
  }

  private mutateFile(index: number, change: (target: FileCell) => void): void {
    const next = this.files.slice();
    const target = next[index];
    if (target === undefined) {
      return;
    }
    change(target);
    this.files = next;
  }

  private async shareFile(cell: FileCell): Promise<void> {
    const file = cell.file;
    if (file === undefined) {
      return;
    }
    try {
      const context = getContext(this) as common.UIAbilityContext;
      await this.fileFetcher().share(context, file);
    } catch (failure) {
      this.setActionError(cell.key, '分享面板打不开：' +
        (failure instanceof Error ? (failure as Error).message : '未知原因'));
    }
  }

  private async sharePhoto(cell: PhotoCell): Promise<void> {
    const file = cell.saved;
    if (file === undefined) {
      this.setActionError(cell.key, '原图还没取回来，先点一下图片。');
      return;
    }
    try {
      const context = getContext(this) as common.UIAbilityContext;
      await this.fileFetcher().share(context, file);
    } catch (failure) {
      this.setActionError(cell.key, '分享面板打不开：' +
        (failure instanceof Error ? (failure as Error).message : '未知原因'));
    }
  }

  /** 用户主动点的「用其他应用打开」：失败必须看得见（模拟器上多半没有接收方）。 */
  private async openExternally(path: string, mime: string): Promise<void> {
    const want: Want = {
      action: 'ohos.want.action.viewData',
      uri: fileUri.getUriFromPath(path),
      type: mime.length > 0 ? mime : '*/*'
    };
    try {
      const context = getContext(this) as common.UIAbilityContext;
      await context.startAbility(want);
    } catch (failure) {
      this.setActionError(path, '没有可打开此类文件的应用。');
    }
  }

  private setActionError(key: string, message: string): void {
    const nextFiles = this.files.slice();
    for (let i = 0; i < nextFiles.length; i += 1) {
      if (nextFiles[i].key === key) {
        nextFiles[i].actionError = message;
      }
    }
    this.files = nextFiles;
    const nextPhotos = this.photos.slice();
    for (let i = 0; i < nextPhotos.length; i += 1) {
      if (nextPhotos[i].key === key) {
        nextPhotos[i].actionError = message;
      }
    }
    this.photos = nextPhotos;
  }

  private openFileExternally(cell: FileCell): void {
    const file = cell.file;
    if (file === undefined) {
      return;
    }
    this.openExternally(file.path, file.mime);
  }

  // ---------------------------------------------------------- UI

  private fileStatus(cell: FileCell): string {
    if (cell.error.length > 0) {
      return cell.error;
    }
    if (cell.busy) {
      return cell.percent >= 0 ? ('正在下载 ' + cell.percent.toString() + '%') : '正在下载…';
    }
    if (cell.note.length > 0) {
      return cell.note;
    }
    return cell.meta;
  }

  build() {
    Column({ space: Space.xs }) {
      if (this.photos.length > 0) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.photos, (cell: PhotoCell, index: number) => {
            Column({ space: 2 }) {
              if (cell.error.length > 0) {
                Text(cell.error)
                  .fontSize(FontSize.caption)
                  .fontColor(this.palette.danger)
                  .width(160)
                  .maxLines(3)
              } else if (cell.expanded && cell.full.length > 0) {
                // 固定到气泡内宽：`width('100%')` 在「宽度由内容定」的气泡里会取父级可用宽，
                // 大图会顶出气泡（和附件行同一个坑）。
                Image(cell.full)
                  .width(bubbleInnerWidth())
                  .constraintSize({ maxHeight: 300 })
                  .objectFit(ImageFit.Contain)
                  .borderRadius(10)
                  .onClick(() => {
                    this.openFull(index);
                  })
                Row({ space: Space.sm }) {
                  Text('分享')
                    .fontSize(FontSize.caption)
                    .fontColor(this.inkColor())
                    .padding({ top: 2, bottom: 2, left: 4, right: 4 })
                    .onClick(() => {
                      this.sharePhoto(cell);
                    })
                  Text('用其他应用打开')
                    .fontSize(FontSize.caption)
                    .fontColor(this.inkColor())
                    .padding({ top: 2, bottom: 2, left: 4, right: 4 })
                    .onClick(() => {
                      const saved = cell.saved;
                      if (saved === undefined) {
                        this.setActionError(cell.key, '原图还没取回来，先点一下图片。');
                        return;
                      }
                      this.openExternally(saved.path, saved.mime);
                    })
                  Text('收起')
                    .fontSize(FontSize.caption)
                    .fontColor(this.subColor())
                    .padding({ top: 2, bottom: 2, left: 4, right: 4 })
                    .onClick(() => {
                      this.openFull(index);
                    })
                }
                .constraintSize({ maxWidth: bubbleInnerWidth() })
              } else {
                Stack() {
                  if (cell.thumb.length > 0) {
                    Image(cell.thumb)
                      .width(76)
                      .height(76)
                      .objectFit(ImageFit.Cover)
                      .borderRadius(10)
                  } else {
                    Column() {
                      Text(cell.loading ? '…' : '图')
                        .fontSize(FontSize.caption)
                        .fontColor(this.subColor())
                    }
                    .width(76)
                    .height(76)
                    .borderRadius(10)
                    .justifyContent(FlexAlign.Center)
                  }
                }
                .width(76)
                .height(76)
                .onClick(() => {
                  this.openFull(index);
                })
              }
              if (cell.actionError.length > 0) {
                Text(cell.actionError)
                  .fontSize(FontSize.caption)
                  .fontColor(this.palette.danger)
                  .width(160)
                  .maxLines(2)
              }
            }
            .margin({ right: Space.sm, bottom: Space.xs })
          }, (cell: PhotoCell) => cell.key)
        }
        // 同上：给个明确上限（3 张 76 见方 + 间距），换行才有参照宽度。
        .constraintSize({ maxWidth: 268 })
      }

      if (this.files.length > 0) {
        ForEach(this.files, (cell: FileCell, index: number) => {
          Column({ space: 2 }) {
            // 附件行是**一张白卡**，浮在自己的深色气泡里也一样（RN `items.tsx:105-120`：
            // `backgroundColor: p.card` + `borderColor: p.line2`，文字用 `p.ink`/`p.ink3`）。
            // 早前按气泡反色（`inkColor()`），深绿底上白字 + 深绿描边，读不出来。
            Row({ space: Space.sm }) {
              Column({ space: 2 }) {
                Text(cell.name)
                  .fontSize(FontSize.caption)
                  .fontColor(this.palette.ink)
                  .fontWeight(FontWeight.Medium)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 240 })
                Text(this.fileStatus(cell))
                  .fontSize(FontSize.caption)
                  .fontColor(cell.error.length > 0 ? this.palette.danger : this.palette.ink2)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 240 })
              }
              .alignItems(HorizontalAlign.Start)
              .constraintSize({ minHeight: 44 })
              .justifyContent(FlexAlign.Center)
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })

              if (cell.busy) {
                Text(cell.percent >= 0 ? cell.percent.toString() + '%' : '…')
                  .fontSize(FontSize.caption)
                  .fontColor(this.palette.ink2)
                  .padding({ right: 12 })
              } else if (cell.file !== undefined) {
                Text('分享')
                  .fontSize(FontSize.caption)
                  .fontColor(this.palette.accent)
                  .padding({ left: 8, right: 8, top: 8, bottom: 8 })
                  .onClick(() => {
                    this.shareFile(cell);
                  })
                Text('打开')
                  .fontSize(FontSize.caption)
                  .fontColor(this.palette.accent)
                  .padding({ left: 8, right: 8, top: 8, bottom: 8 })
                  .onClick(() => {
                    this.openFileExternally(cell);
                  })
              } else if (cell.ref.attachmentId !== undefined || cell.ref.seq !== undefined) {
                // RN 的 chip 只有右侧一个「Save」，标签区点按才是「打开」（读全文 / 下载）。
                Text('保存')
                  .fontSize(FontSize.caption)
                  .fontColor(this.palette.accent)
                  .fontWeight(FontWeight.Medium)
                  .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                  .onClick(() => {
                    this.saveCell(index);
                  })
              }
            }
            .borderRadius(12)
            .borderWidth(0.5)
            .borderColor(this.palette.line)
            .backgroundColor(this.palette.card)
            .onClick(() => {
              this.openCell(index);
            })

            if (cell.text.length > 0) {
              Text(cell.text)
                .fontSize(FontSize.caption)
                .fontColor(this.subColor())
                .maxLines(6)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .padding({ left: Space.sm, right: Space.sm })
            }
            if (cell.actionError.length > 0) {
              Text(cell.actionError)
                .fontSize(FontSize.caption)
                .fontColor(this.palette.danger)
                .padding({ left: Space.sm, right: Space.sm })
            }
          }
          .margin({ bottom: Space.xs })
        }, (cell: FileCell) => cell.key)
      }

      // 长文被截断时的「读取全文」（RN `items.tsx:133-137` 的 `fullMessageLink`）。
      if (this.wholeFile() !== undefined) {
        Text('读取全文')
          .fontSize(FontSize.caption)
          .fontColor(this.palette.accent)
          .padding({ left: 2, right: 2, top: 2, bottom: 2 })
          .accessibilityText('读取全文')
          .onClick(() => {
            const file = this.wholeFile();
            if (file !== undefined) {
              this.onReadLong(file);
            }
          })
      }
    }
    // 不设 `width('100%')`：气泡宽度由内容决定，百分比会让附件行取到父级可用宽、
    // 反过来把气泡顶宽（用户气泡的附件白卡因此溢出到气泡左侧）。
    .alignItems(HorizontalAlign.Start)
    .margin({ top: Space.xs })
  }
}