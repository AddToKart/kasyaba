import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/formula_help.dart';
import '../screens/spending_detail_screen.dart';

class SpendingThisMonthCard extends StatelessWidget {
  final DashboardData data;
  final VoidCallback? onTap;

  const SpendingThisMonthCard({super.key, required this.data, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final segmentColors = [
      colors.textPrimary,
      colors.icon,
      colors.secondaryBorder,
      colors.textMuted,
    ];
    // Biggest first, whatever order the server sent them in.
    final categories = categoriesBySpend(data.categoryExpenses);
    final totalSpent = categories.fold<double>(
      0.0,
      (sum, cat) => sum + cat.total,
    );
    final displaySpent = totalSpent > 0
        ? totalSpent
        : (data.expenses).toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Main Card
        GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: const EdgeInsets.all(19),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: colors.cardBorder, width: 1.0),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'SPENDING HABITS',
                      style: GoogleFonts.dmSans(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.0,
                        color: colors.textSecondary,
                      ),
                    ),
                    Formulas.spentThisMonth,
                  ],
                ),
                const SizedBox(height: 4),
                // Header Row: Amount + Subtitle
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      CurrencyFormatter.format(displaySpent),
                      style: GoogleFonts.bricolageGrotesque(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      ' spent this month',
                      maxLines: 1,
                      softWrap: false,
                      style: GoogleFonts.dmSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                  ),
                ),
                const SizedBox(height: 14),

                // Multi-segment progress bar
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    height: 14,
                    child: categories.isEmpty || totalSpent <= 0
                        ? Container(
                            color: colors.secondaryBorder.withValues(
                              alpha: 0.3,
                            ),
                          )
                        : Row(
                            children: [
                              for (
                                int i = 0;
                                i < categories.length && i < 4;
                                i++
                              ) ...[
                                Expanded(
                                  flex: (categories[i].total * 1000)
                                      .toInt()
                                      .clamp(1, 1000000),
                                  child: Container(
                                    color:
                                        segmentColors[i % segmentColors.length],
                                  ),
                                ),
                                if (i < categories.length - 1 && i < 3)
                                  const SizedBox(width: 3),
                              ],
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: 14),

                // Category Breakdown Rows
                if (categories.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'No recorded category expenses yet this month.',
                      style: GoogleFonts.dmSans(
                        fontSize: 13,
                        color: colors.textSecondary,
                      ),
                    ),
                  )
                else
                  for (int i = 0; i < categories.length && i < 3; i++) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: segmentColors[i % segmentColors.length],
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              categories[i].categoryName,
                              style: GoogleFonts.dmSans(
                                fontSize: 15,
                                fontWeight: FontWeight.normal,
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            CurrencyFormatter.format(categories[i].total),
                            style: GoogleFonts.dmSans(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: colors.textPrimary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                if (categories.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(height: 1, color: colors.cardBorder),
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Row(
                      children: [
                        Icon(
                          Icons.trending_up_rounded,
                          size: 18,
                          color: colors.textPrimary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'See where it went',
                            style: GoogleFonts.dmSans(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: colors.textPrimary,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
