// 由 `tmp/gen-us9-parity.mjs` 从 RN v0.4.12 源码生成（T052 对拍期望值）。
// **不要手改**：唯一来源是 `tmp/us9-parity.json`，重跑生成器即可更新。

export class ParitySemverRow {
  candidate: string = '';
  current: string = '';
  newer: boolean = false;
}

export class ParityEligibleRow {
  candidate: string = '';
  current: string = '';
  channel: string = '';
  eligible: boolean = false;
  prerelease: boolean = false;
  defaultChannel: string = '';
}

export class ParityChannelRow {
  value: string = '';
  normalized: string = '';
}

export class ParityUrlRow {
  input: string = '';
  allowLoopback: boolean = false;
  safe: boolean = false;
}

export class ParityMirrorRow {
  input: string = '';
  ok: boolean = false;
  value: string = '';
}

export class ParitySumsRow {
  text: string = '';
  file: string = '';
  sha: string = '';
}

export class ParityStripRow {
  body: string = '';
  out: string = '';
}

export class ParityMbRow {
  bytes: number = 0;
  out: string = '';
}

export class ParityNotesPendingRow {
  current: string = '';
  lastSeen: string = '';
  hadIdentity: boolean = false;
  versions: string[] = [];
}

export class ParityNotesEntryRow {
  version: string = '';
  hit: string = '';
}

export class ParityNotesSelectRow {
  version: string = '';
  locale: string = '';
  intro: string = '';
  items: string[] = [];
  outro: string = '';
  sponsorTitle: string = '';
  sponsorUrl: string = '';
}

export class ParityNotesUrlRow {
  input: string = '';
  out: string = '';
}

export class ParityNotesSemverRow {
  input: string = '';
  clean: string = '';
  parsed: string = '';
}

export class ParityCompareRow {
  a: string = '';
  b: string = '';
  cmp: number = 0;
}

export class ParityManualScenario {
  phase: string = '';
  version: string = '';
  channel: string = '';
}

export class ParityThrottleScenario {
  networkCalls: number = 0;
  phase: string = '';
  version: string = '';
}

export class ParityMirrorScenario {
  saved: boolean = false;
  savedValue: string = '';
  phaseAfterSave: string = '';
  phaseAfterStale: string = '';
  releaseAfterStale: boolean = false;
}

export class ParityChannelScenario {
  beforeVersion: string = '';
  saved: boolean = false;
  savedValue: string = '';
  phase: string = '';
  channel: string = '';
  release: boolean = false;
}

export class ParityUpToDateScenario {
  phase: string = '';
  release: boolean = false;
}

export class ParityFailureScenario {
  phase: string = '';
  error: string = '';
}

export class ParityStoreScenarios {
  manual: ParityManualScenario = new ParityManualScenario();
  throttle: ParityThrottleScenario = new ParityThrottleScenario();
  mirrorInvalidate: ParityMirrorScenario = new ParityMirrorScenario();
  channelSave: ParityChannelScenario = new ParityChannelScenario();
  upToDate: ParityUpToDateScenario = new ParityUpToDateScenario();
  failure: ParityFailureScenario = new ParityFailureScenario();
}

function semverRows(): ParitySemverRow[] {
  const out: ParitySemverRow[] = [];
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4.10";
    row.current = "0.4.9";
    row.newer = true;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4.12";
    row.current = "0.4.12";
    row.newer = false;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4.10";
    row.current = "0.4.10-alpha.5";
    row.newer = true;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4.10-alpha.5";
    row.current = "0.4.10-alpha.4";
    row.newer = true;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4.10-alpha.10";
    row.current = "0.4.10-alpha.9";
    row.newer = true;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4.10-alpha";
    row.current = "0.4.10-alpha.1";
    row.newer = false;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4.10-alpha.1";
    row.current = "0.4.10-alpha";
    row.newer = true;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4.10-beta.1";
    row.current = "0.4.10-alpha.9";
    row.newer = true;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4.10-alpha.1";
    row.current = "0.4.10-beta.1";
    row.newer = false;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4.9-alpha.2";
    row.current = "0.4.10-alpha.1";
    row.newer = false;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "v0.5.0";
    row.current = "0.4.12";
    row.newer = true;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "1.0.0";
    row.current = "0.99.99";
    row.newer = true;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4";
    row.current = "0.3.99";
    row.newer = true;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4.12+build.7";
    row.current = "0.4.12";
    row.newer = false;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4.12";
    row.current = "0.4.12+meta";
    row.newer = false;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "not-a-version";
    row.current = "0.4.12";
    row.newer = false;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4.12";
    row.current = "";
    row.newer = false;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4.12-";
    row.current = "0.4.12";
    row.newer = false;
    out.push(row);
  }
  {
    const row = new ParitySemverRow();
    row.candidate = "0.4.12-alpha..1";
    row.current = "0.4.12";
    row.newer = false;
    out.push(row);
  }
  return out;
}

function eligibleRows(): ParityEligibleRow[] {
  const out: ParityEligibleRow[] = [];
  {
    const row = new ParityEligibleRow();
    row.candidate = "0.4.10";
    row.current = "0.4.9";
    row.channel = "stable";
    row.eligible = true;
    row.prerelease = false;
    row.defaultChannel = "stable";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "0.4.10";
    row.current = "0.4.9";
    row.channel = "alpha";
    row.eligible = true;
    row.prerelease = false;
    row.defaultChannel = "stable";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "0.4.10";
    row.current = "0.4.10";
    row.channel = "stable";
    row.eligible = false;
    row.prerelease = false;
    row.defaultChannel = "stable";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "0.4.10-alpha.1";
    row.current = "0.4.9";
    row.channel = "stable";
    row.eligible = false;
    row.prerelease = true;
    row.defaultChannel = "stable";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "0.4.10-alpha.1";
    row.current = "0.4.9";
    row.channel = "alpha";
    row.eligible = true;
    row.prerelease = true;
    row.defaultChannel = "stable";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "0.4.10-alpha.1";
    row.current = "0.4.10-alpha.0";
    row.channel = "alpha";
    row.eligible = true;
    row.prerelease = true;
    row.defaultChannel = "alpha";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "0.4.10";
    row.current = "0.4.10-alpha.5";
    row.channel = "alpha";
    row.eligible = true;
    row.prerelease = false;
    row.defaultChannel = "alpha";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "0.4.10";
    row.current = "0.4.10-alpha.5";
    row.channel = "stable";
    row.eligible = true;
    row.prerelease = false;
    row.defaultChannel = "alpha";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "0.4.9";
    row.current = "0.4.10-alpha.5";
    row.channel = "alpha";
    row.eligible = false;
    row.prerelease = false;
    row.defaultChannel = "alpha";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "0.4.11";
    row.current = "0.4.10-alpha.5";
    row.channel = "alpha";
    row.eligible = true;
    row.prerelease = false;
    row.defaultChannel = "alpha";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "0.4.10-alpha.6";
    row.current = "0.4.10-alpha.5";
    row.channel = "stable";
    row.eligible = false;
    row.prerelease = true;
    row.defaultChannel = "alpha";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "0.4.10";
    row.current = "0.4.10";
    row.channel = "alpha";
    row.eligible = false;
    row.prerelease = false;
    row.defaultChannel = "stable";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "v0.4.12";
    row.current = "0.4.11";
    row.channel = "stable";
    row.eligible = true;
    row.prerelease = false;
    row.defaultChannel = "stable";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "0.4.12";
    row.current = "0.4.11";
    row.channel = "";
    row.eligible = true;
    row.prerelease = false;
    row.defaultChannel = "stable";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "0.4.12";
    row.current = "0.4.11";
    row.channel = "bogus";
    row.eligible = true;
    row.prerelease = false;
    row.defaultChannel = "stable";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "0.4.12-alpha.1";
    row.current = "0.4.11";
    row.channel = "";
    row.eligible = false;
    row.prerelease = true;
    row.defaultChannel = "stable";
    out.push(row);
  }
  {
    const row = new ParityEligibleRow();
    row.candidate = "bogus";
    row.current = "0.4.11";
    row.channel = "stable";
    row.eligible = false;
    row.prerelease = true;
    row.defaultChannel = "stable";
    out.push(row);
  }
  return out;
}

function channelRows(): ParityChannelRow[] {
  const out: ParityChannelRow[] = [];
  {
    const row = new ParityChannelRow();
    row.value = "stable";
    row.normalized = "stable";
    out.push(row);
  }
  {
    const row = new ParityChannelRow();
    row.value = "Stable";
    row.normalized = "stable";
    out.push(row);
  }
  {
    const row = new ParityChannelRow();
    row.value = " ALPHA ";
    row.normalized = "alpha";
    out.push(row);
  }
  {
    const row = new ParityChannelRow();
    row.value = "beta";
    row.normalized = "";
    out.push(row);
  }
  {
    const row = new ParityChannelRow();
    row.value = "";
    row.normalized = "";
    out.push(row);
  }
  {
    const row = new ParityChannelRow();
    row.value = "stable ";
    row.normalized = "stable";
    out.push(row);
  }
  return out;
}

function urlRows(): ParityUrlRow[] {
  const out: ParityUrlRow[] = [];
  {
    const row = new ParityUrlRow();
    row.input = "https://example.com/x";
    row.allowLoopback = false;
    row.safe = true;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "https://example.com";
    row.allowLoopback = false;
    row.safe = true;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = " HTTPS://Example.com/a?b=c#d ";
    row.allowLoopback = false;
    row.safe = false;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "http://example.com/x";
    row.allowLoopback = false;
    row.safe = false;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "http://127.0.0.1:8787/x";
    row.allowLoopback = true;
    row.safe = true;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "http://localhost/x";
    row.allowLoopback = true;
    row.safe = true;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "http://10.0.2.2/x";
    row.allowLoopback = true;
    row.safe = true;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "http://[::1]/x";
    row.allowLoopback = true;
    row.safe = true;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "http://example.com/x";
    row.allowLoopback = true;
    row.safe = false;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "https://user:pass@example.com/x";
    row.allowLoopback = false;
    row.safe = false;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "https://example.com/a b";
    row.allowLoopback = false;
    row.safe = true;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "https://example.com/a\\b";
    row.allowLoopback = false;
    row.safe = true;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "javascript:alert(1)";
    row.allowLoopback = false;
    row.safe = false;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "https:/example.com";
    row.allowLoopback = false;
    row.safe = true;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "not a url";
    row.allowLoopback = false;
    row.safe = false;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "https://modelgo.ai/?utm_source=dsbot&utm_medium=sponsorship";
    row.allowLoopback = false;
    row.safe = true;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "https://example.com/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    row.allowLoopback = false;
    row.safe = false;
    out.push(row);
  }
  {
    const row = new ParityUrlRow();
    row.input = "";
    row.allowLoopback = false;
    row.safe = false;
    out.push(row);
  }
  return out;
}

function mirrorRows(): ParityMirrorRow[] {
  const out: ParityMirrorRow[] = [];
  {
    const row = new ParityMirrorRow();
    row.input = " https://mirror.example.com/ds-bot/";
    row.ok = true;
    row.value = "https://mirror.example.com/ds-bot";
    out.push(row);
  }
  {
    const row = new ParityMirrorRow();
    row.input = "https://mirror.example.com/ds-bot";
    row.ok = true;
    row.value = "https://mirror.example.com/ds-bot";
    out.push(row);
  }
  {
    const row = new ParityMirrorRow();
    row.input = "";
    row.ok = true;
    row.value = "";
    out.push(row);
  }
  {
    const row = new ParityMirrorRow();
    row.input = "   ";
    row.ok = true;
    row.value = "";
    out.push(row);
  }
  {
    const row = new ParityMirrorRow();
    row.input = "http://mirror.example.com";
    row.ok = false;
    row.value = "";
    out.push(row);
  }
  {
    const row = new ParityMirrorRow();
    row.input = "ftp://x";
    row.ok = false;
    row.value = "";
    out.push(row);
  }
  return out;
}

function sumsRows(): ParitySumsRow[] {
  const out: ParitySumsRow[] = [];
  {
    const row = new ParitySumsRow();
    row.text = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  DS-Bot-0.4.12-harmony.hap";
    row.file = "DS-Bot-0.4.12-harmony.hap";
    row.sha = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    out.push(row);
  }
  {
    const row = new ParitySumsRow();
    row.text = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa *DS-Bot-0.4.12-harmony.hap";
    row.file = "DS-Bot-0.4.12-harmony.hap";
    row.sha = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    out.push(row);
  }
  {
    const row = new ParitySumsRow();
    row.text = "# comment\n\nbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb  DS-Bot-0.4.12-harmony.hap";
    row.file = "DS-Bot-0.4.12-harmony.hap";
    row.sha = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
    out.push(row);
  }
  {
    const row = new ParitySumsRow();
    row.text = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  other.hap";
    row.file = "DS-Bot-0.4.12-harmony.hap";
    row.sha = "";
    out.push(row);
  }
  {
    const row = new ParitySumsRow();
    row.text = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  same.hap\nbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb  same.hap";
    row.file = "same.hap";
    row.sha = "";
    out.push(row);
  }
  {
    const row = new ParitySumsRow();
    row.text = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  same.hap\naaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  same.hap";
    row.file = "same.hap";
    row.sha = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    out.push(row);
  }
  {
    const row = new ParitySumsRow();
    row.text = "garbage";
    row.file = "same.hap";
    row.sha = "";
    out.push(row);
  }
  return out;
}

function stripRows(): ParityStripRow[] {
  const out: ParityStripRow[] = [];
  {
    const row = new ParityStripRow();
    row.body = "Intro\n\n<!-- downloads -->\n| a | b |\n<!-- /downloads -->\n\n\n\nOutro  ";
    row.out = "Intro\n\nOutro";
    out.push(row);
  }
  {
    const row = new ParityStripRow();
    row.body = "";
    row.out = "";
    out.push(row);
  }
  return out;
}

function mbRows(): ParityMbRow[] {
  const out: ParityMbRow[] = [];
  {
    const row = new ParityMbRow();
    row.bytes = 0;
    row.out = "";
    out.push(row);
  }
  {
    const row = new ParityMbRow();
    row.bytes = -1;
    row.out = "";
    out.push(row);
  }
  {
    const row = new ParityMbRow();
    row.bytes = 524288;
    row.out = "0.5 MB";
    out.push(row);
  }
  {
    const row = new ParityMbRow();
    row.bytes = 10433331.2;
    row.out = "9.9 MB";
    out.push(row);
  }
  {
    const row = new ParityMbRow();
    row.bytes = 10485760;
    row.out = "10 MB";
    out.push(row);
  }
  {
    const row = new ParityMbRow();
    row.bytes = 40000000;
    row.out = "38 MB";
    out.push(row);
  }
  return out;
}

function pendingRows(): ParityNotesPendingRow[] {
  const out: ParityNotesPendingRow[] = [];
  {
    const row = new ParityNotesPendingRow();
    row.current = "0.4.11";
    row.lastSeen = "";
    row.hadIdentity = true;
    row.versions = ["0.4.11"];
    out.push(row);
  }
  {
    const row = new ParityNotesPendingRow();
    row.current = "0.4.11";
    row.lastSeen = "0.4.10";
    row.hadIdentity = true;
    row.versions = ["0.4.11"];
    out.push(row);
  }
  {
    const row = new ParityNotesPendingRow();
    row.current = "0.4.11";
    row.lastSeen = "0.4.11";
    row.hadIdentity = true;
    row.versions = [];
    out.push(row);
  }
  {
    const row = new ParityNotesPendingRow();
    row.current = "0.4.11";
    row.lastSeen = "0.4.12";
    row.hadIdentity = true;
    row.versions = [];
    out.push(row);
  }
  {
    const row = new ParityNotesPendingRow();
    row.current = "0.4.10-alpha.4";
    row.lastSeen = "0.4.10-alpha.2";
    row.hadIdentity = true;
    row.versions = [];
    out.push(row);
  }
  {
    const row = new ParityNotesPendingRow();
    row.current = "0.4.10-alpha.5";
    row.lastSeen = "0.4.10-alpha.4";
    row.hadIdentity = true;
    row.versions = [];
    out.push(row);
  }
  {
    const row = new ParityNotesPendingRow();
    row.current = "0.4.10";
    row.lastSeen = "0.4.10-alpha.5";
    row.hadIdentity = true;
    row.versions = ["0.4.10"];
    out.push(row);
  }
  {
    const row = new ParityNotesPendingRow();
    row.current = "0.5.0";
    row.lastSeen = "";
    row.hadIdentity = true;
    row.versions = [];
    out.push(row);
  }
  {
    const row = new ParityNotesPendingRow();
    row.current = "0.3.10";
    row.lastSeen = "";
    row.hadIdentity = false;
    row.versions = ["0.3.10"];
    out.push(row);
  }
  return out;
}

function entryRows(): ParityNotesEntryRow[] {
  const out: ParityNotesEntryRow[] = [];
  {
    const row = new ParityNotesEntryRow();
    row.version = "0.4.11";
    row.hit = "0.4.11";
    out.push(row);
  }
  {
    const row = new ParityNotesEntryRow();
    row.version = "0.4.10-alpha.3";
    row.hit = "0.4.10";
    out.push(row);
  }
  {
    const row = new ParityNotesEntryRow();
    row.version = "0.5.0";
    row.hit = "";
    out.push(row);
  }
  {
    const row = new ParityNotesEntryRow();
    row.version = "0.3.10";
    row.hit = "0.3.10";
    out.push(row);
  }
  {
    const row = new ParityNotesEntryRow();
    row.version = "v0.4.11";
    row.hit = "0.4.11";
    out.push(row);
  }
  return out;
}

function selectRows(): ParityNotesSelectRow[] {
  const out: ParityNotesSelectRow[] = [];
  {
    const row = new ParityNotesSelectRow();
    row.version = "0.3.10";
    row.locale = "zh";
    row.intro = "欢迎";
    row.items = ["甲", "乙"];
    row.outro = "";
    row.sponsorTitle = "赞助";
    row.sponsorUrl = "https://modelgo.ai/x";
    out.push(row);
  }
  {
    const row = new ParityNotesSelectRow();
    row.version = "0.3.10";
    row.locale = "en";
    row.intro = "";
    row.items = ["a", "b"];
    row.outro = "";
    row.sponsorTitle = "";
    row.sponsorUrl = "";
    out.push(row);
  }
  {
    const row = new ParityNotesSelectRow();
    row.version = "0.3.10";
    row.locale = "zh-TW";
    row.intro = "欢迎";
    row.items = ["甲", "乙"];
    row.outro = "";
    row.sponsorTitle = "赞助";
    row.sponsorUrl = "https://modelgo.ai/x";
    out.push(row);
  }
  {
    const row = new ParityNotesSelectRow();
    row.version = "0.3.10";
    row.locale = "zh-Hant-HK";
    row.intro = "欢迎";
    row.items = ["甲", "乙"];
    row.outro = "";
    row.sponsorTitle = "赞助";
    row.sponsorUrl = "https://modelgo.ai/x";
    out.push(row);
  }
  {
    const row = new ParityNotesSelectRow();
    row.version = "0.3.10";
    row.locale = "fr";
    row.intro = "";
    row.items = ["a", "b"];
    row.outro = "";
    row.sponsorTitle = "";
    row.sponsorUrl = "";
    out.push(row);
  }
  {
    const row = new ParityNotesSelectRow();
    row.version = "0.3.10";
    row.locale = "";
    row.intro = "";
    row.items = ["a", "b"];
    row.outro = "";
    row.sponsorTitle = "";
    row.sponsorUrl = "";
    out.push(row);
  }
  {
    const row = new ParityNotesSelectRow();
    row.version = "0.4.10";
    row.locale = "fr-CA";
    row.intro = "";
    row.items = ["cycle"];
    row.outro = "";
    row.sponsorTitle = "";
    row.sponsorUrl = "";
    out.push(row);
  }
  return out;
}

function notesUrlRows(): ParityNotesUrlRow[] {
  const out: ParityNotesUrlRow[] = [];
  {
    const row = new ParityNotesUrlRow();
    row.input = "https://modelgo.ai/?utm_source=dsbot";
    row.out = "https://modelgo.ai/?utm_source=dsbot";
    out.push(row);
  }
  {
    const row = new ParityNotesUrlRow();
    row.input = "http://modelgo.ai/x";
    row.out = "";
    out.push(row);
  }
  {
    const row = new ParityNotesUrlRow();
    row.input = "https://user@modelgo.ai/x";
    row.out = "";
    out.push(row);
  }
  {
    const row = new ParityNotesUrlRow();
    row.input = "https://modelgo.ai/a\\b";
    row.out = "";
    out.push(row);
  }
  {
    const row = new ParityNotesUrlRow();
    row.input = "https://modelgo.ai/ a";
    row.out = "";
    out.push(row);
  }
  {
    const row = new ParityNotesUrlRow();
    row.input = "https://modelgo.ai/a@b";
    row.out = "https://modelgo.ai/a@b";
    out.push(row);
  }
  {
    const row = new ParityNotesUrlRow();
    row.input = "HTTPS://ModelGo.ai/x";
    row.out = "https://modelgo.ai/x";
    out.push(row);
  }
  return out;
}

function notesSemverRows(): ParityNotesSemverRow[] {
  const out: ParityNotesSemverRow[] = [];
  {
    const row = new ParityNotesSemverRow();
    row.input = "0.4.10";
    row.clean = "0.4.10";
    row.parsed = "0.4.10";
    out.push(row);
  }
  {
    const row = new ParityNotesSemverRow();
    row.input = "v0.4.10";
    row.clean = "0.4.10";
    row.parsed = "0.4.10";
    out.push(row);
  }
  {
    const row = new ParityNotesSemverRow();
    row.input = "0.4.10-alpha.1";
    row.clean = "0.4.10-alpha.1";
    row.parsed = "0.4.10-alpha.1";
    out.push(row);
  }
  {
    const row = new ParityNotesSemverRow();
    row.input = "0.4.10+build.3";
    row.clean = "0.4.10";
    row.parsed = "0.4.10";
    out.push(row);
  }
  {
    const row = new ParityNotesSemverRow();
    row.input = "bogus";
    row.clean = "";
    row.parsed = "";
    out.push(row);
  }
  return out;
}

function compareRows(): ParityCompareRow[] {
  const out: ParityCompareRow[] = [];
  {
    const row = new ParityCompareRow();
    row.a = "0.4.10";
    row.b = "0.4.9";
    row.cmp = 1;
    out.push(row);
  }
  {
    const row = new ParityCompareRow();
    row.a = "0.4.10-alpha.5";
    row.b = "0.4.10";
    row.cmp = -1;
    out.push(row);
  }
  {
    const row = new ParityCompareRow();
    row.a = "0.4.10-alpha.5";
    row.b = "0.4.10-alpha.4";
    row.cmp = 1;
    out.push(row);
  }
  {
    const row = new ParityCompareRow();
    row.a = "0.4.10-alpha.10";
    row.b = "0.4.10-alpha.9";
    row.cmp = 1;
    out.push(row);
  }
  {
    const row = new ParityCompareRow();
    row.a = "0.4.10-beta";
    row.b = "0.4.10-alpha";
    row.cmp = 1;
    out.push(row);
  }
  {
    const row = new ParityCompareRow();
    row.a = "bogus";
    row.b = "0.4.10";
    row.cmp = 0;
    out.push(row);
  }
  return out;
}

function storeScenarios(): ParityStoreScenarios {
  const out = new ParityStoreScenarios();
  out.manual.phase = "available";
  out.manual.version = "0.4.0";
  out.manual.channel = "stable";
  out.throttle.networkCalls = 0;
  out.throttle.phase = "ready";
  out.throttle.version = "0.4.0";
  out.mirrorInvalidate.saved = true;
  out.mirrorInvalidate.savedValue = "https://mirror.example.com/ds-bot";
  out.mirrorInvalidate.phaseAfterSave = "idle";
  out.mirrorInvalidate.phaseAfterStale = "idle";
  out.mirrorInvalidate.releaseAfterStale = true;
  out.channelSave.beforeVersion = "0.4.7-alpha.1";
  out.channelSave.saved = true;
  out.channelSave.savedValue = "stable";
  out.channelSave.phase = "idle";
  out.channelSave.channel = "stable";
  out.channelSave.release = true;
  out.upToDate.phase = "up-to-date";
  out.upToDate.release = true;
  out.failure.phase = "error";
  out.failure.error = "boom";
  return out;
}

export const US9_SEMVER: ParitySemverRow[] = semverRows();
export const US9_ELIGIBLE: ParityEligibleRow[] = eligibleRows();
export const US9_CHANNELS: ParityChannelRow[] = channelRows();
export const US9_URLS: ParityUrlRow[] = urlRows();
export const US9_MIRRORS: ParityMirrorRow[] = mirrorRows();
export const US9_SUMS: ParitySumsRow[] = sumsRows();
export const US9_STRIP: ParityStripRow[] = stripRows();
export const US9_MEGABYTES: ParityMbRow[] = mbRows();
export const US9_NOTES_PENDING: ParityNotesPendingRow[] = pendingRows();
export const US9_NOTES_ENTRY: ParityNotesEntryRow[] = entryRows();
export const US9_NOTES_SELECT: ParityNotesSelectRow[] = selectRows();
export const US9_NOTES_URLS: ParityNotesUrlRow[] = notesUrlRows();
export const US9_NOTES_SEMVER: ParityNotesSemverRow[] = notesSemverRows();
export const US9_NOTES_COMPARE: ParityCompareRow[] = compareRows();
export const US9_STORE: ParityStoreScenarios = storeScenarios();
