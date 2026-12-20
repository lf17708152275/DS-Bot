// 错误边界（H-14）—— 对齐上游 `mobile/src/ui/error-boundary.tsx` 的两种兜底形态。
//
// 上游是 React `ErrorBoundary`：捕获子树渲染异常，显示整页（或 inline 条）的
// 「页面出错了 / 重试」，点重试清错误并 `onReset`。ArkUI **没有组件级 catch**，
// 等价做法分两层：
//   1. 本文件 `ErrorGuard`：注册系统 `errorManager` 监听未捕获的 JS 异常，记 hilog +
//      把摘要写进 `AppStorage` 的 `pageError`（同时镜像到 `@Trace` 字段供 V2 页面响应式读取）；
//   2. `pages/Index.ets` 在 `pageError` 置位时渲染**整页兜底**（标题 + 摘要 + 重试），
//      点重试清状态并重新 `bootstrap()`；会话页数据路径的异常由各自 try/catch 转成**行内提示**
//      （对应上游 `inline` 形态）。
//
// 说明：`errorManager` 只捕获「未捕获异常」这一档；已被业务 try/catch 的异常不会到这里，
// 那是行内兜底负责的范围。两者合起来覆盖上游「整页 + inline」两种形态。

import { errorManager } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x4453;
const TAG: string = 'ErrorGuard';
/** `AppStorage` 里兜底状态的键（供跨模块读取；V2 页面也可直接读 `ErrorGuard.instance`）。 */
export const PAGE_ERROR_KEY: string = 'pageError';
export const PAGE_ERROR_AT_KEY: string = 'pageErrorAt';
/** 摘要截断长度：整页只显示一小段，完整栈在 hilog。 */
const SUMMARY_MAX: number = 400;

@ObservedV2
export class ErrorGuard {
  private static _instance: ErrorGuard | undefined = undefined;

  static get instance(): ErrorGuard {
    if (ErrorGuard._instance === undefined) {
      ErrorGuard._instance = new ErrorGuard();
    }
    return ErrorGuard._instance;
  }

  /** 非空即表示「页面出错了」，值是摘要（含异常信息）。V2 页面读它自动响应。 */
  @Trace pageError: string = '';
  /** 置位时间（诊断用）。 */
  @Trace pageErrorAt: number = 0;

  private registered: boolean = false;

  /** 幂等注册未捕获异常监听（`Index.aboutToAppear` 调一次）。 */
  register(): void {
    if (this.registered) {
      return;
    }
    this.registered = true;
    try {
      // 对象字面量由 `on` 的形参（`ErrorObserver`）提供类型上下文，无需显式引用类型名。
      errorManager.on('error', {
        onUnhandledException: (errMsg: string): void => {
          this.capture(errMsg);
        }
      });
      hilog.info(DOMAIN, TAG, 'error guard registered');
    } catch (failure) {
      // 注册失败不致命：行内 try/catch 仍是主要防线。
      hilog.warn(DOMAIN, TAG, 'error guard register failed: %{public}s',
        failure instanceof Error ? failure.message : 'unknown');
    }
  }

  /** 记录一次未捕获异常：hilog 全量 + `pageError` 摘要。 */
  capture(message: string): void {
    const trimmed = message.length > 0 ? message : 'Unknown error';
    hilog.error(DOMAIN, TAG, 'uncaught: %{public}s', trimmed);
    this.pageError = trimmed.length > SUMMARY_MAX ? trimmed.substring(0, SUMMARY_MAX) : trimmed;
    this.pageErrorAt = Date.now();
    AppStorage.setOrCreate(PAGE_ERROR_KEY, this.pageError);
    AppStorage.setOrCreate(PAGE_ERROR_AT_KEY, this.pageErrorAt);
  }

  /** 点「重试」：清兜底状态（`Index` 随后重新 bootstrap）。 */
  clear(): void {
    this.pageError = '';
    this.pageErrorAt = 0;
    AppStorage.setOrCreate(PAGE_ERROR_KEY, '');
    AppStorage.setOrCreate(PAGE_ERROR_AT_KEY, 0);
  }

  /** 当前是否处于错误态。 */
  hasError(): boolean {
    return this.pageError.length > 0;
  }
}
