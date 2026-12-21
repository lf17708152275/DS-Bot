// 文档预览（C-12）—— 对齐上游 `mobile/src/screens/chat/document-view.tsx`。
//
// 上游用 React Native `WebView` 把一段 HTML 套进「文档壳」渲染：背景 / 前景取主题色板，
// CSP 禁掉一切外链脚本与资源，表格可横向滚动，代码等宽，正文 20px 边距。本文件用 ArkUI
// `Web` 组件复刻同一套壳。
//
// **只渲染本地拼接的 HTML**（`controller.loadData(...)`），来源一律是应用内已取得的正文，
// 不加载任何远端资源：
// - CSP `default-src 'none'` 禁掉脚本 / 外链 / 表单；
// - `javaScriptAccess(false)` / `domStorageAccess(false)` / `fileAccess(false)`，双保险；
// - 不启用远端图片（CSP 已挡，且不开 `onlineImageAccess`）。
// 因此本功能不需要联网，`ohos.permission.INTERNET` 在本模块里不用于任何外部加载。

import { webview } from '@kit.ArkWeb';

/** 上传 / 下载的 `Palette.main` / `ink` 若不是合法 `#rrggbb` 一律回退（对齐上游 `color()`）。 */
function safeColor(value: string, fallback: string): string {
  return /^#[0-9a-f]{6}$/i.test(value) ? value : fallback;
}

/** 把纯文本正文转义成可放进 `<body>` 的 HTML（防注入；脚本本就被 CSP/JS 关闭挡掉）。 */
export function escapeBodyText(text: string): string {
  return text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
}

/**
 * 上游 `document-view.tsx` 的 HTML 壳（逐行搬运）：同一段 CSP、同一套 CSS。
 * `contentHtml` 已是 HTML 正文（如 `<pre>…</pre>` 或 docx 产出的 `<p>/<table>`）。
 */
export function documentHtml(contentHtml: string, background: string, ink: string): string {
  const bg = safeColor(background, '#ffffff');
  const fg = safeColor(ink, '#222222');
  return '<!doctype html><html><head><meta charset="utf-8">'
    + '<meta name="viewport" content="width=device-width, initial-scale=1">'
    + '<meta http-equiv="Content-Security-Policy" content="default-src \'none\'; style-src \'unsafe-inline\'; base-uri \'none\'; form-action \'none\'">'
    + '<style>'
    + 'body { margin: 20px; background: ' + bg + '; color: ' + fg + '; font: 16px/1.55 system-ui, sans-serif; overflow-wrap: anywhere }'
    + ':first-child { margin-top: 0 }'
    + 'pre { white-space: pre-wrap }'
    + 'code, pre { font-family: monospace }'
    + 'table { display: block; overflow-x: auto; border-collapse: collapse }'
    + 'th, td { padding: .35em .6em; border: 1px solid #888 }'
    + 'blockquote { margin-left: 0; padding-left: 1em; border-left: 3px solid #888 }'
    + '</style></head><body>' + contentHtml + '</body></html>';
}

/**
 * 文档视图：一个占满父容器的 `Web`，挂载后把本地 HTML 载入。
 * `contentHtml` / `background` / `ink` 由父（ChatPage 阅读器）传入。
 */
@ComponentV2
export struct DocumentView {
  @Param contentHtml: string = '';
  @Param pageBackground: string = '#ffffff';
  @Param inkColor: string = '#222222';
  private controller: webview.WebviewController = new webview.WebviewController();

  private load(): void {
    try {
      const html = documentHtml(this.contentHtml, this.pageBackground, this.inkColor);
      this.controller.loadData(html, 'text/html', 'UTF-8', 'about:blank', 'about:blank');
    } catch (error) {
      // 载入失败保持空白，不打断阅读器其余部分。
    }
  }

  build() {
    Web({ src: 'about:blank', controller: this.controller })
      .javaScriptAccess(false)
      .domStorageAccess(false)
      .fileAccess(false)
      .zoomAccess(false)
      .horizontalScrollBarAccess(false)
      .backgroundColor(this.pageBackground)
      .width('100%')
      .height('100%')
      .onControllerAttached(() => {
        this.load();
      })
  }

  /**
   * 低端机内存：阅读器关掉时把这个 Web 实例的加载停掉。
   *
   * ArkWeb 没有显式的 `destroy()`，引擎跟着 `Web` 组件卸载一起回收；这里能做的、也确实有用的一步
   * 是把还在进行的加载停住（`stop()`），避免刚关掉预览时内核还在解析/排版刚载入的 HTML，
   * 那段时间的渲染内存会白占着。未附着控制器时调用会抛 17100001，忽略即可。
   */
  aboutToDisappear(): void {
    try {
      this.controller.stop();
    } catch (error) {
      // 组件已卸载 / 控制器未附着：无需处理。
    }
  }
}
