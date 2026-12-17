import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/knox_client.dart';
import '../core/state.dart';
import '../pet/pet.dart';

String textOf(Map<String, dynamic> m) => '${m['content'] ?? m['text'] ?? m['fact'] ?? m['summary'] ?? ''}';

class MemoryScreen extends StatelessWidget {
  const MemoryScreen({super.key});
  @override
  Widget build(BuildContext context) => const DefaultTabController(
        length: 3,
        child: Column(children: [
          TabBar(tabs: [Tab(text: 'Search'), Tab(text: 'Conflicts'), Tab(text: 'Reminders')]),
          Expanded(child: TabBarView(children: [_SearchTab(), _ConflictTab(), _ReminderTab()])),
        ]),
      );
}

mixin _Toast<T extends StatefulWidget> on State<T> {
  void toast(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
}

class _SearchTab extends ConsumerStatefulWidget {
  const _SearchTab();
  @override
  ConsumerState<_SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends ConsumerState<_SearchTab> with _Toast, AutomaticKeepAliveClientMixin {
  final _c = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  bool _loading = false;

  @override
  bool get wantKeepAlive => true;

  Future<void> _search() async {
    final client = ref.read(clientProvider);
    if (client == null || _c.text.trim().isEmpty) return;
    final pet = ref.read(petProvider.notifier);
    setState(() => _loading = true);
    pet.hold(PetMood.reading, 'Digging through memories...');
    try {
      final r = await client.search(_c.text.trim());
      setState(() => _items = r);
      pet.flash(PetMood.standing, bubble: r.isEmpty ? 'Woof, I found nothing related.' : 'Found ${r.length}!', seconds: 1);
    } on KnoxException catch (e) {
      toast(e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _forget(Map<String, dynamic> m) async {
    final id = m['memory_id'] ?? m['id'];
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Make Bern forget this?'),
        content: Text('"${textOf(m)}"\nIt will be erased everywhere, including old versions, leaving an audit tombstone.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Forget'))],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(clientProvider)!.forget(id);
      setState(() => _items.remove(m));
      ref.read(petProvider.notifier).flash(PetMood.noting, bubble: 'Okay, it is forgotten.', seconds: 2);
    } on KnoxException catch (e) {
      toast(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          controller: _c,
          onSubmitted: (_) => _search(),
          decoration: InputDecoration(
            filled: true,
            fillColor: Colors.white,
            hintText: 'Search the whole family\'s memory...',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward), onPressed: _search),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
          ),
        ),
      ),
      if (_loading) const LinearProgressIndicator(),
      Expanded(
        child: _items.isEmpty
            ? const Center(child: Text('Type a keyword and see what Bern remembers'))
            : ListView.builder(
                itemCount: _items.length,
                itemBuilder: (_, i) {
                  final m = _items[i];
                  final shared = m['space'] != null || m['space_id'] != null;
                  return Card(
                    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: ListTile(
                      leading: Icon(shared ? Icons.groups : Icons.lock_outline),
                      title: Text(textOf(m)),
                      subtitle: Text([if (m['space'] != null) '${m['space']}', if (m['category'] != null) '${m['category']}', if (m['valid_from'] != null) '${m['valid_from']}'.split('T').first].join(' · ')),
                      trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _forget(m)),
                    ),
                  );
                },
              ),
      ),
    ]);
  }
}

class _ConflictTab extends ConsumerStatefulWidget {
  const _ConflictTab();
  @override
  ConsumerState<_ConflictTab> createState() => _ConflictTabState();
}

class _ConflictTabState extends ConsumerState<_ConflictTab> with _Toast, AutomaticKeepAliveClientMixin {
  Future<List<Map<String, dynamic>>>? _f;
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() => setState(() => _f = ref.read(clientProvider)?.conflicts() ?? Future.value([]));

  Future<void> _resolve(Map<String, dynamic> c, String how) async {
    try {
      await ref.read(clientProvider)!.resolveConflict(c['id'], how);
      ref.read(petProvider.notifier).flash(PetMood.checking, bubble: 'Done, updated as you decided.', seconds: 2);
      _reload();
    } on KnoxException catch (e) {
      toast(e.message);
    }
  }

  String _side(Map<String, dynamic> c, List<String> keys) {
    for (final k in keys) {
      final v = c[k];
      if (v is Map) return textOf(Map<String, dynamic>.from(v));
      if (v is String) return v;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RefreshIndicator(
      onRefresh: () async => _reload(),
      child: FutureBuilder(
        future: _f,
        builder: (_, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) return ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('${snap.error}'))]);
          final items = snap.data ?? [];
          if (items.isEmpty) return ListView(children: const [SizedBox(height: 120), Center(child: Text('No contradicting memories 🎉'))]);
          return ListView(
            children: [
              for (final c in items)
                Card(
                  margin: const EdgeInsets.all(12),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('These two statements seem to disagree:', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      Text('Old: ${_side(c, const ['older', 'old', 'a', 'existing', 'older_content'])}'),
                      Text('New: ${_side(c, const ['newer', 'new', 'b', 'incoming', 'newer_content'])}'),
                      const SizedBox(height: 8),
                      Row(children: [
                        FilledButton(onPressed: () => _resolve(c, 'supersede'), child: const Text('Newer wins')),
                        const SizedBox(width: 8),
                        OutlinedButton(onPressed: () => _resolve(c, 'keep_both'), child: const Text('Keep both')),
                      ]),
                    ]),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ReminderTab extends ConsumerStatefulWidget {
  const _ReminderTab();
  @override
  ConsumerState<_ReminderTab> createState() => _ReminderTabState();
}

class _ReminderTabState extends ConsumerState<_ReminderTab> with _Toast, AutomaticKeepAliveClientMixin {
  Future<List<Map<String, dynamic>>>? _f;
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() => setState(() => _f = ref.read(clientProvider)?.reminders() ?? Future.value([]));

  Future<void> _add() async {
    final c = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Ask Bern to remind you...'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'e.g. Call Mom')),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('Next'))],
      ),
    );
    if (text == null || text.trim().isEmpty || !mounted) return;
    final date = await showDatePicker(context: context, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365)), initialDate: DateTime.now());
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.now());
    if (time == null) return;
    final at = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    try {
      await ref.read(clientProvider)!.addReminder(text.trim(), at);
      ref.read(petProvider.notifier).flash(PetMood.reminderSet, bubble: 'Noted! I will nudge you on ${DateFormat('MMM d, HH:mm').format(at)}.', seconds: 4);
      _reload();
    } on KnoxException catch (e) {
      toast(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.alarm_add), label: const Text('New reminder')),
      body: FutureBuilder(
        future: _f,
        builder: (_, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('${snap.error}')));
          final items = snap.data ?? [];
          if (items.isEmpty) return const Center(child: Text('No reminders yet'));
          return ListView(children: [
            for (final r in items)
              ListTile(
                leading: const Icon(Icons.alarm),
                title: Text(textOf(r)),
                subtitle: Text('${r['status'] ?? ''} ${r['due_at'] ?? ''}'),
                trailing: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () async {
                    await ref.read(clientProvider)!.cancelReminder(r['id']);
                    _reload();
                  },
                ),
              ),
          ]);
        },
      ),
    );
  }
}
