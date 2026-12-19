// 群设置页 —— RN `mobile/src/screens/manage.tsx:639-726` 的 `GroupSettings` 重写。
//
// 结构：群头像 · 资料（名称/公告）· 谁会回答（管理员主导/所有人）· 群工作目录 · 成员增删与设管理员 ·
// 危险操作（删除群）。所有写操作走 `update-room` / `delete-room`（`store.mgmt.*`）。
//
// 群头像：`RoomPatch.avatar` 只认 `image`（`roster.js:23-26` 的 `cleanRoomAvatar` 只取这一键，
// 且 `avatar.js:107` 要求是 `data:` URL）。上传发 `{image: dataUrl}`；**移除发 `null`**
// （`roster.js:1422` 的 `if (avatar === null) delete room.avatar`）。
// 注意：`{image: ''}` / `{}` 不是清除，会被 `cleanAvatarImage` 判成 `AvatarValidationError` 抛错，
// 所以移除**只能**整对象发 `null`。
//
// 取消管理员：`RoomPatch.admin = null`。电脑端 `roster.js:1338` 在
// `admin === null && byAdmin` 时抛「Hand the admin role to another member…」，
// 这条错误必须原样上屏（`runWrite` 直接展示 `err.message`，不吞不改写）。
//
// 与 RN 的已知差异（详见 docs/migration/06-batch2-bots.md）：
//   1. 群通知策略在本机 state 里没有对应块（`TeamState` 无 room 通知字段），未做。

import { AppState } from '../../common/AppState';
import { TeamStore } from '../../data/TeamStore';
import { ApiError } from '../../data/api/Rpc';
import { AvatarPatch } from '../../data/api/MgmtApi';
import { Bot, Room } from '../../data/Models';
import { FontSize, Palette, Radius, Space } from '../../common/Theme';
import { AvatarView, storedShape, storedColor } from '../../view/Avatar';
import { RoomAvatarView, RoomMember, membersOfRoom } from '../../view/RoomAvatar';
import { lookColor, lookShape } from '../../common/Characters';
import {
  MgmtCard, MgmtDangerRow, MgmtDivider, MgmtField, MgmtHeader, MgmtRow, MgmtSectionTitle, MgmtSegmented, SegOption
} from '../../view/MgmtUI';
import { FolderRouteParam } from './BotDetailsPage';
import { pickAvatarImage } from './BotEditPage';

const MODE_OPTIONS: SegOption[] = [
  new SegOption('admin', '管理员主导'),
  new SegOption('everyone', '所有人')
];

@ComponentV2
export struct GroupSettingsPage {
  @Param app: AppState = AppState.instance;
  @Param store: TeamStore = TeamStore.instance;
  @Local nav: NavPathStack = new NavPathStack();
  @Param param: Object = new Object();

  @Local roomId: string = '';
  @Local errorText: string = '';
  @Local busy: boolean = false;
  @Local modeDraft: string = '';
  @Local avatarImage: string = '';
  @Local photoError: string = '';

  private avatarRef: string = '';

  @Monitor('store.team')
  onTeamChanged(): void {
    const room = this.roomOrUndefined();
    if (room !== undefined && this.modeDraft.length > 0 && room.mode === this.modeDraft) {
      this.modeDraft = '';
    }
    this.syncAvatar();
  }

  private colors(): Palette {
    return this.app.colors();
  }

  /** 主机只读态（`hello.readOnly`）：透传 disabled 到全部权限项与危险确认。 */
  private isReadOnly(): boolean {
    return this.store.hello !== undefined && this.store.hello.readOnly;
  }

  private roomOrUndefined(): Room | undefined {
    const team = this.store.team;
    if (team === undefined || team.rooms === undefined) {
      return undefined;
    }
    for (let i = 0; i < team.rooms.length; i += 1) {
      if (team.rooms[i].id === this.roomId) {
        return team.rooms[i];
      }
    }
    return undefined;
  }

  private roomOrEmpty(): Room {
    const room = this.roomOrUndefined();
    return room === undefined ? new Room() : room;
  }

  private bots(): Bot[] {
    const team = this.store.team;
    if (team === undefined) {
      return [];
    }
    return team.bots;
  }

  private canSetAvatar(): boolean {
    const hello = this.store.hello;
    if (hello === undefined) {
      return false;
    }
    return hello.capabilities.indexOf('room-avatars') >= 0;
  }

  private memberIds(room: Room): string[] {
    return room.members !== undefined ? room.members : [];
  }

  /** 群头像：先吃 state 里的 `image`，没有再看 `imageRef` 拉一次（同 `GroupDetailsPage`）。 */
  private syncAvatar(): void {
    const room = this.roomOrUndefined();
    if (room === undefined || room.avatar === undefined) {
      this.avatarImage = '';
      return;
    }
    const data = room.avatar.image;
    if (data !== undefined && data.length > 0) {
      this.avatarImage = data;
      return;
    }
    const ref = room.avatar.imageRef !== undefined ? room.avatar.imageRef : '';
    if (ref.length === 0 || ref === this.avatarRef) {
      return;
    }
    this.avatarRef = ref;
    this.store.fetchAvatar(room.id, true, ref).then((loaded: string | undefined) => {
      if (loaded !== undefined && loaded.length > 0) {
        this.avatarImage = loaded;
      }
    }).catch(() => undefined);
  }

  private isMember(room: Room, id: string): boolean {
    return this.memberIds(room).indexOf(id) >= 0;
  }

  /** 是否有头像可移除（RN `manage.tsx:675`：`room.avatar?.image || room.avatar?.imageRef`）。 */
  private hasAvatar(room: Room): boolean {
    if (room.avatar === undefined) {
      return false;
    }
    const image = room.avatar.image !== undefined ? room.avatar.image : '';
    if (image.length > 0) {
      return true;
    }
    const ref = room.avatar.imageRef !== undefined ? room.avatar.imageRef : '';
    return ref.length > 0;
  }

  private currentMode(room: Room): string {
    if (this.modeDraft.length > 0) {
      return this.modeDraft;
    }
    let hasAdmin = false;
    const bots = this.bots();
    for (let i = 0; i < bots.length; i += 1) {
      if (bots[i].id === room.admin) {
        hasAdmin = true;
        break;
      }
    }
    if (!hasAdmin) {
      return 'everyone';
    }
    return room.mode.length > 0 ? room.mode : 'admin';
  }

  private async runWrite(work: () => Promise<void>): Promise<void> {
    if (this.busy || this.isReadOnly()) {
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
    const room = this.roomOrUndefined();
    if (room === undefined) {
      return;
    }
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.updateRoom(room.id, { name: next });
    });
  }

  private saveNotice(next: string): void {
    const room = this.roomOrUndefined();
    if (room === undefined) {
      return;
    }
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.updateRoom(room.id, { notice: next });
    });
  }

  private pickMode(id: string): void {
    const room = this.roomOrUndefined();
    if (room === undefined) {
      return;
    }
    this.modeDraft = id;
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.updateRoom(room.id, { mode: id });
    });
  }

  private toggleMember(bot: Bot): void {
    const room = this.roomOrUndefined();
    if (room === undefined) {
      return;
    }
    const current = this.memberIds(room);
    const next: string[] = [];
    let present = false;
    for (let i = 0; i < current.length; i += 1) {
      if (current[i] === bot.id) {
        present = true;
      } else {
        next.push(current[i]);
      }
    }
    if (!present) {
      next.push(bot.id);
    }
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.updateRoom(room.id, { members: next });
    });
  }

  private makeAdmin(bot: Bot): void {
    const room = this.roomOrUndefined();
    if (room === undefined) {
      return;
    }
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.updateRoom(room.id, { admin: bot.id });
    });
  }

  /**
   * 取消管理员（RN `manage.tsx:703` 的 `update({ admin: null })`）。
   * 「群不能没有管理员」由电脑端拦（`roster.js:1338`）；**不能**预检、也不能改写这条错误，
   * 用户点「管理员」标签就该看到电脑端原话。
   */
  private clearAdmin(bot: Bot): void {
    const room = this.roomOrUndefined();
    if (room === undefined || room.admin !== bot.id) {
      return;
    }
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.updateRoom(room.id, { admin: null });
    });
  }

  /** 上传群头像（RN `manage.tsx:650-659` 的 `upload()`）。取消选择 = 什么都不做。 */
  private async uploadAvatar(): Promise<void> {
    if (this.busy || this.isReadOnly() || !this.canSetAvatar()) {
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
    const room = this.roomOrUndefined();
    if (room === undefined) {
      return;
    }
    const patch = new AvatarPatch();
    patch.image = picked;
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.updateRoom(room.id, { avatar: patch });
    });
  }

  /**
   * 移除群头像（RN `manage.tsx:675` 的 `update({ avatar: null })`）。
   * **必须发整对象 `null`**：`{image: ''}` 会被 `avatar.js:107` 拒成 ValidationError。
   */
  private removeAvatar(room: Room): void {
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.updateRoom(room.id, { avatar: null });
    });
  }

  private deleteRoom(room: Room): void {
    this.runWrite(async (): Promise<void> => {
      await this.store.mgmt.deleteRoom(room.id);
      this.nav.pop();
    });
  }

  private openFolder(room: Room): void {
    const target = new FolderRouteParam();
    target.current = room.workDir;
    target.mode = 'pick';
    target.onPick = 'room';
    target.roomId = room.id;
    this.nav.pushPathByName('Folder', target);
  }

  // ------------------------------------------------------------ 视图

  /** 群成员角色（拼座头像的来源）。 */
  private roomMembers(room: Room): RoomMember[] {
    const team = this.store.team;
    return team === undefined ? [] : membersOfRoom(room, team.bots);
  }

  @Builder
  avatarBlock(room: Room) {
    Column() {
      Column() {
        RoomAvatarView({
          members: this.roomMembers(room),
          image: this.avatarImage,
          avatarSize: 72,
          dark: this.app.isDark(),
          ring: this.colors().bg
        })
      }
      .opacity(this.canSetAvatar() && !this.isReadOnly() ? 1 : 0.45)
      .onClick(() => {
        if (this.canSetAvatar() && !this.isReadOnly()) {
          this.uploadAvatar();
        }
      })
      if (!this.canSetAvatar()) {
        Text('电脑端未开启群头像能力，头像暂不可改')
          .fontSize(FontSize.caption)
          .fontColor(this.colors().ink2)
          .margin({ top: Space.xs })
      } else {
        Text('点头像换一张（也能在资料里改）')
          .fontSize(FontSize.caption)
          .fontColor(this.colors().ink2)
          .margin({ top: Space.xs })
      }
      if (this.photoError.length > 0) {
        Text(this.photoError)
          .fontSize(FontSize.caption)
          .fontColor(this.colors().danger)
          .margin({ top: Space.xs })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ top: Space.md, bottom: Space.sm })
  }

  @Builder
  profileSection(room: Room) {
    MgmtSectionTitle({ app: this.app, label: '资料' })
    MgmtCard() {
      Column() {
        MgmtField({ app: this.app, label: '名称', value: room.named === true ? room.name : '',
          placeholder: '默认按成员名命名', onSave: (next: string) => {
            this.saveName(next);
          } })
        if (this.canSetAvatar()) {
          MgmtDivider({ app: this.app })
          MgmtRow({ app: this.app, label: '上传群头像', showChevron: true, disabled: this.isReadOnly(),
            onTap: () => {
              this.uploadAvatar();
            } })
          if (this.hasAvatar(room)) {
            MgmtDivider({ app: this.app })
            MgmtRow({ app: this.app, label: '移除群头像', showChevron: true, disabled: this.isReadOnly(),
              onTap: () => {
                this.removeAvatar(room);
              } })
          }
        }
        MgmtDivider({ app: this.app })
        MgmtField({ app: this.app, label: '群公告', value: room.notice, multiline: true,
          placeholder: '每个成员开口前都会读到的共享说明…', onSave: (next: string) => {
            this.saveNotice(next);
          } })
      }
      .width('100%')
    }
  }

  @Builder
  answerSection(room: Room) {
    MgmtSectionTitle({ app: this.app, label: '谁会回答' })
    MgmtCard() {
      MgmtSegmented({ app: this.app, options: MODE_OPTIONS, value: this.currentMode(room),
        disabled: this.isReadOnly(),
        onPick: (id: string) => {
          this.pickMode(id);
        } })
    }
  }

  @Builder
  folderSection(room: Room) {
    MgmtSectionTitle({ app: this.app, label: '工作目录' })
    MgmtCard() {
      MgmtRow({ app: this.app, label: '工作目录',
        value: room.workDir.length > 0 ? room.workDir : '每个成员各自的目录', showChevron: true,
        disabled: this.isReadOnly(), onTap: () => {
          this.openFolder(room);
        } })
    }
  }

  @Builder
  memberSection(room: Room) {
    MgmtSectionTitle({ app: this.app, label: '成员 · ' + String(this.memberIds(room).length) })
    MgmtCard() {
      Column() {
        ForEach(this.bots(), (bot: Bot, index: number) => {
          Column() {
            if (index > 0) {
              MgmtDivider({ app: this.app })
            }
            Row({ space: Space.sm }) {
              Row({ space: Space.sm }) {
                AvatarView({ palette: this.colors(), name: bot.name, image: '',
                  avatarSize: 32, tint: bot.color !== undefined ? bot.color : '',
                  shape: lookShape(bot.id, storedShape(bot.avatar)),
                  color: lookColor(bot.id, storedColor(bot.color)),
                  dark: this.app.isDark() })
                Text(bot.name)
                  .fontSize(FontSize.body)
                  .fontColor(this.colors().ink)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
              }
              .layoutWeight(1)
              .onClick(() => {
                this.toggleMember(bot);
              })

              if (room.admin === bot.id) {
                Text('管理员')
                  .fontSize(11)
                  .fontColor(this.colors().accent)
                  .backgroundColor(this.colors().hover)
                  .borderRadius(Radius.sm)
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .onClick(() => {
                    this.clearAdmin(bot);
                  })
              } else if (this.isMember(room, bot.id)) {
                Text('设为管理员')
                  .fontSize(FontSize.caption)
                  .fontColor(this.colors().ink2)
                  .padding({ left: 6, right: 6, top: 4, bottom: 4 })
                  .onClick(() => {
                    this.makeAdmin(bot);
                  })
              }

              Column() {
                if (this.isMember(room, bot.id)) {
                  Text('✓')
                    .fontSize(14)
                    .fontColor(this.colors().card)
                }
              }
              .width(22)
              .height(22)
              .borderRadius(6)
              .border({ width: 1, color: this.isMember(room, bot.id) ? this.colors().accent : this.colors().line })
              .backgroundColor(this.isMember(room, bot.id) ? this.colors().accent : '#00000000')
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
              .onClick(() => {
                this.toggleMember(bot);
              })
            }
            .width('100%')
            .constraintSize({ minHeight: 52 })
            .padding({ left: Space.lg, right: Space.lg, top: Space.xs, bottom: Space.xs })
            .opacity(this.isReadOnly() ? 0.45 : 1)
          }
          .width('100%')
        }, (bot: Bot) => 'gs-member:' + bot.id)
      }
      .width('100%')
    }
  }

  @Builder
  body(room: Room) {
    Column() {
      this.avatarBlock(room)
      if (this.errorText.length > 0) {
        Text(this.errorText)
          .fontSize(FontSize.caption)
          .fontColor(this.colors().danger)
          .width('100%')
          .margin({ top: Space.sm })
      }
      this.profileSection(room)
      this.answerSection(room)
      this.folderSection(room)
      this.memberSection(room)

      MgmtSectionTitle({ app: this.app, label: '危险操作' })
      MgmtCard() {
        MgmtDangerRow({ app: this.app, label: '删除群', busy: this.busy,
          disabled: this.isReadOnly(),
          guard: (): boolean => this.isReadOnly(),
          onConfirm: () => {
            this.deleteRoom(room);
          } })
      }
      Column().height(40)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    NavDestination() {
      Column() {
        MgmtHeader({ app: this.app, title: '群设置', onBack: () => {
          this.nav.pop();
        } })
        if (this.roomOrUndefined() === undefined) {
          Column() {
            Text(this.roomId.length === 0 ? '没有指定群' : '找不到这个群，可能已被删除')
              .fontSize(FontSize.body)
              .fontColor(this.colors().ink2)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Scroll() {
            Column() {
              this.body(this.roomOrEmpty())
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
    .title('群设置')
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
    .onReady((context: NavDestinationContext) => {
      this.nav = context.pathStack;
      const raw: Object | undefined = context.pathInfo.param as Object | undefined;
      if (raw !== undefined && raw !== null) {
        const record = raw as Record<string, Object>;
        const id = record['roomId'];
        if (typeof id === 'string') {
          this.roomId = id as string;
        }
      }
      this.syncAvatar();
    })
  }
}

@Builder
export function GroupSettingsBuilder(name: string, param: Object) {
  GroupSettingsPage()
}
