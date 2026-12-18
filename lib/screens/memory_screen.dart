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
          TabBar(tabs: [Tab(text: 'Memories'), Tab(text: 'Conflicts'), Tab(text: 'Reminders')]),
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
  Map<int, String> _authors = {};
  int? _scope;
  bool _scopeInit = false;
  bool _loading = false;

  @override
  bool get wantKeepAlive => true;

  Future<void> _load({bool quiet = false}) async {
    final client = ref.read(clientProvider);
    if (client == null) return;
    if (!quiet) setState(() => _loading = true);
    try {
      final r = await client.memories(spaceId: _scope);
      var authors = <int, String>{};
      if (_scope != null) {
        final d = await client.space(_scope!);
        for (final m in (d['members'] as List? ?? const [])) {
          if (m is Map && m['user_id'] is int) authors[m['user_id'] as int] = '${m['username']}';
        }
      }
      if (mounted) setState(() {
        _items = r;
        _authors = authors;
      });
    } on KnoxException catch (e) {
      toast(e.message);
    } finally {
      if (mounted && !quiet) setState(() => _loading = false);
    }
  }

  Future<void> _forget(Map<String, dynamic> m) async {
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
      await ref.read(clientProvider)!.forget(m['id'], spaceId: _scope);
      setState(() => _items.remove(m));
      ref.read(petProvider.notifier).flash(PetMood.noting, bubble: 'Okay, it is forgotten.', seconds: 2);
    } on KnoxException catch (e) {
      toast(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen(tickProvider, (_, __) {
      if (_scopeInit) _load(quiet: true);
    });
    final spaces = ref.watch(spacesProvider).value ?? const [];
    if (!_scopeInit) {
      _scopeInit = true;
      _scope = ref.read(settingsProvider).spaceId;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
    final q = _c.text.trim().toLowerCase();
    final shown = q.isEmpty ? _items : _items.where((m) => textOf(m).toLowerCase().contains(q)).toList();
    return Column(children: [
      SizedBox(
        height: 52,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          Padding(padding: const EdgeInsets.only(right: 8, top: 8), child: ChoiceChip(avatar: const Icon(Icons.lock, size: 16), label: const Text('Private'), selected: _scope == null, onSelected: (_) {
            _scope = null;
            _load();
          })),
          for (final sp in spaces)
            Padding(padding: const EdgeInsets.only(right: 8, top: 8), child: ChoiceChip(avatar: const Icon(Icons.groups, size: 16), label: Text('${sp['name']}'), selected: _scope == idOf(sp), onSelected: (_) {
              _scope = idOf(sp);
              _load();
            })),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: TextField(
          controller: _c,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            filled: true,
            fillColor: Colors.white,
            hintText: 'Filter memories...',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
          ),
        ),
      ),
      if (_loading) const LinearProgressIndicator(),
      Expanded(
        child: shown.isEmpty
            ? const Center(child: Text('Nothing remembered here yet'))
            : ListView.builder(
                itemCount: shown.length,
                itemBuilder: (_, i) {
                  final m = shown[i];
                  final author = _authors[m['author_id']];
                  return Card(
                    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: ListTile(
                      leading: Icon(_scope == null ? Icons.lock_outline : Icons.groups),
                      title: Text(textOf(m)),
                      subtitle: Text([if (author != null) 'by $author', if (m['category'] != null) '${m['category']}', if (m['valid_from'] != null) '${m['valid_from']}'.split('T').first].join(' · ')),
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  Future<List<Map<String, dynamic>>> _fetch() async {
    final client = ref.read(clientProvider);
    if (client == null) return [];
    final spaces = await ref.read(spacesProvider.future);
    final out = <Map<String, dynamic>>[];
    for (final c in await client.conflicts()) {
      out.add({...c, '_scope': 'Private', '_space': null});
    }
    for (final sp in spaces) {
      for (final c in await client.conflicts(spaceId: idOf(sp))) {
        out.add({...c, '_scope': '${sp['name']}', '_space': idOf(sp), '_admin': sp['role'] == 'admin'});
      }
    }
    return out;
  }

  void _reload() => setState(() => _f = _fetch());

  Future<void> _resolve(Map<String, dynamic> c, String how) async {
    try {
      await ref.read(clientProvider)!.resolveConflict(c['id'], how, spaceId: c['_space'] as int?);
      ref.read(petProvider.notifier).flash(PetMood.checking, bubble: 'Done, updated as you decided.', seconds: 2);
      _reload();
    } on KnoxException catch (e) {
      toast(e.message);
    }
  }

  Map<String, dynamic> _side(Map<String, dynamic> c, String k) => c[k] is Map ? Map<String, dynamic>.from(c[k]) : {};

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen(tickProvider, (_, __) => _reload());
    return RefreshIndicator(
      onRefresh: () async => _reload(),
      child: FutureBuilder(
        future: _f,
        builder: (_, snap) {
          if (snap.connectionState != ConnectionState.done && !snap.hasData) return const Center(child: CircularProgressIndicator());
          if (snap.hasError && !snap.hasData) return ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('${snap.error}'))]);
          final items = snap.data ?? [];
          if (items.isEmpty) return ListView(children: const [SizedBox(height: 120), Center(child: Text('No contradicting memories 🎉'))]);
          return ListView(children: [
            for (final c in items)
              Card(
                margin: const EdgeInsets.all(12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${c['_scope']}: these two statements seem to disagree', style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text('Earlier: ${textOf(_side(c, 'older'))}'),
                    Text('Later:   ${textOf(_side(c, 'newer'))}'),
                    const SizedBox(height: 8),
                    if (c['_space'] != null && c['_admin'] != true)
                      const Text('Only a space admin can settle this.', style: TextStyle(fontStyle: FontStyle.italic))
                    else
                      Wrap(spacing: 8, children: [
                        FilledButton(onPressed: () => _resolve(c, 'supersede'), child: const Text('Later one wins')),
                        OutlinedButton(onPressed: () => _resolve(c, 'keep_both'), child: const Text('Keep both')),
                      ]),
                  ]),
                ),
              ),
          ]);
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
    ref.listen(tickProvider, (_, __) => _reload());
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.alarm_add), label: const Text('New reminder')),
      body: FutureBuilder(
        future: _f,
        builder: (_, snap) {
          if (snap.connectionState != ConnectionState.done && !snap.hasData) return const Center(child: CircularProgressIndicator());
          if (snap.hasError && !snap.hasData) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('${snap.error}')));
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
