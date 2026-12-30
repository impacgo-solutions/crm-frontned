import 'dart:math';

import '../models/module.dart';
import 'modules.dart';
import 'playbooks.dart';

/// The sources the demo records were drawn from. New sources (IndiaMART, JustDial, WhatsApp) are left out so the demo
/// records stay the same as before.
const _demoSources = ['Web Site', 'Call', 'Email', 'Partner', 'Existing Customer', 'Public Relations', 'Campaign', 'Other'];

/// Deterministic demo data: same seed, same records on every launch.
Map<String, List<Rec>> buildMockData() {
  final r = Random(7);
  T pick<T>(List<T> l) => l[r.nextInt(l.length)];
  final today = DateTime.now();
  final base = DateTime(today.year, today.month, today.day);
  DateTime day(int from, int to) => base.add(Duration(days: from + r.nextInt(to - from + 1)));
  DateTime at(int from, int to) => day(from, to).add(Duration(hours: 9 + r.nextInt(8), minutes: pick([0, 30])));
  final db = <String, List<Rec>>{for (final m in modules) m.id: <Rec>[]};
  List<Rec> fill(String id, int n, Rec Function(int i) make) =>
      db[id] = List.generate(n, (i) => {'id': '$id-${i + 1}', 'createdAt': at(-160, 0), ...make(i)});
  String ref(String id) => pick(db[id]!)['id'] as String;

  const people = ['Aarav Sharma', 'Diya Patel', 'Vihaan Reddy', 'Ananya Iyer', 'Arjun Mehta', 'Ishita Rao', 'Kabir Nair', 'Meera Joshi', 'Rohan Gupta', 'Sara Khan', 'Dev Malhotra', 'Nisha Verma', 'Liam Carter', 'Emma Wright', 'Noah Fischer', 'Olivia Brown', 'Lucas Martin', 'Sofia Rossi', 'Kenji Tanaka', 'Amara Okafor'];
  const companies = ['Northwind Traders', 'Bluepeak Systems', 'Cedar Health', 'Orbit Logistics', 'Saffron Retail', 'Vertex Energy', 'Lumen Education', 'Harbor Finance', 'Pinewood Manufacturing', 'Skyline Realty', 'Quanta Telecom', 'Maple Consulting'];
  const cities = ['Hyderabad', 'Bengaluru', 'Mumbai', 'Pune', 'Chennai', 'Delhi', 'Dubai', 'Singapore', 'London'];
  const streets = ['14 Lake Road', '7 Market Street', '221 Tech Park', '5 Hill View'];
  String mail(String n, String c) => '${n.split(' ').first.toLowerCase()}@${c.split(' ').first.toLowerCase()}.example';
  String phone() => '+91 9${r.nextInt(9000) + 1000} ${r.nextInt(90000) + 10000}';
  Rec address() => {'street': pick(streets), 'city': pick(cities), 'country': 'India'};

  fill('roles', 4, (i) => {'name': ['Administrator', 'Sales Manager', 'Sales Executive', 'Support Agent'][i], 'description': 'Default role'});
  fill('teams', 3, (i) => {'name': ['Sales', 'Marketing', 'Support'][i], 'position': 'Lead, Member', 'description': ''});
  fill('users', 8, (i) => {
    'name': people[i], 'userName': people[i].split(' ').first.toLowerCase(), 'email': mail(people[i], 'impacgo'),
    'type': i == 0 ? 'Admin' : 'Regular', 'roleId': db['roles']![i == 0 ? 0 : 1 + i % 3]['id'], 'teamId': db['teams']![i % 3]['id'],
    'title': i == 0 ? 'CRM Administrator' : 'Executive', 'active': i != 7, 'twoFactor': i < 2,
  });
  fill('accounts', 12, (i) => {
    'name': companies[i], 'type': pick(['Customer', 'Customer', 'Partner', 'Reseller', 'Investor']), 'industry': pick(industries),
    'website': 'https://${companies[i].split(' ').first.toLowerCase()}.example', 'email': mail('info', companies[i]),
    'phone': phone(), 'sicCode': '${r.nextInt(8999) + 1000}', ...address(), 'ownerId': ref('users'),
    'description': 'Key relationship in the ${pick(cities)} region.',
  });
  fill('contacts', 28, (i) {
    final n = people[(i + 5) % people.length];
    final a = db['accounts']![i % 12];
    return {
      'name': i < 20 ? n : '${n.split(' ').first} ${people[(i + 1) % 20].split(' ').last}', 'salutation': pick(['Mr.', 'Ms.', 'Dr.']), 'accountId': a['id'],
      'title': pick(['CEO', 'CTO', 'Procurement Head', 'Finance Manager', 'Operations Lead']), 'role': pick(['Decision Maker', 'Evaluator', 'Influencer']),
      'email': mail(n, a['name'] as String), 'phone': phone(), 'doNotCall': r.nextInt(8) == 0, ...address(), 'ownerId': ref('users'),
    };
  });
  fill('leads', 34, (i) {
    final n = people[(i * 3 + 2) % people.length];
    final c = '${pick(['Aster', 'Nimbus', 'Crest', 'Zenith', 'Ember', 'Kite', 'Delta'])} ${pick(['Labs', 'Foods', 'Works', 'Ventures', 'Digital'])}';
    return {
      'name': n, 'accountName': c, 'title': pick(['Founder', 'Manager', 'Director']),
      'status': pick(['New', 'New', 'Contacted', 'Contacted', 'Qualified', 'Unqualified', 'Converted', 'Lost']), 'source': pick(_demoSources),
      'industry': pick(industries), 'amount': (r.nextInt(60) + 4) * 25000, 'email': mail(n, c), 'phone': phone(), ...address(), 'ownerId': ref('users'),
    };
  });
  const deals = ['ERP rollout', 'Licence renewal', 'Support contract', 'Analytics add-on', 'Cloud migration', 'HR suite', 'Field app'];
  fill('opportunities', 36, (i) {
    final a = db['accounts']![i % 12];
    final stage = pick(stageProbability.keys.toList());
    final closed = stage == 'Won' || stage == 'Lost';
    return {
      'name': '${a['name']} - ${pick(deals)}', 'accountId': a['id'],
      'contactId': db['contacts']![i % 12]['id'], 'stage': stage, 'probability': stageProbability[stage],
      'amount': (r.nextInt(80) + 6) * 25000, 'closeDate': closed ? day(-170, -1) : day(3, 90), 'source': pick(_demoSources), 'ownerId': ref('users'),
    };
  });
  Rec related() {
    final c = pick(db['contacts']!);
    return {'contactId': c['id'], 'accountId': c['accountId'], 'ownerId': ref('users')};
  }

  fill('tasks', 30, (i) => {
    'name': pick(['Send proposal', 'Follow up on quote', 'Prepare demo', 'Collect signed NDA', 'Update pricing sheet', 'Review contract']),
    'status': pick(['Not Started', 'Not Started', 'Started', 'Completed', 'Deferred']), 'priority': pick(priorities), 'date': day(-10, 21), ...related(),
  });
  fill('meetings', 22, (i) {
    final d = at(-20, 25);
    return {
      'name': pick(['Product demo', 'Kickoff', 'Quarterly review', 'Negotiation round', 'Discovery workshop']),
      'status': d.isBefore(today) ? pick(['Held', 'Held', 'Not Held']) : 'Planned', 'date': d, 'duration': pick([30, 45, 60, 90]),
      'joinUrl': 'https://meet.example/room-${i + 1}', ...related(),
    };
  });
  fill('calls', 20, (i) {
    final d = at(-20, 20);
    return {
      'name': pick(['Intro call', 'Renewal check-in', 'Support callback', 'Pricing discussion']), 'status': d.isBefore(today) ? 'Held' : 'Planned',
      'direction': pick(['Outbound', 'Inbound']), 'date': d, 'duration': pick([10, 15, 30]), ...related(),
    };
  });
  fill('cases', 24, (i) => {
    'name': pick(['Cannot sign in', 'Invoice mismatch', 'Export is slow', 'Request new user', 'Data import failed', 'Feature question']),
    'number': 'C-${1001 + i}', 'status': pick(['New', 'Assigned', 'Assigned', 'Pending', 'Closed', 'Closed', 'Rejected']), 'priority': pick(priorities),
    'type': ['Question', 'Incident', 'Problem', 'Service Request'][i % 4], 'description': 'Reported by the customer through email.', ...related(),
  });
  fill('documents', 16, (i) {
    final type = pick(['Contract', 'NDA', 'EULA', 'License Agreement']);
    final a = pick(db['accounts']!);
    return {
      'name': '$type - ${a['name']}', 'file': '${type.toLowerCase().replaceAll(' ', '-')}-${i + 1}.pdf', 'status': pick(['Draft', 'Active', 'Active', 'Expired']),
      'type': type, 'folder': pick(['Sales', 'Legal', 'Marketing', 'Support']), 'date': day(-200, -1), 'expiry': day(10, 400), 'accountId': a['id'], 'ownerId': ref('users'),
    };
  });
  const titles = ['Resetting your password', 'How invoicing works', 'Importing contacts from CSV', 'Data retention policy', 'Setting up email sync', 'Understanding roles', 'Export formats', 'Onboarding checklist'];
  fill('articles', 8, (i) => {
    'name': titles[i], 'status': i < 5 ? 'Published' : pick(['Draft', 'In Review', 'Archived']),
    'category': pick(['Getting started', 'Billing', 'Technical', 'Policies']), 'date': day(-200, -5), 'ownerId': ref('users'),
    'body': '${titles[i]}.\n\n1. Open the relevant screen.\n2. Follow the on-screen steps.\n3. Contact support if the issue continues.',
  });
  fill('campaigns', 8, (i) {
    final sent = (r.nextInt(40) + 10) * 100;
    return {
      'name': ['Spring launch', 'Partner newsletter', 'Renewal drive', 'Year-end offer', 'Webinar series', 'Trade expo', 'Product update', 'Referral push'][i],
      'status': pick(['Planning', 'Active', 'Active', 'Complete']), 'type': pick(['Email', 'Newsletter', 'Web', 'Mail']), 'date': day(-150, 20), 'endDate': day(30, 120),
      'budget': (r.nextInt(20) + 2) * 25000, 'revenue': (r.nextInt(60) + 2) * 25000, 'sent': sent, 'opened': sent * (30 + r.nextInt(30)) ~/ 100,
      'clicked': sent * (5 + r.nextInt(15)) ~/ 100, 'optedOut': r.nextInt(30), 'bounced': r.nextInt(60), 'leadsCreated': r.nextInt(40), 'ownerId': ref('users'),
    };
  });
  fill('targetLists', 6, (i) => {
    'name': ['Active customers', 'Trial users', 'Expo visitors', 'Partners', 'Dormant accounts', 'Webinar signups'][i],
    'category': pick(['Customers', 'Prospects', 'Events']), 'entries': (r.nextInt(50) + 5) * 20, 'optedOut': r.nextInt(25), 'campaignId': ref('campaigns'), 'ownerId': ref('users'),
  });
  fill('emailTemplates', 5, (i) => {
    'name': ['Introduction', 'Proposal follow-up', 'Case received', 'Renewal reminder', 'Newsletter'][i],
    'subject': ['Nice to meet you', 'Your proposal', 'We received your request', 'Your renewal is coming up', 'This month at Impacgo'][i],
    'category': ['Sales', 'Sales', 'Support', 'Sales', 'Marketing'][i],
    'body': 'Hello,\n\nThank you for your time. Please find the details below.\n\nRegards,\nImpacgo team',
  });
  fill('massEmails', 6, (i) => {
    'name': 'Send ${i + 1} - ${db['campaigns']![i]['name']}', 'status': pick(['Draft', 'Pending', 'Complete', 'Complete']),
    'campaignId': db['campaigns']![i]['id'], 'templateId': ref('emailTemplates'), 'targetListId': ref('targetLists'), 'date': at(-60, 30),
    'fromName': 'Impacgo', 'fromAddress': 'hello@impacgo.example', 'optOutLink': true,
  });
  fill('portals', 2, (i) => {'name': ['Customer portal', 'Partner portal'][i], 'url': 'https://portal${i + 1}.impacgo.example', 'active': i == 0});
  fill('emailAccounts', 3, (i) => {
    'name': ['Support inbox', 'Sales inbox', 'My mailbox'][i], 'email': ['support@impacgo.example', 'sales@impacgo.example', 'aarav@impacgo.example'][i],
    'type': i == 2 ? 'Personal' : 'Group (inbound)', 'host': 'imap.impacgo.example', 'smtpHost': 'smtp.impacgo.example', 'active': true,
  });
  fill('leadCapture', 2, (i) => {'name': ['Website form', 'Expo kiosk'][i], 'source': ['Web Site', 'Public Relations'][i], 'targetListId': ref('targetLists'), 'optIn': i == 0, 'active': true});
  fill('webhooks', 2, (i) => {'name': ['Lead.create', 'Deal.update'][i], 'url': 'https://hooks.example/${i + 1}', 'active': true});
  const jobNames = ['Clean up old data', 'Check email accounts', 'Check inbound email', 'Send scheduled email', 'Send notification email', 'Sync currency rates', 'Process webhook queue', 'Token control'];
  fill('jobs', jobNames.length, (i) => {'name': jobNames[i], 'schedule': pick(['* * * * *', '*/5 * * * *', '0 1 * * *']), 'status': 'Active', 'date': at(-2, 0)});
  fill('customFields', 2, (i) => {'name': ['GST number', 'Renewal month'][i], 'module': 'accounts', 'type': 'Text', 'required': false});
  fill('currencies', 3, (i) => {'name': ['INR', 'USD', 'EUR'][i], 'rate': [1, 83.2, 90.4][i], 'active': true});
  fill('calendars', 1, (i) => {'name': 'India office', 'days': 'Monday to Friday', 'hours': '09:30 - 18:30', 'timeZone': 'Asia/Kolkata'});
  fill('pdfTemplates', 2, (i) => {'name': ['Account summary', 'Quotation'][i], 'module': ['accounts', 'opportunities'][i], 'body': 'Name: {name}'});
  fill('authLog', 14, (i) => {'name': pick(db['users']!)['userName'], 'ip': '10.0.${r.nextInt(5)}.${r.nextInt(200)}', 'status': i % 6 == 5 ? 'Denied' : 'Success', 'date': at(-6, 0)});
  // Fields derived for health, segmentation and lost-deal analysis.
  // The first account has a won deal, so its 360 view shows the full journey.
  db['opportunities']![12].addAll({'stage': 'Won', 'probability': 100, 'closeDate': day(-60, -20)});
  for (var i = 0; i < db['accounts']!.length; i++) {
    final a = db['accounts']![i];
    a['segment'] = ['Enterprise', 'Mid-market', 'Small business'][i % 3];
    if (db['opportunities']!.any((o) => o['accountId'] == a['id'] && o['stage'] == 'Won')) a['customerCode'] = 'CUST-${1001 + i}';
  }
  for (final (i, o) in db['opportunities']!.indexed) {
    // Most deals were touched this week; about one in four has gone quiet, so the stale warning means something.
    o['lastTouch'] = i % 4 == 1 ? day(-30, -12) : day(-6, 0);
    o['stageSince'] = day(-45, -1);
    if (o['stage'] == 'Lost') o['lostReason'] = pick(lostReasons);
  }
  // Most open deals carry a next step; a few do not, or are overdue, so My Day has something to show.
  const steps = ['Send revised proposal', 'Demo for the finance team', 'Confirm budget with buyer', 'Share reference customer', 'Agree contract terms', 'Book site visit'];
  var n = 0;
  for (final o in db['opportunities']!) {
    if (o['stage'] == 'Won' || o['stage'] == 'Lost') continue;
    if (n++ % 4 == 3) continue;
    o['nextStep'] = pick(steps);
    o['nextStepDate'] = day(-3, 14);
  }
  fill('assignmentRules', 3, (i) => {'name': ['Web leads', 'Partner leads', 'Everything else'][i], 'source': ['Web Site', 'Partner', null][i], 'assigneeId': db['users']![i + 1]['id'], 'active': true});
  fill('workflows', 2, (i) => {'name': ['Welcome new lead', 'Follow up on stage change'][i], 'trigger': ['Lead created', 'Deal stage changes'][i], 'subject': ['Call the new lead', 'Confirm next step'][i], 'days': [1, 2][i], 'active': true});
  db['history'] = [];
  db['savedViews'] = [];
  fill('emails', 18, (i) {
    final c = pick(db['contacts']!);
    final folder = i < 11 ? 'Inbox' : (i < 15 ? 'Sent' : (i < 16 ? 'Drafts' : (i < 17 ? 'Archive' : 'Trash')));
    return {
      'folder': folder, 'from': folder == 'Sent' || folder == 'Drafts' ? 'aarav@impacgo.example' : c['email'],
      'to': folder == 'Sent' || folder == 'Drafts' ? c['email'] : 'aarav@impacgo.example',
      'name': pick(['Proposal questions', 'Meeting next week', 'Invoice copy', 'Trial extension', 'Thanks for the demo', 'Contract changes']),
      'body': 'Hi,\n\nCould you share the latest details when you get a moment? We would like to decide this month.\n\nThanks,\n${c['name']}',
      'date': at(-12, 0), 'read': i > 3, 'accountId': c['accountId'], 'contactId': c['id'],
    };
  });
  fill('notifications', 9, (i) {
    final kinds = [('opportunities', 'was assigned to you'), ('tasks', 'is due soon'), ('cases', 'has a new reply'), ('leads', 'was created from the web form')];
    final k = kinds[i % 4];
    final rec = db[k.$1]![i];
    return {'name': '${rec['name']} ${k.$2}', 'path': '${k.$1}/${rec['id']}', 'date': at(-5, 0), 'read': i > 3};
  });
  _addPlaybooks(db, today);
  _addCatalog(db, today);
  return db;
}

/// Products, price lists, territories, consent, products on deals, discount approvals and report schedules. Its own
/// random numbers, so the records above stay exactly as they were.
void _addCatalog(Map<String, List<Rec>> db, DateTime today) {
  final r = Random(11);
  DateTime ago(int days, [int hour = 10]) => DateTime(today.year, today.month, today.day - days, hour);

  const catalog = [
    // name, code, category, unit, price, GST, HSN/SAC
    ('Impacgo HRMS licence', 'HRMS-USR', 'Software licence', 'User per year', 6000, '18%', '997331'),
    ('Impacgo ERP Cloud', 'ERP-CLD', 'Subscription', 'User per month', 1500, '18%', '998315'),
    ('Analytics add-on', 'ANL-ADD', 'Subscription', 'User per month', 500, '18%', '998315'),
    ('Field sales app', 'FLD-APP', 'Subscription', 'User per month', 400, '18%', '998315'),
    ('Implementation services', 'SRV-IMP', 'Implementation', 'Day', 25000, '18%', '998314'),
    ('Data migration', 'SRV-MIG', 'Implementation', 'Each', 75000, '18%', '998314'),
    ('On-site training', 'TRN-ONS', 'Training', 'Day', 20000, '18%', '999293'),
    ('Online training', 'TRN-ONL', 'Training', 'Hour', 2500, '18%', '999293'),
    ('Premium support', 'SUP-PRM', 'Support', 'Year', 150000, '18%', '998713'),
    ('Standard support', 'SUP-STD', 'Support', 'Year', 50000, '18%', '998713'),
    ('Biometric attendance device', 'HW-BIO', 'Hardware', 'Each', 18000, '18%', '847150'),
    ('Legacy desktop licence', 'LEG-DSK', 'Software licence', 'Each', 12000, '18%', '997331'),
  ];
  db['products'] = [
    for (final (i, (name, code, category, unit, price, tax, hsn)) in catalog.indexed)
      {'id': 'products-${i + 1}', 'createdAt': ago(200 - i), 'name': name, 'code': code, 'category': category, 'unit': unit, 'price': price, 'tax': tax, 'hsn': hsn, 'active': i != 11},
  ];
  db['priceLists'] = [
    for (final (i, (name, adj, type, active)) in const [
      ('Standard price list', 0, 'All', true),
      ('Partner price list', -15, 'Partner', true),
      ('Reseller price list', -20, 'Reseller', true),
      ('Annual prepay offer', -5, 'All', true),
    ].indexed)
      {'id': 'priceLists-${i + 1}', 'createdAt': ago(180 - i), 'name': name, 'adjustment': adj, 'appliesTo': type, 'active': active},
  ];

  const regions = [
    ('South India', 'Hyderabad, Bengaluru, Chennai', 'users-6'),
    ('West India', 'Mumbai, Pune', 'users-7'),
    ('North India', 'Delhi', 'users-5'),
    ('Middle East', 'Dubai', 'users-2'),
    ('Asia Pacific and Europe', 'Singapore, London', 'users-1'),
  ];
  db['territories'] = [
    for (final (i, (name, cities, owner)) in regions.indexed)
      {'id': 'territories-${i + 1}', 'createdAt': ago(240), 'name': name, 'cities': cities, 'ownerId': owner, 'active': true},
  ];
  String? territoryOf(Object? city) =>
      db['territories']!.where((t) => '${t['cities']}'.split(',').map((c) => c.trim().toLowerCase()).contains('$city'.toLowerCase())).firstOrNull?['id'] as String?;
  for (final m in const ['accounts', 'leads']) {
    db[m] = [for (final x in db[m]!) {...x, 'territoryId': territoryOf(x['city'])}];
  }

  for (final m in const ['contacts', 'leads']) {
    db[m] = [
      for (final x in db[m]!)
        () {
          final email = r.nextInt(10) < 8, whatsapp = r.nextInt(10) < 6;
          final at = x['createdAt'] as DateTime;
          return {
            ...x, 'emailOptIn': email, 'whatsappOptIn': whatsapp,
            if (email || whatsapp) 'consentDate': DateTime(at.year, at.month, at.day),
            if (email || whatsapp) 'consentSource': x['source'] == 'Web Site' ? 'Web form' : consentSources[r.nextInt(consentSources.length)],
          };
        }(),
    ];
  }

  // Products on deals: every won deal and every other open one. The lines add up to the deal amount exactly.
  Rec product(String id) => db['products']!.firstWhere((p) => p['id'] == id);
  Rec line(String productId, num qty, {num? price, num discount = 0}) {
    final p = product(productId);
    return {'productId': productId, 'name': p['name'], 'qty': qty, 'price': price ?? p['price'], 'discount': discount, 'tax': p['tax']};
  }
  const mainFor = {
    'ERP rollout': 'products-2', 'Licence renewal': 'products-1', 'Support contract': 'products-9', 'Analytics add-on': 'products-3',
    'Cloud migration': 'products-6', 'HR suite': 'products-1', 'Field app': 'products-4',
  };
  int gcd(int a, int b) => b == 0 ? a : gcd(b, a % b);
  List<Rec> linesFor(Rec o) {
    final amount = (o['amount'] as num).toInt();
    final main = mainFor.entries.firstWhere((e) => '${o['name']}'.endsWith(e.key)).value;
    final price = (product(main)['price'] as num).toInt();
    final step = 25000 ~/ gcd(price, 25000);
    final blocks = (amount * 0.6) ~/ (step * price);
    final qty = step * (blocks < 1 ? 1 : blocks);
    if (qty * price > amount) return [line('products-5', amount ~/ 25000)];
    final rest = amount - qty * price;
    return [line(main, qty), if (rest > 0) line('products-5', rest ~/ 25000)];
  }
  final deals = db['opportunities']!;
  final open = [for (final o in deals) if (o['stage'] != 'Won' && o['stage'] != 'Lost') o['id']];
  final withLines = {for (final o in deals) if (o['stage'] == 'Won' || open.indexOf(o['id']) % 2 == 0) o['id']};
  // Two deals by other salespeople wait for a 20% discount; one was approved and one turned down.
  final others = [for (final o in deals) if (open.contains(o['id']) && o['ownerId'] != 'users-1' && withLines.contains(o['id'])) o];
  final pending = others.take(2).map((o) => o['id']).toSet();
  final approved = others.skip(2).take(1).map((o) => o['id']).toSet();
  final rejected = others.skip(3).take(1).map((o) => o['id']).toSet();
  db['opportunities'] = [
    for (final o in deals)
      if (!withLines.contains(o['id']))
        o
      else if (pending.contains(o['id']) || approved.contains(o['id']))
        // 20% off a special price: the deal amount is what is left after the discount.
        {...o, 'priceListId': 'priceLists-1', 'items': [line(mainFor.entries.firstWhere((e) => '${o['name']}'.endsWith(e.key)).value, 1, price: (o['amount'] as num) * 1.25, discount: 20)]}
      else
        {...o, 'priceListId': 'priceLists-1', 'items': linesFor(o)},
  ];
  Rec deal(Object? id) => db['opportunities']!.firstWhere((o) => o['id'] == id);
  var n = 0;
  Rec request(Object? id, String status, num discount, String reason, {String? comment, int daysAgo = 1}) {
    final o = deal(id);
    return {
      'id': 'approvals-${++n}', 'createdAt': ago(daysAgo, 11), 'name': '$discount% discount on ${o['name']}', 'opportunityId': id, 'discount': discount,
      'amount': o['amount'], 'requestedBy': o['ownerId'], 'approverId': 'users-1', 'status': status, 'reason': reason,
      if (status != 'Pending') 'decidedAt': ago(daysAgo - 1, 15),
      'comment': ?comment,
    };
  }
  db['approvals'] = [
    for (final id in pending) request(id, 'Pending', 20, 'Competitor quoted lower; customer will sign this month at this price.', daysAgo: 1 + n),
    for (final id in approved) request(id, 'Approved', 20, 'Three-year commitment and a reference case study.', comment: 'Approved for the three-year term.', daysAgo: 6),
    for (final id in rejected) request(id, 'Rejected', 30, 'Customer asked for a bigger discount.', comment: 'Too deep for this deal size; offer up to 15%.', daysAgo: 9),
  ];

  final monday = today.subtract(Duration(days: today.weekday - 1));
  db['reportSchedules'] = [
    {
      'id': 'reportSchedules-1', 'createdAt': ago(60), 'name': 'Sales Pipeline Report', 'reportId': 'pipeline', 'frequency': 'Weekly', 'day': 'Monday', 'time': '09:00',
      'period': 'This Month', 'recipients': 'Aarav Sharma, Kabir Nair', 'active': true, 'lastSent': DateTime(monday.year, monday.month, monday.day, 9), 'ownerId': 'users-1',
    },
    {
      'id': 'reportSchedules-2', 'createdAt': ago(90), 'name': 'Won Deals Report', 'reportId': 'won', 'frequency': 'Monthly', 'day': '1st', 'time': '09:30',
      'period': 'Last Month', 'recipients': 'Aarav Sharma', 'active': true, 'lastSent': DateTime(today.year, today.month, 1, 9, 30), 'ownerId': 'users-1',
    },
  ];
  db['recycleBin'] = [];
}

/// Targets, SLA timings and sequences. Drawn from their own seed, so every record above stays as it was.
void _addPlaybooks(Map<String, List<Rec>> db, DateTime now) {
  final r = Random(11);
  T pick<T>(List<T> l) => l[r.nextInt(l.length)];
  DateTime ago(int minMinutes, int maxMinutes) => now.subtract(Duration(minutes: minMinutes + r.nextInt(maxMinutes - minMinutes + 1)));

  // About half the won deals closed this month, so this month's targets show real progress.
  final monthStart = DateTime(now.year, now.month);
  var w = 0;
  for (final o in db['opportunities']!) {
    if (o['stage'] != 'Won' || w++ % 2 == 1) continue;
    final days = now.difference(monthStart).inDays;
    o['closeDate'] = DateTime(now.year, now.month, now.day - (days == 0 ? 0 : r.nextInt(days + 1)));
  }

  const monthly = [1500000, 1000000, 800000, 1200000, 900000, 1000000, 800000];
  final team = db['users']!.where((u) => u['active'] == true).toList();
  db['targets'] = [
    for (final (i, u) in team.indexed)
      {'id': 'targets-${i + 1}', 'name': '${u['name']}', 'userId': u['id'], 'revenue': monthly[i % monthly.length], 'activities': 8 + (i % 3) * 2},
  ];

  db['slaPolicies'] = [
    for (final (i, (p, respond, resolve, business)) in const [('Urgent', 1, 4, false), ('High', 2, 8, true), ('Normal', 4, 24, true), ('Low', 8, 40, true)].indexed)
      {'id': 'slaPolicies-${i + 1}', 'name': '$p cases', 'priority': p, 'responseHours': respond, 'resolveHours': resolve, 'businessHours': business, 'active': true},
  ];

  // Open cases were raised in the last few days, so some are on time, some close to the limit and a few overdue.
  const resolutions = ['Reset the account and confirmed the customer can sign in.', 'Corrected the invoice and sent a fresh copy.', 'Shared the steps in the knowledge base article.', 'Fixed the import file and re-ran it.'];
  for (final (i, c) in db['cases']!.indexed) {
    final status = c['status'];
    if (closedCaseStatuses.contains(status)) {
      final created = ago(3 * 1440, 40 * 1440);
      c['createdAt'] = created;
      c['respondedAt'] = created.add(Duration(minutes: 20 + r.nextInt(300)));
      c['resolvedAt'] = created.add(Duration(hours: 3 + r.nextInt(60)));
      if (status == 'Closed') {
        c['resolution'] = pick(resolutions);
        c['satisfaction'] = pick(const ['Satisfied', 'Satisfied', 'Satisfied', 'Neutral', 'Unhappy']);
        c['surveySent'] = true;
      }
    } else {
      // Every other open case came in within the last few hours.
      final created = i.isEven ? ago(20, 300) : ago(300, 3 * 1440);
      c['createdAt'] = created;
      if (status != 'New') c['respondedAt'] = created.add(Duration(minutes: 10 + r.nextInt(120)));
      if (status == pausedCaseStatus) c['pausedAt'] = ago(30, 600);
    }
  }

  Rec step(int day, String kind, String text) => {'day': day, 'kind': kind, 'text': text};
  db['sequences'] = [
    {
      'id': 'sequences-1', 'name': 'New lead follow-up', 'module': 'leads', 'active': true, 'autoStart': false,
      'steps': [step(0, 'Call', 'Introduce yourself and qualify'), step(1, 'WhatsApp', 'Share the brochure'), step(3, 'Email', 'Send a customer story'), step(6, 'Call', 'Ask for a meeting'), step(10, 'Email', 'Last check-in')],
    },
    {
      'id': 'sequences-2', 'name': 'Proposal follow-up', 'module': 'opportunities', 'active': true, 'autoStart': false,
      'steps': [step(1, 'Email', 'Check the proposal reached them'), step(3, 'Call', 'Walk through the pricing'), step(7, 'WhatsApp', 'Nudge for a decision'), step(12, 'Call', 'Agree the next step or close')],
    },
    {
      'id': 'sequences-3', 'name': 'Win back a quiet customer', 'module': 'contacts', 'active': true, 'autoStart': false,
      'steps': [step(0, 'Email', 'Share what is new'), step(4, 'Call', 'Check in on how things are going'), step(14, 'Email', 'Make an offer')],
    },
  ];

  // Two leads are already part-way through the new-lead sequence; their next step is due in a day or two.
  db['enrollments'] = [];
  final leads = db['leads']!.skip(6).where((l) => l['status'] == 'New' || l['status'] == 'Contacted').take(2).toList();
  final seq = db['sequences']!.first;
  for (final (i, l) in leads.indexed) {
    final e = {
      'id': 'enrollments-${i + 1}', 'name': '${l['name']}', 'sequenceId': seq['id'], 'module': 'leads', 'recordId': l['id'],
      'ownerId': l['ownerId'], 'status': 'Active', 'step': 1 + i, 'startedAt': DateTime(now.year, now.month, now.day - 1),
    };
    db['enrollments']!.add(e);
    db['tasks']!.add({'id': 'tasks-seq-${i + 1}', 'createdAt': now, ...stepTask(seq, e, 1 + i, l, now)});
  }
}
