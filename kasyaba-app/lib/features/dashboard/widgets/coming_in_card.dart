import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/money_coming.dart';
import '../../../shared/widgets/formula_help.dart';

/// "Future Earnings" on Home: the next money expected, the one after it, and a link
/// to the full list.
class ComingInCard extends StatelessWidget {
  final MoneyComing coming;
  final DateTime today;
  final VoidCallback? onTap;

  const ComingInCard({
    super.key,
    required this.coming,
    required this.today,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final first = coming.items.first;
    final second = coming.after(first);
    final days = daysBetween(today, first.date);
    final when = days <= 0
        ? 'Today'
        : days == 1
        ? 'Tomorrow'
        : 'In $days days';
    final dateText = DateFormat('MMM d').format(first.date);
    final label = first.isExtra ? first.title : 'Next pay: $dateText';

    TextStyle amountStyle(double size) => GoogleFonts.dmSans(
      fontSize: size,
      fontWeight: FontWeight.bold,
      color: colors.success,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.all(19),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: colors.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'FUTURE EARNINGS',
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.0,
                    color: colors.textSecondary,
                  ),
                ),
                Formulas.futureEarnings,
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  first.isExtra
                      ? Icons.card_giftcard_rounded
                      : Icons.payments_outlined,
                  color: colors.textPrimary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        key: const ValueKey('coming-in-first'),
                        style: GoogleFonts.dmSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        first.isExtra
                            ? 'Extra · $when · $dateText'
                            : '$when · ${first.title}',
                        style: GoogleFonts.dmSans(
                          fontSize: 13,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  CurrencyFormatter.withSign('+', first.amount),
                  style: amountStyle(16),
                ),
              ],
            ),
            if (second != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      second.isExtra
                          ? '${second.title}: ${DateFormat('MMM d').format(second.date)}'
                          : 'After that: ${DateFormat('MMM d').format(second.date)}',
                      key: const ValueKey('coming-in-second'),
                      style: GoogleFonts.dmSans(
                        fontSize: 14,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  Text(
                    CurrencyFormatter.withSign('+', second.amount),
                    style: amountStyle(14),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Container(height: 1, color: colors.cardBorder),
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'See Future Earnings',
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
        ),
      ),
    );
  }
}
