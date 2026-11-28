import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/calendar_day.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../tour/tour.dart';

class HeroSafeSpendCard extends StatelessWidget {
  final double totalBalance;
  final DailySafeSpendCalculation safeSpendCalc;
  final bool isVisible;
  final VoidCallback onToggleVisibility;
  final VoidCallback onExpense;
  final VoidCallback onIncome;
  final VoidCallback onTapBreakdown;

  /// Today's limit and everyday spending; the whole limit is left when null.
  final TodayAllowance? today;

  const HeroSafeSpendCard({
    this.today,
    super.key,
    required this.totalBalance,
    required this.safeSpendCalc,
    required this.isVisible,
    required this.onToggleVisibility,
    required this.onExpense,
    required this.onIncome,
    required this.onTapBreakdown,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final formattedDaily = isVisible
        ? CurrencyFormatter.format(safeSpendCalc.dailySafeSpend)
        : '₱ ••••••';
    final formattedTotal = isVisible
        ? CurrencyFormatter.format(totalBalance)
        : '₱ ••••••';
    final formattedPayday = DateFormat(
      'MMM d',
    ).format(safeSpendCalc.nextPayday);
    final allowance =
        today ??
        TodayAllowance(limit: safeSpendCalc.dailySafeSpend, spent: 0);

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
              // Label, visibility toggle and the breakdown link
              Row(
                children: [
                  // Takes all the room beside "Breakdown"; on narrow phones the
                  // label moves to a second line instead of being cut off.
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            'SAFE TO SPEND TODAY',
                            maxLines: 2,
                            style: GoogleFonts.dmSans(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.0,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                  SpringTouch(
                    scaleDown: 0.85,
                    onTap: onToggleVisibility,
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
              ),
              const SizedBox(height: 6),

              // Daily Safe Spend Amount Row
              SpringTouch(
                scaleDown: 0.98,
                onTap: onTapBreakdown,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          formattedDaily,
                          style: GoogleFonts.bricolageGrotesque(
                            fontSize: 44,
                            fontWeight: FontWeight.bold,
                            height: 1.05,
                            color: colors.textPrimary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      ' / day',
                      style: GoogleFonts.dmSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),

              // Subtext: For the next X days, until [date] payday
              Text(
                'For the next ${daysPhrase(safeSpendCalc.daysUntilPayday)}, until $formattedPayday payday',
                style: GoogleFonts.dmSans(
                  fontSize: 15,
                  fontWeight: FontWeight.normal,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: allowance.limit > 0
                      ? (allowance.spent / allowance.limit).clamp(0.0, 1.0)
                      : (allowance.spent > 0 ? 1.0 : 0.0),
                  minHeight: 8,
                  backgroundColor: colors.textSecondary.withValues(alpha: 0.2),
                  color: allowance.left < -0.005
                      ? colors.danger
                      : colors.primaryButton,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isVisible
                          ? 'Spent today ${CurrencyFormatter.format(allowance.spent)}'
                          : 'Spent today ••••',
                      style: GoogleFonts.dmSans(
                        fontSize: 12.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  Text(
                    !isVisible
                        ? '•••• left'
                        : allowance.left < -0.005
                        ? '${CurrencyFormatter.format(-allowance.left)} over'
                        : '${CurrencyFormatter.format(allowance.left.abs())} left',
                    style: GoogleFonts.dmSans(
                      fontSize: 12.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // 1px Divider (Polo Blue 22%)
              Container(height: 1, color: colors.cardBorder),
              const SizedBox(height: 12),

              // Total balance row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    'Total balance',
                    style: GoogleFonts.dmSans(
                      fontSize: 14,
                      fontWeight: FontWeight.normal,
                      color: colors.textSecondary,
                    ),
                  ),
                  Text(
                    formattedTotal,
                    style: GoogleFonts.dmSans(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: colors.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Quick Actions Row (ONLY Expense and Income - strictly no transfer)
              TourAnchor(
                id: TourTargets.actions,
                child: Row(
                children: [
                  // Button 1: Expense (border: Kashmir Blue, height: 54, r=27)
                  Expanded(
                    child: SpringTouch(
                      scaleDown: 0.94,
                      onTap: onExpense,
                      child: Container(
                        height: 54,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(27),
                          border: Border.all(
                            color: colors.secondaryBorder,
                            width: 1.0,
                          ),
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

                  // Button 2: Income (fill: Periwinkle Gray, height: 54, r=27, text: Ebony)
                  Expanded(
                    child: SpringTouch(
                      scaleDown: 0.94,
                      onTap: onIncome,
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
              ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
