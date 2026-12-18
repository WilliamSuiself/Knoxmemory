import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/contexts.dart';
import '../core/knox_client.dart';
import '../core/state.dart';
import '../pet/pet.dart';

Future<void> showNewContextDialog(BuildContext context, WidgetRef ref) async {
  final c = TextEditingController();
  var type = CtxType.family;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: const Text('New context'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, children: [
            for (final i in ctxInfos.values)
              ChoiceChip(avatar: Icon(i.icon, size: 16, color: i.color), label: Text(i.label), selected: type == i.type, onSelected: (_) => set(() => type = i.type)),
          ]),
          const SizedBox(height: 12),
          TextField(controller: c, autofocus: true, decoration: InputDecoration(hintText: ctxInfos[type]!.hint)),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Create'))],
      ),
    ),
  );
  final name = c.text.trim();
  if (ok != true || name.isEmpty || !context.mounted) return;
  try {
    final s = await ref.read(clientProvider)!.createSpace(name, newProjectId(type, name));
    final id = idOf(s);
    ref.invalidate(spacesProvider);
    if (id != null) ref.read(settingsProvider.notifier).setSpace(id);
    ref.read(petProvider.notifier).flash(PetMood.reminderSet, bubble: '"$name" is ready! Invite people from the Family tab.', seconds: 4);
  } on KnoxException catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
  }
}
