// 编辑成员页 —— RN `mobile/src/screens/manage.tsx:429-499` 的 `BotEdit` 重写。
//
// 分组顺序照抄 RN：资料（名称/角色）· 角色形状 · 角色颜色 · 照片 · 模型 · 指令 ·
// 隐私（私聊）· 主成员 · 能力 · 成员（复制/删除）。每个字段改动即刻写 `update-bot`
// （RN 也是失焦即保存）。
//
// **权限 / 工作目录不在本页**：RN 的 `BotEdit` 没有这两组，它们在 `BotDetails`
// （`manage.tsx:259-266` 的 `PermissionPicker` 与 `Working folder`）。
//
// 端点：`update-bot` / `set-main` / `bot-capability` / `duplicate-bot` / `delete-bot`（`store.mgmt.*`）。
//
// 与 RN 的已知差异（详见 docs/migration/04-divergence-log.md）：
//   1. 换模型用页内展开列表（RN 是底部 Sheet）；「思考档位」在详情页的分段选择里；
//   2. 照片上传走系统相册选择器 + ImageKit 压缩成 160px JPEG。
//
// 私聊开关：`BotPatch.isPrivate` → 线上键 `private`（`roster.js:885/909` 读 `patch.private`）。
// 它是布尔开关，每次都必须发 `true/false`，不能用 `undefined` 表示「没改」。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { ApiError } from '../../data/api/Rpc';
import { AvatarPatch, BotPatch } from '../../data/api/MgmtApi';
import { Bot, CapabilityItem, ChatRouteParam, ModelRef } from '../../data/Models';
import { FontSize, Palette, Radius, Space } from '../../common/Theme';
import { AvatarView } from '../../view/Avatar';
import { CharacterMark } from '../../view/CharacterMark';
import { PICKER_COLORS, PICKER_SHAPES } from '../../common/Characters';
import { lookColor, lookShape } from '../../common/Characters';
import {
  MgmtCard, MgmtDangerRow, MgmtDivider, MgmtField, MgmtHeader, MgmtRow, MgmtSectionTitle,
  MgmtSwitchRow
} from '../../view/MgmtUI';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';

/** 可选角色形状（`characters.js` 的 `PICKER_SHAPES`，去掉 3 个 legacy 形状后 20 个）。 */
// 形状与颜色都取 `characters.js` 的现役清单。
const SHAPES: string[] = PICKER_SHAPES;

/** 可选颜色（`manage.tsx:19` 的 `COLORS`，顺序即选择器顺序）。 */
const COLORS: string[] = PICKER_COLORS;

/** 选择器格子间距（RN `PickGrid` 的 `gap = 8`）。 */
const PICK_GAP: number = 6;

function shapeLabel(id: string): string {
  switch (id) {
    case 'whale':
      return '鲸鱼';
    case 'star':
      return '星星';
    case 'moon':
      return '月亮';
    case 'cloud':
      return '云朵';
    case 'spark':
      return '火花';
    case 'bear':
      return '小熊';
    case 'puppy':
      return '小狗';
    case 'kitty':
      return '小猫';
    case 'bunny':
      return '兔子';
    case 'octopus':
      return '章鱼';
    case 'sprout':
      return '嫩芽';
    case 'bloom':
      return '小花';
    case 'acorn':
      return '橡果';
    case 'squircle':
      return '方圆';
    case 'gumdrop':
      return '软糖';
    case 'peanut':
      return '花生';
    case 'saucer':
      return '飞碟';
    case 'beacon':
      return '信标';
    case 'pebbles':
      return '卵石';
    case 'plus':
      return '十字';
    default:
      return id;
  }
}

function colorLabel(id: string): string {
  switch (id) {
    case 'black':
      return '墨黑';
    case 'brown':
      return '棕';
    case 'red':
      return '红';
    case 'orange':
      return '橙';
    case 'yellow':
      return '黄';
    case 'green':
      return '绿';
    case 'cyan':
      return '青';
    case 'blue':
      return '蓝';
    case 'violet':
      return '紫';
    case 'magenta':
      return '品红';
    case 'gray':
      return '灰';
    case 'aurora':
      return '极光';
    default:
      return id;
  }
}

/** `COLOR_PAINT`（RN `ui/marks.tsx:21`）的取值。 */
function colorPaint(id: string): string {
  switch (id) {
    case 'black':
      return '#3c4048';
    case 'brown':
      return '#8d6e57';
    case 'red':
      return '#e5484d';
    case 'orange':
      return '#f76b15';
    case 'yellow':
      return '#d4a017';
    case 'green':
      return '#30a46c';
    case 'cyan':
      return '#12a5b4';
    case 'blue':
      return '#4f7df3';
    case 'violet':
      return '#7d5aff';
    case 'magenta':
      return '#d3458b';
    case 'gray':
      return '#8b8f98';
    case 'aurora':
      return '#5cc8a0';
    default:
      return '#8b8f98';
  }
}

/**
 * 从系统相册选一张图，压成 160px 长边的 JPEG data url（对齐 RN `avatarPhoto`）。
 * 用户取消返回 `''`；过大或失败抛错，由调用方转成可见文案。
 */
export async function pickAvatarImage(): Promise<string> {
  const options = new photoAccessHelper.PhotoSelectOptions();
  options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
  options.maxSelectNumber = 1;
  const picker = new photoAccessHelper.PhotoViewPicker();
  let picked: photoAccessHelper.PhotoSelectResult;
  try {
    picked = await picker.select(options);
  } catch (error) {
    return '';
  }
  if (picked.photoUris.length === 0) {
    return '';
  }
  const source = image.createImageSource(picked.photoUris[0]);
  const info = await source.getImageInfo();
  const longest = info.size.width > info.size.height ? info.size.width : info.size.height;
  const scale = longest > 160 ? 160 / longest : 1;
  const decoding: image.DecodingOptions = {
    desiredSize: {
      width: Math.max(1, Math.round(info.size.width * scale)),
      height: Math.max(1, Math.round(info.size.height * scale))
    }
  };
  const pixelMap = await source.createPixelMap(decoding);
  const packer = image.createImagePacker();
  const packOption: image.PackingOption = { format: 'image/jpeg', quality: 80 };
  let buffer: ArrayBuffer = new ArrayBuffer(0);
  try {
    buffer = await packer.packToData(pixelMap, packOption);
  } catch (error) {
    pixelMap.release();
    packer.release();
    source.release();
    return '';
  }
  const base64 = new util.Base64Helper().encodeToStringSync(new Uint8Array(buffer));
  pixelMap.release();
  packer.release();
  source.release();
  const dataUrl = 'data:image/jpeg;base64,' + base64;
  if (dataUrl.length > 160000) {
    throw new Error('图片太大，请换一张更小的');
  }
  return dataUrl;
}

@ComponentV2
export struct BotEditPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local botId: string = '';
  @Local errorText: string = '';
  @Local photoError: string = '';
  @Local busy: boolean = false;
  @Local modelOpen: boolean = false;
  @Local avatarImage: string = '';
  /** 形状 / 颜色格子的实测边长（vp）。 */
  @Local shapeCell: number = 0;
  @Local colorCell: number = 0;

  private avatarRef: string = '';

  @Monitor('store.team')
  onTeamChanged(): void {
    this.syncAvatar();
  }

  private colors(): Palette {
    return this.app.colors();
  }

  private botOrUndefined(): Bot | undefined {
    const team = this.store.team;
    if (team === undefined) {
      return undefined;
    }
    for (let i = 0; i < team.bots.length; i += 1) {
      if (team.bots[i].id === this.botId) {
        return team.bots[i];
      }
    }
    return undefined;
  }

  private botOrEmpty(): Bot {
    const bot = this.botOrUndefined();
    return bot === undefined ? new Bot() : bot;
  }

  private isMain(bot: Bot): boolean {
    if (bot.main === true) {
      return true;
    }
    const team = this.store.team;
    if (team === undefined || team.mainBotIds === undefined) {
      return false;
    }
    return team.mainBotIds.indexOf(bot.id) >= 0;
  }

  private shapeOf(bot: Bot): string {
    if (bot.avatar !== undefined && bot.avatar.shape !== undefined && bot.avatar.shape.length > 0) {
      return bot.avatar.shape;
    }
    return '';
  }

  private colorOf(bot: Bot): string {
    return bot.color !== undefined ? bot.color : '';
  }

  private syncAvatar(): void {
    const bot = this.botOrUndefined();
    if (bot === undefined || bot.avatar === undefined) {
      this.avatarImage = '';
      return;
    }
    const data = bot.avatar.image;
    if (data !== undefined && data.length > 0) {
      this.avatarImage = data;
      return;
    }
    const ref = bot.avatar.imageRef !== undefined ? bot.avatar.imageRef : '';
    if (ref.length === 0 || ref === this.avatarRef) {
      return;
    }
    this.avatarRef = ref;
    this.store.fetchAvatar(bot.id, false, ref).then((loaded: string | undefined) => {
      if (loaded !== undefined && loaded.length > 0) {
        this.avatarImage = loaded;
      }
    }).catch(() => undefined);
  }

  private async runWrite(work: () => Promise<void>): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      await work();
      this.errorText = '';
    } catch (err) {
      const code = err instanceof ApiError ? (err as ApiError).code : '';
      if (code === 'unlock/canceled') {
        return;
      }
      const message = err instanceof Error ? (err as Error).message : '';
      this.errorText = message.length > 0 ? message : (code.length > 0 ? code : '保存失败，请稍后再试');
    } finally {
      this.busy = false;
    }
  }

  // ------------------------------------------------------------ 写操作

  private saveName(next: string): void {
    if (next.length === 0) {
      return;
    }
    this.patchBot({ name: next });
  }

  private saveRole(next: string): void {
    this.patchBot({ role: next });
  }

  private saveInstructions(next: string): void {
    this.patchBot({ instructions: next });
  }

  private saveColor(next: string): void {
    this.patchBot({ color: next });
  }

  private saveShape(next: string): void {
    const bot = this.botOrUndefined();
    if (bot === undefined) {
      return;
    }
    const image = bot.avatar !== undefined && bot.avatar.image !== undefined ? bot.avatar.image : '';
    this.patchBot({ avatar: this.avatarPatch(next, image) });
  }

  private removePhoto(): void {
    const bot = this.botOrUndefined();
    if (bot === undefined) {
      return;
    }
    this.patchBot({ avatar: this.avatarPatch(this.shapeOf(bot), '') });
  }

  private patchBot(patch: BotPatch): void {
    const bot = this.botOrUndefined();
    if (bot === undefined) {
      return;
    }
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.updateBot(bot.id, patch);
    });
  }

  private avatarPatch(shape: string, image: string): AvatarPatch {
    const patch = new AvatarPatch();
    if (shape.length > 0) {
      patch.shape = shape;
    }
    if (image.length > 0) {
      patch.image = image;
    }
    return patch;
  }

  private async uploadPhoto(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.photoError = '';
    let picked = '';
    try {
      picked = await pickAvatarImage();
    } catch (err) {
      const message = err instanceof Error ? (err as Error).message : '';
      this.photoError = message.length > 0 ? message : '选择图片失败';
      return;
    }
    if (picked.length === 0) {
      return;
    }
    const bot = this.botOrUndefined();
    if (bot === undefined) {
      return;
    }
    this.patchBot({ avatar: this.avatarPatch(this.shapeOf(bot), picked) });
  }

  private pickModel(ref: string): void {
    const bot = this.botOrUndefined();
    this.modelOpen = false;
    if (bot === undefined || ref === bot.model) {
      return;
    }
    this.patchBot({ model: ref });
  }

  /**
   * 私聊开关（RN `manage.tsx:459` 的 `save({ private: next })`）。
   * `isPrivate` **始终**赋布尔值：`undefined` 会被 `applyBotPatch` 当成「不改」。
   */
  private togglePrivate(next: boolean): void {
    const bot = this.botOrUndefined();
    if (bot === undefined || bot.isPrivate === next) {
      return;
    }
    this.patchBot({ isPrivate: next });
  }

  private toggleMain(next: boolean): void {
    const bot = this.botOrUndefined();
    if (bot === undefined) {
      return;
    }
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.setMain(bot.id, next);
    });
  }

  private toggleCapability(bot: Bot, name: string, next: boolean): void {
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.botCapability(bot.id, name, next);
    });
  }

  private duplicate(bot: Bot): void {
    this.runWrite(async (): Promise<void> => {
      const copy = await this.store.mgmt.duplicateBot(bot.id);
      const param = new ChatRouteParam();
      param.kind = 'bot';
      param.id = copy.id;
      param.name = copy.name;
      this.nav.pushPathByName('Chat', param);
    });
  }

  private deleteBot(bot: Bot): void {
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.deleteBot(bot.id);
      this.nav.pop();
    });
  }

  private modelLine(bot: Bot): string {
    const ref = bot.model.length > 0 ? bot.model : bot.appliedModel;
    if (ref.length === 0) {
      return '未选择模型';
    }
    const team = this.store.team;
    if (team !== undefined && team.models !== undefined) {
      for (let i = 0; i < team.models.length; i += 1) {
        if (team.models[i].ref === ref) {
          return team.models[i].name;
        }
      }
    }
    const cut = ref.indexOf('/');
    return cut >= 0 ? ref.substring(cut + 1) : ref;
  }

  private models(): ModelRef[] {
    const team = this.store.team;
    if (team === undefined || team.models === undefined) {
      return [];
    }
    const list: ModelRef[] = [];
    for (let i = 0; i < team.models.length; i += 1) {
      list.push(team.models[i]);
    }
    return list;
  }

  private capabilityItems(): CapabilityItem[] {
    const team = this.store.team;
    if (team === undefined || team.capabilities === undefined) {
      return [];
    }
    const list: CapabilityItem[] = [];
    for (let i = 0; i < team.capabilities.length; i += 1) {
      list.push(team.capabilities[i]);
    }
    list.sort((a: CapabilityItem, b: CapabilityItem) => {
      const packA = a.kind === 'pack' ? 1 : 0;
      const packB = b.kind === 'pack' ? 1 : 0;
      if (packA !== packB) {
        return packB - packA;
      }
      return a.name.localeCompare(b.name);
    });
    return list;
  }

  // ------------------------------------------------------------ 视图

  @Builder
  shapeGrid(bot: Bot) {
    // `PickGrid columns={5}`：等宽方格、格内画角色本身（`size * 0.72`）。
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
      ForEach(SHAPES, (id: string) => {
        Stack() {
          if (this.shapeCell > 0) {
            CharacterMark({
              shape: id,
              color: this.colorOf(bot),
              markSize: this.shapeCell * 0.72,
              dark: this.app.isDark()
            })
          }
        }
        .width(this.shapeCell)
        .height(this.shapeCell)
        .alignContent(Alignment.Center)
        .backgroundColor(this.colors().card)
        .borderRadius(Radius.sm)
        .border({
          width: this.shapeOf(bot) === id ? 2 : 1,
          color: this.shapeOf(bot) === id ? this.colors().accent : this.colors().line,
          radius: Radius.sm
        })
        .margin({ right: PICK_GAP, bottom: PICK_GAP })
        .accessibilityText('角色形状 ' + shapeLabel(id))
        .onClick(() => {
          this.saveShape(id);
        })
      }, (id: string) => 'shape:' + id)
    }
    .width('100%')
    .padding({ left: Space.md, right: Space.md, top: Space.sm })
    .onAreaChange((oldArea: Area, newArea: Area) => {
      const box = Number.parseFloat(newArea.width.toString());
      if (Number.isNaN(box) || box <= 0) {
        return;
      }
      const cell = Math.floor((box - 24 - PICK_GAP * 5) / 5);
      if (cell > 0 && cell !== this.shapeCell) {
        this.shapeCell = cell;
      }
    })
  }

  @Builder
  colorGrid(bot: Bot) {
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
      ForEach(COLORS, (id: string) => {
        Stack() {
          Column()
            .width(this.colorCell * 0.52)
            .height(this.colorCell * 0.52)
            .borderRadius(this.colorCell * 0.52)
            .backgroundColor(colorPaint(id))
        }
        .width(this.colorCell)
        .height(this.colorCell)
        .alignContent(Alignment.Center)
        .backgroundColor(this.colorOf(bot) === id ? this.colors().hover : Color.Transparent)
        .borderRadius(Radius.sm)
        .border({
          width: this.colorOf(bot) === id ? 2 : 1,
          color: this.colorOf(bot) === id ? this.colors().accent : this.colors().line,
          radius: Radius.sm
        })
        .margin({ right: PICK_GAP, bottom: PICK_GAP })
        .accessibilityText('角色颜色 ' + colorLabel(id))
        .onClick(() => {
          this.saveColor(id);
        })
      }, (id: string) => 'color:' + id)
    }
    .width('100%')
    .padding({ left: Space.md, right: Space.md, top: Space.sm })
    .onAreaChange((oldArea: Area, newArea: Area) => {
      const box = Number.parseFloat(newArea.width.toString());
      if (Number.isNaN(box) || box <= 0) {
        return;
      }
      const cell = Math.floor((box - 24 - PICK_GAP * 6) / 6);
      if (cell > 0 && cell !== this.colorCell) {
        this.colorCell = cell;
      }
    })
  }

  @Builder
  profileSection(bot: Bot) {
    MgmtSectionTitle({ app: this.app, label: '资料' })
    MgmtCard() {
      Column() {
        MgmtField({ app: this.app, label: '名称', value: bot.name, placeholder: '小博', onSave: (next: string) => {
          this.saveName(next);
        } })
        MgmtDivider({ app: this.app })
        MgmtField({ app: this.app, label: '角色标签', value: bot.role !== undefined ? bot.role : '',
          placeholder: '研究、行政…', onSave: (next: string) => {
            this.saveRole(next);
          } })
      }
      .width('100%')
    }
  }

  @Builder
  photoSection(bot: Bot) {
    MgmtSectionTitle({ app: this.app, label: '照片' })
    MgmtCard() {
      Column() {
        MgmtRow({ app: this.app, label: '上传照片', showChevron: true, onTap: () => {
          this.uploadPhoto();
        } })
        if (bot.avatar !== undefined && bot.avatar.image !== undefined && bot.avatar.image.length > 0) {
          MgmtDivider({ app: this.app })
          MgmtRow({ app: this.app, label: '移除照片', showChevron: true, onTap: () => {
            this.removePhoto();
          } })
        }
        if (this.photoError.length > 0) {
          Text(this.photoError)
            .fontSize(FontSize.caption)
            .fontColor(this.colors().danger)
            .width('100%')
            .padding({ left: Space.lg, right: Space.lg, bottom: Space.sm })
        }
      }
      .width('100%')
    }
  }

  @Builder
  modelSection(bot: Bot) {
    MgmtSectionTitle({ app: this.app, label: '模型' })
    MgmtCard() {
      Column() {
        MgmtRow({ app: this.app, label: '模型', value: this.modelLine(bot), showChevron: true, onTap: () => {
          this.modelOpen = !this.modelOpen;
        } })
        if (this.modelOpen) {
          ForEach(this.models(), (model: ModelRef) => {
            Column() {
              MgmtDivider({ app: this.app })
              Row() {
                Text(model.name)
                  .fontSize(FontSize.body)
                  .fontColor(this.colors().ink)
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(model.ref === bot.model ? '当前' : '')
                  .fontSize(FontSize.caption)
                  .fontColor(this.colors().accent)
              }
              .width('100%')
              .constraintSize({ minHeight: 44 })
              .padding({ left: Space.lg, right: Space.lg })
              .onClick(() => {
                this.pickModel(model.ref);
              })
            }
            .width('100%')
          }, (model: ModelRef) => 'edit-model:' + model.ref)
        }
      }
      .width('100%')
    }
  }

  @Builder
  capabilitySection(bot: Bot) {
    MgmtSectionTitle({ app: this.app, label: '能力' })
    MgmtCard() {
      Column() {
        ForEach(this.capabilityItems(), (item: CapabilityItem, index: number) => {
          Column() {
            if (index > 0) {
              MgmtDivider({ app: this.app })
            }
            MgmtSwitchRow({ app: this.app, label: item.name, on: bot.capabilities.indexOf(item.name) >= 0,
              onChange: (next: boolean) => {
                this.toggleCapability(bot, item.name, next);
              } })
          }
          .width('100%')
        }, (item: CapabilityItem) => 'edit-cap:' + item.name)
      }
      .width('100%')
    }
  }

  @Builder
  body(bot: Bot) {
    Column() {
      Column() {
        AvatarView({ palette: this.colors(), name: bot.name, image: this.avatarImage,
          avatarSize: 56, tint: this.colorOf(bot),
          shape: lookShape(bot.id, this.shapeOf(bot)),
          color: lookColor(bot.id, this.colorOf(bot)),
          dark: this.app.isDark() })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({ top: Space.md })

      if (this.errorText.length > 0) {
        Text(this.errorText)
          .fontSize(FontSize.caption)
          .fontColor(this.colors().danger)
          .width('100%')
          .margin({ top: Space.sm })
      }

      this.profileSection(bot)

      MgmtSectionTitle({ app: this.app, label: '角色形状' })
      MgmtCard() {
        this.shapeGrid(bot)
      }

      MgmtSectionTitle({ app: this.app, label: '角色颜色' })
      MgmtCard() {
        this.colorGrid(bot)
      }

      this.photoSection(bot)
      this.modelSection(bot)

      MgmtSectionTitle({ app: this.app, label: '指令' })
      MgmtCard() {
        MgmtField({ app: this.app, label: '这个成员负责什么', value: bot.instructions, multiline: true,
          placeholder: '说明它负责的事、边界与偏好…', onSave: (next: string) => {
            this.saveInstructions(next);
          } })
      }

      MgmtSectionTitle({ app: this.app, label: '隐私' })
      MgmtCard() {
        MgmtSwitchRow({ app: this.app, label: '私聊', on: bot.isPrivate,
          hint: '其他成员看不到它的目录、记忆和对话；它分享给别人的内容需要你批准',
          onChange: (next: boolean) => {
            this.togglePrivate(next);
          } })
      }

      if (!bot.isPrivate) {
        MgmtSectionTitle({ app: this.app, label: '主成员' })
        MgmtCard() {
          MgmtSwitchRow({ app: this.app, label: '主成员', on: this.isMain(bot),
            hint: '可以创建与修改成员，并主持每个群聊', onChange: (next: boolean) => {
              this.toggleMain(next);
            } })
        }
      }

      if (this.capabilityItems().length > 0) {
        this.capabilitySection(bot)
      }

      MgmtSectionTitle({ app: this.app, label: '成员' })
      MgmtCard() {
        Column() {
          if (!bot.isPrivate) {
            MgmtRow({ app: this.app, label: '复制成员', hint: '同样的职责与模型，记忆是全新的',
              showChevron: true, onTap: () => {
                this.duplicate(bot);
              } })
            MgmtDivider({ app: this.app })
          }
          MgmtDangerRow({ app: this.app, label: '删除成员', busy: this.busy, onConfirm: () => {
            this.deleteBot(bot);
          } })
        }
        .width('100%')
      }

      Column().height(40)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({ app: this.app, title: '成员设置', onBack: () => {
          this.nav.pop();
        } })
        if (this.botOrUndefined() === undefined) {
          Column() {
            Text(this.botId.length === 0 ? '没有指定成员' : '找不到这个成员，可能已被删除')
              .fontSize(FontSize.body)
              .fontColor(this.colors().ink2)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Scroll() {
            Column() {
              this.body(this.botOrEmpty())
            }
            .width('100%')
            .padding({ left: Space.lg, right: Space.lg })
          }
          .layoutWeight(1)
          .width('100%')
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.colors().bg)
    }
    .title('成员设置')
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
      const raw: Object | undefined = context.pathInfo.param as Object | undefined;
      if (raw !== undefined && raw !== null) {
        const record = raw as Record<string, Object>;
        const id = record['botId'];
        if (typeof id === 'string') {
          this.botId = id as string;
        }
      }
      this.syncAvatar();
    })
  }
}

@Builder
export function BotEditBuilder(name: string, param: Object) {
  BotEditPage()
}
