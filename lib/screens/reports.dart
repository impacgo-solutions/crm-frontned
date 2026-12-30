import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../core/utils/csv.dart';
import '../data/modules.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';
import '../widgets/toast/toast_service.dart';
import 'common.dart';
import 'dashboard.dart';

const _reportable = ['opportunities', 'leads', 'cases', 'tasks', 'accounts', 'contacts', 'campaigns', 'meetings', 'calls'];
const _ranges = {'All time': 0, 'Last 30 days': 30, 'Last 90 days': 90, 'Last 180 days': 180};
const _palette = [AppColors.blue600, AppColors.teal, AppColors.amber, AppColors.purple, AppColors.pink, AppColors.green, AppColors.red, AppColors.cyan];

/// Report builder: pick records, a grouping and a measure.
class ReportBuilder extends ConsumerStatefulWidget {
  const ReportBuilder({super.key});

  @override
  ConsumerState<ReportBuilder> createState() => _ReportBuilderState();
}

class _ReportBuilderState extends ConsumerState<ReportBuilder> {
  String _module = 'opportunities';
  String _group = 'stage';
  String _measure = 'amount';
  String _range = 'All time';

  Widget _pick(String label, String value, Map<String, String> items, ValueChanged<String> onChanged) => SizedBox(
        width: 220,
        child: DropdownButtonFormField<String>(
          key: ValueKey('$label$_module'),
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => onChanged(v!)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(moduleProvider(_module));
    final groups = {for (final f in m.fields) if (f.type == FieldType.choice || f.type == FieldType.link) f.key: f.label};
    final measures = {'count': 'Record count', for (final f in m.fields) if (f.type == FieldType.money) f.key: f.label};
    final group = groups.containsKey(_group) ? _group : groups.keys.first;
    final measure = measures.containsKey(_measure) ? _measure : 'count';
    final since = _ranges[_range]!;
    final cutoff = DateTime.now().subtract(Duration(days: since));
    final rows = ref.watch(recordsProvider(_module)).where((r) => since == 0 || (r['createdAt'] as DateTime?)?.isAfter(cutoff) == true);
    final data = <String, num>{};
    for (final r in rows) {
      final label = display(ref, m.field(group)!, r[group]);
      final key = label.isEmpty ? 'Not set' : label;
      data[key] = (data[key] ?? 0) + (measure == 'count' ? 1 : (r[measure] as num? ?? 0));
    }
    final sorted = Map.fromEntries(data.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
    final total = sorted.values.fold<num>(0, (a, b) => a + b);
    String fmt(num v) => measure == 'count' ? '$v' : moneyShort(v);
    final slices = sorted.entries.take(8).toList();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: 'Report Builder', subtitle: 'Total: ${fmt(total)}', actions: [
        OutlinedButton.icon(
          onPressed: () {
            downloadCsv('report-$_module-by-$group', [groups[group]!, measures[measure]!], [for (final e in sorted.entries) [e.key, '${e.value}']]);
            ToastService.success(context, 'Report exported.');
          },
          icon: const Icon(Icons.download_outlined, size: 18),
          label: const Text('Export CSV'),
        ),
      ]),
      const HelpBanner(id: 'reports', text: 'Choose what to count, how to group it and the period. Charts update immediately.'),
      Wrap(spacing: 12, runSpacing: 12, children: [
        _pick('Report on', _module, {for (final id in _reportable) id: moduleById[id]!.label}, (v) => _module = v),
        _pick('Group by', group, groups, (v) => _group = v),
        _pick('Measure', measure, measures, (v) => _measure = v),
        _pick('Created', _range, {for (final k in _ranges.keys) k: k}, (v) => _range = v),
      ]),
      const SizedBox(height: 16),
      LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth >= 900 ? (c.maxWidth - 16) / 2 : c.maxWidth;
        return Wrap(spacing: 16, runSpacing: 16, children: [
          SizedBox(width: w, child: SectionCard(title: '${measures[measure]} by ${groups[group]}', child: BarList(data: sorted, format: fmt))),
          SizedBox(
            width: w,
            child: SectionCard(
              title: 'Share',
              child: total == 0
                  ? const Text('No data for this range.')
                  : Column(children: [
                      SizedBox(
                        height: 220,
                        child: PieChart(PieChartData(sectionsSpace: 2, centerSpaceRadius: 56, sections: [
                          for (var i = 0; i < slices.length; i++)
                            PieChartSectionData(value: slices[i].value.toDouble(), color: _palette[i], showTitle: false, radius: 42),
                        ])),
                      ),
                      const SizedBox(height: 12),
                      Wrap(spacing: 14, runSpacing: 6, children: [
                        for (var i = 0; i < slices.length; i++)
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            Container(width: 10, height: 10, color: _palette[i]),
                            const SizedBox(width: 6),
                            Text('${slices[i].key} ${(slices[i].value * 100 / total).round()}%', style: const TextStyle(fontSize: 12.5)),
                          ]),
                      ]),
                    ]),
            ),
          ),
          SizedBox(width: w, child: SectionCard(title: 'Sales by month (won)', child: BarList(data: salesByMonth(ref.watch(recordsProvider('opportunities'))), format: moneyShort))),
          SizedBox(
            width: w,
            child: SectionCard(
              title: 'Campaign revenue',
              child: BarList(data: {for (final r in ref.watch(recordsProvider('campaigns'))) '${r['name']}': (r['revenue'] as num?) ?? 0}, format: moneyShort),
            ),
          ),
        ]);
      }),
    ]);
  }
}
