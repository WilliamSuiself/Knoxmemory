import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'knox_client.dart';

const _envKey = String.fromEnvironment('KNOX_API_KEY');

final prefsProvider = Provider<SharedPreferences>((_) => throw UnimplementedError());

class Settings {
  const Settings({this.apiKey = '', this.spaceId, this.sessionId = '', this.name = ''});
  final String apiKey;
  final int? spaceId;
  final String sessionId;
  final String name;
  Settings copyWith({String? apiKey, int? spaceId, bool clearSpace = false, String? name}) => Settings(
      apiKey: apiKey ?? this.apiKey, spaceId: clearSpace ? null : (spaceId ?? this.spaceId), sessionId: sessionId, name: name ?? this.name);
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
    return Settings(apiKey: p.getString('key') ?? _envKey, spaceId: p.getInt('space'), sessionId: sid, name: p.getString('name') ?? '');
  }

  void setKey(String k) {
    ref.read(prefsProvider).setString('key', k.trim());
    state = state.copyWith(apiKey: k.trim());
  }

  void setName(String n) {
    ref.read(prefsProvider).setString('name', n.trim());
    state = state.copyWith(name: n.trim());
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

final spacesProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async => await ref.watch(clientProvider)?.spaces() ?? []);

int? idOf(Map<String, dynamic> m) => switch (m['id']) { int i => i, String s => int.tryParse(s), _ => null };

final membersProvider = FutureProvider.family<List<Map<String, dynamic>>, int>((ref, id) async {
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
