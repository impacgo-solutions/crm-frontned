import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/breakpoints.dart';
import '../data/insights.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../widgets/page_header.dart';
import '../widgets/responsive_grid.dart';
import '../widgets/section_card.dart';
import '../widgets/stat_card.dart';
import 'common.dart';
import 'targets.dart';

/// Sales team with reporting lines. Owned by HRMS; mirrored here read-only.
List<Rec> salesTeam(WidgetRef ref) => ref.watch(recordsProvider('users')).where((u) => u['active'] == true).toList();

num _sum(Iterable<Rec> rows) => rows.fold<num>(0, (a, r) => a + ((r['amount'] as num?) ?? 0));

class PerformanceTab extends ConsumerWidget {
  const PerformanceTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final opps = ref.watch(recordsProvider('opportunities'));
    const me = 'users-1';
    final mine = opps.where((o) => o['ownerId'] == me);
    final won = opps.where((o) => o['stage'] == 'Won');
    final closed = opps.where((o) => !isOpenDeal(o)).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const PageHeader(title: 'Sales Performance', subtitle: 'You and your team'),
      ResponsiveGrid(columns: 4, collapsedColumns: 2, collapseBreakpoint: kTabletBreakpoint, children: [
        StatCard(icon: Icons.person_outline, iconBg: AppColors.blue50, iconFg: AppColors.blue600, value: moneyShort(_sum(mine.where((o) => o['stage'] == 'Won'))), label: 'My won revenue'),
        StatCard(icon: Icons.stacked_line_chart, iconBg: AppColors.purpleBg, iconFg: AppColors.purple, value: moneyShort(_sum(mine.where(isOpenDeal))), label: 'My open pipeline'),
        StatCard(icon: Icons.percent, iconBg: AppColors.greenBg, iconFg: AppColors.green, value: closed == 0 ? '—' : '${(won.length * 100 / closed).round()}%', label: 'Team win rate'),
        StatCard(icon: Icons.price_check, iconBg: AppColors.amberBg, iconFg: AppColors.amber, value: won.isEmpty ? '—' : moneyShort(_sum(won) / won.length), label: 'Average deal won'),
      ]),
      const SizedBox(height: 16),
      const EmbeddedPage(child: TargetsBoard(title: 'Targets and performance')),
    ]);
  }
}

class ForecastTab extends ConsumerWidget {
  const ForecastTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(recordsProvider('opportunities')).where(isOpenDeal).toList();
    final now = DateTime.now();
    final months = [for (var i = 0; i < 4; i++) DateTime(now.year, now.month + i)];
    num weighted(Iterable<Rec> rows) => rows.fold<num>(0, (a, o) => a + (o['amount'] as num) * ((o['probability'] as num?) ?? 0) / 100);
    Iterable<Rec> inMonth(DateTime m) => open.where((o) {
          final d = o['closeDate'] as DateTime?;
          return d != null && d.year == m.year && d.month == m.month;
        });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const PageHeader(title: 'Revenue Forecast', subtitle: 'Open deals by expected close month'),
      const HelpBanner(id: 'forecast', text: 'Commit counts deals in Negotiation. Weighted multiplies each amount by its stage probability. Best case is every open deal.'),
      SectionCard(
        child: LayoutBuilder(
          builder: (context, c) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: c.maxWidth),
          child: DataTable(columns: const [
            DataColumn(label: Text('Month')),
            DataColumn(label: Text('Deals'), numeric: true),
            DataColumn(label: Text('Commit'), numeric: true),
            DataColumn(label: Text('Weighted'), numeric: true),
            DataColumn(label: Text('Best case'), numeric: true),
          ], rows: [
            for (final m in months)
              DataRow(cells: [
                DataCell(Text(DateFormat('MMMM yyyy').format(m))),
                DataCell(Text('${inMonth(m).length}')),
                DataCell(Text(money(_sum(inMonth(m).where((o) => o['stage'] == 'Negotiation'))))),
                DataCell(Text(money(weighted(inMonth(m))))),
                DataCell(Text(money(_sum(inMonth(m))))),
              ]),
          ]),
        ),
      ))),
      const SizedBox(height: 16),
      SectionCard(title: 'Weighted forecast by month', child: BarList(data: {for (final m in months) DateFormat('MMM yy').format(m): weighted(inMonth(m))}, format: moneyShort)),
    ]);
  }
}

class TeamTab extends ConsumerWidget {
  const TeamTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final team = salesTeam(ref);
    final teams = ref.watch(recordsProvider('teams'));
    final head = team.firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const PageHeader(title: 'Sales Team', subtitle: 'Reporting hierarchy from HRMS (read-only, demo data)'),
      if (head != null)
        SectionCard(
          title: '${head['name']}',
          hint: 'Head of sales',
          child: Column(children: [
            for (final t in teams)
              ExpansionTile(
                initiallyExpanded: true,
                tilePadding: EdgeInsets.zero,
                title: Text('${t['name']} team'),
                children: [
                  for (final u in team.where((u) => u['teamId'] == t['id'] && u['id'] != head['id']))
                    ListTile(
                      leading: CircleAvatar(backgroundColor: AppColors.blue50, child: Text('${u['name']}'.substring(0, 1))),
                      title: Text('${u['name']}'),
                      subtitle: Text('${u['title']} · reports to ${head['name']}'),
                      trailing: context.isPhone ? null : Text('${u['email']}', style: TextStyle(fontSize: 12, color: AppColors.textFaint)),
                    ),
                ],
              ),
          ]),
        ),
    ]);
  }
}
