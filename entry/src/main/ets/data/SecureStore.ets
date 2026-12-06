import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { asset } from '@kit.AssetStoreKit';
import { utf8, utf8Decode } from '../link/Crypto';

// Persistence: preferences for non-secret records, Asset Store for the identity
// private key and access token (with a preferences fallback when Asset is
// unavailable, e.g. on some emulators, so the app still launches).
export class SecureStore {
  private static context: common.Context | undefined = undefined;
  private static pref: preferences.Preferences | undefined = undefined;
  private static readonly STORE: string = 'dsbot_prefs';

  static setContext(context: common.Context): void {
    SecureStore.context = context;
  }

  private static async getPrefs(): Promise<preferences.Preferences> {
    const existing = SecureStore.pref;
    if (existing !== undefined) {
      return existing;
    }
    const ctx = SecureStore.context;
    if (ctx === undefined) {
      throw new Error('SecureStore context is not set.');
    }
    const created = await preferences.getPreferences(ctx, SecureStore.STORE);
    SecureStore.pref = created;
    return created;
  }

  static async putString(key: string, value: string): Promise<void> {
    const prefs = await SecureStore.getPrefs();
    await prefs.put(key, value);
    await prefs.flush();
  }

  static async getString(key: string, defValue: string = ''): Promise<string> {
    const prefs = await SecureStore.getPrefs();
    const value = await prefs.get(key, defValue);
    return typeof value === 'string' ? value : defValue;
  }

  static async deleteKey(key: string): Promise<void> {
    const prefs = await SecureStore.getPrefs();
    await prefs.delete(key);
    await prefs.flush();
  }

  private static aliasMap(alias: string): Map<asset.Tag, asset.Value> {
    const map = new Map<asset.Tag, asset.Value>();
    map.set(asset.Tag.ALIAS, utf8(alias));
    return map;
  }

  static async putSecret(alias: string, secret: string): Promise<void> {
    try {
      const map = new Map<asset.Tag, asset.Value>();
      map.set(asset.Tag.ALIAS, utf8(alias));
      map.set(asset.Tag.SECRET, utf8(secret));
      map.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      try {
        await asset.remove(SecureStore.aliasMap(alias));
      } catch (removeError) {
        // Not present yet.
      }
      await asset.add(map);
      return;
    } catch (error) {
      await SecureStore.putString(`secret.${alias}`, secret);
    }
  }

  static async getSecret(alias: string): Promise<string | undefined> {
    try {
      const map = SecureStore.aliasMap(alias);
      map.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      const results = await asset.query(map);
      if (results.length > 0) {
        const secret = results[0].get(asset.Tag.SECRET);
        if (secret instanceof Uint8Array) {
          return utf8Decode(secret);
        }
      }
    } catch (error) {
      // Fall through to preferences.
    }
    const fallback = await SecureStore.getString(`secret.${alias}`, '');
    return fallback.length > 0 ? fallback : undefined;
  }

  static async deleteSecret(alias: string): Promise<void> {
    try {
      await asset.remove(SecureStore.aliasMap(alias));
    } catch (error) {
      // Ignore.
    }
    await SecureStore.deleteKey(`secret.${alias}`);
  }
}