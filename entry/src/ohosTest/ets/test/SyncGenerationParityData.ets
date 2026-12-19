// 由 `tools/parity/gen-sync-parity.mjs` 从 RN v0.4.14 `team/link.ts` 语义机械生成。
// **不要手改**：唯一来源是 `tools/parity/sync-parity.json`。

export class SyncStep {
  op: string = '';
  nextRevision: number = 0;
  unchanged: boolean = false;
  since: number = 0;
  gen: number = 0;
  boot: string = '';
  helloRevision: number = 0;
  revisionBeforeHello: number = 0;
  hadWrites: boolean = false;
  revision: number = 0;
}

export class SyncStepExpected {
  applied: boolean = false;
  boolResult: boolean = false;
  since: number = -1;
  gen: number = 0;
  revision: number = -1;
  forceFull: boolean = false;
  baselineGen: number = 0;
  hostBoot: string = '';
  bootUnknown: boolean = false;
}

export class SyncScenario {
  name: string = '';
  steps: SyncStep[] = [];
  expected: SyncStepExpected[] = [];
}

export class SyncSerialCase {
  name: string = '';
  keysCsv: string = '';
  startOrderCsv: string = '';
  maxPerKey: number = 0;
}

export const SYNC_SCENARIOS: SyncScenario[] = [
  { name: "old-generation-answer-voided", steps: [
    { op: "ask", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "apply", nextRevision: 5, unchanged: false, since: -1, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "rebuild", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "apply", nextRevision: 6, unchanged: false, since: 5, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "ask", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "apply", nextRevision: 6, unchanged: false, since: -1, gen: 1, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
  ], expected: [
    { applied: false, boolResult: false, since: -1, gen: 0, revision: -1, forceFull: false, baselineGen: 0, hostBoot: "", bootUnknown: false },
    { applied: true, boolResult: true, since: 5, gen: 0, revision: 5, forceFull: false, baselineGen: 0, hostBoot: "", bootUnknown: false },
    { applied: false, boolResult: false, since: -1, gen: 1, revision: 5, forceFull: true, baselineGen: 1, hostBoot: "", bootUnknown: false },
    { applied: false, boolResult: false, since: -1, gen: 1, revision: 5, forceFull: true, baselineGen: 1, hostBoot: "", bootUnknown: false },
    { applied: false, boolResult: false, since: -1, gen: 1, revision: 5, forceFull: true, baselineGen: 1, hostBoot: "", bootUnknown: false },
    { applied: true, boolResult: true, since: 6, gen: 1, revision: 6, forceFull: false, baselineGen: 1, hostBoot: "", bootUnknown: false },
  ] },
  { name: "refused-write-rolls-back-at-lower-revision", steps: [
    { op: "apply", nextRevision: 5, unchanged: false, since: -1, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "requireFull", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "apply", nextRevision: 4, unchanged: false, since: -1, gen: 1, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "apply", nextRevision: 3, unchanged: false, since: 4, gen: 2, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
  ], expected: [
    { applied: true, boolResult: true, since: 5, gen: 0, revision: 5, forceFull: false, baselineGen: 0, hostBoot: "", bootUnknown: false },
    { applied: false, boolResult: false, since: -1, gen: 1, revision: 5, forceFull: true, baselineGen: 0, hostBoot: "", bootUnknown: false },
    { applied: true, boolResult: true, since: 4, gen: 2, revision: 4, forceFull: false, baselineGen: 2, hostBoot: "", bootUnknown: false },
    { applied: false, boolResult: false, since: 4, gen: 2, revision: 4, forceFull: false, baselineGen: 2, hostBoot: "", bootUnknown: false },
  ] },
  { name: "boot-change-rebuilds", steps: [
    { op: "handshake", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "boot-1", helloRevision: 5, revisionBeforeHello: -1, hadWrites: false, revision: 0 },
    { op: "apply", nextRevision: 5, unchanged: false, since: -1, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "detach", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "handshake", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "boot-2", helloRevision: 3, revisionBeforeHello: 5, hadWrites: false, revision: 0 },
  ], expected: [
    { applied: false, boolResult: false, since: -1, gen: 0, revision: -1, forceFull: false, baselineGen: 0, hostBoot: "boot-1", bootUnknown: false },
    { applied: true, boolResult: true, since: 5, gen: 0, revision: 5, forceFull: false, baselineGen: 0, hostBoot: "boot-1", bootUnknown: false },
    { applied: false, boolResult: false, since: 5, gen: 0, revision: 5, forceFull: false, baselineGen: 0, hostBoot: "boot-1", bootUnknown: false },
    { applied: false, boolResult: true, since: -1, gen: 1, revision: 5, forceFull: true, baselineGen: 1, hostBoot: "boot-2", bootUnknown: false },
  ] },
  { name: "boot-unknown-rebuilds", steps: [
    { op: "apply", nextRevision: 7, unchanged: false, since: -1, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "detach", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "handshake", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "boot-2", helloRevision: 7, revisionBeforeHello: 7, hadWrites: false, revision: 0 },
  ], expected: [
    { applied: true, boolResult: true, since: 7, gen: 0, revision: 7, forceFull: false, baselineGen: 0, hostBoot: "", bootUnknown: false },
    { applied: false, boolResult: false, since: 7, gen: 0, revision: 7, forceFull: false, baselineGen: 0, hostBoot: "", bootUnknown: true },
    { applied: false, boolResult: true, since: -1, gen: 1, revision: 7, forceFull: true, baselineGen: 1, hostBoot: "boot-2", bootUnknown: false },
  ] },
  { name: "same-boot-hello-rollback", steps: [
    { op: "handshake", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "boot-1", helloRevision: 9, revisionBeforeHello: -1, hadWrites: false, revision: 0 },
    { op: "apply", nextRevision: 9, unchanged: false, since: 9, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "handshake", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "boot-1", helloRevision: 6, revisionBeforeHello: 9, hadWrites: false, revision: 0 },
  ], expected: [
    { applied: false, boolResult: false, since: -1, gen: 0, revision: -1, forceFull: false, baselineGen: 0, hostBoot: "boot-1", bootUnknown: false },
    { applied: true, boolResult: true, since: 9, gen: 0, revision: 9, forceFull: false, baselineGen: 0, hostBoot: "boot-1", bootUnknown: false },
    { applied: false, boolResult: true, since: -1, gen: 1, revision: 9, forceFull: true, baselineGen: 1, hostBoot: "boot-1", bootUnknown: false },
  ] },
  { name: "revision-event-low-rebuilds", steps: [
    { op: "apply", nextRevision: 6, unchanged: false, since: -1, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "revisionEvent", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 7 },
    { op: "revisionEvent", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 6 },
  ], expected: [
    { applied: true, boolResult: true, since: 6, gen: 0, revision: 6, forceFull: false, baselineGen: 0, hostBoot: "", bootUnknown: false },
    { applied: false, boolResult: false, since: 6, gen: 0, revision: 6, forceFull: false, baselineGen: 0, hostBoot: "", bootUnknown: false },
    { applied: false, boolResult: true, since: -1, gen: 1, revision: 6, forceFull: true, baselineGen: 1, hostBoot: "", bootUnknown: false },
  ] },
  { name: "forcefull-exits-only-on-full-answer", steps: [
    { op: "apply", nextRevision: 5, unchanged: false, since: -1, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "requireFull", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "apply", nextRevision: 5, unchanged: true, since: -1, gen: 1, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "ask", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "apply", nextRevision: 5, unchanged: false, since: -1, gen: 1, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "ask", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
  ], expected: [
    { applied: true, boolResult: true, since: 5, gen: 0, revision: 5, forceFull: false, baselineGen: 0, hostBoot: "", bootUnknown: false },
    { applied: false, boolResult: false, since: -1, gen: 1, revision: 5, forceFull: true, baselineGen: 0, hostBoot: "", bootUnknown: false },
    { applied: true, boolResult: true, since: -1, gen: 1, revision: 5, forceFull: true, baselineGen: 0, hostBoot: "", bootUnknown: false },
    { applied: false, boolResult: false, since: -1, gen: 1, revision: 5, forceFull: true, baselineGen: 0, hostBoot: "", bootUnknown: false },
    { applied: true, boolResult: true, since: 5, gen: 1, revision: 5, forceFull: false, baselineGen: 0, hostBoot: "", bootUnknown: false },
    { applied: false, boolResult: false, since: 5, gen: 1, revision: 5, forceFull: false, baselineGen: 0, hostBoot: "", bootUnknown: false },
  ] },
  { name: "drop-with-write-in-flight-requires-full", steps: [
    { op: "apply", nextRevision: 5, unchanged: false, since: -1, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
    { op: "detach", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: true, revision: 0 },
    { op: "ask", nextRevision: 0, unchanged: false, since: 0, gen: 0, boot: "", helloRevision: 0, revisionBeforeHello: 0, hadWrites: false, revision: 0 },
  ], expected: [
    { applied: true, boolResult: true, since: 5, gen: 0, revision: 5, forceFull: false, baselineGen: 0, hostBoot: "", bootUnknown: false },
    { applied: false, boolResult: false, since: -1, gen: 1, revision: 5, forceFull: true, baselineGen: 0, hostBoot: "", bootUnknown: true },
    { applied: false, boolResult: false, since: -1, gen: 1, revision: 5, forceFull: true, baselineGen: 0, hostBoot: "", bootUnknown: true },
  ] },
];

export const SYNC_SERIAL_CASES: SyncSerialCase[] = [
  { name: "same-endpoint-serial", keysCsv: "side-ask,side-ask,memory-view", startOrderCsv: "0,2,1", maxPerKey: 2 },
  { name: "three-same-target", keysCsv: "update-room:r1,update-room:r1,update-room:r1", startOrderCsv: "0,1,2", maxPerKey: 3 },
  { name: "different-endpoints-parallel", keysCsv: "a,b,c", startOrderCsv: "0,1,2", maxPerKey: 1 },
  { name: "failure-still-releases", keysCsv: "update-room:r1,update-room:r1,mark-now", startOrderCsv: "0,2,1", maxPerKey: 2 },
];
