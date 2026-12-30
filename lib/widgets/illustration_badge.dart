import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/theme/app_colors.dart';

/// A small hand-built "3D" illustration tile: a tilted back plate, a glossy
/// gradient front plate with a soft coloured shadow, a white glyph with its
/// own drop shadow and a little sparkle. Drawn entirely in Flutter, so it
/// takes any [color] and scales with [size].
class IllustrationBadge extends StatelessWidget {
  const IllustrationBadge({super.key, required this.icon, required this.color, this.size = 52, this.art});

  final IconData icon;
  final Color color;
  final double size;

  /// Name of a drawn illustration (`assets/illustrations/icons/<art>.svg`). When null it is looked up from [icon];
  /// with no illustration for either, the glossy glyph tile below is drawn instead.
  final String? art;

  /// Illustrations for the glyphs the stat / summary cards pass in.
  static final Map<int, String> _byIcon = {
    Icons.check.codePoint: 'present',
    Icons.close.codePoint: 'absent',
    Icons.groups_outlined.codePoint: 'employees',
    Icons.calendar_today_outlined.codePoint: 'leave',
    Icons.event_outlined.codePoint: 'leave',
    Icons.event_note_outlined.codePoint: 'plan',
    Icons.work_outline.codePoint: 'timesheet',
    Icons.attach_money.codePoint: 'payslip',
    Icons.fact_check_outlined.codePoint: 'approvals',
    Icons.inbox_outlined.codePoint: 'approvals',
    Icons.access_time_outlined.codePoint: 'overtime',
    Icons.how_to_reg_outlined.codePoint: 'present',
    Icons.description_outlined.codePoint: 'doc',
    Icons.assignment_outlined.codePoint: 'workentry',
    // CRM figures.
    Icons.stacked_line_chart.codePoint: 'chart',
    Icons.insights_outlined.codePoint: 'chart',
    Icons.balance_outlined.codePoint: 'donut',
    Icons.percent.codePoint: 'donut',
    Icons.emoji_events_outlined.codePoint: 'payroll',
    Icons.price_check.codePoint: 'payslip',
    Icons.account_balance_wallet_outlined.codePoint: 'payslip',
    Icons.person_outline.codePoint: 'starperson',
    Icons.person_add_alt_outlined.codePoint: 'recruit',
    Icons.warning_amber_outlined.codePoint: 'risk',
    Icons.error_outline.codePoint: 'risk',
    Icons.timer_outlined.codePoint: 'overtime',
    Icons.verified_outlined.codePoint: 'shield',
    Icons.support_agent_outlined.codePoint: 'shield',
    Icons.sentiment_satisfied_alt_outlined.codePoint: 'starperson',
    Icons.track_changes.codePoint: 'performance',
    Icons.apartment_outlined.codePoint: 'store',
    Icons.people_outline.codePoint: 'employees',
    Icons.mail_outline.codePoint: 'envelope',
    Icons.event_available_outlined.codePoint: 'chatcal',
    Icons.task_alt.codePoint: 'approvals',
    Icons.view_kanban_outlined.codePoint: 'kanban',
    Icons.campaign_outlined.codePoint: 'chatcal',
    Icons.flag_outlined.codePoint: 'milestone',
  };

  @override
  Widget build(BuildContext context) {
    final name = art ?? _byIcon[icon.codePoint];
    if (name != null) {
      // A drawn illustration: slightly larger than its slot, so the art (which has its own soft shadow) fills the tile.
      return ExcludeSemantics(
        child: SizedBox(
          width: size,
          height: size,
          child: OverflowBox(
            maxWidth: size * 1.22,
            maxHeight: size * 1.22,
            child: SvgPicture(SvgAssetLoader('assets/illustrations/icons/$name.svg', colorMapper: AppColors.isDark ? const _IconDarkColors() : null), width: size * 1.22, height: size * 1.22),
          ),
        ),
      );
    }
    final hsl = HSLColor.fromColor(color);
    final light = hsl.withLightness((hsl.lightness + 0.16).clamp(0.0, 0.85)).toColor();
    final deep = hsl.withLightness((hsl.lightness - 0.06).clamp(0.15, 1.0)).toColor();
    final r = size * 0.3;
    final plate = size * 0.84;
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            // Back plate, tilted: gives the tile its stacked, sticker feel.
            Transform.translate(
              offset: Offset(size * 0.07, -size * 0.05),
              child: Transform.rotate(
                angle: 0.22,
                child: Container(
                  width: plate,
                  height: plate,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(r),
                  ),
                ),
              ),
            ),
            // Front plate.
            Container(
              width: plate,
              height: plate,
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [light, deep]),
                borderRadius: BorderRadius.circular(r),
                boxShadow: [
                  BoxShadow(color: color.withValues(alpha: 0.38), blurRadius: size * 0.3, offset: Offset(0, size * 0.12)),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(r),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Gloss: a soft white sweep across the top.
                    Positioned(
                      left: -plate * 0.1,
                      right: -plate * 0.1,
                      top: -plate * 0.35,
                      height: plate * 0.75,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(plate),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.white.withValues(alpha: 0.42), Colors.white.withValues(alpha: 0.02)],
                          ),
                        ),
                      ),
                    ),
                    Icon(
                      icon,
                      size: plate * 0.5,
                      color: Colors.white,
                      shadows: [Shadow(color: Colors.black.withValues(alpha: 0.22), blurRadius: 4, offset: const Offset(0, 2))],
                    ),
                  ],
                ),
              ),
            ),
            // Sparkle.
            Positioned(
              right: size * 0.02,
              top: size * 0.04,
              child: Container(
                width: size * 0.13,
                height: size * 0.13,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.85), shape: BoxShape.circle),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dark mode for the drawn icons: their paper, board and calendar surfaces are
/// white-to-pale, which glows on a dark tile. Swaps those for dark surfaces
/// (in step with the larger illustrations' dark set) and lifts the pale lines
/// drawn on them; accent colours, skin tones, ticks and clock faces (solid
/// white fills) stay as drawn.
class _IconDarkColors extends ColorMapper {
  const _IconDarkColors();

  static const Map<int, int> _map = {
    0xFFE9EDFA: 0xFF2B3550, // paper gradient end
    0xFFE9EFFE: 0xFF2B3550,
    0xFFDCE8FF: 0xFF34446E,
    0xFFDCE2F3: 0xFF53618A, // paper edge
    0xFFC8D5FC: 0xFF7189CF, // lines on paper
    0xFFE0E8FD: 0xFF5A6E9E,
    0xFFC9D1E8: 0xFF65739A,
    0xFFEFF0FE: 0xFF36425F, // cells
    0xFFEDE8FF: 0xFF463F75,
    0xFFB8C1DA: 0xFF5E6B8E,
    0xFFD5CAFE: 0xFF6B5CB8,
    0xFFFFF3C7: 0xFF5A4E2E,
    0xFFFCE5BF: 0xFF5A4A30,
  };

  @override
  Color substitute(String? id, String elementName, String attributeName, Color color) {
    final argb = color.toARGB32();
    // White gradient stops are paper; white fills / strokes are ticks, rings and clock faces.
    if (argb == 0xFFFFFFFF) return attributeName == 'stop-color' ? const Color(0xFF3C4866) : color;
    final mapped = _map[argb];
    return mapped == null ? color : Color(mapped);
  }
}
