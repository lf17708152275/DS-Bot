import {
  ComputerList,
  DeviceIdentity,
  ENTER_FOLLOW,
  ENTER_NEWLINE,
  ENTER_SEND,
  LANG_ZH,
  Prefs,
  SavedComputer,
  THEME_SYSTEM
} from './Models';
import { SecureStore } from './SecureStore';
import { deviceIdFor, generateKeyPair, KeyPairValue, randomToken } from '../link/Keys';

const IDENTITY_KEY: string = 'dsbot.identity';
const IDENTITY_SECRET: string = 'dsbot.identity.private';
const COMPUTERS_KEY: string = 'dsbot.computers';
const LEGACY_COMPUTER_KEY: string = 'dsbot.computer';
const PREFS_KEY: string = 'dsbot.prefs';

interface RawIdentity {
  deviceId?: string;
  publicKey?: string;
  accessToken?: string;
}

interface RawComputer {
  server?: string;
  hostDeviceId?: string;
  hostKey?: string;
  name?: string;
  addedAt?: number;
  pairingCode?: string;
}

interface RawComputerList {
  activeId?: string | null;
  computers?: RawComputer[];
}

interface RawPrefs {
  theme?: string;
  lang?: string;
  /** 新版是三态字符串；旧版存的是布尔，读的时候要迁移。 */
  enterToSend?: string | boolean;
  debugMode?: boolean;
  animationEnabled?: boolean;
  useColorNames?: boolean;
  /** 应用内横幅；RN 缺省为开（`mobile/src/team/notifications.ts:93`）。 */
  banners?: boolean;
  /** 应用更新（T050）：镜像基址 / 通道 / 自动检查 / 缓存版本 / 检查时间 / 结果快照。 */
  updateMirror?: string;
  updateChannel?: string;
  autoUpdate?: string;
  updateCacheVersion?: string;
  updateCheckAt?: string;
  updateSnapshot?: string;
  updatePromptedVersion?: string;
}

/**
 * `enterToSend` 归一化（`mobile/src/screens/chat/enter-key.ts:8-12`）：
 * 合法三态原样用；旧版布尔 `true` → `send`、`false` → `newline`；其余 → `newline`。
 */
function migrateEnterToSend(value: string | boolean | undefined): string {
  if (value === undefined) {
    return ENTER_NEWLINE;
  }
  if (typeof value === 'string') {
    if (value === ENTER_FOLLOW || value === ENTER_SEND || value === ENTER_NEWLINE) {
      return value;
    }
    return ENTER_NEWLINE;
  }
  return (value as boolean) ? ENTER_SEND : ENTER_NEWLINE;
}

export class IdentityResult {
  identity: DeviceIdentity = new DeviceIdentity();
  existed: boolean = false;
}

function safeParse(text: string): Object | undefined {
  if (text.length === 0) {
    return undefined;
  }
  try {
    return JSON.parse(text) as Object;
  } catch (error) {
    return undefined;
  }
}

function computerFromRaw(raw: RawComputer): SavedComputer | undefined {
  if (typeof raw.server !== 'string' || typeof raw.hostDeviceId !== 'string' || typeof raw.hostKey !== 'string') {
    return undefined;
  }
  const computer = new SavedComputer();
  computer.server = raw.server;
  computer.hostDeviceId = raw.hostDeviceId;
  computer.hostKey = raw.hostKey;
  computer.name = typeof raw.name === 'string' ? raw.name : '';
  computer.addedAt = typeof raw.addedAt === 'number' ? raw.addedAt : Date.now();
  computer.pairingCode = typeof raw.pairingCode === 'string' ? raw.pairingCode : '';
  return computer;
}

export async function loadIdentityWithMeta(): Promise<IdentityResult> {
  const result = new IdentityResult();
  const text = await SecureStore.getString(IDENTITY_KEY, '');
  const raw = safeParse(text) as RawIdentity | undefined;
  if (raw !== undefined && typeof raw.publicKey === 'string' && typeof raw.accessToken === 'string' &&
    typeof raw.deviceId === 'string') {
    const privateKey = await SecureStore.getSecret(IDENTITY_SECRET);
    if (privateKey !== undefined) {
      let valid = false;
      try {
        valid = deviceIdFor(raw.publicKey) === raw.deviceId;
      } catch (error) {
        valid = false;
      }
      if (valid) {
        result.identity.deviceId = raw.deviceId;
        result.identity.publicKey = raw.publicKey;
        result.identity.accessToken = raw.accessToken;
        result.identity.privateKey = privateKey;
        result.existed = true;
        return result;
      }
    }
  }
  const keys: KeyPairValue = generateKeyPair();
  const identity = new DeviceIdentity();
  identity.deviceId = deviceIdFor(keys.publicKey);
  identity.publicKey = keys.publicKey;
  identity.privateKey = keys.privateKey;
  identity.accessToken = randomToken();
  await SecureStore.putSecret(IDENTITY_SECRET, keys.privateKey);
  const stored: RawIdentity = {
    deviceId: identity.deviceId,
    publicKey: identity.publicKey,
    accessToken: identity.accessToken
  };
  await SecureStore.putString(IDENTITY_KEY, JSON.stringify(stored));
  result.identity = identity;
  result.existed = false;
  return result;
}

export async function loadIdentity(): Promise<DeviceIdentity> {
  const result = await loadIdentityWithMeta();
  return result.identity;
}

async function saveComputers(list: ComputerList): Promise<void> {
  await SecureStore.putString(COMPUTERS_KEY, JSON.stringify(list));
}

export async function listComputers(): Promise<ComputerList> {
  const text = await SecureStore.getString(COMPUTERS_KEY, '');
  const raw = safeParse(text) as RawComputerList | undefined;
  if (raw !== undefined && Array.isArray(raw.computers)) {
    const list = new ComputerList();
    list.activeId = typeof raw.activeId === 'string' ? raw.activeId : null;
    const computers: SavedComputer[] = [];
    const rawComputers = raw.computers;
    for (let i = 0; i < rawComputers.length; i += 1) {
      const computer = computerFromRaw(rawComputers[i]);
      if (computer !== undefined) {
        computers.push(computer);
      }
    }
    list.computers = computers;
    return list;
  }
  // Legacy single-computer record migrates into the list.
  const legacyText = await SecureStore.getString(LEGACY_COMPUTER_KEY, '');
  const legacyRaw = safeParse(legacyText) as RawComputer | undefined;
  const list = new ComputerList();
  if (legacyRaw !== undefined) {
    const migrated = computerFromRaw(legacyRaw);
    if (migrated !== undefined) {
      list.computers = [migrated];
      list.activeId = migrated.hostDeviceId;
    }
  }
  await saveComputers(list);
  await SecureStore.deleteKey(LEGACY_COMPUTER_KEY);
  return list;
}

export async function loadActiveComputer(): Promise<SavedComputer | undefined> {
  const list = await listComputers();
  const active = list.activeId;
  for (let i = 0; i < list.computers.length; i += 1) {
    if (list.computers[i].hostDeviceId === active) {
      return list.computers[i];
    }
  }
  return list.computers.length > 0 ? list.computers[0] : undefined;
}

export async function addComputer(offer: SavedComputer): Promise<SavedComputer> {
  const list = await listComputers();
  let known: SavedComputer | undefined = undefined;
  for (let i = 0; i < list.computers.length; i += 1) {
    if (list.computers[i].hostDeviceId === offer.hostDeviceId) {
      known = list.computers[i];
    }
  }
  const computer = new SavedComputer();
  computer.server = offer.server;
  computer.hostDeviceId = offer.hostDeviceId;
  computer.hostKey = offer.hostKey;
  computer.name = offer.name;
  computer.addedAt = known !== undefined ? known.addedAt : Date.now();
  computer.pairingCode = offer.pairingCode;
  if (known !== undefined) {
    const next: SavedComputer[] = [];
    for (let i = 0; i < list.computers.length; i += 1) {
      next.push(list.computers[i].hostDeviceId === offer.hostDeviceId ? computer : list.computers[i]);
    }
    list.computers = next;
  } else {
    list.computers.push(computer);
  }
  list.activeId = computer.hostDeviceId;
  await saveComputers(list);
  return computer;
}

export async function setActiveComputer(hostDeviceId: string): Promise<void> {
  const list = await listComputers();
  list.activeId = hostDeviceId;
  await saveComputers(list);
}

export async function removeComputer(hostDeviceId: string): Promise<SavedComputer[]> {
  const list = await listComputers();
  const remaining: SavedComputer[] = [];
  for (let i = 0; i < list.computers.length; i += 1) {
    if (list.computers[i].hostDeviceId !== hostDeviceId) {
      remaining.push(list.computers[i]);
    }
  }
  list.computers = remaining;
  if (list.activeId === hostDeviceId) {
    list.activeId = remaining.length > 0 ? remaining[0].hostDeviceId : null;
  }
  await saveComputers(list);
  return remaining;
}

let prefsCache: Prefs | undefined = undefined;

export async function readPrefs(): Promise<Prefs> {
  const existing = prefsCache;
  if (existing !== undefined) {
    return existing;
  }
  const def = new Prefs();
  def.theme = THEME_SYSTEM;
  def.lang = LANG_ZH;
  def.enterToSend = ENTER_NEWLINE;
  const text = await SecureStore.getString(PREFS_KEY, '');
  const raw = safeParse(text) as RawPrefs | undefined;
  if (raw !== undefined) {
    if (typeof raw.theme === 'string') {
      def.theme = raw.theme;
    }
    if (typeof raw.lang === 'string') {
      def.lang = raw.lang;
    }
    // 旧值兼容：布尔 `true` → 'send'、`false` → 'newline'、非法值 → 'newline'。
    def.enterToSend = migrateEnterToSend(raw.enterToSend);
    if (typeof raw.debugMode === 'boolean') {
      def.debugMode = raw.debugMode;
    }
    if (typeof raw.animationEnabled === 'boolean') {
      def.animationEnabled = raw.animationEnabled;
    }
    if (typeof raw.useColorNames === 'boolean') {
      def.useColorNames = raw.useColorNames;
    }
    if (typeof raw.banners === 'boolean') {
      def.banners = raw.banners;
    }
    if (typeof raw.updateMirror === 'string') {
      def.updateMirror = raw.updateMirror;
    }
    if (typeof raw.updateChannel === 'string') {
      def.updateChannel = raw.updateChannel;
    }
    if (typeof raw.autoUpdate === 'string') {
      def.autoUpdate = raw.autoUpdate;
    }
    if (typeof raw.updateCacheVersion === 'string') {
      def.updateCacheVersion = raw.updateCacheVersion;
    }
    if (typeof raw.updateCheckAt === 'string') {
      def.updateCheckAt = raw.updateCheckAt;
    }
    if (typeof raw.updateSnapshot === 'string') {
      def.updateSnapshot = raw.updateSnapshot;
    }
    if (typeof raw.updatePromptedVersion === 'string') {
      def.updatePromptedVersion = raw.updatePromptedVersion;
    }
  }
  prefsCache = def;
  return def;
}

export async function writePrefs(patch: Prefs): Promise<void> {
  const current = await readPrefs();
  const next = new Prefs();
  next.theme = patch.theme;
  next.lang = patch.lang;
  next.enterToSend = patch.enterToSend;
  next.debugMode = patch.debugMode;
  next.animationEnabled = patch.animationEnabled;
  next.useColorNames = patch.useColorNames;
  next.banners = patch.banners;
  next.updateMirror = patch.updateMirror;
  next.updateChannel = patch.updateChannel;
  next.autoUpdate = patch.autoUpdate;
  next.updateCacheVersion = patch.updateCacheVersion;
  next.updateCheckAt = patch.updateCheckAt;
  next.updateSnapshot = patch.updateSnapshot;
  next.updatePromptedVersion = patch.updatePromptedVersion;
  prefsCache = next;
  await SecureStore.putString(PREFS_KEY, JSON.stringify(next));
}
