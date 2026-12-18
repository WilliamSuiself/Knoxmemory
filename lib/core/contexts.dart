import 'dart:math';

import 'package:flutter/material.dart';

enum CtxType { family, work, project, brainstorm }

class CtxInfo {
  const CtxInfo(this.type, this.label, this.icon, this.color, this.hint, this.tone, this.greeting);
  final CtxType type;
  final String label;
  final IconData icon;
  final Color color;
  final String hint;
  final String tone;
  final String greeting;
}

const ctxInfos = <CtxType, CtxInfo>{
  CtxType.family: CtxInfo(CtxType.family, 'Family', Icons.home_rounded, Color(0xFFE8A33D), 'e.g. Our Home',
      'Be warm and caring, like a family butler.', 'Welcome home, {name}! Woof!'),
  CtxType.work: CtxInfo(CtxType.work, 'Work', Icons.business_center, Color(0xFF3F6FB5), 'e.g. Acme Corp',
      'Be professional, concise and precise, like an executive assistant. Prefer bullet points for lists.', 'Good day, {name}. Work mode on.'),
  CtxType.project: CtxInfo(CtxType.project, 'Project', Icons.groups_rounded, Color(0xFF2E9C73), 'e.g. Project Atlas',
      'Be task-focused: surface decisions, owners, deadlines and open questions from the memory.', 'Project time, {name}! Let me pull up the team notes.'),
  CtxType.brainstorm: CtxInfo(CtxType.brainstorm, 'Brainstorm', Icons.lightbulb_rounded, Color(0xFF9B59B6), 'e.g. Product ideas',
      'Be playful and creative. Build on earlier ideas from memory, connect them, and propose new angles. Credit each idea to the person who said it.',
      'Ooh, idea time, {name}! Toss me your wildest thoughts.'),
};

const privateInfo = CtxInfo(CtxType.family, 'Private', Icons.lock_rounded, Color(0xFF6D4C41), '', 'Be warm and personal.', 'Just you and me now, {name}. Only your private memory.');

CtxInfo infoOf(Map<String, dynamic>? space) {
  if (space == null) return privateInfo;
  final pid = '${space['project_id'] ?? ''}';
  for (final t in CtxType.values) {
    if (pid.startsWith('${t.name}-')) return ctxInfos[t]!;
  }
  return ctxInfos[CtxType.project]!;
}

String newProjectId(CtxType t, String name) {
  final base = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  final rnd = Random().nextInt(0xffff).toRadixString(16).padLeft(4, '0');
  return '${t.name}-${base.isEmpty ? 'ctx' : base}-$rnd';
}
