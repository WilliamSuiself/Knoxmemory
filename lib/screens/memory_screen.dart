import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:share_plus/share_plus.dart';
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
        length: 4,
        child: Column(children: [
          TabBar(tabs: [Tab(text: 'Memories'), Tab(text: 'Conflicts'), Tab(text: 'Reminders'), Tab(text: 'Brain')]),
          Expanded(child: TabBarView(children: [_SearchTab(), _ConflictTab(), _ReminderTab(), _BrainTab()])),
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
      if (!quiet) toast(e.message);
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

  Future<void> _belief(Map<String, dynamic> m) async {
    DateTime? asOf;
    Map<String, dynamic>? data;
    String? err;
    Future<void> load(StateSetter set) async {
      try {
        data = await ref.read(clientProvider)!.belief(m['id'], asOf: asOf);
        err = null;
      } on KnoxException catch (e) {
        err = e.message;
      }
      set(() {});
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        if (data == null && err == null) load(set);
        final chain = (data?['chain'] as List? ?? const []).whereType<Map>().toList();
        final believed = (data?['believed'] as List? ?? const []).whereType<Map>().map((e) => '${e['id']}').toSet();
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: .6,
          builder: (_, sc) => ListView(controller: sc, padding: const EdgeInsets.all(16), children: [
            Text('How Bern came to believe this', style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text('"${textOf(m)}"', style: const TextStyle(fontStyle: FontStyle.italic)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              ActionChip(
                avatar: const Icon(Icons.event, size: 16),
                label: Text(asOf == null ? 'Believed now' : 'As of ${DateFormat('MMM d, y').format(asOf!)}'),
                onPressed: () async {
                  final d = await showDatePicker(context: c, firstDate: DateTime(2024), lastDate: DateTime.now(), initialDate: asOf ?? DateTime.now());
                  if (d == null) return;
                  asOf = DateTime(d.year, d.month, d.day, 23, 59, 59);
                  data = null;
                  set(() {});
                },
              ),
              if (asOf != null) ActionChip(label: const Text('Now'), onPressed: () { asOf = null; data = null; set(() {}); }),
            ]),
            if (err != null) Padding(padding: const EdgeInsets.all(8), child: Text(err!)),
            if (data == null && err == null) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
            if (data != null && believed.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('Bern did not know this yet at that time.')),
            for (final v in chain)
              ListTile(
                dense: true,
                leading: Icon(believed.contains('${v['id']}') ? Icons.check_circle : Icons.history_toggle_off, color: believed.contains('${v['id']}') ? Colors.green : Colors.grey),
                title: Text('${v['content']}'),
                subtitle: Text('from ${'${v['valid_from']}'.split('T').first}${v['valid_to'] != null ? ' to ${'${v['valid_to']}'.split('T').first}' : ' · current'}'),
              ),
          ]),
        );
      }),
    );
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
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(tooltip: 'History', icon: const Icon(Icons.history), onPressed: () => _belief(m)),
                        IconButton(tooltip: 'Forget', icon: const Icon(Icons.delete_outline), onPressed: () => _forget(m)),
                      ]),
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
    final t = TextEditingController();
    var kind = 'at';
    final project = ref.read(activeSpaceProvider)?['project_id'] as String?;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('Ask Bern to remind you...'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'e.g. Call Mom')),
            const SizedBox(height: 12),
            Wrap(spacing: 8, children: [
              ChoiceChip(label: const Text('At a time'), selected: kind == 'at', onSelected: (_) => set(() => kind = 'at')),
              ChoiceChip(label: const Text('When I mention...'), selected: kind == 'topic', onSelected: (_) => set(() => kind = 'topic')),
              if (project != null) ChoiceChip(label: Text('In "${ref.read(activeSpaceProvider)?['name']}"'), selected: kind == 'project', onSelected: (_) => set(() => kind = 'project')),
            ]),
            if (kind == 'topic') TextField(controller: t, decoration: const InputDecoration(hintText: 'Topic words, e.g. budget deadline')),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(kind == 'at' ? 'Next' : 'Save'))],
        ),
      ),
    );
    final text = c.text.trim();
    if (ok != true || text.isEmpty || !mounted) return;
    DateTime? at;
    if (kind == 'at') {
      final date = await showDatePicker(context: context, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365)), initialDate: DateTime.now());
      if (date == null || !mounted) return;
      final time = await showTimePicker(context: context, initialTime: TimeOfDay.now());
      if (time == null) return;
      at = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    } else if (kind == 'topic' && t.text.trim().isEmpty) {
      return;
    }
    try {
      await ref.read(clientProvider)!.addReminder(text, at: at, topic: kind == 'topic' ? t.text.trim() : null, project: kind == 'project' ? project : null);
      final when = switch (kind) { 'at' => 'on ${DateFormat('MMM d, HH:mm').format(at!)}', 'topic' => 'when you mention "${t.text.trim()}"', _ => 'next time you are in this context' };
      ref.read(petProvider.notifier).flash(PetMood.reminderSet, bubble: 'Noted! I will nudge you $when.', seconds: 4);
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
                subtitle: Text(switch (r['kind']) { 'topic' => 'when you mention "${r['ref']}"', 'project' => 'when you work in ${r['ref']}', _ => r['due_at'] != null ? DateFormat('MMM d, HH:mm').format(DateTime.parse('${r['due_at']}').toLocal()) : '${r['status'] ?? ''}' }),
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

class _BrainTab extends ConsumerStatefulWidget {
  const _BrainTab();
  @override
  ConsumerState<_BrainTab> createState() => _BrainTabState();
}

const _demo = [
  'My name is Leo and I live in Zurich with my wife Anna and our daughter Mia.',
  'Anna is allergic to peanuts.',
  'Mia loves strawberry ice cream and her birthday is on June 12.',
  'Our dog Bern is a Bernese mountain dog who loves hiking.',
  'The family goes hiking on the first Sunday of every month.',
  'Leo prefers coffee with oat milk, no sugar.',
  'The garden gate code is 4821.',
  'Grandpa plays chess in the park every Sunday morning.',
];

class _BrainTabState extends ConsumerState<_BrainTab> with _Toast, AutomaticKeepAliveClientMixin {
  Future<Map<String, dynamic>>? _f;
  bool _busy = false;
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() => setState(() => _f = ref.read(clientProvider)?.home() ?? Future.value({}));

  Future<void> _export() async {
    try {
      final data = await ref.read(clientProvider)!.exportJsonl();
      await Clipboard.setData(ClipboardData(text: data));
      toast('Copied ${data.trim().split('\n').length - 2} memories to the clipboard');
      await SharePlus.instance.share(ShareParams(text: data, subject: 'Bern memory export'));
    } on KnoxException catch (e) {
      toast(e.message);
    }
  }

  Future<void> _import() async {
    final c = TextEditingController();
    final txt = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Import memories'),
        content: TextField(controller: c, maxLines: 8, decoration: const InputDecoration(hintText: 'Paste a Bern export (JSON Lines)')),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('Import'))],
      ),
    );
    if (txt == null || txt.trim().isEmpty) return;
    try {
      final r = await ref.read(clientProvider)!.importJsonl(txt.trim());
      toast('Imported: ${r['added'] ?? 0} added, ${r['superseded'] ?? 0} updated, ${r['unchanged'] ?? 0} already known');
      _reload();
    } on KnoxException catch (e) {
      toast(e.message);
    }
  }

  Future<void> _seed() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Load demo memories?'),
        content: Text('Adds ${_demo.length} sample family facts to your private memory. Already-known facts are skipped.'),
        actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Load'))],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      for (final f in _demo) {
        await ref.read(clientProvider)!.remember(f);
      }
      ref.read(petProvider.notifier).flash(PetMood.noting, bubble: 'Woof! I learned ${_demo.length} things about your family.', seconds: 3);
      _reload();
    } on KnoxException catch (e) {
      toast(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _stat(String label, Object? v, IconData i) => Expanded(
        child: Card(child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Column(children: [Icon(i, color: Colors.brown), const SizedBox(height: 4), Text('$v', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)), Text(label, style: const TextStyle(fontSize: 11))]))),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen(tickProvider, (_, __) => _reload());
    return FutureBuilder(
      future: _f,
      builder: (_, snap) {
        if (snap.connectionState != ConnectionState.done && !snap.hasData) return const Center(child: CircularProgressIndicator());
        if (snap.hasError && !snap.hasData) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('${snap.error}')));
        final d = snap.data ?? {};
        final ov = (d['overview'] as Map?) ?? {};
        final tiers = (ov['tiers'] as Map?) ?? {};
        final cats = (d['categories'] as Map?) ?? {};
        final graph = (d['graph'] as Map?) ?? {};
        final act = (d['activity'] as List? ?? const []).whereType<Map>().toList().reversed.toList();
        final maxA = act.fold<int>(1, (m, e) => ((e['learned'] ?? 0) as int) + ((e['turns'] ?? 0) as int) > m ? ((e['learned'] ?? 0) as int) + ((e['turns'] ?? 0) as int) : m);
        return ListView(padding: const EdgeInsets.all(12), children: [
          Text("Bern's brain", style: Theme.of(context).textTheme.titleLarge),
          Row(children: [
            _stat('long-term', (ov['long_term'] as Map?)?['memories'] ?? 0, Icons.psychology),
            _stat('conversation', (ov['session'] as Map?)?['memories'] ?? 0, Icons.forum_outlined),
            _stat('entities', graph['total_entities'] ?? 0, Icons.hub_outlined),
            _stat('links', graph['total_relationships'] ?? 0, Icons.share_outlined),
          ]),
          const SizedBox(height: 8),
          const Text('Memory tiers (hotter = easier to recall)', style: TextStyle(fontWeight: FontWeight.bold)),
          Wrap(spacing: 8, children: [for (final t in const ['active', 'hot', 'warm', 'cold', 'frozen']) Chip(label: Text('$t ${(tiers[t] as Map?)?['memories'] ?? 0}'))]),
          const SizedBox(height: 8),
          const Text('What Bern knows about', style: TextStyle(fontWeight: FontWeight.bold)),
          Wrap(spacing: 8, children: [for (final e in cats.entries) Chip(label: Text('${e.key} ${e.value}'))]),
          if (act.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Last 30 days', style: TextStyle(fontWeight: FontWeight.bold)),
            SizedBox(
              height: 60,
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (final e in act)
                  Expanded(child: Container(margin: const EdgeInsets.symmetric(horizontal: 1), height: 4 + 56 * ((((e['learned'] ?? 0) as int) + ((e['turns'] ?? 0) as int)) / maxA), color: Colors.amber.shade700)),
              ]),
            ),
          ],
          const Divider(height: 32),
          if (_busy) const LinearProgressIndicator(),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonalIcon(onPressed: _busy ? null : _seed, icon: const Icon(Icons.auto_awesome), label: const Text('Load demo data')),
            OutlinedButton.icon(onPressed: _export, icon: const Icon(Icons.upload), label: const Text('Export')),
            OutlinedButton.icon(onPressed: _import, icon: const Icon(Icons.download), label: const Text('Import')),
            IconButton(onPressed: _reload, icon: const Icon(Icons.refresh)),
          ]),
        ]);
      },
    );
  }
}
