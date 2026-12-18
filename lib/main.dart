import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/knox_client.dart';
import 'core/state.dart';
import 'core/state_hooks.dart';
import 'pet/pet.dart';
import 'screens/family_screen.dart';
import 'screens/home_screen.dart';
import 'screens/memory_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(ProviderScope(overrides: [prefsProvider.overrideWithValue(prefs)], child: const App()));
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Bern, the Memory Pet',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFE8A33D), surface: const Color(0xFFFFF8E6)),
          scaffoldBackgroundColor: const Color(0xFFFFF8E6),
        ),
        home: const Shell(),
      );
}

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> with WidgetsBindingObserver {
  int _tab = 0;
  Timer? _timer;
  Set<Object>? _seen;
  int? _seenScope = -2;
  DateTime _since = DateTime.now().toUtc();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _sync());
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync();
  }

  Future<void> _sync() async {
    final client = ref.read(clientProvider);
    if (client == null || !mounted) return;
    ref.read(tickProvider.notifier).bump();
    final scope = ref.read(settingsProvider).spaceId;
    try {
      final items = await client.memories(spaceId: scope, limit: 50);
      final ids = items.map((m) => m['id'] as Object).toSet();
      if (_seen != null && _seenScope == scope) {
        final fresh = items.where((m) => !_seen!.contains(m['id'])).toList();
        if (fresh.isNotEmpty && DateTime.now().difference(lastWrite).inSeconds > 25) {
          final txt = '${fresh.first['content'] ?? ''}';
          ref.read(petProvider.notifier).flash(PetMood.notified, bubble: 'New memory arrived: "${txt.length > 60 ? '${txt.substring(0, 60)}...' : txt}"', seconds: 5);
        }
      }
      _seen = ids;
      _seenScope = scope;
      final from = _since;
      _since = DateTime.now().toUtc().subtract(const Duration(seconds: 2));
      final ch = await client.changes(from);
      final changed = (ch['changed'] as List? ?? const []).whereType<Map>().toList();
      if (changed.isNotEmpty && DateTime.now().difference(lastWrite).inSeconds > 25) {
        String t(Object? m) => '${(m as Map?)?['content'] ?? ''}';
        ref.read(petProvider.notifier).flash(PetMood.notified, bubble: 'Updated: "${t(changed.first['before'])}" is now "${t(changed.first['after'])}"', seconds: 6);
      }
    } on KnoxException {
      // ignore transient sync errors
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasKey = ref.watch(settingsProvider.select((s) => s.apiKey.isNotEmpty));
    if (!hasKey) return const KeyGate();
    return Scaffold(
      body: SafeArea(child: IndexedStack(index: _tab, children: const [HomeScreen(), MemoryScreen(), FamilyScreen()])),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) {
          setState(() => _tab = i);
          ref.read(tickProvider.notifier).bump();
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.pets), label: 'Bern'),
          NavigationDestination(icon: Icon(Icons.psychology_alt), label: 'Memory'),
          NavigationDestination(icon: Icon(Icons.family_restroom), label: 'Family'),
        ],
      ),
    );
  }
}

class KeyGate extends ConsumerStatefulWidget {
  const KeyGate({super.key});
  @override
  ConsumerState<KeyGate> createState() => _KeyGateState();
}

class _KeyGateState extends ConsumerState<KeyGate> {
  final _c = TextEditingController();
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Image.asset('assets/standing/10.png', height: 200),
              const SizedBox(height: 16),
              Text('Meet Bern', style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 8),
              const Text('Enter your Knox API key so Bern can start remembering everything for your family.'),
              const SizedBox(height: 16),
              TextField(
                controller: _c,
                obscureText: true,
                decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Knox API Key (sk-...)'),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => ref.read(settingsProvider.notifier).setKey(_c.text), child: const Text('Start')),
            ]),
          ),
        ),
      );
}
