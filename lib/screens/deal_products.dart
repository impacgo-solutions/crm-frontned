import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../core/theme/app_colors.dart';
import '../data/catalog.dart';
import '../models/module.dart';
import '../riverpod/access.dart';
import '../riverpod/providers.dart';
import '../widgets/section_card.dart';
import '../widgets/toast/toast_service.dart';
import 'admin.dart';
import 'common.dart';

/// The discount (%) above which a manager must approve before a quotation goes out (General Settings).
final approvalLimitProvider = Provider<num>((ref) => num.tryParse('${ref.watch(settingsProvider)['Discount needing approval (%)']}'.trim()) ?? 10);

/// The products on one deal: price list, lines, totals, discount approval and the quotation preview.
class DealProductsCard extends ConsumerWidget {
  const DealProductsCard({super.key, required this.deal});
  final Rec deal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = itemsOf(deal);
    final t = totalsOf(items);
    final role = ref.watch(roleProvider);
    final lists = ref.watch(recordsProvider('priceLists'));
    final account = ref.watch(recordsProvider('accounts')).where((a) => a['id'] == deal['accountId']).firstOrNull;
    final list = priceListFor(deal, lists, account?['type'] as String?);
    final limit = ref.watch(approvalLimitProvider);
    final (state, request) = discountState(deal, ref.watch(recordsProvider('approvals')), limit);
    final editable = role.write && isOpen(deal);
    final narrow = MediaQuery.sizeOf(context).width < 700;

    Widget amount(String label, num v, {bool bold = false, Color? color}) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            Text(label, style: TextStyle(fontSize: 13, color: bold ? AppColors.text : AppColors.textSoft, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
            const SizedBox(width: 16),
            SizedBox(
              width: 120,
              child: Text(money(v), textAlign: TextAlign.right, style: TextStyle(fontSize: bold ? 15 : 13, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: color)),
            ),
          ]),
        );

    Widget lineRow(int i, Rec l) {
      final disc = (l['discount'] as num?) ?? 0;
      final details = '${fmtQty(l['qty'])} × ${money((l['price'] as num?) ?? 0)}${disc > 0 ? ' · −${fmtQty(disc)}%' : ''} · GST ${l['tax']}';
      final actions = editable
          ? Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: 'Edit ${l['name']}', visualDensity: VisualDensity.compact, iconSize: 18, onPressed: () => editLine(context, ref, deal, i), icon: const Icon(Icons.edit_outlined)),
              IconButton(tooltip: 'Remove ${l['name']}', visualDensity: VisualDensity.compact, iconSize: 18, onPressed: () => _removeLine(context, ref, deal, i), icon: const Icon(Icons.delete_outline)),
            ])
          : const SizedBox.shrink();
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${l['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(details, style: TextStyle(fontSize: 12.5, color: disc > limit ? AppColors.amber : AppColors.textSoft)),
            ]),
          ),
          if (!narrow) const SizedBox(width: 12),
          Text(money(lineNet(l)), style: const TextStyle(fontWeight: FontWeight.w700)),
          actions,
        ]),
      );
    }

    return SectionCard(
      title: 'Products and Quotation',
      hint: items.isEmpty ? null : '${items.length} ${items.length == 1 ? 'product' : 'products'} · ${list?['name'] ?? 'List prices'}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 230,
            child: DropdownButtonFormField<String>(
              key: ValueKey('pl-${list?['id']}'),
              initialValue: list?['id'] as String?,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Price list', isDense: true),
              items: [
                for (final p in lists.where((p) => p['active'] != false))
                  DropdownMenuItem(value: p['id'] as String, child: Text('${p['name']}${(p['adjustment'] as num? ?? 0) == 0 ? '' : ' (${p['adjustment']}%)'}', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: !editable ? null : (v) => _changePriceList(context, ref, deal, lists.firstWhere((p) => p['id'] == v)),
            ),
          ),
          if (editable) ElevatedButton.icon(onPressed: () => editLine(context, ref, deal, null), icon: const Icon(Icons.add, size: 18), label: const Text('Add product')),
          if (items.isNotEmpty) OutlinedButton.icon(onPressed: () => showQuotePreview(context, ref, deal), icon: const Icon(Icons.description_outlined, size: 16), label: const Text('Preview quotation')),
        ]),
        const SizedBox(height: 8),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text('No products yet. Add what the customer is buying: the deal amount, the quotation and the GST follow the products.',
                style: TextStyle(color: AppColors.textFaint)),
          )
        else ...[
          for (final (i, l) in items.indexed) lineRow(i, l),
          const SizedBox(height: 8),
          if (t.discount > 0) ...[amount('Before discount', t.gross), amount('Discount', -t.discount, color: AppColors.green)],
          amount('Deal amount (before GST)', t.net, bold: true),
          amount('GST', t.tax),
          amount('Total with GST', t.total),
        ],
        if (state != DiscountState.none) ...[const SizedBox(height: 12), _ApprovalBanner(deal: deal, state: state, request: request, limit: limit)],
      ]),
    );
  }

  static bool isOpen(Rec deal) => deal['stage'] != 'Won' && deal['stage'] != 'Lost';
}

String fmtQty(Object? v) {
  final n = (v as num?) ?? 0;
  return n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(2);
}

/// Saves new lines on [deal]; the deal amount follows them (after discount, before GST).
Future<void> _saveLines(BuildContext context, WidgetRef ref, Rec deal, List<Rec> items, String done, {Map<String, Object?> extra = const {}}) async {
  final net = totalsOf(items).net.round();
  final before = deal;
  await ref.read(crmStoreProvider.notifier).save('opportunities', {...deal, ...extra, 'items': items, if (items.isNotEmpty) 'amount': net});
  if (!context.mounted) return;
  ToastService.undoable(context, items.isEmpty ? done : '$done Deal amount is now ${money(net)}.', () => ref.read(crmStoreProvider.notifier).restore('opportunities', [before]));
}

Future<void> _removeLine(BuildContext context, WidgetRef ref, Rec deal, int i) async {
  final items = itemsOf(deal)..removeAt(i);
  await _saveLines(context, ref, deal, items, 'Product removed.');
}

Future<void> _changePriceList(BuildContext context, WidgetRef ref, Rec deal, Rec list) async {
  final products = {for (final p in ref.read(recordsProvider('products'))) p['id']: p};
  final items = [
    for (final l in itemsOf(deal)) products[l['productId']] == null ? l : {...l, 'price': priceOn(products[l['productId']]!, list)},
  ];
  await _saveLines(context, ref, deal, items, 'Prices now from the ${list['name']}.', extra: {'priceListId': list['id']});
}

/// Adds a product line ([index] null) or edits line [index].
Future<void> editLine(BuildContext context, WidgetRef ref, Rec deal, int? index) async {
  final products = ref.read(recordsProvider('products')).where((p) => p['active'] != false || itemsOf(deal).any((l) => l['productId'] == p['id'])).toList();
  final account = ref.read(recordsProvider('accounts')).where((a) => a['id'] == deal['accountId']).firstOrNull;
  final list = priceListFor(deal, ref.read(recordsProvider('priceLists')), account?['type'] as String?);
  final limit = ref.read(approvalLimitProvider);
  final old = index == null ? null : itemsOf(deal)[index];
  final line = await showDialog<Rec>(context: context, builder: (_) => _LineDialog(products: products, priceList: list, line: old, limit: limit));
  if (line == null || !context.mounted) return;
  final items = itemsOf(deal);
  index == null ? items.add(line) : items[index] = line;
  await _saveLines(context, ref, deal, items, index == null ? '${line['name']} added.' : '${line['name']} updated.');
}

class _LineDialog extends StatefulWidget {
  const _LineDialog({required this.products, required this.priceList, required this.line, required this.limit});
  final List<Rec> products;
  final Rec? priceList;
  final Rec? line;
  final num limit;

  @override
  State<_LineDialog> createState() => _LineDialogState();
}

class _LineDialogState extends State<_LineDialog> {
  late String? _product = widget.line?['productId'] as String?;
  late final _qty = TextEditingController(text: fmtQty(widget.line?['qty'] ?? 1));
  late final _price = TextEditingController(text: widget.line == null ? '' : fmtQty(widget.line!['price']));
  late final _discount = TextEditingController(text: fmtQty(widget.line?['discount'] ?? 0));

  Rec? get _p => widget.products.where((p) => p['id'] == _product).firstOrNull;
  num get _q => num.tryParse(_qty.text.trim()) ?? 0;
  num get _pr => num.tryParse(_price.text.trim()) ?? 0;
  num get _d => num.tryParse(_discount.text.trim()) ?? 0;
  bool get _valid => _p != null && _q > 0 && _pr >= 0 && _d >= 0 && _d <= 100;

  @override
  void dispose() {
    _qty.dispose();
    _price.dispose();
    _discount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final line = {'qty': _q, 'price': _pr, 'discount': _d, 'tax': p?['tax']};
    final listPrice = p == null ? null : priceOn(p, widget.priceList);
    InputDecoration dec(String label, {String? helper, String? suffix}) => InputDecoration(labelText: label, helperText: helper, suffixText: suffix, isDense: true);
    final numbers = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
    return AlertDialog(
      title: Text(widget.line == null ? 'Add product' : 'Edit product'),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DropdownButtonFormField<String>(
            initialValue: _product,
            isExpanded: true,
            decoration: dec('Product *'),
            items: [
              for (final p in widget.products)
                DropdownMenuItem(value: p['id'] as String, child: Text('${p['name']} · ${money(priceOn(p, widget.priceList))} / ${'${p['unit'] ?? 'Each'}'.toLowerCase()}', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() {
              _product = v;
              final np = _p;
              if (np != null) _price.text = fmtQty(priceOn(np, widget.priceList));
            }),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: TextField(controller: _qty, inputFormatters: numbers, decoration: dec('Quantity *', helper: p == null ? null : '${p['unit'] ?? 'Each'}'), onChanged: (_) => setState(() {}))),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _price,
                inputFormatters: numbers,
                decoration: dec('Unit price (₹) *', helper: listPrice == null ? null : 'Price list: ${money(listPrice)}'),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _discount,
                inputFormatters: numbers,
                decoration: dec('Discount', suffix: '%', helper: _d > widget.limit ? 'Needs approval' : 'Up to ${fmtQty(widget.limit)}% is fine'),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          if (p != null)
            Text('Line amount ${money(lineNet(line))} + GST ${p['tax']} ${money(lineTax(line))}', style: const TextStyle(fontWeight: FontWeight.w600)),
          if (_d > widget.limit)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Discounts above ${fmtQty(widget.limit)}% need a manager\'s approval before the quotation goes out.', style: const TextStyle(fontSize: 12.5, color: AppColors.amber)),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: !_valid ? null : () => Navigator.pop(context, {'productId': p!['id'], 'name': p['name'], 'qty': _q, 'price': _pr, 'discount': _d, 'tax': p['tax']}),
          child: Text(widget.line == null ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}

/// The approval state of a deal's discount, with what to do about it.
class _ApprovalBanner extends ConsumerWidget {
  const _ApprovalBanner({required this.deal, required this.state, required this.request, required this.limit});
  final Rec deal;
  final DiscountState state;
  final Rec? request;
  final num limit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = fmtQty(maxDiscount(itemsOf(deal)));
    final role = ref.watch(roleProvider);
    final who = request == null ? '' : titleOf(ref, 'users', state == DiscountState.pending ? request!['approverId'] : request!['approverId']);
    final (color, icon, text) = switch (state) {
      DiscountState.needsApproval => (AppColors.amber, Icons.info_outline, 'A $top% discount is above the ${fmtQty(limit)}% limit. A manager must approve it before the quotation goes out.'),
      DiscountState.pending => (AppColors.amber, Icons.hourglass_top, 'Waiting for $who to approve the $top% discount (asked ${dateFmt.format(request!['createdAt'] as DateTime)}).'),
      DiscountState.approved => (AppColors.green, Icons.verified_outlined, '$top% discount approved by $who${request!['comment'] == null ? '' : ': "${request!['comment']}"'}'),
      DiscountState.rejected => (AppColors.red, Icons.block, 'The $top% discount was turned down by $who${request!['comment'] == null ? '' : ': "${request!['comment']}"'}. Lower it, or ask again with a reason.'),
      DiscountState.none => (AppColors.green, Icons.check, ''),
    };
    final canAsk = role.write && (state == DiscountState.needsApproval || state == DiscountState.rejected);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.08), border: Border.all(color: color.withValues(alpha: 0.35)), borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        if (canAsk) ...[
          const SizedBox(width: 8),
          TextButton(onPressed: () => requestApproval(context, ref, deal), child: Text(role.delete ? 'Approve it myself' : 'Ask for approval')),
        ],
        if (state == DiscountState.pending && role.delete) ...[
          const SizedBox(width: 8),
          TextButton(onPressed: () => ref.read(routeProvider.notifier).go('approvals'), child: const Text('Review')),
        ],
      ]),
    );
  }
}

/// Asks a manager to approve the deal's biggest discount. A manager's own request is approved straight away.
/// Returns the request, or null when cancelled.
Future<Rec?> requestApproval(BuildContext context, WidgetRef ref, Rec deal) async {
  final role = ref.read(roleProvider);
  final top = maxDiscount(itemsOf(deal));
  final reason = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text(role.delete ? 'Approve the ${fmtQty(top)}% discount' : 'Ask for approval'),
        content: SizedBox(
          width: 440,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${deal['name']}: ${fmtQty(top)}% discount, ${money(totalsOf(itemsOf(deal)).net)} after discount.', style: TextStyle(color: AppColors.textSoft)),
            const SizedBox(height: 14),
            TextField(
              controller: reason,
              autofocus: true,
              maxLines: 3,
              decoration: InputDecoration(labelText: role.delete ? 'Why (kept with the deal)' : 'Why is this discount needed? *', hintText: 'For example: competitor quoted lower; three-year commitment'),
              onChanged: (_) => setState(() {}),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: !role.delete && reason.text.trim().isEmpty ? null : () => Navigator.pop(c, true), child: Text(role.delete ? 'Approve' : 'Send request')),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return null;
  final store = ref.read(crmStoreProvider.notifier);
  final me = ref.read(meProvider);
  final approver = role.delete ? me : (ref.read(recordsProvider('users')).where((u) => u['type'] == 'Admin').firstOrNull?['id'] ?? me);
  final now = DateTime.now();
  final text = reason.text.trim();
  // A manager approving on the deal answers the salesperson's waiting request rather than adding another.
  final waiting = ref.read(recordsProvider('approvals')).where((a) => a['opportunityId'] == deal['id'] && a['status'] == 'Pending').firstOrNull;
  if (role.delete && waiting != null) {
    final saved = await store.save('approvals', {...waiting, 'status': 'Approved', 'decidedAt': now, 'approverId': me, 'discount': top, 'comment': text.isEmpty ? 'Approved on the deal.' : text});
    store.addNote(deal['id'], 'Approved the ${fmtQty(top)}% discount asked by ${titleOf(ref, 'users', waiting['requestedBy'])}.');
    if (context.mounted) ToastService.success(context, 'Discount approved. The quotation can go out.');
    return saved;
  }
  final saved = await store.save('approvals', {
    'name': '${fmtQty(top)}% discount on ${deal['name']}', 'opportunityId': deal['id'], 'discount': top, 'amount': totalsOf(itemsOf(deal)).net.round(),
    'requestedBy': me, 'approverId': approver, 'status': role.delete ? 'Approved' : 'Pending', 'reason': text.isEmpty ? null : text,
    if (role.delete) 'decidedAt': now, if (role.delete) 'comment': 'Approved by a manager on the deal.',
  });
  store.addNote(deal['id'], role.delete ? 'Approved a ${fmtQty(top)}% discount.' : 'Asked ${titleOf(ref, 'users', approver)} to approve a ${fmtQty(top)}% discount.');
  if (!role.delete) await store.save('notifications', {'name': 'Approval needed: ${saved['name']}', 'path': 'approvals', 'date': now, 'read': false});
  if (context.mounted) ToastService.success(context, role.delete ? 'Discount approved. The quotation can go out.' : 'Request sent to ${titleOf(ref, 'users', approver)}.');
  return saved;
}

/// A printable quotation: company, customer, lines with GST, totals and terms.
Future<void> showQuotePreview(BuildContext context, WidgetRef ref, Rec deal) {
  final items = itemsOf(deal);
  final t = totalsOf(items);
  final company = '${ref.read(settingsProvider)['Company name'] ?? 'Impacgo'}';
  final customer = deal['accountId'] == null ? '' : titleOf(ref, 'accounts', deal['accountId']);
  final contact = deal['contactId'] == null ? '' : titleOf(ref, 'contacts', deal['contactId']);
  final quote = (ref.read(erpProvider)['quotations'] ?? const []).where((q) => q['opportunityId'] == deal['id']).firstOrNull;
  final number = '${quote?['id'] ?? 'Draft'}';
  final today = DateTime.now();
  final valid = today.add(const Duration(days: 30));
  final products = {for (final p in ref.read(recordsProvider('products'))) p['id']: p};
  final rows = [
    for (final (i, l) in items.indexed)
      ['${i + 1}', '${l['name']}', '${products[l['productId']]?['hsn'] ?? ''}', fmtQty(l['qty']), money((l['price'] as num?) ?? 0), '${fmtQty(l['discount'] ?? 0)}%', '${l['tax']}', money(lineNet(l))],
  ];
  const headers = ['#', 'Product', 'HSN/SAC', 'Qty', 'Unit price', 'Discount', 'GST', 'Amount'];
  final totals = [
    if (t.discount > 0) ('Before discount', money(t.gross)),
    if (t.discount > 0) ('Discount', '−${money(t.discount)}'),
    ('Taxable value', money(t.net)),
    ('GST', money(t.tax)),
    ('Total', money(t.total)),
  ];
  const terms = 'Prices in Indian rupees. Valid for 30 days. Payment: 50% with the order, the rest on delivery.';
  const ink = TextStyle(color: Colors.black87, fontSize: 12.5);
  return showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Quotation preview'),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.all(28),
            child: DefaultTextStyle.merge(
              style: ink,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Text(company.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.5, fontSize: 15))),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    const Text('QUOTATION', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                    Text('No. $number'),
                    Text('Date ${dateFmt.format(today)}'),
                    Text('Valid until ${dateFmt.format(valid)}'),
                  ]),
                ]),
                const SizedBox(height: 18),
                const Text('Bill to', style: TextStyle(color: Colors.black54)),
                Text(customer, style: const TextStyle(fontWeight: FontWeight.w700)),
                if (contact.isNotEmpty) Text('Attn: $contact'),
                Text('For: ${deal['name']}'),
                const SizedBox(height: 16),
                Table(
                  columnWidths: const {
                    0: FixedColumnWidth(26), 1: FlexColumnWidth(), 2: FixedColumnWidth(72), 3: FixedColumnWidth(44), 4: FixedColumnWidth(104),
                    5: FixedColumnWidth(68), 6: FixedColumnWidth(44), 7: FixedColumnWidth(110),
                  },
                  border: const TableBorder(horizontalInside: BorderSide(color: Colors.black12), top: BorderSide(color: Colors.black26), bottom: BorderSide(color: Colors.black26)),
                  children: [
                    TableRow(children: [for (final h in headers) Padding(padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4), child: Text(h, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11.5)))]),
                    for (final r in rows)
                      TableRow(children: [for (final (i, v) in r.indexed) Padding(padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4), child: Text(v, textAlign: i >= 3 ? TextAlign.right : TextAlign.left))]),
                  ],
                ),
                const SizedBox(height: 10),
                for (final (label, value) in totals)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      Text(label, style: TextStyle(color: label == 'Total' ? Colors.black : Colors.black54, fontWeight: label == 'Total' ? FontWeight.w700 : FontWeight.w400)),
                      SizedBox(width: 130, child: Text(value, textAlign: TextAlign.right, style: TextStyle(fontWeight: label == 'Total' ? FontWeight.w800 : FontWeight.w500))),
                    ]),
                  ),
                const SizedBox(height: 18),
                const Text(terms, style: TextStyle(color: Colors.black54, fontSize: 11.5)),
              ]),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close')),
        ElevatedButton.icon(
          onPressed: () => _printQuote(company, number, today, valid, customer, contact, '${deal['name']}', headers, rows, totals, terms),
          icon: const Icon(Icons.print_outlined, size: 18),
          label: const Text('Print or save as PDF'),
        ),
      ],
    ),
  );
}

void _printQuote(String company, String number, DateTime date, DateTime valid, String customer, String contact, String deal, List<String> headers,
    List<List<String>> rows, List<(String, String)> totals, String terms) {
  const esc = HtmlEscape();
  String e(String s) => esc.convert(s);
  final head = headers.map((h) => '<th>${e(h)}</th>').join();
  final body = rows.map((r) => '<tr>${[for (final (i, v) in r.indexed) '<td${i >= 3 ? ' class=n' : ''}>${e(v)}</td>'].join()}</tr>').join();
  final sums = totals.map((t) => '<tr><td>${e(t.$1)}</td><td class=n>${e(t.$2)}</td></tr>').join();
  final frame = web.HTMLIFrameElement()..style.display = 'none';
  frame.onload = ((web.Event _) {
    frame.contentWindow!.print();
  }).toJS;
  frame.srcdoc = '<!doctype html><meta charset="utf-8"><title>Quotation ${e(number)}</title>'
          '<style>body{font-family:sans-serif;margin:36px;font-size:13px;color:#222}table{border-collapse:collapse;width:100%}'
          'th,td{padding:6px 4px;border-bottom:1px solid #ddd;text-align:left}.n{text-align:right}.sum{width:300px;margin-left:auto;margin-top:10px}'
          '.sum td{border:none}.top{display:flex;justify-content:space-between}</style>'
          '<div class=top><b style="letter-spacing:2px">${e(company.toUpperCase())}</b><div style="text-align:right"><b style="font-size:18px">QUOTATION</b><br>'
          'No. ${e(number)}<br>Date ${e(dateFmt.format(date))}<br>Valid until ${e(dateFmt.format(valid))}</div></div>'
          '<p><span style="color:#777">Bill to</span><br><b>${e(customer)}</b>${contact.isEmpty ? '' : '<br>Attn: ${e(contact)}'}<br>For: ${e(deal)}</p>'
          '<table><tr>$head</tr>$body</table><table class=sum>$sums</table><p style="color:#777;font-size:11px">${e(terms)}</p>'
      .toJS;
  web.document.getElementById('crm-print')?.remove();
  web.document.body!.appendChild(frame..id = 'crm-print');
}
