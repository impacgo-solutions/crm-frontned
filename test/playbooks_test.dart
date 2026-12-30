import 'package:flutter_test/flutter_test.dart';
import 'package:impacgo_erp_crm/data/playbooks.dart';

void main() {
  group('business hours', () {
    // 2027-01-01 is a Friday.
    final fri1730 = DateTime(2027, 1, 1, 17, 30);
    test('time runs over the weekend into Monday morning', () {
      expect(addWorkingMinutes(fri1730, 120), DateTime(2027, 1, 4, 10, 30));
      expect(workingMinutesBetween(fri1730, DateTime(2027, 1, 4, 10, 30)), 120);
    });
    test('before opening starts at 09:30', () {
      expect(addWorkingMinutes(DateTime(2027, 1, 5, 7, 0), 30), DateTime(2027, 1, 5, 10, 0));
      expect(workingMinutesBetween(DateTime(2027, 1, 5, 7, 0), DateTime(2027, 1, 5, 9, 0)), 0);
    });
  });

  group('case SLA', () {
    const urgent = {'priority': 'Urgent', 'responseHours': 1, 'resolveHours': 4, 'businessHours': false, 'active': true};
    final now = DateTime(2027, 1, 6, 12, 0);
    test('no reply after two hours is overdue; resolution still on time', () {
      final s = caseSla({'priority': 'Urgent', 'status': 'New', 'createdAt': now.subtract(const Duration(hours: 2))}, [urgent], now)!;
      expect(s.response.state, SlaState.breached);
      expect(s.resolution.state, SlaState.onTrack);
      expect(s.current.name, 'First response');
      expect(slaText(s.response, now), 'First response overdue by 1h');
    });
    test('the last quarter of the window is at risk', () {
      final s = caseSla({'priority': 'Urgent', 'status': 'Assigned', 'createdAt': now.subtract(const Duration(minutes: 200)), 'respondedAt': now.subtract(const Duration(minutes: 190))}, [urgent], now)!;
      expect(s.response.state, SlaState.met);
      expect(s.resolution.state, SlaState.atRisk);
    });
    test('waiting on the customer pauses resolution and moves its deadline', () {
      final s = caseSla({'priority': 'Urgent', 'status': 'Pending', 'createdAt': now.subtract(const Duration(hours: 5)), 'respondedAt': now, 'pausedAt': now.subtract(const Duration(hours: 3))}, [urgent], now)!;
      expect(s.resolution.state, SlaState.paused);
      expect(s.resolution.due, now.add(const Duration(hours: 2)));
    });
    test('no policy, no clock', () {
      expect(caseSla({'priority': 'Low', 'createdAt': now}, [urgent], now), isNull);
    });
    test('stamps: reply, pause, resume, close, reopen', () {
      final t0 = DateTime(2027, 1, 6, 10);
      var c = stampCase({'status': 'New'}, {'status': 'Assigned'}, t0);
      expect(c['respondedAt'], t0);
      c = stampCase(c, {...c, 'status': 'Pending'}, t0.add(const Duration(hours: 1)));
      expect(c['pausedAt'], t0.add(const Duration(hours: 1)));
      c = stampCase(c, {...c, 'status': 'Assigned'}, t0.add(const Duration(hours: 3)));
      expect(c['pausedMins'], 120);
      expect(c['pausedAt'], isNull);
      c = stampCase(c, {...c, 'status': 'Closed'}, t0.add(const Duration(hours: 4)));
      expect(c['resolvedAt'], t0.add(const Duration(hours: 4)));
      c = stampCase(c, {...c, 'status': 'Assigned'}, t0.add(const Duration(hours: 5)));
      expect(c['resolvedAt'], isNull);
    });
    test('escalating raises priority one level', () {
      expect(raisePriority('Low'), 'Normal');
      expect(raisePriority('High'), 'Urgent');
      expect(raisePriority('Urgent'), 'Urgent');
    });
  });

  group('targets', () {
    test('month and quarter periods', () {
      expect(targetPeriod(DateTime(2027, 5, 15)), (DateTime(2027, 5), DateTime(2027, 6)));
      expect(targetPeriod(DateTime(2027, 5, 15), quarter: true), (DateTime(2027, 4), DateTime(2027, 7)));
      expect(targetPeriod(DateTime(2027, 12, 3), quarter: true), (DateTime(2027, 10), DateTime(2028, 1)));
    });
    test('pace against the calendar', () {
      expect(targetPace(100, 100, 0.3), 'Achieved');
      expect(targetPace(50, 100, 0.5), 'On track');
      expect(targetPace(20, 100, 0.5), 'Behind');
      expect(targetPace(0, 0, 0.5), 'No target');
    });
  });

  group('sequences', () {
    test('a step falls due on its day, never in the past', () {
      expect(stepDue(DateTime(2027, 1, 1, 15), 3, DateTime(2027, 1, 1)), DateTime(2027, 1, 4));
      expect(stepDue(DateTime(2027, 1, 1), 1, DateTime(2027, 1, 9)), DateTime(2027, 1, 9));
    });
    test('closing a lead or deal ends its sequence', () {
      expect(sequenceStopReason('leads', {'status': 'New'}, {'status': 'Converted'}), 'Lead converted');
      expect(sequenceStopReason('leads', {'status': 'New'}, {'status': 'Contacted'}), isNull);
      expect(sequenceStopReason('opportunities', {'stage': 'Negotiation'}, {'stage': 'Won'}), 'Deal won');
      expect(sequenceStopReason('opportunities', null, {'stage': 'Won'}), isNull);
    });
    test('a step becomes a linked task', () {
      final seq = {'steps': [{'day': 0, 'kind': 'Call', 'text': 'Say hello'}, {'day': 2, 'kind': 'Email', 'text': 'Send brochure'}]};
      final run = {'id': 'e1', 'module': 'leads', 'ownerId': 'u1', 'startedAt': DateTime(2027, 1, 1)};
      final t = stepTask(seq, run, 1, {'id': 'l1', 'name': 'Asha'}, DateTime(2027, 1, 1));
      expect(t['name'], 'Email: Send brochure (Asha)');
      expect(t['date'], DateTime(2027, 1, 3));
      expect(t['leadId'], 'l1');
      expect(t['enrollmentId'], 'e1');
      expect(stepsSummary(seq), 'Day 0 Call · Day 2 Email');
    });
  });
}
