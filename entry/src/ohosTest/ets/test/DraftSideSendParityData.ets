// 由 `tools/parity/gen-draft-side-send-parity.mjs` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 `tools/parity/draft-side-send-parity.json`。

export class DraftStepCase {
  name: string = '';
  stepsCsv: string = '';
  steps: number = 0;
}

export class SidePlanCase {
  name: string = '';
  openId: string = '';
  chatsCsv: string = '';
  gone: boolean = false;
  expectedKind: string = '';
  expectedChatId: string = '';
}

export class SideGoneCase {
  name: string = '';
  openId: string = '';
  chatsCsv: string = '';
  seenCsv: string = '';
  botId: string = '';
  freshMode: string = '';
  expected: boolean = false;
}

export const DRAFT_STEP_CASES: DraftStepCase[] = [
  { name: "version-increments", stepsCsv: "keep~k~hi~~1;keep~k~hi~~1;keep~k~hey~~2;version~k~~~2;text~k~~~hey", steps: 5 },
  { name: "isolation-prune", stepsCsv: "keep~a~A~~3;keep~b~B~~4;text~a~~~A;text~b~~~B;version~b~~~4;keep~a~~~5;exists~a~~~false;exists~b~~~true;text~a~~~", steps: 9 },
  { name: "clear-if-unchanged", stepsCsv: "keep~c~x~~6;clear~c~y~~false;clearCur~c~x~6~true;text~c~~~;version~c~~~0;clear~c~~~true;version~c~~~0", steps: 7 },
  { name: "clear-version-guard", stepsCsv: "keep~d~z~~9;clearStale~d~z~8~false;text~d~~~z;clearCur~d~z~9~true", steps: 4 },
  { name: "lock-basic", stepsCsv: "keep~e~q~~11;acquire~e~~~true;inflight~e~~~true;acquire~e~~~false;release~e~~~false;inflight~e~~~false;exists~e~~~true", steps: 7 },
  { name: "lock-keeps-entry", stepsCsv: "keep~f~r~~12;acquire~f~~~true;clearCur~f~r~12~true;exists~f~~~true;text~f~~~;release~f~~~false;exists~f~~~false", steps: 7 },
  { name: "lock-stale-release", stepsCsv: "keep~g~s~~14;acquire~g~~~true;release~g~~~false;release~g~~~false;acquire~g~~~true;release~g~~~false", steps: 6 },
  { name: "listener", stepsCsv: "listenStart~h~~~true;keep~h~n1~~15;last~h~~~n1!15!;clearCur~h~n1~15~true;last~h~~~!16!n1;listenStop~h~~~true;keep~h~n2~~17;last~h~~~!16!n1", steps: 8 },
];

export const SIDE_PLAN_CASES: SidePlanCase[] = [
  { name: "plan-new", openId: "", chatsCsv: "", gone: false, expectedKind: "new", expectedChatId: "" },
  { name: "plan-ask", openId: "c1", chatsCsv: "c1~-", gone: false, expectedKind: "ask", expectedChatId: "c1" },
  { name: "plan-loading", openId: "c2", chatsCsv: "c1~-", gone: false, expectedKind: "loading", expectedChatId: "" },
  { name: "plan-gone", openId: "c2", chatsCsv: "", gone: true, expectedKind: "gone", expectedChatId: "" },
  { name: "plan-id-fallback", openId: "old", chatsCsv: "-~old", gone: false, expectedKind: "ask", expectedChatId: "old" },
  { name: "plan-empty-chatid", openId: "x", chatsCsv: "~x", gone: true, expectedKind: "gone", expectedChatId: "" },
];

export const SIDE_GONE_CASES: SideGoneCase[] = [
  { name: "gone-null-open", openId: "", chatsCsv: "", seenCsv: "", botId: "b1", freshMode: "none", expected: false },
  { name: "gone-in-chats", openId: "c1", chatsCsv: "c1~-", seenCsv: "", botId: "b1", freshMode: "none", expected: false },
  { name: "gone-seen", openId: "c9", chatsCsv: "", seenCsv: "c9", botId: "b1", freshMode: "none", expected: true },
  { name: "gone-unknown", openId: "c9", chatsCsv: "", seenCsv: "", botId: "b1", freshMode: "none", expected: false },
  { name: "gone-fresh-absent", openId: "c9", chatsCsv: "", seenCsv: "", botId: "b1", freshMode: "objectWithout", expected: true },
  { name: "gone-fresh-not-object", openId: "c9", chatsCsv: "", seenCsv: "", botId: "b1", freshMode: "notobject", expected: false },
  { name: "gone-fresh-with", openId: "c9", chatsCsv: "", seenCsv: "", botId: "b1", freshMode: "objectWith", expected: false },
  { name: "gone-fresh-without", openId: "c9", chatsCsv: "", seenCsv: "", botId: "b1", freshMode: "objectWithoutList", expected: true },
];
