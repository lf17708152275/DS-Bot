// A 组（通知/后台）3 个端点：`notices` / `push-register` / `push-unregister`。
//
// 注意（差异台账 D-002）：鸿蒙没有 UnifiedPush 分发器生态，`push-register` 的
// `kind` 目前只会是 `unifiedpush`（老 host 兼容）或走 Push Kit 时的 `pushkit`。
// 本层只做协议搬运，选哪种传输由 `service/NoticeTransport` 决定（Batch 4）。

import { NoticesPage } from '../Models';
import { parseNoticesPage } from '../Parse';
import { ApiEnv, callRead, callWrite } from './Rpc';

class NoticesParams {
  boot: string = '';
  since: number = 0;
}

class PushRegisterParams {
  kind: string = 'unifiedpush';
  endpoint: string = '';
}

export class NoticeApi {
  private env: ApiEnv;

  constructor(env: ApiEnv) {
    this.env = env;
  }

  /** `notices`：离线期间的推送回补（`link.ts:359`、`background-task.ts:72,207`）。 */
  async notices(boot: string, since: number): Promise<NoticesPage> {
    const params = new NoticesParams();
    params.boot = boot;
    params.since = since;
    const raw = await callRead(this.env, 'notices', params);
    return parseNoticesPage(raw);
  }

  async pushRegister(kind: string, endpoint: string): Promise<void> {
    const params = new PushRegisterParams();
    params.kind = kind;
    params.endpoint = endpoint;
    await callWrite(this.env, 'push-register', params);
  }

  async pushUnregister(): Promise<void> {
    await callWrite(this.env, 'push-unregister', new Object());
  }
}
