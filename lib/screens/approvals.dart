import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../models/module.dart';
import '../riverpod/access.dart';
import '../riverpod/providers.dart';
import '../widgets/illustration_badge.dart';
import '../widgets/page_header.dart';
import '../widgets/responsive_grid.dart';
import '../widgets/section_card.dart';
import '../widgets/stat_card.dart';
import '../widgets/toast/toast_service.dart';
import 'common.dart';
import 'deal_products.dart';

/// My work > Approvals: discount requests. A manager approves or turns them down; everyone else sees their own.
class ApprovalsScreen extends ConsumerStatefulWidget {
  const ApprovalsScreen({super.key});

  @override
  ConsumerState<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends ConsumerState<ApprovalsScreen> {
  String _show = 'Pending';

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(roleProvider);
    final me = ref.watch(meProvider);
    final limit = ref.watch(approvalLimitProvider);
    final manager = role.delete;
    final all = ref.watch(recordsProvider('approvals')).where((a) => manager || a['requestedBy'] == me).toList()
      ..sort((a, b) => (b['createdAt'] as DateTime? ?? DateTime(2000)).compareTo(a['createdAt'] as DateTime? ?? DateTime(2000)));
    int count(String s) => all.where((a) => a['status'] == s).length;
    final rows = _show == 'All' ? all : all.where((a) => a['status'] == _show).toList();
    final go = ref.read(routeProvider.notifier).go;

    final phone = MediaQuery.sizeOf(context).width < 600;
    Widget decide(Rec a) => Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(onPressed: () => _decide(a, false), child: const Text('Turn down')),
          ElevatedButton(onPressed: () => _decide(a, true), child: const Text('Approve')),
        ]);

    Widget card(Rec a) {
      final status = '${a['status']}';
      final color = switch (status) { 'Approved' => AppColors.green, 'Rejected' => AppColors.red, _ => AppColors.amber };
      final asked = a['createdAt'] as DateTime?;
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IllustrationBadge(icon: Icons.fact_check_outlined, color: color, art: 'approvals', size: 44),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                InkWell(
                  onTap: a['opportunityId'] == null ? null : () => go('opportunities/${a['opportunityId']}'),
                  child: Text('${a['name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                ),
                statusPill(status == 'Pending' ? 'Waiting' : status, color),
              ]),
              const SizedBox(height: 4),
              Text(
                '${money((a['amount'] as num?) ?? 0)} after discount · asked by ${titleOf(ref, 'users', a['requestedBy'])}${asked == null ? '' : ' on ${dateFmt.format(asked)}'}',
                style: TextStyle(fontSize: 12.5, color: AppColors.textSoft),
              ),
              if (a['reason'] != null) ...[
                const SizedBox(height: 6),
                Text('"${a['reason']}"', style: const TextStyle(fontSize: 13, fontStyle: FontStyle.italic)),
              ],
              if (status == 'Pending' && manager && phone) ...[const SizedBox(height: 10), decide(a)],
              if (status != 'Pending') ...[
                const SizedBox(height: 6),
                Text(
                  '${status == 'Approved' ? 'Approved' : 'Turned down'} by ${titleOf(ref, 'users', a['approverId'])}${a['decidedAt'] == null ? '' : ' on ${dateFmt.format(a['decidedAt'] as DateTime)}'}${a['comment'] == null ? '' : ': ${a['comment']}'}',
                  style: TextStyle(fontSize: 12.5, color: color),
                ),
              ],
            ]),
          ),
          if (status == 'Pending' && manager && !phone) ...[const SizedBox(width: 12), decide(a)],
        ]),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(
        title: 'Approvals',
        subtitle: manager
            ? '${count('Pending')} waiting for you · discounts above ${fmtQty(limit)}% need a manager before the quotation goes out'
            : 'Your discount requests · discounts above ${fmtQty(limit)}% need a manager before the quotation goes out',
      ),
      HelpBanner(
        id: 'approvals',
        text: 'When a product line on a deal has a discount above ${fmtQty(limit)}% (General Settings), the salesperson asks here and the quotation waits. '
            'Approve or turn down with a comment; the salesperson sees the answer on the deal.',
      ),
      ResponsiveGrid(columns: 3, children: [
        StatCard(icon: Icons.hourglass_top, iconBg: AppColors.amberBg, iconFg: AppColors.amber, art: 'clockcheck', value: '${count('Pending')}', label: 'Waiting',
            trend: count('Pending') == 0 ? 'All clear' : (manager ? 'Needs your decision' : 'With the manager'), tone: count('Pending') == 0 ? StatTone.good : StatTone.warning,
            onTap: () => setState(() => _show = 'Pending')),
        StatCard(icon: Icons.verified_outlined, iconBg: AppColors.greenBg, iconFg: AppColors.green, art: 'shield', value: '${count('Approved')}', label: 'Approved',
            trend: 'All time', tone: StatTone.neutral, onTap: () => setState(() => _show = 'Approved')),
        StatCard(icon: Icons.block, iconBg: AppColors.redBg, iconFg: AppColors.red, art: 'risk', value: '${count('Rejected')}', label: 'Turned Down',
            trend: 'All time', tone: StatTone.neutral, onTap: () => setState(() => _show = 'Rejected')),
      ]),
      const SizedBox(height: 16),
      SectionCard(
        title: switch (_show) { 'Pending' => 'Waiting for a Decision', 'Approved' => 'Approved', 'Rejected' => 'Turned Down', _ => 'All Requests' },
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Under the title, so the chips wrap on a phone instead of squeezing it.
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (key, label) in const [('Pending', 'Waiting'), ('Approved', 'Approved'), ('Rejected', 'Turned down'), ('All', 'All')])
              ChoiceChip(label: Text(label), selected: _show == key, onSelected: (_) => setState(() => _show = key), visualDensity: VisualDensity.compact),
          ]),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(
                _show == 'Pending' ? 'Nothing is waiting. Requests appear here when a discount goes above the limit.' : 'Nothing here.',
                style: TextStyle(color: AppColors.textFaint),
              ),
            )
          else
            for (final a in rows) card(a),
        ]),
      ),
    ]);
  }

  Future<void> _decide(Rec a, bool approve) async {
    final comment = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: Text(approve ? 'Approve this discount?' : 'Turn down this discount?'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${a['name']}', style: TextStyle(color: AppColors.textSoft)),
              const SizedBox(height: 12),
              TextField(
                controller: comment,
                autofocus: true,
                maxLines: 2,
                decoration: InputDecoration(labelText: approve ? 'Comment (optional)' : 'Why? The salesperson sees this *', hintText: approve ? null : 'For example: offer up to 15%'),
                onChanged: (_) => setState(() {}),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: !approve && comment.text.trim().isEmpty ? null : () => Navigator.pop(c, true), child: Text(approve ? 'Approve' : 'Turn down')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final store = ref.read(crmStoreProvider.notifier);
    final text = comment.text.trim();
    await store.save('approvals', {...a, 'status': approve ? 'Approved' : 'Rejected', 'decidedAt': DateTime.now(), 'approverId': ref.read(meProvider), 'comment': text.isEmpty ? null : text});
    store.addNote(a['opportunityId'], '${approve ? 'Approved' : 'Turned down'} the ${fmtQty((a['discount'] as num?) ?? 0)}% discount${text.isEmpty ? '' : ': $text'}.');
    if (mounted) {
      ToastService.success(context, approve ? 'Approved. ${titleOf(ref, 'users', a['requestedBy'])} can send the quotation now.' : 'Turned down. ${titleOf(ref, 'users', a['requestedBy'])} will see your comment on the deal.');
    }
  }
}
