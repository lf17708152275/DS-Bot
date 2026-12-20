// 核（会话组）15 个端点：历史分页 / 发消息 / 图片预传 / 停止 / 侧问 / 旁支。
//
// 入参以 `01-inventory.md §4` 与 `mobile/src` 的调用点为准：
// `screens/Chat.tsx:81-99,454-489`、`screens/chat/dock.tsx:395`、`screens/side.tsx:33-92`、
// `nav/ShellB.tsx:64`。

import { Agent, ChatPage } from '../Models';
import { parseAgent, parseChatPage } from '../Parse';
import { ApiEnv, callRead, callWrite, fieldStr } from './Rpc';

/** `chat` / `room-chat` / `agent-chat` 共用；只有相关的那一个字段会被填。 */
class ChatParams {
  botId?: string;
  roomId?: string;
  agentId?: string;
  /** 原样回传的历史游标（字符串或 `{part, beforeSeq?}` 对象）；undefined = 不带。 */
  cursor?: Object;
}

class AgentSessionParams {
  agentId: string = '';
  cursor: string = '';
}

class SendParams {
  sessionId: string = '';
  text: string = '';
  requestId: string = '';
  images?: string[];
  files?: string[];
}

class StageImageParams {
  mediaType: string = '';
  data: string = '';
  name?: string;
}

/** `stage-file`：任意文件原名 + 原字节，电脑端回一个 staged id。 */
class StageFileParams {
  name: string = '';
  data: string = '';
  mediaType?: string;
}

class BotIdParams {
  botId: string = '';
}

class AgentIdParams {
  agentId: string = '';
}

class RoomIdParams {
  roomId: string = '';
}

class SessionParams {
  sessionId: string = '';
}

class SideAskParams {
  sessionId: string = '';
  chatId: string = '';
  recent: boolean = true;
  text: string = '';
}

/** `side-ask` 不带 chatId 的版本（`chatId` 字段缺省，JSON 序列化时省略）。 */
class SideAskRecentParams {
  sessionId: string = '';
  recent: boolean = true;
  text: string = '';
}

class SideCancelParams {
  chatId: string = '';
  entryId: string = '';
}

class SideCloseParams {
  chatId: string = '';
}

class BtwDeleteParams {
  sessionId: string = '';
  cardId: string = '';
}

/** `new-part`（v0.4.15）：为 Bot 开新段；`manual`/`clean` 是手动换段的固定语义。 */
class NewPartParams {
  botId: string = '';
  sessionId?: string;
  manual: boolean = true;
  clean: boolean = true;
}

export class ChatApi {
  private env: ApiEnv;

  constructor(env: ApiEnv) {
    this.env = env;
  }

  /**
   * 历史分页。`kind` 取 `bot`/`room`/`agent`（与 `ChatRouteParam.kind` 一致）。
   * 对拍 RN `CHAT_READS`（`Chat.tsx:81-99`）。
   */
  async loadChat(kind: string, id: string, cursor: Object | undefined): Promise<ChatPage> {
    const params = new ChatParams();
    params.cursor = cursor;
    let raw: Object;
    if (kind === 'room') {
      params.roomId = id;
      raw = await callRead(this.env, 'room-chat', params);
    } else if (kind === 'agent') {
      params.agentId = id;
      raw = await callRead(this.env, 'agent-chat', params);
    } else {
      params.botId = id;
      raw = await callRead(this.env, 'chat', params);
    }
    return parseChatPage(raw);
  }

  /** `agent-session`：取/建 Agent 会话，回 `sessionId`。 */
  async agentSession(agentId: string): Promise<string> {
    const params = new AgentSessionParams();
    params.agentId = agentId;
    const raw = await callRead(this.env, 'agent-session', params);
    return fieldStr(raw, 'sessionId');
  }

  /**
   * `send`：正文 + 已预传的附件 id + 客户端 requestId（幂等用）。
   * `images` 来自 `stage-image`，`files` 来自 `stage-file`，两边都是 staged id
   * （电脑端 `channel.js:1494` 用 `staged` / `stagedFiles` 两张表分别查）。
   */
  async send(sessionId: string, text: string, requestId: string, images: string[],
    files: string[] = []): Promise<void> {
    const params = new SendParams();
    params.sessionId = sessionId;
    params.text = text;
    params.requestId = requestId;
    if (images.length > 0) {
      params.images = images;
    }
    if (files.length > 0) {
      params.files = files;
    }
    await callWrite(this.env, 'send', params);
  }

  /** `stage-image`：一张图一次，回 staged id（随后由 `send` 的 `images` 引用）。 */
  async stageImage(mediaType: string, base64: string, name: string): Promise<string> {
    const params = new StageImageParams();
    params.mediaType = mediaType;
    params.data = base64;
    if (name.length > 0) {
      params.name = name;
    }
    const raw = await callRead(this.env, 'stage-image', params);
    return fieldStr(raw, 'id');
  }

  /**
   * `stage-file`：任意文件一份一次，回 staged id（随后由 `send` 的 `files` 引用）。
   * 上限 16 MB（电脑端 `STAGED_FILE_MAX`）；超出会回 `bot/refused`。
   */
  async stageFile(name: string, base64: string, mediaType: string): Promise<string> {
    const params = new StageFileParams();
    params.name = name;
    params.data = base64;
    if (mediaType.length > 0) {
      params.mediaType = mediaType;
    }
    const raw = await callRead(this.env, 'stage-file', params);
    return fieldStr(raw, 'id');
  }

  /** 停止一个回合：`stop-chat` / `stop-agent` / `stop-room-work`。 */
  async stop(kind: string, id: string): Promise<void> {
    if (kind === 'room') {
      const params = new RoomIdParams();
      params.roomId = id;
      await callWrite(this.env, 'stop-room-work', params);
      return;
    }
    if (kind === 'agent') {
      const params = new AgentIdParams();
      params.agentId = id;
      await callWrite(this.env, 'stop-agent', params);
      return;
    }
    const params = new BotIdParams();
    params.botId = id;
    await callWrite(this.env, 'stop-chat', params);
  }

  /** `side-new`：回 `chatId`。 */
  async sideNew(sessionId: string): Promise<string> {
    const params = new SessionParams();
    params.sessionId = sessionId;
    const raw = await callRead(this.env, 'side-new', params);
    return fieldStr(raw, 'chatId');
  }

  /** `side-ask`：`recent: true` 表示只带最近上下文。 */
  async sideAsk(chatId: string, sessionId: string, text: string): Promise<void> {
    const params = new SideAskParams();
    params.sessionId = sessionId;
    params.chatId = chatId;
    params.recent = true;
    params.text = text;
    await callWrite(this.env, 'side-ask', params);
  }

  /**
   * `side-ask`（不带 chatId）：host 把问题归入当前会话的旁聊并回 `chatId`
   * （RN `client/side-model.js:136` 的 `submitSide`）。`/side` 本地指令用这条。
   */
  async sideAskRecent(sessionId: string, text: string): Promise<string> {
    const params = new SideAskRecentParams();
    params.sessionId = sessionId;
    params.recent = true;
    params.text = text;
    const raw = await callWrite(this.env, 'side-ask', params);
    return fieldStr(raw, 'chatId');
  }

  async sideCancel(chatId: string, entryId: string): Promise<void> {
    const params = new SideCancelParams();
    params.chatId = chatId;
    params.entryId = entryId;
    await callWrite(this.env, 'side-cancel', params);
  }

  async sideClose(chatId: string): Promise<void> {
    const params = new SideCloseParams();
    params.chatId = chatId;
    await callWrite(this.env, 'side-close', params);
  }

  /** `btw-delete`：删旁支问答卡片。 */
  async btwDelete(sessionId: string, cardId: string): Promise<void> {
    const params = new BtwDeleteParams();
    params.sessionId = sessionId;
    params.cardId = cardId;
    await callWrite(this.env, 'btw-delete', params);
  }

  /**
   * `new-part`（v0.4.15）：为 Bot 开一个新段（`/new-part` 指令或 Bot 详情「开始新段」），
   * 回新段的 `sessionId`。host `parts.js:recoverNewPart`：当前回合在跑 / 正在换段 / 没有可换的
   * 原因时抛可读错误（调用方原样提示，草稿保留）。
   */
  async newPart(botId: string, sessionId: string): Promise<string> {
    const params = new NewPartParams();
    params.botId = botId;
    if (sessionId.length > 0) {
      params.sessionId = sessionId;
    }
    const answer = await callWrite(this.env, 'new-part', params);
    return fieldStr(answer.value, 'sessionId');
  }

  /** `add-agent`：加一个 DSH Agent，回新 Agent。 */
  async addAgent(): Promise<Agent> {
    const raw = await callRead(this.env, 'add-agent', new Object());
    return parseAgent(raw);
  }
}
