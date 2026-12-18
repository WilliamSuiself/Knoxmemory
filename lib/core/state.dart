import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'knox_client.dart';

const _envKey = String.fromEnvironment('KNOX_API_KEY');

final prefsProvider = Provider<SharedPreferences>((_) => throw UnimplementedError());

class Settings {
  const Settings({this.apiKey = '', this.spaceId, this.sessionId = '', this.name = '', this.roleNames = const {}});
  final String apiKey;
  final int? spaceId;
  final String sessionId;
  final String name;
  final Map<int, String> roleNames;
  String get roleName => roleNames[spaceId] ?? name;
  Settings copyWith({String? apiKey, int? spaceId, bool clearSpace = false, String? name, Map<int, String>? roleNames}) => Settings(
      apiKey: apiKey ?? this.apiKey,
      spaceId: clearSpace ? null : (spaceId ?? this.spaceId),
      sessionId: sessionId,
      name: name ?? this.name,
      roleNames: roleNames ?? this.roleNames);
}

class SettingsController extends Notifier<Settings> {
  @override
  Settings build() {
    final p = ref.read(prefsProvider);
    var sid = p.getString('session');
    if (sid == null) {
      sid = 'pet-${DateTime.now().millisecondsSinceEpoch}';
      p.setString('session', sid);
    }
    return Settings(apiKey: p.getString('key') ?? _envKey, spaceId: p.getInt('space'), sessionId: sid,
        name: p.getString('name') ?? '',
        roleNames: {for (final e in (jsonDecode(p.getString('roles') ?? '{}') as Map).entries) int.parse('${e.key}'): '${e.value}'});
  }

  void setKey(String k) {
    ref.read(prefsProvider).setString('key', k.trim());
    state = state.copyWith(apiKey: k.trim());
  }

  void setName(String n) {
    ref.read(prefsProvider).setString('name', n.trim());
    state = state.copyWith(name: n.trim());
  }

  void setRoleName(int spaceId, String n) {
    final m = {...state.roleNames};
    n.trim().isEmpty ? m.remove(spaceId) : m[spaceId] = n.trim();
    ref.read(prefsProvider).setString('roles', jsonEncode(m.map((k, v) => MapEntry('$k', v))));
    state = state.copyWith(roleNames: m);
  }

  void setSpace(int? id) {
    final p = ref.read(prefsProvider);
    id == null ? p.remove('space') : p.setInt('space', id);
    state = state.copyWith(spaceId: id, clearSpace: id == null);
  }
}

final settingsProvider = NotifierProvider<SettingsController, Settings>(SettingsController.new);

final clientProvider = Provider<KnoxClient?>((ref) {
  final k = ref.watch(settingsProvider.select((s) => s.apiKey));
  return k.isEmpty ? null : KnoxClient(k);
});

class TickController extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final tickProvider = NotifierProvider<TickController, int>(TickController.new);

final spacesProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.watch(tickProvider);
  return await ref.watch(clientProvider)?.spaces() ?? [];
});

int? idOf(Map<String, dynamic> m) => switch (m['id']) { int i => i, String s => int.tryParse(s), _ => null };

final membersProvider = FutureProvider.family<List<Map<String, dynamic>>, int>((ref, id) async {
  ref.watch(tickProvider);
  final d = await ref.watch(clientProvider)!.space(id);
  final m = d['members'];
  return m is List ? m.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : [];
});

final activeSpaceProvider = Provider<Map<String, dynamic>?>((ref) {
  final id = ref.watch(settingsProvider.select((s) => s.spaceId));
  final list = ref.watch(spacesProvider).value ?? const [];
  for (final s in list) {
    if (idOf(s) == id) return s;
  }
  return null;
});
