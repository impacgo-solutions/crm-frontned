import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/theme/app_colors.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../widgets/status_badge.dart';

final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final dateFmt = DateFormat('d MMM yyyy');
final dateTimeFmt = DateFormat('d MMM, HH:mm');

String money(num v) => _money.format(v);
/// Crore / lakh / thousand, e.g. ₹2.4Cr, ₹95.5L, ₹50K.
String moneyShort(num v) {
  String short(double n, String unit) => '₹${NumberFormat('0.##').format(n)}$unit';
  if (v >= 1e7) return short(v / 1e7, 'Cr');
  if (v >= 1e5) return short(v / 1e5, 'L');
  if (v >= 1e3) return short(v / 1e3, 'K');
  return money(v);
}

String titleOf(WidgetRef ref, String? module, Object? id) {
  if (module == null || id == null) return '';
  for (final r in ref.watch(recordsProvider(module))) {
    if (r['id'] == id) return '${r['name'] ?? ''}';
  }
  return '';
}

/// Plain-text value, used for cells, search, sorting and CSV.
/// Plain words for a few stored values. The stored value stays as it is (Chain uses the same names).
const _choiceLabels = {'Unqualified': 'Not a fit'};
String choiceLabel(Object? v) => _choiceLabels[v] ?? '${v ?? ''}';

String display(WidgetRef ref, FieldDef f, Object? v) {
  if (v == null || v == '') return '';
  return switch (f.type) {
    FieldType.choice => choiceLabel(v),
    FieldType.money => money(v as num),
    FieldType.percent => '$v%',
    FieldType.date => dateFmt.format(v as DateTime),
    FieldType.dateTime => dateTimeFmt.format(v as DateTime),
    FieldType.toggle => v == true ? 'Yes' : 'No',
    FieldType.link => titleOf(ref, f.link, v),
    _ => '$v',
  };
}

Widget valueView(BuildContext context, WidgetRef ref, FieldDef f, Object? v, {bool link = true}) {
  final text = display(ref, f, v);
  if (text.isEmpty) return Text('—', style: TextStyle(color: AppColors.textFaint));
  if (f.type == FieldType.choice && (f.key == 'status' || f.key == 'stage' || f.key == 'priority')) {
    return StatusBadge(status: text);
  }
  if (f.type == FieldType.link && link) {
    return InkWell(
      onTap: () => ref.read(routeProvider.notifier).go('${f.link}/$v'),
      child: Text(text, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.blue600, fontWeight: FontWeight.w500)),
    );
  }
  return Text(text, overflow: TextOverflow.ellipsis, maxLines: f.type == FieldType.multiline ? 20 : 1);
}

/// Dismissible "what is this screen" banner for first-time users.
class HelpBanner extends ConsumerWidget {
  const HelpBanner({super.key, required this.id, required this.text});
  final String id;
  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(dismissedHelpProvider);
    final tips = ref.read(dismissedHelpProvider.notifier);
    if (tips.hidden(id)) return const SizedBox.shrink();
    tips.markSeen(id);
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(color: AppColors.blue50, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.blue100)),
      child: Row(children: [
        const Icon(Icons.lightbulb_outline, size: 18, color: AppColors.blue600),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        // Tips come back from the Help button in the top bar.
        TextButton(onPressed: () => ref.read(dismissedHelpProvider.notifier).hideAll(), child: const Text('Hide all tips', style: TextStyle(fontSize: 12.5))),
        IconButton(
          tooltip: 'Dismiss tip',
          icon: const Icon(Icons.close, size: 16),
          onPressed: () => ref.read(dismissedHelpProvider.notifier).dismiss(id),
        ),
      ]),
    );
  }
}

/// Horizontal label + bar + value rows; used by dashboard and reports.
class BarList extends StatelessWidget {
  const BarList({super.key, required this.data, this.format, this.onTap});
  final Map<String, num> data;
  final String Function(num)? format;
  final void Function(String)? onTap;

  @override
  Widget build(BuildContext context) {
    final max = data.values.fold<num>(0, (a, b) => b > a ? b : a);
    if (max == 0) return Text('No data for this range.', style: TextStyle(color: AppColors.textSoft));
    return Column(children: [
      for (final e in data.entries)
        InkWell(
          onTap: onTap == null ? null : () => onTap!(e.key),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              SizedBox(width: 110, child: Text(e.key, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(value: e.value / max, minHeight: 10, backgroundColor: AppColors.bg, color: AppColors.blue600),
                ),
              ),
              SizedBox(width: 84, child: Text(format?.call(e.value) ?? '${e.value}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
            ]),
          ),
        ),
    ]);
  }
}

/// A small coloured label: "On track", "Due in 2h", "Overdue 3h".
Widget statusPill(String text, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: color)),
    );
