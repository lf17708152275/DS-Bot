// 由 `tools/parity/gen-streaming-parity.mjs` 从 RN v0.4.15 `mobile/src/screens/chat/streaming-store.ts` 机械生成。
// **不要手改**：唯一来源是 `tools/parity/streaming-parity.json`。
//
// 约定：`attemptId` / `phase` / `text` / `sessionId` 的空串代表 RN 的 `undefined`；
// `event === 'clear'` 表示调用 `store.clear()`，其余按 `feed(event, frame)` 喂。

export class StreamingStep {
  event: string = '';
  sessionId: string = '';
  attemptId: string = '';
  phase: string = '';
  text: string = '';
}

export class StreamingCase {
  name: string = '';
  steps: StreamingStep[] = [];
  expectedText: string[] = [];
  expectedActive: boolean[] = [];
  expectedTextCalls: number[] = [];
  expectedActiveCalls: number[] = [];
}

export const STREAMING_SESSION_ID: string = "s-1";

export const STREAMING_CASES: StreamingCase[] = [
  { name: "plainTurn", steps: [{ event: "stream", sessionId: "s-1", attemptId: "a1", phase: "start", text: "" }, { event: "stream", sessionId: "s-1", attemptId: "a1", phase: "", text: "Hel" }, { event: "stream", sessionId: "s-1", attemptId: "a1", phase: "", text: "lo" }, { event: "stream", sessionId: "s-1", attemptId: "a1", phase: "end", text: "" }], expectedText: ["", "Hel", "Hello", ""], expectedActive: [false, true, true, false], expectedTextCalls: [0, 1, 2, 2], expectedActiveCalls: [0, 1, 1, 2] },
  { name: "twoAttemptsJoin", steps: [{ event: "stream", sessionId: "s-1", attemptId: "a1", phase: "start", text: "" }, { event: "stream", sessionId: "s-1", attemptId: "a2", phase: "start", text: "" }, { event: "stream", sessionId: "s-1", attemptId: "a1", phase: "", text: "A" }, { event: "stream", sessionId: "s-1", attemptId: "a2", phase: "", text: "B" }, { event: "stream", sessionId: "s-1", attemptId: "a1", phase: "end", text: "" }, { event: "stream", sessionId: "s-1", attemptId: "a2", phase: "end", text: "" }], expectedText: ["", "", "A", "A\n\nB", "B", ""], expectedActive: [false, false, true, true, true, false], expectedTextCalls: [0, 0, 1, 2, 3, 3], expectedActiveCalls: [0, 0, 1, 1, 1, 2] },
  { name: "helloResetsPartial", steps: [{ event: "stream", sessionId: "s-1", attemptId: "a1", phase: "start", text: "" }, { event: "stream", sessionId: "s-1", attemptId: "a1", phase: "", text: "x" }, { event: "hello", sessionId: "s-1", attemptId: "", phase: "", text: "" }], expectedText: ["", "x", ""], expectedActive: [false, true, false], expectedTextCalls: [0, 1, 1], expectedActiveCalls: [0, 1, 2] },
  { name: "emptyStartEndNotifiesNobody", steps: [{ event: "stream", sessionId: "s-1", attemptId: "a1", phase: "start", text: "" }, { event: "stream", sessionId: "s-1", attemptId: "a1", phase: "end", text: "" }], expectedText: ["", ""], expectedActive: [false, false], expectedTextCalls: [0, 0], expectedActiveCalls: [0, 0] },
  { name: "wrongSessionIgnored", steps: [{ event: "stream", sessionId: "s-other", attemptId: "a1", phase: "start", text: "" }, { event: "stream", sessionId: "s-other", attemptId: "a1", phase: "", text: "nope" }], expectedText: ["", ""], expectedActive: [false, false], expectedTextCalls: [0, 0], expectedActiveCalls: [0, 0] },
  { name: "missingAttemptIgnored", steps: [{ event: "stream", sessionId: "s-1", attemptId: "", phase: "", text: "nope" }], expectedText: [""], expectedActive: [false], expectedTextCalls: [0], expectedActiveCalls: [0] },
  { name: "unknownPhaseIgnored", steps: [{ event: "stream", sessionId: "s-1", attemptId: "a1", phase: "start", text: "" }, { event: "stream", sessionId: "s-1", attemptId: "a1", phase: "weird", text: "" }, { event: "revision", sessionId: "", attemptId: "", phase: "", text: "" }], expectedText: ["", "", ""], expectedActive: [false, false, false], expectedTextCalls: [0, 0, 0], expectedActiveCalls: [0, 0, 0] },
  { name: "clearWhileActive", steps: [{ event: "stream", sessionId: "s-1", attemptId: "a1", phase: "start", text: "" }, { event: "stream", sessionId: "s-1", attemptId: "a1", phase: "", text: "abc" }, { event: "clear", sessionId: "", attemptId: "", phase: "", text: "" }], expectedText: ["", "abc", ""], expectedActive: [false, true, false], expectedTextCalls: [0, 1, 1], expectedActiveCalls: [0, 1, 2] },
  { name: "endThenNewAttemptSameSession", steps: [{ event: "stream", sessionId: "s-1", attemptId: "a1", phase: "start", text: "" }, { event: "stream", sessionId: "s-1", attemptId: "a1", phase: "", text: "one" }, { event: "stream", sessionId: "s-1", attemptId: "a1", phase: "end", text: "" }, { event: "stream", sessionId: "s-1", attemptId: "a2", phase: "start", text: "" }, { event: "stream", sessionId: "s-1", attemptId: "a2", phase: "", text: "two" }], expectedText: ["", "one", "", "", "two"], expectedActive: [false, true, false, false, true], expectedTextCalls: [0, 1, 1, 1, 2], expectedActiveCalls: [0, 1, 2, 2, 3] },
];
