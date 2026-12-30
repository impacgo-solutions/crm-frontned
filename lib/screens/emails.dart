import '../riverpod/access.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/breakpoints.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../widgets/empty_state.dart';
import '../widgets/page_header.dart';
import '../widgets/search_field.dart';
import '../widgets/section_card.dart';
import '../widgets/toast/toast_service.dart';
import 'common.dart';

const _folders = ['Inbox', 'Sent', 'Drafts', 'Archive', 'Trash'];

Future<void> showCompose(BuildContext context, {String to = '', String subject = '', String body = '', Rec? draft}) {
  if (!ProviderScope.containerOf(context, listen: false).read(roleProvider).write) {
    ToastService.warning(context, 'Your role can view but not send messages.');
    return Future.value();
  }
  return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _Compose(to: to, subject: subject, body: body, draft: draft));
}

class _Compose extends ConsumerStatefulWidget {
  const _Compose({required this.to, required this.subject, required this.body, this.draft});
  final String to, subject, body;
  final Rec? draft;

  @override
  ConsumerState<_Compose> createState() => _ComposeState();
}

class _ComposeState extends ConsumerState<_Compose> {
  final _form = GlobalKey<FormState>();
  late final _to = TextEditingController(text: widget.to);
  late final _subject = TextEditingController(text: widget.subject);
  late final _body = TextEditingController(text: widget.body);

  @override
  void dispose() {
    _to.dispose();
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _save(String folder) async {
    if (folder == 'Sent' && !_form.currentState!.validate()) return;
    await ref.read(crmStoreProvider.notifier).save('emails', {
      ...?widget.draft,
      'folder': folder, 'from': 'aarav@impacgo.example', 'to': _to.text.trim(),
      'name': _subject.text.trim().isEmpty ? '(no subject)' : _subject.text.trim(), 'body': _body.text, 'date': DateTime.now(), 'read': true,
    });
    if (!mounted) return;
    ToastService.success(context, folder == 'Sent' ? 'Email sent (simulated).' : 'Draft saved.');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final templates = ref.watch(recordsProvider('emailTemplates'));
    return AlertDialog(
      title: const Text('Compose email'),
      scrollable: true,
      content: SizedBox(
        width: 600,
        child: Form(
          key: _form,
          child: Column(children: [
            DropdownButtonFormField<Rec>(
              decoration: const InputDecoration(labelText: 'Use template'),
              items: [for (final t in templates) DropdownMenuItem(value: t, child: Text('${t['name']}'))],
              onChanged: (t) {
                _subject.text = '${t?['subject'] ?? ''}';
                _body.text = '${t?['body'] ?? ''}';
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _to,
              decoration: const InputDecoration(labelText: 'To *'),
              validator: (v) => (v ?? '').contains('@') ? null : 'Enter a recipient email',
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _subject, decoration: const InputDecoration(labelText: 'Subject *'), validator: (v) => (v ?? '').trim().isEmpty ? 'Enter a subject' : null),
            const SizedBox(height: 12),
            TextFormField(controller: _body, minLines: 8, maxLines: 12, decoration: const InputDecoration(labelText: 'Message', alignLabelWithHint: true)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Discard')),
        OutlinedButton(onPressed: () => _save('Drafts'), child: const Text('Save draft')),
        ElevatedButton(onPressed: () => _save('Sent'), child: const Text('Send')),
      ],
    );
  }
}

class EmailsScreen extends ConsumerStatefulWidget {
  const EmailsScreen({super.key});

  @override
  ConsumerState<EmailsScreen> createState() => _EmailsScreenState();
}

class _EmailsScreenState extends ConsumerState<EmailsScreen> {
  String _folder = 'Inbox';
  String _query = '';
  String? _open;

  Future<void> _update(Rec e, Rec changes) => ref.read(crmStoreProvider.notifier).save('emails', {...e, ...changes});

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(recordsProvider('emails'));
    final list = all
        .where((e) => e['folder'] == _folder && '${e['name']} ${e['from']} ${e['to']}'.toLowerCase().contains(_query.toLowerCase()))
        .toList()
      ..sort((a, b) => (b['date'] as DateTime).compareTo(a['date'] as DateTime));
    final open = list.where((e) => e['id'] == _open).firstOrNull;
    final wide = !context.isCompact;

    final inbox = AppCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: list.isEmpty
          ? const EmptyState(title: 'Nothing here', message: 'This folder has no messages.')
          : Column(children: [
              for (final e in list)
                ListTile(
                  selected: e['id'] == _open,
                  selectedTileColor: AppColors.blue50,
                  title: Text('${e['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: e['read'] == true ? FontWeight.w400 : FontWeight.w700)),
                  subtitle: Text(_folder == 'Sent' || _folder == 'Drafts' ? 'To: ${e['to']}' : '${e['from']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Text(dateTimeFmt.format(e['date'] as DateTime), style: TextStyle(fontSize: 11.5, color: AppColors.textFaint)),
                  onTap: () {
                    if (_folder == 'Drafts') {
                      showCompose(context, to: '${e['to']}', subject: '${e['name']}', body: '${e['body']}', draft: e);
                      return;
                    }
                    setState(() => _open = e['id'] as String);
                    if (e['read'] != true) _update(e, {'read': true});
                  },
                ),
            ]),
    );

    final reader = open == null
        ? const SectionCard(child: EmptyState(title: 'Select a message', message: 'It opens here.', compact: true))
        : SectionCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${open['name']}', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text('From ${open['from']}\nTo ${open['to']}', style: TextStyle(color: AppColors.textSoft, fontSize: 13)),
              const Divider(height: 28),
              SelectableText('${open['body']}'),
              const SizedBox(height: 20),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (!wide) OutlinedButton(onPressed: () => setState(() => _open = null), child: const Text('Back')),
                ElevatedButton(onPressed: () => showCompose(context, to: '${open['from']}', subject: 'Re: ${open['name']}'), child: const Text('Reply')),
                OutlinedButton(onPressed: () => showCompose(context, subject: 'Fwd: ${open['name']}', body: '${open['body']}'), child: const Text('Forward')),
                OutlinedButton(
                  onPressed: () async {
                    await _update(open, {'folder': _folder == 'Archive' ? 'Inbox' : 'Archive'});
                    if (context.mounted) ToastService.success(context, _folder == 'Archive' ? 'Moved to Inbox.' : 'Archived.');
                  },
                  child: Text(_folder == 'Archive' ? 'Move to Inbox' : 'Archive'),
                ),
                OutlinedButton(
                  onPressed: () async {
                    await _update(open, {'folder': _folder == 'Trash' ? 'Inbox' : 'Trash'});
                    if (context.mounted) ToastService.success(context, _folder == 'Trash' ? 'Restored.' : 'Moved to Trash.');
                  },
                  child: Text(_folder == 'Trash' ? 'Restore' : 'Delete'),
                ),
                if (ref.watch(roleProvider).write) TextButton(
                  onPressed: () async {
                    await ref.read(crmStoreProvider.notifier).save('cases', {
                      'name': open['name'], 'status': 'New', 'priority': 'Normal', 'description': open['body'],
                      'accountId': open['accountId'], 'contactId': open['contactId'],
                    });
                    if (context.mounted) ToastService.success(context, 'Case created from email.');
                  },
                  child: const Text('Create case'),
                ),
              ]),
            ]),
          );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: 'Emails', subtitle: 'Demo mailbox: nothing is sent or received', actions: [
        ElevatedButton.icon(onPressed: () => showCompose(context), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Compose')),
      ]),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final f in _folders)
          ChoiceChip(
            label: Text('$f (${all.where((e) => e['folder'] == f).length})'),
            selected: _folder == f,
            onSelected: (_) => setState(() {
              _folder = f;
              _open = null;
            }),
          ),
        AppSearchField(hintText: 'Search mail', width: 240, onChanged: (v) => setState(() => _query = v)),
      ]),
      const SizedBox(height: 14),
      if (wide)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 2, child: inbox),
          const SizedBox(width: 16),
          Expanded(flex: 3, child: reader),
        ])
      else
        open == null ? inbox : reader,
    ]);
  }
}
