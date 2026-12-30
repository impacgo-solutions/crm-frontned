import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../models/module.dart';

bool isOpenDeal(Rec o) => o['stage'] != 'Won' && o['stage'] != 'Lost';

int daysSince(Object? d) => d is DateTime ? DateTime.now().difference(d).inDays : 0;

/// Transparent lead score out of 100: every point is traceable to a reason.
List<(String, int)> scoreFactors(Rec l) => [
      if (['Partner', 'Existing Customer'].contains(l['source'])) ('Warm source (${l['source']})', 25) else if (l['source'] == 'Web Site') ('Came from the website', 15),
      if (((l['amount'] as num?) ?? 0) >= 1000000) ('Large opportunity', 25) else if (((l['amount'] as num?) ?? 0) >= 500000) ('Medium opportunity', 15),
      if ('${l['title'] ?? ''}'.contains(RegExp('Founder|Director|CEO|CTO'))) ('Senior job title', 20),
      if (l['status'] == 'Qualified') ('Qualified', 25) else if (l['status'] == 'Contacted') ('Contacted', 10),
      if ('${l['phone'] ?? ''}'.isNotEmpty && l['doNotCall'] != true) ('Reachable by phone', 10),
    ];

int leadScore(Rec l) => scoreFactors(l).fold(0, (a, f) => a + f.$2).clamp(0, 100);

/// What is wrong with an open deal's next step, or null when it has one that is not overdue.
String? nextStepProblem(Rec o) {
  if (!isOpenDeal(o)) return null;
  if ('${o['nextStep'] ?? ''}'.trim().isEmpty) return 'No next step';
  final d = o['nextStepDate'] as DateTime?;
  final today = DateTime.now();
  if (d != null && d.isBefore(DateTime(today.year, today.month, today.day))) return 'Next step overdue';
  return null;
}

/// An open deal nobody has touched for longer than its stage allows.
bool isStale(Rec o, int rotDays) => isOpenDeal(o) && daysSince(o['lastTouch']) > rotDays;

/// Deal health from inactivity, stage age, close date and next step.
(String, Color, List<String>) dealHealth(Rec o, {int rotDays = 14}) {
  if (!isOpenDeal(o)) return ('Closed', AppColors.textFaint, const []);
  final reasons = <String>[
    if (isStale(o, rotDays)) 'No activity for ${daysSince(o['lastTouch'])} days (${o['stage']} allows $rotDays)',
    if (daysSince(o['stageSince']) > 30) 'In this stage for ${daysSince(o['stageSince'])} days',
    if ((o['closeDate'] as DateTime?)?.isBefore(DateTime.now()) ?? false) 'Close date has passed',
    ?nextStepProblem(o),
  ];
  return switch (reasons.length) {
    0 => ('Healthy', AppColors.green, reasons),
    1 => ('Needs attention', AppColors.amber, reasons),
    _ => ('At risk', AppColors.red, reasons),
  };
}
