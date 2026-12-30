import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/breakpoints.dart';
import '../data/modules.dart';
import '../data/rules.dart';
import '../models/module.dart';
import '../riverpod/access.dart';
import '../riverpod/providers.dart';
import '../riverpod/stages.dart';
import '../widgets/toast/toast_service.dart';
import 'common.dart';

/// Create (no `id`) or edit a record. Returns the saved record.
///
/// A new record asks only for its essential fields ([essentialFields] plus anything required); the rest wait under
/// "More details". Status, owner and dates start filled in. [quick] is kept for older callers and means the same.
Future<Rec?> showRecordForm(BuildContext context, String module, {Rec initial = const {}, bool quick = false}) {
  final container = ProviderScope.containerOf(context, listen: false);
  if (!container.read(roleProvider).write) {
    ToastService.warning(context, 'Your role can view but not change records.');
    return Future.value();
  }
  final m = moduleById[module]!;
  final isNew = initial['id'] == null;
  final today = DateUtils.dateOnly(DateTime.now());
  final defaults = <String, Object?>{
    // Leads start unassigned so the assignment rules can pick the owner; the store falls back to the person saving.
    if (isNew && module != 'leads' && m.field('ownerId') != null) 'ownerId': container.read(meProvider),
    if (isNew && module == 'leads') 'status': 'New',
    if (isNew && module == 'opportunities') ...{'stage': 'Prospecting', 'probability': 10, 'closeDate': today.add(const Duration(days: 30))},
    if (isNew && module == 'tasks') ...{'status': 'Not Started', 'priority': 'Normal', 'date': today.add(const Duration(days: 1))},
    if (isNew && module == 'cases') ...{'status': 'New', 'priority': 'Normal'},
    if (isNew && (module == 'meetings' || module == 'calls')) 'status': 'Planned',
  };
  return showDialog<Rec>(context: context, barrierDismissible: false, builder: (_) => _RecordForm(module, {...defaults, ...initial}));
}

class _RecordForm extends ConsumerStatefulWidget {
  const _RecordForm(this.module, this.initial);
  final String module;
  final Rec initial;

  @override
  ConsumerState<_RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends ConsumerState<_RecordForm> {
  final _form = GlobalKey<FormState>();
  late final Rec _values = {...widget.initial};
  final _controllers = <String, TextEditingController>{};
  bool _saving = false;
  late bool _more = !_isNew;

  bool get _isNew => widget.initial['id'] == null;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _controller(FieldDef f) => _controllers.putIfAbsent(f.key, () {
        final c = TextEditingController(text: _values[f.key]?.toString() ?? '');
        // Typing an email fills the company; the phone, email and name feed the live duplicate hint.
        if (const {'email', 'phone', 'name'}.contains(f.key)) c.addListener(() => _typedChanged(f.key));
        return c;
      });

  /// Values this form filled on its own, so they can be replaced as typing goes on but never over the person's own.
  final _auto = <String, Object?>{};

  /// Puts [value] in [key] unless the person already wrote something there themselves.
  void _fill(String key, Object? value) {
    final f = ref.read(moduleProvider(widget.module)).field(key);
    if (f == null || value == null) return;
    final current = _controllers[key]?.text.trim() ?? _values[key];
    final mine = current != null && '$current'.isNotEmpty && current != _auto[key];
    if (mine) return;
    _auto[key] = value;
    _values[key] = value;
    if (_controllers[key] case final c?) c.text = '$value';
  }

  String _lastTyped = '';

  void _typedChanged(String key) {
    if (key == 'email' && _isNew) {
      if (companyFromEmail(_typed('email')) case (final company, final site)) {
        _fill('accountName', company);
        _fill('website', site);
        // A contact joins the company of the same name, when there is one.
        if (widget.module == 'contacts') {
          final match = ref.read(recordsProvider('accounts')).where((a) => companyKey(a['name']) == companyKey(company)).firstOrNull;
          if (match != null) _fill('accountId', match['id']);
        }
      }
    }
    // Rebuild only when something the hint looks at changed.
    final now = '${_typed('email')}|${_typed('phone')}|${_typed('name')}';
    if (now != _lastTyped) setState(() => _lastTyped = now);
  }

  /// True when the person has typed or picked anything that would be lost by closing.
  bool get _dirty {
    for (final e in _controllers.entries) {
      if (e.value.text.trim() != '${widget.initial[e.key] ?? ''}'.trim()) return true;
    }
    return _values.entries.any((e) => !_controllers.containsKey(e.key) && e.value != widget.initial[e.key]);
  }

  /// Closes the form, asking first when that would throw away what was typed.
  Future<void> _close() async {
    if (_dirty) {
      final m = ref.read(moduleProvider(widget.module));
      final discard = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(_isNew ? 'Discard this new ${m.singular.toLowerCase()}?' : 'Discard your changes?'),
          content: const Text('What you typed will be lost.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep editing')),
            ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('Discard')),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    Navigator.pop(context);
  }

  /// Reads a pasted signature, business card or WhatsApp contact into the empty fields.
  Future<void> _paste() async {
    final text = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Paste contact details'),
        content: SizedBox(
          width: 460,
          child: TextField(
            controller: text,
            autofocus: true,
            minLines: 5,
            maxLines: 10,
            decoration: const InputDecoration(hintText: 'Paste an email signature, business card text or a WhatsApp contact. Name, phone, email, company and job title are picked out.'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('Fill the form')),
        ],
      ),
    );
    final found = ok == true ? parseContactBlock(text.text) : const <String, Object?>{};
    text.dispose();
    if (!mounted || ok != true) return;
    final m = ref.read(moduleProvider(widget.module));
    final filled = <String>[];
    for (final e in found.entries) {
      if (m.field(e.key) == null) continue;
      final before = _controllers[e.key]?.text ?? _values[e.key];
      _fill(e.key, e.value);
      if ((_controllers[e.key]?.text ?? _values[e.key]) != before) filled.add(m.field(e.key)!.label.toLowerCase());
    }
    if (widget.module == 'contacts' && found['accountName'] != null) {
      final match = ref.read(recordsProvider('accounts')).where((a) => companyKey(a['name']) == companyKey(found['accountName'])).firstOrNull;
      if (match != null) {
        _fill('accountId', match['id']);
        filled.add('account');
      }
    }
    setState(() {});
    if (filled.isEmpty) return ToastService.warning(context, 'Nothing new found — No name, phone or email was recognised in that text.');
    ToastService.success(context, 'Filled ${filled.join(', ')}. Check them, then save.');
  }

  /// A deal for a company: name it after the company and pick its contact when it has just one.
  void _accountPicked(String? id) {
    if (widget.module != 'opportunities' || !_isNew || id == null) return;
    final account = ref.read(recordsProvider('accounts')).where((a) => a['id'] == id).firstOrNull;
    if (account == null) return;
    _fill('name', '${account['name']} - New deal');
    final contacts = ref.read(recordsProvider('contacts')).where((c) => c['accountId'] == id).toList();
    if (contacts.length == 1) _fill('contactId', contacts.single['id']);
  }

  /// A likely duplicate of what is being typed, shown above the fields while there is still time to open it instead.
  (String, String, String)? _liveTwin() {
    if (!_isNew) return null;
    final probe = {'name': _typed('name'), 'email': _typed('email'), 'phone': _typed('phone')};
    final company = widget.module == 'accounts';
    if (!company && !phoneOrEmailModules.contains(widget.module)) return null;
    for (final module in company ? ['accounts'] : ['leads', 'contacts']) {
      for (final r in ref.read(recordsProvider(module))) {
        final why = sameAs(probe, r, company: company);
        if (why != null) return ('${moduleById[module]!.singular} "${r['name']}" has the same $why', module, r['id'] as String);
      }
    }
    return null;
  }

  /// Text typed so far, for checks that look at two fields at once (phone or email).
  String _typed(String key) => _controllers[key]?.text.trim() ?? '${_values[key] ?? ''}'.trim();

  /// Shown first: the module's essentials, and required fields still to fill. A required field that already has a value
  /// on a new record (a new lead's status) waits under "More details", still checked.
  bool _essential(FieldDef f) =>
      (essentialFields[widget.module] ?? const []).contains(f.key) || (f.required && (!_isNew || widget.initial[f.key] == null));

  /// Fields this record shows. A lost reason only matters on a lost deal.
  bool _applies(FieldDef f) => !(widget.module == 'opportunities' && (f.key == 'probability' || (f.key == 'lostReason' && _values['stage'] != 'Lost')));

  Future<void> _submit(ModuleDef m) async {
    if (!_form.currentState!.validate()) {
      // A problem in a folded field: open "More details" so it can be seen.
      if (!_more) setState(() => _more = true);
      ToastService.error(context, 'Please fix the highlighted fields.');
      return;
    }
    setState(() => _saving = true);
    for (final f in m.fields) {
      final c = _controllers[f.key];
      if (c == null) continue;
      final text = c.text.trim();
      if (text.isEmpty && _values[f.key] == null) continue;
      _values[f.key] = switch (f.type) {
        FieldType.money || FieldType.number || FieldType.percent => num.tryParse(text),
        FieldType.phone => tidyPhone(text),
        _ when f.key == 'name' && phoneOrEmailModules.contains(widget.module) => tidyName(text),
        _ => text,
      };
    }
    final twin = _isNew ? _duplicate() : null;
    if (twin != null) {
      final (label, module, id) = twin;
      final choice = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Possible duplicate'),
          content: Text('$label already exists. Open it instead, or create this one anyway.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Go back')),
            OutlinedButton(onPressed: () => Navigator.pop(c, 'open'), child: const Text('Open existing')),
            ElevatedButton(onPressed: () => Navigator.pop(c, 'create'), child: const Text('Create anyway')),
          ],
        ),
      );
      if (!mounted) return;
      if (choice == 'open') {
        Navigator.pop(context);
        return ref.read(routeProvider.notifier).go('$module/$id');
      }
      if (choice != 'create') return setState(() => _saving = false);
    }
    try {
      final saved = await ref.read(crmStoreProvider.notifier).save(widget.module, _values);
      if (!mounted) return;
      final owner = _isNew && widget.module == 'leads' ? ref.read(recordsProvider('users')).where((u) => u['id'] == saved['ownerId']).firstOrNull : null;
      ToastService.success(context, owner == null ? '${m.singular} ${_isNew ? 'created' : 'updated'}.' : 'Lead created and assigned to ${owner['name']}.');
      Navigator.pop(context, saved);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ToastService.error(context, 'Could not save — Your changes are still here. Check the connection and press Save again.');
    }
  }

  /// The same email or phone number on a lead or contact, or the same company name (ignoring case and "Pvt Ltd"): a
  /// label for the warning, and where the existing record lives.
  (String, String, String)? _duplicate() {
    final company = widget.module == 'accounts';
    if (!company && !phoneOrEmailModules.contains(widget.module)) return null;
    for (final module in company ? ['accounts'] : ['leads', 'contacts']) {
      for (final r in ref.read(recordsProvider(module))) {
        final why = sameAs(_values, r, company: company);
        if (why != null) return ('${moduleById[module]!.singular} "${r['name']}" (same $why)', module, r['id'] as String);
      }
    }
    return null;
  }

  String? _validate(FieldDef f, String? raw) {
    final v = raw?.trim() ?? '';
    if (v.isEmpty) {
      if (f.required) return '${f.label} is required';
      final other = f.key == 'phone' ? 'email' : (f.key == 'email' ? 'phone' : null);
      if (other != null && phoneOrEmailModules.contains(widget.module) && _typed(other).isEmpty) return 'Enter a phone number or an email';
      return null;
    }
    return switch (f.type) {
      FieldType.email when !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v) => 'Enter a valid email',
      FieldType.url when !v.startsWith('http') => 'Start with http:// or https://',
      FieldType.phone when !RegExp(r'^[+\d\s()-]{6,}$').hasMatch(v) => 'Enter a valid phone number',
      FieldType.money || FieldType.number when (num.tryParse(v) ?? -1) < 0 => 'Enter a number of 0 or more',
      FieldType.percent when (num.tryParse(v) ?? -1) < 0 || num.parse(v) > 100 => 'Enter 0 to 100',
      _ => null,
    };
  }

  /// Choices offered by hand. Converted (leads) and Won (deals) are reached through Convert and the sales order.
  List<String> _options(FieldDef f) {
    var options = f.options;
    if (f.key == 'status') options = pickableStatuses(widget.module, options, widget.initial['status']);
    if (widget.module == 'opportunities' && f.key == 'stage' && widget.initial['stage'] != 'Won') options = [for (final o in options) if (o != 'Won') o];
    return options;
  }

  Widget _field(FieldDef f) {
    final label = f.required ? '${f.label} *' : f.label;
    switch (f.type) {
      case FieldType.choice || FieldType.link:
        final items = f.type == FieldType.choice
            ? {for (final o in _options(f)) o: choiceLabel(o)}
            : {for (final r in ref.watch(recordsProvider(f.link!))) r['id'] as String: '${r['name']}'};
        return DropdownButtonFormField<String>(
          // Keyed by value, so a value the form fills in itself (paste, email, company) shows at once.
          key: ValueKey('${f.key}-${_values[f.key]}'),
          initialValue: items.containsKey(_values[f.key]) ? _values[f.key] as String : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [
            if (!f.required) DropdownMenuItem(value: '', child: Text(_isNew && widget.module == 'leads' && f.key == 'ownerId' ? 'Automatic (assignment rules)' : 'None')),
            for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
          ],
          validator: (v) => f.required && (v == null || v.isEmpty) ? '${f.label} is required' : null,
          onChanged: (v) => setState(() {
            _values[f.key] = v == '' ? null : v;
            _auto.remove(f.key);
            if (f.key == 'accountId') _accountPicked(_values[f.key] as String?);
            if (f.key == 'stage') {
              _values['probability'] = ref.read(stagesProvider)[v] ?? 0;
              _controllers['probability']?.text = '${_values['probability']}';
            }
          }),
        );
      case FieldType.toggle:
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(f.label, style: const TextStyle(fontSize: 14)),
          value: _values[f.key] == true,
          onChanged: (v) => setState(() => _values[f.key] = v),
        );
      case FieldType.date || FieldType.dateTime:
        return FormField<DateTime>(
          initialValue: _values[f.key] as DateTime?,
          validator: (v) => f.required && v == null ? '${f.label} is required' : null,
          builder: (state) => InkWell(
            onTap: () async {
              final now = state.value ?? DateTime.now();
              var picked = await showDatePicker(context: context, initialDate: now, firstDate: DateTime(2020), lastDate: DateTime(2035));
              if (picked == null || !mounted) return;
              if (f.type == FieldType.dateTime) {
                final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(now));
                if (time == null) return;
                picked = DateTime(picked.year, picked.month, picked.day, time.hour, time.minute);
              }
              _values[f.key] = picked;
              state.didChange(picked);
            },
            child: InputDecorator(
              decoration: InputDecoration(labelText: label, errorText: state.errorText, suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18)),
              child: Text(display(ref, f, state.value)),
            ),
          ),
        );
      default:
        final long = f.type == FieldType.multiline;
        return TextFormField(
          controller: _controller(f),
          decoration: InputDecoration(labelText: label, alignLabelWithHint: long),
          minLines: long ? 3 : 1,
          maxLines: long ? 8 : 1,
          keyboardType: switch (f.type) {
            FieldType.money || FieldType.number || FieldType.percent => TextInputType.number,
            FieldType.email => TextInputType.emailAddress,
            FieldType.phone => TextInputType.phone,
            _ => null,
          },
          validator: (v) => _validate(f, v),
          // Enter in a one-line field saves, so a quick entry never needs the mouse.
          textInputAction: long ? null : TextInputAction.done,
          onFieldSubmitted: long || _saving ? null : (_) => _submit(ref.read(moduleProvider(widget.module))),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(moduleProvider(widget.module));
    final phone = context.isPhone;
    final fields = m.fields.where(_applies).toList();
    final first = fields.where(_essential).toList();
    final rest = fields.where((f) => !_essential(f)).toList();
    final twin = _liveTwin();
    Widget grid(List<FieldDef> list) => LayoutBuilder(
          builder: (context, c) {
            final half = phone ? c.maxWidth : (c.maxWidth - 16) / 2;
            return Wrap(spacing: 16, runSpacing: 14, children: [
              for (final f in list) SizedBox(width: f.type == FieldType.multiline ? c.maxWidth : half, child: _field(f)),
            ]);
          },
        );
    // Escape and the browser's back gesture go through the same "discard?" check as Cancel.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
        child: Dialog(
      insetPadding: EdgeInsets.all(phone ? 8 : 32),
      backgroundColor: AppColors.card,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 10, 6),
            child: Row(children: [
              Expanded(child: Text('${_isNew ? 'New' : 'Edit'} ${m.singular}', style: Theme.of(context).textTheme.titleMedium)),
              IconButton(tooltip: 'Close', onPressed: _close, icon: const Icon(Icons.close, size: 20)),
            ]),
          ),
          const Divider(height: 1),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _form,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_isNew && phoneOrEmailModules.contains(widget.module))
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: OutlinedButton.icon(onPressed: _paste, icon: const Icon(Icons.content_paste_go_outlined, size: 18), label: const Text('Paste details')),
                      ),
                    ),
                  if (twin case (final label, final module, final id))
                    Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                      decoration: BoxDecoration(color: AppColors.amberBg, borderRadius: BorderRadius.circular(8)),
                      child: Row(children: [
                        const Icon(Icons.content_copy_outlined, size: 18, color: AppColors.amber),
                        const SizedBox(width: 10),
                        Expanded(child: Text('$label. It may already be in the CRM.', style: const TextStyle(fontSize: 13))),
                        TextButton(
                          onPressed: () {
                            Navigator.pop(context);
                            ref.read(routeProvider.notifier).go('$module/$id');
                          },
                          child: const Text('Open it'),
                        ),
                      ]),
                    ),
                  grid(first),
                  if (rest.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(() => _more = !_more),
                        icon: Icon(_more ? Icons.expand_less : Icons.expand_more, size: 18),
                        label: Text(_more ? 'Fewer details' : 'More details (${rest.length})'),
                      ),
                    ),
                    // Folded fields stay built (Offstage) so their values and checks are kept.
                    Offstage(offstage: !_more, child: Padding(padding: const EdgeInsets.only(top: 8), child: grid(rest))),
                  ],
                ]),
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(onPressed: _close, child: const Text('Cancel')),
              const SizedBox(width: 8),
              ElevatedButton(onPressed: _saving ? null : () => _submit(m), child: Text(_saving ? 'Saving…' : 'Save ${m.singular}')),
            ]),
          ),
        ]),
      ),
    )));
  }
}
