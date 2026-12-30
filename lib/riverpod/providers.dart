import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../core/theme/app_colors.dart';
import '../data/catalog.dart';
import '../data/crm_service.dart';
import '../data/erp_service.dart';
import '../data/insights.dart';
import '../data/modules.dart';
import '../models/module.dart';
import '../core/suite_theme.dart';
import '../data/playbooks.dart';
import '../data/rules.dart';
import 'access.dart';
import 'stages.dart';

final crmServiceProvider = Provider<CrmService>((ref) => MockCrmService());

class CrmStore extends AsyncNotifier<Map<String, List<Rec>>> {
  CrmService get _service => ref.read(crmServiceProvider);

  @override
  Future<Map<String, List<Rec>>> build() => _service.loadAll();

  List<Rec> _list(String module) => state.value?[module] ?? const [];

  void _put(String module, List<Rec> records) => state = AsyncData({...state.value!, module: records});

  /// Modules whose changes are not worth an audit line (bookkeeping the CRM does by itself).
  static const _unaudited = {'enrollments'};

  static bool _same(Object? a, Object? b) => a == b || ((a == null || a == '') && (b == null || b == ''));

  static String? _linesText(Object? items) {
    final lines = items is List ? items : const [];
    if (lines.isEmpty) return null;
    return [for (final l in lines.cast<Map>()) '${l['qty']} × ${l['name']}${(l['discount'] as num? ?? 0) > 0 ? ' (−${l['discount']}%)' : ''}'].join(', ');
  }

  /// Audit trail: who created, changed, deleted or restored which record, and every field's old and new value.
  void _audit(String module, Rec? before, Rec? after, {String? event}) {
    final m = moduleById[module];
    final rec = after ?? before;
    if (m == null || rec == null || _unaudited.contains(module)) return;
    final now = DateTime.now();
    final rows = <Rec>[];
    void add(String? field, String label, [Object? from, Object? to]) => rows.add({
          'id': 'h-${_list('history').length + rows.length}-${now.microsecondsSinceEpoch}', 'parent': rec['id'], 'module': module,
          'name': '${rec[m.titleKey] ?? ''}', 'field': field, 'label': label, 'from': from, 'to': to, 'date': now, 'by': ref.read(meProvider),
        });
    if (event != null) {
      add(null, event);
    } else if (before == null) {
      add(null, 'Created');
    } else {
      for (final f in m.fields) {
        if (!_same(before[f.key], after![f.key])) add(f.key, f.label, before[f.key], after[f.key]);
      }
      if (_linesText(before['items']) != _linesText(after!['items'])) add('items', 'Products', _linesText(before['items']), _linesText(after['items']));
    }
    if (rows.isNotEmpty) _put('history', [...rows.reversed, ..._list('history')]);
  }

  Future<Rec> save(String module, Rec record) async {
    final isNew = record['id'] == null;
    final before = isNew ? null : _list(module).where((r) => r['id'] == record['id']).firstOrNull;
    var draft = {...record};
    if (isNew && module == 'leads' && draft['ownerId'] == null) {
      final rule = orderedRules(_list('assignmentRules')).where((r) => ruleMatches(r, draft)).firstOrNull;
      if (rule != null) draft['ownerId'] = rule['assigneeId'];
    }
    // A company or lead in a listed city joins that territory.
    if ((module == 'accounts' || module == 'leads') && draft['territoryId'] == null) {
      final t = territoryFor(_list('territories'), draft['city']);
      if (t != null) draft['territoryId'] = t;
    }
    // Nobody picked and no rule matched: the person saving owns it.
    if (isNew && draft['ownerId'] == null && moduleById[module]?.field('ownerId') != null) draft['ownerId'] = ref.read(meProvider);
    // A case keeps its SLA clocks: first reply, resolution, and time spent waiting on the customer.
    if (module == 'cases') {
      draft = stampCase(before, draft, DateTime.now(), businessHours: slaPolicyFor(draft, _list('slaPolicies'))?['businessHours'] == true);
    }
    final stageChanged = module == 'opportunities' && before != null && before['stage'] != draft['stage'];
    if (module == 'opportunities' && (isNew || stageChanged)) draft = {...draft, 'stageSince': DateTime.now(), 'lastTouch': DateTime.now()};
    final saved = await _service.save(module, draft);
    final list = [..._list(module)];
    final i = list.indexWhere((r) => r['id'] == saved['id']);
    i < 0 ? list.insert(0, saved) : list[i] = saved;
    _put(module, list);
    _audit(module, before, saved);
    final trigger = isNew && module == 'leads' ? 'Lead created' : (stageChanged ? 'Deal stage changes' : null);
    for (final w in _list('workflows').where((w) => trigger != null && w['active'] == true && w['trigger'] == trigger).toList()) {
      await save('tasks', {
        'name': '${w['subject']}: ${saved['name']}', 'status': 'Not Started', 'priority': 'Normal',
        'date': DateUtils.dateOnly(DateTime.now()).add(Duration(days: (w['days'] as num).toInt())), 'ownerId': saved['ownerId'], 'accountId': saved['accountId'],
        if (module == 'leads') 'leadId': saved['id'],
        if (module == 'opportunities') 'opportunityId': saved['id'],
      });
    }
    // A sequence marked "start for every new lead" picks the lead up straight away.
    if (isNew && module == 'leads') {
      final auto = _list('sequences').where((s) => s['active'] == true && s['autoStart'] == true && s['module'] == 'leads').firstOrNull;
      if (auto != null) await enroll(auto, 'leads', saved);
    }
    // A sent email is contact too: a New lead it went to becomes Contacted, and the deals of a contact it went to are
    // touched, so nobody has to update either by hand.
    if (isNew && module == 'emails' && saved['folder'] == 'Sent') {
      final to = emailKey(saved['to']);
      if (to.isNotEmpty) {
        for (final l in _list('leads').where((l) => l['status'] == 'New' && emailKey(l['email']) == to).toList()) {
          await save('leads', {...l, 'status': 'Contacted'});
        }
        final contacts = {for (final c in _list('contacts')) if (emailKey(c['email']) == to) c['id']};
        if (contacts.isNotEmpty) {
          _put('opportunities', [for (final o in _list('opportunities')) contacts.contains(o['contactId']) && isOpenDeal(o) ? {...o, 'lastTouch': DateTime.now()} : o]);
        }
      }
    }
    // Replying to a case from the CRM is its first response.
    if (isNew && module == 'emails' && saved['folder'] == 'Sent' && saved['caseId'] != null) {
      final c = _list('cases').where((c) => c['id'] == saved['caseId']).firstOrNull;
      if (c != null && c['respondedAt'] == null) await save('cases', {...c, 'respondedAt': DateTime.now(), if (c['status'] == 'New') 'status': 'Assigned'});
    }
    // An email from someone in a sequence is a reply: the sequence has done its job.
    if (isNew && module == 'emails' && saved['folder'] == 'Inbox') {
      final from = emailKey(saved['from']);
      for (final e in _list('enrollments').where((e) => e['status'] == 'Active').toList()) {
        final rec = _list('${e['module']}').where((r) => r['id'] == e['recordId']).firstOrNull;
        if (rec != null && from.isNotEmpty && emailKey(rec['email']) == from) await stopSequences('${e['recordId']}', 'Replied');
      }
    }
    // Finishing a sequence step puts the next one in My work; a lead or deal that closes leaves its sequence.
    if (module == 'tasks' && saved['enrollmentId'] != null && before?['status'] != 'Completed' && saved['status'] == 'Completed') await _advance(saved);
    if (sequenceStopReason(module, before, saved) case final reason?) await stopSequences('${saved['id']}', reason);
    // A note or activity counts as contact with the account's open deals.
    if (isNew && const ['tasks', 'meetings', 'calls'].contains(module) && saved['accountId'] != null) {
      _put('opportunities', [for (final o in _list('opportunities')) o['accountId'] == saved['accountId'] ? {...o, 'lastTouch': DateTime.now()} : o]);
    }
    return saved;
  }

  /// Starts [sequence] for [record]: its first step becomes a task in My work. Returns null when the record is already in one.
  Future<Rec?> enroll(Rec sequence, String module, Rec record) async {
    if (_list('enrollments').any((e) => e['recordId'] == record['id'] && e['status'] == 'Active') || stepsOf(sequence).isEmpty) return null;
    final now = DateTime.now();
    final e = await save('enrollments', {
      'name': '${record['name']}', 'sequenceId': sequence['id'], 'module': module, 'recordId': record['id'],
      'ownerId': record['ownerId'] ?? ref.read(meProvider), 'status': 'Active', 'step': 0, 'startedAt': now,
    });
    await save('tasks', stepTask(sequence, e, 0, record, now));
    _note(record['id'], 'Started the "${sequence['name']}" sequence (${stepsOf(sequence).length} steps).');
    return e;
  }

  /// After a step is done: the next step's task, or the run is complete.
  Future<void> _advance(Rec task) async {
    final e = _list('enrollments').where((e) => e['id'] == task['enrollmentId']).firstOrNull;
    final seq = _list('sequences').where((s) => s['id'] == e?['sequenceId']).firstOrNull;
    if (e == null || seq == null || e['status'] != 'Active') return;
    final next = ((task['sequenceStep'] as num?) ?? 0).toInt() + 1;
    final record = _list('${e['module']}').where((r) => r['id'] == e['recordId']).firstOrNull;
    if (next >= stepsOf(seq).length || record == null) {
      await save('enrollments', {...e, 'status': 'Completed', 'step': stepsOf(seq).length, 'endedAt': DateTime.now(), 'stopReason': 'All steps done'});
      _note(e['recordId'], 'Finished every step of the "${seq['name']}" sequence.');
      return;
    }
    final moved = await save('enrollments', {...e, 'step': next});
    await save('tasks', stepTask(seq, moved, next, record, DateTime.now()));
  }

  /// Adds a line to a record's activity stream.
  void addNote(Object? parent, String text) => _note(parent, text);

  /// A line in the record's activity stream.
  void _note(Object? parent, String text) =>
      _put('notes', [{'id': 'notes-auto-${_list('notes').length}-${DateTime.now().microsecondsSinceEpoch}', 'parent': parent, 'name': text, 'date': DateTime.now()}, ..._list('notes')]);

  /// Ends every active sequence on [recordId] and cancels its steps still to do.
  Future<void> stopSequences(String recordId, String reason) async {
    for (final e in _list('enrollments').where((e) => e['recordId'] == recordId && e['status'] == 'Active').toList()) {
      await save('enrollments', {...e, 'status': 'Stopped', 'stopReason': reason, 'endedAt': DateTime.now()});
      final name = _list('sequences').where((s) => s['id'] == e['sequenceId']).firstOrNull?['name'] ?? 'follow-up';
      _note(recordId, 'The "$name" sequence stopped: ${reason.toLowerCase()}.');
      for (final t in _list('tasks').where((t) => t['enrollmentId'] == e['id'] && (t['status'] == 'Not Started' || t['status'] == 'Started')).toList()) {
        await save('tasks', {...t, 'status': 'Canceled'});
      }
    }
  }

  /// Deletes [ids] and returns the deleted records, so an Undo can put them back with [restore].
  /// Deleted records also go to the Recycle Bin, where they can be restored later.
  Future<List<Rec>> remove(String module, Set<String> ids) async {
    final gone = _list(module).where((r) => ids.contains(r['id'])).toList();
    await _service.delete(module, ids);
    _put(module, _list(module).where((r) => !ids.contains(r['id'])).toList());
    final now = DateTime.now();
    final title = moduleById[module]?.titleKey ?? 'name';
    _put('recycleBin', [
      for (final r in gone)
        {'id': 'bin-${r['id']}-${now.microsecondsSinceEpoch}', 'module': module, 'recordId': r['id'], 'name': '${r[title] ?? r['id']}', 'record': r, 'deletedAt': now, 'by': ref.read(meProvider)},
      ..._list('recycleBin'),
    ]);
    for (final r in gone) {
      _audit(module, r, null, event: 'Deleted');
    }
    return gone;
  }

  /// Puts a record from the Recycle Bin back where it was.
  Future<void> restoreFromBin(Rec entry) async {
    final module = '${entry['module']}';
    final record = Map<String, Object?>.from(entry['record'] as Map);
    await restore(module, [record]);
    _audit(module, null, record, event: 'Restored');
  }

  /// Deletes Recycle Bin entries for good.
  void purge(Set<Object?> binIds) => _put('recycleBin', _list('recycleBin').where((b) => !binIds.contains(b['id'])).toList());

  /// Erases what identifies a person (Digital Personal Data Protection Act): name, contact details, address and
  /// consent, also in the audit trail and in emails. Deals, cases and activities stay, without the person's details.
  Future<void> erasePersonalData(String module, Rec record) async {
    final id = record['id'];
    final email = emailKey(record['email']);
    final erased = {
      ...record, 'name': erasedName, for (final k in personalFields) k: null,
      'emailOptIn': false, 'whatsappOptIn': false, 'doNotCall': true, 'erasedAt': DateTime.now(),
    };
    final saved = await _service.save(module, erased);
    _put(module, [for (final r in _list(module)) r['id'] == id ? saved : r]);
    _put('history', [
      for (final h in _list('history'))
        h['parent'] == id ? {...h, 'name': erasedName, if (h['field'] == 'name' || personalFields.contains(h['field'])) ...{'from': '(erased)', 'to': '(erased)'}} : h,
    ]);
    if (email.isNotEmpty) {
      _put('emails', [
        for (final e in _list('emails'))
          emailKey(e['to']) == email || emailKey(e['from']) == email
              ? {...e, if (emailKey(e['to']) == email) 'to': '(erased)', if (emailKey(e['from']) == email) 'from': '(erased)'}
              : e,
      ]);
    }
    _audit(module, null, saved, event: 'Personal data erased');
  }

  /// Merges duplicate [otherId] into [keepId]: [keepId] keeps its own values and takes the other's where it has none,
  /// everything linked to the other (activities, deals, contacts, notes, history) moves across, and the other is deleted.
  /// Returns every record as it was before, for Undo with [restoreAll].
  Future<Map<String, List<Rec>>> merge(String module, String keepId, String otherId) async {
    final keep = _list(module).firstWhere((r) => r['id'] == keepId);
    final other = _list(module).firstWhere((r) => r['id'] == otherId);
    final before = <String, List<Rec>>{module: [keep, other]};
    Future<void> put(String mod, Rec was, Rec now) async {
      (before[mod] ??= []).add(was);
      final saved = await _service.save(mod, now);
      _put(mod, [for (final r in _list(mod)) r['id'] == saved['id'] ? saved : r]);
    }
    final merged = await _service.save(module, {...keep, ...mergeFields(keep, other)});
    _put(module, [for (final r in _list(module)) r['id'] == keepId ? merged : r]);
    for (final m in modules) {
      final keys = [for (final f in m.fields) if (f.link == module) f.key];
      if (keys.isEmpty) continue;
      for (final r in _list(m.id).toList()) {
        if (keys.any((k) => r[k] == otherId)) await put(m.id, r, {...r, for (final k in keys) if (r[k] == otherId) k: keepId});
      }
    }
    for (final mod in const ['notes', 'history']) {
      for (final r in _list(mod).toList()) {
        if (r['parent'] == otherId) await put(mod, r, {...r, 'parent': keepId});
      }
    }
    await _service.delete(module, {otherId});
    _put(module, _list(module).where((r) => r['id'] != otherId).toList());
    return before;
  }

  /// Undo for [merge]: every record back as it was, the deleted one included.
  Future<void> restoreAll(Map<String, List<Rec>> before) async {
    for (final e in before.entries) {
      await restore(e.key, e.value);
    }
  }

  /// Puts records back exactly as they were (Undo after a delete or a change), without history or workflow side effects.
  Future<void> restore(String module, List<Rec> records) async {
    final list = [..._list(module)];
    for (final r in records) {
      final saved = await _service.save(module, r);
      final i = list.indexWhere((x) => x['id'] == saved['id']);
      i < 0 ? list.insert(0, saved) : list[i] = saved;
    }
    _put(module, list);
    // Back from an Undo: no longer in the Recycle Bin.
    final ids = {for (final r in records) r['id']};
    if (_list('recycleBin').any((b) => b['module'] == module && ids.contains(b['recordId']))) {
      _put('recycleBin', _list('recycleBin').where((b) => !(b['module'] == module && ids.contains(b['recordId']))).toList());
    }
  }
}

final crmStoreProvider = AsyncNotifierProvider<CrmStore, Map<String, List<Rec>>>(CrmStore.new);

final erpServiceProvider = Provider<ErpService>((ref) => MockErpService());

class ErpStore extends Notifier<Map<String, List<Rec>>> {
  @override
  Map<String, List<Rec>> build() {
    // Seeded once, when CRM data first arrives.
    ref.watch(crmStoreProvider.select((s) => s.hasValue));
    final crm = ref.read(crmStoreProvider).value;
    return crm == null ? {} : ref.read(erpServiceProvider).load(crm);
  }

  void add(String key, Rec doc) => state = {...state, key: [doc, ...state[key] ?? []]};

  /// Replaces every document at once (a company merge and its Undo).
  void setAll(Map<String, List<Rec>> docs) => state = docs;

  void replace(String key, Rec doc) => state = {...state, key: [for (final r in state[key]!) r['id'] == doc['id'] ? doc : r]};
}

final erpProvider = NotifierProvider<ErpStore, Map<String, List<Rec>>>(ErpStore.new);

/// Records of one module (empty while loading).
final recordsProvider = Provider.family<List<Rec>, String>((ref, module) => ref.watch(crmStoreProvider).value?[module] ?? const []);

/// Module definition including user-created custom fields.
final moduleProvider = Provider.family<ModuleDef, String>((ref, id) {
  final m = moduleById[id]!;
  final custom = ref.watch(recordsProvider('customFields')).where((f) => f['module'] == id);
  final stages = id == 'opportunities' ? ref.watch(stagesProvider).keys.toList() : null;
  if (custom.isEmpty && stages == null) return m;
  const types = {'Number': FieldType.number, 'Date': FieldType.date, 'Yes/No': FieldType.toggle, 'Long text': FieldType.multiline};
  return ModuleDef(
    id: m.id, label: m.label, singular: m.singular, icon: m.icon, group: m.group, help: m.help, statusField: m.statusField, nav: m.nav,
    fields: [
      for (final f in m.fields)
        f.key == 'stage' && stages != null
            ? FieldDef(f.key, f.label, f.type, options: stages, required: f.required, list: f.list, filter: f.filter)
            : f,
      for (final f in custom)
        FieldDef('custom_${f['id']}', '${f['name']}', types[f['type']] ?? FieldType.text, required: f['required'] == true),
    ],
  );
});

/// Path segments, mirrored in the URL hash so links and browser Back work.
class RouteNotifier extends Notifier<List<String>> {
  static List<String> _read() {
    final h = web.window.location.hash.replaceFirst(RegExp(r'^#/?'), '');
    return h.isEmpty ? ['dashboard'] : h.split('/');
  }

  @override
  List<String> build() {
    final sub = web.EventStreamProviders.hashChangeEvent.forTarget(web.window).listen((_) => state = _read());
    ref.onDispose(sub.cancel);
    return _read();
  }

  void go(String path) => web.window.location.hash = '/$path';
}

final routeProvider = NotifierProvider<RouteNotifier, List<String>>(RouteNotifier.new);

/// Light or dark, shared with every Impacgo app in this browser through the suite's theme cookie.
class ThemeNotifier extends Notifier<bool> {
  @override
  bool build() {
    final dark = SuiteTheme.saved ?? false;
    AppColors.isDark = dark;
    final stop = SuiteTheme.listen(isDark: () => state, apply: _set);
    ref.onDispose(stop);
    return dark;
  }

  void _set(bool dark) {
    AppColors.isDark = dark;
    state = dark;
  }

  void toggle() {
    _set(!state);
    SuiteTheme.save(state);
  }
}

final darkProvider = NotifierProvider<ThemeNotifier, bool>(ThemeNotifier.new);

/// Screens whose tip the user has closed ('*' = all tips), kept in this browser so a closed tip stays closed.
///
/// A tip also shows only on the first visit to its screen: from the next time the CRM is opened it stays hidden, until
/// Help shows every tip again.
class DismissedTips extends Notifier<Set<String>> {
  static const _key = 'impacgo.crm.tips';
  static const _seenKey = 'impacgo.crm.tips.seen';

  /// Tips already shown on an earlier visit.
  Set<String> _seenBefore = {};

  static Set<String> _read(String key) {
    final raw = web.window.localStorage.getItem(key);
    return raw == null || raw.isEmpty ? {} : raw.split(',').toSet();
  }

  @override
  Set<String> build() {
    _seenBefore = _read(_seenKey);
    return _read(_key);
  }

  bool hidden(String id) => state.contains(id) || state.contains('*') || _seenBefore.contains(id);

  /// Remembers that the tip was shown; it stays on screen for the rest of this visit.
  void markSeen(String id) {
    final seen = _read(_seenKey);
    if (seen.add(id)) web.window.localStorage.setItem(_seenKey, seen.join(','));
  }

  void dismiss(String id) => _store({...state, id});
  void hideAll() => _store({...state, '*'});
  void showAll() {
    _seenBefore = {};
    web.window.localStorage.removeItem(_seenKey);
    _store({});
  }

  void _store(Set<String> s) {
    state = s;
    web.window.localStorage.setItem(_key, s.join(','));
  }
}

final dismissedHelpProvider = NotifierProvider<DismissedTips, Set<String>>(DismissedTips.new);

/// The signed-in user. There is no sign-in in this preview yet, so it is the first demo user; the portal session sets it
/// once CRM is connected.
final meProvider = Provider<String>((ref) => 'users-1');

/// The signed-in user's record (name for the greeting and the profile button).
final meRecordProvider = Provider<Rec?>((ref) {
  final me = ref.watch(meProvider);
  return ref.watch(recordsProvider('users')).where((u) => u['id'] == me).firstOrNull;
});

/// Home and My work show only my records when true, everyone's when false. Starts on "All" for managers.
final mineOnlyProvider = StateProvider<bool>((ref) => ref.watch(roleNameProvider) != 'Sales Manager' && ref.watch(roleNameProvider) != 'Read only');

/// Keeps a record when "Mine" is off, or when I own it.
final scopeProvider = Provider<bool Function(Rec)>((ref) {
  final mine = ref.watch(mineOnlyProvider);
  final me = ref.watch(meProvider);
  return (r) => !mine || r['ownerId'] == me;
});

/// Overdue work, counted the same way everywhere (sidebar badge, My work, Home): open tasks, calls and meetings dated
/// before today, and open deals whose next step is past its date. With [mineOnly], only the signed-in user's.
final overdueProvider = Provider.family<int, bool>((ref, mineOnly) {
  final me = ref.watch(meProvider);
  final today = DateUtils.dateOnly(DateTime.now());
  bool mine(Rec r) => !mineOnly || r['ownerId'] == me;
  return [
    for (final m in const ['tasks', 'calls', 'meetings'])
      for (final r in ref.watch(recordsProvider(m)))
        if (mine(r) && const ['Planned', 'Not Started', 'Started'].contains(r['status']) && (r['date'] as DateTime?)?.isBefore(today) == true) r,
    for (final o in ref.watch(recordsProvider('opportunities')))
      if (mine(o) && isOpenDeal(o) && '${o['nextStep'] ?? ''}'.isNotEmpty && (o['nextStepDate'] as DateTime?)?.isBefore(today) == true) o,
  ].length;
});

/// Whether Home shows its charts and lists, kept in this browser. Folded by default so Home starts with what to do.
class HomeMore extends Notifier<bool> {
  static const _key = 'impacgo.crm.homeMore';

  @override
  bool build() => web.window.localStorage.getItem(_key) == '1';

  void toggle() {
    state = !state;
    web.window.localStorage.setItem(_key, state ? '1' : '0');
  }
}

final homeMoreProvider = NotifierProvider<HomeMore, bool>(HomeMore.new);
