import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../core/theme/app_colors.dart';
import '../data/insights.dart';
import '../data/modules.dart';
import '../data/rules.dart';
import '../models/module.dart';
import '../riverpod/access.dart';
import '../riverpod/providers.dart';
import '../widgets/toast/toast_service.dart';
import 'calendar.dart';
import 'common.dart';
import 'log_call.dart';
import 'stage_change.dart';

/// Works through to-dos one at a time, the way HubSpot's task queue does: each item shows what it is about, with Done,
/// Call, Tomorrow and Skip, and the next one comes up on its own. Keys: D done, T tomorrow, S skip.
Future<void> showWorkQueue(BuildContext context, List<(String, Rec)> items) => showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _WorkQueue([for (final (kind, r) in items) (kind, r['id'] as String)]),
    );

const _singular = {'tasks': 'Task', 'calls': 'Call', 'meetings': 'Meeting', 'next': 'Deal next step'};

class _WorkQueue extends ConsumerStatefulWidget {
  const _WorkQueue(this.items);
  final List<(String, String)> items;

  @override
  ConsumerState<_WorkQueue> createState() => _WorkQueueState();
}

class _WorkQueueState extends ConsumerState<_WorkQueue> {
  var _i = 0, _done = 0, _moved = 0, _skipped = 0;
  var _busy = false;

  String _module(String kind) => kind == 'next' ? 'opportunities' : kind;

  Rec? _rec(String kind, String id) => ref.read(recordsProvider(_module(kind))).where((r) => r['id'] == id).firstOrNull;

  /// Still something to do: not deleted, not finished elsewhere.
  bool _open(String kind, Rec? r) =>
      r != null && (kind == 'next' ? isOpenDeal(r) && '${r['nextStep'] ?? ''}'.isNotEmpty : const ['Planned', 'Not Started', 'Started'].contains(r['status']));

  /// The lead, contact, deal or company this item is about.
  (String, Rec)? _about(String kind, Rec r) {
    if (kind == 'next') return ('opportunities', r);
    for (final (key, module) in const [('opportunityId', 'opportunities'), ('leadId', 'leads'), ('contactId', 'contacts'), ('accountId', 'accounts')]) {
      final rec = ref.watch(recordsProvider(module)).where((x) => x['id'] == r[key]).firstOrNull;
      if (rec != null) return (module, rec);
    }
    return null;
  }

  /// Whose phone to dial: the record itself, or its contact (a deal or company usually has no number of its own).
  Object? _phone(Rec about) {
    if (telLink(about['phone']) != null && about['doNotCall'] != true) return about['phone'];
    final contact = ref.watch(recordsProvider('contacts')).where((c) => c['id'] == about['contactId']).firstOrNull;
    return contact != null && contact['doNotCall'] != true ? contact['phone'] : null;
  }

  Future<void> _step(Future<bool> Function() action, void Function() count) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await action();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) {
        count();
        _i++;
      }
    });
  }

  Future<bool> _markDone(String kind, Rec r) async {
    if (kind != 'next') {
      await completeActivity(context, ref, kind, r);
      return true;
    }
    await setNextStep(context, ref, r, done: true);
    final now = _rec(kind, r['id'] as String);
    return now != null && (now['nextStep'] != r['nextStep'] || now['nextStepDate'] != r['nextStepDate']);
  }

  Future<bool> _tomorrow(String kind, Rec r) async {
    final t = DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 1));
    final store = ref.read(crmStoreProvider.notifier);
    final module = _module(kind);
    final d = (kind == 'next' ? r['nextStepDate'] : r['date']) as DateTime? ?? t;
    try {
      await store.save(module, {
        ...r,
        if (kind == 'next') 'nextStepDate': t else 'date': kind == 'tasks' ? t : DateTime(t.year, t.month, t.day, d.hour, d.minute),
      });
      if (mounted) ToastService.undoable(context, 'Moved to tomorrow.', () => store.restore(module, [r]));
      return true;
    } catch (_) {
      if (mounted) ToastService.error(context, 'Could not move it — Nothing was changed. Try again.');
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Watching keeps the card current after a save; items finished elsewhere drop out on their own.
    for (final k in const ['tasks', 'calls', 'meetings', 'opportunities']) {
      ref.watch(recordsProvider(k));
    }
    final items = widget.items;
    while (_i < items.length && !_open(items[_i].$1, _rec(items[_i].$1, items[_i].$2))) {
      _i++;
    }
    final finished = _i >= items.length;
    final write = ref.watch(roleProvider).write;

    Widget body;
    VoidCallback? done, later, skip;
    if (finished) {
      body = Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.celebration_outlined, size: 44, color: AppColors.green),
        const SizedBox(height: 10),
        const Text('Queue finished', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('$_done done · $_moved moved to tomorrow · $_skipped skipped', style: TextStyle(color: AppColors.textSoft)),
      ]);
    } else {
      final (kind, id) = items[_i];
      final r = _rec(kind, id)!;
      final about = _about(kind, r);
      final phone = about == null ? null : _phone(about.$2);
      final today = DateUtils.dateOnly(DateTime.now());
      final due = (kind == 'next' ? r['nextStepDate'] : r['date']) as DateTime?;
      final overdue = due != null && DateUtils.dateOnly(due).isBefore(today);
      done = write && !_busy ? () => _step(() => _markDone(kind, r), () => _done++) : null;
      later = write && !_busy ? () => _step(() => _tomorrow(kind, r), () => _moved++) : null;
      skip = _busy ? null : () => _step(() async => true, () => _skipped++);
      body = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(workKinds[kind]!.$2, size: 18, color: overdue ? AppColors.red : AppColors.blue600),
          const SizedBox(width: 6),
          Text(_singular[kind]!, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (due != null) ...[
            const SizedBox(width: 8),
            Text(overdue ? 'Overdue since ${dateFmt.format(due)}' : (DateUtils.dateOnly(due) == today ? 'Due today' : 'Due ${dateFmt.format(due)}'),
                style: TextStyle(fontSize: 13, color: overdue ? AppColors.red : AppColors.textSoft)),
          ],
        ]),
        const SizedBox(height: 10),
        Text(kind == 'next' ? '${r['nextStep']}' : '${r['name']}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        if ('${r['description'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${r['description']}', style: TextStyle(color: AppColors.textSoft))),
        if (about case (final module, final rec)) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(moduleById[module]!.singular, style: TextStyle(fontSize: 12, color: AppColors.textSoft)),
                  Text('${rec[moduleById[module]!.titleKey]}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text([
                    if (module == 'opportunities') ...['${rec['stage']}', money((rec['amount'] as num?) ?? 0)],
                    if (module != 'accounts' && module != 'opportunities') titleOf(ref, 'accounts', rec['accountId']),
                    if (module == 'leads') '${rec['accountName'] ?? ''}',
                    '${phone ?? ''}',
                  ].where((s) => s.isNotEmpty).join(' · '), style: TextStyle(fontSize: 13, color: AppColors.textSoft)),
                ]),
              ),
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  ref.read(routeProvider.notifier).go('$module/${rec['id']}');
                },
                child: const Text('Open'),
              ),
            ]),
          ),
        ],
        const SizedBox(height: 18),
        Wrap(spacing: 8, runSpacing: 8, children: [
          ElevatedButton.icon(onPressed: done, icon: Icon(kind == 'next' ? Icons.flag_outlined : Icons.task_alt, size: 18), label: Text(kind == 'next' ? 'Done, what next?' : 'Done')),
          if (phone != null && about != null && write)
            OutlinedButton.icon(
              onPressed: () {
                web.window.open(telLink(phone)!, '_blank', 'noopener');
                logCall(context, ref, about.$1, about.$2);
              },
              icon: const Icon(Icons.call_outlined, size: 16),
              label: const Text('Call'),
            ),
          OutlinedButton(onPressed: later, child: const Text('Tomorrow')),
          TextButton(onPressed: skip, child: const Text('Skip')),
        ]),
        const SizedBox(height: 10),
        Text('Keys: D done · T tomorrow · S skip', style: TextStyle(fontSize: 12, color: AppColors.textFaint)),
      ]);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyD): ?done,
        const SingleActivator(LogicalKeyboardKey.keyT): ?later,
        const SingleActivator(LogicalKeyboardKey.keyS): ?skip,
      },
      child: Focus(
        autofocus: true,
        child: AlertDialog(
          title: Row(children: [
            const Expanded(child: Text('Work queue')),
            if (!finished) Text('${_i + 1} of ${items.length}', style: TextStyle(fontSize: 14, color: AppColors.textSoft)),
            IconButton(tooltip: 'Close queue', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
          ]),
          content: SizedBox(
            width: 520,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              LinearProgressIndicator(value: items.isEmpty ? 1 : _i / items.length, minHeight: 4, borderRadius: BorderRadius.circular(2)),
              const SizedBox(height: 18),
              body,
            ]),
          ),
          actions: finished ? [ElevatedButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))] : null,
        ),
      ),
    );
  }
}
