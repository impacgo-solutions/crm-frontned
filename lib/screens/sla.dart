import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/theme/app_colors.dart';
import '../data/playbooks.dart';
import '../models/module.dart';
import '../riverpod/access.dart';
import '../riverpod/providers.dart';
import '../widgets/page_header.dart';
import '../widgets/responsive_grid.dart';
import '../widgets/section_card.dart';
import '../widgets/stat_card.dart';
import '../widgets/dashboard_parts.dart';
import '../widgets/two_col_layout.dart';
import '../widgets/toast/toast_service.dart';
import 'common.dart';
import 'emails.dart';

Color slaColor(SlaState s) => switch (s) {
      SlaState.met || SlaState.onTrack => AppColors.green,
      SlaState.atRisk => AppColors.amber,
      SlaState.breached || SlaState.missed => AppColors.red,
      SlaState.paused => AppColors.textSoft,
    };

/// The case's SLA right now (null when no policy covers its priority).
CaseSla? slaOf(WidgetRef ref, Rec c) => caseSla(c, ref.watch(recordsProvider('slaPolicies')), DateTime.now());

/// "Reply in 40m", "Overdue 3h", "Paused": the clock that matters now, in two words.
(String, Color)? slaBadge(CaseSla? sla) {
  if (sla == null) return null;
  final k = sla.current;
  final now = DateTime.now();
  final verb = k.name == 'First response' ? 'Reply' : 'Resolve';
  return switch (k.state) {
    SlaState.met => ('SLA met', AppColors.green),
    SlaState.missed => ('SLA missed', AppColors.red),
    SlaState.paused => ('Paused', AppColors.textSoft),
    SlaState.breached => ('$verb overdue ${shortSpan(now.difference(k.due))}', AppColors.red),
    _ => ('$verb in ${shortSpan(k.due.difference(now))}', slaColor(k.state)),
  };
}

/// Open cases that need someone now (overdue or close to the limit), most urgent first.
List<(Rec, CaseSla)> urgentCases(WidgetRef ref, Iterable<Rec> cases) {
  final out = [
    for (final c in cases)
      if (!closedCaseStatuses.contains(c['status']))
        if (slaOf(ref, c) case final s? when s.current.state == SlaState.breached || s.current.state == SlaState.atRisk) (c, s),
  ]..sort((a, b) => a.$2.current.due.compareTo(b.$2.current.due));
  return out;
}

String _when(DateTime d) {
  final now = DateTime.now();
  final day = DateTime(d.year, d.month, d.day);
  final today = DateTime(now.year, now.month, now.day);
  final time = DateFormat('HH:mm').format(d);
  if (day == today) return 'today $time';
  if (day == today.add(const Duration(days: 1))) return 'tomorrow $time';
  if (day == today.subtract(const Duration(days: 1))) return 'yesterday $time';
  return '${DateFormat('EEE d MMM').format(d)}, $time';
}

/// Replies to the case's contact; sending counts as the case's first response.
Future<void> replyToCase(BuildContext context, WidgetRef ref, Rec c) {
  final contact = ref.read(recordsProvider('contacts')).where((x) => x['id'] == c['contactId']).firstOrNull;
  return showCompose(context, to: '${contact?['email'] ?? ''}', subject: 'Re: ${c['name']} [${c['number'] ?? ''}]', draft: {'caseId': c['id'], 'accountId': c['accountId'], 'contactId': c['contactId']});
}

/// Raises the case one priority level, notes why on the case and tells the manager.
Future<void> escalateCase(BuildContext context, WidgetRef ref, Rec c) async {
  if (!ref.read(roleProvider).write) return ToastService.warning(context, 'Your role can view but not change records.');
  final why = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(title: Text('Escalate ${c['number'] ?? c['name']}?'), children: [
      for (final w in const ['SLA at risk', 'Customer is unhappy', 'Needs a specialist', 'Waiting on another team'])
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx, w), child: Text(w)),
    ]),
  );
  if (why == null || !context.mounted) return;
  final store = ref.read(crmStoreProvider.notifier);
  final to = raisePriority(c['priority']);
  await store.save('cases', {...c, 'priority': to, 'escalated': true});
  await store.save('notes', {'parent': c['id'], 'name': 'Escalated ($why). Priority raised to $to.', 'date': DateTime.now()});
  await store.save('notifications', {'name': '${c['number'] ?? ''} ${c['name']} was escalated: $why', 'path': 'cases/${c['id']}', 'date': DateTime.now(), 'read': false});
  if (context.mounted) ToastService.undoable(context, 'Escalated. Priority is now $to and your manager was notified.', () => store.restore('cases', [c]));
}

/// Closing a case: what fixed it, and whether to ask the customer how it went.
Future<Rec?> askCloseCase(BuildContext context, WidgetRef ref, Rec c) {
  final contact = ref.read(recordsProvider('contacts')).where((x) => x['id'] == c['contactId']).firstOrNull;
  final note = TextEditingController(text: '${c['resolution'] ?? ''}');
  var survey = contact?['email'] != null;
  return showDialog<Rec>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text('Close ${c['number'] ?? 'case'}'),
        content: SizedBox(
          width: 440,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: note, autofocus: true, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'How was it resolved?', hintText: 'For example: reset the password and confirmed sign-in')),
            const SizedBox(height: 8),
            if (contact?['email'] != null)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: survey,
                onChanged: (v) => setState(() => survey = v ?? false),
                title: Text('Ask ${contact!['name']} how we did'),
                subtitle: const Text('Sends a one-question satisfaction survey (simulated)'),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, <String, Object?>{'resolution': note.text.trim().isEmpty ? null : note.text.trim(), 'surveySent': survey}), child: const Text('Close case')),
        ],
      ),
    ),
  ).whenComplete(note.dispose);
}

/// On a case: both SLA clocks, the policy behind them, and the actions that keep them green.
class SlaCard extends ConsumerWidget {
  const SlaCard({super.key, required this.caseRecord});
  final Rec caseRecord;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = caseRecord;
    final sla = slaOf(ref, c);
    final write = ref.watch(roleProvider).write;
    final open = !closedCaseStatuses.contains(c['status']);
    final now = DateTime.now();
    if (sla == null) {
      return SectionCard(title: 'Service Level', child: Text('No SLA policy covers ${c['priority'] ?? 'this'} priority. Add one under Administration > SLA Policies.', style: TextStyle(color: AppColors.textSoft)));
    }
    Widget clock(SlaClock k) {
      final color = slaColor(k.state);
      final icon = switch (k.state) { SlaState.met => Icons.check_circle, SlaState.missed || SlaState.breached => Icons.error, SlaState.paused => Icons.pause_circle, _ => Icons.timer_outlined };
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(slaText(k, now), style: TextStyle(fontWeight: FontWeight.w600, color: k.state == SlaState.onTrack || k.state == SlaState.met ? null : color)),
              Text(k.doneAt != null ? 'Due ${_when(k.due)} · done ${_when(k.doneAt!)}' : (k.state == SlaState.paused ? 'Restarts when the customer replies' : 'Due ${_when(k.due)}'),
                  style: TextStyle(fontSize: 12.5, color: AppColors.textSoft)),
            ]),
          ),
        ]),
      );
    }

    final p = sla.policy;
    final risky = open && (sla.current.state == SlaState.breached || sla.current.state == SlaState.atRisk);
    return SectionCard(
      title: 'Service Level',
      hint: '${p['priority']}: reply within ${p['responseHours']}h, resolve within ${p['resolveHours']}h · ${p['businessHours'] == true ? 'business hours' : 'round the clock'}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        clock(sla.response),
        clock(sla.resolution),
        if (!open && (c['satisfaction'] != null || c['surveySent'] == true))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Icon(Icons.sentiment_satisfied_alt_outlined, size: 20, color: AppColors.textSoft),
              const SizedBox(width: 10),
              Expanded(child: Text(c['satisfaction'] == null ? 'Satisfaction survey sent, no answer yet' : 'Customer said: ${c['satisfaction']}')),
            ]),
          ),
        if (write && open) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (sla.response.open)
              ElevatedButton.icon(onPressed: () => replyToCase(context, ref, c), icon: const Icon(Icons.reply, size: 18), label: const Text('Reply to customer')),
            if (risky) OutlinedButton.icon(onPressed: () => escalateCase(context, ref, c), icon: const Icon(Icons.priority_high, size: 18), label: const Text('Escalate')),
          ]),
        ],
      ]),
    );
  }
}

/// Customer Service > Service desk: how the team is doing against its SLAs, and the cases to pick up first.
class ServiceDeskScreen extends ConsumerWidget {
  const ServiceDeskScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(scopeProvider);
    final cases = ref.watch(recordsProvider('cases')).where(mine).toList();
    final open = cases.where((c) => !closedCaseStatuses.contains(c['status'])).toList();
    final slas = {for (final c in cases) c['id']: slaOf(ref, c)};
    int count(SlaState s) => open.where((c) => slas[c['id']]?.current.state == s).length;
    final since = DateTime.now().subtract(const Duration(days: 30));
    final closed = cases.where((c) => closedCaseStatuses.contains(c['status']) && (c['resolvedAt'] as DateTime?)?.isAfter(since) == true).toList();
    final met = closed.where((c) => slas[c['id']]?.response.state == SlaState.met && slas[c['id']]?.resolution.state == SlaState.met).length;
    final rated = cases.where((c) => c['satisfaction'] != null).toList();
    final happy = rated.where((c) => c['satisfaction'] == 'Satisfied').length;
    final urgent = urgentCases(ref, open);
    final write = ref.watch(roleProvider).write;
    final go = ref.read(routeProvider.notifier).go;
    final breached = count(SlaState.breached), atRisk = count(SlaState.atRisk);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: 'Service Desk', subtitle: '${open.length} open cases · $breached overdue · $atRisk close to the limit'),
      const HelpBanner(id: 'servicedesk', text: 'Every case has a time limit for the first reply and for the fix, set by its priority under Administration > SLA Policies. Cases waiting on the customer (Pending) are paused.'),
      Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: ResponsiveGrid(columns: 4, children: [
          StatCard(icon: Icons.error_outline, iconBg: AppColors.redBg, iconFg: AppColors.red, value: '$breached', label: 'Overdue', trend: breached == 0 ? 'All clear' : 'Needs action', tone: breached == 0 ? StatTone.good : StatTone.bad, onTap: () => go('cases')),
          StatCard(icon: Icons.timer_outlined, iconBg: AppColors.amberBg, iconFg: AppColors.amber, value: '$atRisk', label: 'Close to the Limit', trend: atRisk == 0 ? 'None' : 'Reply soon', tone: atRisk == 0 ? StatTone.neutral : StatTone.warning, onTap: () => go('cases')),
          StatCard(icon: Icons.verified_outlined, iconBg: AppColors.greenBg, iconFg: AppColors.green, value: closed.isEmpty ? '—' : '${(met * 100 / closed.length).round()}%', label: 'SLA Met', trend: 'Last 30 days', tone: StatTone.neutral),
          StatCard(icon: Icons.sentiment_satisfied_alt_outlined, iconBg: AppColors.blue50, iconFg: AppColors.blue600, value: rated.isEmpty ? '—' : '${(happy * 100 / rated.length).round()}%', label: 'Customers Satisfied', trend: '${rated.length} answers', tone: StatTone.neutral),
        ]),
      ),
      TwoColLayout(
        left: DashboardCard(
          title: 'Pick These Up First',
          hint: 'Overdue, then closest to the limit',
          onTap: () => go('cases'),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
          child: Column(children: [
            if (urgent.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text('Nothing is close to its limit.', style: TextStyle(color: AppColors.textFaint))),
            for (final (i, (c, s)) in urgent.indexed)
              ActivityTile(
                icon: s.current.state == SlaState.breached ? Icons.error_outline : Icons.timer_outlined,
                color: slaColor(s.current.state),
                title: '${c['number'] ?? ''} ${c['name']}',
                subtitle: '${slaText(s.current, DateTime.now())} · ${c['priority']} · ${titleOf(ref, 'accounts', c['accountId'])} · ${titleOf(ref, 'users', c['ownerId'])}',
                trailing: !write
                    ? null
                    : s.response.open
                        ? TextButton(onPressed: () => replyToCase(context, ref, c), child: const Text('Reply'))
                        : TextButton(onPressed: () => escalateCase(context, ref, c), child: const Text('Escalate')),
                onTap: () => go('cases/${c['id']}'),
                last: i == urgent.length - 1,
              ),
          ]),
        ),
        right: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DashboardCard(title: 'Open Cases by Priority', onTap: () => go('cases'), child: BarList(data: {for (final p in const ['Urgent', 'High', 'Normal', 'Low']) p: open.where((c) => c['priority'] == p).length})),
          const SizedBox(height: 16),
          DashboardCard(title: 'Customer Satisfaction', hint: '${rated.length} answers', child: BarList(data: {for (final l in const ['Satisfied', 'Neutral', 'Unhappy']) l: rated.where((c) => c['satisfaction'] == l).length})),
        ]),
      ),
    ]);
  }
}
