// 核基线 3 个端点：`hello` / `state` / `avatar`。
// 通知类端点归 `NoticeApi.ets`（A 组），避免两个文件抢同一批端点。

import { AvatarAnswer, Hello, TeamState } from '../Models';
import { parseAvatarAnswer, parseHello, parseTeamState } from '../Parse';
import { ApiEnv, ApiError, callRead } from './Rpc';

/** `state` 的入参（`mobile/src/team/link.ts:227`）。 */
class StateParams {
  since: number = -1;
  avatars: string = 'ref';
  live: string | undefined = undefined;
  /** host 支持按模型目录 key 判定 unchanged；RN 暂未发，保留字段。 */
  models?: string;
}

class AvatarParams {
  botId?: string;
  roomId?: string;
}

export class TeamApi {
  private env: ApiEnv;

  constructor(env: ApiEnv) {
    this.env = env;
  }

  async hello(): Promise<Hello> {
    const raw = await callRead(this.env, 'hello', new Object());
    return parseHello(raw);
  }

  /**
   * 团队全量/增量。`since = -1` 表示要全量。
   * 回包没有 `revision` 视为坏包 → 抛 `ApiError('bot/invalid')`，由调用方丢弃该帧。
   */
  async state(since: number, live: string | undefined): Promise<TeamState> {
    const params = new StateParams();
    params.since = since;
    params.avatars = 'ref';
    params.live = live;
    const raw = await callRead(this.env, 'state', params);
    const state = parseTeamState(raw);
    if (state === undefined) {
      throw new ApiError('bot/invalid', 'The computer sent a state without a revision.');
    }
    return state;
  }

  /** `avatar`：按 ref 取一张头像（`avatars:'ref'` 模式下的第二跳）。 */
  async avatar(botId: string, roomId: string): Promise<AvatarAnswer> {
    const params = new AvatarParams();
    if (roomId.length > 0) {
      params.roomId = roomId;
    } else {
      params.botId = botId;
    }
    const raw = await callRead(this.env, 'avatar', params);
    return parseAvatarAnswer(raw);
  }
}
