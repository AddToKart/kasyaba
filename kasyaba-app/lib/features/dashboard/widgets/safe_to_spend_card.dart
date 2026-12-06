import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/forecast_guidance.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../tour/tour.dart';

/// "Safe to spend until payday": one total, never a daily amount. Home and the
/// setup result show this same card.
///
/// It has three states: the total with its breakdown; ₱0 in the warning
/// colour with how much is short; and, while bills ticked during setup have no
/// amount, no number at all, because a bill without an amount would count as
/// ₱0.
class SafeToSpendCard extends StatelessWidget {
  final SafeToSpendCalculation calc;

  /// The pay per payout, for "Next payday: Dec 15 · ₱20,000.00".
  final double? payPerPayout;

  /// Bills ticked during setup that still have no amount.
  final int missingBillAmounts;
  final VoidCallback? onAddBillAmounts;
  final VoidCallback? onForgetBills;

  final bool isVisible;
  final VoidCallback? onToggleVisibility;
  final VoidCallback? onTapBreakdown;
  final VoidCallback? onExpense;
  final VoidCallback? onIncome;

  const SafeToSpendCard({
    super.key,
    required this.calc,
    this.payPerPayout,
    this.missingBillAmounts = 0,
    this.onAddBillAmounts,
    this.onForgetBills,
    this.isVisible = true,
    this.onToggleVisibility,
    this.onTapBreakdown,
    this.onExpense,
    this.onIncome,
  });

  bool get _isMissingAmounts => missingBillAmounts > 0;

  String _money(double value) =>
      isVisible ? CurrencyFormatter.format(value) : '₱ ••••••';

  String _minus(double value) =>
      isVisible ? '−${CurrencyFormatter.format(value)}' : '−₱ ••••';

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final payday = DateFormat('MMM d').format(calc.nextPayday);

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
              _header(context, payday),
              const SizedBox(height: 6),
              if (_isMissingAmounts)
                ..._missingAmounts(context)
              else ...[
                _amount(context),
                if (calc.isShort) ...[
                  const SizedBox(height: 6),
                  Text(
                    isVisible
                        ? shortMessage(calc)
                        : 'Your bills and savings are more than your cash before payday.',
                    key: const ValueKey('safe-to-spend-short'),
                    style: GoogleFonts.dmSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.danger,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Container(height: 1, color: colors.cardBorder),
                const SizedBox(height: 8),
                ..._breakdown(context),
              ],
              const SizedBox(height: 8),
              Container(height: 1, color: colors.cardBorder),
              const SizedBox(height: 10),
              Text(
                payPerPayout != null && payPerPayout! > 0
                    ? 'Next payday: $payday · ${_money(payPerPayout!)}'
                    : 'Next payday: $payday',
                key: const ValueKey('safe-to-spend-next-payday'),
                style: GoogleFonts.dmSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                ),
              ),
              if (onExpense != null && onIncome != null) ...[
                const SizedBox(height: 14),
                TourAnchor(id: TourTargets.actions, child: _actions(context)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, String payday) {
    final colors = context.kColors;
    return Row(
      children: [
        // Takes all the room beside "Breakdown"; on narrow phones the label
        // moves to a second line instead of being cut off.
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  'SAFE TO SPEND UNTIL ${payday.toUpperCase()}',
                  maxLines: 2,
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.0,
                    color: colors.textSecondary,
                  ),
                ),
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
        if (onTapBreakdown != null && !_isMissingAmounts)
          GestureDetector(
            onTap: onTapBreakdown,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Breakdown',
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

  Widget _amount(BuildContext context) {
    final colors = context.kColors;
    return SpringTouch(
      scaleDown: 0.98,
      onTap: onTapBreakdown ?? () {},
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          _money(calc.amount),
          key: const ValueKey('safe-to-spend-amount'),
          style: GoogleFonts.bricolageGrotesque(
            fontSize: 44,
            fontWeight: FontWeight.bold,
            height: 1.05,
            color: calc.isShort ? colors.danger : colors.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }

  List<Widget> _breakdown(BuildContext context) {
    final goals = calc.goalReserves.length;
    final paused = calc.pausedGoals;
    final savingsLabel = [
      'Savings${goals > 0 ? ' ($goals ${goals == 1 ? 'goal' : 'goals'})' : ''}',
      if (paused > 0) '$paused paused',
    ].join(' · ');
    return [
      _row(context, 'Cash', _money(calc.cash)),
      _row(context, 'Bills before payday', _minus(calc.billsDue)),
      _row(context, savingsLabel, _minus(calc.savings)),
      _row(context, 'Planned', _minus(calc.plannedExpenses)),
    ];
  }

  Widget _row(BuildContext context, String label, String value) {
    final colors = context.kColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.dmSans(
                fontSize: 14,
                color: colors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: GoogleFonts.dmSans(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: colors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _missingAmounts(BuildContext context) {
    final colors = context.kColors;
    final count = missingBillAmounts;
    return [
      Text(
        'Add the amounts of your $count ${count == 1 ? 'bill' : 'bills'} '
        'to see your safe-to-spend.',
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

  Widget _actions(BuildContext context) {
    final colors = context.kColors;
    return Row(
      children: [
        Expanded(
          child: SpringTouch(
            scaleDown: 0.94,
            onTap: onExpense!,
            child: Container(
              height: 54,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(27),
                border: Border.all(color: colors.secondaryBorder, width: 1.0),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ColorFiltered(
                    colorFilter: ColorFilter.mode(
                      colors.textPrimary,
                      BlendMode.srcIn,
                    ),
                    child: SvgPicture.asset(
                      'assets/images/dashboard_minus.svg',
                      width: 18,
                      height: 18,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Expense',
                    style: GoogleFonts.dmSans(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SpringTouch(
            scaleDown: 0.94,
            onTap: onIncome!,
            child: Container(
              height: 54,
              decoration: BoxDecoration(
                color: colors.primaryButton,
                borderRadius: BorderRadius.circular(27),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ColorFiltered(
                    colorFilter: ColorFilter.mode(
                      colors.onPrimaryButton,
                      BlendMode.srcIn,
                    ),
                    child: SvgPicture.asset(
                      'assets/images/dashboard_plus.svg',
                      width: 18,
                      height: 18,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Income',
                    style: GoogleFonts.dmSans(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: colors.onPrimaryButton,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
