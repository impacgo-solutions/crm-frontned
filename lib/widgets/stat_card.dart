import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/breakpoints.dart';
import 'illustration_badge.dart';
import 'section_card.dart';

/// Meaning of a stat card's trend chip -- its colour follows the meaning,
/// never the direction: green good, amber needs attention, red a problem,
/// grey neutral / zero / informational.
enum StatTone { good, warning, bad, neutral }

/// Ported from app.js stat-card markup (used on Dashboard, Attendance Reports,
/// Payroll, Leave "Apply Leave" balances, etc).
///
/// Compact (~88 px): icon + label on one row, the figure below with an
/// optional trend chip beside it. Clickable cards lift on hover.
class StatCard extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final Color iconFg;
  final String value;
  final String label;
  final String? trend;

  /// Legacy: true = good (green), false = problem (red). Prefer [tone].
  final bool trendUp;

  /// Colour of the trend chip; overrides [trendUp] when set.
  final StatTone? tone;

  /// Drill-down to the records behind this figure (see routing/nav_intent
  /// `drillDown`). Null = not clickable (no destination / no access).
  final VoidCallback? onTap;

  /// Name of the drawn illustration for this metric (see IllustrationBadge); null = picked from [icon].
  final String? art;

  const StatCard({
    super.key,
    required this.icon,
    required this.iconBg,
    required this.iconFg,
    required this.value,
    required this.label,
    this.trend,
    this.trendUp = true,
    this.tone,
    this.onTap,
    this.art,
  });

  StatTone get _tone {
    final t = tone ?? (trendUp ? StatTone.good : StatTone.bad);
    // A warning or problem chip on a zero ("0% attendance") is calm grey: nothing needs attention, so red and amber keep their meaning.
    if ((t == StatTone.warning || t == StatTone.bad) && isZeroFigure(value)) return StatTone.neutral;
    return t;
  }

  /// True for a figure that is zero: "0", "₹0", "0%", "0 / 0" (not "—" or text without digits).
  static bool isZeroFigure(String v) {
    final digits = v.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.isNotEmpty && RegExp(r'^0+$').hasMatch(digits);
  }

  @override
  Widget build(BuildContext context) {
    // Phones show two cards per row (ResponsiveGrid), so everything is a
    // notch tighter there.
    final compact = context.isPhone;
    final (chipFg, chipBg) = switch (_tone) {
      StatTone.good => (AppColors.green, AppColors.greenBg),
      StatTone.warning => (AppColors.amber, AppColors.amberBg),
      StatTone.bad => (AppColors.red, AppColors.redBg),
      StatTone.neutral => (AppColors.textSoft, AppColors.bg),
    };

    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      // a long label wraps to a second line instead of being cut ("Needs ac…" on a phone)
      decoration: BoxDecoration(color: chipBg, borderRadius: BorderRadius.circular(12)),
      child: Text(
        trend ?? '',
        overflow: TextOverflow.ellipsis,
        maxLines: 2,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: chipFg),
      ),
    );

    final badge = IllustrationBadge(icon: icon, color: iconFg, art: art, size: compact ? 46 : 60);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: compact ? 13 : 14, fontWeight: FontWeight.w500, color: AppColors.textSoft),
        ),
        const SizedBox(height: 4),
        // Large values (e.g. ₹1,23,45,678) shrink to fit the card.
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: TextStyle(
              fontSize: compact ? 22 : 28,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              height: 1.15,
              color: AppColors.text,
            ),
          ),
        ),
        if (trend != null) ...[
          const SizedBox(height: 6),
          Align(alignment: Alignment.centerLeft, child: chip),
        ],
      ],
    );
    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        badge,
        SizedBox(width: compact ? 10 : 14),
        if (!compact) ...[
          Container(width: 1, height: 54, color: AppColors.border),
          const SizedBox(width: 14),
        ],
        Expanded(child: text),
      ],
    );

    return AppCard(
      onTap: onTap,
      semanticLabel: onTap == null ? null : 'View $label',
      padding: compact ? const EdgeInsets.fromLTRB(12, 12, 12, 12) : const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: content,
    );
  }
}
