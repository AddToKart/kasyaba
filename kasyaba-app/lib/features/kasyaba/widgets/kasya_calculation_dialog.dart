import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/kasya_verdict.dart';

/// "How we calculate?": money after bills until payday and, when a [check] is
/// given, how the purchase compares with it. For an installment, [room] is the
/// monthly check its monthly payment must also pass.
Future<void> showKasyaCalculationDialog(
  BuildContext context, {
  required SafeToSpendCalculation calc,
  KasyaCheck? check,
  String? purchaseLabel,
  MonthlyRoom? room,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: context.kColors.scrim,
    builder: (_) => _KasyaCalculationDialog(
      calc: calc,
      check: check,
      purchaseLabel: purchaseLabel,
      room: room,
    ),
  );
}

class _KasyaCalculationDialog extends StatelessWidget {
  final SafeToSpendCalculation calc;
  final KasyaCheck? check;
  final String? purchaseLabel;
  final MonthlyRoom? room;

  const _KasyaCalculationDialog({
    required this.calc,
    required this.check,
    required this.purchaseLabel,
    required this.room,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final check = this.check;
    final goalNames = calc.goalReserves.map((g) => g.title).join(', ');
    final room = this.room;
    final payday = DateFormat('MMM d').format(calc.nextPayday);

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
            _step(context, 1, 'Money after bills until $payday'),
            _row(context, 'Cash', _money(calc.cash)),
            _row(
              context,
              'Bills due by your next pay',
              '− ${_money(calc.billsDue)}',
              valueColor: colors.danger,
            ),
            _row(
              context,
              [
                'Savings for this pay',
                if (calc.pausedGoals > 0) '${calc.pausedGoals} paused',
              ].join(' · '),
              '− ${_money(calc.savings)}',
              valueColor: colors.danger,
              detail: goalNames.isEmpty ? null : goalNames,
            ),
            _note(
              context,
              '${_money(calc.cash)} − ${_money(calc.billsDue)} − '
              '${_money(calc.savings)} − ${_money(calc.plannedExpenses)}',
            ),
            _row(
              context,
              'Planned expenses before your next pay',
              '− ${_money(calc.plannedExpenses)}',
              valueColor: colors.danger,
            ),
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: calc.isShort ? colors.dangerTint : colors.successTint,
                borderRadius: BorderRadius.circular(18),
              ),
              child: _row(
                context,
                'Money after bills',
                _money(calc.amount),
                valueColor: calc.isShort ? colors.danger : colors.success,
                bold: true,
                detail: calc.isShort
                    ? 'Short by ${_money(calc.shortBy)}'
                    : null,
              ),
            ),
            if (check != null) ...[
              _step(context, 2, 'Test your purchase'),
              _row(
                context,
                purchaseLabel ?? 'This purchase',
                _money(check.costToday),
              ),
              _row(
                context,
                'Percent used',
                check.percentUsed == null
                    ? 'Nothing left after bills'
                    : '${check.percentUsed}%',
                bold: true,
                detail: check.percentUsed == null
                    ? 'Nothing is left after bills.'
                    : '${_money(check.costToday)} ÷ ${_money(calc.amount)} × 100 = '
                          '${(CurrencyFormatter.toCentavos(check.costToday) * 100 / CurrencyFormatter.toCentavos(calc.amount)).toStringAsFixed(2)}%',
              ),
              _note(
                context,
                'Kasya: 50% or less · Medyo kasya: over 50% up to 100% · Hindi kasya: over 100%, or nothing left after bills',
              ),
              const SizedBox(height: 8),
              _row(context, 'Left after buying', _money(check.safeCashLeft)),
            ],
            if (room != null) ...[
              _step(context, 3, 'Monthly check'),
              _row(
                context,
                'Pay in the lowest-paid month',
                _money(room.lowestMonthPay),
                detail:
                    '${room.lowestPaydays} ${room.lowestPaydays == 1 ? 'pay' : 'pays'} × ${_money(room.payPerPayout)}',
              ),
              _row(
                context,
                'Monthly bills',
                '− ${_money(room.monthlyBills)}',
                valueColor: colors.danger,
              ),
              _row(
                context,
                'Monthly goal savings',
                '− ${_money(room.goalSavings)}',
                valueColor: colors.danger,
              ),
              Divider(color: colors.divider),
              _row(
                context,
                'Free money each month',
                _money(room.room),
                bold: true,
                detail:
                    '${_money(room.lowestMonthPay)} − ${_money(room.monthlyBills)} − ${_money(room.goalSavings)}',
              ),
              _note(
                context,
                'The monthly payment ÷ free money each month works like the first check: 50% or less is Kasya, up to 100% is Medyo kasya, over 100% is Hindi kasya. The final answer is the lower of the two checks.',
              ),
            ],
            const SizedBox(height: 14),
            _note(
              context,
              'Money after bills = cash − bills due by your next pay − savings for this pay − planned expenses before your next pay. It is one total until your next pay, never divided by days.',
            ),
            const SizedBox(height: 6),
            _note(context, 'These figures are calculated on your device.'),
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
