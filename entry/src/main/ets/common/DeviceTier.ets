// 设备内存分档（低端机内存优化的公共基础设施）。
//
// 参考 HarmonyOS 内存分档实践：按**物理内存总量 + CPU 型号**把设备分成 low / medium / high
// 三档，各处常驻缓存的上限按档位取值（`byTier`），而不是一套数字打到底。
//
// 阈值（可按应用实际的常驻压力调整，改这里一处即可）：
//   ≤ 6 GB          → low
//   6 GB ~ 8 GB     → medium
//   > 8 GB          → high
//   CPU 型号含 8000  → 直接 low（麒麟 8000 及以下机型普遍 6/8 GB 且内存带宽低）
// 读取失败（部分设备/低版本不给 hidebug 权限）→ 退回 medium，保证不因探测失败而退化。
//
// 为什么不用 `deviceInfo.memorySize`：该字段在部分版本返回的是「可用存储」而非物理内存；
// `hidebug.getSystemMemInfo().totalMem` 直接来自 `/proc/meminfo: MemTotal`，口径与
// `hidumper --mem` 的采集一致，便于优化前后对比。

import { deviceInfo } from '@kit.BasicServicesKit';
import { hidebug } from '@kit.PerformanceAnalysisKit';

/** 低档（低端机）：一切常驻缓存取最小。 */
export const TIER_LOW: string = 'low';
/** 中档：默认档，探测失败也走这里。 */
export const TIER_MEDIUM: string = 'medium';
/** 高档：与 1:1 复刻时的原始上限保持一致。 */
export const TIER_HIGH: string = 'high';

/** 判定结果只算一次（hidebug 是同步系统调用，别放在滚动路径里反复问）。 */
let cachedTier: string = '';

function totalMemGb(): number {
  try {
    const info: hidebug.SystemMemInfo = hidebug.getSystemMemInfo();
    // totalMem 是 bigint 的 KB；先转 number（KB 量级不会丢精度）。
    const kb: number = Number(info.totalMem);
    if (!Number.isFinite(kb) || kb <= 0) {
      return 0;
    }
    return kb / 1024 / 1024;
  } catch (error) {
    return 0;
  }
}

function hardwareModel(): string {
  try {
    const model: string = deviceInfo.hardwareModel;
    return typeof model === 'string' ? model : '';
  } catch (error) {
    return '';
  }
}

/** 当前设备档位：`TIER_LOW` / `TIER_MEDIUM` / `TIER_HIGH`（首次调用算完后缓存）。 */
export function deviceTier(): string {
  if (cachedTier.length > 0) {
    return cachedTier;
  }
  const gb: number = totalMemGb();
  let level: string = TIER_MEDIUM;
  if (gb > 0 && gb <= 6) {
    level = TIER_LOW;
  } else if (gb > 8) {
    level = TIER_HIGH;
  }
  if (hardwareModel().indexOf('8000') >= 0) {
    level = TIER_LOW;
  }
  cachedTier = level;
  return level;
}

/** 按档位取一个数：`byTier(低, 中, 高)`。 */
export function byTier(low: number, medium: number, high: number): number {
  const level: string = deviceTier();
  if (level === TIER_LOW) {
    return low;
  }
  if (level === TIER_HIGH) {
    return high;
  }
  return medium;
}
