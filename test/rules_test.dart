import 'package:flutter_test/flutter_test.dart';
import 'package:impacgo_erp_crm/data/insights.dart';
import 'package:impacgo_erp_crm/data/modules.dart';
import 'package:impacgo_erp_crm/data/rules.dart';
import 'package:impacgo_erp_crm/models/module.dart';

void main() {
  group('duplicate matching', () {
    test('phone numbers match on their last 10 digits', () {
      expect(phoneKey('+91 98765 43210'), '9876543210');
      expect(phoneKey('098765-43210'), '9876543210');
      expect(phoneKey('12345'), '', reason: 'too short to compare');
    });

    test('company names ignore case, punctuation and legal endings', () {
      expect(companyKey('Acme Pvt. Ltd.'), 'acme');
      expect(companyKey('The ACME Company'), 'acme');
      expect(companyKey('Acme Labs LLP'), 'acme labs');
    });

    test('a lead matches on email or phone', () {
      expect(sameAs({'email': 'Ravi@Acme.example'}, {'email': 'ravi@acme.example'}), 'email');
      expect(sameAs({'phone': '+91 98765 43210'}, {'phone': '9876543210'}), 'phone');
      expect(sameAs({'email': 'a@x.example', 'phone': ''}, {'email': 'b@x.example', 'phone': ''}), isNull);
    });

    test('a company matches on its cleaned name', () {
      expect(sameAs({'name': 'Northwind Traders Pvt Ltd'}, {'name': 'northwind traders'}, company: true), 'name');
      expect(sameAs({'name': 'Northwind'}, {'name': 'Southwind'}, company: true), isNull);
    });
  });

  test('a lead needs a phone number or an email', () {
    expect(missingContactRoute({'name': 'A'}), isTrue);
    expect(missingContactRoute({'phone': '98765 43210'}), isFalse);
    expect(missingContactRoute({'email': 'a@b.example'}), isFalse);
  });

  group('guarded stages', () {
    test('Converted is offered only to a lead that already has it', () {
      const options = ['New', 'Qualified', 'Converted', 'Lost'];
      expect(pickableStatuses('leads', options, 'New'), ['New', 'Qualified', 'Lost']);
      expect(pickableStatuses('leads', options, 'Converted'), options);
      expect(pickableStatuses('cases', ['New', 'Converted'], 'New'), ['New', 'Converted']);
    });

    test('Converted leads and Won deals go through their guided step', () {
      expect(needsGuidedStep('leads', 'Converted'), isTrue);
      expect(needsGuidedStep('opportunities', 'Won'), isTrue);
      expect(needsGuidedStep('opportunities', 'Negotiation'), isFalse);
      expect(needsGuidedStep('leads', 'Qualified'), isFalse);
    });
  });

  group('next step', () {
    final today = DateTime.now();
    test('an open deal without a next step is flagged', () {
      expect(nextStepProblem({'stage': 'Proposal Sent'}), 'No next step');
      expect(nextStepProblem({'stage': 'Proposal Sent', 'nextStep': 'Call', 'nextStepDate': today.subtract(const Duration(days: 2))}), 'Next step overdue');
      expect(nextStepProblem({'stage': 'Proposal Sent', 'nextStep': 'Call', 'nextStepDate': today.add(const Duration(days: 1))}), isNull);
    });

    test('closed deals need no next step', () {
      expect(nextStepProblem({'stage': 'Won'}), isNull);
      expect(nextStepProblem({'stage': 'Lost'}), isNull);
    });

    test('deal health counts a missing next step', () {
      final fresh = {'stage': 'Negotiation', 'lastTouch': today, 'stageSince': today, 'closeDate': today.add(const Duration(days: 20))};
      expect(dealHealth({...fresh, 'nextStep': 'Send contract', 'nextStepDate': today}).$1, 'Healthy');
      expect(dealHealth(fresh).$1, 'Needs attention');
      expect(dealHealth(fresh).$3, contains('No next step'));
    });
  });

  test('lead heat follows the score', () {
    expect(leadHeat({'source': 'Partner', 'amount': 1200000, 'status': 'Qualified'}).$1, 'Hot');
    expect(leadHeat({'source': 'Web Site', 'status': 'Contacted', 'phone': '98765 43210'}).$1, 'Warm');
    expect(leadHeat({'status': 'New'}).$1, 'Cold');
  });

  test('a merge keeps the kept record\'s values and only fills its gaps', () {
    final keep = {'id': 'leads-1', 'name': 'Asha', 'phone': '98765 43210', 'email': '', 'city': null};
    final other = {'id': 'leads-2', 'name': 'Asha K', 'phone': '011 2345 678', 'email': 'asha@x.in', 'city': 'Pune', 'createdAt': DateTime(2026)};
    expect(mergeFields(keep, other), {'email': 'asha@x.in', 'city': 'Pune'});
  });

  test('specific assignment rules win over the catch-all', () {
    final rules = [
      {'name': 'Web leads', 'source': 'Web Site', 'assigneeId': 'users-2', 'active': true},
      {'name': 'Partner leads', 'source': 'Partner', 'assigneeId': 'users-3', 'active': false},
      {'name': 'Everything else', 'assigneeId': 'users-4', 'active': true},
    ];
    String? owner(Rec lead) => orderedRules(rules).where((r) => ruleMatches(r, lead)).firstOrNull?['assigneeId'] as String?;
    expect(owner({'source': 'Web Site'}), 'users-2');
    expect(owner({'source': 'Partner'}), 'users-4', reason: 'an inactive rule is skipped');
    expect(owner({}), 'users-4');
  });

  test('a deal goes stale after its stage\'s limit, closed deals never', () {
    final now = DateTime.now();
    final deal = {'stage': 'Negotiation', 'lastTouch': now.subtract(const Duration(days: 9))};
    expect(isStale(deal, stageRotDays['Negotiation']!), isTrue);
    expect(isStale({...deal, 'stage': 'Prospecting'}, stageRotDays['Prospecting']!), isFalse);
    expect(isStale({...deal, 'stage': 'Won'}, 7), isFalse);
    expect(dealHealth(deal, rotDays: 7).$3.first, 'No activity for 9 days (Negotiation allows 7)');
  });

  test('only a connected call counts as held', () {
    expect(callOutcomes.first, 'Connected');
    expect(callOutcomes, containsAll(['No answer', 'Left voicemail', 'Busy', 'Wrong number']));
  });

  test('company and website from a work email, not from webmail', () {
    expect(companyFromEmail('asha@acme-labs.in'), ('Acme Labs', 'https://acme-labs.in'));
    expect(companyFromEmail('ravi@mail.zenith.co.in'), ('Zenith', 'https://zenith.co.in'));
    expect(companyFromEmail('someone@gmail.com'), isNull);
    expect(companyFromEmail('asha@acme'), isNull);
  });

  test('phone numbers and names are tidied the same way', () {
    for (final v in ['9876543210', '09876543210', '98765-43210', '+91 9876543210', '+91-98765-43210']) {
      expect(tidyPhone(v), '+91 98765 43210', reason: v);
    }
    expect(tidyPhone('+44  20 7946 0958'), '+44 20 7946 0958');
    expect(tidyPhone('080 2345 6789'), '080 2345 6789', reason: 'a landline is left as typed');
    expect(tidyName('  asha   rao '), 'Asha Rao');
    expect(tidyName('ASHA RAO'), 'Asha Rao');
    expect(tidyName('Ian McKenzie'), 'Ian McKenzie');
  });

  test('a pasted email signature fills the lead', () {
    final r = parseContactBlock('Thanks,\nAsha Rao\nHead of Procurement\nZenith Retail Pvt Ltd\nMobile: +91 98765 43210\nasha.rao@zenithretail.in\nwww.zenithretail.in');
    expect(r['name'], 'Asha Rao');
    expect(r['title'], 'Head of Procurement');
    expect(r['accountName'], 'Zenith Retail Pvt Ltd');
    expect(r['phone'], '+91 98765 43210');
    expect(r['email'], 'asha.rao@zenithretail.in');
    expect(r['website'], 'https://www.zenithretail.in');
  });

  test('a one-line contact and labelled fields are read too', () {
    final r = parseContactBlock('ravi kumar, CTO, ravi@brightlabs.io, 98111 22334');
    expect(r['name'], 'Ravi Kumar');
    expect(r['title'], 'CTO');
    expect(r['accountName'], 'Brightlabs', reason: 'no company line, so it comes from the email');
    expect(r['phone'], '+91 98111 22334');
    final l = parseContactBlock('Name: Meena Shah\nCompany: Orbit Foods\nDesignation: Owner\nPh: 9123456780');
    expect(l, containsPair('name', 'Meena Shah'));
    expect(l, containsPair('accountName', 'Orbit Foods'));
    expect(l, containsPair('title', 'Owner'));
    expect(l, containsPair('phone', '+91 91234 56780'));
  });

  test('call and WhatsApp links', () {
    expect(telLink('+91 98765 43210'), 'tel:+919876543210');
    expect(whatsAppLink('98765 43210'), 'https://wa.me/919876543210');
    expect(whatsAppLink('+44 20 7946 0958'), 'https://wa.me/442079460958');
    expect(telLink('123'), isNull);
    expect(whatsAppLink(null), isNull);
  });
}
