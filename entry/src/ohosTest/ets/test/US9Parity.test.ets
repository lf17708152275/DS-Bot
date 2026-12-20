// US9（应用更新通道 + Release Notes）对拍单测（T052，D-017 机制）。
//
// 「对拍」= 同一组输入分别喂给 RN v0.4.12 与鸿蒙侧实现，比对输出。期望值不是手写
// 猜测，而是在 Node 24 里**真实跑 RN 源码**得到的：
//
//   node --experimental-strip-types gen-us9-parity.mjs
//     - mobile/src/team/app-update.ts        零剥离直跑（纯逻辑）
//     - mobile/src/team/app-update-store.ts  只 mock react / react-native /
//       ../store.ts / ./app-update-native；checkAndroidUpdate 经注入替身替换，
//       isEligibleVersion / parseSnapshot 仍用真实现
//     - ds-bot/src/shared/release-notes.js + semver.js  零剥离直跑
//   产出 tmp/us9-parity.json（唯一来源），并由同一对象机械生成 US9ParityData.ets。
//
// 覆盖：semver 19 向量（含 prerelease 边界）、通道 17 向量（stable 拒 prerelease /
// alpha 收 prerelease / alpha→同核 stable 转正）、通道名归一 6、safeHttpsUrl 18、
// 镜像归一 6、SHA256SUMS 7、下载表剥离 2、大小 6、Release Notes pending 9 / entry 5 /
// select 7（zh / zh-TW / fr 回退）/ 外链 7 / semver 5 / compare 6、状态机 6 场景
// （manual / 节流 / 保存镜像作废在途 / 切通道复位 / 无更新 / 失败）。
//
// 已知等价差异（不断言）：
//   - RN 有本地 APK 缓存：冷启水合到 `ready`；鸿蒙无缓存（不自装 HAP），同一快照水合到
//     `available`。断言处用 `mapPhase()` 做一次显式映射（ready→available），其余阶段同名。
//   - RN `downloading` / `installing→ready` 链路在鸿蒙不可达（install() 只拉起应用市场），
//     不参与对拍（D-073）。
//   - `dismissed` + `updatePromptedVersion` 落盘是鸿蒙侧新增（RN 没有「不再提示」）：
//     单独用例断言不变量，期望值不是 RN 产物（注释已标明）。

import { describe, it, expect } from '@ohos/hypium';
import { Prefs } from '../../../main/ets/data/Models';
import {
  AppUpdatePorts,
  AppUpdateStore,
  CheckUpdateOptions,
  defaultUpdateChannel,
  formatMegabytes,
  isEligibleVersion,
  isNewerVersion,
  isPrereleaseVersion,
  isSafeUpdateUrl,
  normalizeMirrorBase,
  normalizeUpdateChannel,
  parseSha256Sums,
  PersistedUpdateSnapshot,
  PHASE_AVAILABLE,
  PHASE_DISMISSED,
  PHASE_ERROR,
  PHASE_IDLE,
  ReleaseInfo,
  serializeSnapshot,
  stripDownloadTable,
  UpdateCheckResult,
  UpdateSaveResult
} from '../../../main/ets/services/AppUpdate';
import {
  cleanSemver,
  compareSemver,
  getReleaseEntry,
  pendingReleaseVersions,
  safeHttpsUrl,
  selectReleaseNotes
} from '../../../main/ets/data/ReleaseNotes';
import {
  ReleaseNoteBlock,
  ReleaseNotesEntry,
  releaseNotesData,
  ReleaseSponsorNote
} from '../../../main/ets/data/ReleaseNotesData';
import {
  ParityChannelRow,
  ParityCompareRow,
  ParityEligibleRow,
  ParityMbRow,
  ParityMirrorRow,
  ParityNotesEntryRow,
  ParityNotesPendingRow,
  ParityNotesSelectRow,
  ParityNotesSemverRow,
  ParityNotesUrlRow,
  ParitySemverRow,
  ParityStoreScenarios,
  ParityStripRow,
  ParitySumsRow,
  ParityUrlRow,
  US9_CHANNELS,
  US9_ELIGIBLE,
  US9_MEGABYTES,
  US9_MIRRORS,
  US9_NOTES_COMPARE,
  US9_NOTES_ENTRY,
  US9_NOTES_PENDING,
  US9_NOTES_SELECT,
  US9_NOTES_SEMVER,
  US9_NOTES_URLS,
  US9_SEMVER,
  US9_STORE,
  US9_STRIP,
  US9_SUMS,
  US9_URLS
} from './US9ParityData';

// ---------------------------------------------------------------- 状态机替身

/** 内存 prefs + 可编程 check/openStore（对齐 RN 测试里的 `globalThis.__updMocks`）。 */
class UpdateHarness {
  prefs: Prefs = new Prefs();
  networkCalls: number = 0;
  opened: string[] = [];
  nowMs: number = 1700000000000;
  checkImpl: (options: CheckUpdateOptions) => Promise<UpdateCheckResult> =
    (options: CheckUpdateOptions): Promise<UpdateCheckResult> => Promise.resolve(new UpdateCheckResult());

  ports(version: string): AppUpdatePorts {
    const ports = new AppUpdatePorts();
    ports.currentVersion = (): string => version;
    ports.now = (): number => this.nowMs;
    ports.readPrefs = (): Promise<Prefs> => Promise.resolve(this.prefs);
    ports.writePrefs = (patch: Prefs): Promise<void> => {
      this.prefs = patch;
      return Promise.resolve();
    };
    ports.checkUpdate = (options: CheckUpdateOptions): Promise<UpdateCheckResult> => {
      this.networkCalls += 1;
      return this.checkImpl(options);
    };
    ports.openStore = (release: ReleaseInfo): Promise<boolean> => {
      this.opened.push(release.version);
      return Promise.resolve(true);
    };
    return ports;
  }
}

function availableResult(version: string): UpdateCheckResult {
  const release = new ReleaseInfo();
  release.version = version;
  release.hapName = 'DS-Bot-' + version + '-harmony.hap';
  release.sha256 = 'a'.repeat(64);
  release.size = 40000000;
  release.downloadUrls = ['https://example.com/a.hap'];
  release.releasePageUrl = 'https://github.com/Fei-Craft/DS-Bot/releases/tag/v' + version;
  release.notes = 'Bug fixes';
  const result = new UpdateCheckResult();
  result.status = 'available';
  result.release = release;
  result.etag = '"e1"';
  return result;
}

/** RN `ready` → 鸿蒙 `available`（无本地 HAP 缓存，D-073）。 */
function mapPhase(rnPhase: string): string {
  return rnPhase === 'ready' ? PHASE_AVAILABLE : rnPhase;
}

/** 与生成器 `NOTES_FIXTURE` 逐字一致的 Release Notes 夹具。 */
function notesFixture(): ReleaseNotesEntry[] {
  const out: ReleaseNotesEntry[] = [];

  const first = new ReleaseNotesEntry();
  first.version = '0.3.10';
  const zh = new ReleaseNoteBlock();
  zh.intro = '欢迎';
  zh.items = ['甲', '乙'];
  const sponsor = new ReleaseSponsorNote();
  sponsor.title = '赞助';
  sponsor.body = '正文';
  sponsor.provider = 'modelgo';
  sponsor.url = 'https://modelgo.ai/x';
  zh.sponsor = sponsor;
  first.notes.set('zh', zh);
  const en = new ReleaseNoteBlock();
  en.items = ['a', 'b'];
  first.notes.set('en', en);
  out.push(first);

  const second = new ReleaseNotesEntry();
  second.version = '0.4.10';
  const secondZh = new ReleaseNoteBlock();
  secondZh.items = ['本轮'];
  second.notes.set('zh', secondZh);
  const secondEn = new ReleaseNoteBlock();
  secondEn.items = ['cycle'];
  second.notes.set('en', secondEn);
  out.push(second);

  const third = new ReleaseNotesEntry();
  third.version = '0.4.11';
  const thirdZh = new ReleaseNoteBlock();
  thirdZh.items = ['正式'];
  third.notes.set('zh', thirdZh);
  const thirdEn = new ReleaseNoteBlock();
  thirdEn.items = ['stable'];
  third.notes.set('en', thirdEn);
  out.push(third);

  return out;
}

function snapshotFor(version: string, checkedAt: number, appVersion: string): string {
  const snapshot = new PersistedUpdateSnapshot();
  snapshot.appVersion = appVersion;
  snapshot.channel = 'stable';
  snapshot.mirror = '';
  snapshot.checkedAt = checkedAt;
  snapshot.status = 'available';
  snapshot.release = availableResult(version).release;
  snapshot.etag = '"e1"';
  return serializeSnapshot(snapshot);
}

export default function us9ParityTest(): void {
  describe('US9Parity', () => {
    it('semverComparisonMatchesRn', 0, () => {
      const rows: ParitySemverRow[] = US9_SEMVER;
      expect(rows.length > 0).assertTrue();
      for (let i = 0; i < rows.length; i += 1) {
        const row = rows[i];
        expect(isNewerVersion(row.candidate, row.current)).assertEqual(row.newer);
      }
    });

    it('channelEligibilityMatchesRn', 0, () => {
      const rows: ParityEligibleRow[] = US9_ELIGIBLE;
      for (let i = 0; i < rows.length; i += 1) {
        const row = rows[i];
        expect(isEligibleVersion(row.candidate, row.current, row.channel)).assertEqual(row.eligible);
        expect(isPrereleaseVersion(row.candidate)).assertEqual(row.prerelease);
        expect(defaultUpdateChannel(row.current)).assertEqual(row.defaultChannel);
      }
      const channels: ParityChannelRow[] = US9_CHANNELS;
      for (let i = 0; i < channels.length; i += 1) {
        expect(normalizeUpdateChannel(channels[i].value)).assertEqual(channels[i].normalized);
      }
    });

    it('safeUpdateUrlMatchesRn', 0, () => {
      const rows: ParityUrlRow[] = US9_URLS;
      for (let i = 0; i < rows.length; i += 1) {
        const row = rows[i];
        expect(isSafeUpdateUrl(row.input, row.allowLoopback)).assertEqual(row.safe);
      }
      const mirrors: ParityMirrorRow[] = US9_MIRRORS;
      for (let i = 0; i < mirrors.length; i += 1) {
        const saved: UpdateSaveResult = normalizeMirrorBase(mirrors[i].input);
        expect(saved.ok).assertEqual(mirrors[i].ok);
        expect(saved.value).assertEqual(mirrors[i].value);
      }
    });

    it('downloadMetadataHelpersMatchRn', 0, () => {
      const sums: ParitySumsRow[] = US9_SUMS;
      for (let i = 0; i < sums.length; i += 1) {
        expect(parseSha256Sums(sums[i].text, sums[i].file)).assertEqual(sums[i].sha);
      }
      const strip: ParityStripRow[] = US9_STRIP;
      for (let i = 0; i < strip.length; i += 1) {
        expect(stripDownloadTable(strip[i].body)).assertEqual(strip[i].out);
      }
      const sizes: ParityMbRow[] = US9_MEGABYTES;
      for (let i = 0; i < sizes.length; i += 1) {
        expect(formatMegabytes(sizes[i].bytes)).assertEqual(sizes[i].out);
      }
    });

    it('releaseNotesSelectionMatchesRn', 0, () => {
      const fixture = notesFixture();
      const pending: ParityNotesPendingRow[] = US9_NOTES_PENDING;
      for (let i = 0; i < pending.length; i += 1) {
        const row = pending[i];
        const versions: string[] = pendingReleaseVersions(row.current, row.lastSeen, fixture);
        expect(versions.join(',')).assertEqual(row.versions.join(','));
      }
      const entries: ParityNotesEntryRow[] = US9_NOTES_ENTRY;
      for (let i = 0; i < entries.length; i += 1) {
        const hit = getReleaseEntry(entries[i].version, fixture);
        expect(hit === undefined ? '' : hit.version).assertEqual(entries[i].hit);
      }
      const select: ParityNotesSelectRow[] = US9_NOTES_SELECT;
      for (let i = 0; i < select.length; i += 1) {
        const row = select[i];
        const entry = getReleaseEntry(row.version, fixture);
        const block = selectReleaseNotes(entry, row.locale);
        expect(block === undefined ? '' : block.intro).assertEqual(row.intro);
        expect(block === undefined ? '' : block.items.join('|')).assertEqual(row.items.join('|'));
        expect(block === undefined ? '' : block.outro).assertEqual(row.outro);
        const sponsorTitle = block === undefined || block.sponsor === undefined ? '' : block.sponsor.title;
        expect(sponsorTitle).assertEqual(row.sponsorTitle);
        const sponsorUrl = block === undefined || block.sponsor === undefined ? '' : block.sponsor.url;
        expect(sponsorUrl).assertEqual(row.sponsorUrl);
      }
    });

    it('releaseNotesUrlAndSemverMatchRn', 0, () => {
      const urls: ParityNotesUrlRow[] = US9_NOTES_URLS;
      for (let i = 0; i < urls.length; i += 1) {
        expect(safeHttpsUrl(urls[i].input)).assertEqual(urls[i].out);
      }
      const semverRows: ParityNotesSemverRow[] = US9_NOTES_SEMVER;
      for (let i = 0; i < semverRows.length; i += 1) {
        expect(cleanSemver(semverRows[i].input)).assertEqual(semverRows[i].clean);
      }
      const compareRows: ParityCompareRow[] = US9_NOTES_COMPARE;
      for (let i = 0; i < compareRows.length; i += 1) {
        expect(compareSemver(compareRows[i].a, compareRows[i].b)).assertEqual(compareRows[i].cmp);
      }
      // 线上数据完整性（v0.4.15 再生成，D-116）：RELEASE_NOTES 39 条、最新 0.4.15、中文条目非空。
      const releases = releaseNotesData();
      expect(releases.length).assertEqual(39);
      expect(releases[0].version).assertEqual('0.4.15');
      const block = selectReleaseNotes(releases[0], 'zh');
      expect(block !== undefined).assertTrue();
      expect(block === undefined ? 0 : block.items.length > 0).assertTrue();
    });

    it('storeManualAndThrottleMatchRn', 0, async () => {
      const expected: ParityStoreScenarios = US9_STORE;

      // 1) 手动检查 → available
      const manualHarness = new UpdateHarness();
      manualHarness.checkImpl = (options: CheckUpdateOptions): Promise<UpdateCheckResult> =>
        Promise.resolve(availableResult(expected.manual.version));
      const manualStore = new AppUpdateStore(manualHarness.ports('0.3.10'));
      await manualStore.check(true);
      expect(manualStore.state.phase).assertEqual(mapPhase(expected.manual.phase));
      expect(manualStore.state.channel).assertEqual(expected.manual.channel);
      expect(manualStore.state.release === undefined ? '' : manualStore.state.release.version)
        .assertEqual(expected.manual.version);
      expect(manualHarness.networkCalls).assertEqual(1);

      // 2) 节流：10s 前的快照命中，水合 + 不发网络
      const throttleHarness = new UpdateHarness();
      throttleHarness.checkImpl = (options: CheckUpdateOptions): Promise<UpdateCheckResult> =>
        Promise.resolve(new UpdateCheckResult());
      throttleHarness.prefs.updateSnapshot = snapshotFor(expected.manual.version,
        throttleHarness.nowMs - 10000, '0.3.10');
      const throttleStore = new AppUpdateStore(throttleHarness.ports('0.3.10'));
      await throttleStore.check(false);
      expect(throttleHarness.networkCalls).assertEqual(expected.throttle.networkCalls);
      expect(throttleStore.state.phase).assertEqual(mapPhase(expected.throttle.phase));
      expect(throttleStore.state.release === undefined ? '' : throttleStore.state.release.version)
        .assertEqual(expected.throttle.version);
    });

    it('storeMirrorInvalidateMatchesRn', 0, async () => {
      const expected: ParityStoreScenarios = US9_STORE;
      const harness = new UpdateHarness();
      let checkSettled: boolean = false;
      let releaseCheck: (value: UpdateCheckResult) => void = (value: UpdateCheckResult): void => undefined;
      harness.checkImpl = (options: CheckUpdateOptions): Promise<UpdateCheckResult> => {
        checkSettled = true;
        return new Promise<UpdateCheckResult>((resolve: (value: UpdateCheckResult) => void) => {
          releaseCheck = resolve;
        });
      };
      const store = new AppUpdateStore(harness.ports('0.3.10'));
      const inFlight = store.check(true);
      expect(store.state.phase).assertEqual('checking');
      await Promise.resolve();
      expect(checkSettled).assertTrue();
      const saved: UpdateSaveResult = await store.saveMirror(expected.mirrorInvalidate.savedValue + '/');
      expect(saved.ok).assertEqual(expected.mirrorInvalidate.saved);
      expect(saved.value).assertEqual(expected.mirrorInvalidate.savedValue);
      expect(store.state.phase).assertEqual(expected.mirrorInvalidate.phaseAfterSave);
      releaseCheck(availableResult(expected.manual.version));
      await inFlight;
      expect(store.state.phase).assertEqual(expected.mirrorInvalidate.phaseAfterStale);
      expect(store.state.release === undefined).assertEqual(expected.mirrorInvalidate.releaseAfterStale);
    });

    it('storeChannelSwitchResetsMatchesRn', 0, async () => {
      const expected: ParityStoreScenarios = US9_STORE;
      const harness = new UpdateHarness();
      harness.prefs.updateChannel = 'alpha';
      harness.checkImpl = (options: CheckUpdateOptions): Promise<UpdateCheckResult> =>
        Promise.resolve(availableResult(expected.channelSave.beforeVersion));
      const store = new AppUpdateStore(harness.ports('0.4.6'));
      await store.check(true);
      expect(store.state.channel).assertEqual('alpha');
      const before = store.state.release === undefined ? '' : store.state.release.version;
      expect(before).assertEqual(expected.channelSave.beforeVersion);
      const switched: UpdateSaveResult = await store.saveChannel('stable');
      expect(switched.ok).assertEqual(expected.channelSave.saved);
      expect(switched.value).assertEqual(expected.channelSave.savedValue);
      expect(store.state.channel).assertEqual(expected.channelSave.channel);
      expect(store.state.phase).assertEqual(expected.channelSave.phase);
      expect(store.state.release === undefined).assertEqual(expected.channelSave.release);
    });

    it('storeTerminalStatesMatchRn', 0, async () => {
      const expected: ParityStoreScenarios = US9_STORE;

      const upToDateHarness = new UpdateHarness();
      upToDateHarness.checkImpl = (options: CheckUpdateOptions): Promise<UpdateCheckResult> => {
        const result = new UpdateCheckResult();
        result.status = 'up-to-date';
        return Promise.resolve(result);
      };
      const upToDateStore = new AppUpdateStore(upToDateHarness.ports('0.3.10'));
      await upToDateStore.check(true);
      expect(upToDateStore.state.phase).assertEqual(expected.upToDate.phase);
      expect(upToDateStore.state.release === undefined).assertEqual(expected.upToDate.release);

      const failHarness = new UpdateHarness();
      failHarness.checkImpl = (options: CheckUpdateOptions): Promise<UpdateCheckResult> =>
        Promise.reject(new Error(expected.failure.error));
      const failStore = new AppUpdateStore(failHarness.ports('0.3.10'));
      await failStore.check(true);
      expect(failStore.state.phase).assertEqual(PHASE_ERROR);
      expect(failStore.state.error).assertEqual(expected.failure.error);
    });

    it('dismissSuppressesRepeatPrompt', 0, async () => {
      // 鸿蒙侧新增语义（D-073；RN 没有「不再提示」）：同一版本 dismiss 后再次检查仍是
      // dismissed；出现更新的版本则重新 available。期望为不变量，不由 RN 生成。
      const harness = new UpdateHarness();
      harness.checkImpl = (options: CheckUpdateOptions): Promise<UpdateCheckResult> =>
        Promise.resolve(availableResult('0.4.0'));
      const store = new AppUpdateStore(harness.ports('0.3.10'));
      await store.check(true);
      expect(store.state.phase).assertEqual(PHASE_AVAILABLE);
      store.dismiss();
      expect(store.state.phase).assertEqual(PHASE_DISMISSED);
      // dismiss() 的 prefs 落盘是 fire-and-forget（`void persistPrompted`），等微任务队列清空再断言。
      await Promise.resolve();
      await Promise.resolve();
      await Promise.resolve();
      expect(harness.prefs.updatePromptedVersion).assertEqual('0.4.0');

      await store.check(true);
      expect(store.state.phase).assertEqual(PHASE_DISMISSED);

      harness.checkImpl = (options: CheckUpdateOptions): Promise<UpdateCheckResult> =>
        Promise.resolve(availableResult('0.4.1'));
      await store.check(true);
      expect(store.state.phase).assertEqual(PHASE_AVAILABLE);
      expect(store.state.release === undefined ? '' : store.state.release.version).assertEqual('0.4.1');
    });

    it('installOpensMarketplaceInsteadOfDownloading', 0, async () => {
      // D-073：install() 不走下载，直接拉起应用市场（端口替身记录版本号）。
      const harness = new UpdateHarness();
      harness.checkImpl = (options: CheckUpdateOptions): Promise<UpdateCheckResult> =>
        Promise.resolve(availableResult('0.4.0'));
      const store = new AppUpdateStore(harness.ports('0.3.10'));
      await store.check(true);
      await store.install();
      expect(harness.opened.join(',')).assertEqual('0.4.0');
      expect(store.state.phase).assertEqual(PHASE_AVAILABLE);
      expect(store.state.release === undefined).assertFalse();
      expect(PHASE_IDLE === 'idle').assertTrue();
    });
  });
}
