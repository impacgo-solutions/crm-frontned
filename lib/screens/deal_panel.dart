import '../riverpod/access.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../data/insights.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../riverpod/stages.dart';
import '../widgets/section_card.dart';
import '../widgets/status_badge.dart';
import '../widgets/toast/toast_service.dart';
import '../data/rules.dart';
import 'common.dart';
import 'record_form.dart';
import 'stage_change.dart';

/// Field-level change history of one record.
class HistoryCard extends ConsumerWidget {
  const HistoryCard({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(recordsProvider('history')).where((h) => h['parent'] == id).toList();
    String show(Object? field, Object? v) {
      if (v == null || v == '') return '—';
      if (field == 'ownerId') return titleOf(ref, 'users', v);
      if (v is DateTime) return dateFmt.format(v);
      if (field == 'amount') return money(v as num);
      return '$v';
    }

    return SectionCard(
      title: 'History',
      child: rows.isEmpty
          ? Text('No changes yet. Stage, owner, amount and date edits are listed here.', style: TextStyle(color: AppColors.textFaint))
          : Column(children: [
              for (final h in rows)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${h['label']}: ${show(h['field'], h['from'])} → ${show(h['field'], h['to'])}'),
                  subtitle: Text(dateTimeFmt.format(h['date'] as DateTime)),
                ),
            ]),
    );
  }
}

/// Health plus the cross-module journey of one opportunity.
class DealPanel extends ConsumerWidget {
  const DealPanel({super.key, required this.deal});
  final Rec deal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final erp = ref.watch(erpProvider);
    Rec? find(String key) => (erp[key] ?? const []).where((d) => d['opportunityId'] == deal['id']).firstOrNull;
    final quote = find('quotations');
    final order = find('salesOrders');
    final invoice = find('invoices');
    final receipt = invoice == null ? null : (erp['receipts'] ?? const []).where((d) => d['invoiceId'] == invoice['id']).firstOrNull;
    final cases = ref.watch(recordsProvider('cases')).where((c) => c['accountId'] == deal['accountId']).length;
    final (health, color, reasons) = dealHealth(deal, rotDays: ref.watch(rotDaysOfProvider)(deal));
    final service = ref.read(erpServiceProvider);
    final store = ref.read(erpProvider.notifier);

    Future<void> run(String done, Future<void> Function() action) async {
      try {
        await action();
        if (context.mounted) ToastService.success(context, done);
      } catch (_) {
        if (context.mounted) ToastService.error(context, 'That step did not go through — Nothing was changed. Try again in a moment.');
      }
    }

    (String, VoidCallback)? next;
    if (deal['stage'] != 'Lost') {
      if (quote == null) {
        next = ('Create quotation', () => run('Quotation created in Chain.', () async {
              store.add('quotations', await service.createQuotation(deal));
              if (deal['stage'] == 'Prospecting') {
                await ref.read(crmStoreProvider.notifier).save('opportunities', {...deal, 'stage': 'Proposal Sent', 'probability': 50});
              }
            }));
      } else if (order == null) {
        next = ('Convert to sales order', () => winDeal(context, ref, deal, ask: false));
      } else if (invoice == null) {
        next = ('Request invoice', () => run('Invoice raised in Finance (simulated).', () async => store.add('invoices', await service.createInvoice(order))));
      } else if (receipt == null) {
        next = ('Simulate payment', () => run('Receipt recorded in Finance (simulated).', () async {
              store.add('receipts', await service.recordReceipt(invoice));
              store.replace('invoices', {...invoice, 'status': 'Paid'});
            }));
      }
    }

    final steps = <(String, String, Rec?, String)>[
      // Only a deal made by converting a lead has a lead behind it.
      ('Lead', 'CRM', null, deal['leadId'] != null ? 'Converted' : 'Direct deal'),
      ('Deal', 'CRM', deal, '${deal['stage']}'),
      ('Quotation', 'Chain', quote, ''),
      ('Sales order', 'Chain', order, ''),
      ('Invoice', 'Finance', invoice, ''),
      ('Payment', 'Finance', receipt, ''),
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (isOpenDeal(deal)) ...[
        SectionCard(
          child: Row(children: [
            Icon(Icons.monitor_heart_outlined, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Deal health: $health', style: TextStyle(fontWeight: FontWeight.w700, color: color)),
                Text(reasons.isEmpty ? 'Recent activity, on schedule and a next step is set.' : reasons.join(' · '), style: TextStyle(fontSize: 12.5, color: AppColors.textSoft)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 16),
      ],
      SectionCard(
        title: 'Customer journey',
        hint: 'Each module keeps the records it owns (demo data)',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final (name, owner, doc, status) in steps)
              Container(
                width: 150,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: doc != null || status.isNotEmpty ? AppColors.blue50 : null,
                  border: Border.all(color: AppColors.border),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('$name · $owner', style: TextStyle(fontSize: 11.5, color: AppColors.textSoft)),
                  const SizedBox(height: 4),
                  if (doc != null && doc != deal) ...[
                    Text('${doc['id']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    StatusBadge(status: '${doc['status']}'),
                  ] else
                    Text(status.isEmpty ? 'Not yet' : status, style: TextStyle(fontWeight: FontWeight.w600, color: status.isEmpty ? AppColors.textFaint : null)),
                ]),
              ),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (next != null && ref.watch(roleProvider).write) ElevatedButton(onPressed: next.$2, child: Text(next.$1)),
            TextButton(
              onPressed: () => showRecordForm(context, 'cases', initial: {'accountId': deal['accountId'], 'contactId': deal['contactId'], 'status': 'New'}),
              child: Text('Raise service case ($cases for this company)'),
            ),
          ]),
        ]),
      ),
      const SizedBox(height: 16),
    ]);
  }
}

/// Score with its reasons, shown on a lead.
class LeadScoreCard extends StatelessWidget {
  const LeadScoreCard({super.key, required this.lead});
  final Rec lead;

  @override
  Widget build(BuildContext context) {
    final score = leadScore(lead);
    final (heat, _) = leadHeat(lead);
    return SectionCard(
      title: '$heat lead · score $score / 100',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LinearProgressIndicator(value: score / 100, minHeight: 8, backgroundColor: AppColors.bg, color: score >= 60 ? AppColors.green : AppColors.amber),
        const SizedBox(height: 8),
        for (final (reason, points) in scoreFactors(lead))
          Row(children: [Expanded(child: Text(reason, style: const TextStyle(fontSize: 13))), Text('+$points', style: const TextStyle(fontWeight: FontWeight.w600))]),
      ]),
    );
  }
}
