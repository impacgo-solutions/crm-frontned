import 'focus_card.dart';
import '../widgets/segmented_control.dart';
import '../core/theme/app_theme.dart';
import '../riverpod/access.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/breakpoints.dart';
import '../data/insights.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../riverpod/stages.dart';
import '../widgets/page_header.dart';
import '../widgets/responsive_grid.dart';
import '../widgets/section_card.dart';
import '../widgets/stat_card.dart';
import 'common.dart';
import 'insight_cards.dart';
import 'record_form.dart';
import 'sla.dart';
import 'targets.dart';

const _dashlets = ['Pipeline by stage', 'Sales by month', 'Leads by source', 'Deals by lead source', 'Open tasks', 'Upcoming meetings and calls', 'Open cases', 'Recent emails', 'Recent activity'];

final hiddenDashletsProvider = StateProvider<Set<String>>((ref) => {});

/// Won amount per month for the last [months] months, oldest first.
Map<String, num> salesByMonth(List<Rec> opps, {int months = 6}) {
  final now = DateTime.now();
  final out = <String, num>{};
  for (var i = months - 1; i >= 0; i--) {
    final m = DateTime(now.year, now.month - i);
    out[DateFormat('MMM yy').format(m)] = opps.where((o) {
      final d = o['closeDate'] as DateTime?;
      return o['stage'] == 'Won' && d != null && d.year == m.year && d.month == m.month;
    }).fold<num>(0, (a, o) => a + (o['amount'] as num));
  }
  return out;
}

Map<String, num> sumBy(List<Rec> rows, String key, [String? amount]) {
  final out = <String, num>{};
  for (final r in rows) {
    final k = '${r[key] ?? 'Not set'}';
    out[k] = (out[k] ?? 0) + (amount == null ? 1 : (r[amount] as num? ?? 0));
  }
  return out;
}

class OverviewTab extends ConsumerWidget {
  const OverviewTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final go = ref.read(routeProvider.notifier).go;
    // "Mine" narrows every number and list on this page to the signed-in user's records.
    final mine = ref.watch(scopeProvider);
    final opps = ref.watch(recordsProvider('opportunities')).where(mine).toList();
    final leads = ref.watch(recordsProvider('leads')).where(mine).toList();
    final tasks = ref.watch(recordsProvider('tasks')).where(mine).toList();
    final cases = ref.watch(recordsProvider('cases')).where(mine).toList();
    final me = ref.watch(meRecordProvider);
    final open = opps.where((o) => isOpenDeal(o)).toList();
    final pipeline = open.fold<num>(0, (a, o) => a + (o['amount'] as num));
    final weighted = open.fold<num>(0, (a, o) => a + (o['amount'] as num) * ((o['probability'] as num?) ?? 0) / 100);
    final won = opps.where((o) => o['stage'] == 'Won').fold<num>(0, (a, o) => a + (o['amount'] as num));
    final today = DateUtils.dateOnly(DateTime.now());
    final openTasks = tasks.where((t) => t['status'] == 'Not Started' || t['status'] == 'Started').toList()
      ..sort((a, b) => ((a['date'] as DateTime?) ?? today).compareTo((b['date'] as DateTime?) ?? today));
    // Counted the same way as the My work badge and its Overdue filter.
    final overdue = ref.watch(overdueProvider(ref.watch(mineOnlyProvider)));
    // Managers (and read-only viewers) switch between their own numbers and the team's; a salesperson sees their own.
    final teamView = ref.watch(roleNameProvider) == 'Sales Manager' || ref.watch(roleNameProvider) == 'Read only';
    final showMore = ref.watch(homeMoreProvider);
    final upcoming = [
      for (final m in ['meetings', 'calls'])
        for (final r in ref.watch(recordsProvider(m)).where(mine))
          if (r['status'] == 'Planned' && !(r['date'] as DateTime).isBefore(today)) (m, r),
    ]..sort((a, b) => (a.$2['date'] as DateTime).compareTo(b.$2['date'] as DateTime));
    final openCases = cases.where((c) => !['Closed', 'Rejected', 'Duplicate'].contains(c['status'])).toList();
    final hidden = ref.watch(hiddenDashletsProvider);

    Widget rows(Iterable<(String, Rec, String)> items) => Column(children: [
          if (items.isEmpty) Text('Nothing to show.', style: TextStyle(color: AppColors.textFaint)),
          for (final (module, r, meta) in items)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${r['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(meta),
              onTap: () => go(module == 'emails' ? 'emails' : '$module/${r['id']}'),
            ),
        ]);

    String when(Rec r) => r['date'] == null ? '' : dateTimeFmt.format(r['date'] as DateTime);

    final stageTotals = sumBy(open, 'stage', 'amount');
    // Calls and meetings that took place, and tasks done, newest first.
    final recent = [
      for (final m in ['calls', 'meetings'])
        for (final r in ref.watch(recordsProvider(m)).where(mine))
          if (r['status'] == 'Held' && r['date'] != null) (m, r, m == 'calls' ? 'Call' : 'Meeting'),
      for (final t in tasks)
        if (t['status'] == 'Completed' && t['date'] != null) ('tasks', t, 'Task done'),
    ]..sort((a, b) => (b.$2['date'] as DateTime).compareTo(a.$2['date'] as DateTime));
    final content = <String, Widget>{
      'Pipeline by stage': BarList(
        data: {for (final s in ref.watch(stagesProvider).keys.where((s) => s != 'Won' && s != 'Lost')) s: stageTotals[s] ?? 0},
        format: moneyShort,
        onTap: (_) => go('pipeline'),
      ),
      'Sales by month': BarList(data: salesByMonth(opps), format: moneyShort, onTap: (_) => go('reports')),
      'Leads by source': BarList(data: sumBy(leads, 'source'), onTap: (_) => go('leads')),
      'Deals by lead source': BarList(data: sumBy(opps, 'source', 'amount'), format: moneyShort, onTap: (_) => go('opportunities')),
      'Open tasks': rows(openTasks.take(5).map((t) => ('tasks', t, 'Due ${t['date'] == null ? '—' : dateFmt.format(t['date'] as DateTime)} · ${t['priority']}'))),
      'Upcoming meetings and calls': rows(upcoming.take(5).map((e) => (e.$1, e.$2, when(e.$2)))),
      'Open cases': rows(openCases.take(5).map((c) => ('cases', c, ['${c['number']}', '${c['priority']}', ?slaBadge(slaOf(ref, c))?.$1].join(' · ')))),
      'Recent emails': rows(ref.watch(recordsProvider('emails')).where((e) => e['folder'] == 'Inbox').take(5).map((e) => ('emails', e, '${e['from']}'))),
      'Recent activity': rows(recent.take(5).map((e) => (e.$1, e.$2, '${e.$3} · ${dateTimeFmt.format(e.$2['date'] as DateTime)}'))),
    };

    final cards = [for (final d in _dashlets) if (!hidden.contains(d)) SectionCard(title: d, child: content[d]!)];

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Same greeting banner as the HRMS dashboard.
      Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [AppColors.blue50, AppColors.card]),
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(color: AppColors.border),
        ),
        child: PageHeader(title: '${_greeting()}, ${'${me?['name'] ?? ''}'.split(' ').first}', subtitle: '${ref.watch(roleNameProvider)} · ${DateFormat('EEEE, d MMMM yyyy').format(DateTime.now())}', actions: [
        if (teamView)
          AppSegmented<bool>(
            options: const [true, false],
            value: ref.watch(mineOnlyProvider),
            labelOf: (v) => v ? 'Mine' : 'Team',
            onChanged: (v) => ref.read(mineOnlyProvider.notifier).state = v,
          ),
        if (showMore)
          PopupMenuButton<String>(
          tooltip: 'Choose the charts and lists',
          icon: const Icon(Icons.dashboard_customize_outlined),
          onSelected: (d) => ref.read(hiddenDashletsProvider.notifier).update((s) => s.contains(d) ? ({...s}..remove(d)) : {...s, d}),
          itemBuilder: (_) => [for (final d in _dashlets) CheckedPopupMenuItem(value: d, checked: !hidden.contains(d), child: Text(d))],
        ),
        if (ref.watch(roleProvider).write) ElevatedButton.icon(onPressed: () => showRecordForm(context, 'leads'), icon: const Icon(Icons.add, size: 18), label: const Text('New Lead')),
      ]),
      ),
      const HelpBanner(id: 'dashboard', text: 'Start with My Day: what to do now, most urgent first. Your target and four key numbers follow; charts and lists are under "Show charts and lists".'),
      // What to do now comes first.
      const FocusCard(),
      const SizedBox(height: 16),
      if (ref.watch(roleProvider).sees('Deals')) ...[const MyTargetCard(), const SizedBox(height: 16)],
      ResponsiveGrid(columns: 4, collapsedColumns: 2, collapseBreakpoint: kTabletBreakpoint, children: [
        StatCard(icon: Icons.stacked_line_chart, iconBg: AppColors.blue50, iconFg: AppColors.blue600, value: moneyShort(pipeline), label: 'Open deals', trend: '${open.length} deals', onTap: () => go('pipeline')),
        Tooltip(
          message: 'Open deals counted by how likely they are to close at their stage',
          child: StatCard(icon: Icons.balance_outlined, iconBg: AppColors.purpleBg, iconFg: AppColors.purple, value: moneyShort(weighted), label: 'Expected revenue', onTap: () => go('forecast')),
        ),
        StatCard(icon: Icons.emoji_events_outlined, iconBg: AppColors.greenBg, iconFg: AppColors.green, value: moneyShort(won), label: 'Won', onTap: () => go('opportunities')),
        StatCard(icon: Icons.warning_amber_outlined, iconBg: AppColors.amberBg, iconFg: AppColors.amber, value: '$overdue', label: 'Overdue work', trend: '${openCases.length} open cases', trendUp: false, onTap: () => go('activities')),
      ]),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => ref.read(homeMoreProvider.notifier).toggle(),
          icon: Icon(showMore ? Icons.expand_less : Icons.expand_more, size: 18),
          label: Text(showMore ? 'Hide charts and lists' : 'Show charts and lists (${cards.length + 1})'),
        ),
      ),
      if (showMore) ...[
        const SizedBox(height: 8),
        const AiInsights(),
        const SizedBox(height: 16),
        LayoutBuilder(builder: (context, c) {
          final columns = c.maxWidth >= 1100 ? 3 : (c.maxWidth >= 720 ? 2 : 1);
          final w = (c.maxWidth - 16 * (columns - 1)) / columns;
          return Wrap(spacing: 16, runSpacing: 16, children: [for (final card in cards) SizedBox(width: w, child: card)]);
        }),
      ],
    ]);
  }
}

String _greeting() {
  final h = DateTime.now().hour;
  return h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');
}
