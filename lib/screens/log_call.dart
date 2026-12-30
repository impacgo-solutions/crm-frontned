import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../data/modules.dart';
import '../data/rules.dart';
import '../models/module.dart';
import '../riverpod/access.dart';
import '../riverpod/providers.dart';
import '../widgets/toast/toast_service.dart';
import 'common.dart';

/// Logs a call in one step, the way a rep does right after hanging up: how it went, an optional note, and when to
/// follow up (on a deal, its next step). A connected call moves a New lead to Contacted.
Future<void> logCall(BuildContext context, WidgetRef ref, String module, Rec r) async {
  if (!ref.read(roleProvider).write) return ToastService.warning(context, 'Your role can view but not change records.');
  final isDeal = module == 'opportunities';
  final name = '${r[moduleById[module]!.titleKey] ?? ''}';
  final notes = TextEditingController();
  final step = TextEditingController(text: isDeal ? '${r['nextStep'] ?? ''}' : '');
  final today = DateUtils.dateOnly(DateTime.now());
  String? outcome;
  int? days = isDeal ? 2 : null;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text('Log call: $name'),
        content: SizedBox(
          width: 440,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('How did it go?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textSoft)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final o in callOutcomes)
                ChoiceChip(
                  label: Text(o),
                  selected: outcome == o,
                  onSelected: (_) => setState(() {
                    outcome = o;
                    // No answer, voicemail or busy: suggest calling back tomorrow.
                    if (!isDeal) days = const {'No answer', 'Left voicemail', 'Busy'}.contains(o) ? 1 : null;
                  }),
                ),
            ]),
            const SizedBox(height: 14),
            TextField(controller: notes, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'Notes (optional)', hintText: 'What was said, what they need')),
            const SizedBox(height: 14),
            if (isDeal) ...[
              TextField(controller: step, decoration: const InputDecoration(labelText: 'Next step', hintText: 'For example: send the revised proposal')),
              const SizedBox(height: 10),
            ] else
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Follow up', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textSoft))),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (label, d) in [if (!isDeal) ('No follow-up', null), ('Tomorrow', 1), ('In 3 days', 3), ('Next week', 7)])
                ChoiceChip(label: Text(label), selected: days == d, onSelected: (_) => setState(() => days = d)),
            ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          ElevatedButton(onPressed: outcome == null ? null : () => Navigator.pop(c, true), child: const Text('Save call')),
        ],
      ),
    ),
  );
  final note = notes.text.trim(), next = step.text.trim();
  notes.dispose();
  step.dispose();
  if (ok != true || !context.mounted) return;

  final store = ref.read(crmStoreProvider.notifier);
  final me = ref.read(meProvider);
  final accountId = module == 'accounts' ? r['id'] : r['accountId'];
  final contactId = module == 'contacts' ? r['id'] : r['contactId'];
  final due = days == null ? null : today.add(Duration(days: days!));
  final done = <String>['Call logged'];
  try {
    await store.save('calls', {
      'name': 'Call - $name', 'status': outcome == 'Connected' ? 'Held' : 'Not Held', 'outcome': outcome, 'direction': 'Outbound',
      'date': DateTime.now(), 'ownerId': me, 'accountId': accountId, 'contactId': contactId,
      if (module == 'leads') 'leadId': r['id'],
      if (isDeal) 'opportunityId': r['id'],
      if (note.isNotEmpty) 'description': note,
    });
    if (isDeal && next.isNotEmpty && due != null) {
      await store.save('opportunities', {...r, 'nextStep': next, 'nextStepDate': due, 'lastTouch': DateTime.now()});
      done.add('next step saved');
    } else if (!isDeal && due != null) {
      await store.save('tasks', {
        'name': '${outcome == 'Connected' ? 'Follow up' : 'Call back'}: $name', 'status': 'Not Started', 'priority': 'Normal', 'date': due,
        'ownerId': me, 'accountId': accountId, 'contactId': contactId, if (module == 'leads') 'leadId': r['id'],
      });
      done.add('reminder set for ${dateFmt.format(due)}');
    }
    if (module == 'leads' && outcome == 'Connected' && r['status'] == 'New') {
      await store.save('leads', {...r, 'status': 'Contacted'});
      done.add('lead moved to Contacted');
    }
    if (context.mounted) ToastService.success(context, '${done.join(', ')}.');
  } catch (_) {
    if (context.mounted) ToastService.error(context, 'Could not save the call — Check the connection and try again.');
  }
}
