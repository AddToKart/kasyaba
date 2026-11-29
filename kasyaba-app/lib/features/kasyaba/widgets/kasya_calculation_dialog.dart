import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/kasya_verdict.dart';

/// "How we calculate?": safe cash, daily safe spend and, when a [check] is
/// given, how the purchase compares with it.
Future<void> showKasyaCalculationDialog(
  BuildContext context, {
  required DailySafeSpendCalculation calc,
  KasyaCheck? check,
  String? purchaseLabel,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: context.kColors.scrim,
    builder: (_) => _KasyaCalculationDialog(
      calc: calc,
      check: check,
      purchaseLabel: purchaseLabel,
    ),
  );
}

class _KasyaCalculationDialog extends StatelessWidget {
  final DailySafeSpendCalculation calc;
  final KasyaCheck? check;
  final String? purchaseLabel;

  const _KasyaCalculationDialog({
    required this.calc,
    required this.check,
    required this.purchaseLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final check = this.check;
    final goalNames = calc.goalDetails.map((g) => g.title).join(', ');

    return Dialog(
      backgroundColor: colors.card,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: colors.cardBorderStrong),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'How we calculate?',
                    style: GoogleFonts.bricolageGrotesque(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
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
            _note(
              context,
              'Based on your money today, ${DateFormat('MMM d').format(DateTime.now())}.',
            ),
            _step(context, 1, 'Find your safe cash'),
            _row(context, 'Cash in wallets', _money(calc.totalLiquidBalance)),
            _row(
              context,
              'Unpaid bills before payday',
              '− ${_money(calc.unpaidBillsDue)}',
              valueColor: colors.danger,
            ),
            if (calc.plannedExpensesDue > 0)
              _row(
                context,
                'Planned expenses before payday',
                '− ${_money(calc.plannedExpensesDue)}',
                valueColor: colors.danger,
              ),
            _row(
              context,
              'Savings for ${calc.activeGoalsCount} ${calc.activeGoalsCount == 1 ? 'goal' : 'goals'}',
              '− ${_money(calc.scheduledGoalContributions)}',
              valueColor: colors.danger,
              detail: goalNames.isEmpty ? null : goalNames,
            ),
            Divider(color: colors.divider),
            _row(context, 'Safe cash', _money(calc.numerator), bold: true),
            _step(context, 2, 'Spread it until payday'),
            _row(
              context,
              'Next payday',
              DateFormat('MMM d, yyyy').format(calc.nextPayday),
              detail: 'Schedule: ${calc.paydaySchedule}',
            ),
            _row(
              context,
              'Days until payday',
              '÷ ${calc.daysUntilPayday} ${calc.daysUntilPayday == 1 ? 'day' : 'days'}',
            ),
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.successTint,
                borderRadius: BorderRadius.circular(18),
              ),
              child: _row(
                context,
                'Daily safe spend',
                _money(calc.dailySafeSpend),
                valueColor: colors.success,
                bold: true,
              ),
            ),
            if (check != null) ...[
              _step(context, 3, 'Test your purchase'),
              _row(
                context,
                purchaseLabel ?? 'This purchase',
                _money(check.costToday),
              ),
              _row(
                context,
                'Share of your safe cash',
                check.shareUsed == null
                    ? 'No safe cash'
                    : '${(check.shareUsed! * 100).round()}%',
                bold: true,
              ),
              _note(
                context,
                'Kasya: up to 50% · Medyo kasya: 51–100% · Hindi kasya: over 100%',
              ),
              const SizedBox(height: 8),
              _row(context, 'Safe cash after buying', _money(check.safeCashLeft)),
              _row(
                context,
                'New daily safe spend',
                _money(check.safePerDayAfter),
              ),
            ],
            const SizedBox(height: 14),
            _note(
              context,
              'Daily safe spend = (cash in wallets − unpaid bills and planned expenses before payday − goal savings) ÷ days until payday, never below zero.',
            ),
            const SizedBox(height: 6),
            _note(
              context,
              'These figures are calculated on your device. When you are online, our server also checks the next 12 months. If the purchase does not fit them, the answer is Hindi kasya.',
            ),
          ],
        ),
      ),
    );
  }

  static String _money(num value) => CurrencyFormatter.format(value);

  Widget _note(BuildContext context, String text) => Text(
    text,
    style: GoogleFonts.dmSans(
      fontSize: 12.5,
      height: 1.4,
      color: context.kColors.textSecondary,
    ),
  );

  Widget _step(BuildContext context, int number, String title) {
    final colors = context.kColors;
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 6),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: colors.cardBorderStrong),
            ),
            child: Text(
              '$number',
              style: GoogleFonts.dmSans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: GoogleFonts.dmSans(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    String label,
    String value, {
    String? detail,
    Color? valueColor,
    bool bold = false,
  }) {
    final colors = context.kColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: GoogleFonts.dmSans(
                    fontSize: 14,
                    fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                    color: colors.textPrimary,
                  ),
                ),
                if (detail != null) _note(context, detail),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            value,
            style: GoogleFonts.dmSans(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: valueColor ?? colors.textPrimary,
              fontFeatures: CurrencyFormatter.tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}
