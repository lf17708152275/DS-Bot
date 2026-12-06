import { deviceInfo } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x4453;
const TAG: string = 'DSBot';

/** 取不到系统信息时的最后兜底，保持改动前的行为。 */
const FALLBACK: string = 'HarmonyOS';

function clean(value: string | undefined): string {
  if (value === undefined || value === null) {
    return '';
  }
  return value.trim();
}

/**
 * 配对握手时上报给电脑端的客户端标识（`Connection.openLink` 的 `hello.name`）。
 *
 * 格式：`<品牌> <型号代码> - <市场名称>`，例如 `HUAWEI SGT-AL10 - HUAWEI Mate 80`。
 * 数据源是 `deviceInfo.brand`（品牌）、`deviceInfo.productModel`（型号代码）与
 * `deviceInfo.marketName`（市场名称），
 * 两者都在 `SystemCapability.Startup.SystemInfo` 下、`@since 6` 即为常量，**不需要任何权限**。
 *
 * 为什么不用 RN `phoneName()` 的口径（Android = `Manufacturer + ' ' + Model`）：
 * 鸿蒙的 `deviceInfo.brand` 通常是 `HUAWEI`，照抄会得到 "HUAWEI TAS-AL00"——
 * 型号重复一遍、对人没有信息量。用户要求「型号代码-型号名称」，一眼能区分具体哪台机器。
 * 该口径与 RN 的差异记在 `docs/migration/04-divergence-log.md D-019`。
 *
 * 兜底顺序：品牌、代码、名称都取到 → `品牌 代码 - 名称`；品牌已包含在名称里时不重复；
 * 代码与名称相同 → 只留品牌 + 代码；缺少名称 → 品牌 + 代码；都取不到 → `HarmonyOS`。
 *
 * 「两段相同就折叠」是为模拟器准备的：模拟器上 `productModel` 与 `marketName` 都是
 * `emulator`，不折叠会在电脑端设备列表里显示成 `emulator-emulator`（用户 2026-12-06 反馈）。
 * 真机上两段本来就不同，折叠逻辑不会触发。
 */
export function deviceLabel(): string {
  let brand: string = '';
  let model: string = '';
  let market: string = '';
  try {
    brand = clean(deviceInfo.brand);
    model = clean(deviceInfo.productModel);
    market = clean(deviceInfo.marketName);
  } catch (error) {
    // 系统信息读不到不影响配对，回落到固定标识即可。
    hilog.warn(DOMAIN, TAG, 'deviceLabel: read deviceInfo failed %{public}s',
      error instanceof Error ? error.message : String(error));
  }

  // 只有在缺少独立型号代码时，marketName 自带品牌前缀才需要折叠，
  // 避免 `HUAWEI HUAWEI Mate 80`；有代码时保留用户要求的完整展示。
  if (model.length === 0 && brand.length > 0 && market.toLowerCase().indexOf(brand.toLowerCase()) === 0) {
    brand = '';
  }

  if (model.length > 0 && market.length > 0) {
    if (model.toLowerCase() === market.toLowerCase()) {
      return joinParts(brand, model);
    }
    return joinParts(brand, model) + ' - ' + market;
  }
  if (model.length > 0) {
    return joinParts(brand, model);
  }
  if (market.length > 0) {
    return joinParts(brand, market);
  }
  return FALLBACK;
}

function joinParts(first: string, second: string): string {
  if (first.length === 0) {
    return second;
  }
  if (second.length === 0) {
    return first;
  }
  return first + ' ' + second;
}
