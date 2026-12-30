import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../data/insights.dart';
import '../models/module.dart';
import '../riverpod/access.dart';
import '../riverpod/providers.dart';
import '../riverpod/stages.dart';
import '../widgets/section_card.dart';
import 'common.dart';
import 'stage_change.dart';
import 'sla.dart';
import '../data/playbooks.dart';

/// "My Day": the few things worth doing now, each with its action beside it.
class FocusCard extends ConsumerWidget {
  const FocusCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(roleProvider);
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final go = ref.read(routeProvider.notifier).go;

    Widget row(IconData icon, Color color, String title, String detail, String route, Widget? action) => ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          leading: Icon(icon, color: color, size: 20),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: action,
          onTap: () => go(route),
        );

    final mine = ref.watch(scopeProvider);
    final tasks = ref.watch(recordsProvider('tasks')).where((t) => mine(t) && t['status'] != 'Completed' && t['status'] != 'Canceled' && t['date'] != null && (t['date'] as DateTime).isBefore(tomorrow)).toList()
      ..sort((a, b) => (a['date'] as DateTime).compareTo(b['date'] as DateTime));
    // Deals whose next step is missing or overdue come first, then other deals at risk; the biggest first.
    final deals = role.sees('Deals') ? ref.watch(recordsProvider('opportunities')).where((o) => mine(o) && isOpenDeal(o)).toList() : <Rec>[];
    int byAmount(Rec a, Rec b) => ((b['amount'] as num?) ?? 0).compareTo((a['amount'] as num?) ?? 0);
    final noStep = deals.where((o) => nextStepProblem(o) != null).toList()..sort(byAmount);
    final risky = deals.where((o) => nextStepProblem(o) == null && dealHealth(o, rotDays: ref.watch(rotDaysOfProvider)(o)).$1 == 'At risk').toList()..sort(byAmount);
    final hot = role.sees('Leads')
        ? (ref.watch(recordsProvider('leads')).where((l) => mine(l) && (l['status'] == 'New' || l['status'] == 'Qualified') && leadScore(l) >= 60).toList()
          ..sort((a, b) => leadScore(b).compareTo(leadScore(a))))
        : <Rec>[];

    final cases = role.sees('Customer Service') ? urgentCases(ref, ref.watch(recordsProvider('cases')).where(mine)) : <(Rec, CaseSla)>[];
    final items = [
      for (final (c, s) in cases.take(3))
        row(s.current.state == SlaState.breached ? Icons.error_outline : Icons.timer_outlined, slaColor(s.current.state), '${c['number'] ?? ''} ${c['name']}', slaText(s.current, DateTime.now()), 'cases/${c['id']}',
            !role.write ? null : TextButton(onPressed: () => s.response.open ? replyToCase(context, ref, c) : escalateCase(context, ref, c), child: Text(s.response.open ? 'Reply' : 'Escalate'))),
      for (final t in tasks.take(3))
        row(Icons.alarm, AppColors.red, '${t['name']}', 'Due ${dateFmt.format(t['date'] as DateTime)}', 'tasks/${t['id']}', !role.write
            ? null
            : IconButton(
                tooltip: 'Complete ${t['name']}',
                icon: const Icon(Icons.task_alt),
                onPressed: () => completeActivity(context, ref, 'tasks', t),
              )),
      for (final o in noStep.take(3))
        row(Icons.flag_outlined, AppColors.amber, '${o['name']}', '${nextStepProblem(o)} · ${moneyShort((o['amount'] as num?) ?? 0)}', 'opportunities/${o['id']}',
            !role.write ? null : TextButton(onPressed: () => setNextStep(context, ref, o), child: const Text('Set next step'))),
      for (final o in risky.take(2))
        row(Icons.trending_down, AppColors.amber, '${o['name']}', 'Deal at risk · ${moneyShort((o['amount'] as num?) ?? 0)}', 'opportunities/${o['id']}',
            !role.write ? null : TextButton(onPressed: () => setNextStep(context, ref, o), child: const Text('Next step'))),
      for (final l in hot.take(2))
        row(Icons.local_fire_department_outlined, AppColors.green, '${l['name']}', 'Hot lead · score ${leadScore(l)}', 'leads/${l['id']}', const Icon(Icons.chevron_right, size: 18)),
    ];

    return SectionCard(
      title: 'My Day',
      child: items.isEmpty ? Text('All caught up.', style: TextStyle(color: AppColors.textFaint)) : Column(children: items),
    );
  }
}
