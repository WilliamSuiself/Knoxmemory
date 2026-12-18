import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/contexts.dart';
import '../core/knox_client.dart';
import '../core/state.dart';
import '../pet/pet.dart';
import 'new_context.dart';

class FamilyScreen extends ConsumerStatefulWidget {
  const FamilyScreen({super.key});
  @override
  ConsumerState<FamilyScreen> createState() => _FamilyScreenState();
}

class _FamilyScreenState extends ConsumerState<FamilyScreen> {
  void _toast(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<String?> _ask(String title, String hint, {String initial = ''}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true, decoration: InputDecoration(hintText: hint)),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _invite(int spaceId) async {
    final u = await _ask('Invite someone', 'Their Knox username');
    if (u == null || u.isEmpty || !mounted) return;
    final role = await showDialog<String>(
      context: context,
      builder: (d) => SimpleDialog(title: Text('Role for $u'), children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(d, 'writer'), child: const Text('Writer: can add memories (default)')),
        SimpleDialogOption(onPressed: () => Navigator.pop(d, 'reader'), child: const Text('Reader: can only read')),
        SimpleDialogOption(onPressed: () => Navigator.pop(d, 'admin'), child: const Text('Admin: can manage members and settle conflicts')),
      ]),
    );
    if (role == null) return;
    try {
      await ref.read(clientProvider)!.addMember(spaceId, u, role);
      ref.invalidate(membersProvider(spaceId));
      ref.read(petProvider.notifier).flash(PetMood.notified, bubble: '$u joined as $role! Woof!', seconds: 4);
    } on KnoxException catch (e) {
      _toast(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final spaces = ref.watch(spacesProvider);
    final active = ref.watch(settingsProvider.select((s) => s.spaceId));
    final name = ref.watch(settingsProvider.select((s) => s.name));
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(onPressed: () => showNewContextDialog(context, ref), icon: const Icon(Icons.add_home), label: const Text('New context')),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(spacesProvider),
        child: spaces.when(
          skipLoadingOnReload: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('$e'))]),
          data: (list) => ListView(padding: const EdgeInsets.only(bottom: 90), children: [
            ListTile(
              leading: const Icon(Icons.badge),
              title: const Text('You are'),
              subtitle: Text(name.isEmpty ? 'Tap to set your name' : name),
              trailing: const Icon(Icons.edit),
              onTap: () async {
                final n = await _ask('What should Bern call you?', 'Your name', initial: name);
                if (n != null && n.isNotEmpty) ref.read(settingsProvider.notifier).setName(n);
              },
            ),
            Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 4), child: Text('Contexts', style: Theme.of(context).textTheme.titleLarge)),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text('A context is a shared memory space: Family, a company, a project team. Bern only reads the active context plus your own private memory, so nothing leaks between them. Everything written to a context is tagged with who said it.'),
            ),
            if (list.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No contexts yet. Tap "New context".'))),
            RadioGroup<int?>(
              groupValue: active,
              onChanged: (v) => ref.read(settingsProvider.notifier).setSpace(v),
              child: Column(children: [
                RadioListTile<int?>(value: null, title: const Text('Private memory only'), subtitle: const Text('Personal facts: only you can see them'), secondary: const Icon(Icons.lock)),
                for (final s in list) _SpaceTile(space: s, onInvite: _invite),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _SpaceTile extends ConsumerWidget {
  const _SpaceTile({required this.space, required this.onInvite});
  final Map<String, dynamic> space;
  final void Function(int) onInvite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = idOf(space)!;
    final members = ref.watch(membersProvider(id));
    final isAdmin = space['role'] == 'admin';
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(children: [
        RadioListTile<int?>(
          value: id,
          title: Text('${space['name']}'),
          subtitle: Text('My role: ${space['role'] ?? '-'}'),
          secondary: Icon(infoOf(space).icon, color: infoOf(space).color),
        ),
        ListTile(
          dense: true,
          leading: const Icon(Icons.theater_comedy, size: 18),
          title: Text('Your name here: ${ref.watch(settingsProvider).roleNames[id] ?? '${ref.watch(settingsProvider).name} (default)'}'),
          trailing: const Icon(Icons.edit, size: 16),
          onTap: () async {
            final c = TextEditingController(text: ref.read(settingsProvider).roleNames[id] ?? '');
            final n = await showDialog<String>(
              context: context,
              builder: (d) => AlertDialog(
                title: Text('Your name in "${space['name']}"'),
                content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'e.g. Leo (PM). Empty = default name')),
                actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('OK'))],
              ),
            );
            if (n != null) ref.read(settingsProvider.notifier).setRoleName(id, n);
          },
        ),
        members.when(
          skipLoadingOnReload: true,
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => Text('$e'),
          data: (ms) => Wrap(spacing: 8, children: [
            for (final m in ms)
              InputChip(
                avatar: const Icon(Icons.person, size: 16),
                label: Text('${m['username'] ?? m['user_id']} · ${m['role']}'),
                onDeleted: isAdmin && m['user_id'] != space['owner_id']
                    ? () async {
                        await ref.read(clientProvider)!.removeMember(id, m['user_id'] as int);
                        ref.invalidate(membersProvider(id));
                      }
                    : null,
              ),
          ]),
        ),
        if (isAdmin) Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () => onInvite(id), icon: const Icon(Icons.person_add), label: const Text('Invite'))),
      ]),
    );
  }
}
