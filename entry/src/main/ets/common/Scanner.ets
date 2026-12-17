// 扫码门面：RN `screens/PairCamera.tsx`（15 行瘦封装）的鸿蒙对位（决策 D-067）。
//
// @kit.ScanKit 的 `scanBarcode.startScanForResult` 拉起系统预置扫码界面——
// 相机帧解析、取景器样式、识别回调均由框架承担，本文件不自绘 CameraView
// 等价物，只做三件事：
//   1. 相机权限（RN `useCameraPermissions().requestPermission()` 对位）：
//      `requestPermissionsFromUser` 已授权时立即放行，未授权弹系统授权框
//      （module.json5 的 user_grant 声明 + camera_reason）；
//   2. 识别结果透传：扫码拿到 URI 字符串后原样返回（RN `onScan(data)`
//      同样只透传，解析归 `data/Pairing.ets`——`dsbot://pair` 深链同源，
//      扫码层不做二次校验）；
//   3. 降级：权限被拒 / 拉起失败 / 空结果一律以哨兵字段上报，调用方
//      （PairPage）决定提示与回退——未授权/拒绝时不出现相机画面，权限
//      请求入口就是「扫描二维码」按钮本身（RN 未授权时 PairCamera 整块
//      降级为「使用相机」按钮，语义同源）；配对页手输/粘贴输入框不因
//      扫码缺失而失效（RN 同语义）。
//
// busy 门控（RN `busy` 时把 `onBarcodeScanned` 置 undefined 防重复触发）：
// 系统扫码界面是模态页、一次 resolve，不存在连发回调；调用方在进入前
// 自查 busy（PairPage.scan），回调侧无需再挡。
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { Globals } from './Globals';

/** 只认二维码（RN `barcodeTypes: ['qr']` 1:1）。 */
const CAMERA_PERMISSIONS: Array<Permissions> = ['ohos.permission.CAMERA'];

/**
 * 扫码结果（哨兵字段代替判别联合）：
 * - `uri` 非空 = 识别成功（唯一「继续配对」信号）；
 * - `denied` = 相机权限被拒（含「拒绝后不再询问」）；
 * - `failed` = 拉起扫码失败（相机不可用/内部错误/用户关闭扫码页）；
 * 三者全空 = 用户取消或空结果，调用方静默回退手输/粘贴。
 */
export class ScanOutcome {
  uri: string = '';
  denied: boolean = false;
  failed: boolean = false;
}

/**
 * RN `useCameraPermissions().requestPermission()` 对位：已授权立即 true，
 * 未授权弹系统授权框；拒绝（含不再询问）返回 false。
 */
async function requestCameraPermission(context: common.UIAbilityContext): Promise<boolean> {
  try {
    const atManager = abilityAccessCtrl.createAtManager();
    const result = await atManager.requestPermissionsFromUser(context, CAMERA_PERMISSIONS);
    if (result.authResults.length === 0) {
      return false;
    }
    // authResults 元素为 number：0 = 已授权（GrantStatus.PERMISSION_GRANTED）。
    return result.authResults[0] === 0;
  } catch (error) {
    return false;
  }
}

/**
 * 拉起系统扫码界面识别二维码（QR only）。永不 reject：
 * 失败路径全部收敛进 `ScanOutcome` 哨兵字段。
 */
export async function scanQrCode(): Promise<ScanOutcome> {
  const outcome = new ScanOutcome();
  const context = Globals.context;
  if (context === undefined) {
    // 上下文未就绪（EntryAbility 未挂）：与「无相机」同降级。
    outcome.failed = true;
    return outcome;
  }
  const granted = await requestCameraPermission(context);
  if (!granted) {
    outcome.denied = true;
    return outcome;
  }
  const options: scanBarcode.ScanOptions = { scanTypes: [scanCore.ScanType.QR_CODE] };
  try {
    const result = await scanBarcode.startScanForResult(context, options);
    outcome.uri = result.originalValue;
  } catch (error) {
    // 相机不可用 / 内部错误 / 用户关闭扫码页：统一 failed，
    // 由调用方给「相机不可用…改用粘贴」提示并回退手输/粘贴。
    outcome.failed = true;
  }
  return outcome;
}
