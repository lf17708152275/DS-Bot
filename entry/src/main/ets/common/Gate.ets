// 生物识别闸门：敏感写操作前的二次确认工具。
//
// 平台对应：Android 侧的等价物是 `BiometricPrompt` / 系统确认弹窗；鸿蒙这边是
// UserAuthenticationKit 的统一认证控件（`@kit.UserAuthenticationKit`）。
//
// **降级语义（重要，接入时请遵守）**：
// - 设备没有录入生物识别、系统不支持该认证类型、或调用本身失败（含 201 无权限）→ `confirm` 返回 `true`，
//   即**放行**。理由：闸门的目的是「防误触 / 防旁人顺手改」，不是「设备能力门禁」。
//   如果因为没录指纹就把用户挡在密钥设置之外，等于把功能锁死——用户会去别的入口绕过去，
//   或者干脆认为 App 坏了。安全边界仍由服务端鉴权保证，闸门只是本地的一道减速带。
// - 用户主动取消（CANCELED）或验证失败（FAIL / TIMEOUT / LOCKED）→ `confirm` 返回 `false`，
//   调用方应当**放弃本次操作**，不要重试弹窗骚扰用户。
//
// 需要 `ohos.permission.ACCESS_BIOMETRIC`（system_grant，需在 `module.json5` 的
// `requestPermissions` 里声明）。未声明时 `getAvailableStatus` / `start` 会抛 201，
// 按上面的语义会走「放行」分支——功能不会崩，但闸门形同不存在，接入前请确认权限已声明。

import { userAuth } from '@kit.UserAuthenticationKit';

/**
 * 信任等级取 ATL2：覆盖「应用登录 / 中等敏感操作」，绝大多数机型的指纹与人脸都满足。
 * 若某个调用点需要 ATL3（高安全，如支付级），在那个页面另行封装，不要改这里的默认值。
 */
const TRUST_LEVEL: userAuth.AuthTrustLevel = userAuth.AuthTrustLevel.ATL2;

/** 只认生物识别，不把 PIN 当作「闸门」——PIN 是设备解锁凭据，不是持有者证明。 */
const AUTH_TYPES: userAuth.UserAuthType[] = [userAuth.UserAuthType.FINGERPRINT, userAuth.UserAuthType.FACE];

export class Gate {
  /** 设备当前是否可用生物识别（已录入 + 支持该类型 + 有权限）。任何一项不满足都回 false。 */
  static async available(): Promise<boolean> {
    return Gate.availableSync();
  }

  /**
   * 请求一次生物识别确认。
   * @param reason 展示在认证弹窗上的用途说明（如「确认写入密钥」），不要写成「请验证身份」这种空话。
   * @returns 通过 → true；用户取消 / 验证失败 → false；设备不可用或调用失败 → true（放行，见文件头）。
   */
  static confirm(reason: string): Promise<boolean> {
    return new Promise<boolean>((resolve: (value: boolean) => void) => {
      if (!Gate.availableSync()) {
        // 没有可用的认证器：不阻塞用户。
        resolve(true);
        return;
      }

      let instance: userAuth.UserAuthInstance | undefined = undefined;
      try {
        // challenge 留空：这里只做本地闸门，不产出可回传服务端的认证令牌。
        // 若将来要服务端校验，换成 cryptoFramework 生成的随机数并校验 token。
        const authParam: userAuth.AuthParam = {
          challenge: new Uint8Array(0),
          authType: AUTH_TYPES,
          authTrustLevel: TRUST_LEVEL
        };
        const widgetParam: userAuth.WidgetParam = {
          title: reason
        };
        instance = userAuth.getUserAuthInstance(authParam, widgetParam);
      } catch (error) {
        // 拿不到实例（参数/能力问题）：放行。
        resolve(true);
        return;
      }

      const auth: userAuth.UserAuthInstance = instance;
      let settled: boolean = false;
      const callback: userAuth.IAuthCallback = {
        onResult: (result: userAuth.UserAuthResult): void => {
          if (settled) {
            return;
          }
          settled = true;
          try {
            auth.off('result');
          } catch (error) {
            // 退订失败不影响结果判定。
          }
          resolve(result.result === userAuth.UserAuthResultCode.SUCCESS);
        }
      };

      try {
        auth.on('result', callback);
        auth.start();
      } catch (error) {
        // 启动失败（常见：无 ACCESS_BIOMETRIC 权限）→ 放行。
        if (!settled) {
          settled = true;
          resolve(true);
        }
      }
    });
  }

  private static availableSync(): boolean {
    for (let i = 0; i < AUTH_TYPES.length; i += 1) {
      try {
        // 不抛错即为可用；抛 12500010（未录入）/ 12500005（不支持）/ 201（无权限）等都在这里被吞。
        userAuth.getAvailableStatus(AUTH_TYPES[i], TRUST_LEVEL);
        return true;
      } catch (error) {
        // 换下一种认证类型继续试。
      }
    }
    return false;
  }
}

// ---------------------------------------------------------------- 建议接入点
//
// 本批只交付工具与清单，未接入任何页面。以下三处目前**没有任何二次确认**，
// 又是最容易误触 / 被旁人顺手改的地方，上线前必须补：
//
// 1. `pages/mgmt/SecretsPage.ets` —— 密钥写入（保存按钮那一段）。
//    建议：保存前 `if (!await Gate.confirm('确认写入密钥')) return;`，失败静默回退，不弹二次提示。
// 2. `pages/mgmt/MemoryPage.ets` —— 记忆的写入与删除（删除尤其需要）。
// 3. `pages/mgmt/SchedulesPage.ets` —— 计划任务的新建与删除。
//
// 接入顺序建议：SecretsPage（最高）→ MemoryPage 删除 → SchedulesPage 删除 → 其余写入。
// 统一写法：闸门失败即中止，不要重试弹窗；请求期间按钮置 busy，避免连点堆叠认证框。
// 另外 `pages/mgmt/BotDetailsPage.ets` 里的「删除成员」也可考虑，但那是服务端可恢复操作，优先级最低。
