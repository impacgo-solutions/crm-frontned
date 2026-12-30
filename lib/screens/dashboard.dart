import 'focus_card.dart';
import '../widgets/segmented_control.dart';
import '../riverpod/access.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/theme/app_colors.dart';
import '../data/insights.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../riverpod/stages.dart';
import '../widgets/responsive_grid.dart';
import '../widgets/section_card.dart';
import '../widgets/stat_card.dart';
import '../widgets/charts/simple_bar_chart.dart';
import '../widgets/charts/donut_chart.dart';
import '../widgets/dashboard_parts.dart';
import '../widgets/two_col_layout.dart';
import '../core/utils/csv.dart';
import 'common.dart';
import 'insight_cards.dart';
import 'record_form.dart';
import 'sla.dart';
import 'targets.dart';

const _dashlets = ['Pipeline by Stage', 'Sales by Month', 'Leads by Source', 'Deals by Lead Source', 'Open Tasks', 'Upcoming Meetings and Calls', 'Open Cases', 'Recent Emails', 'Recent Activity'];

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
    ].where((e) => !(e.$2['date'] as DateTime).isAfter(DateTime.now())).toList()..sort((a, b) => (b.$2['date'] as DateTime).compareTo(a.$2['date'] as DateTime));
    final content = <String, Widget>{
      'Pipeline by Stage': BarList(
        data: {for (final s in ref.watch(stagesProvider).keys.where((s) => s != 'Won' && s != 'Lost')) s: stageTotals[s] ?? 0},
        format: moneyShort,
        onTap: (_) => go('pipeline'),
      ),
      'Sales by Month': BarList(data: salesByMonth(opps), format: moneyShort, onTap: (_) => go('reports')),
      'Leads by Source': BarList(data: sumBy(leads, 'source'), onTap: (_) => go('leads')),
      'Deals by Lead Source': BarList(data: sumBy(opps, 'source', 'amount'), format: moneyShort, onTap: (_) => go('opportunities')),
      'Open Tasks': rows(openTasks.take(5).map((t) => ('tasks', t, 'Due ${t['date'] == null ? '—' : dateFmt.format(t['date'] as DateTime)} · ${t['priority']}'))),
      'Upcoming Meetings and Calls': rows(upcoming.take(5).map((e) => (e.$1, e.$2, when(e.$2)))),
      'Open Cases': rows(openCases.take(5).map((c) => ('cases', c, ['${c['number']}', '${c['priority']}', ?slaBadge(slaOf(ref, c))?.$1].join(' · ')))),
      'Recent Emails': rows(ref.watch(recordsProvider('emails')).where((e) => e['folder'] == 'Inbox').take(5).map((e) => ('emails', e, '${e['from']}'))),
      'Recent Activity': rows(recent.take(5).map((e) => (e.$1, e.$2, '${e.$3} · ${dateTimeFmt.format(e.$2['date'] as DateTime)}'))),
    };

    // Pipeline by stage, sales by month and recent activity have their own cards above; the rest wait under "More".
    const shownAbove = {'Pipeline by Stage', 'Sales by Month', 'Recent Activity'};
    final cards = [for (final d in _dashlets) if (!hidden.contains(d) && !shownAbove.contains(d)) SectionCard(title: d, child: content[d]!)];
    final role = ref.watch(roleProvider);

    // This month's wins and this week's new leads, for the figures row.
    final monthStart = DateTime(today.year, today.month);
    final wonThisMonth = opps.where((o) => o['stage'] == 'Won' && !((o['closeDate'] as DateTime?) ?? DateTime(2000)).isBefore(monthStart)).toList();
    final weekStart = today.subtract(Duration(days: today.weekday - 1));
    final newLeads = leads.where((l) => !((l['createdAt'] as DateTime?) ?? DateTime(2000)).isBefore(weekStart)).length;
    final monthly = salesByMonth(opps);
    final peak = monthly.values.fold<num>(0, (a, b) => b > a ? b : a);

    final tiles = [
      if (role.sees('Leads')) const ModuleTileDef('leads', 'Leads', Icons.person_add_alt_outlined, AppColors.blue600, 'recruit', {'All leads': 'leads', 'Add a lead': 'new/leads', 'Lead sources': 'leadSources'}),
      if (role.sees('Deals')) const ModuleTileDef('pipeline', 'Deals', Icons.view_kanban_outlined, AppColors.purple, 'kanban', {'Deal board': 'pipeline', 'Forecast': 'forecast', 'Lost deals': 'lostDeals'}),
      if (role.sees('Customers')) const ModuleTileDef('accounts', 'Customers', Icons.apartment_outlined, AppColors.teal, 'store', {'Companies': 'accounts', 'Contacts': 'contacts'}),
      if (role.sees('My work')) const ModuleTileDef('activities', 'My Work', Icons.task_alt, AppColors.green, 'approvals', {'Tasks and follow-ups': 'activities', 'Calendar': 'calendar', 'Email': 'emails'}),
      if (role.sees('Customer Service')) const ModuleTileDef('cases', 'Customer Service', Icons.support_agent_outlined, AppColors.red, 'shield', {'Cases': 'cases', 'Service desk': 'serviceDesk', 'Knowledge base': 'articles'}),
      if (role.sees('Reports')) const ModuleTileDef('report', 'Reports', Icons.insights_outlined, AppColors.amber, 'chart', {'Sales pipeline report': 'report/pipeline', 'Salespeople and targets': 'people', 'Activity report': 'report/activities'}),
    ];

    final recentTiles = [
      for (final (i, e) in recent.take(5).indexed)
        ActivityTile(
          icon: e.$1 == 'calls' ? Icons.call_outlined : (e.$1 == 'meetings' ? Icons.event_available_outlined : Icons.task_alt),
          color: e.$1 == 'calls' ? AppColors.blue600 : (e.$1 == 'meetings' ? AppColors.purple : AppColors.green),
          title: '${e.$3}: ${e.$2['name']}',
          subtitle: [dateTimeFmt.format(e.$2['date'] as DateTime), if (e.$2['accountId'] != null) titleOf(ref, 'accounts', e.$2['accountId'])].join(' · '),
          onTap: () => go('${e.$1}/${e.$2['id']}'),
          last: i == recent.take(5).length - 1,
        ),
    ];

    void exportSummary() => downloadCsv('crm_summary.csv', const ['Figure', 'Value'], [
          ['Open deals', '${open.length}'],
          ['Open deal value', moneyShort(pipeline)],
          ['Expected revenue', moneyShort(weighted)],
          ['Won this month', moneyShort(wonThisMonth.fold<num>(0, (a, o) => a + (o['amount'] as num)))],
          ['New leads this week', '$newLeads'],
          ['Overdue work', '$overdue'],
          ['Open cases', '${openCases.length}'],
        ]);

    final firstName = '${me?['name'] ?? ''}'.split(' ').first;
    final mineOnly = ref.watch(mineOnlyProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Same greeting card as the HRMS dashboard.
      DashboardHero(
        title: '${_greeting()}, $firstName',
        subtitle: '${DateFormat('EEEE, d MMMM yyyy').format(DateTime.now())} · ${mineOnly ? 'Here is your sales day at a glance.' : 'Here is what is happening across your sales team today.'}',
        actions: [
          if (teamView)
            AppSegmented<bool>(
              options: const [true, false],
              value: mineOnly,
              labelOf: (v) => v ? 'Mine' : 'Team',
              onChanged: (v) => ref.read(mineOnlyProvider.notifier).state = v,
            ),
          OutlinedButton.icon(onPressed: exportSummary, icon: const Icon(Icons.download_outlined, size: 15), label: const Text('Export CSV')),
          if (role.write) ElevatedButton.icon(onPressed: () => showRecordForm(context, 'leads'), icon: const Icon(Icons.add, size: 18), label: const Text('New Lead')),
        ],
      ),
      const HelpBanner(id: 'dashboard', text: 'Start with My Day: what to do now, most urgent first. Click any figure or card title to open the records behind it.'),
      Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: ResponsiveGrid(columns: 4, children: [
          StatCard(icon: Icons.stacked_line_chart, iconBg: AppColors.blue50, iconFg: AppColors.blue600, value: moneyShort(pipeline), label: 'Open Deals', trend: '${open.length} deals', tone: StatTone.neutral, onTap: () => go('pipeline')),
          StatCard(
            icon: Icons.emoji_events_outlined, iconBg: AppColors.greenBg, iconFg: AppColors.green,
            value: moneyShort(wonThisMonth.fold<num>(0, (a, o) => a + (o['amount'] as num))), label: 'Won This Month',
            trend: wonThisMonth.isEmpty ? 'No wins yet' : '${wonThisMonth.length} deal${wonThisMonth.length == 1 ? '' : 's'} won',
            tone: wonThisMonth.isEmpty ? StatTone.neutral : StatTone.good, onTap: () => go('opportunities'),
          ),
          StatCard(icon: Icons.person_add_alt_outlined, iconBg: AppColors.blue50, iconFg: AppColors.blue600, value: '$newLeads', label: 'New Leads', trend: 'This week', tone: StatTone.neutral, onTap: () => go('leads')),
          StatCard(
            icon: Icons.warning_amber_outlined, iconBg: AppColors.amberBg, iconFg: AppColors.amber, value: '$overdue', label: 'Overdue Work',
            trend: overdue == 0 ? 'All clear' : 'Needs action', tone: overdue == 0 ? StatTone.good : StatTone.bad, onTap: () => go('activities'),
          ),
        ]),
      ),
      TwoColLayout(
        left: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // What to do now comes first.
          const FocusCard(),
          const SizedBox(height: 16),
          if (role.sees('Deals'))
            ResponsiveGrid(columns: 2, equalHeight: true, children: [
              DashboardCard(
                title: 'Pipeline by Stage',
                hint: '${moneyShort(weighted)} expected',
                onTap: () => go('pipeline'),
                child: _StageDonut(totals: {for (final s in ref.watch(stagesProvider).keys.where((s) => s != 'Won' && s != 'Lost')) s: stageTotals[s] ?? 0}, onTap: () => go('pipeline')),
              ),
              DashboardCard(
                title: 'Sales by Month',
                hint: '${moneyShort(monthly.values.fold<num>(0, (a, b) => a + b))} won',
                onTap: () => go('reports'),
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: SimpleBarChart(
                    values: [for (final v in monthly.values) peak == 0 ? 0 : (v / peak * 100).round()],
                    labels: [for (final k in monthly.keys) k.split(' ').first],
                    emptyMessage: 'No deals won in the last six months',
                    onBarTap: (_) => go('reports'),
                  ),
                ),
              ),
            ]),
        ]),
        right: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (role.sees('Deals')) ...[const MyTargetCard(), const SizedBox(height: 16)],
          DashboardCard(
            title: 'Recent Activity',
            onTap: () => go('activities'),
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
            child: recentTiles.isEmpty
                ? Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text('Calls, meetings and finished tasks will show here.', style: TextStyle(color: AppColors.textFaint)))
                : Column(children: recentTiles),
          ),
          const SizedBox(height: 16),
          const AiInsights(),
        ]),
      ),
      if (tiles.isNotEmpty) ...[
        const SectionTitleText('Quick Access'),
        ModuleTileGrid(tiles: tiles, go: go),
      ],
      const SizedBox(height: 12),
      Row(children: [
        TextButton.icon(
          onPressed: () => ref.read(homeMoreProvider.notifier).toggle(),
          icon: Icon(showMore ? Icons.expand_less : Icons.expand_more, size: 18),
          label: Text(showMore ? 'Hide more charts and lists' : 'More charts and lists (${cards.length})'),
        ),
        if (showMore)
          PopupMenuButton<String>(
            tooltip: 'Choose the charts and lists',
            icon: const Icon(Icons.tune, size: 18),
            onSelected: (d) => ref.read(hiddenDashletsProvider.notifier).update((s) => s.contains(d) ? ({...s}..remove(d)) : {...s, d}),
            itemBuilder: (_) => [for (final d in _dashlets) if (!shownAbove.contains(d)) CheckedPopupMenuItem(value: d, checked: !hidden.contains(d), child: Text(d))],
          ),
      ]),
      if (showMore) ...[
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, c) {
          final columns = c.maxWidth >= 1100 ? 3 : (c.maxWidth >= 720 ? 2 : 1);
          final w = (c.maxWidth - 16 * (columns - 1)) / columns;
          return Wrap(spacing: 16, runSpacing: 16, children: [for (final card in cards) SizedBox(width: w, child: card)]);
        }),
      ],
    ]);
  }
}

/// Open deal value per stage as a ring with a legend beside it (the HRMS timesheet card's look).
class _StageDonut extends StatelessWidget {
  const _StageDonut({required this.totals, required this.onTap});
  final Map<String, num> totals;
  final VoidCallback onTap;

  static const _colors = [AppColors.blue600, AppColors.purple, AppColors.teal, AppColors.amber, AppColors.indigo, AppColors.green];

  @override
  Widget build(BuildContext context) {
    final sum = totals.values.fold<num>(0, (a, b) => a + b);
    if (sum == 0) return Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Text('No open deals yet.', style: TextStyle(color: AppColors.textFaint)));
    final entries = totals.entries.toList();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(children: [
        DonutChart(size: 96, segments: [for (final (i, e) in entries.indexed) DonutSegment(e.value.toDouble(), _colors[i % _colors.length])]),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, e) in entries.indexed)
              InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(children: [
                    Container(width: 9, height: 9, decoration: BoxDecoration(color: _colors[i % _colors.length], borderRadius: BorderRadius.circular(3))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Tooltip(message: '${(e.value * 100 / sum).round()}% of open deal value', child: Text(e.key, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                    ),
                    const SizedBox(width: 6),
                    Text(moneyShort(e.value), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            const SizedBox(height: 6),
            Text('${moneyShort(sum)} in open deals', style: TextStyle(fontSize: 11, color: AppColors.textFaint)),
          ]),
        ),
      ]),
    );
  }
}

String _greeting() {
  final h = DateTime.now().hour;
  return h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');
}
