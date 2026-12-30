import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../data/rules.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../widgets/toast/toast_service.dart';
import 'common.dart';

/// Lead conversion on one screen: it shows what will be created (or linked) and does it with one button.
Future<void> showConvertWizard(BuildContext context, Rec lead) =>
    showDialog<void>(context: context, barrierDismissible: false, builder: (_) => _Convert(lead));

class _Convert extends ConsumerStatefulWidget {
  const _Convert(this.lead);
  final Rec lead;

  @override
  ConsumerState<_Convert> createState() => _ConvertState();
}

class _ConvertState extends ConsumerState<_Convert> {
  late String _account = '${widget.lead['accountName'] ?? widget.lead['name']}';
  late String _contact = '${widget.lead['name']}';
  late String _deal = '$_account - New deal';
  late String _amount = '${widget.lead['amount'] ?? 0}';
  bool _withDeal = true;
  bool _busy = false;

  /// '' = create a new company; null = not chosen yet (an existing company with the same name is picked for you).
  String? _choice;

  Rec? _match(List<Rec> accounts) {
    final key = companyKey(_account);
    return key.isEmpty ? null : accounts.where((a) => companyKey(a['name']) == key).firstOrNull;
  }

  Future<void> _finish(String? existing) async {
    setState(() => _busy = true);
    final store = ref.read(crmStoreProvider.notifier);
    final lead = widget.lead;
    final shared = {'ownerId': lead['ownerId'] ?? ref.read(meProvider), 'email': lead['email'], 'phone': lead['phone']};
    try {
      final accountId = existing ?? (await store.save('accounts', {...shared, 'name': _account.trim(), 'type': 'Customer', 'industry': lead['industry']}))['id'];
      final contact = await store.save('contacts', {...shared, 'name': _contact.trim(), 'title': lead['title'], 'accountId': accountId});
      Rec? opp;
      if (_withDeal) {
        opp = await store.save('opportunities', {
          'name': _deal.trim(), 'accountId': accountId, 'contactId': contact['id'], 'stage': 'Prospecting', 'probability': 10, 'amount': num.tryParse(_amount) ?? 0,
          'closeDate': DateTime.now().add(const Duration(days: 45)), 'source': lead['source'], 'ownerId': shared['ownerId'], 'leadId': lead['id'],
        });
      }
      await store.save('leads', {...lead, 'status': 'Converted', 'convertedAccountId': accountId, 'convertedDealId': opp?['id']});
      if (!mounted) return;
      ToastService.success(context, 'Lead converted.');
      final router = ref.read(routeProvider.notifier);
      Navigator.pop(context);
      router.go(opp != null ? 'opportunities/${opp['id']}' : 'accounts/$accountId');
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ToastService.error(context, 'Could not convert the lead — Nothing was changed. Try again in a moment.');
    }
  }

  Widget _text(String label, String value, ValueChanged<String> onChanged) =>
      TextFormField(key: ValueKey(label), initialValue: value, decoration: InputDecoration(labelText: label), onChanged: (v) => setState(() => onChanged(v)));

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(recordsProvider('accounts'));
    final match = _match(accounts);
    // The existing company is used unless the person picks "new" or another one.
    final existing = _choice == null ? (match?['id'] as String?) : (_choice!.isEmpty ? null : _choice);
    final existingName = existing == null ? null : titleOf(ref, 'accounts', existing);
    final valid = (existing != null || _account.trim().isNotEmpty) && _contact.trim().isNotEmpty && (!_withDeal || (_deal.trim().isNotEmpty && num.tryParse(_amount) != null));
    final summary = [
      existing != null ? 'Links to the existing company $existingName' : 'Creates the company ${_account.trim()}',
      'Creates the contact ${_contact.trim()}',
      if (_withDeal) 'Creates the deal ${_deal.trim()} for ${money(num.tryParse(_amount) ?? 0)}',
    ];
    return AlertDialog(
      title: Text('Convert ${widget.lead['name']}'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DropdownButtonFormField<String>(
            // Re-created when the matched company changes, so it shows the current choice.
            key: ValueKey('company-${existing ?? ''}'),
            initialValue: existing ?? '',
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Company'),
            items: [const DropdownMenuItem(value: '', child: Text('Create a new company')), for (final a in accounts) DropdownMenuItem(value: a['id'] as String, child: Text('${a['name']}'))],
            onChanged: (v) => setState(() => _choice = v ?? ''),
          ),
          if (existing == null) ...[const SizedBox(height: 12), _text('New company name *', _account, (v) => _account = v)],
          if (match != null && existing == null)
            TextButton(onPressed: () => setState(() => _choice = match['id'] as String), child: Text('"${match['name']}" already exists. Use it instead.', style: const TextStyle(color: AppColors.amber))),
          const SizedBox(height: 12),
          _text('Contact name *', _contact, (v) => _contact = v),
          const SizedBox(height: 4),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Also create a deal'), value: _withDeal, onChanged: (v) => setState(() => _withDeal = v)),
          if (_withDeal) ...[_text('Deal name *', _deal, (v) => _deal = v), const SizedBox(height: 12), _text('Amount *', _amount, (v) => _amount = v)],
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.blue50, borderRadius: BorderRadius.circular(10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Convert will', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              for (final s in summary) Padding(padding: const EdgeInsets.only(top: 2), child: Text('• $s', style: const TextStyle(fontSize: 13))),
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(onPressed: !valid || _busy ? null : () => _finish(existing), child: Text(_busy ? 'Converting…' : 'Convert lead')),
      ],
    );
  }
}
