# Bern — HarmonyOS NEXT native port

This is a native ArkTS + ArkUI HarmonyOS app, functionally aligned with the Flutter version in
`lib/`. It talks to the same Knox memory API (`knox/knox-ms` chat, `memory/remember`,
`lexical-search`, shared Spaces, conflicts, reminders) directly over HTTP, so no Flutter/OpenHarmony
embedding is involved — this is a straight rewrite, similar to other native ports in this
workspace (e.g. `sleep-main/ohos`).

## Layout

```
ohos/knox_memory/
├── AppScope/                       app-level manifest + icon/strings
├── build-profile.json5             product config (signing is empty — see below)
├── entry/
│   └── src/main/
│       ├── module.json5            entry module manifest (Ability, permissions)
│       ├── ets/
│       │   ├── EntryAbility.ets    UIAbility, loads pages/Index
│       │   ├── common/AppTheme.ets         colors/sizes (mirrors Material seed color)
│       │   ├── model/Types.ets             PetMood, Settings, ChatReply, JsonMap, persona()
│       │   ├── model/Contexts.ets          context types (family/work/project/brainstorm), mirrors contexts.dart
│       │   ├── services/KnoxClient.ets      HTTP client for the Knox memory API (@kit.NetworkKit)
│       │   ├── services/PreferencesStore.ets  KV wrapper (@kit.ArkData), mirrors SharedPreferences
│       │   ├── viewmodel/AppStore.ets        single app-wide store + pub/sub (mirrors state.dart + pet.dart)
│       │   ├── components/PetSprite.ets      numbered-PNG sprite animator (rawfile)
│       │   ├── components/NewContextDialog.ets  typed context creation dialog (mirrors new_context.dart)
│       │   └── pages/
│       │       ├── Index.ets        entry page: API-key gate or the 3-tab Shell
│       │       ├── HomeTab.ets       chat with Bern, teach mode, context chips, per-context roles, save-note
│       │       ├── MemoryTab.ets     Memories / Conflicts / Reminders sub-tabs
│       │       └── FamilyTab.ets     contexts (spaces), invite/roles, your name
│       └── resources/rawfile/pet/<mood>/NN.png   copied from ../../assets/<mood>/
```

## Feature parity with the Flutter app

| Feature | Flutter (`lib/`) | HarmonyOS (`ohos/knox_memory`) |
|---|---|---|
| API key gate | `main.dart: KeyGate` | `pages/Index.ets: KeyGate` |
| Chat + teach mode | `screens/home_screen.dart` | `pages/HomeTab.ets` |
| Pet sprite animation | `pet/pet.dart` (asset bundle scan) | `components/PetSprite.ets` (`$rawfile` + setInterval) |
| Memories / search / forget | `screens/memory_screen.dart: _SearchTab` | `pages/MemoryTab.ets: MemoriesSubTab` |
| Conflicts | `_ConflictTab` | `ConflictsSubTab` |
| Reminders | `_ReminderTab` | `RemindersSubTab` |
| Contexts (spaces), invite, roles | `screens/family_screen.dart` | `pages/FamilyTab.ets` |
| Multi-context switching chips, typed contexts | `core/contexts.dart`, `screens/new_context.dart` | `model/Contexts.ets`, `components/NewContextDialog.ets` |
| Per-context role names | `state.dart: roleNames` | `AppStore.setRoleName` (persisted as JSON) |
| Auto-sync across devices (10s poll, resume/tab refresh, new-memory pet notification) | `main.dart: _ShellState._sync` | `AppStore.syncNow` + `EntryAbility.onForeground` |
| Save-answer-to-context (📌) | `home_screen.dart: _saveNote` | `pages/HomeTab.ets: saveNote` |
| Settings/session persistence | `shared_preferences` | `@kit.ArkData` `preferences` |
| Knox HTTP client | `core/knox_client.dart` (dio) | `services/KnoxClient.ets` (`@kit.NetworkKit` `http`) |

## Building

Requires DevEco Studio (bundled Node/ohpm/hvigor + OpenHarmony SDK). From a shell:

```bash
export PATH="/Applications/DevEco-Studio.app/Contents/tools/node/bin:/Applications/DevEco-Studio.app/Contents/tools/ohpm/bin:/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin:$PATH"
export DEVECO_SDK_HOME="/Applications/DevEco-Studio.app/Contents/sdk"
cd ohos/knox_memory
hvigorw assembleHap -p product=default -p buildMode=debug --no-daemon
```

This produces `entry/build/default/outputs/default/entry-default-unsigned.hap` and is how this
port was verified (`BUILD SUCCESSFUL`, ArkTS compiler clean). It is **unsigned** on purpose:
`build-profile.json5` ships with an empty `signingConfigs`, exactly like a freshly generated
DevEco Studio project — this avoids baking a particular developer's signing material into the
repo.

## Running on a device/simulator

1. Open `ohos/knox_memory` in DevEco Studio.
2. Use **File > Project Structure > Signing Configs > Automatically generate signature**
   (or just let DevEco Studio prompt you) while logged into a Huawei account. This is the same
   one-time step used for the other native ports in this workspace.
3. Run the `entry` target on a simulator or a real device in Developer Mode.

## Notes

- Pet sprite frames are the same PNG sequences the Flutter app uses, copied verbatim into
  `entry/src/main/resources/rawfile/pet/<mood>/`.
- `AppStore` is a singleton with a tiny pub/sub (`subscribe()`/emit on mutation); pages subscribe
  in `aboutToAppear()` and bump a local `@State tick`, read indirectly via an invisible
  zero-size node so re-renders don't remount (and reset) the rest of the page.
- `showToast` uses `this.getUIContext().getPromptAction()` (the current, non-deprecated API).
  `DatePickerDialog`/`TimePickerDialog` still use the classic `.show()` API (flagged deprecated by
  the linter but functional) — left as-is to keep the reminder flow simple.
