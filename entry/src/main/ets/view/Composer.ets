// 输入卡片 —— 1:1 对齐 RN `mobile/src/screens/chat/composer.tsx`（v0.4.12，原生路径）：
// - 整条是**一张卡**（min 高 44、圆角 22，多行/带附件时 18、0.5 描边、level-1 阴影、内边距 7.5）；
// - 输入框在卡内透明无边框，16/22 字号，最多 130 高；
// - 发送是 **36×36 的圆形**，强调色，草稿为空时透明度 0.35 且不可点；
// - 「＋」加照片和文件（RN android：双能力弹「添加附件」选择框；单能力直开对应选择器），
//   **选完立刻预暂存**（即选即传，最多 2 路并发，分块二进制 RPC），发送时直接引用
//   staged id —— 大附件不用等（RN composer.tsx:121-162 的 pumpUploads）。
// - 图片格：64 见方 + 底部 3px 进度条；失败红框 + 遮罩「重试」（点击重传）。
// - 文件条：icon + 文件名 + `大小 · 百分比`（上传中「上传中…」，失败「重试」）+ 2px 进度条。
// - 移除/卸载/换会话：abort 在途上传 + `stage-upload-abort` 清 host 侧暂存 + 本地清理
//   （RN 的 transferredIds：已移交发送的条目跳过清理）。
//
// 与 RN 的差异（04 台账 D-058）：
// - `DraftAttachment`/`DraftAttachmentHandle` 定义在 `common/FilePick.ets`
//   （RN 在 composer.tsx）：Outbox（data 层）与 Composer（view 层）共用，避免 data → view 反向依赖。
// - RN 的 `key={chatKey}` 重挂用 `@Param chatKey` + `@Monitor` 触发同一套卸载清理代替。
// - web 变体（剪贴板粘贴 / 拖放 / dropHint）不移植：鸿蒙无对应输入路径。
// - 回车直接发送的三态偏好由调用方算好传入（`sendsOnEnter`）。
// - D-026 的「能发任意文件」诉求由「文件」入口（系统文件管理器）保留。

import { Palette, Space, FontSize } from '../common/Theme';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { promptAction } from '@kit.ArkUI';
import { checkDocumentCount, pickImages, pickFiles, DraftAttachment,
  DRAFT_STATUS_QUEUED, DRAFT_STATUS_UPLOADING, DRAFT_STATUS_ERROR } from '../common/FilePick';
import { ATTACHMENT_KIND_FILE, ATTACHMENT_KIND_IMAGE, PickedAttachment,
  StageUploadAbortParams, UploadOptions, formatBytes } from '../data/api/FileApi';
import { LinkAbortSignal } from '../link/Abort';
import { TeamStore } from '../data/TeamStore';
import { IconClose, IconFile } from './Icons';
import { AvatarView } from './Avatar';
import {
  ComposerContext, ComposerPickerItem, ComposerTrigger, EditResult, LocalSlashAction, LocalSlashErrors,
  activeComposerTrigger, applyMentionInsert, applyTriggerText, buildMentionItems, buildSlashItems,
  composerTriggerKey, estimateCaretAfterEdit, mentionCandidates, parseLocalSlashSubmit,
  reconcileSubmittedSlashDraft
} from '../data/ComposerPicker';
import {
  DraftSnapshot, acquireSideSubmitLock, clearDraftTextIfUnchanged,
  draftSnapshotOf, draftTextOf, draftVersionOf, keepDraftText, subscribeDraftText
} from '../data/DraftState';

/**
 * `onCommand` 的返回（v0.4.15，RN composer.tsx:113 的 `'none' | 'kept' | Promise<boolean>`）：
 * - `none`：不是会话自己执行的指令，按普通流程（`/` 指令 / 发送）继续；
 * - `kept`：拒绝（群聊换段 / 参数·附件·浏览器不允许），草稿原样保留；
 * - `run`：会话已接管（`done` 是换段请求的结果）—— 草稿留到 host 接受且内容未改才清。
 */
export class ComposerCommand {
  /** `'none'` | `'kept'` | `'run'`。 */
  kind: string = 'none';
  done: Promise<boolean> | undefined = undefined;
}

export function commandNone(): ComposerCommand {
  return new ComposerCommand();
}

export function commandKept(): ComposerCommand {
  const out = new ComposerCommand();
  out.kind = 'kept';
  return out;
}

export function commandRun(done: Promise<boolean>): ComposerCommand {
  const out = new ComposerCommand();
  out.kind = 'run';
  out.done = done;
  return out;
}

/** RN `DEFAULT_MAX_IMAGE_BYTES`：host 没给 `imageLimits` 时的图片上限。 */
export const DEFAULT_MAX_IMAGE_BYTES: number = 16 * 1024 * 1024;
/** RN `DEFAULT_MAX_FILE_BYTES`：host 没给 `imageLimits` 时的文件上限。 */
export const DEFAULT_MAX_FILE_BYTES: number = 64 * 1024 * 1024;
/** RN `MAX_CONCURRENT_PRE_UPLOADS`：预暂存的并发路数。 */
const MAX_CONCURRENT_PRE_UPLOADS: number = 2;

@ComponentV2
export struct Composer {
  @Param palette: Palette = new Palette();
  @Param store: TeamStore = TeamStore.instance;
  /** 会话键（`kind:chatId`）：换会话丢弃未移交的草稿（RN `key={chatKey}` 重挂）。 */
  @Param chatKey: string = '';
  /**
   * 回车是否直接发送。由调用方用 `EnterKey.sendsOnEnter` 算好后传入。
   * 缺省 `false` = 移动端默认「换行」（`enter-key.ts:11`）。
   */
  @Param sendsOnEnter: boolean = false;
  @Param disabled: boolean = false;
  @Param placeholder: string = 'Message…';
  /** host 能力位（RN `Chat.tsx:592-596`）：`send-images`。 */
  @Param canAttachImages: boolean = true;
  /** `stage-file` / `send-files` / `stage-upload-chunks` 任一。 */
  @Param canAttachFiles: boolean = true;
  /** `stage-upload-chunks`：预暂存走分块二进制 RPC，否则旧主机整段 base64。 */
  @Param canChunkUpload: boolean = false;
  /** host 给的上限（`team.imageLimits`）；调用方已回退默认值。 */
  @Param maxImageBytes: number = DEFAULT_MAX_IMAGE_BYTES;
  @Param maxFileBytes: number = DEFAULT_MAX_FILE_BYTES;
  /** 选择器上下文（@ 提及 / `/` 指令的候选来源由 ChatPage 从 TeamState 算好）。 */
  @Param pickerCtx: ComposerContext = new ComposerContext();
  @Param dark: boolean = false;
  @Event onSend: (text: string, attachments: DraftAttachment[]) => void =
    (text: string, attachments: DraftAttachment[]): void => undefined;
  /** 本地 `/` 指令（侧栏/日程/详情/记忆）；由 ChatPage 执行，返回 Promise 以便 `/side` 锁跨异步。 */
  @Event onSlashAction: (action: LocalSlashAction) => Promise<void> =
    (action: LocalSlashAction): Promise<void> => Promise.resolve();
  /**
   * 会话自己执行的指令（v0.4.15，RN `composer.tsx:113` `onCommand`）：`/new-part` 等。
   * 缺省一律 `none`（普通消息）。
   */
  @Event onCommand: (text: string, attachments: number) => ComposerCommand =
    (text: string, attachments: number): ComposerCommand => commandNone();
  @Local value: string = '';
  /** 光标（`onTextSelectionChange` 更新；同步编辑时由 diff 估算）。 */
  @Local caret: number = 0;
  @Local pickerTrigger: ComposerTrigger | undefined = undefined;
  @Local pickerItems: ComposerPickerItem[] = [];
  /** 已 Esc 关闭的 token（新 token 自动重开）。 */
  @Local dismissedTrigger: string = '';
  @Local attaches: DraftAttachment[] = [];
  /** 选取/压缩进行中（RN `preparing`）：条带尾部的加载格。 */
  @Local preparing: boolean = false;
  /** 选文件失败的提示（RN `composer.tsx:75` 的那行红字，留在卡片上方）。 */
  @Local pickError: string = '';

  /** RN `mountedRef`：卸载后不再写状态，但清理照跑。 */
  private mounted: boolean = true;
  private controller: TextAreaController = new TextAreaController();
  /** RN `activeUploadsRef`：在途预暂存路数（≤2）。 */
  private activeUploads: number = 0;
  /** RN `pendingQueueRef`：排队等预暂存的条目 id。 */
  private pendingQueue: string[] = [];
  /** RN `transferredIdsRef`：已随发送移交 outbox 的条目 id，卸载清理时跳过。 */
  private transferredIds: Set<string> = new Set<string>();
  /** 当前绑定的草稿版本（RN `draftVersionRef`），用于判定订阅快照是否本机已写。 */
  private draftVersion: number = 0;
  /** 上一个绑定的会话键：`@Monitor('chatKey')` 后据此换草稿。 */
  private boundChatKey: string = '';
  /** 草稿订阅退订闭包。 */
  private draftUnsubscribe: (() => void) | undefined = undefined;

  aboutToAppear(): void {
    this.mounted = true;
    this.bindDraft(this.chatKey);
  }

  aboutToDisappear(): void {
    // RN composer.tsx:92-109：卸载时中止并清掉一切未移交的草稿附件。
    this.mounted = false;
    this.discardAttachments();
    this.unbindDraft();
  }

  /** RN `key={chatKey}` 的重挂语义：换会话 = 卸载旧的（丢弃附件草稿），换成新会话草稿。 */
  @Monitor('chatKey')
  onChatKeyChange(): void {
    this.discardAttachments();
    this.dismissAllPicker();
    this.unbindDraft();
    this.bindDraft(this.chatKey);
  }

  // ------------------------------------------------------------ 草稿 store（v0.4.14）

  /** 绑定某会话的草稿：读初始值 + 订阅（RN composer.tsx:366-386）。 */
  private bindDraft(chatKey: string): void {
    this.boundChatKey = chatKey;
    const initial: DraftSnapshot = draftSnapshotOf(chatKey);
    this.value = initial.text;
    this.caret = initial.text.length;
    this.draftVersion = initial.version;
    this.draftUnsubscribe = subscribeDraftText(chatKey,
      (snapshot: DraftSnapshot, expectedText: string | undefined): void => {
        this.syncFromDraft(snapshot, expectedText);
      });
    if (this.value.length > 0) {
      this.refreshPicker();
    }
  }

  private unbindDraft(): void {
    const off = this.draftUnsubscribe;
    this.draftUnsubscribe = undefined;
    if (off !== undefined) {
      off();
    }
  }

  /**
   * 存储里的草稿变了（RN `syncFromStore`）：本机写过的版本直接追上；文本一致只更版本；
   * 清理回调带了「期望文本」时，本机内容已被改过就不覆盖。
   */
  private syncFromDraft(snapshot: DraftSnapshot, expectedText: string | undefined): void {
    if (snapshot.version === this.draftVersion) {
      return;
    }
    if (snapshot.text === this.value) {
      this.draftVersion = snapshot.version;
      return;
    }
    if (expectedText !== undefined && this.value !== expectedText) {
      return;
    }
    this.draftVersion = snapshot.version;
    this.value = snapshot.text;
    this.caret = snapshot.text.length;
    this.refreshPicker();
  }

  /** 改文本 + 写穿到草稿 store（RN `changeText`）。 */
  private changeText(value: string, nextCaret: number | undefined): void {
    const caret = nextCaret !== undefined
      ? nextCaret
      : estimateCaretAfterEdit(this.value, value, this.caret);
    this.value = value;
    this.caret = caret;
    this.draftVersion = keepDraftText(this.boundChatKey, value);
    this.refreshPicker();
  }

  // ------------------------------------------------------------ 选择器（@ /）

  private mentionNames(): string[] {
    const candidates = mentionCandidates(this.pickerCtx.chatKind, this.pickerCtx.botId,
      this.pickerCtx.roomMembers, this.pickerCtx.bots);
    const names: string[] = [];
    for (let i = 0; i < candidates.length; i += 1) {
      names.push(candidates[i].name);
    }
    return names;
  }

  /** 由当前文本与光标重算触发与候选（RN `pickerItemsFor` 的同步版）。 */
  private refreshPicker(): void {
    const trigger = activeComposerTrigger(this.value, this.caret, this.mentionNames());
    this.pickerTrigger = trigger;
    if (trigger === undefined) {
      this.pickerItems = [];
      return;
    }
    if (trigger.kind === 'mention') {
      this.pickerItems = buildMentionItems(this.pickerCtx, trigger.query);
    } else {
      this.pickerItems = buildSlashItems(this.pickerCtx, trigger.query);
    }
  }

  private pickerOpen(): boolean {
    if (this.pickerItems.length === 0) {
      return false;
    }
    const key = composerTriggerKey(this.pickerTrigger);
    return this.dismissedTrigger.length === 0 || key !== this.dismissedTrigger;
  }

  private dismissAllPicker(): void {
    this.pickerTrigger = undefined;
    this.pickerItems = [];
    this.dismissedTrigger = '';
  }

  /** 选中候选：提及走 `applyMentionInsert`，指令走 `applyTriggerText`。 */
  private pickCandidate(item: ComposerPickerItem): void {
    const trigger = this.pickerTrigger;
    if (trigger === undefined) {
      return;
    }
    let applied: EditResult;
    if (item.kind === 'mention') {
      applied = applyMentionInsert(this.value, trigger.start, trigger.end, item.insertText, this.mentionNames());
    } else {
      applied = applyTriggerText(this.value, trigger.start, trigger.end, item.insertText);
    }
    this.changeText(applied.text, applied.caret);
    this.dismissAllPicker();
    this.controller.caretPosition(applied.caret);
  }

  private onValueChange(next: string): void {
    const estimated = estimateCaretAfterEdit(this.value, next, this.caret);
    this.value = next;
    this.caret = estimated;
    this.draftVersion = keepDraftText(this.boundChatKey, next);
    // Esc 过的 token 换了位置或类型就重新打开（RN 的 `dismissedTrigger` effect）。
    this.refreshPicker();
    const key = composerTriggerKey(this.pickerTrigger);
    if (this.dismissedTrigger.length > 0 && key !== this.dismissedTrigger) {
      this.dismissedTrigger = '';
    }
  }

  // ------------------------------------------------------------ 状态辅助

  private ready(): boolean {
    const hasText = this.value.trim().length > 0;
    return (hasText || this.attaches.length > 0) && !this.disabled && !this.preparing;
  }

  /** RN 用 `multi` 切换圆角：换行/带附件/候选面板/错误提示时从 22 收到 18。 */
  private multi(): boolean {
    return this.value.indexOf('\n') >= 0 || this.attaches.length > 0
      || this.pickerOpen() || this.pickError.length > 0;
  }

  /** 上传中（含排队）：条目显示进度条（RN `uploading`）。 */
  private isUploading(entry: DraftAttachment): boolean {
    return entry.status === DRAFT_STATUS_UPLOADING || entry.status === DRAFT_STATUS_QUEUED;
  }

  private isFailed(entry: DraftAttachment): boolean {
    return entry.status === DRAFT_STATUS_ERROR;
  }

  /** 图片格：有本地预览的图片走缩略图格，其余（含无名图）走文件条。 */
  private isImageCell(entry: DraftAttachment): boolean {
    return entry.item.kind === ATTACHMENT_KIND_IMAGE && entry.item.previewUri.length > 0;
  }

  /** 进度条的宽度（RN `Math.max(8, Math.round(progress * 100))%`）。 */
  private progressPercent(entry: DraftAttachment): string {
    const pct = Math.max(8, Math.round(entry.progress * 100));
    return `${pct}%`;
  }

  /** 文件条副行（RN composer.tsx:416-419）：`大小 · 百分比` / 上传中 / 失败重试。 */
  private fileSub(entry: DraftAttachment): string {
    if (this.isFailed(entry)) {
      return '重试';
    }
    const uploading = this.isUploading(entry);
    const size = formatBytes(entry.item.size);
    if (uploading && entry.progress > 0) {
      return `${size} · ${Math.round(entry.progress * 100)}%`;
    }
    if (uploading) {
      return `${size} · 上传中…`;
    }
    return size;
  }

  private cleanupItem(item: PickedAttachment): void {
    const cleanup = item.cleanup;
    if (cleanup !== undefined) {
      cleanup();
    }
  }

  /** 取消/清理的落点（RN `uploadId ?? stagedId` 双写合取）：二者都没有就不发请求。 */
  private abortTargetOf(entry: DraftAttachment): StageUploadAbortParams | undefined {
    const uploadId = entry.handle.uploadId !== undefined ? entry.handle.uploadId : entry.uploadId;
    const stagedId = entry.handle.stagedId !== undefined ? entry.handle.stagedId : entry.stagedId;
    if (uploadId === undefined && stagedId === undefined) {
      return undefined;
    }
    const target = new StageUploadAbortParams();
    target.uploadId = uploadId;
    target.id = stagedId;
    return target;
  }

  // ------------------------------------------------------------ 条目补丁（RN patchAttachment）

  /** 克隆条目（@Local 数组换引用才可观察；item/handle 保持同一引用）。 */
  private cloneEntry(entry: DraftAttachment): DraftAttachment {
    const clone = new DraftAttachment();
    clone.item = entry.item;
    clone.status = entry.status;
    clone.progress = entry.progress;
    clone.stagedId = entry.stagedId;
    clone.uploadId = entry.uploadId;
    clone.error = entry.error;
    clone.promise = entry.promise;
    clone.abort = entry.abort;
    clone.handle = entry.handle;
    return clone;
  }

  private patch(id: string, apply: (clone: DraftAttachment) => void): void {
    if (!this.mounted) {
      return;
    }
    let changed = false;
    const next: DraftAttachment[] = [];
    for (let i = 0; i < this.attaches.length; i += 1) {
      const entry = this.attaches[i];
      if (entry.item.id === id) {
        const clone = this.cloneEntry(entry);
        apply(clone);
        next.push(clone);
        changed = true;
      } else {
        next.push(entry);
      }
    }
    if (changed) {
      this.attaches = next;
    }
  }

  // ------------------------------------------------------------ 预暂存泵（RN pumpUploads）

  private pumpUploads(): void {
    if (!this.mounted) {
      return;
    }
    while (this.activeUploads < MAX_CONCURRENT_PRE_UPLOADS && this.pendingQueue.length > 0) {
      const nextId = this.pendingQueue[0];
      this.pendingQueue = this.pendingQueue.slice(1);
      let entry: DraftAttachment | undefined = undefined;
      for (let i = 0; i < this.attaches.length; i += 1) {
        if (this.attaches[i].item.id === nextId) {
          entry = this.attaches[i];
          break;
        }
      }
      if (entry === undefined || entry.status !== DRAFT_STATUS_QUEUED) {
        continue;
      }
      this.activeUploads += 1;
      const abort = new LinkAbortSignal();
      const handle = entry.handle;
      handle.abort = abort;
      handle.uploadId = undefined;
      const options = new UploadOptions();
      options.canChunkUpload = this.canChunkUpload;
      options.signal = abort;
      options.onUploadId = (uploadId: string): void => {
        handle.uploadId = uploadId;
        this.patch(nextId, (clone: DraftAttachment): void => {
          clone.uploadId = uploadId;
        });
      };
      options.onProgress = (loaded: number, total: number): void => {
        const pct = total > 0 ? Math.min(1, loaded / total) : 1;
        this.patch(nextId, (clone: DraftAttachment): void => {
          clone.progress = pct;
        });
      };
      const promise = this.store.files.uploadAttachment(entry.item, options);
      handle.promise = promise;
      this.patch(nextId, (clone: DraftAttachment): void => {
        clone.status = DRAFT_STATUS_UPLOADING;
        clone.progress = 0.02;
        clone.abort = abort;
        clone.promise = promise;
        clone.error = undefined;
      });
      const settle = (): void => {
        this.activeUploads = Math.max(0, this.activeUploads - 1);
        if (this.mounted) {
          this.pumpUploads();
        }
      };
      promise.then((staged): void => {
        handle.stagedId = staged.id;
        handle.uploadId = undefined;
        this.patch(nextId, (clone: DraftAttachment): void => {
          clone.status = 'ready';
          clone.progress = 1;
          clone.stagedId = staged.id;
          clone.uploadId = undefined;
        });
        settle();
      }, (failure: Error): void => {
        handle.uploadId = undefined;
        if (!abort.aborted) {
          this.patch(nextId, (clone: DraftAttachment): void => {
            clone.status = DRAFT_STATUS_ERROR;
            clone.error = failure.message;
            clone.uploadId = undefined;
          });
        }
        settle();
      });
    }
  }

  // ------------------------------------------------------------ 入队（RN enqueueItems）

  private enqueueItems(items: PickedAttachment[]): void {
    if (items.length === 0) {
      return;
    }
    if (!this.mounted) {
      for (let i = 0; i < items.length; i += 1) {
        this.cleanupItem(items[i]);
      }
      return;
    }
    const accepted: DraftAttachment[] = [];
    let firstError = '';
    // host 一次只暂存 20 个 staged 文档（RN `documents.ts`）：超量时这批文件整批拒绝
    // （图片不占额度），红字留在卡片上方。
    let existingFiles = 0;
    for (let i = 0; i < this.attaches.length; i += 1) {
      if (this.attaches[i].item.kind === ATTACHMENT_KIND_FILE) {
        existingFiles += 1;
      }
    }
    let pickedFiles = 0;
    for (let i = 0; i < items.length; i += 1) {
      if (items[i].kind === ATTACHMENT_KIND_FILE) {
        pickedFiles += 1;
      }
    }
    try {
      checkDocumentCount(existingFiles + pickedFiles);
    } catch (failure) {
      firstError = failure instanceof Error ? failure.message : '每条消息最多可发送 20 个文件';
    }
    for (let i = 0; i < items.length; i += 1) {
      const item = items[i];
      const isImage = item.kind === ATTACHMENT_KIND_IMAGE;
      if (isImage && !this.canAttachImages) {
        this.cleanupItem(item);
        continue;
      }
      if (!isImage && !this.canAttachFiles) {
        this.cleanupItem(item);
        continue;
      }
      if (firstError.length > 0 && !isImage) {
        this.cleanupItem(item);
        continue;
      }
      const limit = isImage ? this.maxImageBytes : this.maxFileBytes;
      if (item.size > limit) {
        if (firstError.length === 0) {
          firstError = `${item.name}: max ${formatBytes(limit)}`;
        }
        this.cleanupItem(item);
        continue;
      }
      const draft = new DraftAttachment();
      draft.item = item;
      draft.status = DRAFT_STATUS_QUEUED;
      draft.progress = 0;
      accepted.push(draft);
      this.pendingQueue = this.pendingQueue.concat([item.id]);
    }
    if (firstError.length > 0) {
      this.pickError = firstError;
    }
    if (accepted.length > 0) {
      this.attaches = this.attaches.concat(accepted);
      this.pumpUploads();
    }
  }

  // ------------------------------------------------------------ 选取与条目操作

  private async runPick(kind: string): Promise<void> {
    this.pickError = '';
    this.preparing = true;
    try {
      const host = this.getUIContext().getHostContext();
      if (host === undefined) {
        this.pickError = '打不开文件选择器';
        return;
      }
      const context: common.Context = host;
      const items = kind === 'images' ? await pickImages(context) : await pickFiles(context);
      this.enqueueItems(items);
    } catch (failure) {
      this.pickError = failure instanceof Error ? failure.message : '打不开文件选择器';
    } finally {
      this.preparing = false;
    }
  }

  /** RN `onPressAttach`（composer.tsx:337-354）：双能力弹选择框，单能力直开。 */
  private attach(): void {
    if (this.disabled || this.preparing) {
      return;
    }
    if (this.canAttachImages && this.canAttachFiles) {
      // RN android 的 `Alert.alert(添加附件, [取消, 照片, 文件])` → 选项弹层。
      // 曾用 `showActionSheet`（D-058），但 emulator 上 `sheets` 两项会行高塌陷、
      // 文字叠在一起（D-111），故改用 `showActionMenu`：按钮逐行渲染、点外部即取消，
      // 语义与 RN 的「标题 + 选项 + 取消」一致。
      this.getUIContext().getPromptAction().showActionMenu({
        title: '添加附件',
        buttons: [
          { text: '照片', color: this.palette.ink },
          { text: '文件', color: this.palette.ink }
        ]
      }, (err: BusinessError, data: promptAction.ActionMenuSuccessResponse): void => {
        if (err) {
          return;
        }
        if (data.index === 0) {
          void this.runPick('images');
        } else if (data.index === 1) {
          void this.runPick('files');
        }
      });
      return;
    }
    if (this.canAttachImages) {
      void this.runPick('images');
      return;
    }
    if (this.canAttachFiles) {
      void this.runPick('files');
    }
  }

  private removeAttachment(entry: DraftAttachment): void {
    if (entry.handle.abort !== undefined) {
      entry.handle.abort.abort();
    }
    const kept: string[] = [];
    for (let i = 0; i < this.pendingQueue.length; i += 1) {
      if (this.pendingQueue[i] !== entry.item.id) {
        kept.push(this.pendingQueue[i]);
      }
    }
    this.pendingQueue = kept;
    const target = this.abortTargetOf(entry);
    if (target !== undefined) {
      void this.store.files.abortStagedAttachment(target);
    }
    this.cleanupItem(entry.item);
    const next: DraftAttachment[] = [];
    for (let i = 0; i < this.attaches.length; i += 1) {
      if (this.attaches[i].item.id !== entry.item.id) {
        next.push(this.attaches[i]);
      }
    }
    this.attaches = next;
  }

  private retryAttachment(entry: DraftAttachment): void {
    if (entry.status !== DRAFT_STATUS_ERROR) {
      return;
    }
    this.patch(entry.item.id, (clone: DraftAttachment): void => {
      clone.status = DRAFT_STATUS_QUEUED;
      clone.progress = 0;
      clone.error = undefined;
    });
    this.pendingQueue = this.pendingQueue.concat([entry.item.id]);
    this.pumpUploads();
  }

  /** 卸载/换会话：中止并清掉一切未移交的草稿（RN composer.tsx:92-109）。 */
  private discardAttachments(): void {
    this.pendingQueue = [];
    for (let i = 0; i < this.attaches.length; i += 1) {
      const entry = this.attaches[i];
      if (this.transferredIds.has(entry.item.id)) {
        continue;
      }
      if (entry.handle.abort !== undefined) {
        entry.handle.abort.abort();
      }
      const target = this.abortTargetOf(entry);
      if (target !== undefined) {
        void this.store.files.abortStagedAttachment(target);
      }
      this.cleanupItem(entry.item);
    }
    this.attaches = [];
  }

  /** RN `send`（composer.tsx:311-321）：消息立刻上屏，输入卡清空接下一条。 */
  private submit(): void {
    if (!this.ready()) {
      return;
    }
    // v0.4.15（RN composer.tsx:502-516）：会话自己执行的指令先问 —— 拒绝时草稿原样留着；
    // 接管时草稿也先留着，等 host 接受（且内容没被改过）才清。
    const draft = this.value.trim();
    const command = this.onCommand(draft, this.attaches.length);
    if (command.kind === 'kept') {
      return;
    }
    if (command.kind === 'run' && command.done !== undefined) {
      this.dismissAllPicker();
      const typed = this.value;
      const boundKey = this.boundChatKey;
      const pending = command.done;
      pending.then((accepted: boolean): void => {
        if (!accepted) {
          return;
        }
        if (this.mounted) {
          if (this.value === typed) {
            this.changeText('', 0);
          }
        } else if (draftTextOf(boundKey) === typed) {
          keepDraftText(boundKey, '');
        }
      }).catch((): void => undefined);
      return;
    }
    // `/` 本地指令：错误留在输入框；本地动作执行后清空；主机指令按普通消息发送。
    const action = parseLocalSlashSubmit(this.value.trim(), this.pickerCtx, this.attaches.length > 0,
      new LocalSlashErrors());
    if (action !== undefined) {
      if (action.kind === 'error') {
        this.pickError = action.message;
        return;
      }
      this.pickError = '';
      if (action.kind === 'side') {
        // 在途锁放在共享草稿 store 里、按 chatKey：切走再回来重建的输入框也必须
        // 尊重上一个实例已经发出的 side-ask（RN composer.tsx:536-568）。
        const lock = acquireSideSubmitLock(this.boundChatKey);
        if (lock === undefined) {
          return;
        }
        this.dismissAllPicker();
        const submitted = this.value;
        const submittedVersion = this.draftVersion;
        const boundKey = this.boundChatKey;
        this.onSlashAction(action).then((): void => {
          // 成功且内容未变才清（用户在等待期间改了草稿就保留）。
          reconcileSubmittedSlashDraft(this.mounted, submitted, submittedVersion,
            this.value, this.draftVersion, draftTextOf(boundKey), draftVersionOf(boundKey),
            (): void => {
              this.changeText('', 0);
            },
            (): void => {
              clearDraftTextIfUnchanged(boundKey, submitted, submittedVersion);
            });
        }).catch((failure: Object): void => {
          if (this.mounted) {
            this.pickError = failure instanceof Error ? failure.message : '/side 失败';
          }
        }).finally((): void => {
          lock.release();
        });
        return;
      }
      this.changeText('', 0);
      this.dismissAllPicker();
      this.onSlashAction(action).catch((failure: Object): void => {
        if (this.mounted) {
          this.pickError = failure instanceof Error ? failure.message : '指令执行失败';
        }
      });
      return;
    }
    const text = this.value.trim();
    const sending = this.attaches;
    for (let i = 0; i < sending.length; i += 1) {
      this.transferredIds.add(sending[i].item.id);
    }
    this.pendingQueue = [];
    this.changeText('', 0);
    this.dismissAllPicker();
    this.attaches = [];
    this.onSend(text, sending);
  }

  // ------------------------------------------------------------ 渲染

  @Builder
  imageCell(entry: DraftAttachment) {
    Stack({ alignContent: Alignment.TopEnd }) {
      Stack({ alignContent: Alignment.Bottom }) {
        Image(entry.item.previewUri)
          .width(64)
          .height(64)
          .objectFit(ImageFit.Cover)
        if (this.isUploading(entry)) {
          Row()
            .width(this.progressPercent(entry))
            .height(3)
            .backgroundColor(this.palette.accent)
        }
        if (this.isFailed(entry)) {
          Column() {
            Text('重试')
              .fontSize(FontSize.caption)
              .fontColor(Color.White)
              .fontWeight(FontWeight.Medium)
          }
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.55)')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }
      }
      .width(64)
      .height(64)
      .borderRadius(12)
      .clip(true)
      .backgroundColor(this.palette.hover)
      .border({
        width: this.isFailed(entry) ? 1 : 0.5,
        color: this.isFailed(entry) ? this.palette.danger : this.palette.line
      })
      .onClick(() => {
        if (this.isFailed(entry)) {
          this.retryAttachment(entry);
        }
      })

      Row() {
        IconClose({ markSize: 10, color: this.palette.card })
      }
      .width(20)
      .height(20)
      .borderRadius(10)
      .backgroundColor(this.palette.ink2)
      .justifyContent(FlexAlign.Center)
      .offset({ x: 5, y: -5 })
      .accessibilityText('移除附件')
      .onClick(() => {
        this.removeAttachment(entry);
      })
    }
  }

  @Builder
  fileCell(entry: DraftAttachment) {
    Stack({ alignContent: Alignment.TopEnd }) {
      Stack({ alignContent: Alignment.Bottom }) {
        Row({ space: 9 }) {
          IconFile({
            markSize: 18,
            color: this.isFailed(entry) ? this.palette.danger : this.palette.ink2
          })
          Column({ space: 1 }) {
            Text(entry.item.name)
              .fontSize(FontSize.caption)
              .fontColor(this.palette.ink)
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.fileSub(entry))
              .fontSize(FontSize.caption)
              .fontColor(this.isFailed(entry) ? this.palette.danger : this.palette.sub)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .padding({ left: 12, right: 18 })
        .width('100%')
        .height(62)
        .alignItems(VerticalAlign.Center)

        if (this.isUploading(entry)) {
          Row()
            .width(this.progressPercent(entry))
            .height(2)
            .backgroundColor(this.palette.accent)
        }
      }
      .constraintSize({ minWidth: 136, maxWidth: 212 })
      .height(64)
      .borderRadius(12)
      .clip(true)
      .backgroundColor(this.palette.hover)
      .border({
        width: this.isFailed(entry) ? 1 : 0.5,
        color: this.isFailed(entry) ? this.palette.danger : this.palette.line
      })
      .onClick(() => {
        if (this.isFailed(entry)) {
          this.retryAttachment(entry);
        }
      })

      Row() {
        IconClose({ markSize: 10, color: this.palette.card })
      }
      .width(20)
      .height(20)
      .borderRadius(10)
      .backgroundColor(this.palette.ink2)
      .justifyContent(FlexAlign.Center)
      .offset({ x: 5, y: -5 })
      .accessibilityText('移除附件')
      .onClick(() => {
        this.removeAttachment(entry);
      })
    }
  }

  @Builder
  attachStrip() {
    Scroll() {
      Row({ space: 10 }) {
        ForEach(this.attaches, (entry: DraftAttachment) => {
          if (this.isImageCell(entry)) {
            this.imageCell(entry)
          } else {
            this.fileCell(entry)
          }
        }, (entry: DraftAttachment) => entry.item.id)

        if (this.preparing) {
          Row() {
            LoadingProgress()
              .width(22)
              .height(22)
              .color(this.palette.ink2)
          }
          .width(64)
          .height(64)
          .borderRadius(12)
          .backgroundColor(this.palette.hover)
          .justifyContent(FlexAlign.Center)
        }
      }
      .padding({ left: 6, right: 12, top: 6, bottom: 8 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .align(Alignment.TopStart)
    .width('100%')
    .scrollBar(BarState.Off)
  }

  @Builder
  pickerPanel() {
    Scroll() {
      Column() {
        ForEach(this.pickerItems, (item: ComposerPickerItem) => {
          Row({ space: 10 }) {
            if (item.kind === 'mention') {
              if (item.everyone) {
                Row() {
                  SymbolGlyph($r('sys.symbol.person_2'))
                    .fontSize(15)
                    .fontColor([this.palette.ink2])
                }
                .width(28)
                .height(28)
                .borderRadius(14)
                .backgroundColor(this.palette.hover)
                .justifyContent(FlexAlign.Center)
              } else {
                AvatarView({
                  palette: this.palette,
                  name: item.botName,
                  image: item.botImage,
                  shape: item.botShape,
                  color: item.botColor,
                  avatarSize: 28,
                  dark: this.dark
                })
              }
            } else {
              Row() {
                Text('/')
                  .fontSize(FontSize.small)
                  .fontColor(this.palette.accent)
                  .fontWeight(FontWeight.Bold)
              }
              .width(28)
              .height(28)
              .borderRadius(14)
              .backgroundColor(this.palette.hover)
              .justifyContent(FlexAlign.Center)
            }

            Column({ space: 1 }) {
              Row({ space: 6 }) {
                Text(item.kind === 'command' ? item.command : item.label)
                  .fontSize(FontSize.small)
                  .fontColor(this.palette.ink)
                  .fontWeight(FontWeight.Medium)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: '90%' })
                if (item.kind === 'command' && item.badge.length > 0) {
                  Text(item.badge)
                    .fontSize(FontSize.caption)
                    .fontColor(this.palette.sub)
                    .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                    .borderRadius(6)
                    .backgroundColor(this.palette.hover)
                }
              }
              if (item.description.length > 0) {
                Text(item.description)
                  .fontSize(FontSize.caption)
                  .fontColor(this.palette.sub)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .constraintSize({ minHeight: 44 })
          .padding({ left: 10, right: 10, top: 8, bottom: 8 })
          .borderRadius(10)
          .alignItems(VerticalAlign.Center)
          .accessibilityText(item.kind === 'command' ? item.command + ' ' + item.label : '@' + item.label)
          .onClick(() => {
            this.pickCandidate(item);
          })
        }, (item: ComposerPickerItem) => item.key)
      }
      .width('100%')
      .padding({ top: 2, bottom: 2 })
    }
    .scrollable(ScrollDirection.Vertical)
    .width('100%')
    .constraintSize({ maxHeight: 204 })
    .scrollBar(BarState.Off)
    .border({ width: { bottom: 0.5 }, color: this.palette.line })
    .margin({ bottom: 4 })
  }

  build() {
    Column() {
      if (this.pickError.length > 0) {
        Text(this.pickError)
          .fontSize(12)
          .fontColor(this.palette.danger)
          .textAlign(TextAlign.Center)
          .width('100%')
          .maxLines(2)
          .margin({ bottom: 4 })
      }

      if (this.attaches.length > 0 || this.preparing) {
        this.attachStrip()
      }

      Column() {
        if (this.pickerOpen()) {
          this.pickerPanel()
        }
        Row({ space: Space.xs }) {
        if (this.canAttachImages || this.canAttachFiles) {
          Row() {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(18)
              .fontColor([this.palette.ink2])
          }
          .width(36)
          .height(36)
          .justifyContent(FlexAlign.Center)
          .opacity(this.disabled ? 0.35 : 1)
          .accessibilityText('添加附件')
          .onClick(() => {
            this.attach();
          })
        }

        TextArea({ text: this.value, placeholder: this.placeholder, controller: this.controller })
          .layoutWeight(1)
          .maxLines(5)
          .fontSize(16)
          .fontColor(this.palette.ink)
          .placeholderColor(this.palette.sub)
          .backgroundColor(Color.Transparent)
          .padding({ left: this.canAttachImages || this.canAttachFiles ? 2 : 6, right: 6, top: 7, bottom: 7 })
          .borderRadius(0)
          .constraintSize({ minHeight: 30, maxHeight: 130 })
          .onChange((value: string) => {
            this.onValueChange(value);
          })
          .onTextSelectionChange((selectionStart: number, selectionEnd: number) => {
            this.caret = selectionEnd;
            this.refreshPicker();
          })
          .onSubmit((enterKey: EnterKeyType) => {
            if (this.sendsOnEnter) {
              this.submit();
            }
          })

        // 发送/忙线图标走系统符号（原先用 `Button('↑')`，靠字符渲染，
        // 系统字体里这个字形画不出来就只剩一个空白圆）。
        Stack() {
          SymbolGlyph(this.disabled ? $r('sys.symbol.ellipsis_message') : $r('sys.symbol.arrow_up'))
            .fontSize(18)
            .fontColor([this.palette.card])
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .backgroundColor(this.palette.accent)
        .opacity(this.ready() ? 1 : 0.35)
        .margin({ bottom: 2 })
        .onClick(() => {
          this.submit();
        })
        .accessibilityText(this.disabled ? '忙线中' : '发送消息')
        }
        .width('100%')
        .constraintSize({ minHeight: 44 })
        .alignItems(VerticalAlign.Bottom)
        .padding(7.5)
      }
      .width('100%')
      .clip(true)
      .backgroundColor(this.palette.card)
      .borderRadius(this.multi() ? 18 : 22)
      .border({ width: 0.5, color: this.palette.line })
      .shadow({ radius: 8, color: this.palette.sub, offsetY: 2 })
      // 外层 `ChatPage` 给内容区加了左右 16；RN 的输入卡片是左右 12，所以这里回退 4。
      .margin({ left: -4, right: -4, top: Space.sm, bottom: Space.sm })
    }
    .width('100%')
  }
}
