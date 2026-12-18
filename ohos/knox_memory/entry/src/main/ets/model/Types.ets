/**
 * Shared model types for the Bern HarmonyOS app, mirroring lib/core and
 * lib/pet from the Flutter version so behaviour stays aligned.
 */

/** Loosely typed JSON object, the ArkTS-sanctioned stand-in for `any` maps. */
export type JsonMap = Record<string, Object | null>;

export enum PetMood {
  Standing = 'standing',
  Waiting = 'waiting',
  Thinking = 'thinking',
  Reading = 'reading',
  Noting = 'noting',
  Checking = 'checking',
  ReminderSet = 'reminderSet',
  Notified = 'notified',
  Sleeping = 'sleeping',
}

export const PET_MOODS: PetMood[] = [
  PetMood.Standing, PetMood.Waiting, PetMood.Thinking, PetMood.Reading, PetMood.Noting,
  PetMood.Checking, PetMood.ReminderSet, PetMood.Notified, PetMood.Sleeping,
];

/** Frame counts per mood folder under resources/rawfile/pet/<mood>/NN.png (copied from assets/). */
export const PET_FRAME_COUNT: Record<string, number> = {
  [PetMood.Standing]: 19,
  [PetMood.Waiting]: 17,
  [PetMood.Thinking]: 20,
  [PetMood.Reading]: 10,
  [PetMood.Noting]: 17,
  [PetMood.Checking]: 13,
  [PetMood.ReminderSet]: 20,
  [PetMood.Notified]: 20,
  [PetMood.Sleeping]: 18,
};

export class PetView {
  mood: PetMood;
  bubble: string | null;
  constructor(mood: PetMood, bubble: string | null) {
    this.mood = mood;
    this.bubble = bubble;
  }
}

export class Settings {
  apiKey: string = '';
  spaceId: number | null = null;
  sessionId: string = '';
  name: string = '';
  /** Per-space display name override, mirroring Flutter's roleNames map. */
  roleNames: Map<number, string> = new Map();

  get roleName(): string {
    if (this.spaceId != null) {
      const r = this.roleNames.get(this.spaceId);
      if (r != null && r.length > 0) return r;
    }
    return this.name;
  }
}

export class ChatReply {
  text: string;
  callId: string | null;
  meta: JsonMap;
  constructor(text: string, callId: string | null, meta: JsonMap) {
    this.text = text;
    this.callId = callId;
    this.meta = meta;
  }

  get injected(): Object[] {
    const keys = ['injected_memories', 'memories', 'injected', 'memory_ids'];
    for (const k of keys) {
      const v = this.meta[k];
      if (Array.isArray(v)) return v as Object[];
    }
    return [];
  }
}

export class Msg {
  mine: boolean;
  text: string;
  reply: ChatReply | null;
  constructor(mine: boolean, text: string, reply: ChatReply | null = null) {
    this.mine = mine;
    this.text = text;
    this.reply = reply;
  }
}

export class KnoxException extends Error {
  status: number | null;
  constructor(message: string, status: number | null = null) {
    super(message);
    this.status = status;
  }
}

export function idOf(m: JsonMap): number | null {
  const v = m['id'];
  if (typeof v === 'number') return v;
  if (typeof v === 'string') {
    const n = Number(v);
    return Number.isFinite(n) ? n : null;
  }
  return null;
}

export function textOf(m: JsonMap): string {
  const v = m['content'] ?? m['text'] ?? m['fact'] ?? m['summary'];
  return v == null ? '' : `${v}`;
}

export function persona(name: string, contextName: string | null, tone: string = 'Be warm and caring, like a family butler.'): string {
  const who = name.length === 0 ? 'the user' : name;
  const ctx = contextName == null ? '' : `The current context is "${contextName}"; only use shared memories of this context. `;
  return `You are Bern, a Bernese mountain dog butler in a tuxedo, the shared memory pet of a family and its teams. ` +
    `Be concise, with an occasional woof. ${tone} Answer only from memory; if you do not remember, say so honestly and never make things up. ` +
    `The person talking to you right now is ${who}. "I", "me" and "my" always refer to ${who}. ` +
    `${ctx}` +
    `Memories written like "Anna said: ..." are statements by that person. Never attribute them to the person talking to you unless the name matches. ` +
    `When an answer comes from a statement by someone else, say who said it. If different people say different things about the same topic, ` +
    `report each version with the speaker name instead of merging them. Always reply in English.`;
}
