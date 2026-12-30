import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../data/playbooks.dart';
import '../models/module.dart';
import '../riverpod/access.dart';
import '../riverpod/providers.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';
import '../widgets/toast/toast_service.dart';
import 'common.dart';
import 'emails.dart';
import 'log_call.dart';
import 'stage_change.dart';
import '../data/rules.dart';
import 'package:web/web.dart' as web;

const stepIcons = {'Call': Icons.call_outlined, 'Email': Icons.mail_outline, 'WhatsApp': Icons.chat_outlined, 'Task': Icons.check_circle_outline};

/// The sequence's steps as a row of small chips: "Day 0 · Call".
Widget stepChips(Rec sequence, {int? current}) => Wrap(spacing: 6, runSpacing: 6, children: [
      for (final (i, s) in stepsOf(sequence).indexed)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: current != null && i < current ? AppColors.greenBg : (i == current ? AppColors.blue50 : AppColors.bg),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: i == current ? AppColors.blue600 : AppColors.border),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(current != null && i < current ? Icons.check : stepIcons[s['kind']] ?? Icons.circle_outlined, size: 14, color: i == current ? AppColors.blue600 : AppColors.textSoft),
            const SizedBox(width: 4),
            Text('Day ${s['day']} · ${s['kind']}', style: TextStyle(fontSize: 12, fontWeight: i == current ? FontWeight.w700 : FontWeight.w500)),
          ]),
        ),
    ]);

/// Lets the person pick a sequence for [record] and starts it.
Future<void> startSequence(BuildContext context, WidgetRef ref, String module, Rec record) async {
  if (!ref.read(roleProvider).write) return ToastService.warning(context, 'Your role can view but not change records.');
  final options = ref.read(recordsProvider('sequences')).where((s) => s['active'] == true && s['module'] == module && stepsOf(s).isNotEmpty).toList();
  if (options.isEmpty) {
    return ToastService.info(context, 'No active sequence for ${sequenceModules[module]?.toLowerCase() ?? 'this record'} yet. A manager can add one under Administration > Sequences.');
  }
  final picked = await showDialog<Rec>(
    context: context,
    builder: (c) => SimpleDialog(
      title: Text('Start a sequence for ${record['name']}'),
      children: [
        for (final s in options)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, s),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
            child: Semantics(
              button: true,
              label: '${s['name']}',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${s['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                stepChips(s),
              ]),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Text('Each step lands in My work on its day. It stops by itself if they reply or the record closes.', style: TextStyle(fontSize: 12.5, color: AppColors.textSoft)),
        ),
      ],
    ),
  );
  if (picked == null || !context.mounted) return;
  final store = ref.read(crmStoreProvider.notifier);
  final e = await store.enroll(picked, module, record);
  if (!context.mounted) return;
  if (e == null) return ToastService.info(context, '${record['name']} is already in a sequence.');
  final first = stepsOf(picked).first;
  final task = ref.read(recordsProvider('tasks')).where((t) => t['enrollmentId'] == e['id']).firstOrNull;
  ToastService.undoable(context, 'Started "${picked['name']}". First step: ${first['kind']} ${_day(task?['date'] as DateTime?)}.', () async {
    await store.remove('enrollments', {e['id'] as String});
    if (task != null) await store.remove('tasks', {task['id'] as String});
  });
}

String _day(DateTime? d) {
  if (d == null) return '';
  final now = DateTime.now();
  final diff = DateTime(d.year, d.month, d.day).difference(DateTime(now.year, now.month, now.day)).inDays;
  return diff <= 0 ? 'today' : (diff == 1 ? 'tomorrow' : 'on ${dateFmt.format(d)}');
}

/// On a lead, contact or deal: the sequence it is in (and where), or a way to start one.
class SequenceCard extends ConsumerWidget {
  const SequenceCard({super.key, required this.module, required this.record});
  final String module;
  final Rec record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runs = ref.watch(recordsProvider('enrollments')).where((e) => e['recordId'] == record['id']).toList();
    final active = runs.where((e) => e['status'] == 'Active').firstOrNull;
    final sequences = ref.watch(recordsProvider('sequences'));
    final write = ref.watch(roleProvider).write;
    Rec? seqOf(Rec e) => sequences.where((s) => s['id'] == e['sequenceId']).firstOrNull;
    final past = runs.where((e) => e['status'] != 'Active').toList();
    final store = ref.read(crmStoreProvider.notifier);

    Future<void> stop(String reason, String done) async {
      final before = [...ref.read(recordsProvider('enrollments')).where((e) => e['recordId'] == record['id'])];
      final tasks = [...ref.read(recordsProvider('tasks')).where((t) => before.any((e) => e['id'] == t['enrollmentId']))];
      await store.stopSequences('${record['id']}', reason);
      if (context.mounted) {
        ToastService.undoable(context, done, () async {
          await store.restore('enrollments', before);
          await store.restore('tasks', tasks);
        });
      }
    }

    if (active == null) {
      final last = past.isEmpty ? null : past.first;
      return SectionCard(
        title: 'Follow-up sequence',
        action: !write ? null : TextButton.icon(onPressed: () => startSequence(context, ref, module, record), icon: const Icon(Icons.playlist_play, size: 18), label: const Text('Start sequence')),
        child: Text(
          last == null ? 'Not in a sequence. Start one to plan the next few calls and emails in one go.' : '"${seqOf(last)?['name'] ?? 'Sequence'}" ${last['status'] == 'Completed' ? 'finished' : 'stopped (${last['stopReason'] ?? 'by hand'})'}.',
          style: TextStyle(color: AppColors.textSoft),
        ),
      );
    }
    final seq = seqOf(active);
    final steps = seq == null ? <Rec>[] : stepsOf(seq);
    final at = ((active['step'] as num?) ?? 0).toInt();
    final next = ref.watch(recordsProvider('tasks')).where((t) => t['enrollmentId'] == active['id'] && (t['status'] == 'Not Started' || t['status'] == 'Started')).firstOrNull;
    return SectionCard(
      title: 'Follow-up sequence',
      hint: '${seq?['name'] ?? ''} · step ${at + 1} of ${steps.length}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (seq != null) stepChips(seq, current: at),
        const SizedBox(height: 10),
        if (next != null)
          Row(children: [
            Icon(stepIcons[next['stepKind']] ?? Icons.check_circle_outline, size: 18, color: AppColors.blue600),
            const SizedBox(width: 8),
            Expanded(child: Text('Next: ${next['name']} · ${_day(next['date'] as DateTime?)}', style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        if (write) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (next != null) ...[
              if (_doIt(context, ref, module, record, next) case (final label, final icon, final action)) ElevatedButton.icon(onPressed: action, icon: Icon(icon, size: 18), label: Text(label)),
              OutlinedButton.icon(onPressed: () => completeActivity(context, ref, 'tasks', next), icon: const Icon(Icons.task_alt, size: 18), label: const Text('Mark step done')),
            ],
            OutlinedButton.icon(onPressed: () => stop('Replied', 'Sequence stopped: they replied. Carry on the conversation yourself.'), icon: const Icon(Icons.forum_outlined, size: 18), label: const Text('They replied')),
            TextButton(onPressed: () => stop('Stopped by hand', 'Sequence stopped.'), child: const Text('Stop sequence')),
          ]),
        ],
      ]),
    );
  }
}

/// Administration > Sequences: the follow-up plans, how many people are in each, and how they ended.
class SequencesScreen extends ConsumerWidget {
  const SequencesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sequences = ref.watch(recordsProvider('sequences'));
    final runs = ref.watch(recordsProvider('enrollments'));
    final store = ref.read(crmStoreProvider.notifier);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: 'Sequences', actions: [
        ElevatedButton.icon(onPressed: () => editSequence(context, ref, null), icon: const Icon(Icons.add, size: 18), label: const Text('New sequence')),
      ]),
      // What a sequence is, is said by the Automation tab above it.
      if (sequences.isEmpty) Text('No sequences yet.', style: TextStyle(color: AppColors.textFaint)),
      for (final s in sequences)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: SectionCard(
            title: '${s['name']}',
            hint: 'Runs on ${sequenceModules[s['module']] ?? s['module']}${s['autoStart'] == true ? ' · starts by itself for every new lead' : ''}${s['active'] == true ? '' : ' · paused'}',
            action: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: 'Edit ${s['name']}', icon: const Icon(Icons.edit_outlined, size: 18), onPressed: () => editSequence(context, ref, s)),
              IconButton(
                tooltip: 'Delete ${s['name']}',
                icon: const Icon(Icons.delete_outline, size: 18),
                onPressed: () async {
                  if (runs.any((e) => e['sequenceId'] == s['id'] && e['status'] == 'Active')) {
                    return ToastService.warning(context, 'People are still in this sequence. Pause it instead, or stop their runs first.');
                  }
                  if (!await confirmDestructive(context, title: 'Delete "${s['name']}"?', message: 'You can undo this for a few seconds afterwards.') || !context.mounted) return;
                  final gone = await store.remove('sequences', {s['id'] as String});
                  if (context.mounted) ToastService.undoable(context, 'Sequence deleted.', () => store.restore('sequences', gone));
                },
              ),
            ]),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              stepChips(s),
              const SizedBox(height: 10),
              Builder(builder: (_) {
                final mine = runs.where((e) => e['sequenceId'] == s['id']).toList();
                final replied = mine.where((e) => e['stopReason'] == 'Replied').length;
                return Text(
                  '${mine.where((e) => e['status'] == 'Active').length} in progress · ${mine.where((e) => e['status'] == 'Completed').length} finished all steps · '
                  '$replied replied · ${mine.where((e) => e['status'] == 'Stopped' && e['stopReason'] != 'Replied').length} stopped',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textSoft),
                );
              }),
            ]),
          ),
        ),
    ]);
  }
}

/// Creates or edits a sequence: its name, what it runs on, and its steps (day, kind, what to do).
Future<void> editSequence(BuildContext context, WidgetRef ref, Rec? existing) async {
  final name = TextEditingController(text: '${existing?['name'] ?? ''}');
  var module = '${existing?['module'] ?? 'leads'}';
  var active = existing?['active'] != false;
  var autoStart = existing?['autoStart'] == true;
  final steps = [
    for (final s in existing == null ? [<String, Object?>{'day': 0, 'kind': 'Call', 'text': ''}] : stepsOf(existing))
      (day: TextEditingController(text: '${s['day']}'), kind: '${s['kind']}', text: TextEditingController(text: '${s['text']}')),
  ];
  final form = GlobalKey<FormState>();
  final saved = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text(existing == null ? 'New sequence' : 'Edit sequence'),
        scrollable: true,
        content: SizedBox(
          width: 620,
          child: Form(
            key: form,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextFormField(controller: name, autofocus: existing == null, decoration: const InputDecoration(labelText: 'Name *', hintText: 'For example: New lead follow-up'), validator: (v) => (v ?? '').trim().isEmpty ? 'Give it a name' : null),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: module,
                decoration: const InputDecoration(labelText: 'Runs on'),
                items: [for (final e in sequenceModules.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => module = v ?? module),
              ),
              const SizedBox(height: 16),
              Text('Steps', style: Theme.of(c).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text('Day 0 is the day it starts.', style: TextStyle(fontSize: 12.5, color: AppColors.textSoft)),
              for (final (i, s) in steps.indexed)
                Padding(
                  key: ObjectKey(s.day),
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(
                      width: 76,
                      child: TextFormField(
                        controller: s.day,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: 'Day', counterText: '', isDense: true, semanticCounterText: 'Step ${i + 1} day'),
                        validator: (v) {
                          final d = int.tryParse(v ?? '');
                          if (d == null || d < 0 || d > 90) return '0 to 90';
                          if (i > 0 && d < (int.tryParse(steps[i - 1].day.text) ?? 0)) return 'Not before step $i';
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 130,
                      child: DropdownButtonFormField<String>(
                        initialValue: s.kind,
                        isDense: true,
                        decoration: const InputDecoration(labelText: 'Type', isDense: true),
                        items: [for (final k in stepKinds) DropdownMenuItem(value: k, child: Text(k))],
                        onChanged: (v) => setState(() => steps[i] = (day: s.day, kind: v ?? s.kind, text: s.text)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: s.text,
                        decoration: const InputDecoration(labelText: 'What to do *', isDense: true),
                        validator: (v) => (v ?? '').trim().isEmpty ? 'Say what to do' : null,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove step ${i + 1}',
                      onPressed: steps.length == 1 ? null : () => setState(() => steps.removeAt(i)),
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ]),
                ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: steps.length >= 12
                      ? null
                      : () => setState(() {
                            final last = int.tryParse(steps.last.day.text) ?? 0;
                            steps.add((day: TextEditingController(text: '${last + 2}'), kind: 'Email', text: TextEditingController()));
                          }),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add step'),
                ),
              ),
              const Divider(height: 24),
              SwitchListTile(contentPadding: EdgeInsets.zero, value: active, onChanged: (v) => setState(() => active = v), title: const Text('Active'), subtitle: const Text('Paused sequences cannot be started')),
              if (module == 'leads')
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: autoStart,
                  onChanged: (v) => setState(() => autoStart = v),
                  title: const Text('Start for every new lead'),
                  subtitle: const Text('New leads join this sequence by themselves'),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => form.currentState!.validate() ? Navigator.pop(c, true) : null, child: const Text('Save sequence')),
        ],
      ),
    ),
  );
  final record = <String, Object?>{
    ...?existing,
    'name': name.text.trim(), 'module': module, 'active': active, 'autoStart': module == 'leads' && autoStart,
    'steps': [for (final s in steps) {'day': int.tryParse(s.day.text) ?? 0, 'kind': s.kind, 'text': s.text.text.trim()}],
  };
  name.dispose();
  for (final s in steps) {
    s.day.dispose();
    s.text.dispose();
  }
  if (saved != true || !context.mounted) return;
  final store = ref.read(crmStoreProvider.notifier);
  await store.save('sequences', record);
  if (context.mounted) {
    existing == null ? ToastService.success(context, 'Sequence saved.') : ToastService.undoable(context, 'Sequence saved.', () => store.restore('sequences', [existing]));
  }
}

/// The button that does a step's work in one click: dial (then log the call), write the email, or open WhatsApp.
(String, IconData, VoidCallback)? _doIt(BuildContext context, WidgetRef ref, String module, Rec record, Rec step) {
  final phone = record['doNotCall'] == true ? null : telLink(record['phone']);
  final wa = record['doNotCall'] == true ? null : whatsAppLink(record['phone']);
  final email = '${record['email'] ?? ''}';
  final what = '${step['name']}'.replaceFirst(RegExp(r'^\w+: '), '').replaceFirst(RegExp(r' \(.*\)$'), '');
  return switch (step['stepKind']) {
    'Call' when phone != null => ('Call now', Icons.call_outlined, () {
        web.window.open(phone, '_blank', 'noopener');
        logCall(context, ref, module, record);
      }),
    'WhatsApp' when wa != null => ('Open WhatsApp', Icons.chat_outlined, () => web.window.open(wa, '_blank', 'noopener')),
    'Email' when email.contains('@') => ('Write the email', Icons.mail_outline, () => showCompose(context, to: email, subject: what)),
    _ => null,
  };
}
