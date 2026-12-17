// 敏感内容擦除注册表（T021）← `mobile/src/screens/chat/sensitive-wipe.ts` v0.4.12。
//
// 已键入但未发送的密钥值绝不进草稿存储，也绝不活过它所在的屏幕时刻。每个
// SecretBody 向聊天的擦除注册表注册一次同步擦除（setValue('')）；聊天在每一条
// 退出路径上触发 wipeAll —— 提交、取消、调用失败、链路掉线、应用退后台、
// 页面隐藏、切换聊天或电脑、卸载 —— 明文不会在用户预期它消失的时刻之后
// 残留内存。注册顺序稳定，擦除幂等：卸载后残留的陈旧回调只会清掉自己的
// 死闭包。
//
// 与 RN 的映射：React Context（SensitiveWipeProvider/useSensitiveWipeRegistry）
// 由 ChatPage 持有注册表实例 + PendingCards 通过参数下发替代（ArkUI 无
// Context 树；接线随 T022/T023），注册表本体语义 1:1：
// - register 返回反注册函数（Set 删除）；
// - wipeAll 按注册顺序快照遍历（擦除回调里反注册不影响本轮其余回调），
//   单个回调抛错绝不阻塞其它卡（RN try/catch per wipe）；
// - wipeAll 不清空注册表，重复触发即重复擦除（幂等）。

/** 敏感内容擦除注册表：register / wipeAll / size，语义与 RN 1:1。 */
export class SensitiveWipeRegistry {
  private wipes: Set<() => void> = new Set<() => void>();

  /** 注册一个同步擦除回调；返回反注册函数（同一回调重复注册只占一席）。 */
  register(wipe: () => void): () => void {
    this.wipes.add(wipe);
    return () => {
      this.wipes.delete(wipe);
    };
  }

  /** 触发全部擦除：快照遍历 + 单个失败不阻塞其余 + 幂等可重入。 */
  wipeAll(): void {
    const snapshot: Array<() => void> = [];
    this.wipes.forEach((wipe: () => void) => {
      snapshot.push(wipe);
    });
    for (let i = 0; i < snapshot.length; i += 1) {
      const wipe = snapshot[i];
      try {
        wipe();
      } catch (error) {
        // 一张坏卡的擦除回调绝不阻塞其它卡的擦除（RN 同语义）。
      }
    }
  }

  get size(): number {
    return this.wipes.size;
  }
}
