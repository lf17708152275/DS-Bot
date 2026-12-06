import { CharacterMark } from './CharacterMark';
import { lookColor, lookShape } from '../common/Characters';
import { Bot, Room } from '../data/Models';
import { storedColor, storedShape } from './Avatar';

/**
 * 群头像 —— 对应 RN `ui/marks.tsx` 的 `RoomAvatar`。
 *
 * 一个群把成员的角色按「座位」拼在一起（桌面端 `mark.js` 的 `clusterSeats`）：
 * 1 人整幅；2 人右上叠小一号；3 人品字；4 人四宫格；超过 4 人第四格显示 `+n`。
 * 座位之间留缝的做法照抄 RN —— 用背景色圆环垫底，鸿蒙同样没有 CSS mask。
 *
 * 尺寸 ≤ 32 且成员多于 1 时，拼座会糊成一团，改成横向重叠三张（`bt-stack`）。
 */

export class RoomMember {
  id: string = '';
  shape: string = '';
  color: string = '';

  constructor(id: string, shape: string, color: string) {
    this.id = id;
    this.shape = shape;
    this.color = color;
  }
}

class Seat {
  x: number = 0;
  y: number = 0;
  size: number = 0;
}

function clusterSeats(count: number, frame: number): Seat[] {
  const seats: Seat[] = [];
  if (count <= 1) {
    const one = new Seat();
    one.size = frame;
    seats.push(one);
    return seats;
  }
  if (count === 2) {
    const a = new Seat();
    a.size = frame * 2 / 3;
    seats.push(a);
    const b = new Seat();
    b.x = frame / 3;
    b.y = frame / 3;
    b.size = frame * 2 / 3;
    seats.push(b);
    return seats;
  }
  if (count === 3) {
    const size = frame * 5 / 9;
    const rest = frame - size;
    const top = new Seat();
    top.x = rest / 2;
    top.size = size;
    seats.push(top);
    const left = new Seat();
    left.y = rest;
    left.size = size;
    seats.push(left);
    const right = new Seat();
    right.x = rest;
    right.y = rest;
    right.size = size;
    seats.push(right);
    return seats;
  }
  const half = frame / 2;
  const corners: number[][] = [[0, 0], [half, 0], [0, half], [half, half]];
  for (let i = 0; i < corners.length; i += 1) {
    const seat = new Seat();
    seat.x = corners[i][0];
    seat.y = corners[i][1];
    seat.size = half;
    seats.push(seat);
  }
  return seats;
}

@ComponentV2
export struct RoomAvatarView {
  /** 群成员的角色（顺序同 `room.members`，已按 Bot 解析好）。 */
  @Param members: RoomMember[] = [];
  @Param image: string = '';
  @Param avatarSize: number = 44;
  @Param dark: boolean = false;
  /** 座位之间那道缝的颜色，取容器底色。 */
  @Param ring: string = '#FFFFFF';

  private hasImage(): boolean {
    return this.image.startsWith('data:') || this.image.startsWith('http');
  }

  /** 尺寸太小或只有一人时走「横向重叠」，与 RN 同判据。 */
  private stacked(): boolean {
    return this.avatarSize <= 32 && this.members.length > 1;
  }

  @Builder
  stackedRow() {
    Row() {
      ForEach(this.members.slice(0, 3), (member: RoomMember, index: number) => {
        CharacterMark({
          shape: member.shape,
          color: member.color,
          markSize: this.avatarSize,
          dark: this.dark
        })
          .margin({ left: index === 0 ? 0 : -this.avatarSize * 0.35 })
      }, (member: RoomMember, index: number) => 'stack:' + member.id + ':' + index)
      if (this.members.length > 3) {
        Text('+' + (this.members.length - 3))
          .fontSize(Math.max(9, this.avatarSize * 0.4))
          .fontColor('#888888')
          .margin({ left: -this.avatarSize * 0.14 })
      }
    }
    .height(this.avatarSize)
  }

  @Builder
  cluster() {
    Stack({ alignContent: Alignment.TopStart }) {
      ForEach(clusterSeats(Math.min(this.members.length, 4), this.avatarSize),
        (seat: Seat, index: number) => {
          if (this.members.length > 4 && index === 3) {
            Stack() {
              Text('+' + (this.members.length - 3))
                .fontSize(Math.max(8, seat.size * 0.36))
                .fontColor('#888888')
            }
            .width(seat.size)
            .height(seat.size)
            .borderRadius(seat.size / 2)
            .backgroundColor(this.ring)
            .alignContent(Alignment.Center)
            .position({ x: seat.x, y: seat.y })
          } else {
            Stack() {
              CharacterMark({
                shape: this.members[index].shape,
                color: this.members[index].color,
                markSize: seat.size,
                dark: this.dark
              })
            }
            .width(seat.size + this.avatarSize / 7)
            .height(seat.size + this.avatarSize / 7)
            .borderRadius((seat.size + this.avatarSize / 7) / 2)
            .backgroundColor(this.ring)
            .alignContent(Alignment.Center)
            .position({
              x: seat.x - this.avatarSize / 14,
              y: seat.y - this.avatarSize / 14
            })
          }
        }, (seat: Seat, index: number) => 'seat:' + index)
    }
    .width(this.avatarSize)
    .height(this.avatarSize)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.hasImage()) {
        Image(this.image)
          .width(this.avatarSize)
          .height(this.avatarSize)
          .borderRadius(this.avatarSize / 2)
          .objectFit(ImageFit.Cover)
      } else if (this.members.length === 0) {
        Column()
          .width(this.avatarSize)
          .height(this.avatarSize)
          .borderRadius(this.avatarSize / 2)
          .backgroundColor(this.ring)
      } else if (this.stacked()) {
        this.stackedRow()
      } else {
        this.cluster()
      }
    }
    .width(this.avatarSize)
    .height(this.avatarSize)
    .accessibilityLevel('no')
  }
}

/** 把 `room.members` 解析成可画的成员角色（找不到的 Bot 直接跳过，与 RN 一致）。 */
export function membersOfRoom(room: Room, bots: Bot[]): RoomMember[] {
  const out: RoomMember[] = [];
  const ids: string[] = room.members !== undefined ? room.members : [];
  for (let i = 0; i < ids.length; i += 1) {
    for (let j = 0; j < bots.length; j += 1) {
      if (bots[j].id === ids[i]) {
        out.push(new RoomMember(bots[j].id,
          lookShape(bots[j].id, storedShape(bots[j].avatar)),
          lookColor(bots[j].id, storedColor(bots[j].color))));
        break;
      }
    }
  }
  return out;
}
