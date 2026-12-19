import { display } from '@kit.ArkUI';
import { common, Want } from '@kit.AbilityKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Palette, FontSize, Space } from '../common/Theme';
import { ChatFileRef, ChatItem, Photo } from '../data/Models';
import { PendingViewRef } from '../data/InlineViews';
import { FileDownloadParams } from '../data/api/FileApi';
import { stripLongNote, wholeFileOf } from '../data/LongFile';
import { TeamStore } from '../data/TeamStore';
import {
  CachedImage, fetchChatImageEntry, photoFromCachedImage
} from '../services/ImageCache';
import {
  canSaveToGallery, photoUnavailable, saveFailure, saveImageToGallery, shareImage
} from '../services/ImageSave';
import { MarkdownView } from './Markdown';
import { ShownViewCard } from './ShownView';
import { DeepViewCard } from './DeepViewCard';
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
      const d: display.Display = display.getDefaultDisplaySync();
      width = d.width / d.densityPixels;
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

/** 阅读器认的文本类格式（RN `file-preview.ts` 的 `previewFormat`）。 */
const PREVIEW_FORMATS: Record<string, string> = {
  'md': 'markdown',
  'markdown': 'markdown',
  'txt': 'text',
  'html': 'html',
  'htm': 'html',
  'docx': 'docx'
};

/** 阅读器上限（RN `file-preview.ts`）：正文 2 MB、docx 4 MB，超过只提示不进阅读器。 */
const MAX_TEXT_BYTES: number = 2 * 1024 * 1024;
const MAX_DOCX_BYTES: number = 4 * 1024 * 1024;

/**
 * 文件名 → 阅读器格式（RN `previewFormat`）：md/markdown→markdown、txt、html/htm、docx；
 * 其余（pdf/zip/无扩展名…）返回 `''`，调用方直接走「保存」（下载 + 分享）。
 */
function previewFormatOf(name: string): string {
  const dot: number = name.lastIndexOf('.');
  if (dot < 0 || dot === name.length - 1) {
    return '';
  }
  return PREVIEW_FORMATS[name.substring(dot + 1).toLowerCase()] ?? '';
}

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
  /** 会话草稿 store（内联视图卡的输入持久化，RN `useDrafts`）。 */
  @Param drafts: Map<string, Object> = new Map<string, Object>();
  /**
   * T023（RN `items.tsx:164-188` 的 view 分支）：这条 view 行在 team 状态里
   * 配对的 pending 视图卡 —— 有则在调用点内联渲染整卡（DeepViewCard active +
   * ShownViewCard bare）；`pending` 且无配对卡时不渲染；其余（settled）保持
   * 富文本气泡（04 台账 D-056）。
   */
  @Param pendingView: PendingViewRef | undefined = undefined;
  /**
   * 点失败行（RN `items.tsx:281-282`）：`discard = false` 重投；`true` 是旁边的
   * 「删除」钮 —— 中止上传、清 host 侧暂存、把行从 outbox 移除。
   */
  @Event onRetry: (item: ChatItem, discard: boolean) => void =
    (item: ChatItem, discard: boolean) => undefined;
  /** 点「读取全文」：带上整份文件交给会话页去调 `file-text`。 */
  @Event onReadLong: (file: ChatFileRef) => void = (file: ChatFileRef) => undefined;
  /** 内联视图卡提交/关闭成功（RN `onViewSettled`）：会话页补读 team + 页。 */
  @Event onViewSettled: () => void = () => undefined;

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

  /** T023：view 行（内联视图分支，RN `items.tsx:164`）。 */
  private isViewRow(): boolean {
    return this.item.kind === 'view';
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
      } else if (this.isViewRow() && this.pendingView !== undefined) {
        // T023：pending 的工具调用行配上 team 状态里的视图卡 —— 在调用点内联
        // 渲染整卡（RN `items.tsx:165-177` 的 ViewCard）。
        DeepViewCard({
          variant: 'active',
          palette: this.palette,
          title: this.pendingView.view.title,
        }) {
          ShownViewCard({
            sessionId: this.pendingView.sessionId,
            viewId: this.pendingView.view.id,
            title: this.pendingView.view.title,
            root: this.pendingView.view.view,
            palette: this.palette,
            bare: true,
            drafts: this.drafts,
            onSettled: () => {
              this.onViewSettled();
            },
          })
        }
      } else if (this.isViewRow() && this.item.pending === true) {
        // RN `items.tsx:179`：pending 的 view 行还没配上卡（team 状态先到、
        // transcript 工具调用行未载入）——不渲染，等 refresh 带回后内联。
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
        // RN `items.tsx:277-285`：失败行是「未发出点按重试」+「删除」两段小字
        //（重试 danger 色、删除次级色），同行 gap 12。
        Row({ space: 12 }) {
          Text($r('app.string.chat_send_failed'))
            .fontSize(FontSize.caption)
            .fontColor(this.palette.danger)
            .accessibilityText($r('app.string.chat_send_failed'))
            .onClick(() => {
              this.onRetry(this.item, false);
            })
          Text('删除')
            .fontSize(FontSize.caption)
            .fontColor(this.palette.ink2)
            .accessibilityText('删除')
            .onClick(() => {
              this.onRetry(this.item, true);
            })
        }
        .padding({ left: Space.sm, right: Space.sm, top: Space.sm, bottom: Space.sm })
        .constraintSize({ minHeight: 48 })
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
  /** 缩略图 data URI（`previewImageCache` 的条目，或乐观行的本地图）。 */
  @Trace thumb: string = '';
  @Trace loading: boolean = false;
  /** 拉取失败：格子回退到固定文案「在电脑上查看」（RN `items.tsx` 的 failed 格子）。 */
  @Trace failed: boolean = false;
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
  /** 全屏查看器打开的格子下标；-1 = 关着（`bindContentCover` 的开关）。 */
  @Local viewerIndex: number = -1;
  private builtFor: string = '';

  aboutToAppear(): void {
    this.rebuild();
  }

  @Monitor('item')
  onItemChanged(): void {
    this.rebuild();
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
    // 换了一份附件列表：全屏查看器一并关掉，避免指向已不存在的格子。
    this.viewerIndex = -1;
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
    // 缩略图全量预取：单条消息的图片数有限，并发/在途去重/字节预算全由
    // ImageCache 的 runBounded(3) 与 LRU 把关（RN 每个格子各发各的 query 同理）。
    for (let i = 0; i < nextPhotos.length; i += 1) {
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

  // ---------------------------------------------------------- 图片

  /**
   * 取一张缩略图（RN `items.tsx` 格子的 `usePhotoQuery`）：`previewImageCache` 命中
   * 直接回显（`fetchChatImageEntry` 内部先查 LRU + 在途去重），否则走 `image`
   * 端点的 preview 档。失败不重试，格子回退「在电脑上查看」。
   */
  private async loadThumb(index: number): Promise<void> {
    const cell = this.photos[index];
    if (cell === undefined || cell.loading || cell.thumb.length > 0 || cell.failed) {
      return;
    }
    if (cell.sessionId.length === 0 || cell.attachmentId.length === 0) {
      // 无会话信息 / 无附件 id：没有可拉的东西（乐观行在 rebuild 已塞了本地图）。
      this.mutatePhoto(index, (target: PhotoCell) => {
        target.failed = true;
      });
      return;
    }
    this.mutatePhoto(index, (target: PhotoCell) => {
      target.loading = true;
    });
    try {
      const entry: CachedImage = await fetchChatImageEntry(TeamStore.instance.caller(),
        TeamStore.instance.binaryCaller(), cell.sessionId, cell.attachmentId, true);
      // 到货前列表可能重建过（消息刷新）：格子换人就不要把图贴错地方。
      const fresh = this.photos[index];
      if (fresh === undefined || fresh.attachmentId !== cell.attachmentId) {
        return;
      }
      const uri: string | undefined = entry.uri;
      this.mutatePhoto(index, (target: PhotoCell) => {
        target.loading = false;
        if (uri !== undefined && uri.length > 0) {
          target.thumb = uri;
          const mime: string | undefined = entry.mime;
          if (mime !== undefined && mime.length > 0) {
            target.mime = mime;
          }
        } else {
          target.failed = true;
        }
      });
    } catch (failure) {
      hilog.warn(0x4453, 'ChatItems', 'thumb failed id=%{public}s', cell.attachmentId);
      this.mutatePhoto(index, (target: PhotoCell) => {
        target.loading = false;
        target.failed = true;
      });
    }
  }

  /** 打开全屏查看器：失败的格子、还没取回缩略图的格子不响应（原图还没就绪）。 */
  private openViewer(index: number): void {
    const cell = this.photos[index];
    if (cell === undefined || cell.failed || cell.thumb.length === 0 || cell.attachmentId.length === 0) {
      return;
    }
    this.viewerIndex = index;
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

  /** `bindContentCover` 的全屏查看器内容（`viewerIndex < 0` 时什么都不构建）。 */
  @Builder
  viewerBuilder() {
    if (this.viewerIndex >= 0) {
      ChatPhotoViewer({
        cells: this.photos,
        palette: this.palette,
        startIndex: this.viewerIndex,
        onClose: () => {
          this.viewerIndex = -1;
        }
      })
    }
  }

  private hostContextOrUndefined(): common.UIAbilityContext | undefined {
    const host = this.getUIContext().getHostContext();
    if (host === undefined) {
      return undefined;
    }
    return host as common.UIAbilityContext;
  }

  private fileFetcher(): FileFetcher {
    const context = this.getUIContext().getHostContext();
    const filesDir: string = context === undefined ? '' : context.filesDir;
    return FileFetcher.of(TeamStore.instance.files, filesDir);
  }

  // ---------------------------------------------------------- 文件

  /**
   * 点文件行（RN `Chat.tsx:500-518` 的 `openFile`，按 `attachmentOpenMode` 分派）：
   *   - 阅读器不认的格式（pdf/zip/…）→ 下载 + 弹分享面板（RN 的 `saveFile`）；
   *   - 认识但超上限（正文 2 MB / docx 4 MB）→ 提示「文件太大，无法预览」，不进阅读器；
   *   - 可预览且有定位（`attachmentId` 或老附件的 `seq`）→ 交给会话页走 `file-text`；
   *   - 没有定位信息 → 也走下载兜底。
   */
  private openCell(index: number): void {
    const cell = this.files[index];
    if (cell === undefined || cell.busy) {
      return;
    }
    const format = previewFormatOf(cell.name);
    if (format.length === 0) {
      this.downloadFile(index, true);
      return;
    }
    const limit = format === 'docx' ? MAX_DOCX_BYTES : MAX_TEXT_BYTES;
    const bytes = cell.ref.bytes;
    if (bytes !== undefined && bytes > limit) {
      this.mutateFile(index, (target: FileCell) => {
        target.error = '文件太大，无法预览';
      });
      return;
    }
    const hasLocator = (cell.ref.attachmentId !== undefined && cell.ref.attachmentId.length > 0) ||
      cell.ref.seq !== undefined;
    if (hasLocator) {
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
      const context = this.hostContextOrUndefined();
      if (context === undefined) {
        return;
      }
      await this.fileFetcher().share(context, file);
    } catch (failure) {
      this.setActionError(cell.key, '分享面板打不开：' +
        (failure instanceof Error ? (failure as Error).message : '未知原因'));
    }
  }

  /** 用户主动点的「用其他应用打开」：失败必须看得见（模拟器上多半没有接收方）。 */
  private async openExternally(key: string, path: string, mime: string): Promise<void> {
    const want: Want = {
      action: 'ohos.want.action.viewData',
      uri: fileUri.getUriFromPath(path),
      type: mime.length > 0 ? mime : '*/*'
    };
    try {
      const context = this.hostContextOrUndefined();
      if (context === undefined) {
        return;
      }
      await context.startAbility(want);
    } catch (failure) {
      this.setActionError(key, '没有可打开此类文件的应用。');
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
  }

  private openFileExternally(cell: FileCell): void {
    const file = cell.file;
    if (file === undefined) {
      return;
    }
    this.openExternally(cell.key, file.path, file.mime);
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
            Stack() {
              if (cell.thumb.length > 0) {
                Image(cell.thumb)
                  .width(76)
                  .height(76)
                  .objectFit(ImageFit.Cover)
                  .borderRadius(10)
              } else if (cell.loading) {
                Column() {
                  LoadingProgress()
                    .width(20)
                    .height(20)
                    .color(this.subColor())
                }
                .width(76)
                .height(76)
                .borderRadius(10)
                .justifyContent(FlexAlign.Center)
              } else {
                // 拉取失败的格子回退固定文案（RN zh：'在电脑上查看'）。
                Column() {
                  Text('在电脑上查看')
                    .fontSize(FontSize.caption)
                    .fontColor(this.subColor())
                    .textAlign(TextAlign.Center)
                }
                .width(76)
                .height(76)
                .borderRadius(10)
                .backgroundColor(this.palette.hover)
                .justifyContent(FlexAlign.Center)
                .padding({ left: 4, right: 4 })
              }
            }
            .width(76)
            .height(76)
            .onClick(() => {
              this.openViewer(index);
            })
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
    // 全屏图片查看器（保存/分享/逐张原图）：盖在整个窗口上，ALPHA 过渡对齐 RN 的 fade Modal。
    .bindContentCover(this.viewerIndex >= 0, this.viewerBuilder(), {
      modalTransition: ModalTransition.ALPHA,
      onDisappear: () => {
        this.viewerIndex = -1;
      }
    })
  }
}

// ---------------------------------------------------------------- 全屏图片查看器

/**
 * 全屏图片查看器（RN `mobile/src/screens/chat/photo-actions.tsx` 的 ChatPhotoViewer）：
 * - 左右滑动逐张看，原图按需取（`originalImageCache` 命中即回显，否则 `image` 端点原图档），
 *   未到货前先显示缩略图、加载中转圈；
 * - 底部动作条：分享（系统分享面板）/ 保存到相册（安全控件授权 + MediaAssetChangeRequest）；
 * - 说明行的排法与 RN 一致：问题文案（`photoUnavailable`）> 进行中 > 结果；
 *   图片本身没法保存/分享时只显示问题文案，不出按钮；
 * - 滑到下一张时丢弃上一张的原图与状态（RN 的 onChange 重置）。
 */
@ComponentV2
struct ChatPhotoViewer {
  @Param cells: PhotoCell[] = [];
  @Param palette: Palette = new Palette();
  @Param startIndex: number = 0;
  @Event onClose: () => void = (): void => undefined;

  @Local current: number = 0;
  /** 当前张的原图条目；`wholeId` 与当前格子的 attachmentId 对得上才算数。 */
  @Local whole: CachedImage | undefined = undefined;
  @Local wholeId: string = '';
  @Local loadingOriginal: boolean = false;
  /** '' / 'share' / 'save'：动作进行中（RN 的 busy）。 */
  @Local busy: string = '';
  @Local status: string = '';

  aboutToAppear(): void {
    this.current = Math.max(0, Math.min(this.startIndex, this.cells.length - 1));
    this.loadOriginal();
  }

  private cellAt(index: number): PhotoCell | undefined {
    return this.cells[index];
  }

  /** 当前张是否已拿到原图。 */
  private hasOriginal(cell: PhotoCell): boolean {
    return this.whole !== undefined && this.wholeId === cell.attachmentId;
  }

  /** 当前张的原图（还没到货或已滑走 → undefined）。 */
  private photoOf(): Photo | undefined {
    const cell = this.cellAt(this.current);
    if (cell === undefined || !this.hasOriginal(cell)) {
      return undefined;
    }
    return photoFromCachedImage(this.whole, cell.name);
  }

  /** RN 的 `problem`：图片本身保存/分享不了时的说明（'' = 没问题，出按钮）。 */
  private problemOf(): string {
    const photo = this.photoOf();
    return photo === undefined ? '' : photoUnavailable(photo);
  }

  /** 当前页显示的图：原图到货用原图，否则降级缩略图（RN 查看器的降级链）。 */
  private shownUri(cell: PhotoCell): string {
    if (this.hasOriginal(cell) && this.whole !== undefined) {
      const uri: string | undefined = this.whole.uri;
      if (uri !== undefined && uri.length > 0) {
        return uri;
      }
    }
    return cell.thumb;
  }

  private async loadOriginal(): Promise<void> {
    const cell = this.cellAt(this.current);
    if (cell === undefined || this.loadingOriginal) {
      return;
    }
    if (cell.sessionId.length === 0 || cell.attachmentId.length === 0) {
      return;
    }
    const id = cell.attachmentId;
    this.loadingOriginal = true;
    try {
      const entry = await fetchChatImageEntry(TeamStore.instance.caller(),
        TeamStore.instance.binaryCaller(), cell.sessionId, id, false);
      // 到货时用户可能已经滑走：只有仍停在同一张才上原图。
      const now = this.cellAt(this.current);
      if (now !== undefined && now.attachmentId === id) {
        this.whole = entry;
        this.wholeId = id;
      }
    } catch (failure) {
      hilog.warn(0x4453, 'ChatItems', 'original failed id=%{public}s', id);
      const now = this.cellAt(this.current);
      if (now !== undefined && now.attachmentId === id) {
        this.status = '在电脑上查看';
      }
    } finally {
      this.loadingOriginal = false;
    }
  }

  private onSwipe(to: number): void {
    if (to === this.current) {
      return;
    }
    this.current = to;
    this.whole = undefined;
    this.wholeId = '';
    this.busy = '';
    this.status = '';
    this.loadOriginal();
  }

  /** 底部说明行：问题文案 > 保存进行中 > 结果（分享进行中由分享按钮自己的文案表达）。 */
  private bottomNote(): string {
    const problem = this.problemOf();
    if (problem.length > 0) {
      return problem;
    }
    if (this.busy === 'save') {
      return '正在保存…';
    }
    return this.status;
  }

  private async sharePhoto(): Promise<void> {
    const photo = this.photoOf();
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
    } catch (failure) {
      this.status = '分享这张图片失败';
    } finally {
      if (this.busy === 'share') {
        this.busy = '';
      }
    }
  }

  private async savePhoto(): Promise<void> {
    const photo = this.photoOf();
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
    } catch (failure) {
      this.status = saveFailure(failure as Object);
    } finally {
      if (this.busy === 'save') {
        this.busy = '';
      }
    }
  }

  build() {
    Stack() {
      Swiper() {
        ForEach(this.cells, (cell: PhotoCell, index: number) => {
          Stack({ alignContent: Alignment.Center }) {
            Image(this.shownUri(cell))
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Contain)
              .onClick(() => {
                this.onClose();
              })
            if (index === this.current && this.loadingOriginal && !this.hasOriginal(cell)) {
              LoadingProgress()
                .width(28)
                .height(28)
                .color(Color.White)
            }
          }
          .width('100%')
          .height('100%')
        }, (cell: PhotoCell) => cell.key)
      }
      .width('100%')
      .height('100%')
      .index(this.current)
      .loop(false)
      .indicator(false)
      .onChange((index: number) => {
        this.onSwipe(index);
      })

      // 全屏透明的顶栏（页码/完成）与底部动作条，点击穿透给图片。
      Column() {
        Row() {
          if (this.cells.length > 1) {
            Text(`${this.current + 1} / ${this.cells.length}`)
              .fontSize(FontSize.body)
              .fontColor(Color.White)
              .margin({ left: Space.md })
          }
          Blank()
          Text('完成')
            .fontSize(FontSize.body)
            .fontColor(Color.White)
            .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
            .onClick(() => {
              this.onClose();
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

          if (this.problemOf().length === 0) {
            Row({ space: Space.sm }) {
              Text(this.busy === 'share' ? '正在分享…' : '分享')
                .fontSize(FontSize.body)
                .fontColor(Color.White)
                .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
                .borderRadius(22)
                .backgroundColor('rgba(255,255,255,0.14)')
                .opacity(this.photoOf() === undefined ? 0.5 : 1)
                .onClick(() => {
                  this.sharePhoto();
                })
              // 保存按钮是安全控件（SaveButton）：系统校验点击来源，授权窗口只在
              // 点击后 10 秒内有效，所以保存动作必须从它的 SUCCESS 回调里发起。
              // 文案由系统提供（SaveDescription），换不了 —— 「正在保存…」放在说明行。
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
}

/**
 * 失败卡片（RN `chat/pending-cards.tsx:FailureBody`）：一段失败的原因 + 可执行按钮。
 * 按钮按上游 `failureCardActions` 决定（换模型 / 继续）；充值 / 换密钥用于卡死卡复用。
 */
@ComponentV2
export struct FailureCard {
  @Param palette: Palette = new Palette();
  @Param title: string = '';
  @Param reason: string = '';
  @Param modelFix: boolean = false;
  @Param resume: boolean = false;
  @Param topUp: boolean = false;
  @Param showKey: boolean = false;
  @Param keyLabel: string = '';
  @Param busy: boolean = false;
  @Event onModelFix: () => void = () => undefined;
  @Event onResume: () => void = () => undefined;
  @Event onTopUp: () => void = () => undefined;
  @Event onKey: () => void = () => undefined;

  @Builder
  actionButton(label: string, primary: boolean) {
    Text(label)
      .fontSize(FontSize.small)
      .fontColor(primary ? this.palette.card : this.palette.ink)
      .padding({ left: 14, right: 14, top: 8, bottom: 8 })
      .backgroundColor(primary ? this.palette.accent : this.palette.hover)
      .borderRadius(8)
      .opacity(this.busy ? 0.5 : 1)
  }

  build() {
    Column({ space: Space.xs }) {
      Text(this.title)
        .fontSize(FontSize.body)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.danger)
        .width('100%')
      if (this.reason.length > 0) {
        Text(this.reason)
          .fontSize(FontSize.small)
          .fontColor(this.palette.ink2)
          .width('100%')
      }
      Row({ space: Space.sm }) {
        if (this.showKey) {
          Text(this.keyLabel.length > 0 ? this.keyLabel : '换密钥')
            .fontSize(FontSize.small)
            .fontColor(this.palette.card)
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .backgroundColor(this.palette.accent)
            .borderRadius(8)
            .opacity(this.busy ? 0.5 : 1)
            .onClick(() => {
              if (!this.busy) {
                this.onKey();
              }
            })
        }
        if (this.topUp) {
          Text('去充值 ↗')
            .fontSize(FontSize.small)
            .fontColor(this.palette.card)
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .backgroundColor(this.palette.accent)
            .borderRadius(8)
            .opacity(this.busy ? 0.5 : 1)
            .onClick(() => {
              if (!this.busy) {
                this.onTopUp();
              }
            })
        }
        if (this.resume) {
          Text(this.busy ? '继续中…' : '继续')
            .fontSize(FontSize.small)
            .fontColor(!this.modelFix && !this.showKey && !this.topUp ? this.palette.card : this.palette.ink)
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .backgroundColor(!this.modelFix && !this.showKey && !this.topUp ? this.palette.accent : this.palette.hover)
            .borderRadius(8)
            .opacity(this.busy ? 0.5 : 1)
            .onClick(() => {
              if (!this.busy) {
                this.onResume();
              }
            })
        }
        if (this.modelFix) {
          Text('换个模型')
            .fontSize(FontSize.small)
            .fontColor(this.palette.ink)
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .backgroundColor(this.palette.hover)
            .borderRadius(8)
            .opacity(this.busy ? 0.5 : 1)
            .onClick(() => {
              if (!this.busy) {
                this.onModelFix();
              }
            })
        }
      }
      .width('100%')
      .margin({ top: Space.xs })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
    .backgroundColor(this.palette.card)
    .borderRadius(12)
    .border({ width: 0.5, color: this.palette.line })
    .margin({ left: Space.lg, right: Space.lg, top: Space.xs, bottom: Space.xs })
  }
}