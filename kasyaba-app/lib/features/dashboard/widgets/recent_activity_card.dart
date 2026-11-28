import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/category_icon_helper.dart';
import '../../../core/utils/currency_formatter.dart';

/// "Recent activity": the three newest entries and a link to Activity.
class RecentActivityCard extends StatelessWidget {
  final List<TransactionEntry> transactions;
  final Map<String, String> accountNames;
  final VoidCallback onSeeAll;

  const RecentActivityCard({
    super.key,
    required this.transactions,
    required this.accountNames,
    required this.onSeeAll,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    TextStyle strong(double size, [Color? color]) => GoogleFonts.dmSans(
      fontSize: size,
      fontWeight: FontWeight.w700,
      color: color ?? colors.textPrimary,
    );
    // Planned entries have not happened yet, so they are not "activity".
    final recent =
        (transactions.where((t) => !t.isScheduled && !t.isCancelled).toList()
              ..sort((a, b) => b.date.compareTo(a.date)))
            .take(3)
            .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('Recent activity', style: strong(17))),
            TextButton(
              onPressed: onSeeAll,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('See all', style: strong(13.5)),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: colors.textPrimary,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: colors.cardBorder),
          ),
          child: Column(
            children: [
              if (recent.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'Nothing recorded yet.',
                    style: GoogleFonts.dmSans(
                      fontSize: 13.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              for (var i = 0; i < recent.length; i++) ...[
                if (i > 0) Divider(height: 1, color: colors.divider),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: colors.cardBorderStrong),
                        ),
                        child: Icon(
                          recent[i].isTransfer
                              ? Icons.swap_horiz_rounded
                              : CategoryIconHelper.getIcon(
                                  recent[i].categoryName,
                                ),
                          size: 20,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              recent[i].displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: strong(15),
                            ),
                            Text(
                              [
                                ?recent[i].categoryUnderTitle,
                                ?accountNames[recent[i].accountId],
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.dmSans(
                                fontSize: 12.5,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${recent[i].isTransfer ? '' : (recent[i].isExpense ? '−' : '+')}'
                        '${CurrencyFormatter.format(recent[i].amount)}',
                        style: strong(
                          14.5,
                          recent[i].isTransfer
                              ? colors.textPrimary
                              : (recent[i].isExpense
                                    ? colors.danger
                                    : colors.success),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
