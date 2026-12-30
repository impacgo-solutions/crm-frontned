import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../data/modules.dart';
import '../data/rules.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/toast/toast_service.dart';
import 'attachments.dart';

/// Modules whose duplicates can be merged.
const mergeModules = {'leads', 'contacts', 'accounts'};

/// Merges a duplicate into [keep]. Likely duplicates (same email, phone or company name) are listed first. [keep] keeps
/// its own details and takes the duplicate's where it has none; the duplicate's activities, deals, notes and files move
/// across, and the duplicate is deleted. Can be undone from the confirmation.
Future<void> showMerge(BuildContext context, WidgetRef ref, String module, Rec keep) async {
  final m = moduleById[module]!;
  final title = m.titleKey;
  String why(Rec r) => sameAs(r, keep, company: module == 'accounts') ?? '';
  final all = ref.read(recordsProvider(module)).where((r) => r['id'] != keep['id']).toList();
  final ordered = [...all.where((r) => why(r).isNotEmpty), ...all.where((r) => why(r).isEmpty)];
  var query = '';
  final picked = await showDialog<Rec>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, setState) {
      final shown = ordered.where((r) => query.isEmpty || '${r[title]} ${r['email'] ?? ''} ${r['phone'] ?? ''} ${r['accountName'] ?? ''}'.toLowerCase().contains(query)).take(40).toList();
      return AlertDialog(
        title: Text('Merge a duplicate into ${keep[title]}'),
        content: SizedBox(
          width: 480,
          height: 420,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Pick the duplicate. This ${m.singular.toLowerCase()} keeps its own details and fills any gaps from the duplicate. '
                'Its activities, deals and notes move here, and the duplicate is removed.',
                style: TextStyle(fontSize: 13, color: AppColors.textSoft)),
            const SizedBox(height: 12),
            TextField(autofocus: true, decoration: InputDecoration(hintText: 'Search ${m.label.toLowerCase()}', prefixIcon: const Icon(Icons.search, size: 18)), onChanged: (v) => setState(() => query = v.trim().toLowerCase())),
            const SizedBox(height: 8),
            Expanded(
              child: shown.isEmpty
                  ? Center(child: Text('No ${m.label.toLowerCase()} match', style: TextStyle(color: AppColors.textSoft)))
                  : ListView(children: [
                      for (final r in shown)
                        ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                          title: Text('${r[title]}'),
                          subtitle: Text([
                            if (why(r).isNotEmpty) 'Likely duplicate (same ${why(r)})',
                            for (final k in ['email', 'phone', 'accountName']) if ('${r[k] ?? ''}'.isNotEmpty) '${r[k]}',
                          ].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: why(r).isNotEmpty ? const Icon(Icons.content_copy_outlined, size: 16, color: AppColors.amber) : null,
                          onTap: () => Navigator.pop(c, r),
                        ),
                    ]),
            ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel'))],
      );
    }),
  );
  if (picked == null || !context.mounted) return;
  if (!await confirmDestructive(
    context,
    title: 'Merge ${picked[title]} into ${keep[title]}?',
    message: '${picked[title]} will be removed and everything linked to it will move to ${keep[title]}. You can undo this for a few seconds afterwards.',
    confirmLabel: 'Merge',
  )) {
    return;
  }
  if (!context.mounted) return;
  final store = ref.read(crmStoreProvider.notifier);
  final files = ref.read(attachmentsProvider);
  final erp = ref.read(erpProvider);
  final keepId = keep['id'] as String, otherId = picked['id'] as String;
  try {
    final before = await store.merge(module, keepId, otherId);
    ref.read(attachmentsProvider.notifier).state = {
      ...files,
      keepId: [...files[keepId] ?? const [], ...files[otherId] ?? const []],
    }..remove(otherId);
    // Quotations, orders and invoices in the other modules follow the company.
    if (module == 'accounts') {
      ref.read(erpProvider.notifier).setAll({
        for (final e in erp.entries) e.key: [for (final d in e.value) d['accountId'] == otherId ? {...d, 'accountId': keepId} : d],
      });
    }
    if (!context.mounted) return;
    ToastService.undoable(context, 'Merged ${picked[title]} into ${keep[title]}.', () async {
      await store.restoreAll(before);
      ref.read(attachmentsProvider.notifier).state = files;
      if (module == 'accounts') ref.read(erpProvider.notifier).setAll(erp);
    });
  } catch (_) {
    if (context.mounted) ToastService.error(context, 'Could not merge — Nothing was changed. Check the connection and try again.');
  }
}
