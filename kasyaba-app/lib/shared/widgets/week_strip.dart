import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../app/theme/kasyaba_color_scheme.dart';

/// The Sunday-to-Saturday week around [anchor].
List<DateTime> weekOf(DateTime anchor) {
  final day = DateUtils.dateOnly(anchor);
  final sunday = DateTime(day.year, day.month, day.day - day.weekday % 7);
  return [
    for (var i = 0; i < 7; i++)
      DateTime(sunday.year, sunday.month, sunday.day + i),
  ];
}

/// One week of days. [highlighted] gets the filled pill and days in [marked]
/// get a dot. Without [onSelected] the strip is for display only.
class WeekStrip extends StatelessWidget {
  final DateTime anchor;
  final DateTime? highlighted;
  final Set<DateTime> marked;
  final ValueChanged<DateTime>? onSelected;

  const WeekStrip({
    super.key,
    required this.anchor,
    required this.highlighted,
    this.marked = const {},
    this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;

    return Row(
      children: [
        for (final day in weekOf(anchor))
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onSelected == null ? null : () => onSelected!(day),
              child: Semantics(
                button: onSelected != null,
                selected: DateUtils.isSameDay(day, highlighted),
                label: DateFormat('EEEE, MMMM d').format(day),
                excludeSemantics: true,
                child: Container(
                  height: 66,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: DateUtils.isSameDay(day, highlighted)
                        ? colors.primaryButton
                        : null,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        DateFormat('EEEEE').format(day),
                        style: GoogleFonts.dmSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: DateUtils.isSameDay(day, highlighted)
                              ? colors.onPrimaryButton
                              : colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${day.day}',
                        style: GoogleFonts.dmSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: DateUtils.isSameDay(day, highlighted)
                              ? colors.onPrimaryButton
                              : colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: marked.contains(day)
                              ? colors.danger
                              : Colors.transparent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
