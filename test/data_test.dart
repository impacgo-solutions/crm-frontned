import 'package:flutter_test/flutter_test.dart';
import 'package:impacgo_erp_crm/data/erp_service.dart';
import 'package:impacgo_erp_crm/data/insights.dart';
import 'package:impacgo_erp_crm/data/mock_data.dart';
import 'package:impacgo_erp_crm/data/modules.dart';

void main() {
  final db = buildMockData();

  test('demo data is the same on every launch', () {
    final again = buildMockData();
    expect(again['leads']!.map((l) => l['name']), db['leads']!.map((l) => l['name']));
    expect(again['opportunities']!.map((o) => o['nextStep']), db['opportunities']!.map((o) => o['nextStep']));
  });

  test('most open deals carry a next step, and some do not', () {
    final open = db['opportunities']!.where(isOpenDeal).toList();
    final withStep = open.where((o) => o['nextStep'] != null).length;
    expect(withStep, greaterThan(open.length ~/ 2));
    expect(withStep, lessThan(open.length));
    expect(db['opportunities']!.where((o) => !isOpenDeal(o) && o['nextStep'] != null), isEmpty);
  });

  test('no demo deal claims to come from a lead', () {
    expect(db['opportunities']!.where((o) => o['leadId'] != null), isEmpty);
  });

  test('leads and contacts no longer require an email', () {
    for (final id in ['leads', 'contacts']) {
      expect(moduleById[id]!.field('email')!.required, isFalse, reason: id);
      expect(phoneOrEmailModules, contains(id));
    }
  });

  test('every essential field exists on its module', () {
    for (final e in essentialFields.entries) {
      for (final key in e.value) {
        expect(moduleById[e.key]!.field(key), isNotNull, reason: '${e.key}.$key');
      }
    }
  });

  test('tasks can link to the lead or deal they follow up', () {
    expect(moduleById['tasks']!.field('leadId')!.link, 'leads');
    expect(moduleById['tasks']!.field('opportunityId')!.link, 'opportunities');
  });

  test('a sales order keeps the deal it came from', () async {
    final erp = MockErpService();
    final deal = db['opportunities']!.firstWhere(isOpenDeal);
    final quote = await erp.createQuotation(deal);
    final order = await erp.createSalesOrder(quote);
    expect(quote['opportunityId'], deal['id']);
    expect(order['opportunityId'], deal['id']);
    expect(order['amount'], deal['amount']);
  });
}
