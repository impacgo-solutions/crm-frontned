import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../riverpod/providers.dart';
import '../widgets/empty_state.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';
import 'common.dart';

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(recordsProvider('notifications'));
    final store = ref.read(crmStoreProvider.notifier);
    final unread = list.where((n) => n['read'] != true).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: 'Notifications', subtitle: '${unread.length} unread', actions: [
        OutlinedButton(
          onPressed: unread.isEmpty
              ? null
              : () async {
                  for (final n in unread) {
                    await store.save('notifications', {...n, 'read': true});
                  }
                },
          child: const Text('Mark all read'),
        ),
        TextButton(onPressed: list.isEmpty ? null : () => store.remove('notifications', {for (final n in list) n['id'] as String}), child: const Text('Clear all')),
      ]),
      SectionCard(
        child: list.isEmpty
            ? const EmptyState(title: 'All caught up', message: 'New assignments and reminders appear here.')
            : Column(children: [
                for (final n in list)
                  ListTile(
                    leading: Icon(Icons.circle, size: 10, color: n['read'] == true ? AppColors.border : AppColors.blue600),
                    title: Text('${n['name']}', style: TextStyle(fontWeight: n['read'] == true ? FontWeight.w400 : FontWeight.w700)),
                    subtitle: Text(dateTimeFmt.format(n['date'] as DateTime)),
                    onTap: () {
                      store.save('notifications', {...n, 'read': true});
                      ref.read(routeProvider.notifier).go('${n['path']}');
                    },
                  ),
              ]),
      ),
    ]);
  }
}
