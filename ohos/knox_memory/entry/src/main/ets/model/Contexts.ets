/**
 * Context typing, mirroring lib/core/contexts.dart: each shared space gets a
 * type (family / work / project / brainstorm) encoded in the project_id
 * prefix, which drives the UI color/icon and the persona tone given to Bern.
 * Icons are emoji because ArkUI has no Material icon font.
 */
import { JsonMap } from './Types';

export enum CtxType {
  Family = 'family',
  Work = 'work',
  Project = 'project',
  Brainstorm = 'brainstorm',
}

export class CtxInfo {
  type: CtxType;
  label: string;
  icon: string;
  color: string;
  hint: string;
  tone: string;
  greeting: string;
  constructor(type: CtxType, label: string, icon: string, color: string, hint: string, tone: string, greeting: string) {
    this.type = type;
    this.label = label;
    this.icon = icon;
    this.color = color;
    this.hint = hint;
    this.tone = tone;
    this.greeting = greeting;
  }
}

export const CTX_INFOS: CtxInfo[] = [
  new CtxInfo(CtxType.Family, 'Family', '🏠', '#E8A33D', 'e.g. Our Home',
    'Be warm and caring, like a family butler.', 'Welcome home, {name}! Woof!'),
  new CtxInfo(CtxType.Work, 'Work', '💼', '#3F6FB5', 'e.g. Acme Corp',
    'Be professional, concise and precise, like an executive assistant. Prefer bullet points for lists.', 'Good day, {name}. Work mode on.'),
  new CtxInfo(CtxType.Project, 'Project', '👥', '#2E9C73', 'e.g. Project Atlas',
    'Be task-focused: surface decisions, owners, deadlines and open questions from the memory.', 'Project time, {name}! Let me pull up the team notes.'),
  new CtxInfo(CtxType.Brainstorm, 'Brainstorm', '💡', '#9B59B6', 'e.g. Product ideas',
    'Be playful and creative. Build on earlier ideas from memory, connect them, and propose new angles. Credit each idea to the person who said it.',
    'Ooh, idea time, {name}! Toss me your wildest thoughts.'),
];

export const PRIVATE_INFO: CtxInfo = new CtxInfo(CtxType.Family, 'Private', '🔒', '#6D4C41', '',
  'Be warm and personal.', 'Just you and me now, {name}. Only your private memory.');

export function infoOfType(t: CtxType): CtxInfo {
  for (const i of CTX_INFOS) {
    if (i.type === t) return i;
  }
  return CTX_INFOS[2];
}

/** Mirrors Dart infoOf(): infer the type from the project_id prefix. */
export function infoOf(space: JsonMap | null): CtxInfo {
  if (space == null) return PRIVATE_INFO;
  const pidRaw = space['project_id'];
  const pid = pidRaw == null ? '' : `${pidRaw}`;
  for (const i of CTX_INFOS) {
    if (pid.startsWith(`${i.type}-`)) return i;
  }
  return infoOfType(CtxType.Project);
}

/** Mirrors Dart newProjectId(): '<type>-<slug>-<rand16>'. */
export function newProjectId(t: CtxType, name: string): string {
  const base = name.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '');
  const rnd = Math.floor(Math.random() * 0xffff).toString(16).padStart(4, '0');
  return `${t}-${base.length === 0 ? 'ctx' : base}-${rnd}`;
}
