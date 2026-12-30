import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../data/insights.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';
import 'common.dart';
import 'dashboard.dart';
import 'targets.dart';

num _amount(Iterable<Rec> rows) => rows.fold<num>(0, (a, r) => a + ((r['amount'] as num?) ?? 0));

class FunnelReport extends ConsumerWidget {
  const FunnelReport({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final leads = ref.watch(recordsProvider('leads'));
    final opps = ref.watch(recordsProvider('opportunities'));
    final funnel = <String, num>{
      'Leads': leads.length,
      'Contacted': leads.where((l) => ['Contacted', 'Qualified', 'Converted'].contains(l['status'])).length,
      'Deals': opps.length,
      'Proposal+': opps.where((o) => ['Proposal Sent', 'Negotiation', 'Won'].contains(o['stage'])).length,
      'Won': opps.where((o) => o['stage'] == 'Won').length,
    };
    String pct(int a, int b) => b == 0 ? '—' : '${(a * 100 / b).round()}%';
    final converted = leads.where((l) => l['status'] == 'Converted').length;
    final won = opps.where((o) => o['stage'] == 'Won').length;
    final closed = opps.where((o) => !isOpenDeal(o)).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const PageHeader(title: 'Funnel and Conversion'),
      SectionCard(title: 'Sales Funnel', child: BarList(data: funnel)),
      const SizedBox(height: 16),
      SectionCard(
        title: 'Conversion Rates',
        child: BarList(data: {
          'Lead to deal': leads.isEmpty ? 0 : (converted * 100 / leads.length).round(),
          'Win rate': closed == 0 ? 0 : (won * 100 / closed).round(),
        }, format: (v) => '$v%'),
      ),
      const SizedBox(height: 8),
      Text('Lead conversion ${pct(converted, leads.length)} · Win rate ${pct(won, closed)}'),
    ]);
  }
}

class PeopleReport extends StatelessWidget {
  const PeopleReport({super.key});

  @override
  Widget build(BuildContext context) => const TargetsBoard(title: 'Salespeople and Targets');
}

class LostReport extends ConsumerWidget {
  const LostReport({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lost = ref.watch(recordsProvider('opportunities')).where((o) => o['stage'] == 'Lost').toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: 'Lost Deal Analysis', subtitle: '${lost.length} deals, ${moneyShort(_amount(lost))} lost'),
      SectionCard(title: 'Value Lost by Reason', child: BarList(data: sumBy(lost, 'lostReason', 'amount'), format: moneyShort)),
      const SizedBox(height: 16),
      SectionCard(
        title: 'Lost Deals',
        child: Column(children: [
          for (final o in lost)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('${o['name']}'),
              subtitle: Text('${o['lostReason'] ?? 'No reason'}'),
              trailing: Text(money(o['amount'] as num)),
              onTap: () => ref.read(routeProvider.notifier).go('opportunities/${o['id']}'),
            ),
        ]),
      ),
    ]);
  }
}

class AcquisitionReport extends ConsumerWidget {
  const AcquisitionReport({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    Map<String, num> monthly(String module) {
      final rows = ref.watch(recordsProvider(module));
      return {
        for (var i = 5; i >= 0; i--)
          DateFormat('MMM yy').format(DateTime(now.year, now.month - i)): rows.where((r) {
            final d = r['createdAt'] as DateTime?;
            final m = DateTime(now.year, now.month - i);
            return d != null && d.year == m.year && d.month == m.month;
          }).length,
      };
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const PageHeader(title: 'Customer Acquisition', subtitle: 'New Records per Month'),
      SectionCard(title: 'New Companies', child: BarList(data: monthly('accounts'))),
      const SizedBox(height: 16),
      SectionCard(title: 'New Leads', child: BarList(data: monthly('leads'))),
    ]);
  }
}
