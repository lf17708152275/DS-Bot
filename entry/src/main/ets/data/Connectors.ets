// 连接器行的纯推导（RN `mobile/src/team/connectors.ts` 的纯函数部分）。
//
// v0.4.15（D-115）：`connectorActionOf` 从 `pages/settings/ConnectorsPage.ets` 内联上移到这里
// （对拍用），并新增上游同版引入的 `isAllowlistBlocked`：远端 MCP 服务器只允许已批准客户端，
// 手机端不能连 —— 状态文案改「暂不支持远程连接」，不提供「连接 / 重新登录」。

import { ConnectorRow } from './Models';

/**
 * RN `connectorActionOf`：这一行点「连接」该走哪条路。
 * - `none` → 直接连；`key` → 填密钥；`oauth` 有 client id 或没有 token → 浏览器登录；否则填 token。
 */
export function connectorActionOf(row: ConnectorRow): string {
  const kind = row.auth.kind;
  if (kind === 'none') {
    return 'connect-now';
  }
  if (kind === 'key') {
    return 'key-form';
  }
  if (kind === 'oauth') {
    if (row.auth.client.id.length > 0 || !row.auth.token) {
      return 'oauth-signin';
    }
    return 'token-form';
  }
  return 'token-form';
}

/**
 * RN `isAllowlistBlocked`：远端 MCP 受 allowlist 限制且没配自己的 client id 时，
 * 手机端无法完成连接（`off` / `needs-sign-in` 两种态）。已连接（`ready` / `error` / `connecting`）
 * 不在此列 —— 已经连上的行仍可断开。
 */
export function isAllowlistBlocked(row: ConnectorRow): boolean {
  return (row.state === 'off' || row.state === 'needs-sign-in')
    && row.auth.hasAllowlist && row.auth.client.id.length === 0;
}
