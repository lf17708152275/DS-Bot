// D 组 18 个端点：提问 / 视图 / 审批 / 学习提案 / 密钥 / 连接器请求 / 邮件 / 浏览器 / 电脑端更新。
//
// 与 RN 一致（`team/link.ts:136-149`）：这些都是“写”，一律走 `callBotState`，
// 回包里的 state 立刻交给 `TeamStore.applyState`。
// `browser-frame`、`update-check` 是读（host `channel.js:600` READS 集合）。

import { BrowserFrame, UpdateCheck } from '../Models';
import { parseBrowserFrame, parseUpdateCheck } from '../Parse';
import { ApiEnv, callRead, callWrite } from './Rpc';

class QuestionAnswer {
  selected: string[] = [];
  custom: string = '';
}

class AnswerQuestionParams {
  sessionId: string = '';
  questionId: string = '';
  answer: QuestionAnswer = new QuestionAnswer();
}

class DismissQuestionParams {
  sessionId: string = '';
  questionId: string = '';
}

class ViewReplyParams {
  sessionId: string = '';
  viewId: string = '';
  action: string = '';
  /** `inputs` 原样回传（阶段 1 不做公式求值，见 ADR-3）。 */
  values: Object = new Object();
}

class DismissViewParams {
  sessionId: string = '';
}

class ApprovalAnswerParams {
  id: string = '';
  choice: string = '';
}

class LearningAnswerParams {
  id: string = '';
  approve: boolean = false;
}

class SecretSetParams {
  /** RN `dock.tsx:260`：所有密钥操作都带 `requestId = secret.id`。 */
  requestId: string = '';
  name?: string;
  value: string = '';
}

class RequestIdParams {
  requestId: string = '';
}

class MailAnswerParams {
  requestId: string = '';
  choice: string = '';
}

class BotIdParams {
  botId: string = '';
}

class BrowserOutcomeParams {
  botId: string = '';
  outcome: string = '';
  callId?: string;
}

class ComputerAppAnswerParams {
  id: string = '';
  /** `'deny' | 'once' | 'always'`（RN `pending-cards.tsx` ComputerAskBody）。 */
  answer: string = '';
}

class ComputerHoldAnswerParams {
  botId: string = '';
  /** `'skip' | 'done'`（RN `pending-cards.tsx` ComputerHoldBody）。 */
  outcome: string = '';
}

/** `resume`：把停下的 Bot 继续跑（RN `NeedsYou.tsx` blocked 卡的参数）。 */
class ResumeParams {
  botId: string = '';
  sessionId?: string;
  roomId?: string;
}

/** `resume-room-pause`：群聊接力暂停后继续（RN `NeedsYou.tsx` room-paused 卡）。 */
class ResumeRoomPauseParams {
  roomId: string = '';
}

export class UpdateApi {
  private env: ApiEnv;

  constructor(env: ApiEnv) {
    this.env = env;
  }

  /** `answer-question`：单选/多选 + 自定义文本。 */
  async answerQuestion(sessionId: string, questionId: string, selected: string[], custom: string): Promise<void> {
    const params = new AnswerQuestionParams();
    params.sessionId = sessionId;
    params.questionId = questionId;
    const answer = new QuestionAnswer();
    answer.selected = selected;
    answer.custom = custom;
    params.answer = answer;
    await callWrite(this.env, 'answer-question', params);
  }

  /** `dismiss-question`：仅声明未调用（`link.ts:30`），页面可用来“忽略提问”。 */
  async dismissQuestion(sessionId: string, questionId: string): Promise<void> {
    const params = new DismissQuestionParams();
    params.sessionId = sessionId;
    params.questionId = questionId;
    await callWrite(this.env, 'dismiss-question', params);
  }

  async viewReply(sessionId: string, viewId: string, action: string, values: Object): Promise<void> {
    const params = new ViewReplyParams();
    params.sessionId = sessionId;
    params.viewId = viewId;
    params.action = action;
    params.values = values;
    await callWrite(this.env, 'view-reply', params);
  }

  async dismissView(sessionId: string): Promise<void> {
    const params = new DismissViewParams();
    params.sessionId = sessionId;
    await callWrite(this.env, 'dismiss-view', params);
  }

  /** `approval-answer`：`choice` 由电脑端定义（`allow` / `deny` / …）。 */
  async approvalAnswer(id: string, choice: string): Promise<void> {
    const params = new ApprovalAnswerParams();
    params.id = id;
    params.choice = choice;
    await callWrite(this.env, 'approval-answer', params);
  }

  async learningAnswer(id: string, approve: boolean): Promise<void> {
    const params = new LearningAnswerParams();
    params.id = id;
    params.approve = approve;
    await callWrite(this.env, 'learning-answer', params);
  }

  /** `secret-set`：写入受生物识别门控（`Gate.ets`，Batch 5 接 UserAuthenticationKit）。 */
  async secretSet(requestId: string, name: string, value: string): Promise<void> {
    const params = new SecretSetParams();
    params.requestId = requestId;
    if (name.length > 0) {
      params.name = name;
    }
    params.value = value;
    await callWrite(this.env, 'secret-set', params);
  }

  /** `secret-allow`：允许 Bot 使用已有的密钥，`requestId` 指明是哪条请求。 */
  async secretAllow(requestId: string): Promise<void> {
    const params = new RequestIdParams();
    params.requestId = requestId;
    await callWrite(this.env, 'secret-allow', params);
  }

  async secretCancel(requestId: string): Promise<void> {
    const params = new RequestIdParams();
    params.requestId = requestId;
    await callWrite(this.env, 'secret-cancel', params);
  }

  async connectorRequestCancel(requestId: string): Promise<void> {
    const params = new RequestIdParams();
    params.requestId = requestId;
    await callWrite(this.env, 'connector-request-cancel', params);
  }

  async mailSendAnswer(requestId: string, choice: string): Promise<void> {
    const params = new MailAnswerParams();
    params.requestId = requestId;
    params.choice = choice;
    await callWrite(this.env, 'mail-send-answer', params);
  }

  /** `browser-frame`：2s 轮询一张 JPEG 帧（`manage.tsx:1274`）。 */
  async browserFrame(botId: string): Promise<BrowserFrame> {
    const params = new BotIdParams();
    params.botId = botId;
    const raw = await callRead(this.env, 'browser-frame', params);
    return parseBrowserFrame(raw);
  }

  async browserTakeover(botId: string): Promise<void> {
    const params = new BotIdParams();
    params.botId = botId;
    await callWrite(this.env, 'browser-takeover', params);
  }

  /** `browser-stop`：`outcome` 说明这次交接怎么结束（done / skip / …）。 */
  async browserStop(botId: string, outcome: string, callId: string): Promise<void> {
    const params = new BrowserOutcomeParams();
    params.botId = botId;
    params.outcome = outcome;
    if (callId.length > 0) {
      params.callId = callId;
    }
    await callWrite(this.env, 'browser-stop', params);
  }

  async browserGiveBack(botId: string, outcome: string, callId: string): Promise<void> {
    const params = new BrowserOutcomeParams();
    params.botId = botId;
    params.outcome = outcome;
    if (callId.length > 0) {
      params.callId = callId;
    }
    await callWrite(this.env, 'browser-give-back', params);
  }

  /** `computer-app-answer`：电脑使用请求（app 打开询问）的答复（T022 补，D-054）。 */
  async computerAppAnswer(id: string, answer: string): Promise<void> {
    const params = new ComputerAppAnswerParams();
    params.id = id;
    params.answer = answer;
    await callWrite(this.env, 'computer-app-answer', params);
  }

  /** `computer-hold-answer`：电脑接管的归还答复（T022 补，D-054）。 */
  async computerHoldAnswer(botId: string, outcome: string): Promise<void> {
    const params = new ComputerHoldAnswerParams();
    params.botId = botId;
    params.outcome = outcome;
    await callWrite(this.env, 'computer-hold-answer', params);
  }

  /**
   * `resume`：让停下的 Bot 继续（T053；RN `link.ts:50` 的 WRITE 端点）。
   * `sessionId` / `roomId` 有值才带（RN `row.sessionId !== undefined ? … : {}`）。
   */
  async resume(botId: string, sessionId: string, roomId: string): Promise<void> {
    const params = new ResumeParams();
    params.botId = botId;
    if (sessionId.length > 0) {
      params.sessionId = sessionId;
    }
    if (roomId.length > 0) {
      params.roomId = roomId;
    }
    await callWrite(this.env, 'resume', params);
  }

  /** `resume-room-pause`：群聊「接力暂停」继续（T053；RN `link.ts:51`）。 */
  async resumeRoomPause(roomId: string): Promise<void> {
    const params = new ResumeRoomPauseParams();
    params.roomId = roomId;
    await callWrite(this.env, 'resume-room-pause', params);
  }

  /** `update-check`：电脑端 DS Bot 与 DSH 的更新检查。 */
  async updateCheck(): Promise<UpdateCheck> {
    const raw = await callRead(this.env, 'update-check', new Object());
    return parseUpdateCheck(raw);
  }

  /** `update-install`：让电脑端自己更新（鸿蒙侧不涉及 APK 安装，见差异台账 D-001）。 */
  async updateInstall(): Promise<void> {
    await callWrite(this.env, 'update-install', new Object());
  }

  async dshUpdateInstall(): Promise<void> {
    await callWrite(this.env, 'dsh-update-install', new Object());
  }
}
