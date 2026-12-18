import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:share_plus/share_plus.dart';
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

  Future<void> _invite(Map<String, dynamic> space) async {
    final id = idOf(space)!;
    final name = '${space['name']}';
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.share), title: const Text('Share invite card'), subtitle: const Text('Send instructions so they can request to join'), onTap: () => Navigator.pop(c, 'share')),
          ListTile(leading: const Icon(Icons.person_add), title: const Text('Add a member'), subtitle: const Text('Paste their join request or Knox ID'), onTap: () => Navigator.pop(c, 'add')),
        ]),
      ),
    );
    if (choice == 'share') {
      SharePlus.instance.share(ShareParams(text: 'You are invited to my Bern context "$name"!\n\n'
          '1. Install Bern (Android / web) and enter your Knox API key.\n'
          '2. Open the Family tab and tap "My join request".\n'
          '3. Send the request back to me.\n\n'
          'Once I add you, Bern will share the "$name" memory with you on every device.'));
    } else if (choice == 'add') {
      _addMember(id, name);
    }
  }

  Future<void> _addMember(int spaceId, String name) async {
    final c = TextEditingController();
    var role = 'writer';
    final input = await showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text('Add member to "$name"'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'Knox ID, username, or pasted join request')),
            const SizedBox(height: 12),
            Wrap(spacing: 8, children: [
              for (final r in const ['writer', 'reader', 'admin'])
                ChoiceChip(label: Text(r), selected: role == r, onSelected: (_) => set(() => role = r)),
            ]),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('Add'))],
        ),
      ),
    );
    if (input == null || input.trim().isEmpty) return;
    final idMatch = RegExp(r'\b\d{2,}\b').firstMatch(input);
    final username = idMatch == null ? RegExp(r'@?([\w.\-]{2,})').firstMatch(input)?.group(1) : null;
    try {
      await ref.read(clientProvider)!.addMember(spaceId, userId: idMatch == null ? null : int.parse(idMatch.group(0)!), username: idMatch == null ? username : null, role: role);
      ref.invalidate(membersProvider(spaceId));
      ref.read(petProvider.notifier).flash(PetMood.notified, bubble: '${username ?? 'User #${idMatch!.group(0)}'} joined as $role! Woof!', seconds: 4);
    } on KnoxException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _joinRequest() async {
    final client = ref.read(clientProvider);
    if (client == null) return;
    try {
      final uid = await client.myUserId();
      final name = ref.read(settingsProvider).name;
      final msg = 'Join request for Bern: my Knox ID is $uid${name.isEmpty ? '' : ' (name: $name)'}. Please invite me to your shared context.';
      await showDialog(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('My join request'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Send this to the context owner (e.g. via WeChat):'),
            const SizedBox(height: 8),
            Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: const Color(0xFFFFF3D6), borderRadius: BorderRadius.circular(8)), child: SelectableText(msg)),
          ]),
          actions: [
            TextButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: msg)), icon: const Icon(Icons.copy), label: const Text('Copy')),
            FilledButton.icon(onPressed: () => SharePlus.instance.share(ShareParams(text: msg)), icon: const Icon(Icons.share), label: const Text('Share')),
          ],
        ),
      );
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
            ListTile(
              leading: const Icon(Icons.vpn_key_outlined),
              title: const Text('My join request'),
              subtitle: const Text('Someone invited you? Send them your Knox ID'),
              trailing: const Icon(Icons.share),
              onTap: _joinRequest,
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
  final void Function(Map<String, dynamic>) onInvite;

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
        if (isAdmin) Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () => onInvite(space), icon: const Icon(Icons.person_add), label: const Text('Invite'))),
      ]),
    );
  }
}
