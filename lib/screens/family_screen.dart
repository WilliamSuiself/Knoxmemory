import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/knox_client.dart';
import '../core/state.dart';
import '../pet/pet.dart';

class FamilyScreen extends ConsumerStatefulWidget {
  const FamilyScreen({super.key});
  @override
  ConsumerState<FamilyScreen> createState() => _FamilyScreenState();
}

class _FamilyScreenState extends ConsumerState<FamilyScreen> {
  void _toast(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<String?> _ask(String title, String hint) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true, decoration: InputDecoration(hintText: hint)),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _create() async {
    final name = await _ask('Create a family space', 'e.g. Our Home');
    if (name == null || name.isEmpty) return;
    try {
      final s = await ref.read(clientProvider)!.createSpace(name);
      final id = idOf(s);
      if (id != null) ref.read(settingsProvider.notifier).setSpace(id);
      ref.invalidate(spacesProvider);
      ref.read(petProvider.notifier).flash(PetMood.reminderSet, bubble: '"$name" is ready! Invite your family.', seconds: 4);
    } on KnoxException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _invite(int spaceId) async {
    final u = await _ask('Invite family', 'Their Knox username');
    if (u == null || u.isEmpty) return;
    try {
      await ref.read(clientProvider)!.addMember(spaceId, u, 'writer');
      ref.invalidate(_membersProvider(spaceId));
      ref.read(petProvider.notifier).flash(PetMood.notified, bubble: '$u joined! Woof!', seconds: 4);
    } on KnoxException catch (e) {
      _toast(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final spaces = ref.watch(spacesProvider);
    final active = ref.watch(settingsProvider.select((s) => s.spaceId));
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(onPressed: _create, icon: const Icon(Icons.add_home), label: const Text('New family')),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(spacesProvider),
        child: spaces.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('$e'))]),
          data: (list) => ListView(padding: const EdgeInsets.only(bottom: 90), children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Family shared spaces', style: Theme.of(context).textTheme.titleLarge),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text('Each family member signs in with their own Knox account. Once in the same space, Bern reads the same memory on every device.'),
            ),
            if (list.isEmpty) const Padding(padding: EdgeInsets.all(40), child: Center(child: Text('No spaces yet. Tap the button below to create one'))),
            RadioGroup<int?>(
              groupValue: active,
              onChanged: (v) => ref.read(settingsProvider.notifier).setSpace(v),
              child: Column(children: [
                RadioListTile<int?>(value: null, title: const Text('Use only my private memory'), secondary: const Icon(Icons.lock)),
                for (final s in list) _SpaceTile(space: s, onInvite: _invite),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

final _membersProvider = FutureProvider.family<List<Map<String, dynamic>>, int>((ref, id) async {
  final d = await ref.watch(clientProvider)!.space(id);
  final m = d['members'];
  return m is List ? m.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : [];
});

class _SpaceTile extends ConsumerWidget {
  const _SpaceTile({required this.space, required this.onInvite});
  final Map<String, dynamic> space;
  final void Function(int) onInvite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = idOf(space)!;
    final members = ref.watch(_membersProvider(id));
    final isAdmin = space['role'] == 'admin' || space['owner_id'] != null && space['role'] == null;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(children: [
        RadioListTile<int?>(
          value: id,
          title: Text('${space['name']}'),
          subtitle: Text('My role: ${space['role'] ?? '-'}'),
          secondary: const Icon(Icons.groups),
        ),
        members.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => Text('$e'),
          data: (ms) => Wrap(spacing: 8, children: [for (final m in ms) Chip(avatar: const Icon(Icons.person, size: 16), label: Text('${m['username'] ?? m['user_id']} · ${m['role']}'))]),
        ),
        if (isAdmin) Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () => onInvite(id), icon: const Icon(Icons.person_add), label: const Text('Invite family'))),
      ]),
    );
  }
}
