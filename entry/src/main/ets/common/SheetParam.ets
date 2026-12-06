/**
 * 从底部升起的整页（RN `presentation:'modal'` 的四个页面：设置 / 需要你 / 新建成员 / 新建群聊）。
 *
 * RN 用 `Stack.Group screenOptions={{ presentation:'modal' }}` 把这四页挂在**同一个栈**里，
 * 但它们各自的「完成 / 取消」是调 `navigation.goBack()` 退回到下面的会话。
 * ArkUI 侧这四页仍在系统路由表里（`router_map.json`），由 `Index` 起一个独立
 * `NavPathStack` + 覆盖层承载，所以它们需要一条回路告诉外层「把我收掉」——
 * 就是这里的 `onClose`。
 *
 * 用法：`Index.openSheet()` 造一个实例当路由参数 push，
 * 页面侧 `param instanceof SheetParam` 时走回调，否则退回 `nav.pop()`（旧的整栈路由语义）。
 */
export class SheetParam {
  /** 关掉整个覆盖层（等价 `navigation.getParent()?.goBack()`）。 */
  onClose: () => void = () => undefined;
  /** 在覆盖层里点会话时，交给外层切换会话并收起覆盖层。 */
  onOpenChat: (kind: string, id: string, name: string) => void = () => undefined;
}
