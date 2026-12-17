# Bern - a shared memory pet (Knox-MS demo)

Bern is a Bernese mountain dog butler who remembers things for you and your family. Flutter app (Android + Web) built on the
Knox memory API: `knox/knox-ms` chat, `memory/remember`, `lexical-search`, shared Spaces, conflicts, reminders and `calls/explain`.
A native HarmonyOS NEXT port with the same feature set lives in `ohos/knox_memory` (see `ohos/README.md`).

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
