import { preferences } from '@kit.ArkData';

/**
 * Simple KV wrapper, mirroring the Flutter app's use of SharedPreferences.
 */
const STORE_NAME = 'bern_store';

let _prefs: preferences.Preferences | null = null;

async function ensureStore(): Promise<preferences.Preferences> {
  if (_prefs) {
    return _prefs;
  }
  const context = getContext();
  _prefs = await preferences.getPreferences(context, { name: STORE_NAME });
  return _prefs;
}

export async function putString(key: string, value: string): Promise<void> {
  const store = await ensureStore();
  await store.put(key, value);
  await store.flush();
}

export async function getString(key: string): Promise<string | null> {
  const store = await ensureStore();
  const v = await store.get(key, '');
  return v === '' ? null : (v as string);
}

export async function putNumber(key: string, value: number): Promise<void> {
  const store = await ensureStore();
  await store.put(key, value);
  await store.flush();
}

export async function getNumber(key: string): Promise<number | null> {
  const store = await ensureStore();
  const has = await store.has(key);
  if (!has) return null;
  return (await store.get(key, 0)) as number;
}

export async function remove(key: string): Promise<void> {
  const store = await ensureStore();
  await store.delete(key);
  await store.flush();
}
