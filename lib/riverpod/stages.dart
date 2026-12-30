import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/modules.dart';
import '../models/module.dart';

/// Pipeline stages and win probability, editable under Administration.
final stagesProvider = StateProvider<Map<String, int>>((ref) => {...stageProbability});

/// Days without activity before a deal in each stage goes stale, editable with the stages.
final rotDaysProvider = StateProvider<Map<String, int>>((ref) => {...stageRotDays});

/// The stale limit for one deal, from its stage.
final rotDaysOfProvider = Provider<int Function(Rec)>((ref) {
  final rot = ref.watch(rotDaysProvider);
  return (deal) => rot[deal['stage']] ?? defaultRotDays;
});
