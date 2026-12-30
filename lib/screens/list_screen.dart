import '../riverpod/access.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/breakpoints.dart';
import '../core/utils/csv.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../riverpod/stages.dart';
import '../data/insights.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/empty_state.dart';
import '../widgets/page_header.dart';
import '../widgets/search_field.dart';
import '../widgets/section_card.dart';
import '../widgets/segmented_control.dart';
import '../widgets/toast/toast_service.dart';
import 'common.dart';
import 'import_dialog.dart';
import 'sla.dart';
import '../data/playbooks.dart';
import 'log_call.dart';
import 'record_form.dart';
import 'stage_change.dart';
import '../data/modules.dart';
import '../data/rules.dart';
import 'package:web/web.dart' as web;

/// Table (or cards on phones) plus optional Kanban board for any module.
class ListScreen extends ConsumerStatefulWidget {
  const ListScreen({super.key, required this.module, this.board = false, this.title});
  final String module;
  final bool board;
  final String? title;

  @override
  ConsumerState<ListScreen> createState() => _ListScreenState();
}

class _ListScreenState extends ConsumerState<ListScreen> {
  static const _pageSize = 10;
  late bool _board = widget.board;
  String _query = '';
  final _filters = <String, String>{};
  String? _sort;
  bool _asc = true;
  int _page = 0;
  final _selected = <String>{};

  List<Rec> _visible(ModuleDef m, List<Rec> all) {
    final q = _query.toLowerCase();
    final rows = all.where((r) {
      for (final e in _filters.entries) {
        if (r[e.key] != e.value) return false;
      }
      return q.isEmpty || m.fields.any((f) => display(ref, f, r[f.key]).toLowerCase().contains(q));
    }).toList();
    final key = _sort;
    if (key != null) {
      final f = m.field(key)!;
      rows.sort((a, b) {
        final x = a[key], y = b[key];
        final c = x is num && y is num
            ? x.compareTo(y)
            : x is DateTime && y is DateTime
                ? x.compareTo(y)
                : display(ref, f, x).toLowerCase().compareTo(display(ref, f, y).toLowerCase());
        return _asc ? c : -c;
      });
    }
    return rows;
  }

  bool get _readOnly => widget.module == 'authLog';

  void _open(Rec r) {
    if (!_readOnly) ref.read(routeProvider.notifier).go('${widget.module}/${r['id']}');
  }

  Future<void> _saveView() async {
    var name = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Save this view'),
        content: TextField(autofocus: true, decoration: const InputDecoration(labelText: 'View name'), onChanged: (v) => name = v.trim(), onSubmitted: (_) => Navigator.pop(c, true)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || name.isEmpty) return;
    await ref.read(crmStoreProvider.notifier).save('savedViews', {'module': widget.module, 'name': name, 'filters': {..._filters}, 'query': _query, 'sort': _sort, 'asc': _asc});
    if (mounted) ToastService.success(context, 'View saved.');
  }

  Widget? _badge(Rec r) {
    if (widget.module == 'leads') return _heatPill(r);
    if (widget.module == 'cases' && !closedCaseStatuses.contains(r['status'])) {
      if (slaBadge(slaOf(ref, r)) case (final text, final color)) return _pill(text, color);
    }
    if (widget.module == 'opportunities' && isOpenDeal(r)) {
      final (label, color, _) = dealHealth(r, rotDays: ref.watch(rotDaysOfProvider)(r));
      return _pill(label, color);
    }
    return null;
  }

  Future<void> _delete(ModuleDef m, Set<String> ids) async {
    final what = ids.length == 1 ? m.singular.toLowerCase() : '${ids.length} records';
    if (!await confirmDestructive(context, title: 'Delete $what?', message: 'You can undo this for a few seconds afterwards.')) return;
    if (!mounted) return;
    if (await deleteWithUndo(context, ref, widget.module, {...ids}) && mounted) setState(() => _selected.removeAll(ids));
  }

  Future<void> _massUpdate(ModuleDef m) async {
    final f = m.field('ownerId') != null ? m.field('ownerId')! : m.fields.firstWhere((f) => f.key == m.statusField);
    final options = f.type == FieldType.link
        ? {for (final r in ref.read(recordsProvider(f.link!))) r['id'] as String: '${r['name']}'}
        : {for (final o in f.options) o: choiceLabel(o)};
    final picked = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(title: Text('Set "${f.label}" for ${_selected.length} records'), children: [
        for (final e in options.entries) SimpleDialogOption(onPressed: () => Navigator.pop(c, e.key), child: Text(e.value)),
      ]),
    );
    if (picked == null) return;
    final store = ref.read(crmStoreProvider.notifier);
    final before = ref.read(recordsProvider(widget.module)).where((r) => _selected.contains(r['id'])).toList();
    try {
      for (final r in before) {
        await store.save(widget.module, {...r, f.key: picked});
      }
    } catch (_) {
      if (mounted) ToastService.error(context, 'Not every record was updated — Check the list and try again.');
      return;
    }
    if (!mounted) return;
    ToastService.undoable(context, '${before.length} records updated.', () => store.restore(widget.module, before));
    setState(_selected.clear);
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(moduleProvider(widget.module));
    final all = ref.watch(recordsProvider(widget.module));
    final role = ref.watch(roleProvider);
    final rows = _visible(m, all);
    final pages = rows.isEmpty ? 1 : (rows.length / _pageSize).ceil();
    final page = _page.clamp(0, pages - 1);
    final slice = rows.skip(page * _pageSize).take(_pageSize).toList();
    final filtered = _query.isNotEmpty || _filters.isNotEmpty;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(
        title: widget.title ?? m.label,
        subtitle: '${rows.length} of ${all.length} records',
        actions: [
          if (m.statusField != null)
            AppSegmented<bool>(
              options: const [false, true],
              value: _board,
              labelOf: (v) => v ? 'Board' : 'List',
              onChanged: (v) => setState(() => _board = v),
            ),
          // Import and export are occasional: one menu, so the header stays one row (phones included).
          PopupMenuButton<String>(
            tooltip: 'Import or export',
            icon: const Icon(Icons.import_export),
            onSelected: (a) {
              if (a == 'import') {
                showImportDialog(context, widget.module);
                return;
              }
              downloadCsv(m.id, [for (final f in m.fields) f.label], [
                for (final r in rows) [for (final f in m.fields) display(ref, f, r[f.key])],
              ]);
              ToastService.success(context, '${rows.length} rows exported.');
            },
            itemBuilder: (_) => [
              if (!_readOnly && role.write) const PopupMenuItem(value: 'import', child: Text('Import CSV')),
              const PopupMenuItem(value: 'export', child: Text('Export CSV')),
            ],
          ),
          if (!_readOnly && role.write)
            ElevatedButton.icon(
            onPressed: () => showRecordForm(context, widget.module),
            icon: const Icon(Icons.add, size: 18),
            label: Text('New ${m.singular}'),
          ),
        ],
      ),
      HelpBanner(id: m.id, text: m.help),
      Wrap(key: ValueKey(_resetKey), spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        AppSearchField(hintText: 'Search ${m.label.toLowerCase()}', width: 260, onChanged: (v) => setState(() {
          _query = v;
          _page = 0;
        })),
        for (final f in m.fields.where((f) => f.filter && !(_board && f.key == m.statusField))) _filterChip(f),
        for (final v in ref.watch(recordsProvider('savedViews')).where((v) => v['module'] == widget.module))
          InputChip(
            label: Text('${v['name']}'),
            onPressed: () => setState(() {
              _filters
                ..clear()
                ..addAll((v['filters'] as Map).cast<String, String>());
              _query = v['query'] as String;
              _sort = v['sort'] as String?;
              _asc = v['asc'] as bool;
              _page = 0;
              _resetKey++;
            }),
            onDeleted: () => ref.read(crmStoreProvider.notifier).remove('savedViews', {v['id'] as String}),
            deleteButtonTooltipMessage: 'Delete view ${v['name']}',
          ),
        if (filtered || _sort != null) TextButton.icon(onPressed: _saveView, icon: const Icon(Icons.bookmark_add_outlined, size: 16), label: const Text('Save view')),
        if (filtered) TextButton(onPressed: () => setState(() {
          _filters.clear();
          _query = '';
          _page = 0;
          _resetKey++;
        }), child: const Text('Clear filters')),
      ]),
      const SizedBox(height: 14),
      if (_selected.isNotEmpty && !_board && !_readOnly)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('${_selected.length} selected', style: const TextStyle(fontWeight: FontWeight.w600)),
            if (m.field('ownerId') != null || m.statusField != null)
              OutlinedButton(onPressed: () => _massUpdate(m), child: const Text('Mass update')),
            OutlinedButton(onPressed: () => _delete(m, _selected), child: const Text('Delete selected', style: TextStyle(color: AppColors.red))),
            TextButton(onPressed: () => setState(_selected.clear), child: const Text('Clear selection')),
          ]),
        ),
      if (rows.isEmpty)
        SectionCard(
          child: EmptyState(
            title: filtered ? 'No matches' : 'No ${m.label.toLowerCase()} yet',
            message: filtered ? 'Try a different search or clear the filters.' : 'Create the first ${m.singular.toLowerCase()} to get started.',
            action: ElevatedButton(onPressed: () => showRecordForm(context, widget.module), child: Text('New ${m.singular}')),
          ),
        )
      else if (_board)
        _Board(module: m, rows: rows, onOpen: _open, showClosed: _showClosed, onShowClosed: (v) => setState(() => _showClosed = v))
      else ...[
        context.isPhone ? _cards(m, slice) : _table(m, slice),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          Text('Page ${page + 1} of $pages', style: TextStyle(color: AppColors.textSoft, fontSize: 13)),
          IconButton(tooltip: 'Previous page', onPressed: page > 0 ? () => setState(() => _page = page - 1) : null, icon: const Icon(Icons.chevron_left)),
          IconButton(tooltip: 'Next page', onPressed: page < pages - 1 ? () => setState(() => _page = page + 1) : null, icon: const Icon(Icons.chevron_right)),
        ]),
      ],
    ]);
  }

  int _resetKey = 0;
  bool _showClosed = false;

  Widget _filterChip(FieldDef f) {
    final options = f.type == FieldType.link
        ? {for (final r in ref.watch(recordsProvider(f.link!))) r['id'] as String: '${r['name']}'}
        : {for (final o in f.options) o: choiceLabel(o)};
    final current = _filters[f.key];
    return PopupMenuButton<String>(
      tooltip: 'Filter by ${f.label}',
      onSelected: (v) => setState(() {
        v.isEmpty ? _filters.remove(f.key) : _filters[f.key] = v;
        _page = 0;
      }),
      itemBuilder: (_) => [
        const PopupMenuItem(value: '', child: Text('All')),
        for (final e in options.entries) PopupMenuItem(value: e.key, child: Text(e.value)),
      ],
      child: Container(
        height: AppTheme.controlHeight,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: current == null ? AppColors.card : AppColors.blue50,
          border: Border.all(color: current == null ? AppColors.border : AppColors.blue600),
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(current == null ? f.label : '${f.label}: ${options[current]}', style: const TextStyle(fontSize: 13)),
          const Icon(Icons.expand_more, size: 18),
        ]),
      ),
    );
  }

  Widget _cards(ModuleDef m, List<Rec> rows) {
    final shown = m.fields.where((f) => f.list).skip(1).take(3).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final r in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: AppCard(
            onTap: () => _open(r),
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${r[m.titleKey]}', style: const TextStyle(fontWeight: FontWeight.w600))),
                // Call and WhatsApp straight from the list, the way a rep works from a phone.
                if (telLink(r['phone']) case final tel? when r['doNotCall'] != true) ...[
                  IconButton(tooltip: 'Call ${r[m.titleKey]}', visualDensity: VisualDensity.compact, icon: const Icon(Icons.call_outlined, size: 20, color: AppColors.green), onPressed: () {
                    web.window.open(tel, '_blank', 'noopener');
                    if (ref.read(roleProvider).write) logCall(context, ref, m.id, r);
                  }),
                  if (phoneOrEmailModules.contains(m.id))
                    IconButton(tooltip: 'WhatsApp ${r[m.titleKey]}', visualDensity: VisualDensity.compact, icon: const Icon(Icons.chat_outlined, size: 20, color: AppColors.green), onPressed: () => web.window.open(whatsAppLink(r['phone'])!, '_blank', 'noopener')),
                ],
              ]),
              if (_badge(r) case final b?) Padding(padding: const EdgeInsets.only(top: 4), child: b),
              const SizedBox(height: 6),
              Wrap(spacing: 10, runSpacing: 6, children: [for (final f in shown) valueView(context, ref, f, r[f.key], link: false)]),
            ]),
          ),
        ),
    ]);
  }

  Widget _table(ModuleDef m, List<Rec> rows) {
    final cols = m.fields.where((f) => f.list).toList();
    final ids = {for (final r in rows) r['id'] as String};
    final allChecked = ids.every(_selected.contains);
    return AppCard(
      padding: EdgeInsets.zero,
      child: LayoutBuilder(builder: (context, c) {
        final width = c.maxWidth < cols.length * 140 + 100 ? cols.length * 140.0 + 100 : c.maxWidth;
        Widget line(Widget check, List<Widget> cells, Widget end) => Row(children: [
              SizedBox(width: 48, child: check),
              for (var i = 0; i < cells.length; i++)
                Expanded(flex: i == 0 ? 2 : 1, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Align(alignment: Alignment.centerLeft, child: cells[i]))),
              SizedBox(width: 48, child: end),
            ]);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: width,
            child: Column(children: [
              Container(
                height: 44,
                color: AppTheme.tableHeaderColor,
                child: line(
                  Checkbox(value: allChecked, semanticLabel: 'Select all', onChanged: (v) => setState(() => v == true ? _selected.addAll(ids) : _selected.removeAll(ids))),
                  [
                    for (final f in cols)
                      InkWell(
                        onTap: () => setState(() {
                          _asc = _sort == f.key ? !_asc : true;
                          _sort = f.key;
                        }),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Flexible(child: Text(f.label, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSoft))),
                          if (_sort == f.key) Icon(_asc ? Icons.arrow_upward : Icons.arrow_downward, size: 14),
                        ]),
                      ),
                  ],
                  const SizedBox(),
                ),
              ),
              for (final r in rows) ...[
                const Divider(height: 1),
                InkWell(
                  onTap: () => _open(r),
                  child: SizedBox(
                    height: 52,
                    child: line(
                      Checkbox(
                        value: _selected.contains(r['id']),
                        semanticLabel: 'Select ${r[m.titleKey]}',
                        onChanged: (v) => setState(() => v == true ? _selected.add(r['id'] as String) : _selected.remove(r['id'])),
                      ),
                      [
                        for (var i = 0; i < cols.length; i++)
                          i == 0
                              ? Row(mainAxisSize: MainAxisSize.min, children: [
                                  Flexible(child: Text('${r[cols[i].key]}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
                                  if (_badge(r) case final b?) Padding(padding: const EdgeInsets.only(left: 6), child: b),
                                ])
                              : valueView(context, ref, cols[i], r[cols[i].key]),
                      ],
                      _readOnly || !ref.watch(roleProvider).write ? const SizedBox(width: 40) : PopupMenuButton<String>(
                        tooltip: 'Row actions',
                        icon: const Icon(Icons.more_vert, size: 18),
                        onSelected: (a) {
                          if (a == 'open') _open(r);
                          if (a == 'edit') showRecordForm(context, widget.module, initial: r);
                          if (a == 'delete') _delete(m, {r['id'] as String});
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(value: 'open', child: Text('Open')),
                          const PopupMenuItem(value: 'edit', child: Text('Edit')),
                          if (ref.read(roleProvider).delete) const PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ]),
          ),
        );
      }),
    );
  }
}

/// Drag a card to another column to change its status or stage.
class _Board extends ConsumerWidget {
  const _Board({required this.module, required this.rows, required this.onOpen, required this.showClosed, required this.onShowClosed});
  final ModuleDef module;
  final List<Rec> rows;
  final void Function(Rec) onOpen;

  /// Won and lost deals (converted and lost leads) are history, so their columns are hidden until asked for.
  final bool showClosed;
  final ValueChanged<bool> onShowClosed;

  static const _closed = {'opportunities': {'Won', 'Lost'}, 'leads': {'Converted', 'Lost'}};

  Future<void> _move(BuildContext context, WidgetRef ref, Rec r, String to) => changeStatus(context, ref, module.id, module.statusField!, r, to);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = module.field(module.statusField!)!;
    final amount = module.field('amount');
    final extra = module.fields.where((f) => f.list && f.key != module.statusField && f.key != 'nextStep').skip(1).take(3).toList();
    final closed = _closed[module.id] ?? const <String>{};
    final columns = [for (final s in status.options) if (showClosed || !closed.contains(s)) s];
    final isDeal = module.id == 'opportunities';
    final now = DateTime.now();
    bool thisMonth(Rec r) => r['closeDate'] is DateTime && (r['closeDate'] as DateTime).year == now.year && (r['closeDate'] as DateTime).month == now.month;
    num sum(Iterable<Rec> list) => list.fold<num>(0, (a, r) => a + ((r['amount'] as num?) ?? 0));
    final board = SizedBox(
      height: (MediaQuery.sizeOf(context).height - 300).clamp(360, 900),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final s in columns)
            Builder(builder: (context) {
              final cards = rows.where((r) => r[module.statusField] == s).toList();
              final total = amount == null ? null : sum(cards);
              final weighted = isDeal && !closed.contains(s) ? cards.fold<num>(0, (a, r) => a + ((r['amount'] as num?) ?? 0) * ((r['probability'] as num?) ?? 0) / 100) : null;
              return DragTarget<Rec>(
                onAcceptWithDetails: (d) => _move(context, ref, d.data, s),
                builder: (context, hover, _) => Container(
                  width: 264,
                  margin: const EdgeInsets.only(right: 12),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: hover.isEmpty ? AppTheme.tableHeaderColor : AppColors.blue50,
                    borderRadius: BorderRadius.circular(AppTheme.radius),
                    border: Border.all(color: hover.isEmpty ? AppColors.border : AppColors.blue600),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('${choiceLabel(s)} · ${cards.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (total != null) Text('${moneyShort(total)}${weighted == null ? '' : ' · weighted ${moneyShort(weighted)}'}', style: TextStyle(color: AppColors.textSoft, fontSize: 12.5)),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView(children: [
                        for (final r in cards)
                          Draggable<Rec>(
                            data: r,
                            feedback: Material(color: Colors.transparent, child: SizedBox(width: 244, child: _card(context, ref, r, extra, status))),
                            childWhenDragging: Opacity(opacity: 0.35, child: _card(context, ref, r, extra, status)),
                            child: _card(context, ref, r, extra, status),
                          ),
                        if (cards.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text('Drop cards here', textAlign: TextAlign.center, style: TextStyle(color: AppColors.textFaint))),
                      ]),
                    ),
                  ]),
                ),
              );
            }),
        ],
      ),
    );
    if (closed.isEmpty) return board;
    final won = rows.where((r) => r[module.statusField] == (isDeal ? 'Won' : 'Converted')).toList();
    final lost = rows.where((r) => r[module.statusField] == 'Lost').toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 16, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (isDeal) ...[
          Text('Won this month: ${moneyShort(sum(won.where(thisMonth)))} (${won.where(thisMonth).length})', style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.green)),
          Text('Lost this month: ${moneyShort(sum(lost.where(thisMonth)))} (${lost.where(thisMonth).length})', style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.red)),
        ] else
          Text('${won.length} converted · ${lost.length} lost', style: TextStyle(color: AppColors.textSoft)),
        FilterChip(label: Text(isDeal ? 'Show won and lost' : 'Show converted and lost'), selected: showClosed, onSelected: onShowClosed),
      ]),
      const SizedBox(height: 10),
      board,
    ]);
  }

  Widget _card(BuildContext context, WidgetRef ref, Rec r, List<FieldDef> extra, FieldDef status) {
    final rot = module.id == 'opportunities' ? ref.watch(rotDaysOfProvider)(r) : 0;
    // A stale deal turns red on the board, the way Pipedrive shows a rotting deal.
    final stale = module.id == 'opportunities' && isStale(r, rot);
    return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: AppCard(
          onTap: () => onOpen(r),
          padding: const EdgeInsets.all(12),
          gradient: stale ? LinearGradient(colors: [AppColors.redBg, AppColors.redBg]) : null,
          semanticLabel: stale ? '${r[module.titleKey]}, stale' : null,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Text('${r[module.titleKey]}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
              // Keyboard and touch alternative to dragging.
              SizedBox(
                width: 24,
                height: 20,
                child: PopupMenuButton<String>(
                  tooltip: 'Move ${r[module.titleKey]}',
                  padding: EdgeInsets.zero,
                  iconSize: 16,
                  icon: const Icon(Icons.swap_horiz),
                  onSelected: (v) => _move(context, ref, r, v),
                  itemBuilder: (_) => [for (final o in status.options) PopupMenuItem(value: o, child: Text(choiceLabel(o)))],
                ),
              ),
            ]),
            const SizedBox(height: 6),
            if (module.id == 'opportunities' && isOpenDeal(r)) Padding(padding: const EdgeInsets.only(bottom: 4), child: _pill(dealHealth(r, rotDays: rot).$1, dealHealth(r, rotDays: rot).$2)),
            if (stale)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('Stale: no activity for ${daysSince(r['lastTouch'])} days', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.red)),
              ),
            if (module.id == 'leads') Padding(padding: const EdgeInsets.only(bottom: 4), child: _heatPill(r)),
            if (module.id == 'opportunities' && isOpenDeal(r))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  nextStepProblem(r) == 'No next step' ? 'No next step' : '→ ${r['nextStep']}${r['nextStepDate'] == null ? '' : ' · ${dateFmt.format(r['nextStepDate'] as DateTime)}'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: nextStepProblem(r) == null ? AppColors.blue600 : AppColors.amber),
                ),
              ),
            for (final f in extra)
              if (display(ref, f, r[f.key]).isNotEmpty)
                Text(display(ref, f, r[f.key]), overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.textSoft)),
          ]),
        ),
      );
  }
}

/// Hot, Warm or Cold with the score's reasons on hover.
Widget _heatPill(Rec lead) {
  final (heat, score) = leadHeat(lead);
  final color = switch (heat) { 'Hot' => AppColors.green, 'Warm' => AppColors.amber, _ => AppColors.textFaint };
  final reasons = scoreFactors(lead).map((f) => '+${f.$2}  ${f.$1}').join('\n');
  return Tooltip(message: 'Score $score / 100${reasons.isEmpty ? '' : '\n$reasons'}', child: _pill(heat, color));
}

Widget _pill(String text, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
    );
