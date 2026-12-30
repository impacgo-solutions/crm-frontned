import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/insights.dart';
import '../data/modules.dart';
import '../models/module.dart';
import '../riverpod/access.dart';
import '../riverpod/providers.dart';
import '../riverpod/stages.dart';
import '../widgets/toast/toast_service.dart';
import 'common.dart';
import 'convert_wizard.dart';
import 'sla.dart';

/// The one path for moving a record to another status or stage.
///
/// Two moves are guided instead of set directly, so the data stays true: a lead becomes Converted only through Convert
/// (which creates the customer, contact and deal), and a deal becomes Won only by creating its sales order. Moving a deal
/// to another open stage asks for its next step. Every move can be undone from the confirmation.
Future<void> changeStatus(BuildContext context, WidgetRef ref, String module, String key, Rec r, String to) async {
  if (r[key] == to) return;
  if (!ref.read(roleProvider).write) return ToastService.warning(context, 'Your role can view but not change records.');
  if (module == 'leads' && to == 'Converted') return showConvertWizard(context, r);
  if (module == 'opportunities' && to == 'Won') {
    await winDeal(context, ref, r);
    return;
  }
  final changes = <String, Object?>{key: to};
  if (module == 'cases' && to == 'Closed') {
    final close = await askCloseCase(context, ref, r);
    if (close == null || !context.mounted) return;
    changes.addAll(close);
    final name = titleOf(ref, 'contacts', r['contactId']);
    return _save(context, ref, module, {...r, ...changes}, close['surveySent'] == true ? 'Case closed. Survey sent to $name (simulated).' : 'Case closed.', undo: r).then((_) {});
  }
  if (module == 'opportunities') {
    changes['probability'] = ref.read(stagesProvider)[to] ?? 0;
    if (to == 'Lost') {
      final reason = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(title: const Text('Why was this deal lost?'), children: [
          for (final o in lostReasons) SimpleDialogOption(onPressed: () => Navigator.pop(c, o), child: Text(o)),
        ]),
      );
      if (reason == null) return;
      changes['lostReason'] = reason;
    } else if (context.mounted) {
      final step = await _askNextStep(context, r, title: 'Moving to $to: what happens next?', skip: 'Skip');
      if (step != null) changes.addAll(step);
    }
  }
  if (!context.mounted) return;
  await _save(context, ref, module, {...r, ...changes}, 'Moved to $to.', undo: r);
}

/// Saves [record]; on failure says so and returns null. With [undo], the confirmation offers Undo back to that record.
Future<Rec?> _save(BuildContext context, WidgetRef ref, String module, Rec record, String done, {Rec? undo}) async {
  final store = ref.read(crmStoreProvider.notifier);
  try {
    final saved = await store.save(module, record);
    if (context.mounted) {
      undo == null
          ? ToastService.success(context, done)
          : ToastService.undoable(context, done, () => store.restore(module, [undo]));
    }
    return saved;
  } catch (_) {
    if (context.mounted) ToastService.error(context, 'Could not save — Nothing was changed. Check the connection and try again.');
    return null;
  }
}

/// Asks for a deal's next step and its date, prefilled with the current one. Returns the fields to save, or null when
/// the person skips it.
Future<Rec?> _askNextStep(BuildContext context, Rec deal, {required String title, String skip = 'Cancel'}) {
  final text = TextEditingController(text: '${deal['nextStep'] ?? ''}');
  final today = DateUtils.dateOnly(DateTime.now());
  var date = (deal['nextStepDate'] as DateTime?) ?? today.add(const Duration(days: 2));
  return showDialog<Rec>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: text, autofocus: true, decoration: const InputDecoration(labelText: 'Next step', hintText: 'For example: send the revised proposal')),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final (label, days) in const [('Tomorrow', 1), ('In 3 days', 3), ('Next week', 7)])
                ChoiceChip(label: Text(label), selected: date == today.add(Duration(days: days)), onSelected: (_) => setState(() => date = today.add(Duration(days: days)))),
              TextButton.icon(
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(dateFmt.format(date)),
                onPressed: () async {
                  final picked = await showDatePicker(context: c, initialDate: date, firstDate: today.subtract(const Duration(days: 30)), lastDate: today.add(const Duration(days: 365)));
                  if (picked != null) setState(() => date = picked);
                },
              ),
            ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(skip)),
          ElevatedButton(
            onPressed: () => Navigator.pop(c, text.text.trim().isEmpty ? null : <String, Object?>{'nextStep': text.text.trim(), 'nextStepDate': date}),
            child: const Text('Save next step'),
          ),
        ],
      ),
    ),
  ).whenComplete(text.dispose);
}

/// Sets or changes a deal's next step. With [done], the current step was just finished, so the box starts empty.
Future<void> setNextStep(BuildContext context, WidgetRef ref, Rec deal, {bool done = false}) async {
  if (!ref.read(roleProvider).write) return ToastService.warning(context, 'Your role can view but not change records.');
  final step = done
      ? await _askNextStep(context, {...deal, 'nextStep': null, 'nextStepDate': null}, title: 'Done. What happens next on ${deal['name']}?')
      : await _askNextStep(context, deal, title: 'Next step for ${deal['name']}');
  if (step == null || !context.mounted) return;
  await _save(context, ref, 'opportunities', {...deal, ...step, 'lastTouch': DateTime.now()}, 'Next step saved.', undo: deal);
}

/// Wins a deal the only way that keeps Chain and the CRM in step: by creating its sales order (and the quotation first,
/// when there is none). The deal is marked Won and the company gets its customer code. Returns true when it is done.
Future<bool> winDeal(BuildContext context, WidgetRef ref, Rec deal, {bool ask = true}) async {
  if (!ref.read(roleProvider).write) {
    ToastService.warning(context, 'Your role can view but not change records.');
    return false;
  }
  if (ask) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Mark this deal as won?'),
        content: Text('A deal is won by creating its sales order. This creates the sales order for ${money((deal['amount'] as num?) ?? 0)} in Chain'
            '${_quoteOf(ref, deal) == null ? ', with a quotation first,' : ''} and marks "${deal['name']}" as Won.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('Create sales order')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return false;
  }
  final service = ref.read(erpServiceProvider);
  final erp = ref.read(erpProvider.notifier);
  final crm = ref.read(crmStoreProvider.notifier);
  try {
    var quote = _quoteOf(ref, deal);
    if (quote == null) {
      quote = await service.createQuotation(deal);
      erp.add('quotations', quote);
    }
    erp.add('salesOrders', await service.createSalesOrder(quote));
    erp.replace('quotations', {...quote, 'status': 'Accepted'});
    await crm.save('opportunities', {...deal, 'stage': 'Won', 'probability': 100, 'nextStep': null, 'nextStepDate': null});
    final account = ref.read(recordsProvider('accounts')).where((a) => a['id'] == deal['accountId']).firstOrNull;
    if (account != null && account['customerCode'] == null) {
      await crm.save('accounts', {...account, 'customerCode': 'CUST-${2000 + ref.read(recordsProvider('accounts')).length}', 'type': 'Customer'});
    }
  } catch (_) {
    if (context.mounted) ToastService.error(context, 'Could not create the sales order — The deal was not changed. Try again in a moment.');
    return false;
  }
  if (context.mounted) ToastService.success(context, 'Sales order created in Chain. Deal marked Won.');
  return true;
}

Rec? _quoteOf(WidgetRef ref, Rec deal) => (ref.read(erpProvider)['quotations'] ?? const []).where((q) => q['opportunityId'] == deal['id']).firstOrNull;

/// A dated follow-up task linked to the record it came from (lead, deal, contact, company or case), so it shows on that
/// record and in My work.
Future<void> scheduleFollowUp(BuildContext context, WidgetRef ref, String module, Rec r) async {
  if (!ref.read(roleProvider).write) return ToastService.warning(context, 'Your role can view but not change records.');
  final now = DateTime.now();
  final date = await showDatePicker(context: context, helpText: 'Follow up on', initialDate: now.add(const Duration(days: 2)), firstDate: now.subtract(const Duration(days: 1)), lastDate: now.add(const Duration(days: 365)));
  if (date == null || !context.mounted) return;
  // The reminder goes to whoever owns the record; say so when that is someone else.
  final owner = (r['ownerId'] ?? ref.read(meProvider)) as String;
  final forWhom = owner == ref.read(meProvider) ? '' : '${titleOf(ref, 'users', owner)} on ';
  await _save(context, ref, 'tasks', {
    'name': 'Follow up: ${r['name']}', 'status': 'Not Started', 'priority': 'Normal', 'date': date, 'followUp': true,
    'accountId': module == 'accounts' ? r['id'] : r['accountId'],
    if (module == 'leads') 'leadId': r['id'],
    if (module == 'opportunities') 'opportunityId': r['id'],
    if (module == 'contacts') 'contactId': r['id'] else if (r['contactId'] != null) 'contactId': r['contactId'],
    'ownerId': owner,
  }, 'Reminder set for $forWhom${dateFmt.format(date)}.');
}

/// Deletes records with an Undo in the confirmation. Returns true when deleted.
Future<bool> deleteWithUndo(BuildContext context, WidgetRef ref, String module, Set<String> ids) async {
  final store = ref.read(crmStoreProvider.notifier);
  try {
    final gone = await store.remove(module, ids);
    if (context.mounted) ToastService.undoable(context, ids.length == 1 ? 'Deleted.' : '${ids.length} records deleted.', () => store.restore(module, gone));
    return true;
  } catch (_) {
    if (context.mounted) ToastService.error(context, 'Could not delete — Nothing was removed. Try again in a moment.');
    return false;
  }
}

/// Marks a task done (a call or meeting held), with Undo.
///
/// When the work belonged to an open deal, asks straight away what happens next on that deal, so no deal is left
/// without a next step.
Future<void> completeActivity(BuildContext context, WidgetRef ref, String module, Rec r) async {
  if (module == 'tasks' && r['enrollmentId'] != null) return _completeStep(context, ref, r);
  final saved = await _save(context, ref, module, {...r, 'status': module == 'tasks' ? 'Completed' : 'Held'}, module == 'tasks' ? 'Task completed.' : 'Marked as held.', undo: r);
  final deal = ref.read(recordsProvider('opportunities')).where((o) => o['id'] == r['opportunityId']).firstOrNull;
  if (saved == null || deal == null || !isOpenDeal(deal) || !context.mounted) return;
  final step = await _askNextStep(context, {...deal, 'nextStep': null, 'nextStepDate': null}, title: 'Done. What happens next on ${deal['name']}?', skip: 'Skip');
  if (step == null || !context.mounted) return;
  await _save(context, ref, 'opportunities', {...deal, ...step, 'lastTouch': DateTime.now()}, 'Next step saved.', undo: deal);
}

/// A sequence step done: the toast names the next step (or says the sequence is finished), and Undo puts it all back.
Future<void> _completeStep(BuildContext context, WidgetRef ref, Rec task) async {
  final store = ref.read(crmStoreProvider.notifier);
  final run = ref.read(recordsProvider('enrollments')).where((e) => e['id'] == task['enrollmentId']).firstOrNull;
  try {
    await store.save('tasks', {...task, 'status': 'Completed'});
  } catch (_) {
    if (context.mounted) ToastService.error(context, 'Could not save — Nothing was changed. Try again in a moment.');
    return;
  }
  final step = ((task['sequenceStep'] as num?) ?? 0) + 1;
  final next = ref.read(recordsProvider('tasks')).where((t) => t['enrollmentId'] == task['enrollmentId'] && t['sequenceStep'] == step).firstOrNull;
  if (!context.mounted) return;
  final when = next == null ? '' : dateFmt.format(next['date'] as DateTime);
  ToastService.undoable(context, next == null ? 'Done. That was the last step of the sequence.' : 'Done. Next step: ${next['stepKind']} on $when.', () async {
    await store.restore('tasks', [task]);
    if (next != null) await store.remove('tasks', {next['id'] as String});
    if (run != null) await store.restore('enrollments', [run]);
  });
}
