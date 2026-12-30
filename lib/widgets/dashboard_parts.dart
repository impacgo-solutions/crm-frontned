import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import 'illustration_badge.dart';
import 'page_header.dart';
import 'responsive_grid.dart';
import 'section_card.dart';

/// The pieces the HRMS dashboard is built from, so CRM Home reads the same: the greeting hero, cards with a clickable
/// header, rows with an illustrated badge, section titles and module tiles.

Widget _heroCircle(double d, Color c, double a) => Container(
      width: d,
      height: d,
      decoration: BoxDecoration(shape: BoxShape.circle, color: c.withValues(alpha: a)),
    );

/// The page's focal card: the greeting on a soft brand-tinted gradient with faint circles behind it.
class DashboardHero extends StatelessWidget {
  const DashboardHero({super.key, required this.title, this.subtitle, this.actions = const []});

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: AppCard(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: AppColors.isDark
              ? [AppColors.blue100, AppColors.indigoBg, AppColors.card]
              : const [Color(0xFFE6EDFF), Color(0xFFF1F0FF), Color(0xFFFFFFFF)],
        ),
        padding: EdgeInsets.zero,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          child: Stack(
            children: [
              Positioned(right: -50, top: -70, child: _heroCircle(240, AppColors.indigo, 0.10)),
              Positioned(right: 190, bottom: -90, child: _heroCircle(180, AppColors.blue500, 0.08)),
              Positioned(left: -40, bottom: -60, child: _heroCircle(120, AppColors.purple, 0.06)),
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 26, 28, 2),
                child: PageHeader(title: title, subtitle: subtitle, actions: actions),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A card with the standard 52 px header; [onTap] makes the header open the screen behind it (with a chevron).
class DashboardCard extends StatelessWidget {
  const DashboardCard({super.key, required this.title, this.hint, required this.child, this.padding = const EdgeInsets.fromLTRB(20, 8, 20, 16), this.onTap, this.trailing});

  final String title;
  final String? hint;
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHeader(title: title, hint: hint, onTap: onTap, trailing: trailing),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// One row of a dashboard list: an illustrated badge, a title and a line under it, and an optional action on the right.
class ActivityTile extends StatelessWidget {
  const ActivityTile({super.key, required this.icon, required this.color, required this.title, required this.subtitle, this.onTap, this.trailing, this.art, this.last = false});

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final String? art;

  /// No divider under the last row.
  final bool last;

  @override
  Widget build(BuildContext context) {
    final row = Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: AppColors.border))),
      child: Row(
        children: [
          IllustrationBadge(icon: icon, color: color, art: art, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: AppColors.textFaint)),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!] else if (onTap != null) Icon(Icons.chevron_right, size: 16, color: AppColors.textFaint),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(8), child: row);
  }
}

/// A heading between groups of cards.
class SectionTitleText extends StatelessWidget {
  const SectionTitleText(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 28, bottom: 16),
        child: Text(text, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: AppColors.text)),
      );
}

/// One module tile: its badge and name, then a few shortcuts into it.
class ModuleTileDef {
  const ModuleTileDef(this.route, this.title, this.icon, this.color, this.art, this.links);
  final String route;
  final String title;
  final IconData icon;
  final Color color;
  final String art;

  /// Label -> route.
  final Map<String, String> links;
}

/// HRMS's "Core Modules" grid: a card per module with shortcuts.
class ModuleTileGrid extends StatelessWidget {
  const ModuleTileGrid({super.key, required this.tiles, required this.go});
  final List<ModuleTileDef> tiles;
  final void Function(String route) go;

  @override
  Widget build(BuildContext context) {
    return ResponsiveGrid(
      columns: 3,
      minItemWidth: 250,
      equalHeight: true,
      children: [
        for (final m in tiles)
          AppCard(
            onTap: () => go(m.route),
            semanticLabel: 'Open ${m.title}',
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [
                  IllustrationBadge(icon: m.icon, color: m.color, art: m.art, size: 50),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: -0.2, height: 1.25, color: AppColors.text)),
                  ),
                  Icon(Icons.arrow_forward_rounded, size: 18, color: AppColors.textFaint),
                ]),
                const SizedBox(height: 12),
                Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 8),
                for (final l in m.links.entries)
                  InkWell(
                    onTap: () => go(l.value),
                    borderRadius: BorderRadius.circular(8),
                    hoverColor: m.color.withValues(alpha: 0.07),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                      child: Row(children: [
                        Container(width: 6, height: 6, margin: const EdgeInsets.only(right: 10), decoration: BoxDecoration(color: m.color.withValues(alpha: 0.55), shape: BoxShape.circle)),
                        Expanded(child: Text(l.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.textSoft))),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
