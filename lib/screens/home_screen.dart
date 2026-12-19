import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/contexts.dart';
import '../core/knox_client.dart';
import '../core/state.dart';
import '../pet/pet.dart';
import 'new_context.dart';

class Msg {
  Msg(this.mine, this.text, {this.reply, this.learn = false});
  final bool mine;
  final String text;
  final ChatReply? reply;
  final bool learn;
  String? rating;
}

const _modes = {
  'read_only': ('Clean', Icons.cleaning_services_outlined, 'Bern recalls but keeps nothing of this chat'),
  'on': ('Learn', Icons.school_outlined, 'Bern recalls and remembers this chat; 👍/👎 teach it what helps'),
  'off': ('Temporary', Icons.visibility_off_outlined, 'Nothing recalled, nothing kept'),
};

String _persona(String name, String? context, String tone) => 'You are Bern, a Bernese mountain dog butler in a tuxedo, the shared memory pet of a family and its teams. '
    'Be concise, with an occasional woof. $tone Answer only from memory; if you do not remember, say so honestly and never make things up. '
    'The person talking to you right now is ${name.isEmpty ? 'the user' : name}. "I", "me" and "my" always refer to ${name.isEmpty ? 'the user' : name}. '
    '${context == null ? '' : 'The current context is "$context"; only use shared memories of this context. '}'
    'Memories written like "Anna said: ..." are statements by that person. Never attribute them to the person talking to you unless the name matches. '
    'When an answer comes from a statement by someone else, say who said it. If different people say different things about the same topic, '
    'report each version with the speaker name instead of merging them. Always reply in English.';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _c = TextEditingController();
  final _scroll = ScrollController();
  final _chats = <int, List<Msg>>{};
  List<Msg> get _msgs => _chats.putIfAbsent(ref.read(settingsProvider).spaceId ?? -1, () => []);
  bool _teach = false;
  bool _toPrivate = false;
  bool _askedName = false;
  bool _busy = false;
  String _mode = 'read_only';
  DateTime? _asOf;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _askName());
  }

  Future<void> _askName() async {
    if (_askedName || ref.read(settingsProvider).name.isNotEmpty || !mounted) return;
    _askedName = true;
    final c = TextEditingController();
    final n = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (d) => AlertDialog(
        title: const Text('What should Bern call you?'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'Your name, e.g. Leo')),
        actions: [FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('OK'))],
      ),
    );
    if (n != null && n.isNotEmpty) ref.read(settingsProvider.notifier).setName(n);
  }

  void _toast(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _send() async {
    final text = _c.text.trim();
    final client = ref.read(clientProvider);
    if (text.isEmpty || client == null || _busy) return;
    final pet = ref.read(petProvider.notifier);
    final s = ref.read(settingsProvider);
    final ctx = ref.read(activeSpaceProvider);
    final msgs = _msgs;
    _c.clear();
    setState(() {
      msgs.add(Msg(true, text));
      _busy = true;
    });
    try {
      if (_teach) {
        pet.hold(PetMood.noting, 'Writing it down...');
        final shared = !_toPrivate && s.spaceId != null;
        final who = s.roleName.isEmpty ? 'Someone' : s.roleName;
        final r = await client.remember(shared ? '$who said: $text' : text, spaceId: shared ? s.spaceId : null);
        final action = r['action'] ?? r['write_action'];
        final where = shared ? '"${ref.read(activeSpaceProvider)?['name'] ?? 'shared space'}"' : 'my private memory';
        final contested = r['contested'];
        setState(() => msgs.add(Msg(false, 'Got it (saved to $where${action != null ? ' · $action' : ''}).${contested is List && contested.isNotEmpty ? '\nThis differs from what another member said. I put both in Memory > Conflicts so the admin can decide.' : ''}')));
        pet.flash(PetMood.checking, bubble: 'Woof! Saved to $where.', seconds: 2);
      } else {
        pet.hold(PetMood.thinking, 'Let me think...');
        final history = msgs.where((m) => m.text.isNotEmpty).toList().reversed.take(8).toList().reversed;
        final r = await client.chat([
          {'role': 'system', 'content': _persona(s.roleName, ctx?['name'] as String?, infoOf(ctx).tone)},
          for (final m in history) {'role': m.mine ? 'user' : 'assistant', 'content': m.text},
        ], sessionId: '${s.sessionId}-${s.spaceId ?? 'private'}', projectId: ctx?['project_id'] as String?, memory: _mode, asOf: _asOf);
        setState(() => msgs.add(Msg(false, r.text, reply: r, learn: _mode == 'on')));
        pet.flash(r.injected.isNotEmpty ? PetMood.reading : PetMood.standing, bubble: r.text, seconds: 2);
      }
    } on KnoxException catch (e) {
      pet.say('Whimper... something went wrong: ${e.message}');
      _toast(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      });
    }
  }

  void _switchTo(int? id) {
    ref.read(settingsProvider.notifier).setSpace(id);
    setState(() => _teach = false);
    final st = ref.read(settingsProvider);
    final info = infoOf(ref.read(activeSpaceProvider));
    ref.read(petProvider.notifier).flash(PetMood.notified, bubble: info.greeting.replaceAll('{name}', st.roleName.isEmpty ? 'friend' : st.roleName), seconds: 3);
  }

  Future<void> _editRole() async {
    final st = ref.read(settingsProvider);
    final id = st.spaceId;
    if (id == null) return;
    final c = TextEditingController(text: st.roleNames[id] ?? '');
    final n = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Your name in "${ref.read(activeSpaceProvider)?['name']}"'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'e.g. Leo (PM). Empty = default name')),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('OK'))],
      ),
    );
    if (n != null) ref.read(settingsProvider.notifier).setRoleName(id, n);
  }

  Future<void> _saveNote(Msg m) async {
    final st = ref.read(settingsProvider);
    final client = ref.read(clientProvider);
    if (client == null || st.spaceId == null) return;
    final who = st.roleName.isEmpty ? 'Someone' : st.roleName;
    try {
      ref.read(petProvider.notifier).hold(PetMood.noting, 'Pinning that note...');
      await client.remember('$who saved this note: ${m.text}', spaceId: st.spaceId);
      ref.read(petProvider.notifier).flash(PetMood.checking, bubble: 'Saved to "${ref.read(activeSpaceProvider)?['name']}".', seconds: 2);
    } on KnoxException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _rate(Msg m, String signal) async {
    final client = ref.read(clientProvider);
    if (client == null || m.reply?.callId == null || m.rating != null) return;
    try {
      await client.outcome(m.reply!.callId!, signal);
      setState(() => m.rating = signal);
      ref.read(petProvider.notifier).flash(signal == 'thumbs_up' ? PetMood.checking : PetMood.noting,
          bubble: signal == 'thumbs_up' ? 'Woof! I will remember that helped.' : 'Sorry! I will trust that memory less.', seconds: 2);
    } on KnoxException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _pickAsOf() async {
    final d = await showDatePicker(context: context, firstDate: DateTime(2024), lastDate: DateTime.now(), initialDate: _asOf ?? DateTime.now(), helpText: 'Ask Bern as of this day');
    if (d != null) setState(() => _asOf = d);
  }

  Future<void> _why(ChatReply r) async {
    final client = ref.read(clientProvider);
    if (client == null || r.callId == null) return;
    ref.read(petProvider.notifier).hold(PetMood.checking, 'Let me check which memories I used...');
    try {
      final e = await client.explain(r.callId!);
      if (!mounted) return;
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: .6,
          builder: (_, sc) => ListView(controller: sc, padding: const EdgeInsets.all(16), children: [
            Text('Why this answer', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            SelectableText(_pretty(e)),
          ]),
        ),
      );
    } on KnoxException catch (e) {
      _toast(e.message);
    } finally {
      ref.read(petProvider.notifier).say('Anything else you want to ask?');
    }
  }

  String _pretty(dynamic v, [int d = 0]) {
    final pad = '  ' * d;
    if (v is Map) return v.entries.map((e) => '$pad${e.key}: ${e.value is Map || e.value is List ? '\n${_pretty(e.value, d + 1)}' : e.value}').join('\n');
    if (v is List) return v.map((e) => '$pad- ${e is Map || e is List ? '\n${_pretty(e, d + 1)}' : e}').join('\n');
    return '$pad$v';
  }

  Widget _ctxChip(Map<String, dynamic>? sp, CtxInfo i, bool selected, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          avatar: Icon(i.icon, size: 16, color: selected ? Colors.white : i.color),
          label: Text(sp == null ? 'Private' : '${sp['name']}', style: TextStyle(color: selected ? Colors.white : null)),
          selected: selected,
          selectedColor: i.color,
          showCheckmark: false,
          onSelected: (_) => onTap(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final pet = ref.watch(petProvider);
    final st = ref.watch(settingsProvider);
    final space = st.spaceId;
    final info = infoOf(ref.watch(activeSpaceProvider));
    final kb = MediaQuery.of(context).viewInsets.bottom > 0;
    return Column(children: [
      SizedBox(
        height: 52,
        child: Row(children: [
          Expanded(
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 8, 4, 4), children: [
              _ctxChip(null, privateInfo, space == null, () => _switchTo(null)),
              for (final sp in ref.watch(spacesProvider).value ?? const <Map<String, dynamic>>[])
                _ctxChip(sp, infoOf(sp), idOf(sp) == space, () => _switchTo(idOf(sp))),
              Padding(padding: const EdgeInsets.only(right: 8), child: ActionChip(avatar: const Icon(Icons.add, size: 16), label: const Text('New'), onPressed: () => showNewContextDialog(context, ref))),
            ]),
          ),
          IconButton(tooltip: 'Change API key', icon: const Icon(Icons.key), onPressed: () => ref.read(settingsProvider.notifier).setKey('')),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          Icon(info.icon, size: 14, color: info.color),
          const SizedBox(width: 4),
          Text(space == null ? 'Private' : '${ref.watch(activeSpaceProvider)?['name'] ?? ''}', style: TextStyle(fontSize: 12, color: info.color, fontWeight: FontWeight.bold)),
          const SizedBox(width: 8),
          InkWell(
            onTap: space == null ? () => ref.read(settingsProvider.notifier).setName('') : _editRole,
            child: Text('as ${st.roleName.isEmpty ? '...' : st.roleName}  ✎', style: const TextStyle(fontSize: 12)),
          ),
        ]),
      ),
      SizedBox(
        height: kb ? 48 : 56,
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          const SizedBox(width: 12),
          PetSprite(size: kb ? 40 : 48),
          const SizedBox(width: 10),
          if (pet.bubble != null)
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: info.color, width: 1.2), boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black12)]),
                child: Text(pet.bubble!, maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
            ),
          const SizedBox(width: 12),
        ]),
      ),
      Expanded(
        child: ListView.builder(
          controller: _scroll,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          itemCount: _msgs.length,
          itemBuilder: (_, i) {
            final m = _msgs[i];
            return Align(
              alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.all(10),
                constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .78),
                decoration: BoxDecoration(color: m.mine ? const Color(0xFFFFD98A) : Colors.white, borderRadius: BorderRadius.circular(14)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SelectableText(m.text),
                  if (!m.mine && space != null && m.reply != null)
                    InkWell(
                      onTap: () => _saveNote(m),
                      child: const Padding(padding: EdgeInsets.only(top: 6), child: Text('📌 Save to this context', style: TextStyle(fontSize: 12, color: Colors.brown))),
                    ),
                  if (m.learn && m.reply?.callId != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        for (final (sig, icon, done) in const [('thumbs_up', Icons.thumb_up_alt_outlined, Icons.thumb_up), ('thumbs_down', Icons.thumb_down_alt_outlined, Icons.thumb_down)])
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            tooltip: sig == 'thumbs_up' ? 'Helpful' : 'Wrong',
                            icon: Icon(m.rating == sig ? done : icon, color: m.rating == sig ? Colors.brown : null),
                            onPressed: m.rating == null ? () => _rate(m, sig) : null,
                          ),
                      ]),
                    ),
                  if (m.reply != null && m.reply!.injected.isNotEmpty)
                    InkWell(
                      onTap: () => _why(m.reply!),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('🧠 Used ${m.reply!.injected.length} memories · tap to see why', style: const TextStyle(fontSize: 12, color: Colors.brown)),
                      ),
                    ),
                ]),
              ),
            );
          },
        ),
      ),
      if (_teach && space != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            const Text('Save to: '),
            ChoiceChip(label: Text('${ref.watch(activeSpaceProvider)?['name'] ?? 'Space'}'), selected: !_toPrivate, onSelected: (_) => setState(() => _toPrivate = false)),
            const SizedBox(width: 8),
            ChoiceChip(label: const Text('Just me'), selected: _toPrivate, onSelected: (_) => setState(() => _toPrivate = true)),
          ]),
        ),
      if (_asOf != null || _mode != 'read_only')
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(spacing: 8, children: [
            if (_mode != 'read_only') Chip(visualDensity: VisualDensity.compact, avatar: Icon(_modes[_mode]!.$2, size: 14), label: Text('${_modes[_mode]!.$1} mode', style: const TextStyle(fontSize: 11))),
            if (_asOf != null)
              InputChip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.history, size: 14),
                label: Text('As of ${DateFormat('MMM d, y').format(_asOf!)}', style: const TextStyle(fontSize: 11)),
                onDeleted: () => setState(() => _asOf = null),
              ),
          ]),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Row(children: [
          PopupMenuButton<String>(
            tooltip: 'Memory mode',
            icon: Icon(_modes[_mode]!.$2),
            onSelected: (v) => setState(() => _mode = v),
            itemBuilder: (_) => [
              for (final e in _modes.entries) PopupMenuItem(value: e.key, child: ListTile(dense: true, leading: Icon(e.value.$2), title: Text(e.value.$1), subtitle: Text(e.value.$3), selected: e.key == _mode)),
            ],
          ),
          IconButton(tooltip: 'Ask as of a past date', icon: Icon(Icons.history, color: _asOf != null ? Colors.brown : null), onPressed: _pickAsOf),
          IconButton.filledTonal(
            tooltip: _teach ? 'Teach mode: on' : 'Teach mode: off',
            isSelected: _teach,
            icon: const Icon(Icons.chat_bubble_outline),
            selectedIcon: const Icon(Icons.edit_note),
            onPressed: () => setState(() => _teach = !_teach),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              controller: _c,
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                filled: true,
                fillColor: Colors.white,
                hintText: _teach ? 'Tell Bern something to remember...' : 'Ask Bern...',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton.filled(onPressed: _busy ? null : _send, icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send)),
        ]),
      ),
    ]);
  }
}
