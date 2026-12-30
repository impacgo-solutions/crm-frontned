import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../core/utils/csv.dart';
import '../data/modules.dart';
import '../models/module.dart';
import '../riverpod/access.dart';
import '../riverpod/providers.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';
import '../widgets/toast/toast_service.dart';
import 'common.dart';

/// One audit line in words: "Stage: Prospecting → Negotiation", "Created", "Deleted".
String changeText(WidgetRef ref, Rec h) {
  if (h['field'] == null) return '${h['label']}';
  final f = moduleById['${h['module']}']?.field('${h['field']}');
  String show(Object? v) {
    if (v == null || v == '') return '—';
    if (v == '(erased)') return '(erased)';
    if (f != null) {
      final s = display(ref, f, v);
      return s.isEmpty ? '—' : s;
    }
    return v is DateTime ? dateFmt.format(v) : '$v';
  }

  return '${h['label']}: ${show(h['from'])} → ${show(h['to'])}';
}

String _kind(Object? module) => moduleById['$module']?.singular ?? '$module';

/// Administration > Audit Log: every create, change, delete and restore, with who and when.
class AuditLogScreen extends ConsumerStatefulWidget {
  const AuditLogScreen({super.key});

  @override
  ConsumerState<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends ConsumerState<AuditLogScreen> {
  String _q = '';
  String? _module;
  String? _user;
  String _period = 'All time';
  int _shown = 50;

  static const _periods = {'Today': 1, 'Last 7 days': 7, 'Last 30 days': 30, 'All time': 0};

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(recordsProvider('history'));
    final go = ref.read(routeProvider.notifier).go;
    final now = DateTime.now();
    final days = _periods[_period]!;
    final since = days == 0 ? null : DateTime(now.year, now.month, now.day - (days - 1));
    final q = _q.trim().toLowerCase();
    final rows = [
      for (final h in all)
        if ((_module == null || h['module'] == _module) &&
            (_user == null || h['by'] == _user) &&
            (since == null || !(h['date'] as DateTime).isBefore(since)) &&
            (q.isEmpty || '${h['name']} ${h['label']}'.toLowerCase().contains(q)))
          h,
    ];
    final modulesUsed = {for (final h in all) '${h['module']}'}.toList()..sort((a, b) => _kind(a).compareTo(_kind(b)));
    final users = {for (final h in all) if (h['by'] != null) '${h['by']}'};
    final shown = rows.take(_shown).toList();

    void export() {
      downloadCsv('audit_log', ['When', 'User', 'Type', 'Record', 'Change'], [
        for (final h in rows)
          [dateTimeFmt.format(h['date'] as DateTime), h['by'] == null ? '' : titleOf(ref, 'users', h['by']), _kind(h['module']), '${h['name']}', changeText(ref, h)],
      ]);
      ToastService.success(context, 'Exported ${rows.length} changes.');
    }

    Widget dropdown<T>(String label, T value, Map<T, String> options, ValueChanged<T> onChanged) => SizedBox(
          width: 190,
          child: DropdownButtonFormField<T>(
            key: ValueKey('$label-$value'),
            initialValue: value,
            isExpanded: true,
            decoration: InputDecoration(labelText: label, isDense: true),
            items: [for (final e in options.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() {
              onChanged(v as T);
              _shown = 50;
            }),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(
        title: 'Audit Log',
        subtitle: '${rows.length} of ${all.length} changes · who created, changed, deleted or restored what, and when',
        actions: [OutlinedButton.icon(onPressed: rows.isEmpty ? null : export, icon: const Icon(Icons.download_outlined, size: 15), label: const Text('Export CSV'))],
      ),
      const HelpBanner(
          id: 'auditLog',
          text: 'Every edit is recorded with the old and the new value, the person and the time; it cannot be changed or deleted. Open a record to see its own history.'),
      SectionCard(
        child: Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 240,
            child: TextField(
              decoration: const InputDecoration(labelText: 'Search record or field', prefixIcon: Icon(Icons.search, size: 18), isDense: true),
              onChanged: (v) => setState(() {
                _q = v;
                _shown = 50;
              }),
            ),
          ),
          dropdown<String?>('Type', _module, {null: 'All types', for (final m in modulesUsed) m: _kind(m)}, (v) => _module = v),
          dropdown<String?>('User', _user, {null: 'Everyone', for (final u in users) u: titleOf(ref, 'users', u)}, (v) => _user = v),
          dropdown<String>('Period', _period, {for (final p in _periods.keys) p: p}, (v) => _period = v),
        ]),
      ),
      const SizedBox(height: 16),
      SectionCard(
        title: 'Changes',
        hint: rows.length > shown.length ? 'Showing ${shown.length} of ${rows.length}' : null,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
        child: rows.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: Text(all.isEmpty ? 'Nothing changed yet in this session. Edit any record and the change appears here.' : 'No changes match these filters.',
                    style: TextStyle(color: AppColors.textFaint)))
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    showCheckboxColumn: false,
                    headingRowHeight: 44,
                    dataRowMinHeight: 44,
                    dataRowMaxHeight: 56,
                    headingTextStyle: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textSoft),
                    columns: const [DataColumn(label: Text('When')), DataColumn(label: Text('User')), DataColumn(label: Text('Record')), DataColumn(label: Text('Change'))],
                    rows: [
                      for (final h in shown)
                        DataRow(
                          onSelectChanged: h['label'] == 'Deleted' ? null : (_) => go('${h['module']}/${h['parent']}'),
                          cells: [
                            DataCell(Text(dateTimeFmt.format(h['date'] as DateTime), style: const TextStyle(fontSize: 13))),
                            DataCell(Text(h['by'] == null ? '—' : titleOf(ref, 'users', h['by']), style: const TextStyle(fontSize: 13))),
                            DataCell(Text('${_kind(h['module'])}: ${h['name']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
                            DataCell(ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 420),
                              child: Text(changeText(ref, h), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                            )),
                          ],
                        ),
                    ],
                  ),
                ),
                if (rows.length > shown.length)
                  Align(alignment: Alignment.center, child: TextButton(onPressed: () => setState(() => _shown += 50), child: Text('Show ${(rows.length - shown.length).clamp(0, 50)} more'))),
              ]),
      ),
    ]);
  }
}

/// Administration > Recycle Bin: deleted records, ready to be put back.
class RecycleBinScreen extends ConsumerWidget {
  const RecycleBinScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bin = ref.watch(recordsProvider('recycleBin'));
    final role = ref.watch(roleProvider);
    final store = ref.read(crmStoreProvider.notifier);

    Future<void> restore(Rec b) async {
      await store.restoreFromBin(b);
      if (context.mounted) ToastService.success(context, '${_kind(b['module'])} "${b['name']}" restored.');
    }

    Future<void> purge(Set<Object?> ids, String what) async {
      if (!await confirmDestructive(context, title: 'Delete $what for good?', message: 'This cannot be undone.', confirmLabel: 'Delete for good')) return;
      store.purge(ids);
      if (context.mounted) ToastService.success(context, 'Deleted for good.');
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(
        title: 'Recycle Bin',
        subtitle: bin.isEmpty ? 'Nothing deleted' : '${bin.length} deleted ${bin.length == 1 ? 'record' : 'records'} · kept for 30 days',
        actions: [
          if (role.delete && bin.isNotEmpty)
            OutlinedButton.icon(onPressed: () => purge({for (final b in bin) b['id']}, 'all ${bin.length} records'), icon: const Icon(Icons.delete_forever_outlined, size: 16), label: const Text('Empty the bin')),
        ],
      ),
      const HelpBanner(id: 'recycleBin', text: 'Deleted records wait here for 30 days. Restore puts a record back as it was, with its links to companies, contacts and deals.'),
      SectionCard(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
        child: bin.isEmpty
            ? Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text('Nothing here. Deleted records appear here, ready to restore.', style: TextStyle(color: AppColors.textFaint)))
            : Column(children: [
                for (final (i, b) in bin.indexed)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(border: i == bin.length - 1 ? null : Border(bottom: BorderSide(color: AppColors.border))),
                    child: Row(children: [
                      Icon(moduleById['${b['module']}']?.icon ?? Icons.description_outlined, color: AppColors.textSoft),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${b['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('${_kind(b['module'])} · deleted by ${titleOf(ref, 'users', b['by'])} on ${dateTimeFmt.format(b['deletedAt'] as DateTime)}',
                              style: TextStyle(fontSize: 12.5, color: AppColors.textSoft)),
                        ]),
                      ),
                      if (role.write) TextButton.icon(onPressed: () => restore(b), icon: const Icon(Icons.restore, size: 18), label: const Text('Restore')),
                      if (role.delete)
                        IconButton(tooltip: 'Delete "${b['name']}" for good', onPressed: () => purge({b['id']}, '"${b['name']}"'), icon: const Icon(Icons.delete_forever_outlined)),
                    ]),
                  ),
              ]),
      ),
    ]);
  }
}
