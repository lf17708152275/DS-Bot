// 应用更新服务：`update-check` 的薄封装 + 「前往更新」的落地实现。
//
// 平台差异（本文件存在的根本原因）：
// Android 版 `mobile/src/screens/AppUpdate.tsx` 会下载 APK 并调系统安装器自更新。
// **鸿蒙不允许三方应用自装 HAP**（没有 `ACTION_VIEW` on apk / PackageInstaller 的等价物），
// 所以「前往更新」只能是 **跳应用市场**：用户在市场里手动点更新。这是平台能力差异，
// 不是没做完（对应差异台账里 D-001 一类记录）。
//
// 降级链：AppGallery 商品页 → 浏览器打开 `notesUrl` → `repoUrl` → 项目 releases 页。

import { bundleManager, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { productViewManager } from '@kit.AppGalleryKit';
import { UpdateCheck, UpdateInfo } from '../data/Models';
import { TeamStore } from '../data/TeamStore';
import { Globals } from '../common/Globals';

/**
 * AppGallery 上架标识。**默认空串 = 未上架**，此时 `openStore` 直接走浏览器降级。
 *
 * 这是刻意留的接缝：上架后在这里填一个值即可启用 AppGallery 分支，不必改任何调用点。
 * 注意 SDK 里 `productViewManager.loadProduct(context, want, cb)`
 * （`@hms.core.appgalleryservice.productViewManager.d.ts:428`）的 want 是以
 * `parameters.bundleName` 定位商品页的，所以下面用自身 bundleName 构造 want；
 * 若后续 API 版本要求传 productId，改 `openAppGallery()` 一处即可。
 */
export const APP_GALLERY_PRODUCT_ID: string = '';

/** 最后的兜底：项目发行页（同 RN `mobile/src/team/app-update.ts:7` 的 `LATEST_RELEASE_URL`）。 */
const RELEASES_URL: string = 'https://github.com/Fei-Craft/DS-Bot/releases/latest';

export class UpdateService {
  private store: TeamStore = TeamStore.instance;

  constructor(store: TeamStore) {
    this.store = store;
  }

  /** `update-check`（读端点）：电脑端 DS Bot 与 DSH 的更新状态。 */
  async check(): Promise<UpdateCheck> {
    return this.store.updates.updateCheck();
  }

  /** 本机 App 版本：`versionName (versionCode)`，取不到时回空串。 */
  selfVersion(): string {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      if (info !== undefined && info.versionName.length > 0) {
        return info.versionName + ' (' + info.versionCode + ')';
      }
    } catch (error) {
      // 取不到版本不影响更新入口，回空串由页面显示「—」。
    }
    return '';
  }

  /** 跳转目标：`notesUrl` → `repoUrl` → `url` → 项目发行页。空串只会出现在都不给且兜底也没有时。 */
  storeUrl(info: UpdateInfo): string {
    if (info.notesUrl.length > 0) {
      return info.notesUrl;
    }
    if (info.repoUrl.length > 0) {
      return info.repoUrl;
    }
    if (info.url.length > 0) {
      return info.url;
    }
    return RELEASES_URL;
  }

  /**
   * 「前往更新」：已上架走 AppGallery 商品页，否则 / 失败时退到浏览器。
   * 返回是否成功**拉起**了外部界面（不代表用户已完成更新）。
   */
  async openStore(info: UpdateInfo): Promise<boolean> {
    const url = this.storeUrl(info);
    if (APP_GALLERY_PRODUCT_ID.length > 0) {
      const launched = await this.openAppGallery(url);
      if (launched) {
        return true;
      }
    }
    return this.openInBrowser(url);
  }

  /**
   * AppGallery 商品详情页。同步抛错（无市场 / 参数错）时回 false 交给调用方降级；
   * 回调里的异步 `onError` 也补一次浏览器降级，避免用户停在空白市场页。
   */
  private openAppGallery(fallbackUrl: string): Promise<boolean> {
    return new Promise<boolean>((resolve: (value: boolean) => void) => {
      const ctx = Globals.context;
      if (ctx === undefined) {
        resolve(false);
        return;
      }
      let settled: boolean = false;
      try {
        const parameters: Record<string, Object> = {};
        parameters['bundleName'] = this.selfBundleName();
        const want: Want = { parameters: parameters };
        productViewManager.loadProduct(ctx, want, {
          onError: (error: BusinessError) => {
            if (settled) {
              return;
            }
            settled = true;
            // 市场页拉不起来：转浏览器，用户至少能看到发行说明。
            this.openInBrowser(fallbackUrl).then((): void => undefined).catch((): void => undefined);
            resolve(false);
          }
        });
        // loadProduct 没有成功回调：同步未抛错即视为已拉起页面。
        if (!settled) {
          settled = true;
          resolve(true);
        }
      } catch (error) {
        if (!settled) {
          settled = true;
          resolve(false);
        }
      }
    });
  }

  /** 浏览器打开外链：与 `view/Markdown.ets:200` / `pages/settings/AboutPage.ets:20` 同一做法。 */
  private openInBrowser(url: string): Promise<boolean> {
    const ctx = Globals.context;
    if (ctx === undefined || url.length === 0) {
      return Promise.resolve(false);
    }
    try {
      const want: Want = { action: 'ohos.want.action.viewData', uri: url };
      return ctx.startAbility(want).then((): boolean => true).catch((): boolean => false);
    } catch (error) {
      return Promise.resolve(false);
    }
  }

  private selfBundleName(): string {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      if (info !== undefined) {
        return info.name;
      }
    } catch (error) {
      // 忽略：拿不到包名就无法定位市场商品页，调用方会降级到浏览器。
    }
    return '';
  }
}
