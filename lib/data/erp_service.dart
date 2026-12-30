import '../models/module.dart';

/// Records owned by other ERP modules. CRM only reads them, or asks the owner
/// to create one. Keys: quotations, salesOrders (Chain); invoices, receipts
/// (Finance); projects (Projects); purchases (Retail); workOrders (Make).
abstract class ErpService {
  Map<String, List<Rec>> load(Map<String, List<Rec>> crm);
  Future<Rec> createQuotation(Rec opportunity);
  Future<Rec> createSalesOrder(Rec quotation);
  Future<Rec> createInvoice(Rec order);
  Future<Rec> recordReceipt(Rec invoice);
}

class MockErpService implements ErpService {
  int _n = 500;
  Future<void> get _wait => Future<void>.delayed(const Duration(milliseconds: 200));

  Rec _doc(String prefix, Rec from, String status, {num? amount}) => {
        'id': '$prefix-${++_n}', 'accountId': from['accountId'], 'amount': amount ?? from['amount'], 'status': status, 'date': DateTime.now(),
      };

  @override
  Map<String, List<Rec>> load(Map<String, List<Rec>> crm) {
    final out = <String, List<Rec>>{for (final k in ['quotations', 'salesOrders', 'invoices', 'receipts', 'projects', 'purchases', 'workOrders']) k: []};
    final won = crm['opportunities']!.where((o) => o['stage'] == 'Won').toList();
    for (var i = 0; i < won.length; i++) {
      final o = won[i];
      final q = {..._doc('QT', o, 'Accepted'), 'opportunityId': o['id'], 'date': o['closeDate']};
      final so = {..._doc('SO', o, 'Confirmed'), 'quotationId': q['id'], 'opportunityId': o['id'], 'date': o['closeDate']};
      final paid = i % 3 != 0;
      final inv = {..._doc('INV', o, paid ? 'Paid' : 'Unpaid'), 'orderId': so['id'], 'opportunityId': o['id'], 'date': o['closeDate']};
      out['quotations']!.add(q);
      out['salesOrders']!.add(so);
      out['invoices']!.add(inv);
      if (paid) out['receipts']!.add({..._doc('RC', o, 'Received'), 'invoiceId': inv['id'], 'date': o['closeDate']});
      out['projects']!.add({..._doc('PRJ', o, i.isEven ? 'In progress' : 'Completed'), 'name': '${o['name']} delivery', 'opportunityId': o['id']});
      if (i.isEven) out['workOrders']!.add({..._doc('WO', o, i % 4 == 0 ? 'In production' : 'Dispatched'), 'orderId': so['id']});
    }
    for (var i = 0; i < 5; i++) {
      final a = crm['accounts']![i * 2];
      out['purchases']!.add({'id': 'POS-${900 + i}', 'accountId': a['id'], 'amount': 4500 + i * 1800, 'status': 'Paid', 'date': DateTime.now().subtract(Duration(days: 9 * (i + 1)))});
    }
    return out;
  }

  @override
  Future<Rec> createQuotation(Rec o) async {
    await _wait;
    return {..._doc('QT', o, 'Sent'), 'opportunityId': o['id']};
  }

  @override
  Future<Rec> createSalesOrder(Rec q) async {
    await _wait;
    return {..._doc('SO', q, 'Confirmed'), 'quotationId': q['id'], 'opportunityId': q['opportunityId']};
  }

  @override
  Future<Rec> createInvoice(Rec so) async {
    await _wait;
    return {..._doc('INV', so, 'Unpaid'), 'orderId': so['id'], 'opportunityId': so['opportunityId']};
  }

  @override
  Future<Rec> recordReceipt(Rec inv) async {
    await _wait;
    return {..._doc('RC', inv, 'Received'), 'invoiceId': inv['id']};
  }
}
