import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum PetMood { standing, waiting, thinking, reading, noting, checking, reminderSet, notified, sleeping }

class PetView {
  const PetView(this.mood, this.bubble);
  final PetMood mood;
  final String? bubble;
}

final petFramesProvider = FutureProvider<Map<PetMood, List<String>>>((ref) async {
  final all = (await AssetManifest.loadFromAssetBundle(rootBundle)).listAssets();
  return {
    for (final m in PetMood.values) m: (all.where((a) => a.startsWith('assets/${m.name}/') && a.endsWith('.png')).toList()..sort()),
  };
});

class PetController extends Notifier<PetView> {
  Timer? _back;
  Timer? _sleep;

  @override
  PetView build() {
    ref.onDispose(() {
      _back?.cancel();
      _sleep?.cancel();
    });
    _armSleep();
    return const PetView(PetMood.standing, 'Woof! I am Bern, your family\'s memory butler.');
  }

  void _armSleep() {
    _sleep?.cancel();
    _sleep = Timer(const Duration(seconds: 45), () => state = const PetView(PetMood.sleeping, 'Zzz...'));
  }

  void hold(PetMood mood, [String? bubble]) {
    _back?.cancel();
    _armSleep();
    state = PetView(mood, bubble);
  }

  void flash(PetMood mood, {String? bubble, int seconds = 3, String? then}) {
    hold(mood, bubble);
    _back = Timer(Duration(seconds: seconds), () => state = PetView(PetMood.standing, then ?? state.bubble));
  }

  void say(String text) => hold(PetMood.standing, text);
}

final petProvider = NotifierProvider<PetController, PetView>(PetController.new);

class PetSprite extends ConsumerStatefulWidget {
  const PetSprite({super.key, this.size = 220});
  final double size;
  @override
  ConsumerState<PetSprite> createState() => _PetSpriteState();
}

class _PetSpriteState extends ConsumerState<PetSprite> {
  Timer? _t;
  int _i = 0;
  PetMood? _mood;

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  void _start(PetMood mood, List<String> frames) {
    _mood = mood;
    _i = 0;
    _t?.cancel();
    if (frames.length < 2) return;
    _t = Timer.periodic(const Duration(milliseconds: 80), (_) {
      if (mounted) setState(() => _i = (_i + 1) % frames.length);
    });
  }

  @override
  Widget build(BuildContext context) {
    final mood = ref.watch(petProvider.select((p) => p.mood));
    final frames = ref.watch(petFramesProvider).value?[mood] ?? const [];
    if (frames.isEmpty) return SizedBox(width: widget.size, height: widget.size);
    if (_mood != mood) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _start(mood, frames) : null);
    }
    final f = frames[_i % frames.length];
    return Image.asset(f, width: widget.size, height: widget.size, gaplessPlayback: true, filterQuality: FilterQuality.medium);
  }
}
