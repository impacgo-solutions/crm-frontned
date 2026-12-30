import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/module.dart';
import '../riverpod/providers.dart';
import '../widgets/toast/toast_service.dart';

/// Paste-CSV import: header row is matched to field labels.
Future<void> showImportDialog(BuildContext context, String module) =>
    showDialog<void>(context: context, builder: (_) => _ImportDialog(module));

class _ImportDialog extends ConsumerStatefulWidget {
  const _ImportDialog(this.module);
  final String module;

  @override
  ConsumerState<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends ConsumerState<_ImportDialog> {
  final _text = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _import(ModuleDef m) async {
    final lines = _text.text.split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.length < 2) return setState(() => _error = 'Add a header row and at least one data row.');
    final headers = lines.first.split(',').map((h) => h.trim().toLowerCase()).toList();
    final fields = [for (final h in headers) m.fields.where((f) => f.label.toLowerCase() == h).firstOrNull];
    if (!fields.contains(m.fields.first)) return setState(() => _error = 'The "${m.fields.first.label}" column is required.');
    final store = ref.read(crmStoreProvider.notifier);
    var count = 0;
    for (final line in lines.skip(1)) {
      final cells = line.split(',');
      final rec = <String, Object?>{};
      for (var i = 0; i < cells.length && i < fields.length; i++) {
        final f = fields[i];
        final v = cells[i].trim();
        if (f == null || v.isEmpty) continue;
        final value = switch (f.type) {
          FieldType.money || FieldType.number || FieldType.percent => num.tryParse(v),
          FieldType.date || FieldType.dateTime => DateTime.tryParse(v),
          FieldType.toggle => v.toLowerCase() == 'yes',
          FieldType.choice => f.options.contains(v) ? v : null,
          FieldType.link => ref.read(recordsProvider(f.link!)).where((r) => r['name'] == v).firstOrNull?['id'],
          _ => v,
        };
        if (value != null) rec[f.key] = value;
      }
      if (rec[m.titleKey] == null) continue;
      await store.save(widget.module, rec);
      count++;
    }
    if (!mounted) return;
    ToastService.success(context, '$count records imported, ${lines.length - 1 - count} skipped.');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(moduleProvider(widget.module));
    final sample = m.fields.take(3).map((f) => f.label).join(',');
    return AlertDialog(
      title: Text('Import ${m.label}'),
      content: SizedBox(
        width: 480,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Paste CSV with a header row, for example: $sample', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          TextField(controller: _text, minLines: 6, maxLines: 10, decoration: InputDecoration(labelText: 'CSV text', errorText: _error)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(onPressed: () => _import(m), child: const Text('Import')),
      ],
    );
  }
}
