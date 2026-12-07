import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../shared/widgets/formula_help.dart';
import '../../../shared/widgets/motion_components.dart';

/// "Money lasts": how many days the safe-to-spend covers at today's pace of
/// spending. Opens the money health sheet.
class MoneyLastsCard extends StatelessWidget {
  /// Null when there is no spending history to work a pace from.
  final int? days;
  final VoidCallback onTap;

  const MoneyLastsCard({super.key, required this.days, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final value = switch (days) {
      null => 'Not enough data yet',
      >= 90 => '90+ days',
      1 => '1 day',
      final d => '$d days',
    };
    return SpringTouch(
      scaleDown: 0.97,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 14, 8, 14),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: colors.cardBorder, width: 1.0),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      key: const ValueKey('money-lasts-value'),
                      style: GoogleFonts.dmSans(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                        color: days == null
                            ? colors.textSecondary
                            : colors.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Your money lasts',
                    style: GoogleFonts.dmSans(
                      fontSize: 12.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Formulas.moneyLasts,
            Icon(Icons.chevron_right_rounded, color: colors.textSecondary),
          ],
        ),
      ),
    );
  }
}
