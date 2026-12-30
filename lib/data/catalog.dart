import '../models/module.dart';

// Products on a deal, price lists, discount approvals and territories: the rules, kept apart from the screens.

/// The product lines of a deal: product, quantity, unit price, discount % and GST.
List<Rec> itemsOf(Rec deal) => [for (final l in (deal['items'] as List?) ?? const []) Map<String, Object?>.from(l as Map)];

/// "18%" (or 18) as a number.
num taxRate(Object? t) => t is num ? t : num.tryParse('$t'.replaceAll('%', '').trim()) ?? 0;

num lineGross(Rec l) => ((l['qty'] as num?) ?? 0) * ((l['price'] as num?) ?? 0);
num lineNet(Rec l) => lineGross(l) * (1 - ((l['discount'] as num?) ?? 0) / 100);
num lineTax(Rec l) => lineNet(l) * taxRate(l['tax']) / 100;

/// Totals of a set of lines: before discount, the discount, after discount (the deal amount), GST and the grand total.
({num gross, num discount, num net, num tax, num total}) totalsOf(List<Rec> items) {
  num gross = 0, net = 0, tax = 0;
  for (final l in items) {
    gross += lineGross(l);
    net += lineNet(l);
    tax += lineTax(l);
  }
  return (gross: gross, discount: gross - net, net: net, tax: tax, total: net + tax);
}

/// The biggest discount on any line, in %.
num maxDiscount(List<Rec> items) => items.fold<num>(0, (a, l) => ((l['discount'] as num?) ?? 0) > a ? (l['discount'] as num) : a);

/// A product's price on a price list: the list price changed by the list's adjustment, to the rupee.
num priceOn(Rec product, Rec? priceList) => (((product['price'] as num?) ?? 0) * (1 + ((priceList?['adjustment'] as num?) ?? 0) / 100)).round();

/// The price list a deal uses: its own pick, else the active list for its company's type, else the first active list
/// for everyone.
Rec? priceListFor(Rec deal, List<Rec> lists, String? companyType) {
  final active = lists.where((l) => l['active'] != false).toList();
  return active.where((l) => l['id'] == deal['priceListId']).firstOrNull ??
      active.where((l) => companyType != null && l['appliesTo'] == companyType).firstOrNull ??
      active.where((l) => l['appliesTo'] == 'All' || l['appliesTo'] == null).firstOrNull;
}

enum DiscountState {
  /// Every discount is within the limit.
  none,

  /// Above the limit and nobody has asked yet (or the discount went up after a decision).
  needsApproval,
  pending,
  approved,
  rejected,
}

/// Whether a deal's discount may go on a quotation, and the approval request that decides it.
(DiscountState, Rec?) discountState(Rec deal, List<Rec> approvals, num limit) {
  final top = maxDiscount(itemsOf(deal));
  if (top <= limit) return (DiscountState.none, null);
  final mine = approvals.where((a) => a['opportunityId'] == deal['id']).toList()
    ..sort((a, b) => (b['createdAt'] as DateTime? ?? DateTime(2000)).compareTo(a['createdAt'] as DateTime? ?? DateTime(2000)));
  final latest = mine.firstOrNull;
  if (latest == null) return (DiscountState.needsApproval, null);
  final covers = ((latest['discount'] as num?) ?? 0) >= top;
  return switch (latest['status']) {
    'Pending' => (DiscountState.pending, latest),
    'Approved' when covers => (DiscountState.approved, latest),
    'Rejected' when covers => (DiscountState.rejected, latest),
    _ => (DiscountState.needsApproval, latest),
  };
}

/// The territory whose city list names [city] (case and spaces ignored), or null.
String? territoryFor(List<Rec> territories, Object? city) {
  final c = '${city ?? ''}'.trim().toLowerCase();
  if (c.isEmpty) return null;
  return territories
      .where((t) => t['active'] != false && '${t['cities'] ?? ''}'.split(',').map((x) => x.trim().toLowerCase()).contains(c))
      .firstOrNull?['id'] as String?;
}

/// Fields that identify a person, emptied when their data is erased (Digital Personal Data Protection Act).
const personalFields = ['email', 'phone', 'street', 'city', 'title', 'website', 'description', 'salutation', 'consentDate', 'consentSource'];
const erasedName = 'Erased person';
