import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/breakpoints.dart';
import '../data/insights.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../widgets/responsive_grid.dart';
import '../widgets/section_card.dart';
import '../widgets/stat_card.dart';
import '../widgets/status_badge.dart';
import 'common.dart';
import 'record_detail.dart';

const _tabs = ['Overview', 'Timeline', 'Sales', 'Activities', 'Service', 'Documents', 'ERP'];

/// Customer 360: one account across CRM and the modules that serve it.
class Account360 extends ConsumerStatefulWidget {
  const Account360({super.key, required this.id});
  final String id;

  @override
  ConsumerState<Account360> createState() => _Account360State();
}

class _Account360State extends ConsumerState<Account360> {
  String _tab = 'Overview';

  List<Rec> _mine(String module) => ref.watch(recordsProvider(module)).where((r) => r['accountId'] == widget.id).toList();

  @override
  Widget build(BuildContext context) {
    final erp = ref.watch(erpProvider);
    List<Rec> docs(String key) => (erp[key] ?? const []).where((d) => d['accountId'] == widget.id).toList();
    final opps = _mine('opportunities');
    num sum(Iterable<Rec> rows) => rows.fold<num>(0, (a, r) => a + ((r['amount'] as num?) ?? 0));
    final outstanding = sum(docs('invoices').where((i) => i['status'] == 'Unpaid'));
    final openCases = _mine('cases').where((c) => !['Closed', 'Rejected', 'Duplicate'].contains(c['status'])).length;

    final top = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ResponsiveGrid(columns: 4, collapsedColumns: 2, collapseBreakpoint: kTabletBreakpoint, children: [
        StatCard(icon: Icons.stacked_line_chart, iconBg: AppColors.blue50, iconFg: AppColors.blue600, value: moneyShort(sum(opps.where(isOpenDeal))), label: 'Open pipeline'),
        StatCard(icon: Icons.emoji_events_outlined, iconBg: AppColors.greenBg, iconFg: AppColors.green, value: moneyShort(sum(opps.where((o) => o['stage'] == 'Won'))), label: 'Won'),
        StatCard(icon: Icons.account_balance_wallet_outlined, iconBg: AppColors.amberBg, iconFg: AppColors.amber, value: moneyShort(outstanding), label: 'Outstanding (Finance)'),
        StatCard(icon: Icons.support_agent_outlined, iconBg: AppColors.purpleBg, iconFg: AppColors.purple, value: '$openCases', label: 'Open cases'),
      ]),
      const SizedBox(height: 14),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final t in _tabs) ChoiceChip(label: Text(t), selected: _tab == t, onSelected: (_) => setState(() => _tab = t))]),
      const SizedBox(height: 16),
    ]);

    final (details, related, stream) = switch (_tab) {
      'Overview' => (true, const <String>[], true),
      'Sales' => (false, const ['contacts', 'opportunities'], false),
      'Activities' => (false, const ['tasks', 'meetings', 'calls'], false),
      'Service' => (false, const ['cases'], false),
      'Documents' => (false, const ['documents'], false),
      _ => (false, const <String>[], false),
    };

    return RecordDetail(
      module: 'accounts',
      id: widget.id,
      header: top,
      showDetails: details,
      showStream: stream,
      related: related,
      extra: switch (_tab) { 'Timeline' => _timeline(), 'ERP' => _erp(docs), _ => null },
    );
  }

  Widget _timeline() {
    final events = <(DateTime, IconData, String, String?)>[
      for (final (m, icon) in [('meetings', Icons.groups_outlined), ('calls', Icons.call_outlined), ('tasks', Icons.check_circle_outline)])
        for (final r in _mine(m))
          if (r['date'] != null) (r['date'] as DateTime, icon, '${r['name']} · ${r['status']}', '$m/${r['id']}'),
      for (final e in _mine('emails')) (e['date'] as DateTime, Icons.mail_outline, 'Email ${e['folder'] == 'Sent' ? 'sent' : 'received'}: ${e['name']}', 'emails'),
      for (final c in _mine('cases')) (c['createdAt'] as DateTime, Icons.support_agent_outlined, 'Case opened: ${c['name']}', 'cases/${c['id']}'),
      for (final o in _mine('opportunities')) (o['createdAt'] as DateTime, Icons.monetization_on_outlined, 'Deal created: ${o['name']}', 'opportunities/${o['id']}'),
      for (final n in ref.watch(recordsProvider('notes')).where((n) => n['parent'] == widget.id)) (n['date'] as DateTime, Icons.sticky_note_2_outlined, 'Note: ${n['name']}', null),
      for (final (k, label) in [('salesOrders', 'Sales order'), ('invoices', 'Invoice'), ('receipts', 'Payment')])
        for (final d in (ref.watch(erpProvider)[k] ?? const <Rec>[]).where((d) => d['accountId'] == widget.id))
          (d['date'] as DateTime, Icons.receipt_long_outlined, '$label ${d['id']} · ${money(d['amount'] as num)}', null),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    return SectionCard(
      title: 'Unified activity timeline',
      child: Column(children: [
        if (events.isEmpty) const Text('No activity yet.'),
        for (final (date, icon, text, path) in events.take(40))
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(icon, size: 20, color: AppColors.blue600),
            title: Text(text),
            subtitle: Text(dateTimeFmt.format(date)),
            onTap: path == null ? null : () => ref.read(routeProvider.notifier).go(path),
          ),
      ]),
    );
  }

  Widget _erp(List<Rec> Function(String) docs) {
    Widget card(String title, String owner, String key) {
      final rows = docs(key);
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: SectionCard(
          title: '$title (${rows.length})',
          hint: 'Owned by $owner · read-only demo data',
          child: rows.isEmpty
              ? Text('No records for this customer.', style: TextStyle(color: AppColors.textFaint))
              : Column(children: [
                  for (final d in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        SizedBox(width: 90, child: Text('${d['id']}', style: const TextStyle(fontWeight: FontWeight.w600))),
                        Expanded(child: Text(dateFmt.format(d['date'] as DateTime), style: TextStyle(color: AppColors.textSoft, fontSize: 12.5))),
                        Text(money(d['amount'] as num)),
                        const SizedBox(width: 12),
                        StatusBadge(status: '${d['status']}'),
                      ]),
                    ),
                ]),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      card('Quotations', 'Chain', 'quotations'),
      card('Sales orders', 'Chain', 'salesOrders'),
      card('Invoices', 'Finance', 'invoices'),
      card('Receipts and payments', 'Finance', 'receipts'),
      card('Projects', 'Projects', 'projects'),
      card('Retail purchases', 'Retail', 'purchases'),
      card('Production and fulfilment', 'Make', 'workOrders'),
    ]);
  }
}
