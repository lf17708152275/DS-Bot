// T029 / J-04 对拍：模型菜单纯逻辑 `data/ModelPicker.ets` ↔ RN v0.4.14 `team/model-picker.ts`。
//
// 期望值由 `tools/parity/gen-model-picker-parity.mjs` 在 Node 24 里真实跑上游源码生成
// （`tools/parity/model-picker-parity.json` → `ModelPickerParityData.ets`）。
// 本文件把同一批场景还原成 ArkTS 模型并逐字段（CSV）比对。

import { describe, it, expect } from '@ohos/hypium';
import {
  LocalAgentCustom, LocalAgentDetected, LocalAgentProfile, LocalAgentsView
} from '../../../main/ets/data/Models';
import {
  currentGroupId, effortLabel, effortStops, filterLocalAgents, filterModelGroups, groupModels,
  groupOpen, GroupOpenInput, localAgentModelsFor, LocalAgentEntry, mergeLocalAgents, ModelGroup,
  ModelItem, modelNameOf, normalizeLocalAgents, orderedEfforts, ReasonItem, Reasoning, toggledGroup
} from '../../../main/ets/data/ModelPicker';
import {
  PICK_AGENT_VIEW_CASES, PICK_CURRENT_GROUP_CASES, PICK_EFFORT_LABEL_CASES, PICK_EFFORT_ORDER_CASES,
  PICK_EFFORT_STOPS_CASES, PICK_FILTER_AGENT_CASES, PICK_FILTER_CASES, PICK_GROUP_CASES,
  PICK_GROUP_OPEN_CASES, PICK_LOCAL_MODELS_CASES, PICK_MERGE_CASES, PICK_MODELS,
  PickAgentCustomSeed, PickAgentDetectedSeed, PickAgentProfileSeed, PickAgentSeed,
  PickEffortSeed, PickModelSeed
} from './ModelPickerParityData';

function modelFromSeed(seed: PickModelSeed): ModelItem {
  const model = new ModelItem();
  model.ref = seed.ref;
  model.id = seed.id;
  model.name = seed.name;
  model.provider = seed.provider;
  model.providerName = seed.providerName;
  model.efforts = parseEfforts(seed.efforts);
  model.defaultEffort = seed.defaultEffort;
  return model;
}

function parseEfforts(seeds: PickEffortSeed[]): ReasonItem[] {
  const out: ReasonItem[] = [];
  for (let i = 0; i < seeds.length; i += 1) {
    const item = new ReasonItem();
    item.id = seeds[i].id;
    item.name = seeds[i].name;
    out.push(item);
  }
  return out;
}

/** `id:name,...` → ReasonItem[]（与生成器 effortsCsv 同构）。 */
function parseEffortsCsv(csv: string): ReasonItem[] {
  const out: ReasonItem[] = [];
  if (csv.length === 0) {
    return out;
  }
  const parts = csv.split(',');
  for (let i = 0; i < parts.length; i += 1) {
    const seg = parts[i];
    const colon = seg.indexOf(':');
    const item = new ReasonItem();
    item.id = colon >= 0 ? seg.substring(0, colon) : seg;
    item.name = colon >= 0 ? seg.substring(colon + 1) : '';
    out.push(item);
  }
  return out;
}

function modelsFromIdxs(csv: string): ModelItem[] {
  const out: ModelItem[] = [];
  if (csv.length === 0) {
    return out;
  }
  const parts = csv.split(',');
  for (let i = 0; i < parts.length; i += 1) {
    out.push(modelFromSeed(PICK_MODELS[Number(parts[i])]));
  }
  return out;
}

/** `label|ref1,ref2;;label|ref`（与生成器 groupsCsv 同构）。 */
function groupsCsv(groups: ModelGroup[]): string {
  const parts: string[] = [];
  for (let i = 0; i < groups.length; i += 1) {
    const refs: string[] = [];
    for (let j = 0; j < groups[i].models.length; j += 1) {
      refs.push(groups[i].models[j].ref);
    }
    parts.push(`${groups[i].label}|${refs.join(',')}`);
  }
  return parts.join(';;');
}

function agentFromSeed(seed: PickAgentSeed): LocalAgentEntry {
  const entry = new LocalAgentEntry();
  entry.route = seed.route;
  entry.name = seed.name;
  if (seed.signedInCsv === 'true') {
    entry.signedIn = true;
    entry.hasSignedIn = true;
  } else if (seed.signedInCsv === 'false') {
    entry.signedIn = false;
    entry.hasSignedIn = true;
  }
  return entry;
}

function signedInCsvOf(csv: string): boolean | undefined {
  if (csv === 'true') {
    return true;
  }
  if (csv === 'false') {
    return false;
  }
  return undefined;
}

function viewOfCase(detected: PickAgentDetectedSeed[], profiles: PickAgentProfileSeed[],
  custom: PickAgentCustomSeed[]): LocalAgentsView {
  const view = new LocalAgentsView();
  for (let i = 0; i < detected.length; i += 1) {
    const d = new LocalAgentDetected();
    d.route = detected[i].route;
    d.name = detected[i].name;
    d.version = detected[i].version;
    d.signIn = detected[i].signIn;
    d.signedIn = signedInCsvOf(detected[i].signedInCsv);
    view.detected.push(d);
  }
  for (let i = 0; i < profiles.length; i += 1) {
    const p = new LocalAgentProfile();
    p.id = profiles[i].id;
    p.route = profiles[i].route;
    p.baseRoute = profiles[i].baseRoute;
    p.name = profiles[i].name;
    p.displayName = profiles[i].displayName;
    p.version = profiles[i].version;
    p.signIn = profiles[i].signIn;
    p.signedIn = signedInCsvOf(profiles[i].signedInCsv);
    p.available = signedInCsvOf(profiles[i].availableCsv);
    view.profiles.push(p);
  }
  for (let i = 0; i < custom.length; i += 1) {
    const c = new LocalAgentCustom();
    c.route = custom[i].route;
    c.name = custom[i].name;
    c.command = custom[i].command;
    c.args = custom[i].argsCsv.length === 0 ? [] : custom[i].argsCsv.split(',');
    c.available = signedInCsvOf(custom[i].availableCsv);
    view.custom.push(c);
  }
  return view;
}

function agentEntryCsv(entry: LocalAgentEntry): string {
  let signed = '';
  if (entry.hasSignedIn) {
    signed = entry.signedIn === true ? 'true' : 'false';
  }
  return `${entry.route}~${entry.name}~${entry.baseRoute}~${entry.profileId}~${signed}`;
}

export default function modelPickerParityTest(): void {
  describe('ModelPickerParity', () => {
    it('groupModelsMatchRn', 0, () => {
      for (let i = 0; i < PICK_GROUP_CASES.length; i += 1) {
        const c = PICK_GROUP_CASES[i];
        expect(`${c.name}=${groupsCsv(groupModels(modelsFromIdxs(c.modelIdxsCsv)))}`).assertEqual(`${c.name}=${c.expectedCsv}`);
      }
    });

    it('filterModelGroupsMatchRn', 0, () => {
      for (let i = 0; i < PICK_FILTER_CASES.length; i += 1) {
        const c = PICK_FILTER_CASES[i];
        expect(`${c.name}=${groupsCsv(filterModelGroups(modelsFromIdxs(c.modelIdxsCsv), c.query))}`)
          .assertEqual(`${c.name}=${c.expectedCsv}`);
      }
    });

    it('currentGroupAndOpenMatchRn', 0, () => {
      for (let i = 0; i < PICK_CURRENT_GROUP_CASES.length; i += 1) {
        const c = PICK_CURRENT_GROUP_CASES[i];
        const got = currentGroupId(groupModels(modelsFromIdxs(c.modelIdxsCsv)), c.current.length === 0 ? undefined : c.current);
        expect(`${c.name}=${got === undefined ? '' : got}`).assertEqual(`${c.name}=${c.expected}`);
      }
      for (let i = 0; i < PICK_GROUP_OPEN_CASES.length; i += 1) {
        const c = PICK_GROUP_OPEN_CASES[i];
        const input = new GroupOpenInput();
        input.id = c.id;
        input.index = c.index;
        input.currentId = c.currentId.length === 0 ? undefined : c.currentId;
        input.filtering = c.filtering;
        if (c.manualCsv.length > 0) {
          const ids = c.manualCsv.split(',');
          for (let k = 0; k < ids.length; k += 1) {
            input.manual[ids[k]] = true;
          }
        }
        expect(`${c.name}=${groupOpen(input)}`).assertEqual(`${c.name}=${c.expected}`);
      }
      // toggledGroup：翻转后 manual[id] 取反，其余不变。
      const manual: Record<string, boolean> = { 'a': true, 'b': false };
      const toggled = toggledGroup(manual, 'a', true);
      expect(toggled['a']).assertFalse();
      expect(toggled['b']).assertFalse();
    });

    it('effortsMatchRn', 0, () => {
      for (let i = 0; i < PICK_EFFORT_ORDER_CASES.length; i += 1) {
        const c = PICK_EFFORT_ORDER_CASES[i];
        const got = orderedEfforts(parseEffortsCsv(c.effortsCsv)).map((e: ReasonItem): string => e.id).join(',');
        expect(`${c.name}=${got}`).assertEqual(`${c.name}=${c.expectedIdsCsv}`);
      }
      for (let i = 0; i < PICK_EFFORT_LABEL_CASES.length; i += 1) {
        const c = PICK_EFFORT_LABEL_CASES[i];
        const reasoning = new Reasoning();
        reasoning.efforts = parseEffortsCsv(c.effortsCsv);
        reasoning.defaultEffort = c.defaultEffort;
        const got = effortLabel(reasoning, c.effort.length === 0 ? undefined : c.effort);
        expect(`${c.name}=${got === undefined ? '' : got}`).assertEqual(`${c.name}=${c.expected}`);
      }
      for (let i = 0; i < PICK_EFFORT_STOPS_CASES.length; i += 1) {
        const c = PICK_EFFORT_STOPS_CASES[i];
        const reasoning = new Reasoning();
        reasoning.efforts = parseEffortsCsv(c.effortsCsv);
        reasoning.defaultEffort = c.defaultEffort;
        const stops = effortStops(reasoning);
        const parts: string[] = [];
        for (let j = 0; j < stops.length; j += 1) {
          parts.push(`${stops[j].effort}~${stops[j].label}`);
        }
        expect(`${c.name}=${parts.join(',')}`).assertEqual(`${c.name}=${c.expectedCsv}`);
      }
      // 本机默认模型展示名走 zh。
      const localDefault = new ModelItem();
      localDefault.ref = 'local-codex-cli/default';
      localDefault.id = 'default';
      localDefault.name = 'CLI default';
      expect(modelNameOf(localDefault)).assertEqual('CLI 默认');
    });

    it('localAgentsMatchRn', 0, () => {
      for (let i = 0; i < PICK_AGENT_VIEW_CASES.length; i += 1) {
        const c = PICK_AGENT_VIEW_CASES[i];
        const entries = normalizeLocalAgents(viewOfCase(c.detected, c.profiles, c.custom));
        const parts: string[] = [];
        for (let j = 0; j < entries.length; j += 1) {
          parts.push(agentEntryCsv(entries[j]));
        }
        expect(`${c.name}=${parts.join(';')}`).assertEqual(`${c.name}=${c.expectedCsv}`);
      }
      for (let i = 0; i < PICK_MERGE_CASES.length; i += 1) {
        const c = PICK_MERGE_CASES[i];
        const agents: LocalAgentEntry[] = [];
        for (let j = 0; j < c.agents.length; j += 1) {
          agents.push(agentFromSeed(c.agents[j]));
        }
        const merged = mergeLocalAgents(agents, modelsFromIdxs(c.rosterIdxsCsv),
          c.currentEngine.length === 0 ? undefined : c.currentEngine);
        const routes: string[] = [];
        const names: string[] = [];
        for (let j = 0; j < merged.length; j += 1) {
          routes.push(merged[j].route);
          names.push(merged[j].name);
        }
        expect(`${c.name}=${routes.join(',')}|${names.join(',')}`)
          .assertEqual(`${c.name}=${c.expectedRoutesCsv}|${c.expectedNamesCsv}`);
      }
      for (let i = 0; i < PICK_LOCAL_MODELS_CASES.length; i += 1) {
        const c = PICK_LOCAL_MODELS_CASES[i];
        const models = localAgentModelsFor(modelsFromIdxs(c.rosterIdxsCsv), c.agentRoute, c.agentName);
        const refs: string[] = [];
        const names: string[] = [];
        for (let j = 0; j < models.length; j += 1) {
          refs.push(models[j].ref);
          names.push(models[j].name);
        }
        expect(`${c.name}=${refs.join(',')}|${names.join(',')}`)
          .assertEqual(`${c.name}=${c.expectedRefsCsv}|${c.expectedNamesCsv}`);
      }
      for (let i = 0; i < PICK_FILTER_AGENT_CASES.length; i += 1) {
        const c = PICK_FILTER_AGENT_CASES[i];
        const agents: LocalAgentEntry[] = [];
        for (let j = 0; j < c.agents.length; j += 1) {
          agents.push(agentFromSeed(c.agents[j]));
        }
        const groups = filterLocalAgents(agents, modelsFromIdxs(c.rosterIdxsCsv), c.query);
        const parts: string[] = [];
        for (let j = 0; j < groups.length; j += 1) {
          const refs: string[] = [];
          for (let k = 0; k < groups[j].models.length; k += 1) {
            refs.push(groups[j].models[k].ref);
          }
          parts.push(`${groups[j].agent.route}~${refs.join(',')}`);
        }
        expect(`${c.name}=${parts.join(';')}`).assertEqual(`${c.name}=${c.expectedCsv}`);
      }
    });
  });
}
