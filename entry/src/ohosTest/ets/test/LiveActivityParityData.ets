// 由 `tools/parity/gen-live-activity-parity.mjs` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 `tools/parity/live-activity-parity.json`，重跑生成器即可更新。

export class LiveSceneBot {
  id: string = '';
  name: string = '';
  color: string = '';
  shape: string = '';
  sessionId: string = '';
  latestTurn: number = -1;
  blockedRoomId: string = '';
  blockedCode: string = '';
  preview: string = '';
}

export class LiveSceneRoom {
  id: string = '';
  name: string = '';
  named: boolean = false;
  sessionId: string = '';
  preview: string = '';
}

export class LiveSceneWorkBot {
  botId: string = '';
  roomId: string = '';
  since: number = 0;
  tool: string = '';
  said: string = '';
  switching: boolean = false;
}

export class LiveSceneMember {
  botId: string = '';
  since: number = 0;
  speaking: boolean = false;
  tool: string = '';
  said: string = '';
}

export class LiveSceneRoomWork {
  roomId: string = '';
  members: LiveSceneMember[] = [];
}

export class LiveSceneTurn {
  key: string = '';
  at: number = 0;
}

export class LiveSceneActivity {
  botId: string = '';
  word: string = '';
}

export class LiveSceneInbox {
  id: string = '';
  kind: string = '';
  group: string = '';
  at: number = 0;
  botId: string = '';
  roomId: string = '';
  sessionId: string = '';
  summary: string = '';
}

export class LiveSceneTask {
  botId: string = '';
  id: string = '';
  status: string = '';
  roomId: string = '';
  sessionId: string = '';
  title: string = '';
  error: string = '';
  startedAt: number = 0;
  updatedAt: number = 0;
  endedAt: number = 0;
}

export class LiveScenePrev {
  key: string = '';
  targetKind: string = 'bot';
  targetId: string = '';
  name: string = '';
  character: string = 'bot';
  sinceMs: number = 0;
  roundSinceMs: number = -1;
  stage: string = '';
  stepsCsv: string = '';
}

export class LiveSceneSettle {
  kind: string = 'done';
  targetKey: string = '';
  targetKind: string = 'bot';
  targetId: string = '';
  title: string = '';
  character: string = 'bot';
  detailText: string = '';
  publicText: string = '';
  untilMs: number = 0;
}

export class LiveScene {
  name: string = '';
  noTeam: boolean = false;
  enabled: boolean = true;
  liveActivity: boolean = true;
  preview: boolean = true;
  locale: string = 'zh';
  isForeground: boolean = true;
  nowMs: number = 0;
  activeChatKind: string = '';
  activeChatId: string = '';
  hostId: string = '';
  bots: LiveSceneBot[] = [];
  rooms: LiveSceneRoom[] = [];
  workBots: LiveSceneWorkBot[] = [];
  roomWorks: LiveSceneRoomWork[] = [];
  turns: LiveSceneTurn[] = [];
  activities: LiveSceneActivity[] = [];
  inbox: LiveSceneInbox[] = [];
  tasks: LiveSceneTask[] = [];
  prev: LiveScenePrev[] = [];
  hasSettle: boolean = false;
  settle: LiveSceneSettle = new LiveSceneSettle();
}

export class LiveExpect {
  name: string = '';
  active: boolean = false;
  enabled: boolean = false;
  kind: string = '';
  title: string = '';
  badgeCount: number = 0;
  stage: string = '';
  stepsCsv: string = '';
  waitKindsCsv: string = '';
  waitCountsCsv: string = '';
  settleDelayMs: number = 0;
  text: string = '';
  settleKind: string = '';
}

export const LIVE_SETTLE_MS_EXPECTED: number = 15000;

export const LIVE_SCENES: LiveScene[] = [
  {
    name: "prefs-off", noTeam: false, enabled: false, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "", activeChatId: "", hostId: "",
    bots: [{ id: "b1", name: "Coder", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }],
    rooms: [],
    workBots: [{ botId: "b1", roomId: "", since: 1000, tool: "bash", said: "", switching: false }],
    roomWorks: [],
    turns: [],
    activities: [],
    inbox: [],
    tasks: [],
    prev: [],
    hasSettle: false, settle: new LiveSceneSettle(),
  },
  {
    name: "no-team", noTeam: true, enabled: true, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "", activeChatId: "", hostId: "",
    bots: [],
    rooms: [],
    workBots: [],
    roomWorks: [],
    turns: [],
    activities: [],
    inbox: [],
    tasks: [],
    prev: [],
    hasSettle: false, settle: new LiveSceneSettle(),
  },
  {
    name: "bot-working", noTeam: false, enabled: true, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "", activeChatId: "", hostId: "",
    bots: [{ id: "b1", name: "Coder", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }],
    rooms: [],
    workBots: [{ botId: "b1", roomId: "", since: 1000, tool: "bash", said: "", switching: false }],
    roomWorks: [],
    turns: [],
    activities: [],
    inbox: [],
    tasks: [],
    prev: [],
    hasSettle: false, settle: new LiveSceneSettle(),
  },
  {
    name: "two-bots", noTeam: false, enabled: true, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "", activeChatId: "", hostId: "",
    bots: [{ id: "b1", name: "Coder", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }, { id: "b2", name: "Writer", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }],
    rooms: [],
    workBots: [{ botId: "b1", roomId: "", since: 2000, tool: "bash", said: "", switching: false }, { botId: "b2", roomId: "", since: 1000, tool: "web_search", said: "", switching: false }],
    roomWorks: [],
    turns: [],
    activities: [],
    inbox: [],
    tasks: [],
    prev: [],
    hasSettle: false, settle: new LiveSceneSettle(),
  },
  {
    name: "room-working", noTeam: false, enabled: true, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "", activeChatId: "", hostId: "",
    bots: [{ id: "b1", name: "Coder", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }, { id: "b2", name: "Writer", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }],
    rooms: [{ id: "r1", name: "You, Team", named: false, sessionId: "", preview: "" }],
    workBots: [],
    roomWorks: [{ roomId: "r1", members: [{ botId: "b2", since: 3000, speaking: true, tool: "bash", said: "" }] }],
    turns: [],
    activities: [],
    inbox: [],
    tasks: [],
    prev: [],
    hasSettle: false, settle: new LiveSceneSettle(),
  },
  {
    name: "steps-accumulate", noTeam: false, enabled: true, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "", activeChatId: "", hostId: "",
    bots: [{ id: "b1", name: "Coder", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }],
    rooms: [],
    workBots: [{ botId: "b1", roomId: "", since: 1000, tool: "bash", said: "", switching: false }],
    roomWorks: [],
    turns: [],
    activities: [],
    inbox: [],
    tasks: [],
    prev: [{ key: "bot:b1", targetKind: "bot", targetId: "b1", name: "Coder", character: "bot", sinceMs: 1000, roundSinceMs: -1, stage: "search", stepsCsv: "thinking,search" }],
    hasSettle: false, settle: new LiveSceneSettle(),
  },
  {
    name: "steps-new-turn", noTeam: false, enabled: true, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "", activeChatId: "", hostId: "",
    bots: [{ id: "b1", name: "Coder", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }],
    rooms: [],
    workBots: [{ botId: "b1", roomId: "", since: 2000, tool: "read", said: "", switching: false }],
    roomWorks: [],
    turns: [],
    activities: [],
    inbox: [],
    tasks: [],
    prev: [{ key: "bot:b1", targetKind: "bot", targetId: "b1", name: "Coder", character: "bot", sinceMs: 1000, roundSinceMs: -1, stage: "thinking", stepsCsv: "thinking" }],
    hasSettle: false, settle: new LiveSceneSettle(),
  },
  {
    name: "steps-cap-four", noTeam: false, enabled: true, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "", activeChatId: "", hostId: "",
    bots: [{ id: "b1", name: "Coder", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }],
    rooms: [],
    workBots: [{ botId: "b1", roomId: "", since: 1000, tool: "bash", said: "", switching: false }],
    roomWorks: [],
    turns: [],
    activities: [],
    inbox: [],
    tasks: [],
    prev: [{ key: "bot:b1", targetKind: "bot", targetId: "b1", name: "Coder", character: "bot", sinceMs: 1000, roundSinceMs: -1, stage: "write", stepsCsv: "thinking,search,browse,write,memory" }],
    hasSettle: false, settle: new LiveSceneSettle(),
  },
  {
    name: "waiting-one", noTeam: false, enabled: true, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "", activeChatId: "", hostId: "",
    bots: [{ id: "b1", name: "Coder", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }],
    rooms: [],
    workBots: [],
    roomWorks: [],
    turns: [],
    activities: [],
    inbox: [{ id: "i1", kind: "approval", group: "decide", at: 9000, botId: "b1", roomId: "", sessionId: "", summary: "run_command: deploy" }],
    tasks: [],
    prev: [],
    hasSettle: false, settle: new LiveSceneSettle(),
  },
  {
    name: "waiting-many", noTeam: false, enabled: true, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "", activeChatId: "", hostId: "",
    bots: [{ id: "b1", name: "Coder", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }],
    rooms: [],
    workBots: [],
    roomWorks: [],
    turns: [],
    activities: [],
    inbox: [{ id: "i1", kind: "approval", group: "decide", at: 9000, botId: "b1", roomId: "", sessionId: "", summary: "deploy" }, { id: "i2", kind: "question", group: "decide", at: 8000, botId: "b1", roomId: "", sessionId: "", summary: "Which env?" }, { id: "i3", kind: "secret", group: "decide", at: 7000, botId: "b1", roomId: "", sessionId: "", summary: "TOKEN" }, { id: "i4", kind: "connector", group: "decide", at: 6000, botId: "b1", roomId: "", sessionId: "", summary: "GitHub" }, { id: "i5", kind: "view", group: "decide", at: 5000, botId: "b1", roomId: "", sessionId: "", summary: "Form" }],
    tasks: [],
    prev: [],
    hasSettle: false, settle: new LiveSceneSettle(),
  },
  {
    name: "settle-done", noTeam: false, enabled: true, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "", activeChatId: "", hostId: "",
    bots: [{ id: "b1", name: "Coder", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "Deployed to staging" }],
    rooms: [],
    workBots: [],
    roomWorks: [],
    turns: [],
    activities: [],
    inbox: [],
    tasks: [],
    prev: [{ key: "bot:b1", targetKind: "bot", targetId: "b1", name: "Coder", character: "bot", sinceMs: 1000, roundSinceMs: -1, stage: "command", stepsCsv: "command" }],
    hasSettle: false, settle: new LiveSceneSettle(),
  },
  {
    name: "settle-failed", noTeam: false, enabled: true, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "", activeChatId: "", hostId: "",
    bots: [{ id: "b1", name: "Coder", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "rate_limited", preview: "" }],
    rooms: [],
    workBots: [],
    roomWorks: [],
    turns: [],
    activities: [],
    inbox: [],
    tasks: [],
    prev: [{ key: "bot:b1", targetKind: "bot", targetId: "b1", name: "Coder", character: "bot", sinceMs: 1000, roundSinceMs: -1, stage: "command", stepsCsv: "command" }],
    hasSettle: false, settle: new LiveSceneSettle(),
  },
  {
    name: "settle-expired", noTeam: false, enabled: true, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "", activeChatId: "", hostId: "",
    bots: [{ id: "b1", name: "Coder", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }],
    rooms: [],
    workBots: [],
    roomWorks: [],
    turns: [],
    activities: [],
    inbox: [],
    tasks: [],
    prev: [],
    hasSettle: true, settle: { kind: "done", targetKey: "bot:b1", targetKind: "bot", targetId: "b1", title: "Coder", character: "bot", detailText: "Done", publicText: "已完成", untilMs: 9000 },
  },
  {
    name: "activity-fallback", noTeam: false, enabled: true, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "", activeChatId: "", hostId: "",
    bots: [{ id: "b1", name: "Coder", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }],
    rooms: [],
    workBots: [],
    roomWorks: [],
    turns: [],
    activities: [{ botId: "b1", word: "searching" }],
    inbox: [],
    tasks: [],
    prev: [],
    hasSettle: false, settle: new LiveSceneSettle(),
  },
  {
    name: "round-since-kept", noTeam: false, enabled: true, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "", activeChatId: "", hostId: "",
    bots: [{ id: "b1", name: "Coder", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }, { id: "b2", name: "Writer", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }],
    rooms: [{ id: "r1", name: "Squad", named: false, sessionId: "", preview: "" }],
    workBots: [],
    roomWorks: [{ roomId: "r1", members: [{ botId: "b2", since: 9000, speaking: true, tool: "bash", said: "" }] }],
    turns: [],
    activities: [],
    inbox: [],
    tasks: [],
    prev: [{ key: "room:r1", targetKind: "room", targetId: "r1", name: "Squad", character: "room", sinceMs: 1000, roundSinceMs: 500, stage: "command", stepsCsv: "command" }],
    hasSettle: false, settle: new LiveSceneSettle(),
  },
  {
    name: "foreground-suppress-settle", noTeam: false, enabled: true, liveActivity: true, preview: true,
    locale: "zh", isForeground: true, nowMs: 10000, activeChatKind: "bot", activeChatId: "b1", hostId: "",
    bots: [{ id: "b1", name: "Coder", color: "", shape: "", sessionId: "", latestTurn: -1, blockedRoomId: "", blockedCode: "", preview: "" }],
    rooms: [],
    workBots: [],
    roomWorks: [],
    turns: [],
    activities: [],
    inbox: [],
    tasks: [],
    prev: [{ key: "bot:b1", targetKind: "bot", targetId: "b1", name: "Coder", character: "bot", sinceMs: 1000, roundSinceMs: -1, stage: "command", stepsCsv: "command" }],
    hasSettle: false, settle: new LiveSceneSettle(),
  },
];

export const LIVE_EXPECTS: LiveExpect[] = [
  { name: "prefs-off", active: false, enabled: false, kind: "", title: "", badgeCount: 0, stage: "", stepsCsv: "", waitKindsCsv: "", waitCountsCsv: "", settleDelayMs: 0, text: "", settleKind: "" },
  { name: "no-team", active: false, enabled: true, kind: "", title: "", badgeCount: 0, stage: "", stepsCsv: "", waitKindsCsv: "", waitCountsCsv: "", settleDelayMs: 0, text: "", settleKind: "" },
  { name: "bot-working", active: true, enabled: true, kind: "running", title: "Coder", badgeCount: 0, stage: "command", stepsCsv: "command", waitKindsCsv: "", waitCountsCsv: "", settleDelayMs: 0, text: "运行命令", settleKind: "" },
  { name: "two-bots", active: true, enabled: true, kind: "running", title: "Coder", badgeCount: 1, stage: "command", stepsCsv: "command", waitKindsCsv: "", waitCountsCsv: "", settleDelayMs: 0, text: "运行命令", settleKind: "" },
  { name: "room-working", active: true, enabled: true, kind: "running", title: "你, Team", badgeCount: 0, stage: "command", stepsCsv: "command", waitKindsCsv: "", waitCountsCsv: "", settleDelayMs: 0, text: "Writer · 运行命令", settleKind: "" },
  { name: "steps-accumulate", active: true, enabled: true, kind: "running", title: "Coder", badgeCount: 0, stage: "command", stepsCsv: "thinking,search,command", waitKindsCsv: "", waitCountsCsv: "", settleDelayMs: 0, text: "运行命令", settleKind: "" },
  { name: "steps-new-turn", active: true, enabled: true, kind: "running", title: "Coder", badgeCount: 0, stage: "read", stepsCsv: "read", waitKindsCsv: "", waitCountsCsv: "", settleDelayMs: 0, text: "打开文件", settleKind: "" },
  { name: "steps-cap-four", active: true, enabled: true, kind: "running", title: "Coder", badgeCount: 0, stage: "command", stepsCsv: "browse,write,memory,command", waitKindsCsv: "", waitCountsCsv: "", settleDelayMs: 0, text: "运行命令", settleKind: "" },
  { name: "waiting-one", active: true, enabled: true, kind: "waiting", title: "Coder", badgeCount: 0, stage: "waiting", stepsCsv: "", waitKindsCsv: "approval", waitCountsCsv: "1", settleDelayMs: 0, text: "等待你的批准", settleKind: "" },
  { name: "waiting-many", active: true, enabled: true, kind: "waiting", title: "等你处理", badgeCount: 4, stage: "waiting", stepsCsv: "", waitKindsCsv: "approval,question,secret,other", waitCountsCsv: "1,1,1,2", settleDelayMs: 0, text: "5 项等待你处理", settleKind: "" },
  { name: "settle-done", active: true, enabled: true, kind: "done", title: "Coder", badgeCount: 0, stage: "done", stepsCsv: "", waitKindsCsv: "", waitCountsCsv: "", settleDelayMs: 15000, text: "Deployed to staging", settleKind: "done" },
  { name: "settle-failed", active: true, enabled: true, kind: "failed", title: "Coder", badgeCount: 0, stage: "failed", stepsCsv: "", waitKindsCsv: "", waitCountsCsv: "", settleDelayMs: 15000, text: "rate_limited", settleKind: "failed" },
  { name: "settle-expired", active: false, enabled: true, kind: "", title: "", badgeCount: 0, stage: "", stepsCsv: "", waitKindsCsv: "", waitCountsCsv: "", settleDelayMs: 0, text: "", settleKind: "" },
  { name: "activity-fallback", active: true, enabled: true, kind: "running", title: "Coder", badgeCount: 0, stage: "search", stepsCsv: "search", waitKindsCsv: "", waitCountsCsv: "", settleDelayMs: 0, text: "上网搜索", settleKind: "" },
  { name: "round-since-kept", active: true, enabled: true, kind: "running", title: "Squad", badgeCount: 0, stage: "command", stepsCsv: "command", waitKindsCsv: "", waitCountsCsv: "", settleDelayMs: 0, text: "Writer · 运行命令", settleKind: "" },
  { name: "foreground-suppress-settle", active: false, enabled: true, kind: "", title: "", badgeCount: 0, stage: "", stepsCsv: "", waitKindsCsv: "", waitCountsCsv: "", settleDelayMs: 0, text: "", settleKind: "" },
];
