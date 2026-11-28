import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';

/// What the popup's footer links ask Home to do next.
enum SafeSpendAction { safetyBuffer, fullFormula }

/// "How your ₱396 is worked out", opened from the safe-to-spend card.
Future<SafeSpendAction?> showSafeSpendDialog(
  BuildContext context,
  DailySafeSpendCalculation calc,
) {
  return showDialog<SafeSpendAction>(
    context: context,
    barrierColor: context.kColors.scrim,
    builder: (_) => _SafeSpendDialog(calc: calc),
  );
}

class _SafeSpendDialog extends StatelessWidget {
  final DailySafeSpendCalculation calc;

  const _SafeSpendDialog({required this.calc});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final left = calc.numerator;
    final days = calc.daysUntilPayday;
    final until = DateFormat('MMM d').format(calc.nextPayday);
    final muted = GoogleFonts.dmSans(
      fontSize: 13,
      color: colors.textSecondary,
    );
    TextStyle strong(double size, [Color? color]) => GoogleFonts.dmSans(
      fontSize: size,
      fontWeight: FontWeight.w700,
      color: color ?? colors.textPrimary,
      fontFeatures: CurrencyFormatter.tabularFigures,
    );

    // What is left, then each amount set aside, as shares of the balance.
    final parts = <(double, Color)>[
      (left > 0 ? left : 0, colors.success),
      (calc.scheduledGoalContributions, colors.icon),
      (calc.unpaidBillsDue, colors.secondaryBorder),
      (calc.plannedExpensesDue, colors.warning),
    ].where((part) => part.$1 > 0).toList();
    final total = parts.fold<double>(0, (sum, part) => sum + part.$1);

    Widget row(String label, String value, {Color? dot, bool bold = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              if (dot != null) ...[
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  label,
                  style: bold
                      ? strong(14.5)
                      : muted.copyWith(fontSize: 14),
                ),
              ),
              const SizedBox(width: 8),
              Text(value, style: strong(14.5)),
            ],
          ),
        );

    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
      child: Dialog(
        backgroundColor: colors.card,
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: colors.cardBorderStrong),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'How your ${CurrencyFormatter.format(calc.dailySafeSpend)} is worked out',
                        style: GoogleFonts.bricolageGrotesque(
                          fontSize: 20,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: colors.textPrimary),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Based on your balance today, ${DateFormat('MMM d').format(DateTime.now())}.',
                style: muted,
              ),
              const SizedBox(height: 14),
              if (total > 0)
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    height: 12,
                    child: Row(
                      children: [
                        for (var i = 0; i < parts.length; i++) ...[
                          if (i > 0) const SizedBox(width: 2),
                          Expanded(
                            flex: (parts[i].$1 / total * 1000).round().clamp(
                              1,
                              1000,
                            ),
                            child: ColoredBox(color: parts[i].$2),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              row(
                'Total balance',
                CurrencyFormatter.format(calc.totalLiquidBalance),
                bold: true,
              ),
              row(
                'Set aside for goals',
                '−${CurrencyFormatter.format(calc.scheduledGoalContributions)}',
                dot: colors.icon,
              ),
              row(
                'Bills due before payday',
                '−${CurrencyFormatter.format(calc.unpaidBillsDue)}',
                dot: colors.secondaryBorder,
              ),
              row(
                'Planned expenses',
                '−${CurrencyFormatter.format(calc.plannedExpensesDue)}',
                dot: colors.warning,
              ),
              Divider(color: colors.divider),
              row('Left to spend', CurrencyFormatter.format(left)),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Divided over $days ${days == 1 ? 'day' : 'days'}',
                        style: muted.copyWith(fontSize: 14),
                      ),
                    ),
                    Text('until $until', style: muted),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.textSecondary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: colors.cardBorderStrong),
                ),
                child: Row(
                  children: [
                    Text('Safe to spend', style: strong(14.5)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${CurrencyFormatter.format(calc.dailySafeSpend)} / day',
                            style: GoogleFonts.bricolageGrotesque(
                              fontSize: 21,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (left < 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Bills, goals and planned expenses need ${CurrencyFormatter.format(-left)} more than you have, so nothing is safe to spend yet.',
                    style: muted.copyWith(color: colors.danger),
                  ),
                ),
              const SizedBox(height: 6),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(
                      context,
                    ).pop(SafeSpendAction.fullFormula),
                    child: Text('See the full formula', style: strong(13)),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(
                      context,
                    ).pop(SafeSpendAction.safetyBuffer),
                    child: Text('Safety buffer ›', style: strong(13)),
                  ),
                ],
              ),
              Text(
                'Calculated on your device.',
                textAlign: TextAlign.center,
                style: muted.copyWith(fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
