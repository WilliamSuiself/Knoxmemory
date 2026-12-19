# Bern - a shared memory pet (Knox-MS demo)

Bern is a Bernese mountain dog butler who remembers things for you and your family. Flutter app (Android + Web) built on the
Knox memory API: `knox/knox-ms` chat, `memory/remember`, `lexical-search`, shared Spaces, conflicts, reminders and `calls/explain`.
A native HarmonyOS NEXT port with the same feature set lives in `ohos/knox_memory` (see `ohos/README.md`).

## About Knox Memory System (Knox-MS)

Bern is built on [Knox-MS](https://knoxos.com/docs/knox-ms-longmemeval-v2-results), the long-term memory engine behind the
Knox API. Instead of stuffing chat history into the prompt, every fact is written to structured memory (`memory/remember`)
and later recalled by the `knox/knox-ms` chat model through typed memory nodes - static facts, dynamic (changing) facts,
procedures and "gotchas" - scoped per-user and per-space, which is what enables Bern's shared family/workspace contexts.

Published [LongMemEval-V2](https://knoxos.com/docs/knox-ms-longmemeval-v2-results) results (self-reported by the vendor):

- **76.3%** accuracy at small scale and **64.3%** at mid scale in `deep` mode, ranking **#2 overall** (70.3 composite)
  on the public leaderboard while answering in **18-23 s** - roughly 6-10x faster than comparable entries (108-186 s).
- **Best-in-class on procedure and gotcha questions**, the two categories closest to real household/team usage
  ("how do I reset the router", "the door code changed last week").
- Retrieval is purely lexical (no embeddings); recall stays at 100% from 1K up to 1M memories in the vendor's own
  [measured results](https://knoxos.com/docs/knox-ms-measured-results).
- Known weak spots the vendor itself discloses: `fast` mode accuracy drops sharply (~34%), and mid-scale recall
  degrades compared to small scale - worth keeping in mind when evaluating chat latency vs. answer quality trade-offs.

## Run

1. `cp env.example.json env.json` and put your Knox API key in it (`env.json` is git-ignored, never commit keys).
2. Android: `flutter run --dart-define-from-file=env.json`
3. Web: `flutter build web --release --dart-define-from-file=env.json && python3 tool/serve_web.py 8080`
   (the proxy is needed because api.knox.chat rejects browser origins via CORS).
4. HarmonyOS: see `ohos/README.md` (build verified with `hvigorw assembleHap`; open in DevEco Studio to sign and run).

## Useful

- `samples/knox_memory_sample.py` - verified Python sample for chat + memory APIs (`KNOX_API_KEY=... python3 samples/knox_memory_sample.py`).
- `tool/e2e_web.mjs` - Playwright end-to-end test of the web app (teach a fact, then ask Bern about it).

## Gotchas

- Memory is only used by model `knox/knox-ms`. If it returns 502 "No channel available for model ...", check
  `GET /api/knox-ms/user/preferences`: pinned custom models (`use_custom_models: true`) may point to a retired model.
- Newly written memories take roughly 10 seconds before chat can recall them.
- Pet animation frames live in `assets/<state>/NN.png`.
