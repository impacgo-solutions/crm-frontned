import '../models/module.dart';

// Sales targets, case SLAs and follow-up sequences: the rules behind them, kept free of Flutter so they can be tested.

// ---------------------------------------------------------------- Case SLAs

/// Statuses that end a case (its resolution clock stops).
const closedCaseStatuses = {'Closed', 'Rejected', 'Duplicate'};

/// Waiting on the customer: the resolution clock pauses, as in Freshdesk.
const pausedCaseStatus = 'Pending';

/// Office hours for SLA clocks that only run in working time (the "India office" working calendar).
class WorkHours {
  const WorkHours({this.startHour = 9, this.startMinute = 30, this.endHour = 18, this.endMinute = 30, this.days = const {1, 2, 3, 4, 5}});
  final int startHour, startMinute, endHour, endMinute;

  /// Working weekdays, Monday = 1.
  final Set<int> days;

  DateTime opens(DateTime d) => DateTime(d.year, d.month, d.day, startHour, startMinute);
  DateTime closes(DateTime d) => DateTime(d.year, d.month, d.day, endHour, endMinute);
}

const officeHours = WorkHours();

/// [from] plus [minutes] of working time: nights, weekends and the time before opening are skipped.
DateTime addWorkingMinutes(DateTime from, int minutes, [WorkHours h = officeHours]) {
  var t = from;
  var left = minutes;
  for (var guard = 0; guard < 3660; guard++) {
    if (!h.days.contains(t.weekday) || !t.isBefore(h.closes(t))) {
      t = h.opens(DateTime(t.year, t.month, t.day + 1));
      continue;
    }
    if (t.isBefore(h.opens(t))) t = h.opens(t);
    final available = h.closes(t).difference(t).inMinutes;
    if (left <= available) return t.add(Duration(minutes: left));
    left -= available;
    t = h.opens(DateTime(t.year, t.month, t.day + 1));
  }
  return t;
}

/// Working minutes between [a] and [b] (0 when [b] is not after [a]).
int workingMinutesBetween(DateTime a, DateTime b, [WorkHours h = officeHours]) {
  var total = 0;
  var t = a;
  for (var guard = 0; guard < 3660 && t.isBefore(b); guard++) {
    if (h.days.contains(t.weekday)) {
      final from = t.isBefore(h.opens(t)) ? h.opens(t) : t;
      final to = b.isBefore(h.closes(t)) ? b : h.closes(t);
      if (to.isAfter(from)) total += to.difference(from).inMinutes;
    }
    t = DateTime(t.year, t.month, t.day + 1);
  }
  return total;
}

enum SlaState { met, missed, onTrack, atRisk, breached, paused }

/// One SLA clock (first response or resolution) of one case.
class SlaClock {
  const SlaClock(this.name, this.due, this.state, this.doneAt);
  final String name;
  final DateTime due;
  final SlaState state;
  final DateTime? doneAt;

  bool get open => doneAt == null;
}

/// Both clocks of a case, or null when no active policy covers its priority.
class CaseSla {
  const CaseSla(this.response, this.resolution, this.policy);
  final SlaClock response, resolution;
  final Rec policy;

  /// The clock that matters now: the reply until there is one, then the resolution.
  SlaClock get current => response.open && resolution.open ? response : resolution;
}

/// The active policy for the case's priority.
Rec? slaPolicyFor(Rec c, List<Rec> policies) => policies.where((p) => p['active'] == true && p['priority'] == c['priority']).firstOrNull;

int _minutes(Object? hours) => (((hours as num?) ?? 0) * 60).round();

DateTime _deadline(DateTime start, int minutes, bool business) => business ? addWorkingMinutes(start, minutes) : start.add(Duration(minutes: minutes));

/// The case's two SLA clocks at [now]. Time spent waiting on the customer (Pending) does not count against resolution.
CaseSla? caseSla(Rec c, List<Rec> policies, DateTime now) {
  final policy = slaPolicyFor(c, policies);
  final created = c['createdAt'] as DateTime?;
  if (policy == null || created == null) return null;
  final business = policy['businessHours'] == true;
  final closed = closedCaseStatuses.contains(c['status']);
  final pausedNow = c['status'] == pausedCaseStatus && c['pausedAt'] is DateTime;
  var paused = ((c['pausedMins'] as num?) ?? 0).toInt();
  if (pausedNow) paused += business ? workingMinutesBetween(c['pausedAt'] as DateTime, now) : now.difference(c['pausedAt'] as DateTime).inMinutes;

  SlaClock clock(String name, int target, DateTime? doneAt, {bool canPause = false}) {
    final due = _deadline(created, target + (canPause ? paused : 0), business);
    if (doneAt != null) return SlaClock(name, due, doneAt.isAfter(due) ? SlaState.missed : SlaState.met, doneAt);
    if (canPause && pausedNow) return SlaClock(name, due, SlaState.paused, null);
    if (now.isAfter(due)) return SlaClock(name, due, SlaState.breached, null);
    final left = business ? workingMinutesBetween(now, due) : due.difference(now).inMinutes;
    // At risk in the last quarter of the window, and always in the last hour.
    final risky = left <= 60 || left <= target / 4;
    return SlaClock(name, due, risky ? SlaState.atRisk : SlaState.onTrack, null);
  }

  final resolvedAt = closed ? (c['resolvedAt'] as DateTime? ?? now) : null;
  final respondedAt = (c['respondedAt'] as DateTime?) ?? resolvedAt;
  return CaseSla(
    clock('First response', _minutes(policy['responseHours']), respondedAt),
    clock('Resolution', _minutes(policy['resolveHours']), resolvedAt, canPause: true),
    policy,
  );
}

/// "45m", "5h", "3d".
String shortSpan(Duration d) {
  final m = d.inMinutes.abs();
  if (m < 60) return '${m < 1 ? 1 : m}m';
  if (m < 48 * 60) return '${(m / 60).round()}h';
  return '${(m / 1440).round()}d';
}

/// What a clock says, in a few words.
String slaText(SlaClock k, DateTime now) => switch (k.state) {
      SlaState.met => '${k.name} met',
      SlaState.missed => '${k.name} missed by ${shortSpan(k.doneAt!.difference(k.due))}',
      SlaState.paused => '${k.name} paused (waiting on customer)',
      SlaState.breached => '${k.name} overdue by ${shortSpan(now.difference(k.due))}',
      _ => '${k.name} due in ${shortSpan(k.due.difference(now))}',
    };

/// The SLA fields a case gets when it is saved: when it was first answered, when it was resolved, and how long it waited
/// on the customer. Moving a case on from New counts as the first response; closing it resolves it; reopening clears that.
Rec stampCase(Rec? before, Rec draft, DateTime now, {bool businessHours = false}) {
  final out = {...draft};
  final was = before?['status'];
  final to = draft['status'];
  if (to == pausedCaseStatus && was != pausedCaseStatus) out['pausedAt'] = now;
  if (was == pausedCaseStatus && to != pausedCaseStatus && before?['pausedAt'] is DateTime) {
    final since = before!['pausedAt'] as DateTime;
    out['pausedMins'] = ((before['pausedMins'] as num?) ?? 0) + (businessHours ? workingMinutesBetween(since, now) : now.difference(since).inMinutes);
    out['pausedAt'] = null;
  }
  if (before != null && out['respondedAt'] == null && was == 'New' && to != 'New') out['respondedAt'] = now;
  if (closedCaseStatuses.contains(to) && !closedCaseStatuses.contains(was)) {
    out['resolvedAt'] = now;
    out['respondedAt'] ??= now;
  }
  if (before != null && !closedCaseStatuses.contains(to) && closedCaseStatuses.contains(was)) out['resolvedAt'] = null;
  return out;
}

/// One step up in priority, for escalating a case.
String raisePriority(Object? p) => switch (p) { 'Low' => 'Normal', 'Normal' => 'High', _ => 'Urgent' };

// ---------------------------------------------------------------- Sales targets

/// The month (or quarter) that contains [now]: start inclusive, end exclusive.
(DateTime, DateTime) targetPeriod(DateTime now, {bool quarter = false}) {
  if (!quarter) return (DateTime(now.year, now.month), DateTime(now.year, now.month + 1));
  final first = (now.month - 1) ~/ 3 * 3 + 1;
  return (DateTime(now.year, first), DateTime(now.year, first + 3));
}

bool inPeriod(Object? d, (DateTime, DateTime) p) => d is DateTime && !d.isBefore(p.$1) && d.isBefore(p.$2);

/// Share of the period gone by at [now], 0 to 1.
double elapsedShare(DateTime now, (DateTime, DateTime) p) =>
    (now.difference(p.$1).inMinutes / p.$2.difference(p.$1).inMinutes).clamp(0.0, 1.0);

/// Achieved, On track (at least 90% of where the calendar says it should be) or Behind.
String targetPace(num done, num target, double elapsed) {
  if (target <= 0) return 'No target';
  if (done >= target) return 'Achieved';
  return done >= target * elapsed * 0.9 ? 'On track' : 'Behind';
}

// ---------------------------------------------------------------- Follow-up sequences

/// Kinds of step a sequence can hold.
const stepKinds = ['Call', 'Email', 'WhatsApp', 'Task'];

/// Modules a sequence can run on.
const sequenceModules = {'leads': 'Leads', 'contacts': 'Contacts', 'opportunities': 'Deals'};

List<Rec> stepsOf(Rec sequence) => [for (final s in (sequence['steps'] as List?) ?? const []) Map<String, Object?>.from(s as Map)];

/// "Day 0 Call · Day 2 Email · Day 5 Call".
String stepsSummary(Rec sequence) => stepsOf(sequence).map((s) => 'Day ${s['day']} ${s['kind']}').join(' · ');

/// When a step falls due: [day] days after the sequence started, never before [today].
DateTime stepDue(DateTime started, Object? day, DateTime today) {
  final d = DateTime(started.year, started.month, started.day + ((day as num?) ?? 0).toInt());
  final t = DateTime(today.year, today.month, today.day);
  return d.isBefore(t) ? t : d;
}

/// Why a change to a lead or deal ends its sequences: there is no one left to chase. Null when it keeps going.
String? sequenceStopReason(String module, Rec? before, Rec after) {
  if (before == null) return null;
  if (module == 'leads' && before['status'] != after['status']) {
    return switch (after['status']) { 'Converted' => 'Lead converted', 'Lost' || 'Unqualified' => 'Lead closed', _ => null };
  }
  if (module == 'opportunities' && before['stage'] != after['stage']) {
    return switch (after['stage']) { 'Won' => 'Deal won', 'Lost' => 'Deal lost', _ => null };
  }
  return null;
}

/// The task a sequence step becomes, linked to the record it chases.
Rec stepTask(Rec sequence, Rec enrollment, int index, Rec record, DateTime today) {
  final steps = stepsOf(sequence);
  final s = steps[index];
  final module = enrollment['module'];
  return {
    'name': '${s['kind']}: ${s['text']} (${record['name']})',
    'status': 'Not Started', 'priority': 'Normal',
    'date': stepDue(enrollment['startedAt'] as DateTime, s['day'], today),
    'ownerId': enrollment['ownerId'],
    'accountId': module == 'opportunities' || module == 'contacts' ? record['accountId'] : null,
    if (module == 'leads') 'leadId': record['id'],
    if (module == 'opportunities') 'opportunityId': record['id'],
    if (module == 'contacts') 'contactId': record['id'],
    'enrollmentId': enrollment['id'], 'sequenceStep': index, 'stepKind': s['kind'],
  };
}
