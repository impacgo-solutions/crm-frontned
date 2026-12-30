import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/breakpoints.dart';
import '../core/utils/csv.dart';
import '../data/catalog.dart';
import '../data/insights.dart';
import '../data/modules.dart';
import '../data/playbooks.dart';
import '../models/module.dart';
import '../riverpod/access.dart';
import '../riverpod/providers.dart';
import '../riverpod/stages.dart';
import '../widgets/charts/simple_bar_chart.dart';
import '../widgets/dashboard_parts.dart';
import '../widgets/illustration_badge.dart';
import '../widgets/page_header.dart';
import '../widgets/responsive_grid.dart';
import '../widgets/section_card.dart';
import '../widgets/toast/toast_service.dart';
import 'common.dart';
import 'sla.dart';

// Reports & Analytics, laid out like HRMS: a gallery of ready-made reports, each opening a report page with the same
// filter bar (period, salesperson and the report's own filters, compare to the previous period), summary figures,
// charts and a detail table with export.

// ---------------------------------------------------------------------------------------------------------------
// Periods

const reportPeriods = ['Today', 'This Week', 'This Month', 'Last Month', 'This Quarter', 'Last Quarter', 'This Financial Year', 'All Time', 'Custom Range'];

/// The dates a period covers, from the start of its first day to the end of its last. The financial year runs April to
/// March (India).
(DateTime, DateTime) periodRange(String period, {DateTime? from, DateTime? to, DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  DateTime endOf(DateTime d) => DateTime(d.year, d.month, d.day, 23, 59, 59);
  final q = ((today.month - 1) ~/ 3) * 3 + 1;
  return switch (period) {
    'Today' => (today, endOf(today)),
    'This Week' => (today.subtract(Duration(days: today.weekday - 1)), endOf(today.add(Duration(days: 7 - today.weekday)))),
    'Last Month' => (DateTime(today.year, today.month - 1), endOf(DateTime(today.year, today.month, 0))),
    'This Quarter' => (DateTime(today.year, q), endOf(DateTime(today.year, q + 3, 0))),
    'Last Quarter' => (DateTime(today.year, q - 3), endOf(DateTime(today.year, q, 0))),
    'This Financial Year' => (DateTime(today.month >= 4 ? today.year : today.year - 1, 4), endOf(DateTime(today.month >= 4 ? today.year + 1 : today.year, 4, 0))),
    'All Time' => (DateTime(2000), endOf(DateTime(today.year + 5, 12, 31))),
    'Custom Range' => (from ?? DateTime(today.year, today.month), endOf(to ?? today)),
    _ => (DateTime(today.year, today.month), endOf(DateTime(today.year, today.month + 1, 0))),
  };
}

/// The period of the same length just before [range], for "compare to previous period".
(DateTime, DateTime) previousRange((DateTime, DateTime) range) {
  final (from, to) = range;
  final days = DateTime(to.year, to.month, to.day).difference(DateTime(from.year, from.month, from.day)).inDays + 1;
  final prevTo = DateTime(from.year, from.month, from.day - 1, 23, 59, 59);
  return (DateTime(from.year, from.month, from.day - days), prevTo);
}

// ---------------------------------------------------------------------------------------------------------------
// Report definitions

/// A report filter beyond period and salesperson: "Stage", "Source", "Priority" and so on.
class ReportFilter {
  const ReportFilter(this.label, this.allLabel, this.valueOf, this.options);
  final String label;
  final String allLabel;
  final String? Function(Rec r) valueOf;
  final List<String> Function(WidgetRef ref) options;
}

/// A summary figure: its label and how to compute and show it from the rows.
class ReportFigure {
  const ReportFigure(this.label, this.value, {this.format = _count, this.higherIsBetter = true});
  final String label;
  final num Function(WidgetRef ref, List<Rec> rows) value;
  final String Function(num) format;
  final bool higherIsBetter;
}

String _count(num v) => NumberFormat.decimalPattern('en_IN').format(v.round());
String _pct(num v) => '${v.round()}%';

/// A chart: rows grouped by [groupOf] (or by day / month when [byTime]), each group's [measure] summed.
class ReportChart {
  const ReportChart(this.title, {this.groupOf, this.measure, this.money = false, this.byTime = false, this.drillLabel});
  final String title;
  final String? Function(WidgetRef ref, Rec r)? groupOf;
  final num Function(Rec r)? measure;
  final bool money;
  final bool byTime;

  /// The detail table can be narrowed to one bar: "Stage: Negotiation".
  final String? drillLabel;
}

/// A detail-table column.
class ReportColumn {
  const ReportColumn(this.header, this.value);
  final String header;
  final String Function(WidgetRef ref, Rec r) value;
}

class ReportSpec {
  const ReportSpec({required this.rows, required this.dateOf, this.filters = const [], required this.figures, required this.charts, required this.columns, this.dateLabel = 'Date'});

  /// Every row the report can show (each tagged with its module in `_m`), before period and filters.
  final List<Rec> Function(WidgetRef ref) rows;
  final DateTime? Function(Rec r) dateOf;
  final String dateLabel;
  final List<ReportFilter> filters;
  final List<ReportFigure> figures;
  final List<ReportChart> charts;
  final List<ReportColumn> columns;
}

/// One card in the gallery. With a [spec] it opens the report page at `report/<id>`; without, the existing report
/// screen whose route is [id].
class ReportTemplate {
  const ReportTemplate(this.id, this.name, this.description, this.group, this.icon, this.color, this.art, {this.spec, this.section = 'Reports'});
  final String id;
  final String name;
  final String description;
  final String group;
  final IconData icon;
  final Color color;
  final String art;
  final ReportSpec? spec;

  /// The sidebar section a role must see to use this report.
  final String section;
}

List<Rec> _tag(WidgetRef ref, String module, [bool Function(Rec)? where]) =>
    [for (final r in ref.watch(recordsProvider(module))) if (where == null || where(r)) {...r, '_m': module}];

num _amount(Rec r) => (r['amount'] as num?) ?? 0;
num _sum(List<Rec> rows, num Function(Rec) f) => rows.fold<num>(0, (a, r) => a + f(r));
String _d(Object? v) => v is DateTime ? dateFmt.format(v) : '';
String? _owner(WidgetRef ref, Rec r) => r['ownerId'] == null ? 'Unassigned' : titleOf(ref, 'users', r['ownerId']);
String _company(WidgetRef ref, Rec r) => r['accountId'] != null ? titleOf(ref, 'accounts', r['accountId']) : '${r['accountName'] ?? ''}';
List<String> _optionsOf(String module, String key) => moduleById[module]!.fields.firstWhere((f) => f.key == key).options;
const _activityKinds = {'calls': 'Call', 'meetings': 'Meeting', 'tasks': 'Task'};

/// Each row tagged with its territory's name: its own, or its company's.
List<Rec> _withTerritory(WidgetRef ref, List<Rec> rows) {
  final names = {for (final t in ref.watch(recordsProvider('territories'))) t['id']: '${t['name']}'};
  final ofAccount = {for (final a in ref.watch(recordsProvider('accounts'))) a['id']: a['territoryId']};
  return [for (final r in rows) {...r, '_territory': names[r['territoryId'] ?? ofAccount[r['accountId']]] ?? 'No territory'}];
}

final _territoryFilter = ReportFilter(
    'Territory', 'All territories', (r) => r['_territory'] as String?, (ref) => [for (final t in ref.watch(recordsProvider('territories'))) '${t['name']}', 'No territory']);

/// One row per product line of the won deals, carrying the deal's date, owner and company.
List<Rec> _soldLines(WidgetRef ref) {
  final category = {for (final p in ref.watch(recordsProvider('products'))) p['id']: p['category']};
  return [
    for (final o in ref.watch(recordsProvider('opportunities')))
      if (o['stage'] == 'Won')
        for (final l in itemsOf(o))
          {
            ...l, 'id': o['id'], '_m': 'opportunities', 'deal': o['name'], 'accountId': o['accountId'], 'ownerId': o['ownerId'], 'closeDate': o['closeDate'],
            'category': category[l['productId']] ?? 'Other', 'net': lineNet(l),
          },
  ];
}

final reportTemplates = <ReportTemplate>[
  // Sales
  ReportTemplate('pipeline', 'Sales Pipeline Report', 'Open deals by stage, salesperson and expected close month, with value and next steps.', 'Sales',
      Icons.view_kanban_outlined, AppColors.blue600, 'kanban', section: 'Deals',
      spec: ReportSpec(
        rows: (ref) => _withTerritory(ref, _tag(ref, 'opportunities', isOpenDeal)),
        dateOf: (r) => r['closeDate'] as DateTime?,
        dateLabel: 'Expected close',
        filters: [
          ReportFilter('Stage', 'All stages', (r) => '${r['stage']}', (ref) => [for (final s in ref.watch(stagesProvider).keys) if (s != 'Won' && s != 'Lost') s]),
          ReportFilter('Lead source', 'All sources', (r) => r['source'] as String?, (_) => sources),
          _territoryFilter,
        ],
        figures: [
          ReportFigure('Open deals', (ref, rows) => rows.length),
          ReportFigure('Open value', (ref, rows) => _sum(rows, _amount), format: moneyShort),
          ReportFigure('Expected revenue', (ref, rows) => _sum(rows, (r) => _amount(r) * ((r['probability'] as num?) ?? 0) / 100), format: moneyShort),
          ReportFigure('Average deal', (ref, rows) => rows.isEmpty ? 0 : _sum(rows, _amount) / rows.length, format: moneyShort),
          ReportFigure('No next step', (ref, rows) => rows.where((r) => nextStepProblem(r) != null).length, higherIsBetter: false),
        ],
        charts: [
          ReportChart('Value by Stage', groupOf: (ref, r) => '${r['stage']}', measure: _amount, money: true, drillLabel: 'Stage'),
          const ReportChart('Value by Salesperson', groupOf: _owner, measure: _amount, money: true, drillLabel: 'Salesperson'),
          const ReportChart('Value by Expected Close', byTime: true, measure: _amount, money: true),
          ReportChart('Value by Lead Source', groupOf: (ref, r) => r['source'] as String? ?? 'Not set', measure: _amount, money: true, drillLabel: 'Lead source'),
        ],
        columns: [
          ReportColumn('Deal', (ref, r) => '${r['name']}'),
          const ReportColumn('Company', _company),
          ReportColumn('Stage', (ref, r) => '${r['stage']}'),
          ReportColumn('Amount', (ref, r) => money(_amount(r))),
          ReportColumn('Expected close', (ref, r) => _d(r['closeDate'])),
          ReportColumn('Salesperson', (ref, r) => _owner(ref, r)!),
          ReportColumn('Next step', (ref, r) => '${r['nextStep'] ?? '—'}'),
        ],
      )),
  ReportTemplate('won', 'Won Deals Report', 'Revenue won by month, salesperson, lead source and company.', 'Sales', Icons.emoji_events_outlined, AppColors.green, 'payroll',
      section: 'Deals',
      spec: ReportSpec(
        rows: (ref) => _withTerritory(ref, _tag(ref, 'opportunities', (o) => o['stage'] == 'Won')),
        dateOf: (r) => r['closeDate'] as DateTime?,
        dateLabel: 'Won on',
        filters: [ReportFilter('Lead source', 'All sources', (r) => r['source'] as String?, (_) => sources), _territoryFilter],
        figures: [
          ReportFigure('Deals won', (ref, rows) => rows.length),
          ReportFigure('Revenue won', (ref, rows) => _sum(rows, _amount), format: moneyShort),
          ReportFigure('Average deal', (ref, rows) => rows.isEmpty ? 0 : _sum(rows, _amount) / rows.length, format: moneyShort),
          ReportFigure('Biggest deal', (ref, rows) => rows.fold<num>(0, (a, r) => _amount(r) > a ? _amount(r) : a), format: moneyShort),
        ],
        charts: [
          const ReportChart('Revenue by Month', byTime: true, measure: _amount, money: true),
          const ReportChart('Revenue by Salesperson', groupOf: _owner, measure: _amount, money: true, drillLabel: 'Salesperson'),
          ReportChart('Revenue by Lead Source', groupOf: (ref, r) => r['source'] as String? ?? 'Not set', measure: _amount, money: true, drillLabel: 'Lead source'),
          ReportChart('Revenue by Territory', groupOf: (ref, r) => r['_territory'] as String?, measure: _amount, money: true, drillLabel: 'Territory'),
        ],
        columns: [
          ReportColumn('Deal', (ref, r) => '${r['name']}'),
          const ReportColumn('Company', _company),
          ReportColumn('Amount', (ref, r) => money(_amount(r))),
          ReportColumn('Won on', (ref, r) => _d(r['closeDate'])),
          ReportColumn('Salesperson', (ref, r) => _owner(ref, r)!),
          ReportColumn('Lead source', (ref, r) => '${r['source'] ?? '—'}'),
        ],
      )),
  ReportTemplate('productSales', 'Product Sales Report', 'Units and revenue for each product and category, from the products on won deals.', 'Sales',
      Icons.inventory_2_outlined, AppColors.teal, 'payslip', section: 'Deals',
      spec: ReportSpec(
        rows: _soldLines,
        dateOf: (r) => r['closeDate'] as DateTime?,
        dateLabel: 'Won on',
        filters: [ReportFilter('Category', 'All categories', (r) => r['category'] as String?, (_) => productCategories)],
        figures: [
          ReportFigure('Revenue', (ref, rows) => _sum(rows, (r) => r['net'] as num), format: moneyShort),
          ReportFigure('Units sold', (ref, rows) => _sum(rows, (r) => (r['qty'] as num?) ?? 0)),
          ReportFigure('Products sold', (ref, rows) => {for (final r in rows) r['productId']}.length),
          ReportFigure('Average discount', (ref, rows) {
            final gross = _sum(rows, lineGross);
            return gross == 0 ? 0 : (gross - _sum(rows, (r) => r['net'] as num)) * 100 / gross;
          }, format: _pct, higherIsBetter: false),
        ],
        charts: [
          ReportChart('Revenue by Product', groupOf: (ref, r) => '${r['name']}', measure: (r) => r['net'] as num, money: true, drillLabel: 'Product'),
          ReportChart('Revenue by Category', groupOf: (ref, r) => r['category'] as String?, measure: (r) => r['net'] as num, money: true, drillLabel: 'Category'),
          ReportChart('Revenue by Month', byTime: true, measure: (r) => r['net'] as num, money: true),
          ReportChart('Revenue by Salesperson', groupOf: _owner, measure: (r) => r['net'] as num, money: true, drillLabel: 'Salesperson'),
        ],
        columns: [
          ReportColumn('Product', (ref, r) => '${r['name']}'),
          ReportColumn('Deal', (ref, r) => '${r['deal']}'),
          const ReportColumn('Company', _company),
          ReportColumn('Qty', (ref, r) => _count((r['qty'] as num?) ?? 0)),
          ReportColumn('Unit price', (ref, r) => money((r['price'] as num?) ?? 0)),
          ReportColumn('Discount', (ref, r) => '${r['discount'] ?? 0}%'),
          ReportColumn('Amount', (ref, r) => money(r['net'] as num)),
          ReportColumn('Won on', (ref, r) => _d(r['closeDate'])),
        ],
      )),
  const ReportTemplate('forecast', 'Revenue Forecast', 'Open deals by expected close month, and how much is likely to close.', 'Sales', Icons.balance_outlined, AppColors.purple, 'donut',
      section: 'Deals'),
  const ReportTemplate('lostDeals', 'Lost Deal Analysis', 'Why deals were lost, by reason, value and stage.', 'Sales', Icons.trending_down, AppColors.red, 'risk', section: 'Deals'),
  const ReportTemplate('funnel', 'Sales Funnel & Conversion', 'How many leads become deals and how many deals are won.', 'Sales', Icons.filter_alt_outlined, AppColors.teal, 'chart',
      section: 'Deals'),
  const ReportTemplate('people', 'Salespeople & Targets', 'Each salesperson against their monthly revenue and activity targets.', 'Sales', Icons.track_changes, AppColors.amber,
      'performance', section: 'Deals'),

  // Leads and marketing
  ReportTemplate('leads', 'Lead Report', 'New leads by status, source and salesperson, and how many converted.', 'Leads & Marketing', Icons.person_add_alt_outlined,
      AppColors.blue600, 'recruit', section: 'Leads',
      spec: ReportSpec(
        rows: (ref) => _withTerritory(ref, _tag(ref, 'leads')),
        dateOf: (r) => r['createdAt'] as DateTime?,
        dateLabel: 'Created',
        filters: [
          ReportFilter('Status', 'All statuses', (r) => r['status'] as String?, (_) => _optionsOf('leads', 'status')),
          ReportFilter('Source', 'All sources', (r) => r['source'] as String?, (_) => sources),
          _territoryFilter,
        ],
        figures: [
          ReportFigure('New leads', (ref, rows) => rows.length),
          ReportFigure('Converted', (ref, rows) => rows.where((r) => r['status'] == 'Converted').length),
          ReportFigure('Conversion rate', (ref, rows) => rows.isEmpty ? 0 : rows.where((r) => r['status'] == 'Converted').length * 100 / rows.length, format: _pct),
          ReportFigure('Expected value', (ref, rows) => _sum(rows, _amount), format: moneyShort),
          ReportFigure('Hot leads', (ref, rows) => rows.where((r) => leadScore(r) >= 60).length),
        ],
        charts: [
          ReportChart('Leads by Status', groupOf: (ref, r) => choiceLabel(r['status']), drillLabel: 'Status'),
          ReportChart('Leads by Source', groupOf: (ref, r) => r['source'] as String? ?? 'Not set', drillLabel: 'Source'),
          const ReportChart('Leads by Salesperson', groupOf: _owner, drillLabel: 'Salesperson'),
          const ReportChart('New Leads over Time', byTime: true),
        ],
        columns: [
          ReportColumn('Name', (ref, r) => '${r['name']}'),
          const ReportColumn('Company', _company),
          ReportColumn('Status', (ref, r) => choiceLabel(r['status'])),
          ReportColumn('Source', (ref, r) => '${r['source'] ?? '—'}'),
          ReportColumn('Expected value', (ref, r) => money(_amount(r))),
          ReportColumn('Salesperson', (ref, r) => _owner(ref, r)!),
          ReportColumn('Created', (ref, r) => _d(r['createdAt'])),
        ],
      )),
  const ReportTemplate('sourceReport', 'Lead Source Report', 'Volume, conversion and revenue for each lead source.', 'Leads & Marketing', Icons.hub_outlined, AppColors.cyan, 'chart',
      section: 'Leads'),
  ReportTemplate('campaigns', 'Campaign Report', 'Budget, revenue, return and leads created for each campaign.', 'Leads & Marketing', Icons.campaign_outlined, AppColors.pink,
      'envelope', section: 'Campaigns',
      spec: ReportSpec(
        rows: (ref) => _tag(ref, 'campaigns'),
        dateOf: (r) => r['date'] as DateTime?,
        dateLabel: 'Start date',
        filters: [
          ReportFilter('Status', 'All statuses', (r) => r['status'] as String?, (_) => _optionsOf('campaigns', 'status')),
          ReportFilter('Type', 'All types', (r) => r['type'] as String?, (_) => _optionsOf('campaigns', 'type')),
        ],
        figures: [
          ReportFigure('Campaigns', (ref, rows) => rows.length),
          ReportFigure('Budget', (ref, rows) => _sum(rows, (r) => (r['budget'] as num?) ?? 0), format: moneyShort, higherIsBetter: false),
          ReportFigure('Revenue', (ref, rows) => _sum(rows, (r) => (r['revenue'] as num?) ?? 0), format: moneyShort),
          ReportFigure('Leads created', (ref, rows) => _sum(rows, (r) => (r['leadsCreated'] as num?) ?? 0)),
        ],
        charts: [
          ReportChart('Revenue by Campaign', groupOf: (ref, r) => '${r['name']}', measure: (r) => (r['revenue'] as num?) ?? 0, money: true, drillLabel: 'Campaign'),
          ReportChart('Leads Created by Type', groupOf: (ref, r) => r['type'] as String? ?? 'Not set', measure: (r) => (r['leadsCreated'] as num?) ?? 0, drillLabel: 'Type'),
          ReportChart('Budget by Status', groupOf: (ref, r) => r['status'] as String? ?? 'Not set', measure: (r) => (r['budget'] as num?) ?? 0, money: true, drillLabel: 'Status'),
        ],
        columns: [
          ReportColumn('Campaign', (ref, r) => '${r['name']}'),
          ReportColumn('Type', (ref, r) => '${r['type'] ?? '—'}'),
          ReportColumn('Status', (ref, r) => '${r['status'] ?? '—'}'),
          ReportColumn('Start', (ref, r) => _d(r['date'])),
          ReportColumn('Budget', (ref, r) => money((r['budget'] as num?) ?? 0)),
          ReportColumn('Revenue', (ref, r) => money((r['revenue'] as num?) ?? 0)),
          ReportColumn('Leads', (ref, r) => '${r['leadsCreated'] ?? 0}'),
        ],
      )),
  const ReportTemplate('acquisition', 'Customer Acquisition', 'New leads and new companies added each month.', 'Leads & Marketing', Icons.apartment_outlined, AppColors.teal, 'store',
      section: 'Customers'),

  // Activities
  ReportTemplate('activities', 'Activity Report', 'Calls, meetings and tasks by salesperson and type, with call outcomes and talk time.', 'Activities',
      Icons.event_available_outlined, AppColors.purple, 'chatcal', section: 'My work',
      spec: ReportSpec(
        rows: (ref) => [for (final m in _activityKinds.keys) ..._tag(ref, m)],
        dateOf: (r) => r['date'] as DateTime?,
        filters: [
          ReportFilter('Type', 'All types', (r) => _activityKinds[r['_m']], (_) => _activityKinds.values.toList()),
          ReportFilter('Status', 'All statuses', (r) => r['status'] as String?, (_) => const ['Planned', 'Held', 'Not Held', 'Not Started', 'Started', 'Completed', 'Canceled']),
        ],
        figures: [
          ReportFigure('Calls made', (ref, rows) => rows.where((r) => r['_m'] == 'calls' && r['status'] == 'Held').length),
          ReportFigure('Meetings held', (ref, rows) => rows.where((r) => r['_m'] == 'meetings' && r['status'] == 'Held').length),
          ReportFigure('Tasks done', (ref, rows) => rows.where((r) => r['_m'] == 'tasks' && r['status'] == 'Completed').length),
          ReportFigure('Talk time (min)', (ref, rows) => _sum(rows.where((r) => r['_m'] == 'calls' && r['status'] == 'Held').toList(), (r) => (r['duration'] as num?) ?? 0)),
          ReportFigure('Still open', (ref, rows) => rows.where((r) => const ['Planned', 'Not Started', 'Started'].contains(r['status'])).length, higherIsBetter: false),
        ],
        charts: [
          const ReportChart('Activities by Salesperson', groupOf: _owner, drillLabel: 'Salesperson'),
          ReportChart('Activities by Type', groupOf: (ref, r) => _activityKinds[r['_m']], drillLabel: 'Type'),
          ReportChart('Call Outcomes', groupOf: (ref, r) => r['_m'] == 'calls' && r['status'] == 'Held' ? '${r['outcome'] ?? 'Not set'}' : null, drillLabel: 'Outcome'),
          const ReportChart('Activities over Time', byTime: true),
        ],
        columns: [
          ReportColumn('Type', (ref, r) => _activityKinds[r['_m']]!),
          ReportColumn('Subject', (ref, r) => '${r['name']}'),
          ReportColumn('Status', (ref, r) => '${r['status'] ?? '—'}'),
          ReportColumn('When', (ref, r) => _d(r['date'])),
          ReportColumn('Related to', (ref, r) => r['leadId'] != null ? 'Lead: ${titleOf(ref, 'leads', r['leadId'])}' : _company(ref, r)),
          ReportColumn('Salesperson', (ref, r) => _owner(ref, r)!),
        ],
      )),

  // Customer service
  ReportTemplate('cases', 'Case & SLA Report', 'Cases by priority, status and type, with SLA met and customer satisfaction.', 'Customer Service', Icons.support_agent_outlined,
      AppColors.red, 'shield', section: 'Customer Service',
      spec: ReportSpec(
        rows: (ref) => _tag(ref, 'cases'),
        dateOf: (r) => r['createdAt'] as DateTime?,
        dateLabel: 'Opened',
        filters: [
          ReportFilter('Status', 'All statuses', (r) => r['status'] as String?, (_) => _optionsOf('cases', 'status')),
          ReportFilter('Priority', 'All priorities', (r) => r['priority'] as String?, (_) => _optionsOf('cases', 'priority')),
          ReportFilter('Type', 'All types', (r) => r['type'] as String?, (_) => _optionsOf('cases', 'type')),
        ],
        figures: [
          ReportFigure('Cases opened', (ref, rows) => rows.length, higherIsBetter: false),
          ReportFigure('Closed', (ref, rows) => rows.where((r) => closedCaseStatuses.contains(r['status'])).length),
          ReportFigure('Still open', (ref, rows) => rows.where((r) => !closedCaseStatuses.contains(r['status'])).length, higherIsBetter: false),
          ReportFigure('SLA met', (ref, rows) {
            final closed = rows.where((r) => closedCaseStatuses.contains(r['status'])).toList();
            if (closed.isEmpty) return 0;
            return closed.where((c) {
                  final s = slaOf(ref, c);
                  return s?.response.state == SlaState.met && s?.resolution.state == SlaState.met;
                }).length *
                100 /
                closed.length;
          }, format: _pct),
          ReportFigure('Satisfied', (ref, rows) {
            final rated = rows.where((r) => r['satisfaction'] != null).toList();
            return rated.isEmpty ? 0 : rated.where((r) => r['satisfaction'] == 'Satisfied').length * 100 / rated.length;
          }, format: _pct),
        ],
        charts: [
          ReportChart('Cases by Priority', groupOf: (ref, r) => r['priority'] as String? ?? 'Not set', drillLabel: 'Priority'),
          ReportChart('Cases by Status', groupOf: (ref, r) => r['status'] as String? ?? 'Not set', drillLabel: 'Status'),
          ReportChart('Cases by Type', groupOf: (ref, r) => r['type'] as String? ?? 'Not set', drillLabel: 'Type'),
          const ReportChart('Cases by Owner', groupOf: _owner, drillLabel: 'Owner'),
        ],
        columns: [
          ReportColumn('Number', (ref, r) => '${r['number'] ?? ''}'),
          ReportColumn('Subject', (ref, r) => '${r['name']}'),
          const ReportColumn('Company', _company),
          ReportColumn('Priority', (ref, r) => '${r['priority'] ?? '—'}'),
          ReportColumn('Status', (ref, r) => '${r['status'] ?? '—'}'),
          ReportColumn('Opened', (ref, r) => _d(r['createdAt'])),
          ReportColumn('Owner', (ref, r) => _owner(ref, r)!),
          ReportColumn('SLA', (ref, r) => slaBadge(slaOf(ref, r))?.$1 ?? '—'),
        ],
      )),

  // Custom
  const ReportTemplate('reports', 'Custom Report Builder', 'Pick a record type, a measure and a grouping to build your own report.', 'Custom', Icons.tune, AppColors.indigo, 'files'),
];

ReportTemplate? reportTemplateById(String? id) => reportTemplates.where((t) => t.id == id).firstOrNull;

/// "report" is the gallery; `report/<id>` a report page.
Widget reportScreenFor(String? id) {
  final t = reportTemplateById(id);
  if (t?.spec == null) return const ReportsGallery();
  return ReportView(key: ValueKey('report-$id'), template: t!);
}

String reportRoute(ReportTemplate t) => t.spec != null ? 'report/${t.id}' : t.id;

// ---------------------------------------------------------------------------------------------------------------
// Gallery

class ReportsGallery extends ConsumerWidget {
  const ReportsGallery({super.key});

  static const _groups = ['Sales', 'Leads & Marketing', 'Activities', 'Customer Service', 'Custom'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(roleProvider);
    final go = ref.read(routeProvider.notifier).go;
    final shown = [for (final t in reportTemplates) if (role.sees(t.section)) t];
    final phone = context.isPhone;

    Widget card(ReportTemplate t) => AppCard(
          onTap: () => go(reportRoute(t)),
          semanticLabel: 'Open ${t.name}',
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            IllustrationBadge(icon: t.icon, color: t.color, art: t.art, size: 54),
            const SizedBox(height: 12),
            Text(t.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(t.description, style: TextStyle(fontSize: 13, color: AppColors.textSoft)),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: () => go(reportRoute(t)), icon: const Icon(Icons.bar_chart_outlined, size: 15), label: const Text('Generate')),
          ]),
        );

    Widget row(ReportTemplate t) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: AppCard(
            onTap: () => go(reportRoute(t)),
            semanticLabel: 'Open ${t.name}',
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(children: [
              IllustrationBadge(icon: t.icon, color: t.color, art: t.art, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(t.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.textSoft)),
                ]),
              ),
              Icon(Icons.chevron_right, color: AppColors.textFaint),
            ]),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(
        title: 'Reports & Analytics',
        subtitle: '${shown.length} ready-made reports for sales, leads, activities and customer service, each with its own filters, charts and export.',
      ),
      const HelpBanner(id: 'reports', text: 'Pick a report and press Generate. Every report has the same filters: a period, a salesperson and its own filters, with "Compare to previous period". Click a bar to narrow the detail table.'),
      for (final g in _groups)
        if (shown.any((t) => t.group == g)) ...[
          SectionTitleText(g),
          if (phone)
            Column(children: [for (final t in shown.where((t) => t.group == g)) row(t)])
          else
            ResponsiveGrid(columns: 4, collapsedColumns: 2, collapseBreakpoint: 900, equalHeight: true, children: [for (final t in shown.where((t) => t.group == g)) card(t)]),
        ],
      const SectionTitleText('Scheduled Reports'),
      const ScheduledReportsCard(),
    ]);
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Report page

class ReportView extends ConsumerStatefulWidget {
  const ReportView({super.key, required this.template});
  final ReportTemplate template;

  @override
  ConsumerState<ReportView> createState() => _ReportViewState();
}

class _ReportViewState extends ConsumerState<ReportView> {
  String _period = 'This Financial Year';
  DateTime? _from, _to;
  String? _owner;
  final _filters = <String, String?>{};
  bool _compare = false;

  /// A chart bar the table is narrowed to: (chart, label shown, group value).
  (ReportChart, String)? _drill;

  ReportSpec get _spec => widget.template.spec!;

  List<Rec> _rowsIn((DateTime, DateTime) range, List<Rec> all) {
    final (from, to) = range;
    return [
      for (final r in all)
        if (_inRange(_spec.dateOf(r), from, to) &&
            (_owner == null || r['ownerId'] == _owner) &&
            _spec.filters.every((f) => _filters[f.label] == null || f.valueOf(r) == _filters[f.label]))
          r,
    ];
  }

  static bool _inRange(DateTime? d, DateTime from, DateTime to) => d != null && !d.isBefore(from) && !d.isAfter(to);

  /// Groups for a chart: label -> summed measure, biggest first (time charts in date order).
  Map<String, num> _group(ReportChart c, List<Rec> rows, (DateTime, DateTime) range) {
    if (c.byTime) {
      final (from, to) = range;
      final data = rows.where((r) => _spec.dateOf(r) != null).toList();
      if (data.isEmpty) return {};
      // Short periods by day, longer ones by month (the last 12 months that have data for "All Time").
      final first = _period == 'All Time' ? data.map((r) => _spec.dateOf(r)!).reduce((a, b) => a.isBefore(b) ? a : b) : from;
      final last = _period == 'All Time' ? data.map((r) => _spec.dateOf(r)!).reduce((a, b) => a.isAfter(b) ? a : b) : to;
      final days = last.difference(first).inDays;
      final out = <String, num>{};
      if (days <= 31) {
        for (var d = DateTime(first.year, first.month, first.day); !d.isAfter(last); d = DateTime(d.year, d.month, d.day + 1)) {
          out['${d.day}'] = 0;
        }
        for (final r in data) {
          final d = _spec.dateOf(r)!;
          out['${d.day}'] = (out['${d.day}'] ?? 0) + (c.measure?.call(r) ?? 1);
        }
      } else {
        var m = DateTime(first.year, first.month);
        final end = DateTime(last.year, last.month);
        final months = <DateTime>[];
        while (!m.isAfter(end)) {
          months.add(m);
          m = DateTime(m.year, m.month + 1);
        }
        for (final mo in months.length > 12 ? months.sublist(months.length - 12) : months) {
          out[DateFormat('MMM').format(mo)] = 0;
        }
        for (final r in data) {
          final key = DateFormat('MMM').format(_spec.dateOf(r)!);
          if (out.containsKey(key)) out[key] = out[key]! + (c.measure?.call(r) ?? 1);
        }
      }
      return out;
    }
    final out = <String, num>{};
    for (final r in rows) {
      final g = c.groupOf!(ref, r);
      if (g == null) continue;
      out[g] = (out[g] ?? 0) + (c.measure?.call(r) ?? 1);
    }
    final sorted = out.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return {for (final e in sorted.take(8)) e.key: e.value};
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.template;
    final go = ref.read(routeProvider.notifier).go;
    final all = _spec.rows(ref);
    final range = periodRange(_period, from: _from, to: _to);
    final rows = _rowsIn(range, all);
    final prev = _compare ? _rowsIn(previousRange(range), all) : null;
    final drill = _drill;
    final table = drill == null ? rows : rows.where((r) => drill.$1.groupOf!(ref, r) == drill.$2).toList();
    final users = ref.watch(recordsProvider('users')).where((u) => u['status'] != 'Inactive').toList();
    final (from, to) = range;
    final periodText = _period == 'All Time' ? 'All time' : '${dateFmt.format(from)} to ${dateFmt.format(to)}';

    void export() {
      downloadCsv('${t.id}_report', [for (final c in _spec.columns) c.header], [
        for (final r in table) [for (final c in _spec.columns) c.value(ref, r)],
      ]);
      ToastService.success(context, 'Exported ${table.length} rows.');
    }

    Widget dropdown<T>(String label, double width, T value, Map<T, String> options, ValueChanged<T> onChanged) => SizedBox(
          width: width,
          child: DropdownButtonFormField<T>(
            key: ValueKey('$label-$value'),
            initialValue: value,
            isExpanded: true,
            decoration: InputDecoration(labelText: label, isDense: true),
            items: [for (final e in options.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() {
              onChanged(v as T);
              _drill = null;
            }),
          ),
        );

    Future<void> pickDate(bool start) async {
      final now = DateTime.now();
      final d = await showDatePicker(context: context, initialDate: (start ? _from : _to) ?? now, firstDate: DateTime(2015), lastDate: DateTime(now.year + 3));
      if (d != null) setState(() => start ? _from = d : _to = d);
    }

    final filterBar = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.card, border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(10)),
      child: LayoutBuilder(builder: (context, c) {
        final phone = c.maxWidth < kPhoneBreakpoint - 28;
        double w(double desktop) => phone ? (c.maxWidth - 10) / 2 : desktop;
        return Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          dropdown<String>('View', w(210), _period, {for (final p in reportPeriods) p: p}, (v) => _period = v),
          if (_period == 'Custom Range') ...[
            SizedBox(width: w(150), child: OutlinedButton.icon(onPressed: () => pickDate(true), icon: const Icon(Icons.event, size: 16), label: Text(_from == null ? 'From' : dateFmt.format(_from!)))),
            SizedBox(width: w(150), child: OutlinedButton.icon(onPressed: () => pickDate(false), icon: const Icon(Icons.event, size: 16), label: Text(_to == null ? 'To' : dateFmt.format(_to!)))),
          ],
          dropdown<String?>('Salesperson', w(180), _owner, {null: 'All salespeople', for (final u in users) u['id'] as String: '${u['name']}'}, (v) => _owner = v),
          for (final f in _spec.filters)
            dropdown<String?>(f.label, w(170), _filters[f.label], {null: f.allLabel, for (final o in f.options(ref)) o: choiceLabel(o)}, (v) => _filters[f.label] = v),
          InkWell(
            onTap: () => setState(() => _compare = !_compare),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Checkbox(value: _compare, semanticLabel: 'Compare to previous period', onChanged: (v) => setState(() => _compare = v ?? false), visualDensity: VisualDensity.compact),
                Text('Compare to previous period', style: TextStyle(fontSize: 13, color: AppColors.textSoft)),
              ]),
            ),
          ),
        ]);
      }),
    );

    Widget figure(ReportFigure f) {
      final now = f.value(ref, rows);
      final before = prev == null ? null : f.value(ref, prev);
      final change = before == null || before == 0 ? null : (now - before) * 100 / before;
      final good = change == null ? null : (change >= 0) == f.higherIsBetter;
      return AppCard(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(f.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.textSoft, fontWeight: FontWeight.w500)),
          const SizedBox(height: 6),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(f.format(now), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: AppColors.text))),
          if (before != null) ...[
            const SizedBox(height: 4),
            Row(children: [
              Flexible(child: Text('Prev: ${f.format(before)}', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.textFaint))),
              if (change != null && change.round() != 0) ...[
                const SizedBox(width: 6),
                statusPill('${change > 0 ? '▲' : '▼'} ${change.abs().round()}%', good! ? AppColors.green : AppColors.red),
              ],
            ]),
          ],
        ]),
      );
    }

    Widget chart(ReportChart c) {
      final data = _group(c, rows, range);
      final total = data.values.fold<num>(0, (a, b) => a + b);
      final fmt = c.money ? moneyShort : _count;
      final peak = data.values.fold<num>(0, (a, b) => b > a ? b : a);
      return DashboardCard(
        title: c.title,
        hint: data.isEmpty ? null : 'Total ${fmt(total)}',
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: c.byTime
            ? SimpleBarChart(
                values: [for (final v in data.values) peak == 0 ? 0 : (v / peak * 100).round()],
                labels: data.keys.toList(),
                emptyMessage: 'Nothing in this period',
              )
            : data.isEmpty
                ? Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text('Nothing in this period.', style: TextStyle(color: AppColors.textFaint)))
                : BarList(data: data, format: fmt, onTap: c.drillLabel == null ? null : (g) => setState(() => _drill = (c, g))),
      );
    }

    final cols = _spec.columns;
    final shown = table.take(100).toList();
    final detail = DashboardCard(
      title: '${t.name} — Detail (${table.length})',
      hint: table.length > shown.length ? 'Showing the first ${shown.length}; Export CSV has all' : null,
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
      child: table.isEmpty
          ? Padding(padding: const EdgeInsets.all(16), child: Text('No records match these filters.', style: TextStyle(color: AppColors.textFaint)))
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                showCheckboxColumn: false,
                headingRowHeight: 44,
                dataRowMinHeight: 44,
                dataRowMaxHeight: 52,
                headingTextStyle: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textSoft),
                columns: [for (final c in cols) DataColumn(label: Text(c.header))],
                rows: [
                  for (final r in shown)
                    DataRow(
                      onSelectChanged: (_) => go('${r['_m']}/${r['id']}'),
                      cells: [for (final (i, c) in cols.indexed) DataCell(Text(c.value(ref, r), style: TextStyle(fontSize: 13, fontWeight: i == 0 ? FontWeight.w600 : FontWeight.w400)))],
                    ),
                ],
              ),
            ),
    );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(
        title: t.name,
        subtitle: 'Viewing $periodText ($_period) · by ${_spec.dateLabel.toLowerCase()}',
        actions: [
          if (ref.watch(roleProvider).write)
            OutlinedButton.icon(onPressed: () => scheduleReport(context, ref, t, _period), icon: const Icon(Icons.schedule_send_outlined, size: 15), label: const Text('Schedule')),
          OutlinedButton.icon(onPressed: table.isEmpty ? null : export, icon: const Icon(Icons.download_outlined, size: 15), label: const Text('Export CSV')),
        ],
      ),
      filterBar,
      const SizedBox(height: 16),
      LayoutBuilder(builder: (context, c) {
        final perRow = c.maxWidth < kPhoneBreakpoint ? 2 : (c.maxWidth / 210).floor().clamp(2, _spec.figures.length);
        return ResponsiveGrid(columns: perRow, phoneColumns: 2, equalHeight: true, spacing: 12, children: [for (final f in _spec.figures) figure(f)]);
      }),
      const SizedBox(height: 20),
      ResponsiveGrid(columns: 2, collapsedColumns: 1, collapseBreakpoint: 760, equalHeight: true, children: [for (final c in _spec.charts) chart(c)]),
      const SizedBox(height: 20),
      if (drill != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: InputChip(label: Text('${drill.$1.drillLabel}: ${drill.$2}'), onDeleted: () => setState(() => _drill = null), deleteButtonTooltipMessage: 'Show all rows'),
          ),
        ),
      detail,
      const SizedBox(height: 8),
      Text('Demo data: the figures are worked out in the browser from the sample records.', style: TextStyle(fontSize: 12, color: AppColors.textFaint)),
      const SizedBox(height: AppTheme.space2),
    ]);
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Scheduled reports

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _monthDays = ['1st', '15th', 'Last day'];
const _times = ['08:00', '09:00', '10:00', '12:00', '17:00', '18:00'];

String scheduleText(Rec s) => switch (s['frequency']) {
      'Daily' => 'Every day at ${s['time']}',
      'Weekly' => 'Every ${s['day']} at ${s['time']}',
      _ => 'Monthly on the ${'${s['day']}'.toLowerCase()} at ${s['time']}',
    };

/// Has [t] emailed as a CSV every day, week or month, for [period], to the people picked.
Future<void> scheduleReport(BuildContext context, WidgetRef ref, ReportTemplate t, String period) async {
  final users = ref.read(recordsProvider('users')).where((u) => u['active'] != false).toList();
  var frequency = 'Weekly', day = 'Monday', time = '09:00';
  var range = period == 'Custom Range' ? 'This Month' : period;
  final to = <String>{ref.read(meProvider)};
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) {
        Widget pick(String label, String value, List<String> options, ValueChanged<String> on) => SizedBox(
              width: 190,
              child: DropdownButtonFormField<String>(
                key: ValueKey('$label-$value-$frequency'),
                initialValue: value,
                isExpanded: true,
                decoration: InputDecoration(labelText: label, isDense: true),
                items: [for (final o in options) DropdownMenuItem(value: o, child: Text(o))],
                onChanged: (v) => setState(() => on(v!)),
              ),
            );
        return AlertDialog(
          title: Text('Schedule ${t.name}'),
          content: SizedBox(
            width: 480,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Emailed as a CSV file to the people you pick.', style: TextStyle(color: AppColors.textSoft)),
              const SizedBox(height: 14),
              Wrap(spacing: 8, children: [
                for (final f in const ['Daily', 'Weekly', 'Monthly'])
                  ChoiceChip(
                    label: Text(f),
                    selected: frequency == f,
                    onSelected: (_) => setState(() {
                      frequency = f;
                      day = f == 'Monthly' ? _monthDays.first : _weekdays.first;
                    }),
                  ),
              ]),
              const SizedBox(height: 14),
              Wrap(spacing: 10, runSpacing: 12, children: [
                if (frequency == 'Weekly') pick('Day', day, _weekdays, (v) => day = v),
                if (frequency == 'Monthly') pick('Day of the month', day, _monthDays, (v) => day = v),
                pick('Time', time, _times, (v) => time = v),
                pick('Period in the report', range, [for (final p in reportPeriods) if (p != 'Custom Range') p], (v) => range = v),
              ]),
              const SizedBox(height: 14),
              const Text('Send to', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final u in users)
                  FilterChip(
                    label: Text('${u['name']}'),
                    selected: to.contains(u['id']),
                    onSelected: (v) => setState(() => v ? to.add(u['id'] as String) : to.remove(u['id'])),
                  ),
              ]),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: to.isEmpty ? null : () => Navigator.pop(c, true), child: const Text('Schedule')),
          ],
        );
      },
    ),
  );
  if (ok != true || !context.mounted) return;
  final s = {
    'name': t.name, 'reportId': t.id, 'frequency': frequency, 'day': frequency == 'Daily' ? '' : day, 'time': time, 'period': range,
    'recipients': [for (final u in users) if (to.contains(u['id'])) '${u['name']}'].join(', '), 'active': true,
  };
  await ref.read(crmStoreProvider.notifier).save('reportSchedules', s);
  if (context.mounted) ToastService.success(context, 'Scheduled: ${scheduleText(s).toLowerCase()}, to ${to.length} ${to.length == 1 ? 'person' : 'people'}.');
}

/// The reports emailed on a schedule, on the Reports page.
class ScheduledReportsCard extends ConsumerWidget {
  const ScheduledReportsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(recordsProvider('reportSchedules'));
    final write = ref.watch(roleProvider).write;
    final store = ref.read(crmStoreProvider.notifier);
    final go = ref.read(routeProvider.notifier).go;
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
      child: list.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text('Nothing scheduled yet. Open a report and press Schedule to have it emailed every day, week or month.', style: TextStyle(color: AppColors.textFaint)))
          : Column(children: [
              for (final (i, s) in list.indexed)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(border: i == list.length - 1 ? null : Border(bottom: BorderSide(color: AppColors.border))),
                  child: Row(children: [
                    const IllustrationBadge(icon: Icons.schedule_send_outlined, color: AppColors.blue600, art: 'envelope', size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        InkWell(
                          onTap: reportTemplateById('${s['reportId']}') == null ? null : () => go(reportRoute(reportTemplateById('${s['reportId']}')!)),
                          child: Text('${s['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                        Text('${scheduleText(s)} · ${s['period']} · to ${s['recipients']}', style: TextStyle(fontSize: 12.5, color: AppColors.textSoft)),
                        Text(s['lastSent'] == null ? 'Not sent yet' : 'Last sent ${dateTimeFmt.format(s['lastSent'] as DateTime)}', style: TextStyle(fontSize: 12, color: AppColors.textFaint)),
                      ]),
                    ),
                    if (write) ...[
                      TextButton(
                        onPressed: () async {
                          await store.save('reportSchedules', {...s, 'lastSent': DateTime.now()});
                          if (context.mounted) ToastService.success(context, 'Queued for ${s['recipients']}. Emails go out once the CRM is connected to your mail server.');
                        },
                        child: const Text('Send now'),
                      ),
                      Tooltip(
                        message: s['active'] == true ? 'Pause' : 'Resume',
                        child: Switch(value: s['active'] == true, onChanged: (v) => store.save('reportSchedules', {...s, 'active': v})),
                      ),
                      IconButton(
                        tooltip: 'Delete schedule',
                        onPressed: () async {
                          final gone = await store.remove('reportSchedules', {s['id'] as String});
                          if (context.mounted) ToastService.undoable(context, 'Schedule deleted.', () => store.restore('reportSchedules', gone));
                        },
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ]),
                ),
            ]),
    );
  }
}
