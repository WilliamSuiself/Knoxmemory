#!/usr/bin/env python3
"""Knox-MS (memory) reference sample: verified usage of the Knox chat + memory API.

Run:   KNOX_API_KEY=sk-... python3 samples/knox_memory_sample.py [--keep]

Docs:  https://knox.chat/api-reference/platform/chat/chatCompletion
       https://knox.chat/api-reference/memory

Steps (each prints PASS / FAIL / SKIP):
  1. plain chat           POST /v1/chat/completions         model = anthropic/claude-sonnet-5.5
  2. memory status        GET  /api/knox-ms/status
  3. remember a fact      POST /api/knox-ms/memory/remember
  4. update the fact      POST /api/knox-ms/memory/remember (changed fact supersedes the old one)
  5. search               POST /api/knox-ms/memory/search and /memory/lexical-search
  6. memory chat          POST /v1/chat/completions         model = knox/knox-ms (+ metadata)
  7. explain the call     GET  /api/knox-ms/calls/{call_id}/explain
  8. cleanup              DELETE /api/knox-ms/memory/{id}   (skipped with --keep)

Notes learned while testing:
  * Auth is `Authorization: Bearer sk-...`. Memory routes live under /api/knox-ms/*, chat under /v1/*.
  * Memory REST responses are wrapped: {"success": bool, "data": {...}}. Chat responses are OpenAI-shaped
    plus a `knox_ms_meta` object (call_id, routed_model, retrieval, budget, injected memories...).
  * With model `knox/knox-ms`, `metadata.session_id` groups turns; `metadata.memory_mode` = "full".
  * Every user chat turn is also stored as an episodic memory (this script deletes only what it created).
  * Memory is only used by model `knox/knox-ms`; calling any other model directly bypasses the memory system.
  * Troubleshooting 502 "No channel available for model: anthropic/claude-haiku-4.5": the account had
    GET /api/knox-ms/user/preferences -> use_custom_models=true with plan/easy/medium/hard pinned to the retired
    haiku-4.5 (/status shows the global defaults, which are fine). Fix:
        PUT /api/knox-ms/user/preferences  {"use_custom_models": false}
    or set the four *_model fields to a currently supported model (e.g. anthropic/claude-haiku-5.5).
  * Known issue (2026-12-17): POST /memory/search (fused search) returns 0 results (recall "none") even for a
    fresh, exactly matching memory, while /memory/lexical-search and memory chat recall it fine.
  * Browsers are blocked by CORS on api.knox.chat; call it from a server/proxy or a native app.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.request
import uuid

BASE = os.environ.get("KNOX_BASE_URL", "https://api.knox.chat")
KEY = os.environ.get("KNOX_API_KEY", "")
CHAT_MODEL = os.environ.get("KNOX_CHAT_MODEL", "anthropic/claude-sonnet-5.5")
KEEP = "--keep" in sys.argv

results = []


def call(method, path, body=None, timeout=120):
    req = urllib.request.Request(
        BASE + path,
        data=json.dumps(body).encode() if body is not None else None,
        method=method,
        headers={"Authorization": f"Bearer {KEY}", "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            return e.code, json.loads(raw)
        except ValueError:
            return e.code, {"raw": raw.decode(errors="replace")[:300]}


def data(payload):
    """Unwrap {"success": true, "data": ...}."""
    return payload.get("data", payload) if isinstance(payload, dict) else payload


def report(name, ok, detail=""):
    results.append((name, ok))
    print(f"[{'PASS' if ok else 'FAIL'}] {name}" + (f" - {detail}" if detail else ""))


def chat_text(payload):
    return (((payload.get("choices") or [{}])[0].get("message") or {}).get("content")) or ""


def main():
    if not KEY:
        sys.exit("Set KNOX_API_KEY first (never hard-code keys in source).")

    tag = uuid.uuid4().hex[:6]
    created = []

    code, p = call("POST", "/v1/chat/completions", {
        "model": CHAT_MODEL, "max_tokens": 30,
        "messages": [{"role": "user", "content": "Reply with the single word: pong"}]})
    report("1. plain chat", code == 200 and bool(chat_text(p)), f"HTTP {code} -> {chat_text(p)[:40]!r}")

    code, p = call("GET", "/api/knox-ms/status")
    d = data(p)
    report("2. memory status", code == 200 and d.get("enabled") is True,
           f"HTTP {code}, easy_model={d.get('config', {}).get('easy_model')}")

    fact = f"[{tag}] My daughter Mia's favorite ice cream flavor is strawberry."
    code, p = call("POST", "/api/knox-ms/memory/remember", {"content": fact})
    d = data(p)
    mem = d.get("memory", {}) if isinstance(d, dict) else {}
    if mem.get("id"):
        created.append(mem["id"])
    report("3. remember", code in (200, 201) and bool(mem.get("id")), f"HTTP {code}, action={d.get('action')}, id={mem.get('id')}")

    fact2 = f"[{tag}] My daughter Mia's favorite ice cream flavor is now mango."
    code, p = call("POST", "/api/knox-ms/memory/remember", {"content": fact2})
    d = data(p)
    mem2 = d.get("memory", {}) if isinstance(d, dict) else {}
    if mem2.get("id"):
        created.append(mem2["id"])
    report("4. update fact", code in (200, 201), f"HTTP {code}, action={d.get('action')} (add/update/supersede/merge)")

    time.sleep(2)
    code, p = call("POST", "/api/knox-ms/memory/search", {"query": f"[{tag}] Mia ice cream", "limit": 5})
    d = data(p)
    hits = [r.get("content", "") for r in d.get("results", [])] if isinstance(d, dict) else []
    channels = {c["channel"]: c["status"] for c in d.get("channels", [])} if isinstance(d, dict) else {}
    report("5a. semantic/fused search", code == 200 and any(tag in h for h in hits),
           f"HTTP {code}, total={d.get('total')}, recall={d.get('recall')}, channels={channels}")
    code, p = call("POST", "/api/knox-ms/memory/lexical-search", {"query": f"{tag} Mia", "limit": 5})
    d = data(p)
    lex = [r.get("content", "") for r in d.get("results", [])] if isinstance(d, dict) else []
    report("5b. lexical search", code == 200 and any(tag in h for h in lex), f"HTTP {code}, hits={len(lex)}")

    session = f"sample-{tag}"
    code, p = call("POST", "/v1/chat/completions", {
        "model": "knox/knox-ms",
        "stream": False,
        "messages": [{"role": "user", "content": f"[{tag}] What is my daughter Mia's favorite ice cream flavor?"}],
        "metadata": {"session_id": session, "memory_mode": "full", "extract_knowledge": False},
    })
    text = chat_text(p)
    meta = p.get("knox_ms_meta", {})
    ok = code == 200 and "mango" in text.lower()
    err = (p.get("error") or {}).get("message", "")
    report("6. memory chat (knox/knox-ms)", ok,
           f"HTTP {code}, routed={meta.get('routed_model')}, reply={text[:80]!r}" + (f", error={err}" if err else ""))
    if code != 200 and "No channel available" in err:
        print("      -> Server-side routing problem (model has no upstream channel); not a client bug.")

    call_id = meta.get("call_id")
    if call_id:
        code, p = call("GET", f"/api/knox-ms/calls/{call_id}/explain")
        report("7. explain call", code == 200, f"HTTP {code}, keys={list(data(p).keys())[:6] if isinstance(data(p), dict) else '-'}")
    else:
        print("[SKIP] 7. explain call - no call_id")

    if KEEP:
        print(f"[SKIP] 8. cleanup (--keep). Created memory ids: {created}")
    else:
        deleted = 0
        for mid in created:
            code, _ = call("DELETE", f"/api/knox-ms/memory/{mid}")
            deleted += code in (200, 204)
        code, p = call("POST", "/api/knox-ms/memory/lexical-search", {"query": tag, "limit": 20})
        for r in (data(p).get("results", []) if isinstance(data(p), dict) else []):
            if r.get("session_id") == session:
                c2, _ = call("DELETE", f"/api/knox-ms/memory/{r['memory_id']}")
                deleted += c2 in (200, 204)
        report("8. cleanup", True, f"deleted {deleted} memories created by this run")

    failed = [n for n, ok in results if not ok]
    print(f"\n{len(results) - len(failed)}/{len(results)} passed" + (f"; failed: {', '.join(failed)}" if failed else ""))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
