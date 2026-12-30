import '../riverpod/access.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/breakpoints.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';
import '../widgets/segmented_control.dart';
import 'common.dart';
import 'record_form.dart';
import 'stage_change.dart';
import 'work_queue.dart';
import '../data/insights.dart';

const _kinds = {'meetings': AppColors.blue600, 'calls': AppColors.green, 'tasks': AppColors.amber};

/// Every dated activity, with the module it came from.
List<(String, Rec)> activities(WidgetRef ref) => [
      for (final m in _kinds.keys)
        for (final r in ref.watch(recordsProvider(m)))
          if (r['date'] != null) (m, r),
    ]..sort((a, b) => (a.$2['date'] as DateTime).compareTo(b.$2['date'] as DateTime));

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  String _view = 'Month';
  DateTime _day = DateUtils.dateOnly(DateTime.now());
  final _show = {..._kinds.keys};

  void _step(int dir) => setState(() {
        _day = _view == 'Month' ? DateTime(_day.year, _day.month + dir) : DateTime(_day.year, _day.month, _day.day + dir * 7);
      });

  @override
  Widget build(BuildContext context) {
    final events = activities(ref).where((e) => _show.contains(e.$1)).toList();
    List<(String, Rec)> on(DateTime d) => events.where((e) => DateUtils.isSameDay(e.$2['date'] as DateTime, d)).toList();
    final first = _view == 'Month' ? DateTime(_day.year, _day.month) : _day;
    final start = DateTime(first.year, first.month, first.day - (first.weekday - 1));
    final count = _view == 'Month' ? 42 : 7;
    final small = context.isPhone;

    Widget cell(DateTime d) {
      final list = on(d);
      final selected = DateUtils.isSameDay(d, _day);
      return InkWell(
        onTap: () => setState(() => _day = d),
        child: Container(
          height: small ? 56 : (_view == 'Month' ? 104 : 260),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: selected ? AppColors.blue50 : null,
            border: Border.all(color: selected ? AppColors.blue600 : AppColors.border, width: selected ? 1.5 : 0.5),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${d.day}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: DateUtils.isSameDay(d, DateTime.now()) ? FontWeight.w800 : FontWeight.w500,
                  color: DateUtils.isSameDay(d, DateTime.now()) ? AppColors.blue600 : (d.month == _day.month ? AppColors.text : AppColors.textFaint),
                )),
            if (small && list.isNotEmpty) Text('• ${list.length}', style: const TextStyle(fontSize: 12, color: AppColors.blue600)),
            if (!small)
              for (final e in list.take(_view == 'Month' ? 3 : 10))
                Container(
                  margin: const EdgeInsets.only(top: 3),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  width: double.infinity,
                  color: _kinds[e.$1]!.withValues(alpha: 0.14),
                  child: Text('${e.$2['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                ),
            if (!small && _view == 'Month' && list.length > 3) Text('+${list.length - 3} more', style: TextStyle(fontSize: 11, color: AppColors.textSoft)),
          ]),
        ),
      );
    }

    final agenda = on(_day);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: 'Calendar', subtitle: DateFormat('MMMM yyyy').format(_day), actions: [
        AppSegmented<String>(options: const ['Month', 'Week'], value: _view, onChanged: (v) => setState(() => _view = v)),
        IconButton(tooltip: 'Previous', onPressed: () => _step(-1), icon: const Icon(Icons.chevron_left)),
        OutlinedButton(onPressed: () => setState(() => _day = DateUtils.dateOnly(DateTime.now())), child: const Text('Today')),
        IconButton(tooltip: 'Next', onPressed: () => _step(1), icon: const Icon(Icons.chevron_right)),
        ElevatedButton.icon(
          onPressed: () => showRecordForm(context, 'meetings', initial: {'date': _day.add(const Duration(hours: 10)), 'status': 'Planned'}),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('New Meeting'),
        ),
      ]),
      Wrap(spacing: 8, children: [
        for (final k in _kinds.entries)
          FilterChip(
            avatar: CircleAvatar(backgroundColor: k.value, radius: 5),
            label: Text('${k.key[0].toUpperCase()}${k.key.substring(1)}'),
            selected: _show.contains(k.key),
            onSelected: (v) => setState(() => v ? _show.add(k.key) : _show.remove(k.key)),
          ),
      ]),
      const SizedBox(height: 12),
      AppCard(
        padding: const EdgeInsets.all(8),
        child: Column(children: [
          Row(children: [
            for (final d in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'])
              Expanded(child: Center(child: Text(d, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSoft)))),
          ]),
          const SizedBox(height: 6),
          for (var w = 0; w < count ~/ 7; w++)
            Row(children: [for (var i = 0; i < 7; i++) Expanded(child: cell(DateTime(start.year, start.month, start.day + w * 7 + i)))]),
        ]),
      ),
      const SizedBox(height: 16),
      SectionCard(
        title: DateFormat('EEEE, d MMMM').format(_day),
        child: Column(children: [
          if (agenda.isEmpty) Text('Nothing scheduled.', style: TextStyle(color: AppColors.textFaint)),
          for (final (m, r) in agenda)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(radius: 6, backgroundColor: _kinds[m]),
              title: Text('${r['name']}'),
              subtitle: Text('${m == 'tasks' ? 'Due' : dateTimeFmt.format(r['date'] as DateTime)} · ${r['status']}'),
              onTap: () => ref.read(routeProvider.notifier).go('$m/${r['id']}'),
            ),
        ]),
      ),
    ]);
  }
}

/// One kind of item in My work.
const workKinds = {'tasks': ('Tasks', Icons.check_circle_outline), 'calls': ('Calls', Icons.call_outlined), 'meetings': ('Meetings', Icons.groups_outlined), 'next': ('Deal next steps', Icons.flag_outlined)};

/// My work: everything due in one list (tasks, follow-ups, calls, meetings and the next step of every open deal), each
/// with its "done" button beside it. It replaces separate agenda, task, call, meeting and reminder screens.
class MyWorkScreen extends ConsumerStatefulWidget {
  const MyWorkScreen({super.key});

  @override
  ConsumerState<MyWorkScreen> createState() => _MyWorkScreenState();
}

class _MyWorkScreenState extends ConsumerState<MyWorkScreen> {
  String _tab = 'To do';
  final _kindsShown = {...workKinds.keys};

  /// My work is always mine first; a manager can switch to the whole team's.
  bool _team = false;

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final me = ref.watch(meProvider);
    final manager = ref.watch(roleProvider).delete;
    final team = manager && _team;
    bool mine(Rec r) => team || r['ownerId'] == me;
    final write = ref.watch(roleProvider).write;
    bool open(String kind, Rec r) => kind == 'next' || ['Planned', 'Not Started', 'Started'].contains(r['status']);
    final items = <(String, Rec, DateTime)>[
      for (final (m, r) in activities(ref))
        if (mine(r)) (m, r, r['date'] as DateTime),
      for (final o in ref.watch(recordsProvider('opportunities')))
        if (mine(o) && isOpenDeal(o) && '${o['nextStep'] ?? ''}'.isNotEmpty && o['nextStepDate'] != null) ('next', o, o['nextStepDate'] as DateTime),
    ].where((e) => _kindsShown.contains(e.$1)).toList();
    final sets = {
      'To do': items.where((e) => open(e.$1, e.$2)).toList()..sort((a, b) => a.$3.compareTo(b.$3)),
      'Overdue': items.where((e) => open(e.$1, e.$2) && e.$3.isBefore(today)).toList()..sort((a, b) => a.$3.compareTo(b.$3)),
      'Done': items.where((e) => !open(e.$1, e.$2)).toList()..sort((a, b) => b.$3.compareTo(a.$3)),
    };
    final list = sets[_tab]!;

    String when(String kind, DateTime d) {
      final day = DateUtils.dateOnly(d);
      final label = day == today ? 'Today' : (day == today.add(const Duration(days: 1)) ? 'Tomorrow' : dateFmt.format(d));
      final time = kind == 'calls' || kind == 'meetings' ? ', ${DateFormat('HH:mm').format(d)}' : '';
      return _tab != 'Done' && day.isBefore(today) ? 'Overdue since $label' : '$label$time';
    }

    // Work through the list shown, one item at a time. On a phone it gets its own row above the filters.
    final compact = context.screenWidth < kSidebarBreakpoint;
    final queue = _tab == 'Done' || list.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: EdgeInsets.only(left: compact ? 0 : 12, bottom: compact ? 10 : 0),
            child: Tooltip(
              message: 'Go through these one at a time',
              child: ElevatedButton.icon(onPressed: () => showWorkQueue(context, [for (final e in list) (e.$1, e.$2)]), icon: const Icon(Icons.play_arrow_rounded, size: 18), label: Text('Start queue (${list.length})')),
            ),
          );

    final filters = Wrap(spacing: 8, runSpacing: 8, children: [
        for (final t in sets.keys) ChoiceChip(label: Text('$t (${sets[t]!.length})'), selected: _tab == t, onSelected: (_) => setState(() => _tab = t)),
        const SizedBox(width: 8),
        for (final k in workKinds.entries)
          FilterChip(
            avatar: Icon(k.value.$2, size: 16),
            label: Text(k.value.$1),
            selected: _kindsShown.contains(k.key),
            onSelected: (v) => setState(() => v ? _kindsShown.add(k.key) : _kindsShown.remove(k.key)),
          ),
        ]);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: team ? 'Team work' : 'My work', subtitle: team ? 'Everything your team has to do, oldest first' : 'Tasks, follow-ups, calls, meetings and deal next steps in one list', actions: [
        if (manager)
          AppSegmented<bool>(
            options: const [false, true],
            value: team,
            labelOf: (v) => v ? 'Team' : 'Mine',
            onChanged: (v) => setState(() => _team = v),
          ),
        if (write) ...[
          OutlinedButton.icon(onPressed: () => showRecordForm(context, 'calls', initial: {'status': 'Held', 'direction': 'Outbound', 'date': DateTime.now()}), icon: const Icon(Icons.call_outlined, size: 16), label: const Text('Log call')),
          ElevatedButton.icon(onPressed: () => showRecordForm(context, 'tasks'), icon: const Icon(Icons.add, size: 18), label: const Text('New task')),
        ],

      ]),
      const HelpBanner(id: 'mywork', text: 'Everything you have to do, oldest first. Tick it off when it is done, or press Start queue to go through it one item at a time.'),
      if (compact) ...[queue, filters] else Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: filters), queue]),
      const SizedBox(height: 12),
      SectionCard(
        child: Column(children: [
          if (list.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(_tab == 'Done' ? 'Nothing done yet.' : 'All caught up.', style: TextStyle(color: AppColors.textFaint))),
          for (final (kind, r, date) in list.take(60))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(workKinds[kind]!.$2, color: _tab != 'Done' && date.isBefore(today) ? AppColors.red : (kind == 'next' ? AppColors.blue600 : _kinds[kind])),
              title: Text(kind == 'next' ? '${r['nextStep']}' : '${r['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text([
                when(kind, date),
                if (kind == 'next') 'Deal: ${r['name']}' else if (r['leadId'] != null) 'Lead: ${titleOf(ref, 'leads', r['leadId'])}' else titleOf(ref, 'accounts', r['accountId']),
                if (r['enrollmentId'] != null) 'Sequence step ${((r['sequenceStep'] as num?) ?? 0) + 1}',
                if (kind != 'next' && _tab == 'Done') '${r['status']}',
              ].where((s) => s.isNotEmpty).join(' · ')),
              trailing: !write || !open(kind, r)
                  ? null
                  : kind == 'next'
                      ? TextButton(onPressed: () => setNextStep(context, ref, r, done: true), child: const Text('Done, what next?'))
                      : IconButton(tooltip: 'Mark done', icon: const Icon(Icons.task_alt), onPressed: () => completeActivity(context, ref, kind, r)),
              onTap: () => ref.read(routeProvider.notifier).go(kind == 'next' ? 'opportunities/${r['id']}' : '$kind/${r['id']}'),
            ),
        ]),
      ),
    ]);
  }
}
