// T009 / J-01 对拍期望值生成器：锁屏实况归约（`reduceLiveActivity`）。
//
// 直跑 RN v0.4.14 `mobile/src/team/live-activity.ts`（Node 24 原生剥类型），
// 用同一批「场景」驱动上游归约，产出：
//   - `tools/parity/live-activity-parity.json`（唯一来源，便于人查）；
//   - `entry/src/ohosTest/ets/test/LiveActivityParityData.ets`（同对象机械生成的 ETS 数据）。
//
// 场景覆盖（T009）：四态判定、settle 15s、单实况约束、等待分组、节流窗口常量、
// steps≤4 / 同阶段去重、切发言人不清零 roundSince、activity 兜底、结算过期。
//
// 用法：
//   node tools/parity/gen-live-activity-parity.mjs [RN_ROOT] [JSON_OUT] [ETS_OUT]
// 默认 RN_ROOT = DSBOT_RN_ROOT 或 E:/ai/ds-bot/DS-Bot。

import path from 'node:path';
import { DEFAULT_RN_ROOT, etsString, importUpstream, writeFileEnsured } from './lib/upstream.mjs';

const rnRoot = process.argv[2] ?? DEFAULT_RN_ROOT;
const jsonOut = process.argv[3] ?? 'tools/parity/live-activity-parity.json';
const etsOut = process.argv[4] ?? 'entry/src/ohosTest/ets/test/LiveActivityParityData.ets';

const live = await importUpstream(rnRoot, 'mobile/src/team/live-activity.ts');

// ------------------------------------------------------------------ 场景构造
// 每个场景在测试侧用同样的字段构造 ArkTS `TeamState`（见 LiveActivityParity.test.ets）。
// 字段命名与 `connection.ts` 的 TeamState 一致。

function bot(id, name, extra = {}) {
  return { id, name, tasks: [], failures: {}, ...extra };
}

function room(id, name, extra = {}) {
  return { id, name, named: false, ...extra };
}

function baseScene(name, extra = {}) {
  return {
    name,
    enabled: true,
    liveActivity: true,
    preview: true,
    locale: 'zh',
    isForeground: true,
    nowMs: 10000,
    activeChatKind: '',
    activeChatId: '',
    hostId: '',
    bots: [],
    rooms: [],
    workBots: [],
    roomWorks: [],
    turns: [],
    activities: [],
    inbox: [],
    tasks: [],
    prev: [],
    settle: null,
    ...extra,
  };
}

const SCENES = [
  // 1. 通知总开关关闭 → 不出实况
  baseScene('prefs-off', {
    enabled: false,
    bots: [bot('b1', 'Coder')],
    workBots: [{ botId: 'b1', roomId: '', since: 1000, tool: 'bash', said: '', switching: false }],
  }),

  // 2. 未连上团队（null）→ inactive
  baseScene('no-team', { noTeam: true }),

  // 3. 单个 Bot 运行：阶段 + steps + 预览文本
  baseScene('bot-working', {
    bots: [bot('b1', 'Coder')],
    workBots: [{ botId: 'b1', roomId: '', since: 1000, tool: 'bash', said: '', switching: false }],
    tasks: [],
  }),

  // 4. 两个 Bot 同时跑：只保留一条实况，badgeCount = 1，较新 since 优先
  baseScene('two-bots', {
    bots: [bot('b1', 'Coder'), bot('b2', 'Writer')],
    workBots: [
      { botId: 'b1', roomId: '', since: 2000, tool: 'bash', said: '', switching: false },
      { botId: 'b2', roomId: '', since: 1000, tool: 'web_search', said: '', switching: false },
    ],
  }),

  // 5. 群里发言：标题取群名，detail = 发言人 · 短语
  baseScene('room-working', {
    bots: [bot('b1', 'Coder'), bot('b2', 'Writer')],
    rooms: [room('r1', 'You, Team')],
    roomWorks: [{ roomId: 'r1', members: [{ botId: 'b2', since: 3000, speaking: true, tool: 'bash', said: '' }] }],
  }),

  // 6. 同一回合 steps 累积（since 不变）
  baseScene('steps-accumulate', {
    bots: [bot('b1', 'Coder')],
    workBots: [{ botId: 'b1', roomId: '', since: 1000, tool: 'bash', said: '', switching: false }],
    prev: [{ key: 'bot:b1', targetKind: 'bot', targetId: 'b1', name: 'Coder', character: 'bot', sinceMs: 1000, stage: 'search', stepsCsv: 'thinking,search' }],
  }),

  // 7. 换回合（since 变化）→ steps 清空重建
  baseScene('steps-new-turn', {
    bots: [bot('b1', 'Coder')],
    workBots: [{ botId: 'b1', roomId: '', since: 2000, tool: 'read', said: '', switching: false }],
    prev: [{ key: 'bot:b1', targetKind: 'bot', targetId: 'b1', name: 'Coder', character: 'bot', sinceMs: 1000, stage: 'thinking', stepsCsv: 'thinking' }],
  }),

  // 8. steps 最多 4 条（同阶段去重、超出裁掉最旧）
  baseScene('steps-cap-four', {
    bots: [bot('b1', 'Coder')],
    workBots: [{ botId: 'b1', roomId: '', since: 1000, tool: 'bash', said: '', switching: false }],
    prev: [{ key: 'bot:b1', targetKind: 'bot', targetId: 'b1', name: 'Coder', character: 'bot', sinceMs: 1000, stage: 'write', stepsCsv: 'thinking,search,browse,write,memory' }],
  }),

  // 9. 等待一条（审批）：标题取 Bot 名，leadText 去掉裸工具前缀
  baseScene('waiting-one', {
    bots: [bot('b1', 'Coder')],
    inbox: [{ id: 'i1', kind: 'approval', group: 'decide', at: 9000, botId: 'b1', summary: 'run_command: deploy' }],
  }),

  // 10. 等待多条：badge = 总数-1，分组取前 3 类 + 其他
  baseScene('waiting-many', {
    bots: [bot('b1', 'Coder')],
    inbox: [
      { id: 'i1', kind: 'approval', group: 'decide', at: 9000, botId: 'b1', summary: 'deploy' },
      { id: 'i2', kind: 'question', group: 'decide', at: 8000, botId: 'b1', summary: 'Which env?' },
      { id: 'i3', kind: 'secret', group: 'decide', at: 7000, botId: 'b1', summary: 'TOKEN' },
      { id: 'i4', kind: 'connector', group: 'decide', at: 6000, botId: 'b1', summary: 'GitHub' },
      { id: 'i5', kind: 'view', group: 'decide', at: 5000, botId: 'b1', summary: 'Form' },
    ],
  }),

  // 11. 运行 → 完成：settle 停留 15s（preview 用 Bot.preview）
  baseScene('settle-done', {
    bots: [bot('b1', 'Coder', { preview: 'Deployed to staging' })],
    prev: [{ key: 'bot:b1', targetKind: 'bot', targetId: 'b1', name: 'Coder', character: 'bot', sinceMs: 1000, stage: 'command', stepsCsv: 'command' }],
  }),

  // 12. 运行 → 失败：blocked 决定 failed，文案取 code
  baseScene('settle-failed', {
    bots: [bot('b1', 'Coder', { blocked: { code: 'rate_limited' } })],
    prev: [{ key: 'bot:b1', targetKind: 'bot', targetId: 'b1', name: 'Coder', character: 'bot', sinceMs: 1000, stage: 'command', stepsCsv: 'command' }],
  }),

  // 13. settle 已过期 → inactive
  baseScene('settle-expired', {
    bots: [bot('b1', 'Coder')],
    settle: { kind: 'done', targetKey: 'bot:b1', targetKind: 'bot', targetId: 'b1', title: 'Coder', character: 'bot', detailText: 'Done', publicText: '已完成', untilMs: 9000 },
  }),

  // 14. activity 兜底（work.bots 尚未填充）
  baseScene('activity-fallback', {
    bots: [bot('b1', 'Coder')],
    activities: [{ botId: 'b1', word: 'searching' }],
  }),

  // 15. 群里切发言人但回合未换：roundSince 沿用上一份，steps 不清零
  baseScene('round-since-kept', {
    bots: [bot('b1', 'Coder'), bot('b2', 'Writer')],
    rooms: [room('r1', 'Squad')],
    roomWorks: [{ roomId: 'r1', members: [{ botId: 'b2', since: 9000, speaking: true, tool: 'bash', said: '' }] }],
    prev: [{ key: 'room:r1', targetKind: 'room', targetId: 'r1', name: 'Squad', character: 'room', sinceMs: 1000, roundSinceMs: 500, stage: 'command', stepsCsv: 'command' }],
  }),

  // 16. 前台打开的目标不弹自己的结算（activeChat 排除后无候选 → inactive）
  baseScene('foreground-suppress-settle', {
    activeChatKind: 'bot',
    activeChatId: 'b1',
    bots: [bot('b1', 'Coder')],
    prev: [{ key: 'bot:b1', targetKind: 'bot', targetId: 'b1', name: 'Coder', character: 'bot', sinceMs: 1000, stage: 'command', stepsCsv: 'command' }],
  }),
];

// ------------------------------------------------------------------ 驱动上游

function toUpstreamTeam(scene) {
  if (scene.noTeam) return null;
  const work = {
    bots: {},
    rooms: {},
    turns: {},
    agents: {},
    approvals: [],
  };
  for (const w of scene.workBots) {
    work.bots[w.botId] = {
      ...(w.roomId === '' ? {} : { roomId: w.roomId }),
      since: w.since,
      tool: w.tool,
      said: w.said,
      switching: w.switching,
    };
  }
  for (const rw of scene.roomWorks) {
    work.rooms[rw.roomId] = rw.members.map(m => ({ botId: m.botId, since: m.since, speaking: m.speaking, tool: m.tool, said: m.said }));
  }
  for (const t of scene.turns) work.turns[t.key] = t.at;
  const activity = {};
  for (const a of scene.activities) activity[a.botId] = a.word;
  const bots = scene.bots.map(b => ({
    ...b,
    failures: b.failures ?? {},
    tasks: scene.tasks.filter(t => t.botId === b.id).map(t => ({ ...t })),
  }));
  return {
    bots,
    rooms: scene.rooms,
    work,
    activity,
    inbox: { items: scene.inbox },
    botTails: {},
  };
}

function toPrevSnapshot(scene) {
  if (scene.prev.length === 0 && scene.settle === null) return null;
  const tracked = scene.prev.map(p => ({
    key: p.key,
    targetKind: p.targetKind,
    targetId: p.targetId,
    name: p.name,
    character: p.character,
    sinceMs: p.sinceMs,
    ...(p.roundSinceMs === undefined ? {} : { roundSinceMs: p.roundSinceMs }),
    stage: p.stage,
    steps: p.stepsCsv === '' ? [] : p.stepsCsv.split(','),
  }));
  const settle = scene.settle === null ? null : { detailText: '', publicText: '', eventId: '', deepLink: '', avatarColor: undefined, ...scene.settle };
  return { tracked, settle };
}

const cases = [];
for (const scene of SCENES) {
  const result = live.reduceLiveActivity(toUpstreamTeam(scene), {
    hostId: scene.hostId,
    prefs: { enabled: scene.enabled, liveActivity: scene.liveActivity, preview: scene.preview },
    locale: scene.locale,
    isForeground: scene.isForeground,
    activeChat: scene.activeChatKind === '' ? null : { kind: scene.activeChatKind, id: scene.activeChatId },
    prevSnapshot: toPrevSnapshot(scene),
    nowMs: scene.nowMs,
  });
  const p = result.payload;
  cases.push({
    scene,
    expected: {
      name: scene.name,
      active: p.active === true,
      enabled: p.enabled === true,
      kind: p.kind ?? '',
      title: p.title ?? '',
      badgeCount: p.badgeCount ?? 0,
      stage: p.stage ?? '',
      stepsCsv: Array.isArray(p.steps) ? p.steps.join(',') : '',
      waitKindsCsv: Array.isArray(p.waitGroups) ? p.waitGroups.map(g => g.kind).join(',') : '',
      waitCountsCsv: Array.isArray(p.waitGroups) ? p.waitGroups.map(g => g.count).join(',') : '',
      settleDelayMs: result.settleDelayMs ?? 0,
      text: p.text ?? '',
      settleKind: result.nextSnapshot?.settle ? result.nextSnapshot.settle.kind : '',
    },
  });
}

// 节流窗口常量（上游与鸿蒙驱动层共用 800ms；这里只记录上游 settle 常量供断言）
const constants = { liveSettleMs: live.LIVE_SETTLE_MS };

// ------------------------------------------------------------------ 输出

const payload = {
  rnRoot,
  generatedBy: 'tools/parity/gen-live-activity-parity.mjs',
  constants,
  cases,
};
writeFileEnsured(jsonOut, JSON.stringify(payload, null, 2) + '\n');

const q = etsString;
let ets = `// 由 \`tools/parity/gen-live-activity-parity.mjs\` 从 RN v0.4.14 源码机械生成。
// **不要手改**：唯一来源是 \`tools/parity/live-activity-parity.json\`，重跑生成器即可更新。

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

export const LIVE_SETTLE_MS_EXPECTED: number = ${constants.liveSettleMs};

export const LIVE_SCENES: LiveScene[] = [
`;

for (const c of cases) {
  const s = c.scene;
  ets += '  {\n';
  ets += `    name: ${q(s.name)}, noTeam: ${s.noTeam === true}, enabled: ${s.enabled}, liveActivity: ${s.liveActivity}, preview: ${s.preview},\n`;
  ets += `    locale: ${q(s.locale)}, isForeground: ${s.isForeground}, nowMs: ${s.nowMs}, activeChatKind: ${q(s.activeChatKind)}, activeChatId: ${q(s.activeChatId)}, hostId: ${q(s.hostId)},\n`;
  ets += '    bots: [';
  ets += s.bots.map(b => `{ id: ${q(b.id)}, name: ${q(b.name)}, color: ${q(b.color ?? '')}, shape: ${q(b.avatar?.shape ?? '')}, sessionId: ${q(b.sessionId ?? '')}, latestTurn: ${b.latestTurn ?? -1}, blockedRoomId: ${q(b.blocked?.roomId ?? '')}, blockedCode: ${q(b.blocked?.code ?? '')}, preview: ${q(b.preview ?? '')} }`).join(', ');
  ets += '],\n';
  ets += `    rooms: [${s.rooms.map(r => `{ id: ${q(r.id)}, name: ${q(r.name)}, named: ${r.named === true}, sessionId: ${q(r.sessionId ?? '')}, preview: ${q(r.preview ?? '')} }`).join(', ')}],\n`;
  ets += `    workBots: [${s.workBots.map(w => `{ botId: ${q(w.botId)}, roomId: ${q(w.roomId)}, since: ${w.since}, tool: ${q(w.tool)}, said: ${q(w.said)}, switching: ${w.switching} }`).join(', ')}],\n`;
  ets += `    roomWorks: [${s.roomWorks.map(rw => `{ roomId: ${q(rw.roomId)}, members: [${rw.members.map(m => `{ botId: ${q(m.botId)}, since: ${m.since}, speaking: ${m.speaking}, tool: ${q(m.tool)}, said: ${q(m.said)} }`).join(', ')}] }`).join(', ')}],\n`;
  ets += `    turns: [${s.turns.map(t => `{ key: ${q(t.key)}, at: ${t.at} }`).join(', ')}],\n`;
  ets += `    activities: [${s.activities.map(a => `{ botId: ${q(a.botId)}, word: ${q(a.word)} }`).join(', ')}],\n`;
  ets += `    inbox: [${s.inbox.map(i => `{ id: ${q(i.id)}, kind: ${q(i.kind)}, group: ${q(i.group)}, at: ${i.at}, botId: ${q(i.botId ?? '')}, roomId: ${q(i.roomId ?? '')}, sessionId: ${q(i.sessionId ?? '')}, summary: ${q(i.summary ?? '')} }`).join(', ')}],\n`;
  ets += `    tasks: [${s.tasks.map(t => `{ botId: ${q(t.botId)}, id: ${q(t.id)}, status: ${q(t.status)}, roomId: ${q(t.roomId ?? '')}, sessionId: ${q(t.sessionId ?? '')}, title: ${q(t.title ?? '')}, error: ${q(t.error ?? '')}, startedAt: ${t.startedAt ?? 0}, updatedAt: ${t.updatedAt ?? 0}, endedAt: ${t.endedAt ?? 0} }`).join(', ')}],\n`;
  ets += `    prev: [${s.prev.map(p => `{ key: ${q(p.key)}, targetKind: ${q(p.targetKind)}, targetId: ${q(p.targetId)}, name: ${q(p.name)}, character: ${q(p.character)}, sinceMs: ${p.sinceMs}, roundSinceMs: ${p.roundSinceMs === undefined ? -1 : p.roundSinceMs}, stage: ${q(p.stage)}, stepsCsv: ${q(p.stepsCsv)} }`).join(', ')}],\n`;
  if (s.settle === null) {
    ets += '    hasSettle: false, settle: new LiveSceneSettle(),\n';
  } else {
    ets += `    hasSettle: true, settle: { kind: ${q(s.settle.kind)}, targetKey: ${q(s.settle.targetKey)}, targetKind: ${q(s.settle.targetKind)}, targetId: ${q(s.settle.targetId)}, title: ${q(s.settle.title)}, character: ${q(s.settle.character)}, detailText: ${q(s.settle.detailText)}, publicText: ${q(s.settle.publicText)}, untilMs: ${s.settle.untilMs} },\n`;
  }
  ets += '  },\n';
}

ets += `];

export const LIVE_EXPECTS: LiveExpect[] = [
`;
for (const c of cases) {
  const e = c.expected;
  ets += `  { name: ${q(e.name)}, active: ${e.active}, enabled: ${e.enabled}, kind: ${q(e.kind)}, title: ${q(e.title)}, badgeCount: ${e.badgeCount}, stage: ${q(e.stage)}, stepsCsv: ${q(e.stepsCsv)}, waitKindsCsv: ${q(e.waitKindsCsv)}, waitCountsCsv: ${q(e.waitCountsCsv)}, settleDelayMs: ${e.settleDelayMs}, text: ${q(e.text)}, settleKind: ${q(e.settleKind)} },\n`;
}
ets += '];\n';

// 生成数据里含 `failures/tasks` 占位字段，测试侧会忽略（任务由 tasks 表单独注入）。
writeFileEnsured(etsOut, ets);

process.stdout.write(`wrote ${jsonOut} (${cases.length} cases) and ${etsOut}\n`);
