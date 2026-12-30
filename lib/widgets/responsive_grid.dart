import 'package:flutter/material.dart';

import '../core/theme/breakpoints.dart';
import 'stat_card.dart';

/// Ported from app.js `.grid.g-2/g-3/g-4/g-5/g-6` + the `@media (max-width:1200px)`
/// collapse rule (g-6/g-5 -> 3 cols, g-4 -> 2 cols under 1200px).
class ResponsiveGrid extends StatelessWidget {
  final int columns;
  final int? collapsedColumns;
  final List<Widget> children;
  final double spacing;
  final double collapseBreakpoint;

  /// Columns below [kPhoneBreakpoint]. Defaults to 1, except a grid made
  /// only of [StatCard]s, which shows 2 compact cards per row on phones
  /// (one huge card per row pushed all real content off-screen).
  final int? phoneColumns;

  /// Cards in the same row are stretched to the tallest one (for grids of
  /// cards, so the bottom edges line up). Off for form-field grids.
  final bool equalHeight;

  /// Auto-fit: as many columns (up to [columns]) as fit with each cell at
  /// least this wide; the rest wraps to the next row, balanced (6 cards that
  /// don't fit in one row become 3 + 3, not 5 + 1).
  final double? minItemWidth;

  const ResponsiveGrid({
    super.key,
    required this.columns,
    this.collapsedColumns,
    required this.children,
    this.spacing = 16,
    this.collapseBreakpoint = kGridCollapseWide,
    this.phoneColumns,
    this.equalHeight = false,
    this.minItemWidth,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Hard floor at phone widths: force a single column regardless of
        // what the call site requested. Many grids across the app never
        // needed a `collapsedColumns` in the desktop-only source, so without
        // this floor a 2-3 column grid squeezes cells down to near-nothing
        // on a real phone and overflows every time.
        // A grid made only of stat cards auto-fits and equalises heights by default.
        final allStat = children.length > 1 && children.every((c) => c is StatCard);
        final minW = minItemWidth ?? (allStat ? 224.0 : null);
        final stretch = equalHeight || allStat;
        int cols;
        final phone = constraints.maxWidth < kPhoneBreakpoint;
        final gap = phone ? (spacing > 10 ? 10.0 : spacing) : spacing;
        if (phone) {
          cols = phoneColumns ??
              (children.length > 1 && children.every((c) => c is StatCard) ? 2 : 1);
        } else if (minW != null) {
          final fit = ((constraints.maxWidth + gap) / (minW + gap)).floor().clamp(1, columns);
          final n = children.isEmpty ? 1 : children.length;
          final rows = (n / fit).ceil();
          cols = (n / rows).ceil();
        } else if (constraints.maxWidth < collapseBreakpoint) {
          cols = collapsedColumns ?? columns;
        } else {
          cols = columns;
        }
        cols = cols.clamp(1, children.isEmpty ? 1 : 999);
        final effectiveCols = cols < 1 ? 1 : cols;
        final itemWidth =
            (constraints.maxWidth - gap * (effectiveCols - 1)) /
            effectiveCols;
        if (stretch && children.every((c) => c is! ResponsiveGridRow)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i += effectiveCols) ...[
                if (i > 0) SizedBox(height: gap),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var j = 0; j < effectiveCols; j++) ...[
                        if (j > 0) SizedBox(width: gap),
                        SizedBox(
                          width: itemWidth,
                          child: i + j < children.length ? children[i + j] : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        }
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: children
              .map((c) => c is ResponsiveGridRow
                  // Starts a new row and keeps its fields together, on the
                  // same column widths as the rest of the grid.
                  ? SizedBox(
                      width: constraints.maxWidth,
                      child: Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [for (final f in c.children) SizedBox(width: itemWidth, child: f)],
                      ),
                    )
                  : SizedBox(width: itemWidth, child: c))
              .toList(),
        );
      },
    );
  }
}


/// A [ResponsiveGrid] child that begins a new row and keeps [children]
/// side by side (in order, one grid column each) -- for fields that belong
/// together, e.g. Date of Joining -> Internship Period -> End Date. Outside a
/// ResponsiveGrid it simply lays them out in a Wrap.
class ResponsiveGridRow extends StatelessWidget {
  final List<Widget> children;
  const ResponsiveGridRow({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Wrap(spacing: 16, runSpacing: 16, children: children);
}
