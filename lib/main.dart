import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/state.dart';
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

class _ShellState extends ConsumerState<Shell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final hasKey = ref.watch(settingsProvider.select((s) => s.apiKey.isNotEmpty));
    if (!hasKey) return const KeyGate();
    return Scaffold(
      body: SafeArea(child: IndexedStack(index: _tab, children: const [HomeScreen(), MemoryScreen(), FamilyScreen()])),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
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
