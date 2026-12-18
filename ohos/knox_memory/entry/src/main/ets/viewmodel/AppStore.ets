import { KnoxClient } from '../services/KnoxClient';
import { getString, putString, remove } from '../services/PreferencesStore';
import { idOf, JsonMap, PetMood, PetView, Settings } from '../model/Types';
import { getLastWrite } from '../services/StateHooks';

const KEY_API_KEY = 'key';
const KEY_SPACE = 'space';
const KEY_SESSION = 'session';
const KEY_NAME = 'name';
const KEY_ROLES = 'roles';
const SYNC_INTERVAL_MS = 10_000;
const SELF_WRITE_GRACE_S = 25;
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

  /** Bumped on every auto-sync pass; memory tabs quietly reload when it changes. */
  syncTick: number = 0;

  private _client: KnoxClient | null = null;
  private listeners: Array<() => void> = [];
  private sleepTimer: number | null = null;
  private petBackTimer: number | null = null;
  private syncTimer: number | null = null;
  private seenIds: Set<string> | null = null;
  private seenScope: number | null = -2;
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
    const rolesJson = await getString(KEY_ROLES);
    if (rolesJson) {
      try {
        const parsed = JSON.parse(rolesJson) as Record<string, string>;
        for (const k of Object.keys(parsed)) {
          const id = Number(k);
          if (Number.isFinite(id)) this.settings.roleNames.set(id, `${parsed[k]}`);
        }
      } catch (_) {
        // ignore corrupt roles payload
      }
    }
    this.rebuildClient();
    this.armSleep();
    this.emit();
    if (this.client) await this.refreshSpaces();
    this.startAutoSync();
  }

  // -------------------- auto-sync across devices --------------------
  // Mirrors the Flutter Shell._sync(): every 10 seconds (and on tab switch /
  // app resume) re-read the active scope's memories; when an id we have not
  // seen appears — and it was not written by this device moments ago — the
  // pet announces it.

  private startAutoSync(): void {
    if (this.syncTimer != null) return;
    this.syncTimer = setInterval(() => { this.syncNow(); }, SYNC_INTERVAL_MS);
  }

  async syncNow(): Promise<void> {
    const client = this._client;
    if (!client) return;
    this.syncTick++;
    try {
      await this.refreshSpaces();
    } catch (_) {
      // refreshSpaces already swallows errors
    }
    const scope = this.settings.spaceId;
    try {
      const items = await client.memories(scope, 50);
      const ids = new Set<string>();
      for (const m of items) {
        const id = m['id'];
        if (id != null) ids.add(`${id}`);
      }
      if (this.seenIds != null && this.seenScope === scope) {
        let freshText: string | null = null;
        for (const m of items) {
          const id = m['id'];
          if (id != null && !this.seenIds.has(`${id}`)) {
            const content = m['content'];
            freshText = content == null ? '' : `${content}`;
            break;
          }
        }
        const sinceWrite = (Date.now() - getLastWrite()) / 1000;
        if (freshText != null && sinceWrite > SELF_WRITE_GRACE_S) {
          const short = freshText.length > 60 ? `${freshText.substring(0, 60)}...` : freshText;
          this.flash(PetMood.Notified, `New memory arrived: "${short}"`, 5);
        }
      }
      this.seenIds = ids;
      this.seenScope = scope;
    } catch (_) {
      // ignore transient sync errors, same as the Flutter version
    }
    this.emit();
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
    this.seenIds = null;
    this.seenScope = -2;
    this.emit();
    if (this._client) await this.refreshSpaces();
  }

  async setName(n: string): Promise<void> {
    const name = n.trim();
    await putString(KEY_NAME, name);
    this.settings.name = name;
    this.emit();
  }

  /** Per-space display name override; empty string resets to the default name. */
  async setRoleName(spaceId: number, n: string): Promise<void> {
    const trimmed = n.trim();
    if (trimmed.length === 0) {
      this.settings.roleNames.delete(spaceId);
    } else {
      this.settings.roleNames.set(spaceId, trimmed);
    }
    const obj: Record<string, string> = {};
    this.settings.roleNames.forEach((v: string, k: number) => { obj[`${k}`] = v; });
    await putString(KEY_ROLES, JSON.stringify(obj));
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
