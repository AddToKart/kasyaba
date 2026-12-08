import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/forecast_guidance.dart';
import '../../../shared/widgets/formula_examples.dart';
import '../../../shared/widgets/motion_components.dart';

/// The daily budget: what to spend today so the money lasts until payday.
/// Home and the setup result show this same card.
///
/// It has three states: the daily budget with what is spent and left today;
/// ₱0 in the warning colour with how much is short; and, while bills ticked
/// during setup have no amount, no number at all, because a bill without an
/// amount would count as ₱0.
class SafeToSpendCard extends StatelessWidget {
  final SafeToSpendCalculation calc;

  /// What was spent today, so the card can show what is left of today's
  /// budget.
  final double spentToday;

  /// Pay and payday were skipped during setup, so there is nothing to spread
  /// the money over yet.
  final bool needsPay;
  final VoidCallback? onSetPay;

  /// Bills ticked during setup that still have no amount.
  final int missingBillAmounts;
  final VoidCallback? onAddBillAmounts;
  final VoidCallback? onForgetBills;

  final bool isVisible;
  final VoidCallback? onToggleVisibility;

  /// "How?": opens how the budget is worked out.
  final VoidCallback? onTapBreakdown;

  const SafeToSpendCard({
    super.key,
    required this.calc,
    this.spentToday = 0,
    this.needsPay = false,
    this.onSetPay,
    this.missingBillAmounts = 0,
    this.onAddBillAmounts,
    this.onForgetBills,
    this.isVisible = true,
    this.onToggleVisibility,
    this.onTapBreakdown,
  });

  bool get _isMissingAmounts => missingBillAmounts > 0;

  /// Neither a number nor "How?" until the pay is known.
  bool get _hasNoNumber => _isMissingAmounts || needsPay;

  String _money(double value) =>
      isVisible ? CurrencyFormatter.format(value) : '₱ ••••••';

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final payday = DateFormat('MMM d').format(calc.nextPayday);
    final budget = calculateDailyBudget(calc, spentToday: spentToday);

    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
        child: Container(
          padding: const EdgeInsets.all(21),
          decoration: BoxDecoration(
            color: colors.cardHero,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: colors.cardBorderStrong, width: 1.0),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _header(context),
              const SizedBox(height: 6),
              if (needsPay)
                ..._needsPay(context)
              else if (_isMissingAmounts)
                ..._missingAmounts(context)
              else ...[
                _amount(context, budget),
                const SizedBox(height: 10),
                if (calc.isShort)
                  Text(
                    isVisible
                        ? shortMessage(calc)
                        : 'Your bills and savings are more than your cash before your next pay.',
                    key: const ValueKey('safe-to-spend-short'),
                    style: GoogleFonts.dmSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.danger,
                    ),
                  )
                else ...[
                  Text(
                    'Your money after bills, shared over each day until '
                    'your next pay ($payday).',
                    key: const ValueKey('safe-to-spend-daily-budget'),
                    style: GoogleFonts.dmSans(
                      fontSize: 15,
                      height: 1.4,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _todayBar(context, budget),
                ],
                const SizedBox(height: 14),
                Container(height: 1, color: colors.cardBorder),
                const SizedBox(height: 10),
                _row(context, 'Total Balance', _money(calc.cash), help: FormulaExamples.totalBalance(calc.cash)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final colors = context.kColors;
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  'DAILY BUDGET',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.0,
                    color: colors.textSecondary,
                  ),
                ),
              ),
              FormulaExamples.dailyBudget(
                calc,
                calculateDailyBudget(calc, spentToday: spentToday),
              ),
              if (onToggleVisibility != null)
                SpringTouch(
                  scaleDown: 0.85,
                  onTap: onToggleVisibility!,
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: Center(
                      child: ColorFiltered(
                        colorFilter: ColorFilter.mode(
                          colors.textSecondary,
                          BlendMode.srcIn,
                        ),
                        child: SvgPicture.asset(
                          'assets/images/dashboard_eye.svg',
                          width: 18,
                          height: 18,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (onTapBreakdown != null && !_hasNoNumber)
          GestureDetector(
            onTap: onTapBreakdown,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'How?',
                    style: GoogleFonts.dmSans(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: colors.textPrimary,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: colors.textPrimary,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _amount(BuildContext context, DailyBudget budget) {
    final colors = context.kColors;
    return SpringTouch(
      scaleDown: 0.98,
      onTap: onTapBreakdown ?? () {},
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              _money(budget.perDay),
              key: const ValueKey('safe-to-spend-amount'),
              style: GoogleFonts.bricolageGrotesque(
                fontSize: 48,
                fontWeight: FontWeight.bold,
                height: 1.05,
                color: calc.isShort ? colors.danger : colors.textPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '/ day',
              style: GoogleFonts.dmSans(
                fontSize: 18,
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Today's spending against the daily budget.
  Widget _todayBar(BuildContext context, DailyBudget budget) {
    final colors = context.kColors;
    final over = budget.over > 0;
    final style = GoogleFonts.dmSans(
      fontSize: 14,
      color: colors.textSecondary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            key: const ValueKey('safe-to-spend-today-bar'),
            value: budget.usedShare,
            minHeight: 8,
            backgroundColor: colors.secondaryBorder.withValues(alpha: 0.3),
            color: over ? colors.danger : colors.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text('Spent today ${_money(budget.spentToday)}', style: style),
            ),
            Text(
              over ? '${_money(budget.over)} over' : '${_money(budget.left)} left',
              key: const ValueKey('safe-to-spend-left-today'),
              style: style.copyWith(color: over ? colors.danger : null),
            ),
            FormulaExamples.leftToday(budget),
          ],
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    String label,
    String value, {
    Widget? help,
  }) {
    final colors = context.kColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Flexible(
            child: Text(
              label,
              style: GoogleFonts.dmSans(
                fontSize: 15,
                color: colors.textSecondary,
              ),
            ),
          ),
          ?help,
          const SizedBox(width: 12),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                style: GoogleFonts.dmSans(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: colors.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _needsPay(BuildContext context) {
    final colors = context.kColors;
    return [
      Text(
        'Add your pay and when you get it to see your daily budget.',
        key: const ValueKey('safe-to-spend-needs-pay'),
        style: GoogleFonts.dmSans(
          fontSize: 16,
          height: 1.35,
          fontWeight: FontWeight.w600,
          color: colors.textPrimary,
        ),
      ),
      const SizedBox(height: 12),
      if (onSetPay != null)
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: onSetPay,
            style: FilledButton.styleFrom(
              backgroundColor: colors.primaryButton,
              foregroundColor: colors.onPrimaryButton,
              minimumSize: const Size.fromHeight(48),
              shape: const StadiumBorder(),
            ),
            child: Text(
              'Set up my pay',
              style: GoogleFonts.dmSans(
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      const SizedBox(height: 14),
      Container(height: 1, color: colors.cardBorder),
      const SizedBox(height: 10),
      _row(context, 'Total Balance', _money(calc.cash), help: FormulaExamples.totalBalance(calc.cash)),
    ];
  }

  List<Widget> _missingAmounts(BuildContext context) {
    final colors = context.kColors;
    final count = missingBillAmounts;
    return [
      Text(
        'Add the amounts of your $count ${count == 1 ? 'bill' : 'bills'} '
        'to see your daily budget.',
        key: const ValueKey('safe-to-spend-missing-amounts'),
        style: GoogleFonts.dmSans(
          fontSize: 16,
          height: 1.35,
          fontWeight: FontWeight.w600,
          color: colors.textPrimary,
        ),
      ),
      const SizedBox(height: 12),
      if (onAddBillAmounts != null)
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: onAddBillAmounts,
            style: FilledButton.styleFrom(
              backgroundColor: colors.primaryButton,
              foregroundColor: colors.onPrimaryButton,
              minimumSize: const Size.fromHeight(48),
              shape: const StadiumBorder(),
            ),
            child: Text(
              'Add bill amounts',
              style: GoogleFonts.dmSans(
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      if (onForgetBills != null)
        Center(
          child: TextButton(
            onPressed: onForgetBills,
            child: Text(
              'I no longer pay these bills',
              style: GoogleFonts.dmSans(
                fontSize: 13,
                color: colors.textSecondary,
              ),
            ),
          ),
        ),
    ];
  }
}
