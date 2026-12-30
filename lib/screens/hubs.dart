import '../widgets/empty_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../data/modules.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';
import 'common.dart';
import 'dashboard.dart';
import 'record_form.dart';

class LeadSourcesTab extends ConsumerWidget {
  const LeadSourcesTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final leads = ref.watch(recordsProvider('leads'));
    final opps = ref.watch(recordsProvider('opportunities'));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const PageHeader(title: 'Lead Sources', subtitle: 'Volume, Conversion and Revenue by Source'),
      SectionCard(
        child: LayoutBuilder(
          builder: (context, c) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: c.maxWidth),
          child: DataTable(columns: const [
            DataColumn(label: Text('Source')),
            DataColumn(label: Text('Leads'), numeric: true),
            DataColumn(label: Text('Converted'), numeric: true),
            DataColumn(label: Text('Conversion'), numeric: true),
            DataColumn(label: Text('Open pipeline'), numeric: true),
            DataColumn(label: Text('Won'), numeric: true),
          ], rows: [
            for (final s in sources)
              () {
                final mine = leads.where((l) => l['source'] == s);
                final converted = mine.where((l) => l['status'] == 'Converted').length;
                num total(bool Function(Rec) test) => opps.where((o) => o['source'] == s && test(o)).fold<num>(0, (a, o) => a + (o['amount'] as num));
                return DataRow(cells: [
                  DataCell(Text(s)),
                  DataCell(Text('${mine.length}')),
                  DataCell(Text('$converted')),
                  DataCell(Text(mine.isEmpty ? '—' : '${(converted * 100 / mine.length).round()}%')),
                  DataCell(Text(moneyShort(total((o) => o['stage'] != 'Won' && o['stage'] != 'Lost')))),
                  DataCell(Text(moneyShort(total((o) => o['stage'] == 'Won')))),
                ]);
              }(),
          ]),
        ),
      ))),
    ]);
  }
}

/// Rule-based customer segments over accounts.
class SegmentsTab extends ConsumerStatefulWidget {
  const SegmentsTab({super.key});

  @override
  ConsumerState<SegmentsTab> createState() => _SegmentsTabState();
}

class _SegmentsTabState extends ConsumerState<SegmentsTab> {
  String? _segment;
  String? _industry;

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(recordsProvider('accounts'));
    final rows = accounts.where((a) => (_segment == null || a['segment'] == _segment) && (_industry == null || a['industry'] == _industry)).toList();
    Widget pick(String label, String? value, Iterable<String> options, ValueChanged<String?> set) => SizedBox(
          width: 220,
          child: DropdownButtonFormField<String>(
            initialValue: value ?? '',
            isExpanded: true,
            decoration: InputDecoration(labelText: label),
            items: [const DropdownMenuItem(value: '', child: Text('Any')), for (final o in options) DropdownMenuItem(value: o, child: Text(o))],
            onChanged: (v) => setState(() => set(v == '' ? null : v)),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: 'Customer Segments', subtitle: '${rows.length} of ${accounts.length} companies match', actions: [
        ElevatedButton.icon(
          onPressed: () => showRecordForm(context, 'targetLists', initial: {'name': '${_segment ?? 'All'} ${_industry ?? 'accounts'}', 'entries': rows.length, 'category': 'Customers'}),
          icon: const Icon(Icons.group_add_outlined, size: 18),
          label: const Text('Create target list'),
        ),
      ]),
      Wrap(spacing: 12, runSpacing: 12, children: [
        pick('Segment', _segment, const ['Enterprise', 'Mid-market', 'Small business'], (v) => _segment = v),
        pick('Industry', _industry, industries, (v) => _industry = v),
      ]),
      const SizedBox(height: 14),
      SectionCard(
        child: Column(children: [
          if (rows.isEmpty) const Text('No companies match.'),
          for (final a in rows)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('${a['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${a['segment'] ?? 'No segment'} · ${a['industry'] ?? '—'}'),
              onTap: () => ref.read(routeProvider.notifier).go('accounts/${a['id']}'),
            ),
        ]),
      ),
      const SizedBox(height: 16),
      SectionCard(title: 'Companies by Segment', child: BarList(data: sumBy(accounts, 'segment'))),
    ]);
  }
}

/// Service requests, customer interactions and service follow-ups.
class ServiceTab extends ConsumerWidget {
  const ServiceTab({super.key, required this.kind});
  final String kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cases = ref.watch(recordsProvider('cases'));
    final open = cases.where((c) => !['Closed', 'Rejected', 'Duplicate'].contains(c['status'])).toList();
    final (title, rows) = switch (kind) {
      'requests' => ('Service Requests', [for (final c in cases.where((c) => c['type'] == 'Service Request')) ('cases', c)]),
      'interactions' => (
          'Customer Interactions',
          [
            for (final m in ['calls', 'meetings'])
              for (final r in ref.watch(recordsProvider(m)).where((r) => r['status'] == 'Held')) (m, r),
          ]
        ),
      _ => ('Service Follow-ups', [for (final c in open) ('cases', c)]),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: title, subtitle: '${rows.length} records', actions: [
        if (kind == 'requests')
          ElevatedButton.icon(
            onPressed: () => showRecordForm(context, 'cases', initial: {'type': 'Service Request', 'status': 'New'}),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('New service request'),
          ),
      ]),
      SectionCard(
        child: Column(children: [
          if (rows.isEmpty) const EmptyState(title: 'Nothing here yet', message: 'New items appear here as they are created.', compact: true),
          for (final (m, r) in rows)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(moduleById[m]!.icon, color: AppColors.blue600),
              title: Text('${r['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${titleOf(ref, 'accounts', r['accountId'])} · ${r['status']}'),
              trailing: kind == 'followups'
                  ? OutlinedButton(onPressed: () => showRecordForm(context, 'tasks', initial: {'name': 'Follow up: ${r['name']}', 'status': 'Not Started', 'accountId': r['accountId']}), child: const Text('Follow up'))
                  : null,
              onTap: () => ref.read(routeProvider.notifier).go('$m/${r['id']}'),
            ),
        ]),
      ),
    ]);
  }
}
