import { KnoxClient } from '../services/KnoxClient';
import { getString, putString, remove } from '../services/PreferencesStore';
import { idOf, JsonMap, PetMood, PetView, Settings } from '../model/Types';

const KEY_API_KEY = 'key';
const KEY_SPACE = 'space';
const KEY_SESSION = 'session';
const KEY_NAME = 'name';
const SLEEP_AFTER_MS = 45_000;

/**
 * Single app-wide store: holds settings (persisted), the derived Knox
 * client, the cached spaces list and the pet mood/bubble. Mirrors the
 * Flutter app's Riverpod providers in lib/core/state.dart + lib/pet/pet.dart.
 *
 * UI components subscribe() in aboutToAppear and bump a local @State tick on
 * every emit() so ArkUI re-renders without needing deep @Observed tracking.
 */
export class AppStore {
  private static _instance: AppStore | null = null;
  static getInstance(): AppStore {
    if (!AppStore._instance) AppStore._instance = new AppStore();
    return AppStore._instance;
  }

  settings: Settings = new Settings();
  spaces: JsonMap[] = [];
  membersBySpace: Map<number, JsonMap[]> = new Map();
  pet: PetView = new PetView(PetMood.Standing, "Woof! I am Bern, your family's memory butler.");

  private _client: KnoxClient | null = null;
  private listeners: Array<() => void> = [];
  private sleepTimer: number | null = null;
  private petBackTimer: number | null = null;
  private loaded = false;

  private constructor() {}

  subscribe(cb: () => void): () => void {
    this.listeners.push(cb);
    return () => {
      const i = this.listeners.indexOf(cb);
      if (i >= 0) this.listeners.splice(i, 1);
    };
  }

  private emit(): void {
    for (const cb of this.listeners) cb();
  }

  async init(): Promise<void> {
    if (this.loaded) return;
    this.loaded = true;
    let sid = await getString(KEY_SESSION);
    if (!sid) {
      sid = `pet-${Date.now()}`;
      await putString(KEY_SESSION, sid);
    }
    this.settings.apiKey = (await getString(KEY_API_KEY)) ?? '';
    const spaceStr = await getString(KEY_SPACE);
    this.settings.spaceId = spaceStr ? Number(spaceStr) : null;
    this.settings.sessionId = sid;
    this.settings.name = (await getString(KEY_NAME)) ?? '';
    this.rebuildClient();
    this.armSleep();
    this.emit();
    if (this.client) await this.refreshSpaces();
  }

  get client(): KnoxClient | null {
    return this._client;
  }

  private rebuildClient(): void {
    this._client = this.settings.apiKey.length === 0 ? null : new KnoxClient(this.settings.apiKey);
  }

  async setKey(k: string): Promise<void> {
    const key = k.trim();
    if (key.length === 0) {
      await remove(KEY_API_KEY);
    } else {
      await putString(KEY_API_KEY, key);
    }
    this.settings.apiKey = key;
    this.rebuildClient();
    this.spaces = [];
    this.emit();
    if (this._client) await this.refreshSpaces();
  }

  async setName(n: string): Promise<void> {
    const name = n.trim();
    await putString(KEY_NAME, name);
    this.settings.name = name;
    this.emit();
  }

  async setSpace(id: number | null): Promise<void> {
    if (id == null) {
      await remove(KEY_SPACE);
    } else {
      await putString(KEY_SPACE, `${id}`);
    }
    this.settings.spaceId = id;
    this.emit();
  }

  get activeSpace(): JsonMap | null {
    if (this.settings.spaceId == null) return null;
    for (const s of this.spaces) {
      if (idOf(s) === this.settings.spaceId) return s;
    }
    return null;
  }

  async refreshSpaces(): Promise<void> {
    if (!this._client) return;
    try {
      this.spaces = await this._client.spaces();
    } catch (_) {
      // keep previous cache; caller surfaces the error via toast where relevant
    }
    this.emit();
  }

  async membersOf(spaceId: number): Promise<JsonMap[]> {
    if (!this._client) return [];
    const d = await this._client.space(spaceId);
    const m = d['members'];
    const list = Array.isArray(m) ? (m as JsonMap[]) : [];
    this.membersBySpace.set(spaceId, list);
    this.emit();
    return list;
  }

  // ------------------------- pet -------------------------

  private armSleep(): void {
    if (this.sleepTimer != null) clearTimeout(this.sleepTimer);
    this.sleepTimer = setTimeout(() => {
      this.pet = new PetView(PetMood.Sleeping, 'Zzz...');
      this.emit();
    }, SLEEP_AFTER_MS);
  }

  hold(mood: PetMood, bubble?: string): void {
    if (this.petBackTimer != null) clearTimeout(this.petBackTimer);
    this.armSleep();
    this.pet = new PetView(mood, bubble ?? null);
    this.emit();
  }

  flash(mood: PetMood, bubble?: string, seconds: number = 3): void {
    this.hold(mood, bubble);
    const prevBubble = this.pet.bubble;
    this.petBackTimer = setTimeout(() => {
      this.pet = new PetView(PetMood.Standing, prevBubble);
      this.emit();
    }, seconds * 1000);
  }

  say(text: string): void {
    this.hold(PetMood.Standing, text);
  }
}
