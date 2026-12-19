// 核基线 3 个端点：`hello` / `state` / `avatar`。
// 通知类端点归 `NoticeApi.ets`（A 组），避免两个文件抢同一批端点。
// v0.4.14 增补：本机 CLI agent 读取（`local-agents` / `local-agent-models` /
// `local-agent-refresh`），错误归一为空列表而非抛错。

import { AvatarAnswer, Hello, LocalAgentModels, LocalAgentsView, TeamState } from '../Models';
import {
  parseAvatarAnswer, parseHello, parseLocalAgentModels, parseLocalAgents, parseTeamState
} from '../Parse';
import { isUnsupportedEndpointError } from '../../common/Permissions';
import { ApiEnv, ApiError, asApiError, callRead } from './Rpc';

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

/** `local-agent-models` / `local-agent-refresh` 的入参。 */
class RouteParams {
  route: string = '';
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

  // ---------------------------------------------------------------- 本机 CLI agent（v0.4.14）
  //
  // 三个端点都是「主机有能力才回」：老主机 / 能力位缺失时会抛 Unknown endpoint /
  // CAPABILITY_MISSING。按上游 `model-menu.tsx` 的语义降级为空列表，
  // 不把「不支持」当成错误（面板显示空态，主流程不受影响）。

  /** `local-agents`：扫描到的本机 CLI agent 清单。 */
  async localAgents(): Promise<LocalAgentsView> {
    try {
      const raw = await callRead(this.env, 'local-agents', new Object());
      return parseLocalAgents(raw);
    } catch (failure) {
      if (isUnsupportedEndpointError(failure as Object)) {
        return new LocalAgentsView();
      }
      throw asApiError(failure as Object);
    }
  }

  /** `local-agent-models`：某个本机 agent route 可用的模型（端点本身回数组）。 */
  async localAgentModels(route: string): Promise<LocalAgentModels> {
    const params = new RouteParams();
    params.route = route;
    try {
      const raw = await callRead(this.env, 'local-agent-models', params);
      return parseLocalAgentModels(raw, route);
    } catch (failure) {
      if (isUnsupportedEndpointError(failure as Object)) {
        return parseLocalAgentModels(undefined, route);
      }
      // `bot/not-found` 等「route 不存在」也按空处理，与面板空态一致。
      if (failure instanceof ApiError && (failure as ApiError).code === 'bot/not-found') {
        return parseLocalAgentModels(undefined, route);
      }
      throw asApiError(failure as Object);
    }
  }

  /** `local-agent-refresh`：重扫本机 agent 并回最新 roster（形状同 `local-agents`）。 */
  async localAgentRefresh(route: string): Promise<LocalAgentsView> {
    const params = new RouteParams();
    params.route = route;
    try {
      const raw = await callRead(this.env, 'local-agent-refresh', params);
      return parseLocalAgents(raw);
    } catch (failure) {
      if (isUnsupportedEndpointError(failure as Object)) {
        return new LocalAgentsView();
      }
      throw asApiError(failure as Object);
    }
  }
}
