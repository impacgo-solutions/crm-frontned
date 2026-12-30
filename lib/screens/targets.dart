import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../data/insights.dart';
import '../data/playbooks.dart';
import '../models/module.dart';
import '../riverpod/access.dart';
import '../riverpod/providers.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';
import '../widgets/segmented_control.dart';
import '../widgets/toast/toast_service.dart';
import 'common.dart';

/// Month or quarter, shared by Home and the targets board.
final quarterProvider = StateProvider<bool>((ref) => false);

/// How one salesperson (or the whole team) stands against target in the period.
class Attainment {
  const Attainment({required this.won, required this.revenue, required this.done, required this.activities, required this.closing, required this.elapsed});
  final num won, revenue, closing;
  final int done, activities;
  final double elapsed;

  String get pace => targetPace(won, revenue, elapsed);
  double get share => revenue <= 0 ? 0 : (won / revenue).clamp(0, 1).toDouble();
  num get gap => (revenue - won) < 0 ? 0 : revenue - won;

  Attainment operator +(Attainment o) => Attainment(
      won: won + o.won, revenue: revenue + o.revenue, done: done + o.done, activities: activities + o.activities, closing: closing + o.closing, elapsed: elapsed);
}

Color paceColor(String pace) => switch (pace) { 'Achieved' => AppColors.green, 'On track' => AppColors.blue600, 'Behind' => AppColors.amber, _ => AppColors.textSoft };

/// Target and progress for [userId] in the current month or quarter: revenue won, calls and meetings held, and what is
/// still open and due to close in the period.
Attainment attainmentOf(WidgetRef ref, String userId, {required bool quarter}) {
  final now = DateTime.now();
  final period = targetPeriod(now, quarter: quarter);
  final months = quarter ? 3 : 1;
  final target = ref.watch(recordsProvider('targets')).where((t) => t['userId'] == userId).firstOrNull;
  final opps = ref.watch(recordsProvider('opportunities')).where((o) => o['ownerId'] == userId);
  num sum(Iterable<Rec> rows) => rows.fold<num>(0, (a, r) => a + ((r['amount'] as num?) ?? 0));
  final done = [
    for (final m in const ['calls', 'meetings'])
      for (final r in ref.watch(recordsProvider(m)))
        if (r['ownerId'] == userId && r['status'] == 'Held' && inPeriod(r['date'], period)) r,
  ].length;
  return Attainment(
    won: sum(opps.where((o) => o['stage'] == 'Won' && inPeriod(o['closeDate'], period))),
    revenue: ((target?['revenue'] as num?) ?? 0) * months,
    done: done,
    activities: (((target?['activities'] as num?) ?? 0) * months).toInt(),
    closing: sum(opps.where((o) => isOpenDeal(o) && inPeriod(o['closeDate'], period))),
    elapsed: elapsedShare(now, period),
  );
}

/// People who carry a target: active users.
List<Rec> salespeople(WidgetRef ref) => ref.watch(recordsProvider('users')).where((u) => u['active'] == true).toList();

String _daysLeft(bool quarter) {
  final now = DateTime.now();
  final end = targetPeriod(now, quarter: quarter).$2;
  final d = DateTime(end.year, end.month, end.day).difference(DateTime(now.year, now.month, now.day)).inDays;
  return d <= 1 ? 'last day' : '$d days left';
}

Widget _bar(double share, Color color) => ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: LinearProgressIndicator(value: share, minHeight: 8, backgroundColor: AppColors.bg, color: color),
    );

/// Asks for a salesperson's monthly targets. With [everyone], the same numbers are saved for the whole team.
Future<void> editTargets(BuildContext context, WidgetRef ref, Rec user) async {
  final current = ref.read(recordsProvider('targets')).where((t) => t['userId'] == user['id']).firstOrNull;
  final revenue = TextEditingController(text: '${current?['revenue'] ?? ''}');
  final activities = TextEditingController(text: '${current?['activities'] ?? ''}');
  final form = GlobalKey<FormState>();
  var everyone = false;
  String? number(String? v) => (num.tryParse((v ?? '').replaceAll(',', '').trim()) ?? -1) < 0 ? 'Enter a number (0 or more)' : null;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text('Monthly targets: ${user['name']}'),
        content: SizedBox(
          width: 420,
          child: Form(
            key: form,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextFormField(controller: revenue, autofocus: true, keyboardType: TextInputType.number, validator: number, decoration: const InputDecoration(labelText: 'Revenue won per month (₹) *', helperText: 'Deals marked Won with a close date in the month')),
              const SizedBox(height: 12),
              TextFormField(controller: activities, keyboardType: TextInputType.number, validator: number, decoration: const InputDecoration(labelText: 'Calls and meetings per month *', helperText: 'Calls and meetings marked held')),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: everyone,
                onChanged: (v) => setState(() => everyone = v ?? false),
                title: const Text('Use the same targets for everyone'),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => form.currentState!.validate() ? Navigator.pop(c, true) : null, child: const Text('Save targets')),
        ],
      ),
    ),
  );
  final rev = num.tryParse(revenue.text.replaceAll(',', '').trim());
  final act = num.tryParse(activities.text.trim());
  revenue.dispose();
  activities.dispose();
  if (ok != true || rev == null || act == null || !context.mounted) return;
  final store = ref.read(crmStoreProvider.notifier);
  final all = ref.read(recordsProvider('targets'));
  final people = everyone ? salespeople(ref) : [user];
  final before = [for (final u in people) ...all.where((t) => t['userId'] == u['id'])];
  for (final u in people) {
    final t = all.where((t) => t['userId'] == u['id']).firstOrNull;
    await store.save('targets', {...?t, 'name': '${u['name']}', 'userId': u['id'], 'revenue': rev, 'activities': act});
  }
  if (context.mounted) {
    ToastService.undoable(context, everyone ? 'Targets saved for everyone.' : 'Targets saved for ${user['name']}.', () => store.restore('targets', before));
  }
}

/// Home: my target this month (or the team's on "Everyone"), how far along it is, and what it still takes.
class MyTargetCard extends ConsumerWidget {
  const MyTargetCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quarter = ref.watch(quarterProvider);
    final mine = ref.watch(mineOnlyProvider);
    final me = ref.watch(meProvider);
    final people = mine ? [for (final u in salespeople(ref)) if (u['id'] == me) u] : salespeople(ref);
    final a = people.map((u) => attainmentOf(ref, '${u['id']}', quarter: quarter)).fold<Attainment?>(null, (s, x) => s == null ? x : s + x);
    final manager = ref.watch(roleProvider).delete;
    final period = quarter ? 'this quarter' : 'this month';
    final go = ref.read(routeProvider.notifier).go;
    if (a == null || a.revenue <= 0) {
      return SectionCard(
        title: mine ? 'My Target' : 'Team Target',
        child: Row(children: [
          Expanded(child: Text('No target set yet.', style: TextStyle(color: AppColors.textSoft))),
          if (manager) TextButton(onPressed: () => go('people'), child: const Text('Set targets')),
        ]),
      );
    }
    final color = paceColor(a.pace);
    return SectionCard(
      title: mine ? 'My Target — ${quarter ? 'This Quarter' : 'This Month'}' : 'Team Target — ${quarter ? 'This Quarter' : 'This Month'}',
      action: TextButton(onPressed: () => go('people'), child: Text(manager ? 'Targets by person' : 'See the team')),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('${moneyShort(a.won)} of ${moneyShort(a.revenue)} won', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          statusPill(a.pace, color),
          Text('${(a.share * 100).round()}% · ${_daysLeft(quarter)}', style: TextStyle(color: AppColors.textSoft)),
        ]),
        const SizedBox(height: 10),
        _bar(a.share, color),
        const SizedBox(height: 10),
        Text(
          a.gap <= 0
              ? 'Target reached. Everything else this period is extra.'
              : 'Needs ${moneyShort(a.gap)} more. Deals due to close $period: ${moneyShort(a.closing)}'
                  '${a.closing < a.gap ? ', not enough yet, so add pipeline.' : '.'}',
          style: TextStyle(fontSize: 13, color: a.gap > 0 && a.closing < a.gap ? AppColors.amber : AppColors.textSoft),
        ),
        if (a.activities > 0) ...[
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: Text('Calls and meetings: ${a.done} of ${a.activities}', style: const TextStyle(fontWeight: FontWeight.w600))),
            statusPill(targetPace(a.done, a.activities, a.elapsed), paceColor(targetPace(a.done, a.activities, a.elapsed))),
          ]),
          const SizedBox(height: 6),
          _bar((a.done / a.activities).clamp(0, 1).toDouble(), paceColor(targetPace(a.done, a.activities, a.elapsed))),
        ],
      ]),
    );
  }
}

/// Targets and attainment for every salesperson. Managers set the targets here.
class TargetsBoard extends ConsumerWidget {
  const TargetsBoard({super.key, this.title = 'Sales Targets'});
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quarter = ref.watch(quarterProvider);
    final manager = ref.watch(roleProvider).delete;
    final rows = [for (final u in salespeople(ref)) (u, attainmentOf(ref, '${u['id']}', quarter: quarter))]
      ..sort((a, b) => b.$2.share.compareTo(a.$2.share));
    final team = rows.map((r) => r.$2).fold<Attainment?>(null, (s, x) => s == null ? x : s + x);
    final behind = rows.where((r) => r.$2.pace == 'Behind').length;
    final period = quarter ? 'this quarter' : 'this month';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(
        title: title,
        subtitle: team == null ? null : 'Team: ${moneyShort(team.won)} of ${moneyShort(team.revenue)} won $period · ${_daysLeft(quarter)} · $behind behind',
        actions: [
          AppSegmented<bool>(options: const [false, true], value: quarter, labelOf: (q) => q ? 'Quarter' : 'Month', onChanged: (q) => ref.read(quarterProvider.notifier).state = q),
        ],
      ),
      HelpBanner(
        id: 'targets',
        text: manager
            ? 'Each salesperson has a monthly target for revenue won and for calls and meetings held; a quarter is three months. '
                '"On track" means at least where the calendar says they should be by now. Use the pencil to change a target.'
            : 'Targets are set by your manager: revenue won and calls and meetings held. "On track" means at least where the calendar says you should be by now.',
      ),
      SectionCard(
        child: Column(children: [
          for (final (u, a) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text('${u['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      statusPill(a.pace, paceColor(a.pace)),
                    ]),
                    const SizedBox(height: 4),
                    Text(
                      a.revenue <= 0
                          ? 'No target set'
                          : 'Won ${moneyShort(a.won)} of ${moneyShort(a.revenue)} · closing $period ${moneyShort(a.closing)}'
                              '${a.activities > 0 ? ' · calls and meetings ${a.done} of ${a.activities}' : ''}',
                      style: TextStyle(fontSize: 12.5, color: AppColors.textSoft),
                    ),
                    const SizedBox(height: 6),
                    _bar(a.share, paceColor(a.pace)),
                  ]),
                ),
                SizedBox(width: 56, child: Padding(padding: const EdgeInsets.only(top: 2), child: Text(a.revenue <= 0 ? '—' : '${(a.won * 100 / a.revenue).round()}%', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700)))),
                if (manager) IconButton(tooltip: 'Edit targets for ${u['name']}', icon: const Icon(Icons.edit_outlined, size: 18), onPressed: () => editTargets(context, ref, u)),
              ]),
            ),
        ]),
      ),
    ]);
  }
}
