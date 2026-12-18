import { markLocalWrite } from './StateHooks';
import { http } from '@kit.NetworkKit';
import { KnoxException, ChatReply, JsonMap } from '../model/Types';

const BASE_URL = 'https://api.knox.chat';

type JsonValue = Object;

function friendly(status: number | undefined, message: string): string {
  switch (status) {
    case 401: return 'Invalid or expired API key';
    case 402: return 'Insufficient balance';
    case 403: return `Permission denied: ${message}`;
    case 429: return 'Too many requests, try again shortly';
    default: return message;
  }
}

function query(params?: JsonMap): string {
  if (!params) return '';
  const parts: string[] = [];
  for (const k of Object.keys(params)) {
    const v = params[k];
    if (v === undefined || v === null) continue;
    parts.push(`${encodeURIComponent(k)}=${encodeURIComponent(`${v}`)}`);
  }
  return parts.length ? `?${parts.join('&')}` : '';
}

function isJsonMap(v: Object | null): boolean {
  return v !== null && typeof v === 'object' && !Array.isArray(v);
}

/**
 * Errors come back either as {"message": "..."} or, from the op-api layer,
 * as {"error": {"message": "...", "type": "..."}}; unwrap both shapes so a
 * nested error object does not get stringified as "[object Object]".
 */
function errMsg(m: JsonMap, fallback: string): string {
  const msg = m['message'];
  if (typeof msg === 'string' && msg.length > 0) return msg;
  const err = m['error'];
  if (isJsonMap(err)) {
    const nested = (err as JsonMap)['message'];
    if (typeof nested === 'string' && nested.length > 0) return nested;
  }
  if (typeof err === 'string' && err.length > 0) return err;
  return fallback;
}

function asList(d: JsonValue | null, keys: string[] = ['results', 'items', 'memories', 'spaces', 'conflicts', 'reminders', 'members']): JsonMap[] {
  if (d == null) return [];
  if (Array.isArray(d)) {
    const out: JsonMap[] = [];
    for (const e of d as Object[]) {
      if (isJsonMap(e)) out.push(e as JsonMap);
    }
    return out;
  }
  if (typeof d === 'object') {
    const m = d as JsonMap;
    for (const k of keys) {
      if (Array.isArray(m[k])) return asList(m[k] as JsonValue);
    }
  }
  return [];
}

export class KnoxClient {
  private apiKey: string;
  constructor(apiKey: string) {
    this.apiKey = apiKey;
  }

  private async req(method: http.RequestMethod, path: string, body?: JsonMap, params?: JsonMap): Promise<JsonValue | null> {
    const url = `${BASE_URL}${path}${query(params)}`;
    const request = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method,
        header: { 'Authorization': `Bearer ${this.apiKey}`, 'Content-Type': 'application/json' },
        connectTimeout: 15000,
        readTimeout: 90000,
        expectDataType: http.HttpDataType.STRING,
        usingCache: false,
      };
      if (body !== undefined) options.extraData = JSON.stringify(body);
      const response = await request.request(url, options);
      let parsed: JsonValue | null = null;
      if (typeof response.result === 'string' && response.result.length > 0) {
        try { parsed = JSON.parse(response.result) as JsonValue; } catch (_) { parsed = response.result; }
      }
      if (response.responseCode < 200 || response.responseCode >= 300) {
        const m = isJsonMap(parsed) ? (parsed as JsonMap) : null;
        const msg = m ? errMsg(m, JSON.stringify(m)) : `HTTP ${response.responseCode}`;
        throw new KnoxException(friendly(response.responseCode, msg), response.responseCode);
      }
      if (isJsonMap(parsed) && (parsed as JsonMap)['success'] === false) {
        const m = parsed as JsonMap;
        throw new KnoxException(friendly(response.responseCode, errMsg(m, 'Request failed')), response.responseCode);
      }
      if (isJsonMap(parsed) && (parsed as JsonMap)['data'] !== undefined) {
        return (parsed as JsonMap)['data'];
      }
      return parsed;
    } catch (e) {
      if (e instanceof KnoxException) throw e;
      throw new KnoxException(`Network request failed: ${(e as Error).message ?? e}`);
    } finally {
      request.destroy();
    }
  }

  async chat(messages: JsonMap[], sessionId: string, projectId?: string, temperature: number = 0.8): Promise<ChatReply> {
    const metadata: JsonMap = {};
    metadata['session_id'] = sessionId;
    metadata['memory_mode'] = 'full';
    metadata['extract_knowledge'] = true;
    if (projectId) metadata['project_id'] = projectId;
    const body: JsonMap = {};
    body['model'] = 'knox/knox-ms';
    body['messages'] = messages;
    body['temperature'] = temperature;
    body['stream'] = false;
    body['metadata'] = metadata;
    const r = await this.req(http.RequestMethod.POST, '/v1/chat/completions', body) as JsonMap;
    const choices = r['choices'] as JsonMap[] | undefined;
    let text = '';
    if (choices && choices.length > 0) {
      const message = choices[0]['message'] as JsonMap | undefined;
      if (message) text = `${message['content'] ?? ''}`;
    }
    const meta = (r['knox_ms_meta'] as JsonMap) ?? {};
    const callId = meta['call_id'] ?? r['id'];
    return new ChatReply(text, callId == null ? null : `${callId}`, meta);
  }

  async remember(content: string, spaceId?: number | null, category?: string): Promise<JsonMap> {
    markLocalWrite();
    const body: JsonMap = {};
    body['content'] = content;
    if (spaceId != null) body['space_id'] = spaceId;
    if (category) body['category'] = category;
    const r = await this.req(http.RequestMethod.POST, '/api/knox-ms/memory/remember', body);
    return isJsonMap(r) ? (r as JsonMap) : {};
  }

  async search(q: string, limit: number = 20): Promise<JsonMap[]> {
    const body: JsonMap = {};
    body['query'] = q;
    body['limit'] = limit;
    return asList(await this.req(http.RequestMethod.POST, '/api/knox-ms/memory/lexical-search', body));
  }

  async forget(id: string | number, spaceId?: number | null): Promise<void> {
    let params: JsonMap | undefined = undefined;
    if (spaceId != null) {
      params = {};
      params['space_id'] = spaceId;
    }
    await this.req(http.RequestMethod.DELETE, `/api/knox-ms/memory/${id}`, undefined, params);
  }

  async explain(callId: string): Promise<JsonValue | null> {
    return this.req(http.RequestMethod.GET, `/api/knox-ms/calls/${callId}/explain`);
  }

  async conflicts(spaceId?: number | null): Promise<JsonMap[]> {
    let params: JsonMap | undefined = undefined;
    if (spaceId != null) {
      params = {};
      params['space_id'] = spaceId;
    }
    return asList(await this.req(http.RequestMethod.GET, '/api/knox-ms/memory/conflicts', undefined, params));
  }

  async resolveConflict(id: string | number, action: string, spaceId?: number | null): Promise<void> {
    const body: JsonMap = {};
    body['action'] = action;
    let params: JsonMap | undefined = undefined;
    if (spaceId != null) {
      params = {};
      params['space_id'] = spaceId;
    }
    await this.req(http.RequestMethod.POST, `/api/knox-ms/memory/conflicts/${id}/resolve`, body, params);
  }

  async memories(spaceId?: number | null, limit: number = 100): Promise<JsonMap[]> {
    const params: JsonMap = {};
    params['level'] = 'long_term';
    params['limit'] = limit;
    if (spaceId != null) params['space_id'] = spaceId;
    return asList(await this.req(http.RequestMethod.GET, '/api/knox-ms/memory', undefined, params));
  }

  async spaces(): Promise<JsonMap[]> {
    return asList(await this.req(http.RequestMethod.GET, '/api/knox-ms/spaces'));
  }

  async createSpace(name: string, projectId: string): Promise<JsonMap> {
    const body: JsonMap = {};
    body['name'] = name;
    body['kind'] = 'project';
    body['project_id'] = projectId;
    return await this.req(http.RequestMethod.POST, '/api/knox-ms/spaces', body) as JsonMap;
  }

  async space(id: number): Promise<JsonMap> {
    return await this.req(http.RequestMethod.GET, `/api/knox-ms/spaces/${id}`) as JsonMap;
  }

  async addMember(spaceId: number, username: string, role: string): Promise<void> {
    const body: JsonMap = {};
    body['username'] = username;
    body['role'] = role;
    await this.req(http.RequestMethod.POST, `/api/knox-ms/spaces/${spaceId}/members`, body);
  }

  async removeMember(spaceId: number, userId: number): Promise<void> {
    await this.req(http.RequestMethod.DELETE, `/api/knox-ms/spaces/${spaceId}/members/${userId}`);
  }

  async deleteSpace(id: number): Promise<void> {
    await this.req(http.RequestMethod.DELETE, `/api/knox-ms/spaces/${id}`);
  }

  async addReminder(content: string, at: Date): Promise<JsonMap> {
    const trigger: JsonMap = {};
    trigger['at'] = at.toISOString();
    const body: JsonMap = {};
    body['content'] = content;
    body['trigger'] = trigger;
    return await this.req(http.RequestMethod.POST, '/api/knox-ms/memory/reminders', body) as JsonMap;
  }

  async reminders(): Promise<JsonMap[]> {
    return asList(await this.req(http.RequestMethod.GET, '/api/knox-ms/memory/reminders'));
  }

  async cancelReminder(id: string | number): Promise<void> {
    await this.req(http.RequestMethod.DELETE, `/api/knox-ms/memory/reminders/${id}`);
  }

  async home(): Promise<JsonMap> {
    return await this.req(http.RequestMethod.GET, '/api/knox-ms/memory/home') as JsonMap;
  }
}
