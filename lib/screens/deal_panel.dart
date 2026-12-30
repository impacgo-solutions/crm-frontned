import '../riverpod/access.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../data/catalog.dart';
import '../data/insights.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../riverpod/stages.dart';
import '../widgets/section_card.dart';
import '../widgets/status_badge.dart';
import '../widgets/toast/toast_service.dart';
import '../data/rules.dart';
import 'audit.dart';
import 'common.dart';
import 'deal_products.dart';
import 'record_form.dart';
import 'stage_change.dart';

/// Field-level change history of one record.
class HistoryCard extends ConsumerWidget {
  const HistoryCard({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(recordsProvider('history')).where((h) => h['parent'] == id).toList();
    final shown = rows.take(8).toList();
    return SectionCard(
      title: 'History',
      hint: rows.isEmpty ? null : '${rows.length} ${rows.length == 1 ? 'change' : 'changes'}',
      action: rows.length > shown.length ? TextButton(onPressed: () => ref.read(routeProvider.notifier).go('admin/auditLog'), child: const Text('See all')) : null,
      child: rows.isEmpty
          ? Text('No changes yet. Every edit is listed here: what changed, from what, by whom and when.', style: TextStyle(color: AppColors.textFaint))
          : Column(children: [
              for (final h in shown)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(changeText(ref, h)),
                  subtitle: Text('${h['by'] == null ? '' : '${titleOf(ref, 'users', h['by'])} · '}${dateTimeFmt.format(h['date'] as DateTime)}'),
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
    final role = ref.watch(roleProvider);
    final items = itemsOf(deal);
    final (discount, _) = discountState(deal, ref.watch(recordsProvider('approvals')), ref.watch(approvalLimitProvider));
    final blocked = discount == DiscountState.needsApproval || discount == DiscountState.pending || discount == DiscountState.rejected;

    Future<void> run(String done, Future<void> Function() action) async {
      try {
        await action();
        if (context.mounted) ToastService.success(context, done);
      } catch (_) {
        if (context.mounted) ToastService.error(context, 'That step did not go through — Nothing was changed. Try again in a moment.');
      }
    }

    Future<void> createQuote() => run('Quotation created in Chain.', () async {
          // The quotation carries the products, so Chain does not need them typed in again.
          store.add('quotations', {...await service.createQuotation(deal), if (items.isNotEmpty) 'items': items, if (items.isNotEmpty) 'total': totalsOf(items).total.round()});
          if (deal['stage'] == 'Prospecting') {
            await ref.read(crmStoreProvider.notifier).save('opportunities', {...deal, 'stage': 'Proposal Sent', 'probability': 50});
          }
        });

    (String, VoidCallback)? next;
    String? waiting;
    if (deal['stage'] != 'Lost') {
      if (quote == null && blocked && role.delete) {
        next = ('Approve discount and create quotation', () async {
          if (await requestApproval(context, ref, deal) != null) await createQuote();
        });
      } else if (quote == null && blocked && discount == DiscountState.pending) {
        waiting = 'The quotation waits for the discount approval.';
      } else if (quote == null && blocked) {
        next = ('Ask for discount approval', () => requestApproval(context, ref, deal));
      } else if (quote == null) {
        next = ('Create quotation', createQuote);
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
        title: 'Customer Journey',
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
            if (next != null && role.write) ElevatedButton(onPressed: next.$2, child: Text(next.$1)),
            if (waiting != null) Text(waiting, style: const TextStyle(fontSize: 13, color: AppColors.amber)),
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
