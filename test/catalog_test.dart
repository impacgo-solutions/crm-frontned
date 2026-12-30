import 'package:flutter_test/flutter_test.dart';
import 'package:impacgo_erp_crm/data/catalog.dart';
import 'package:impacgo_erp_crm/data/mock_data.dart';
import 'package:impacgo_erp_crm/models/module.dart';

void main() {
  group('deal totals', () {
    final items = <Rec>[
      {'qty': 10, 'price': 1000, 'discount': 10, 'tax': '18%'},
      {'qty': 2, 'price': 25000, 'discount': 0, 'tax': '18%'},
    ];

    test('discount comes off before GST', () {
      final t = totalsOf(items);
      expect(t.gross, 60000);
      expect(t.discount, 1000);
      expect(t.net, 59000);
      expect(t.tax, closeTo(10620, 0.001));
      expect(t.total, closeTo(69620, 0.001));
    });

    test('biggest discount and GST rate', () {
      expect(maxDiscount(items), 10);
      expect(taxRate('18%'), 18);
      expect(taxRate(5), 5);
      expect(taxRate(null), 0);
    });
  });

  group('price lists', () {
    final lists = <Rec>[
      {'id': 'std', 'adjustment': 0, 'appliesTo': 'All', 'active': true},
      {'id': 'partner', 'adjustment': -15, 'appliesTo': 'Partner', 'active': true},
      {'id': 'old', 'adjustment': -50, 'appliesTo': 'Reseller', 'active': false},
    ];

    test('price on a list is rounded to the rupee', () => expect(priceOn({'price': 1499}, lists[1]), 1274));

    test('the deal pick wins, then the company type, then the list for everyone', () {
      expect(priceListFor({'priceListId': 'std'}, lists, 'Partner')?['id'], 'std');
      expect(priceListFor({}, lists, 'Partner')?['id'], 'partner');
      expect(priceListFor({}, lists, 'Reseller')?['id'], 'std', reason: 'an inactive list is never used');
    });
  });

  group('discount approval', () {
    final deal = <String, Object?>{'id': 'd1', 'items': [{'qty': 1, 'price': 100, 'discount': 20, 'tax': '18%'}]};
    Rec ask(String status, num discount, int day) => {'opportunityId': 'd1', 'status': status, 'discount': discount, 'createdAt': DateTime(2026, 12, day)};

    test('within the limit needs nothing', () => expect(discountState(deal, [], 25).$1, DiscountState.none));
    test('above the limit needs approval', () => expect(discountState(deal, [], 10).$1, DiscountState.needsApproval));
    test('the latest request decides', () {
      expect(discountState(deal, [ask('Rejected', 20, 1), ask('Pending', 20, 2)], 10).$1, DiscountState.pending);
      expect(discountState(deal, [ask('Approved', 20, 3), ask('Rejected', 20, 1)], 10).$1, DiscountState.approved);
    });
    test('an approval for a smaller discount does not cover a bigger one', () => expect(discountState(deal, [ask('Approved', 15, 3)], 10).$1, DiscountState.needsApproval));
  });

  test('territory from the city, case and spaces ignored', () {
    final t = <Rec>[
      {'id': 'south', 'cities': 'Hyderabad, Bengaluru', 'active': true},
      {'id': 'gone', 'cities': 'Pune', 'active': false},
    ];
    expect(territoryFor(t, ' bengaluru '), 'south');
    expect(territoryFor(t, 'Pune'), isNull);
    expect(territoryFor(t, null), isNull);
  });

  test('demo deal products add up to the deal amount', () {
    final db = buildMockData();
    final deals = db['opportunities']!.where((o) => itemsOf(o).isNotEmpty).toList();
    expect(deals, isNotEmpty);
    for (final o in deals) {
      expect(totalsOf(itemsOf(o)).net, closeTo(o['amount'] as num, 0.5), reason: '${o['name']}');
    }
    expect(db['approvals']!.where((a) => a['status'] == 'Pending'), hasLength(2));
  });
}
