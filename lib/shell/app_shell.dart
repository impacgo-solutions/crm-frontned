import '../riverpod/access.dart';
import '../widgets/empty_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/breakpoints.dart';
import '../data/modules.dart';
import '../riverpod/providers.dart';
import '../routing/router.dart';
import '../routing/sections.dart';
import '../screens/record_form.dart';
import '../widgets/loading_state.dart';
import '../widgets/page_scaffold.dart';
import '../widgets/toast/toast_service.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final _search = SearchController();

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _search.dispose();
    super.dispose();
  }

  /// Ctrl+K search, Esc closes it, Alt+L new lead, Alt+O new opportunity.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    final keys = HardwareKeyboard.instance;
    if (_search.isAttached && _search.isOpen && e.logicalKey == LogicalKeyboardKey.escape) {
      _search.closeView('');
      return true;
    }
    if ((keys.isControlPressed || keys.isMetaPressed) && e.logicalKey == LogicalKeyboardKey.keyK) {
      _search.openView();
      return true;
    }
    final quick = {LogicalKeyboardKey.keyL: 'leads', LogicalKeyboardKey.keyO: 'opportunities'}[e.logicalKey];
    if (keys.isAltPressed && quick != null && !(ModalRoute.of(context)?.isCurrent == false)) {
      showRecordForm(context, quick);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final route = ref.watch(routeProvider);
    // A new address (browser Back, a link) closes any open dialog, so it never sits over the wrong page.
    ref.listen(routeProvider, (_, _) => Navigator.of(context).popUntil((r) => r.isFirst));
    final compact = context.screenWidth < kSidebarBreakpoint;
    // A record, a "new" form or a company view gets the whole width: no sidebar, and Back in the top bar.
    final nested = isNested(route);
    final data = ref.watch(crmStoreProvider);
    final body = Column(children: [
      _TopBar(compact: compact, search: _search, nested: nested),
      const _Tabs(),
      Expanded(
        child: data.when(
          loading: () => const LoadingState(message: 'Loading CRM data'),
          error: (e, _) => Center(child: TextButton(onPressed: () => ref.invalidate(crmStoreProvider), child: const Text('Could not load. Retry'))),
          data: (_) => PageScaffold(
            key: ValueKey(route.join('/')),
            child: _allowed(ref.watch(roleProvider), route)
                ? nested
                    ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_BackLink(parentOf(route)), screenFor(route)])
                    : screenFor(route)
                : const EmptyState(title: 'Not available for your role', message: 'Switch role from the profile menu to open this screen.'),
          ),
        ),
      ),
    ]);
    return Scaffold(
      drawer: compact && !nested ? const Drawer(width: 260, child: _Sidebar(inDrawer: true)) : null,
      body: compact || nested ? body : Row(children: [const SizedBox(width: 246, child: _Sidebar()), Expanded(child: body)]),
    );
  }
}

/// Back to the list a nested page was opened from, at the top left of the page body.
class _BackLink extends ConsumerWidget {
  const _BackLink(this.parent);
  final (String, String) parent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (to, label) = parent;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: AppColors.textSoft, padding: const EdgeInsets.fromLTRB(8, 6, 12, 6), visualDensity: VisualDensity.compact),
          onPressed: () => ref.read(routeProvider.notifier).go(to),
          icon: const Icon(Icons.arrow_back, size: 18),
          label: Text('Back to $label', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
        ),
      ),
    );
  }
}

/// Tools every signed-in user keeps; "new/x" follows the section of x.
bool _allowed(Role role, List<String> route) {
  if (route.first == 'notifications') return true;
  final target = route.first == 'new' && route.length > 1 ? route[1] : route.first;
  return role.sees(sectionOf(target).label);
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({this.inDrawer = false});
  final bool inDrawer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final route = ref.watch(routeProvider);
    // "new/leads" belongs to Leads.
    final active = sectionOf(route.first == 'new' && route.length > 1 ? route[1] : route.first);
    // My work shows how many of my things are overdue (the same count as its Overdue filter).
    final overdue = ref.watch(overdueProvider(true));
    final role = ref.watch(roleProvider);
    return Material(
      color: AppColors.navy950,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(children: [
            Image.asset('assets/images/logo_master.png', height: 30),
            const SizedBox(width: 10),
            const Text('Impacgo CRM', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
          ]),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(10, 0, 10, 16), children: [
            for (final g in navGroups.entries) ...[
              if (g.key.isNotEmpty && g.value.any((s) => role.sees(s.label)))
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 16, 0, 6),
                  child: Text(g.key.toUpperCase(), style: const TextStyle(color: Color(0xFF7C87A3), fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
                ),
              for (final s in g.value.where((s) => role.sees(s.label))) _item(context, ref, s, s == active, s.route == 'activities' ? overdue : 0),
            ],
          ]),
        ),
        const Divider(height: 1, color: Color(0x22FFFFFF)),
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: const Color(0xFFAEB7CC), alignment: Alignment.centerLeft, padding: const EdgeInsets.all(20)),
          onPressed: () => ToastService.info(context, 'No sign-in in this preview.'),
          icon: const Icon(Icons.logout, size: 18),
          label: const Text('Log Out'),
        ),
      ]),
    );
  }

  Widget _item(BuildContext context, WidgetRef ref, Section s, bool active, int count) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(gradient: active ? AppColors.brandGradient : null, borderRadius: BorderRadius.circular(9)),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            hoverColor: const Color(0x14FFFFFF),
            focusColor: const Color(0x33FFFFFF),
            onTap: () {
              if (inDrawer) Navigator.pop(context);
              ref.read(routeProvider.notifier).go(s.route);
            },
            // One clear name for screen readers: "My work, 2 overdue".
            child: Semantics(
              label: count > 0 ? '${s.label}, $count overdue' : s.label,
              child: ExcludeSemantics(
                child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(children: [
                Icon(s.icon, size: 18, color: active ? Colors.white : const Color(0xFFAEB7CC)),
                const SizedBox(width: 10),
                Expanded(child: Text(s.label, style: TextStyle(fontSize: 13.5, color: active ? Colors.white : const Color(0xFFC9D0E0), fontWeight: active ? FontWeight.w600 : FontWeight.w400))),
                if (count > 0) Badge(label: Text('$count'), backgroundColor: AppColors.red),
              ]),
            ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sibling screens of the current sidebar entry.
class _Tabs extends ConsumerWidget {
  const _Tabs();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final route = ref.watch(routeProvider);
    final tabs = sectionOf(route.first).tabs;
    if (route.length > 1 || tabs.length < 2 || !tabs.containsKey(route.first)) return const SizedBox.shrink();
    return Container(
      color: AppColors.card,
      height: 46,
      alignment: Alignment.centerLeft,
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
        for (final t in tabs.entries)
          Semantics(
            selected: t.key == route.first,
            child: InkWell(
              onTap: () => ref.read(routeProvider.notifier).go(t.key),
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(width: 2, color: t.key == route.first ? AppColors.blue600 : Colors.transparent))),
                child: Text(t.value, style: TextStyle(fontSize: 13.5, fontWeight: t.key == route.first ? FontWeight.w700 : FontWeight.w500, color: t.key == route.first ? AppColors.blue600 : AppColors.textSoft)),
              ),
            ),
          ),
      ]),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.compact, required this.search, this.nested = false});
  final bool compact;
  final SearchController search;

  /// A nested page hides the sidebar, so the bar shows the app's name in its place (Back is in the page body).
  final bool nested;

  static const _searchable = ['accounts', 'contacts', 'leads', 'opportunities', 'cases', 'tasks', 'meetings', 'documents', 'campaigns', 'articles'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = ref.watch(darkProvider);
    final go = ref.read(routeProvider.notifier).go;
    final unread = ref.watch(recordsProvider('notifications')).where((n) => n['read'] != true).length;
    final roleName = ref.watch(roleNameProvider);
    final myName = '${ref.watch(meRecordProvider)?['name'] ?? ''}';
    final initials = myName.split(' ').where((w) => w.isNotEmpty).take(2).map((w) => w[0]).join();
    final boxed = IconButton.styleFrom(
      fixedSize: const Size(36, 36),
      minimumSize: const Size(36, 36),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: AppColors.border)),
    );
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: AppColors.card, border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Row(children: [
        if (nested) ...[
          Tooltip(
            message: 'Home',
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => go('dashboard'),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Image.asset('assets/images/logo_master.png', height: 26),
                  if (!compact) ...[
                    const SizedBox(width: 8),
                    const Text('Impacgo CRM', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  ],
                ]),
              ),
            ),
          ),
          SizedBox(width: compact ? 8 : 14),
        ] else ...[
        if (compact) IconButton(tooltip: 'Back to Portal', onPressed: () => ToastService.info(context, 'Opens the Impacgo portal once CRM is connected.'), icon: const Icon(Icons.arrow_back, size: 18)),
        if (compact) IconButton(tooltip: 'Menu', onPressed: () => Scaffold.of(context).openDrawer(), icon: const Icon(Icons.menu)),
        if (!compact) ...[
          OutlinedButton.icon(onPressed: () => ToastService.info(context, 'Opens the Impacgo portal once CRM is connected.'), icon: const Icon(Icons.arrow_back, size: 16), label: const Text('Portal')),
          const SizedBox(width: 10),
        ],
        ],
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: SearchAnchor(
                searchController: search,
                isFullScreen: context.isPhone,
                viewBackgroundColor: AppColors.card,
                viewSurfaceTintColor: Colors.transparent,
                builder: (context, c) => SearchBar(
                  controller: c,
                  hintText: context.isPhone ? 'Search' : 'Search customers, deals or cases...',
                  trailing: [if (!context.isPhone) Text('Ctrl K  ', style: TextStyle(fontSize: 11, color: AppColors.textFaint))],
                  leading: const Icon(Icons.search, size: 18),
                  constraints: const BoxConstraints(minHeight: 40, maxHeight: 40),
                  elevation: const WidgetStatePropertyAll(0),
                  side: WidgetStatePropertyAll(BorderSide(color: AppColors.border)),
                  backgroundColor: WidgetStatePropertyAll(AppColors.bg),
                  onTap: c.openView,
                  onChanged: (_) => c.openView(),
                ),
                suggestionsBuilder: (context, c) {
                  final q = c.text.trim().toLowerCase();
                  if (q.length < 2) {
                    final role = ref.read(roleProvider);
                    ListTile entry(IconData icon, String title, String subtitle, String route) => ListTile(
                          leading: Icon(icon),
                          title: Text(title),
                          subtitle: Text(subtitle),
                          onTap: () {
                            c.closeView('');
                            go(route);
                          },
                        );
                    return [
                      for (final key in ref.read(recentProvider))
                        if (role.sees(sectionOf(key.split('/').first).label))
                          for (final r in ref.read(recordsProvider(key.split('/').first)).where((r) => r['id'] == key.split('/').last))
                            entry(moduleById[key.split('/').first]!.icon, '${r['name']}', 'Recently viewed', key),
                      for (final m in ['leads', 'opportunities', 'tasks', 'cases'])
                        if (role.write && role.sees(sectionOf(m).label)) entry(Icons.add, 'New ${moduleById[m]!.singular.toLowerCase()}', 'Quick action', 'new/$m'),
                      for (final (route, title) in [('pipeline', 'Open the deals board'), ('activities', 'My work'), ('forecast', 'Forecast report')])
                        if (role.sees(sectionOf(route).label)) entry(Icons.arrow_forward, title, 'Go to', route),
                    ];
                  }
                  final hits = [
                    for (final m in _searchable)
                      for (final r in ref.read(recordsProvider(m)))
                        if ('${r['name']} ${r['email'] ?? ''}'.toLowerCase().contains(q)) (m, r),
                  ].take(12);
                  final erp = [
                    for (final e in ref.read(erpProvider).entries)
                      for (final d in e.value)
                        if ('${d['id']}'.toLowerCase().contains(q)) d,
                  ].take(5);
                  if (hits.isEmpty && erp.isEmpty) return [const ListTile(title: Text('No results'))];
                  return [
                    for (final d in erp)
                      ListTile(
                        leading: const Icon(Icons.receipt_long_outlined),
                        title: Text('${d['id']}'),
                        subtitle: const Text('ERP record · opens the customer'),
                        onTap: () {
                          c.closeView('');
                          go('accounts/${d['accountId']}');
                        },
                      ),
                    for (final (m, r) in hits)
                      ListTile(
                        leading: Icon(moduleById[m]!.icon),
                        title: Text('${r['name']}'),
                        subtitle: Text(moduleById[m]!.singular),
                        onTap: () {
                          c.closeView('');
                          go('$m/${r['id']}');
                        },
                      ),
                  ];
                },
              ),
          ),
        ),
        const SizedBox(width: 6),
        if (!context.isPhone)
          PopupMenuButton<String>(
            tooltip: 'Impacgo apps',
            icon: const Icon(Icons.apps),
            onSelected: (app) => ToastService.info(context, '$app opens from here once CRM is connected.'),
            itemBuilder: (_) => [
              for (final (app, shares) in const [
                ('Portal', 'Sign-in and module access'), ('HRMS', 'Sales team and hierarchy'), ('Chain', 'Quotations and sales orders'),
                ('Finance', 'Invoices and receipts'), ('Projects', 'Delivery projects'), ('Retail', 'Purchase history'), ('Make', 'Production status'),
              ])
                PopupMenuItem(value: app, child: ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text('Impacgo $app'), subtitle: Text(shares))),
            ],
          ),
        if (ref.watch(roleProvider).write) PopupMenuButton<String>(
          tooltip: 'Quick create',
          icon: const Icon(Icons.add_circle_outline),
          onSelected: (m) => go('new/$m'),
          itemBuilder: (_) => [for (final m in ['leads', 'contacts', 'accounts', 'opportunities', 'tasks', 'cases']) if (ref.read(roleProvider).sees(sectionOf(m).label)) PopupMenuItem(value: m, child: Text('New ${moduleById[m]!.singular}'))],
        ),
        if (!context.isPhone)
          IconButton(
            tooltip: 'Help',
            style: boxed,
            icon: const Icon(Icons.help_outline, size: 18),
            onPressed: () {
              ref.read(dismissedHelpProvider.notifier).showAll();
              ToastService.info(context, 'Screen tips are showing again.');
            },
          ),
        const SizedBox(width: 6),
        IconButton(tooltip: 'Toggle theme', style: boxed, icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 18), onPressed: ref.read(darkProvider.notifier).toggle),
        const SizedBox(width: 6),
        IconButton(tooltip: 'Notifications', style: boxed, onPressed: () => go('notifications'), icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_none, size: 18))),
        const SizedBox(width: 8),
        PopupMenuButton<String>(
          tooltip: 'Profile and role preview',
          onSelected: (v) => ref.read(roleNameProvider.notifier).state = v,
          itemBuilder: (_) => [
            const PopupMenuItem(enabled: false, child: Text('Preview as role (demo)')),
            for (final name in roles.keys) CheckedPopupMenuItem(value: name, checked: name == roleName, child: Text(name)),
          ],
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            CircleAvatar(radius: 16, backgroundColor: AppColors.indigo, child: Text(initials, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700))),
            if (!compact) ...[
              const SizedBox(width: 8),
              Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(myName, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                Text(roleName, style: TextStyle(fontSize: 11, color: AppColors.textSoft)),
              ]),
              const Icon(Icons.keyboard_arrow_down, size: 16),
            ],
          ]),
        ),
      ]),
    );
  }
}
