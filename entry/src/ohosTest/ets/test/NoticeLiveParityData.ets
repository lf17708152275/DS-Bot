// 由 `tools/parity/gen-notice-live-parity.mjs` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 `tools/parity/notice-live-parity.json`。

export const NOTICE_LIVE_BG_DEBOUNCE_MS: number = 800;
export const NOTICE_LIVE_MIN_INTERVAL_MS: number = 1000;

export class NoticeLiveCase {
  name: string = '';
  enabledPref: boolean = true;
  livePref: boolean = true;
  previewPref: boolean = true;
  isForeground: boolean = false;
  chatKind: string = '';
  chatId: string = '';
  hasTeam: boolean = true;
  hasPrev: boolean = false;
  expectedActive: boolean = false;
  expectedEnabled: boolean = false;
  expectedSettleDelayMs: number = 0;
}

export class NoticeThrottleCase {
  elapsed: number = 0;
  expected: number = 0;
}

export const NOTICE_LIVE_CASES: NoticeLiveCase[] = [
  { name: "master-off", enabledPref: false, livePref: true, previewPref: true, isForeground: false, chatKind: "", chatId: "", hasTeam: true, hasPrev: false, expectedActive: false, expectedEnabled: false, expectedSettleDelayMs: 0 },
  { name: "live-off", enabledPref: true, livePref: false, previewPref: true, isForeground: false, chatKind: "", chatId: "", hasTeam: true, hasPrev: false, expectedActive: false, expectedEnabled: false, expectedSettleDelayMs: 0 },
  { name: "preview-off-running", enabledPref: true, livePref: true, previewPref: false, isForeground: false, chatKind: "", chatId: "", hasTeam: true, hasPrev: false, expectedActive: true, expectedEnabled: true, expectedSettleDelayMs: 0 },
  { name: "master-off-settle", enabledPref: false, livePref: true, previewPref: true, isForeground: false, chatKind: "", chatId: "", hasTeam: true, hasPrev: true, expectedActive: false, expectedEnabled: false, expectedSettleDelayMs: 0 },
  { name: "foreground-same-chat-suppressed", enabledPref: true, livePref: true, previewPref: true, isForeground: true, chatKind: "bot", chatId: "b1", hasTeam: true, hasPrev: true, expectedActive: false, expectedEnabled: true, expectedSettleDelayMs: 0 },
  { name: "foreground-other-chat-settles", enabledPref: true, livePref: true, previewPref: true, isForeground: true, chatKind: "bot", chatId: "b2", hasTeam: true, hasPrev: true, expectedActive: true, expectedEnabled: true, expectedSettleDelayMs: 15000 },
  { name: "background-same-chat-settles", enabledPref: true, livePref: true, previewPref: true, isForeground: false, chatKind: "bot", chatId: "b1", hasTeam: true, hasPrev: true, expectedActive: true, expectedEnabled: true, expectedSettleDelayMs: 15000 },
  { name: "no-team", enabledPref: true, livePref: true, previewPref: true, isForeground: false, chatKind: "", chatId: "", hasTeam: false, hasPrev: false, expectedActive: false, expectedEnabled: true, expectedSettleDelayMs: 0 },
];

export const NOTICE_THROTTLE_CASES: NoticeThrottleCase[] = [
  { elapsed: 0, expected: 1000 },
  { elapsed: 500, expected: 500 },
  { elapsed: 999, expected: 1 },
  { elapsed: 1000, expected: 800 },
  { elapsed: 5000, expected: 800 },
  { elapsed: -1, expected: 1000 },
];
