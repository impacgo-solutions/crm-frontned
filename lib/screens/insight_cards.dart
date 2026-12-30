import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../data/insights.dart';
import '../riverpod/providers.dart';
import '../riverpod/stages.dart';
import '../widgets/section_card.dart';
import 'common.dart';

/// Rule-based suggestions over mock data, presented as the future AI surface.
class AiInsights extends ConsumerWidget {
  const AiInsights({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rot = ref.watch(rotDaysOfProvider);
    final open = ref.watch(recordsProvider('opportunities')).where(isOpenDeal).toList();
    final risky = open.where((o) => dealHealth(o, rotDays: rot(o)).$1 == 'At risk').toList()..sort((a, b) => (b['amount'] as num).compareTo(a['amount'] as num));
    final hot = ref.watch(recordsProvider('leads')).where((l) => !['Converted', 'Lost', 'Unqualified'].contains(l['status']) && leadScore(l) >= 60).toList()
      ..sort((a, b) => leadScore(b).compareTo(leadScore(a)));
    final unpaid = (ref.watch(erpProvider)['invoices'] ?? const []).where((i) => i['status'] == 'Unpaid').toList();
    final items = [
      if (risky.isNotEmpty) (Icons.warning_amber_outlined, '${risky.length == 1 ? '1 deal is' : '${risky.length} deals are'} at risk. Start with "${risky.first['name']}" (${moneyShort(risky.first['amount'] as num)}).', 'opportunities/${risky.first['id']}'),
      if (hot.isNotEmpty) (Icons.local_fire_department_outlined, '${hot.length} leads score 60 or more. "${hot.first['name']}" ranks highest.', 'leads/${hot.first['id']}'),
      if (unpaid.isNotEmpty) (Icons.receipt_long_outlined, '${unpaid.length == 1 ? '1 customer invoice is' : '${unpaid.length} customer invoices are'} unpaid. Check before offering new credit.', 'accounts/${unpaid.first['accountId']}'),
    ];
    return SectionCard(
      title: 'AI Insights',
      hint: 'Demo: simple rules over mock data, no AI model is called',
      child: Column(children: [
        if (items.isEmpty) const Text('Nothing needs attention.'),
        for (final (icon, text, path) in items)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(icon, color: AppColors.purple),
            title: Text(text),
            trailing: const Icon(Icons.chevron_right, size: 18),
            onTap: () => ref.read(routeProvider.notifier).go(path),
          ),
      ]),
    );
  }
}
