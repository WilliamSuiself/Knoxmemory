import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/knox_client.dart';
import '../core/state.dart';
import '../pet/pet.dart';

class Msg {
  Msg(this.mine, this.text, {this.reply});
  final bool mine;
  final String text;
  final ChatReply? reply;
}

const _persona = 'You are Bern, a Bernese mountain dog butler in a tuxedo, the shared memory pet of a family. '
    'Be warm and concise, with an occasional woof. Answer family facts only from memory; if you do not remember, say so honestly and never make things up. '
    'Say who told you, when the memory records it. Always reply in English.';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _c = TextEditingController();
  final _scroll = ScrollController();
  final _msgs = <Msg>[];
  bool _teach = false;
  bool _busy = false;

  void _toast(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _send() async {
    final text = _c.text.trim();
    final client = ref.read(clientProvider);
    if (text.isEmpty || client == null || _busy) return;
    final pet = ref.read(petProvider.notifier);
    final s = ref.read(settingsProvider);
    _c.clear();
    setState(() {
      _msgs.add(Msg(true, text));
      _busy = true;
    });
    try {
      if (_teach) {
        pet.hold(PetMood.noting, 'Writing it down...');
        final r = await client.remember(text, spaceId: s.spaceId);
        final action = r['action'] ?? r['write_action'];
        final where = s.spaceId == null ? 'private memory' : 'family shared memory';
        final contested = r['contested'];
        setState(() => _msgs.add(Msg(false, 'Got it (saved to $where${action != null ? ' · $action' : ''}).${contested is List && contested.isNotEmpty ? '\nThis differs from what another family member said. I put both in Memory > Conflicts for you to decide.' : ''}')));
        pet.flash(PetMood.checking, bubble: 'Woof! Saved to $where.', seconds: 2);
      } else {
        pet.hold(PetMood.thinking, 'Let me think...');
        final history = _msgs.where((m) => m.text.isNotEmpty).toList().reversed.take(8).toList().reversed;
        final r = await client.chat([
          {'role': 'system', 'content': _persona},
          for (final m in history) {'role': m.mine ? 'user' : 'assistant', 'content': m.text},
        ], sessionId: s.sessionId);
        setState(() => _msgs.add(Msg(false, r.text, reply: r)));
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

  @override
  Widget build(BuildContext context) {
    final pet = ref.watch(petProvider);
    final space = ref.watch(settingsProvider.select((s) => s.spaceId));
    final kb = MediaQuery.of(context).viewInsets.bottom > 0;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Row(children: [
          Chip(avatar: Icon(space == null ? Icons.lock : Icons.groups, size: 16), label: Text(space == null ? 'Private memory' : 'Family space #$space')),
          const Spacer(),
          IconButton(
            tooltip: 'Change API key',
            icon: const Icon(Icons.key),
            onPressed: () => ref.read(settingsProvider.notifier).setKey(''),
          ),
        ]),
      ),
      SizedBox(
        height: kb ? 130 : 250,
        child: Stack(alignment: Alignment.bottomCenter, children: [
          PetSprite(size: kb ? 110 : 230),
          if (pet.bubble != null)
            Positioned(
              top: 0,
              left: 24,
              right: 24,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black12)]),
                child: Text(pet.bubble!, maxLines: 3, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
              ),
            ),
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
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Row(children: [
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
