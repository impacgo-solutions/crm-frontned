import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../data/insights.dart';
import '../data/modules.dart';
import '../riverpod/providers.dart';
import '../riverpod/stages.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';
import '../widgets/toast/toast_service.dart';
import '../core/theme/breakpoints.dart';
import '../routing/sections.dart';
import 'audit.dart';
import 'common.dart';
import 'list_screen.dart';
import 'sequences.dart';
import 'targets.dart';

/// Administration: one page with a tab strip, the way HRMS lays it out. Each tab shows its settings in place (users,
/// roles, stages, rules, templates, preferences...), so nothing opens on a separate screen and the sidebar stays put.
/// The tab is part of the address ("admin/pipeline-stages"), so a link or Back lands on the same tab.
class AdminScreen extends ConsumerWidget {
  const AdminScreen({super.key, this.tab});
  final String? tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = automationParts.containsKey(tab) ? 'automation' : (adminTabs.containsKey(tab) ? tab! : adminTabs.keys.first);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const PageHeader(
        title: 'Administration',
        subtitle: 'Users, roles and permissions, the sales process, email and templates, and CRM-wide settings.',
      ),
      _AdminTabStrip(active: active, onSelect: (id) => ref.read(routeProvider.notifier).go('admin/$id')),
      const SizedBox(height: 24),
      EmbeddedPage(child: active == 'automation' ? AutomationTab(part: automationParts.containsKey(tab) ? tab! : 'sequences') : adminTabBody(active)),
    ]);
  }
}

/// Sequences, assignment rules and workflows in one place, with a line on when to use which.
class AutomationTab extends ConsumerWidget {
  const AutomationTab({super.key, required this.part});
  final String part;

  static const _when = {
    'sequences': 'Follow-up plans you start for a lead, contact or deal: a call today, an email in two days, a WhatsApp after a week. Each step lands in My work on its day, and the plan stops by itself when the person replies or the lead or deal closes.',
    'assignmentRules': 'Who gets each new lead or case, decided by where it came from, the city or the priority.',
    'workflows': 'When something changes, do something: for example, when a deal is won, tell the finance team.',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in automationParts.entries)
          ChoiceChip(label: Text(e.value), selected: part == e.key, onSelected: (_) => ref.read(routeProvider.notifier).go('admin/${e.key}')),
      ]),
      const SizedBox(height: 10),
      Text(_when[part]!, style: TextStyle(color: AppColors.textSoft)),
      const SizedBox(height: 20),
      adminTabBody(part),
    ]);
  }
}

/// What one Administration tab shows.
Widget adminTabBody(String id) => switch (id) {
      'permissions' => const PermissionsScreen(),
      'pipeline-stages' => const StagesScreen(),
      'settings' => const SettingsScreen(),
      'integrations' => const SettingsScreen(integrations: true),
      'sequences' => const SequencesScreen(),
      'targets' => const TargetsBoard(),
      'auditLog' => const AuditLogScreen(),
      'recycleBin' => const RecycleBinScreen(),
      _ => ListScreen(key: ValueKey('admin-$id'), module: id),
    };

/// HRMS's tab strip: underlined tabs on a bottom rule, scrolling sideways with faded edges and the active tab brought
/// into view; pill tabs on phones.
class _AdminTabStrip extends StatefulWidget {
  const _AdminTabStrip({required this.active, required this.onSelect});
  final String active;
  final ValueChanged<String> onSelect;

  @override
  State<_AdminTabStrip> createState() => _AdminTabStripState();
}

class _AdminTabStripState extends State<_AdminTabStrip> {
  final _scroll = ScrollController();
  final _activeKey = GlobalKey();
  bool _moreLeft = false, _moreRight = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateFades);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_activeKey.currentContext case final c?) Scrollable.ensureVisible(c, alignment: 0.5);
      _updateFades();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _updateFades() {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    final left = p.pixels > 2, right = p.pixels < p.maxScrollExtent - 2;
    if (left != _moreLeft || right != _moreRight) {
      setState(() {
        _moreLeft = left;
        _moreRight = right;
      });
    }
  }

  void _step(double by) => _scroll.animateTo((_scroll.offset + by).clamp(0, _scroll.position.maxScrollExtent), duration: const Duration(milliseconds: 220), curve: Curves.easeOut);

  @override
  Widget build(BuildContext context) {
    final phone = context.isPhone;
    final items = [
      for (final (gi, g) in adminGroups.entries.indexed)
        for (final (i, e) in g.value.entries.indexed) ...[
          if (gi > 0 && i == 0)
            Semantics(
              label: g.key,
              child: Container(width: 1, height: 20, margin: EdgeInsets.only(left: phone ? 2 : 6, right: phone ? 10 : 10), color: AppColors.border),
            ),
        Padding(
          key: e.key == widget.active ? _activeKey : null,
          padding: EdgeInsets.only(right: phone ? 8 : 4, top: phone ? 2 : 0, bottom: phone ? 2 : 0),
          child: Semantics(
            selected: e.key == widget.active,
            button: true,
            child: phone ? _pill(e.key, e.value) : _underline(e.key, e.value),
          ),
        ),
        ],
    ];
    final strip = Stack(children: [
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          _updateFades();
          return false;
        },
        child: SingleChildScrollView(controller: _scroll, scrollDirection: Axis.horizontal, child: Row(children: items)),
      ),
      if (_moreLeft) _fade(left: true),
      if (_moreRight) _fade(left: false),
    ]);
    if (phone) return SizedBox(height: 40, child: strip);
    return Container(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Row(children: [
        if (_moreLeft) IconButton(tooltip: 'Earlier tabs', visualDensity: VisualDensity.compact, iconSize: 18, onPressed: () => _step(-320), icon: const Icon(Icons.chevron_left)),
        Expanded(child: strip),
        if (_moreRight) IconButton(tooltip: 'More tabs', visualDensity: VisualDensity.compact, iconSize: 18, onPressed: () => _step(320), icon: const Icon(Icons.chevron_right)),
      ]),
    );
  }

  Widget _underline(String id, String label) {
    final on = id == widget.active;
    return InkWell(
      onTap: () => widget.onSelect(id),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
      hoverColor: AppColors.blue50,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: on ? AppColors.blue600 : Colors.transparent, width: 2))),
        child: Text(label, style: TextStyle(fontSize: 14, fontWeight: on ? FontWeight.w600 : FontWeight.w500, color: on ? AppColors.blue600 : AppColors.textSoft)),
      ),
    );
  }

  Widget _pill(String id, String label) {
    final on = id == widget.active;
    return Material(
      color: on ? AppColors.blue600 : AppColors.card,
      shape: StadiumBorder(side: BorderSide(color: on ? AppColors.blue600 : AppColors.border)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => widget.onSelect(id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Text(label, maxLines: 1, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? Colors.white : AppColors.textSoft)),
        ),
      ),
    );
  }

  Widget _fade({required bool left}) => Positioned(
        left: left ? 0 : null,
        right: left ? null : 0,
        top: 0,
        bottom: 0,
        child: IgnorePointer(
          child: Container(
            width: 28,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: left ? Alignment.centerRight : Alignment.centerLeft,
                end: left ? Alignment.centerLeft : Alignment.centerRight,
                colors: [AppColors.bg.withValues(alpha: 0), AppColors.bg],
              ),
            ),
          ),
        ),
      );
}

const _actions = ['Read', 'Create', 'Edit', 'Delete'];
const _levels = ['All', 'Team', 'Own', 'No'];

/// Role permissions, keyed "role|module|action".
final permissionsProvider = StateProvider<Map<String, String>>((ref) => {});

class PermissionsScreen extends ConsumerStatefulWidget {
  const PermissionsScreen({super.key});

  @override
  ConsumerState<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends ConsumerState<PermissionsScreen> {
  String? _role;

  @override
  Widget build(BuildContext context) {
    final roles = ref.watch(recordsProvider('roles'));
    if (roles.isEmpty) return const Text('Create a role first.');
    final role = roles.any((r) => r['id'] == _role) ? _role! : roles.first['id'] as String;
    final perms = ref.watch(permissionsProvider);
    final isAdmin = role == 'roles-1';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const PageHeader(title: 'Permissions', subtitle: 'Changes apply to this demo session only'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final r in roles) ChoiceChip(label: Text('${r['name']}'), selected: r['id'] == role, onSelected: (_) => setState(() => _role = r['id'] as String)),
      ]),
      const SizedBox(height: 12),
      SectionCard(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(columns: [
            const DataColumn(label: Text('Module')),
            for (final a in _actions) DataColumn(label: Text(a)),
          ], rows: [
            for (final m in modules.where((m) => m.group != 'Admin'))
              DataRow(cells: [
                DataCell(Text(m.label)),
                for (final a in _actions)
                  DataCell(DropdownButton<String>(
                    value: perms['$role|${m.id}|$a'] ?? (isAdmin ? 'All' : (a == 'Delete' ? 'Own' : 'Team')),
                    underline: const SizedBox(),
                    items: [for (final l in _levels) DropdownMenuItem(value: l, child: Text(l))],
                    onChanged: isAdmin ? null : (v) => ref.read(permissionsProvider.notifier).update((p) => {...p, '$role|${m.id}|$a': v!}),
                  )),
              ]),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerRight,
        child: ElevatedButton(onPressed: () => ToastService.success(context, 'Permissions saved.'), child: const Text('Save permissions')),
      ),
    ]);
  }
}

class StagesScreen extends ConsumerWidget {
  const StagesScreen({super.key});

  Future<void> _edit(BuildContext context, WidgetRef ref, [String? name]) async {
    final stages = ref.read(stagesProvider);
    final rots = ref.read(rotDaysProvider);
    var newName = name ?? '';
    var probability = name == null ? '50' : '${stages[name]}';
    var rot = '${rots[name] ?? defaultRotDays}';
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(name == null ? 'New stage' : 'Edit $name'),
        content: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              initialValue: newName,
              enabled: name == null,
              decoration: const InputDecoration(labelText: 'Stage name *'),
              onChanged: (v) => newName = v.trim(),
              validator: (_) => newName.isEmpty || (name == null && stages.containsKey(newName)) ? 'Enter a unique name' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: probability,
              decoration: const InputDecoration(labelText: 'Probability % *'),
              onChanged: (v) => probability = v,
              validator: (v) => (int.tryParse(v ?? '') ?? -1) < 0 || int.parse(v!) > 100 ? 'Enter 0 to 100' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: rot,
              decoration: const InputDecoration(labelText: 'Stale after (days) *', helperText: 'A deal with no activity for longer turns red'),
              onChanged: (v) => rot = v,
              validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? 'Enter 1 or more days' : null,
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => form.currentState!.validate() ? Navigator.pop(c, true) : null, child: const Text('Save stage')),
        ],
      ),
    );
    if (ok != true) return;
    ref.read(stagesProvider.notifier).update((s) => {...s, newName: int.parse(probability)});
    ref.read(rotDaysProvider.notifier).update((s) => {...s, newName: int.parse(rot)});
    if (context.mounted) ToastService.success(context, 'Stage saved.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stages = ref.watch(stagesProvider);
    final rots = ref.watch(rotDaysProvider);
    final opps = ref.watch(recordsProvider('opportunities'));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: 'Pipeline Stages', actions: [
        ElevatedButton.icon(onPressed: () => _edit(context, ref), icon: const Icon(Icons.add, size: 18), label: const Text('New Stage')),
      ]),
      const HelpBanner(id: 'pipeline-stages', text: 'Deal stages, their win probability, and how many days without activity before a deal turns red (stale).'),
      SectionCard(
        child: Column(children: [
          for (final s in stages.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.key, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text([
                '${s.value}%',
                if (s.key != 'Won' && s.key != 'Lost') 'stale after ${rots[s.key] ?? defaultRotDays} days',
                '${opps.where((o) => o['stage'] == s.key).length} deals',
                if (opps.where((o) => o['stage'] == s.key && isStale(o, rots[s.key] ?? defaultRotDays)).length case final n when n > 0) '$n stale',
              ].join(' · ')),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'Edit ${s.key}', icon: const Icon(Icons.edit_outlined), onPressed: () => _edit(context, ref, s.key)),
                IconButton(
                  tooltip: opps.any((o) => o['stage'] == s.key) ? 'In use' : 'Remove ${s.key}',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: opps.any((o) => o['stage'] == s.key) ? null : () => ref.read(stagesProvider.notifier).update((m) => {...m}..remove(s.key)),
                ),
              ]),
            ),
        ]),
      ),
    ]);
  }
}

/// Settings and integration values, kept for the session.
final settingsProvider = StateProvider<Map<String, Object>>((ref) => {
      'Company name': 'Impacgo', 'Default currency': 'INR', 'Time zone': 'Asia/Kolkata', 'Date format': 'D MMM YYYY', 'Language': 'English',
      'Records per page': '10', 'Outbound from address': 'hello@impacgo.example', 'Discount needing approval (%)': '10', 'Require two-factor sign-in': false,
      'Email notifications': true, 'In-app notifications': true,
      'Google Maps': false, 'Google reCAPTCHA': false, 'LDAP sign-in': false, 'OIDC single sign-on': false, 'S3 file storage': false,
    });

const _integrations = ['Google Maps', 'Google reCAPTCHA', 'LDAP sign-in', 'OIDC single sign-on', 'S3 file storage'];

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.integrations = false});
  final bool integrations;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _form = GlobalKey<FormState>();
  late final Map<String, Object> _values = {...ref.read(settingsProvider)};

  @override
  Widget build(BuildContext context) {
    final keys = _values.keys.where((k) => _integrations.contains(k) == widget.integrations);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: widget.integrations ? 'Integrations' : 'General Settings'),
      HelpBanner(
          id: widget.integrations ? 'integrations' : 'settings',
          text: widget.integrations
              ? 'Maps, captcha, directory sign-in and file storage. Switches are illustrative: no external service is contacted.'
              : 'Company, locale, security and email defaults for the whole organisation.'),
      SectionCard(
        child: Form(
          key: _form,
          child: Column(children: [
            for (final k in keys)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _values[k] is bool
                    ? SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(k), value: _values[k] as bool, onChanged: (v) => setState(() => _values[k] = v))
                    : TextFormField(
                        initialValue: _values[k] as String,
                        decoration: InputDecoration(labelText: k),
                        onChanged: (v) => _values[k] = v,
                        validator: (v) => (v ?? '').trim().isEmpty ? '$k is required' : null,
                      ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton(
                onPressed: () {
                  if (!_form.currentState!.validate()) return;
                  ref.read(settingsProvider.notifier).state = {..._values};
                  ToastService.success(context, 'Settings saved.');
                },
                child: const Text('Save changes'),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }
}
