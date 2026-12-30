import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../core/theme/app_colors.dart';
import '../core/theme/breakpoints.dart';
import '../data/insights.dart';
import '../data/modules.dart';
import '../data/rules.dart';
import '../models/module.dart';
import '../riverpod/access.dart';
import '../riverpod/providers.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/empty_state.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';
import '../widgets/toast/toast_service.dart';
import 'attachments.dart';
import 'common.dart';
import 'convert_wizard.dart';
import 'customer_view.dart';
import 'deal_panel.dart';
import 'deal_products.dart';
import 'emails.dart';
import 'log_call.dart';
import 'merge.dart';
import 'print_preview.dart';
import 'privacy.dart';
import 'record_form.dart';
import 'sla.dart';
import 'sequences.dart';
import 'stage_change.dart';

/// Modules that can hang off a record through a link field.
const _related = ['contacts', 'opportunities', 'cases', 'tasks', 'meetings', 'calls', 'documents', 'massEmails', 'targetLists', 'users'];

/// Records that can carry a follow-up reminder.
const _followUp = ['leads', 'contacts', 'accounts', 'cases'];

/// Fields changed from their own chips or flows, not by clicking the value.
const _notInline = {'status', 'stage', 'probability', 'nextStep', 'nextStepDate', 'lostReason', 'customerCode', 'leadId', 'respondedAt', 'resolvedAt'};

class RecordDetail extends ConsumerStatefulWidget {
  const RecordDetail({super.key, required this.module, required this.id, this.header, this.extra, this.related, this.showDetails = true, this.showStream = true});
  final String module;
  final String id;

  /// Extras used by composite views such as Customer 360.
  final Widget? header;
  final Widget? extra;
  final List<String>? related;
  final bool showDetails;
  final bool showStream;

  @override
  ConsumerState<RecordDetail> createState() => _RecordDetailState();
}

class _RecordDetailState extends ConsumerState<RecordDetail> {
  final _note = TextEditingController();
  bool _allFields = false;

  @override
  void initState() {
    super.initState();
    final key = '${widget.module}/${widget.id}';
    // Providers must not change while the tree is building.
    Future.microtask(() {
      if (!mounted) return;
      ref.read(recentProvider.notifier).update((s) => [key, ...s.where((k) => k != key)].take(5).toList());
    });
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// Saves one changed field, with Undo in the confirmation.
  Future<void> _saveField(Rec r, String key, Object? value) async {
    final store = ref.read(crmStoreProvider.notifier);
    try {
      await store.save(widget.module, {...r, key: value});
      if (mounted) ToastService.undoable(context, 'Saved.', () => store.restore(widget.module, [r]));
    } catch (_) {
      if (mounted) ToastService.error(context, 'Could not save — Nothing was changed. Try again in a moment.');
    }
  }

  /// Edits one value in place, without opening the whole form.
  Future<void> _editField(FieldDef f, Rec r) async {
    final current = r[f.key];
    switch (f.type) {
      case FieldType.toggle:
        return _saveField(r, f.key, current != true);
      case FieldType.date || FieldType.dateTime:
        final now = (current as DateTime?) ?? DateTime.now();
        final picked = await showDatePicker(context: context, initialDate: now, firstDate: DateTime(2020), lastDate: DateTime(2035), helpText: f.label);
        if (picked == null) return;
        return _saveField(r, f.key, f.type == FieldType.dateTime ? DateTime(picked.year, picked.month, picked.day, now.hour, now.minute) : picked);
      case FieldType.choice:
        final picked = await showDialog<String>(
          context: context,
          builder: (c) => SimpleDialog(title: Text(f.label), children: [
            if (!f.required) SimpleDialogOption(onPressed: () => Navigator.pop(c, ''), child: const Text('None')),
            for (final o in f.options) SimpleDialogOption(onPressed: () => Navigator.pop(c, o), child: Text(choiceLabel(o), style: TextStyle(fontWeight: o == current ? FontWeight.w700 : null))),
          ]),
        );
        if (picked == null) return;
        return _saveField(r, f.key, picked.isEmpty ? null : picked);
      default:
        final numeric = const [FieldType.money, FieldType.number, FieldType.percent].contains(f.type);
        final text = TextEditingController(text: current == null ? '' : '$current');
        String? error;
        final value = await showDialog<String>(
          context: context,
          builder: (c) => StatefulBuilder(
            builder: (c, setState) {
              void submit() {
                final v = text.text.trim();
                final problem = v.isEmpty
                    ? (f.required ? '${f.label} is required' : null)
                    : numeric && (num.tryParse(v) ?? -1) < 0
                        ? 'Enter a number of 0 or more'
                        : f.type == FieldType.email && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)
                            ? 'Enter a valid email'
                            : null;
                if (problem != null) return setState(() => error = problem);
                Navigator.pop(c, v);
              }

              return AlertDialog(
                title: Text(f.label),
                content: SizedBox(
                  width: 400,
                  child: TextField(
                    controller: text,
                    autofocus: true,
                    minLines: f.type == FieldType.multiline ? 3 : 1,
                    maxLines: f.type == FieldType.multiline ? 8 : 1,
                    keyboardType: numeric ? TextInputType.number : null,
                    decoration: InputDecoration(labelText: f.label, errorText: error),
                    onSubmitted: f.type == FieldType.multiline ? null : (_) => submit(),
                  ),
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
                  ElevatedButton(onPressed: submit, child: const Text('Save')),
                ],
              );
            },
          ),
        ).whenComplete(text.dispose);
        if (value == null) return;
        return _saveField(r, f.key, value.isEmpty ? null : (numeric ? num.parse(value) : value));
    }
  }

  void _open(String? url) {
    if (url != null) web.window.open(url, '_blank', 'noopener');
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(moduleProvider(widget.module));
    final r = ref.watch(recordsProvider(widget.module)).where((r) => r['id'] == widget.id).firstOrNull;
    final go = ref.read(routeProvider.notifier).go;
    if (r == null) {
      return const EmptyState(title: 'Record not found', message: 'It may have been deleted, or merged into another record.');
    }
    final stage = m.statusField == null ? null : m.field(m.statusField!);
    final role = ref.watch(roleProvider);
    final notes = ref.watch(recordsProvider('notes')).where((n) => n['parent'] == widget.id).toList();
    final isDeal = widget.module == 'opportunities';

    // Empty fields are hidden until asked for, so the page shows what is known.
    // On a deal, the facts card above already shows amount, close date, probability, owner, stage and next step.
    const dealFacts = {'nextStep', 'nextStepDate', 'amount', 'closeDate', 'probability', 'ownerId', 'stage'};
    // On a case, the Service level card shows when it was answered and resolved.
    final fields = m.fields
        .skip(1)
        .where((f) => !(isDeal && dealFacts.contains(f.key)) && !(f.key == 'lostReason' && r['stage'] != 'Lost') && !(widget.module == 'cases' && (f.key == 'respondedAt' || f.key == 'resolvedAt')))
        .toList();
    final empty = fields.where((f) => display(ref, f, r[f.key]).isEmpty).length;
    final shown = _allFields ? fields : fields.where((f) => display(ref, f, r[f.key]).isNotEmpty).toList();
    final details = SectionCard(
      title: 'Details',
      action: empty == 0 ? null : TextButton(onPressed: () => setState(() => _allFields = !_allFields), child: Text(_allFields ? 'Hide empty fields' : 'Show all fields ($empty empty)')),
      child: LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth < 420 ? c.maxWidth : (c.maxWidth - 16) / 2;
        return Wrap(spacing: 16, runSpacing: 16, children: [
          for (final f in shown)
            SizedBox(
              width: f.type == FieldType.multiline ? c.maxWidth : w,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(f.label, style: TextStyle(fontSize: 12, color: AppColors.textSoft)),
                const SizedBox(height: 3),
                role.write && f.type != FieldType.link && !_notInline.contains(f.key)
                    ? Tooltip(
                        message: 'Edit ${f.label}',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => _editField(f, r),
                          child: Row(children: [
                            Flexible(child: valueView(context, ref, f, r[f.key])),
                            const SizedBox(width: 6),
                            Icon(Icons.edit_outlined, size: 13, color: AppColors.textFaint),
                          ]),
                        ),
                      )
                    : valueView(context, ref, f, r[f.key]),
              ]),
            ),
        ]);
      }),
    );

    final related = <Widget>[
      if (isDeal) ...[DealProductsCard(deal: r), const SizedBox(height: 16)],
      if (const ['leads', 'contacts', 'opportunities'].contains(widget.module) && (widget.module != 'leads' || r['status'] != 'Converted')) ...[
        SequenceCard(module: widget.module, record: r),
        const SizedBox(height: 16),
      ],
      if (const ['accounts', 'contacts', 'leads', 'opportunities', 'cases'].contains(widget.module)) ...[AttachmentsCard(recordId: widget.id), const SizedBox(height: 16)],
      for (final id in widget.related ?? _related)
        for (final link in moduleById[id]!.fields.where((f) => f.link == widget.module && f.key != 'ownerId'))
          _relatedCard(id, link),
      if (widget.module == 'leads') ...[LeadScoreCard(lead: r), const SizedBox(height: 16)],
      if (widget.module == 'users') for (final id in ['accounts', 'opportunities', 'tasks']) _relatedCard(id, moduleById[id]!.field('ownerId')!),
      // Every record keeps its own audit trail.
      if (widget.module != 'users') ...[HistoryCard(id: widget.id), const SizedBox(height: 16)],
    ];

    final stream = SectionCard(
      title: 'Activity Stream',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (role.write && const ['leads', 'accounts', 'contacts', 'opportunities'].contains(widget.module)) ...[
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(icon: const Icon(Icons.call_outlined, size: 16), label: const Text('Log call'), onPressed: () => logCall(context, ref, widget.module, r)),
            if (widget.module != 'leads')
              OutlinedButton.icon(
                icon: const Icon(Icons.event_outlined, size: 16),
                label: const Text('Schedule meeting'),
                onPressed: () => showRecordForm(context, 'meetings', initial: {
                  'name': 'Meeting - ${r[m.titleKey]}',
                  'status': 'Planned',
                  'date': DateTime.now(),
                  'accountId': widget.module == 'accounts' ? widget.id : r['accountId'],
                  if (widget.module == 'contacts') 'contactId': widget.id,
                }),
              ),
          ]),
          const SizedBox(height: 12),
        ],
        if (role.write) ...[
          TextField(controller: _note, minLines: 2, maxLines: 4, decoration: const InputDecoration(hintText: 'Write a note for your team')),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton(
              onPressed: () async {
                if (_note.text.trim().isEmpty) return ToastService.warning(context, 'Write something first.');
                try {
                  await ref.read(crmStoreProvider.notifier).save('notes', {'parent': widget.id, 'name': _note.text.trim(), 'date': DateTime.now()});
                  _note.clear();
                  if (context.mounted) ToastService.success(context, 'Note posted.');
                } catch (_) {
                  if (context.mounted) ToastService.error(context, 'Could not post the note — Your text is still here. Try again in a moment.');
                }
              },
              child: const Text('Post note'),
            ),
          ),
        ],
        for (final n in notes) _event(Icons.sticky_note_2_outlined, '${n['name']}', n['date'] as DateTime),
        if (r['createdAt'] != null) _event(Icons.add_circle_outline, '${m.singular} created', r['createdAt'] as DateTime),
      ]),
    );

    final tel = telLink(r['phone']);
    final primary = !role.write
        ? null
        : widget.module == 'leads' && r['status'] != 'Converted'
            ? ElevatedButton(onPressed: () => showConvertWizard(context, r), child: const Text('Convert'))
            : isDeal && isOpenDeal(r)
                ? ElevatedButton.icon(onPressed: () => setNextStep(context, ref, r), icon: const Icon(Icons.flag_outlined, size: 18), label: const Text('Next step'))
                : null;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: '${r[m.titleKey]}', subtitle: m.singular, actions: [
        ?primary,
        // Labelled, so they read the same on a phone (no hover there). Dial, then log how it went while it is fresh.
        if (tel != null && r['doNotCall'] != true)
          Tooltip(
            message: 'Call ${r['phone']}',
            child: OutlinedButton.icon(
              onPressed: () {
                _open(tel);
                if (role.write) logCall(context, ref, widget.module, r);
              },
              icon: const Icon(Icons.call_outlined, size: 18),
              label: const Text('Call'),
            ),
          ),
        if (tel != null && r['doNotCall'] != true && phoneOrEmailModules.contains(widget.module))
          OutlinedButton.icon(onPressed: () => _open(whatsAppLink(r['phone'])), icon: const Icon(Icons.chat_outlined, size: 18), label: const Text('WhatsApp')),
        if (role.write && r['email'] != null)
          OutlinedButton.icon(onPressed: () => showCompose(context, to: '${r['email']}'), icon: const Icon(Icons.mail_outline, size: 18), label: const Text('Email')),
        if (role.write && _followUp.contains(widget.module))
          Tooltip(
            message: 'Set a follow-up reminder',
            child: OutlinedButton.icon(onPressed: () => scheduleFollowUp(context, ref, widget.module, r), icon: const Icon(Icons.alarm_add, size: 18), label: const Text('Follow up')),
          ),
        if (role.write) IconButton(tooltip: 'Edit', onPressed: () => showRecordForm(context, widget.module, initial: r), icon: const Icon(Icons.edit_outlined)),
        PopupMenuButton<String>(
          tooltip: 'More actions',
          icon: const Icon(Icons.more_horiz),
          onSelected: (a) async {
            if (a == 'customer') return showCustomerView(context, r);
            if (a == 'print') return showPrintPreview(context, ref, m, r);
            if (a == 'merge') return showMerge(context, ref, widget.module, r);
            if (a == 'privacyExport') return exportPersonalData(context, ref, widget.module, r);
            if (a == 'privacyErase') {
              await erasePersonalDataFlow(context, ref, widget.module, r);
              return;
            }
            if (a == 'copy') {
              await showRecordForm(context, widget.module, initial: {...r}..remove('id')..remove('createdAt'));
              return;
            }
            if (!await confirmDestructive(context, title: 'Delete ${m.singular.toLowerCase()}?', message: 'You can undo this for a few seconds afterwards.')) return;
            if (!context.mounted) return;
            if (await deleteWithUndo(context, ref, widget.module, {widget.id})) go(isDeal ? 'pipeline' : widget.module);
          },
          itemBuilder: (_) => [
            if (widget.module == 'accounts') const PopupMenuItem(value: 'customer', child: Text('Customer view')),
            const PopupMenuItem(value: 'print', child: Text('Print preview')),
            if (role.write) const PopupMenuItem(value: 'copy', child: Text('Duplicate')),
            if (role.write && role.delete && mergeModules.contains(widget.module)) const PopupMenuItem(value: 'merge', child: Text('Merge a duplicate…')),
            if (const ['leads', 'contacts'].contains(widget.module)) const PopupMenuItem(value: 'privacyExport', child: Text('Download personal data')),
            if (role.delete && const ['leads', 'contacts'].contains(widget.module) && r['erasedAt'] == null)
              const PopupMenuItem(value: 'privacyErase', child: Text('Erase personal data…')),
            if (role.delete) const PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ]),
      if (stage != null) ...[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final s in pickableStatuses(widget.module, stage.options, r[stage.key]))
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(choiceLabel(s)),
                  selected: r[stage.key] == s,
                  onSelected: !role.write ? null : (_) => changeStatus(context, ref, widget.module, stage.key, r, s),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 16),
      ],
      if (isDeal) ...[_dealFacts(r, role.write), const SizedBox(height: 16)],
      if (widget.module == 'cases') ...[SlaCard(caseRecord: r), const SizedBox(height: 16)],
      ?widget.header,
      if (isDeal) DealPanel(deal: r),
      if (context.screenWidth < 1200 || !widget.showStream) ...[
        if (widget.showDetails) ...[details, const SizedBox(height: 16)],
        ?widget.extra,
        ...related,
        if (widget.showStream) stream,
      ] else
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (widget.showDetails) ...[details, const SizedBox(height: 16)], ?widget.extra, ...related])),
          const SizedBox(width: 16),
          Expanded(flex: 2, child: stream),
        ]),
    ]);
  }

  /// The few facts a salesperson looks for first: value, close date, owner and the next step.
  Widget _dealFacts(Rec r, bool write) {
    final problem = nextStepProblem(r);
    final m = ref.read(moduleProvider('opportunities'));
    Widget fact(String label, String value, {String? edit}) {
      final body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(fontSize: 12, color: AppColors.textSoft)),
        const SizedBox(height: 3),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: Text(value.isEmpty ? '—' : value, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
          if (edit != null && write) ...[const SizedBox(width: 6), Icon(Icons.edit_outlined, size: 13, color: AppColors.textFaint)],
        ]),
      ]);
      return SizedBox(
        width: 140,
        child: edit == null || !write ? body : Tooltip(message: 'Edit $label', child: InkWell(borderRadius: BorderRadius.circular(6), onTap: () => _editField(m.field(edit)!, r), child: body)),
      );
    }

    final step = '${r['nextStep'] ?? ''}';
    final stepDate = r['nextStepDate'] as DateTime?;
    return SectionCard(
      child: Wrap(spacing: 24, runSpacing: 16, crossAxisAlignment: WrapCrossAlignment.end, children: [
        fact('Amount', money((r['amount'] as num?) ?? 0), edit: 'amount'),
        fact('Close date', r['closeDate'] == null ? '' : dateFmt.format(r['closeDate'] as DateTime), edit: 'closeDate'),
        fact('Owner', titleOf(ref, 'users', r['ownerId'])),
        if (isOpenDeal(r))
          SizedBox(
            width: 300,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Next step', style: TextStyle(fontSize: 12, color: AppColors.textSoft)),
              const SizedBox(height: 3),
              Row(children: [
                Icon(problem == null ? Icons.flag_outlined : Icons.warning_amber_rounded, size: 18, color: problem == null ? AppColors.blue600 : AppColors.amber),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    step.isEmpty ? 'No next step yet' : '$step${stepDate == null ? '' : ' · ${dateFmt.format(stepDate)}'}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: problem == null ? null : AppColors.amber),
                  ),
                ),
              ]),
            ]),
          ),
      ]),
    );
  }

  Widget _event(IconData icon, String text, DateTime at) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: AppColors.blue600),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
          Text(dateTimeFmt.format(at), style: TextStyle(fontSize: 12, color: AppColors.textFaint)),
        ]),
      );

  Widget _relatedCard(String id, FieldDef link) {
    final m = moduleById[id]!;
    final rows = ref.watch(recordsProvider(id)).where((r) => r[link.key] == widget.id).toList();
    final meta = m.fields.where((f) => f.list && f.key != link.key).skip(1).take(2).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: SectionCard(
        title: '${m.label} (${rows.length})',
        action: !ref.watch(roleProvider).write ? null : TextButton.icon(
          onPressed: () => showRecordForm(context, id, initial: {link.key: widget.id}),
          icon: const Icon(Icons.add, size: 16),
          label: Text('Add ${m.singular.toLowerCase()}'),
        ),
        child: rows.isEmpty
            ? Text('None linked yet.', style: TextStyle(color: AppColors.textFaint))
            : Column(children: [
                for (final r in rows.take(5))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text('${r['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(meta.map((f) => display(ref, f, r[f.key])).where((s) => s.isNotEmpty).join(' · ')),
                    trailing: const Icon(Icons.chevron_right, size: 18),
                    onTap: () => ref.read(routeProvider.notifier).go('$id/${r['id']}'),
                  ),
                if (rows.length > 5)
                  TextButton(onPressed: () => ref.read(routeProvider.notifier).go(id), child: Text('View all ${m.label.toLowerCase()}')),
              ]),
      ),
    );
  }
}
