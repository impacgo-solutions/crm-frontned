import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import 'common.dart';
import '../models/module.dart';
import '../riverpod/access.dart';
import '../riverpod/providers.dart';
import '../widgets/section_card.dart';
import '../widgets/status_badge.dart';
import '../widgets/toast/toast_service.dart';
import 'attachments.dart';

/// Preview of what one customer would see in a self-service portal. Pipeline,
/// scores, notes and internal cases are deliberately left out.
Future<void> showCustomerView(BuildContext context, Rec account) =>
    showDialog<void>(context: context, builder: (_) => Dialog.fullscreen(child: _CustomerView(account)));

class _CustomerView extends ConsumerStatefulWidget {
  const _CustomerView(this.account);
  final Rec account;

  @override
  ConsumerState<_CustomerView> createState() => _CustomerViewState();
}

class _CustomerViewState extends ConsumerState<_CustomerView> {
  final _subject = TextEditingController();

  @override
  void dispose() {
    _subject.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.account['id'] as String;
    final erp = ref.watch(erpProvider);
    final cases = ref.watch(recordsProvider('cases')).where((c) => c['accountId'] == id && c['internal'] != true).toList();
    final files = (ref.watch(attachmentsProvider)[id] ?? const []).where((f) => f.shared).toList();

    Widget card(String title, List<(String, String, String)> rows) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: SectionCard(
            title: title,
            child: rows.isEmpty
                ? Text('Nothing to show.', style: TextStyle(color: AppColors.textFaint))
                : Column(children: [
                    for (final (name, detail, status) in rows)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(detail),
                        trailing: status.isEmpty ? null : StatusBadge(status: status),
                      ),
                  ]),
          ),
        );
    List<(String, String, String)> docs(String key) => [
          for (final d in (erp[key] ?? const <Rec>[]).where((d) => d['accountId'] == id)) ('${d['id']}', money((d['amount'] as num?) ?? 0), '${d['status']}'),
        ];

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        leading: IconButton(tooltip: 'Close preview', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        title: Text('Customer view · ${widget.account['name']}', style: const TextStyle(fontSize: 16)),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Demo preview. The customer cannot sign in yet.', style: TextStyle(color: AppColors.textSoft)),
              const SizedBox(height: 16),
              card('Your orders', docs('salesOrders')),
              card('Your invoices', docs('invoices')),
              card('Your support requests', [for (final c in cases) ('${c['name']}', '${c['type'] ?? ''}', '${c['status']}')]),
              card('Shared files', [for (final f in files) (f.name, f.size, '')]),
              if (ref.watch(roleProvider).write)
                SectionCard(
                  title: 'Raise a request',
                  child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    TextField(controller: _subject, decoration: const InputDecoration(hintText: 'What do you need help with?')),
                    const SizedBox(height: 8),
                    ElevatedButton(
                      onPressed: () async {
                        if (_subject.text.trim().isEmpty) return ToastService.warning(context, 'Describe the request first.');
                        await ref.read(crmStoreProvider.notifier).save('cases', {'name': _subject.text.trim(), 'accountId': id, 'type': 'Service Request', 'status': 'New', 'priority': 'Normal'});
                        _subject.clear();
                        if (context.mounted) ToastService.success(context, 'Request sent.');
                      },
                      child: const Text('Send request'),
                    ),
                  ]),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}
