import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/category_icon_helper.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/pill_button.dart';

/// Details of one transaction. Resolves to 'edit', 'delete' or null.
Future<String?> showTransactionDetailSheet(
  BuildContext context, {
  required TransactionEntry transaction,
  /// "from Wants" or "to Savings".
  String? partNote,
}) {
  return showKasyabaSheet<String>(
    context: context,
    builder: (sheetContext) {
      final colors = sheetContext.kColors;
      final t = transaction;
      final sign = t.isMovement ? '' : (t.isExpense ? '−' : '+');
      final destination = t.destinationName;
      final isToday = DateUtils.isSameDay(t.date, DateTime.now());
      final date = isToday
          ? 'Today, ${DateFormat('MMM d').format(t.date)}'
          : DateFormat('EEE, MMM d, yyyy').format(t.date);
      final notes = t.notes?.trim() ?? '';

      TextStyle strong(double size, [Color? color]) => GoogleFonts.dmSans(
        fontSize: size,
        fontWeight: FontWeight.w700,
        color: color ?? colors.textPrimary,
      );
      final muted = GoogleFonts.dmSans(
        fontSize: 13,
        color: colors.textSecondary,
      );

      final rows = [
        // The part the money came out of or went into.
        if (partNote != null)
          (
            partNote.startsWith('from ') ? 'From' : 'To',
            partNote.substring(partNote.indexOf(' ') + 1),
          ),
        if (t.isMovement && destination != null)
          ('To', t.isGoalDeposit ? '$destination (goal)' : destination),
        if (!t.isMovement) ('Category', t.categoryName),
        ('Date', date),
        if (notes.isNotEmpty) ('Note', notes),
        if (t.isAwaitingConfirmation)
          ('Status', 'Waiting for you to confirm it')
        else if (t.isScheduled)
          ('Status', 'Planned'),
      ];

      return AppSheet(
        color: colors.card,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.cardBorderStrong),
                  ),
                  child: Icon(
                    t.isGoalDeposit
                        ? Icons.savings_outlined
                        : t.isTransfer
                        ? Icons.swap_horiz_rounded
                        : CategoryIconHelper.getIcon(t.categoryName),
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.displayTitle, style: strong(18)),
                      Text(
                        [?t.categoryUnderTitle, date].join(' · '),
                        style: muted,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  icon: Icon(Icons.close_rounded, color: colors.textPrimary),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              CurrencyFormatter.withSign(sign, t.amount),
              style: GoogleFonts.bricolageGrotesque(
                fontSize: 34,
                fontWeight: FontWeight.w700,
                color: t.isMovement
                    ? colors.textPrimary
                    : (t.isExpense ? colors.danger : colors.success),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: colors.cardBorder),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < rows.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: colors.divider),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 96,
                            child: Text(rows[i].$1, style: muted),
                          ),
                          Expanded(
                            child: Text(rows[i].$2, style: strong(14.5)),
                          ),
                        ],
                      ),
                    ),
                  ],
                  // Appears only once the server has worked it out.
                  Consumer(
                    builder: (context, ref, _) {
                      final balance = ref
                          .watch(balanceAfterProvider(t.id))
                          .valueOrNull;
                      if (balance == null) return const SizedBox.shrink();
                      return Column(
                        children: [
                          Divider(height: 1, color: colors.divider),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 96,
                                  child: Text('Balance after', style: muted),
                                ),
                                Expanded(
                                  child: Text(
                                    CurrencyFormatter.format(balance),
                                    style: strong(14.5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (t.isGoalDeposit)
              Text(
                t.isGoalTakeOut
                    ? 'Savings went down, so this much came off your goal. '
                          'Open the goal to see it with the other deposits.'
                    : 'This deposit is part of your goal. Open the goal to see it '
                          'with the other deposits.',
                style: muted,
              )
            else ...[
            // Money received is recorded as it came in: a mistake is fixed by
            // deleting the entry and adding it again.
            if (!t.isMovement && !t.isExpense) ...[
              Text(
                'Income cannot be edited. To fix a mistake, delete it and add '
                'it again.',
                key: const ValueKey('income-not-editable'),
                style: muted,
              ),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                if (!t.isMovement && t.isExpense) ...[
                  Expanded(
                    child: PillButton(
                      label: 'Edit',
                      icon: Icons.edit_outlined,
                      variant: PillButtonVariant.secondary,
                      height: 50,
                      onPressed: () => Navigator.of(sheetContext).pop('edit'),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: PillButton(
                    label: 'Delete',
                    icon: Icons.delete_outline_rounded,
                    variant: PillButtonVariant.destructive,
                    height: 50,
                    onPressed: () => Navigator.of(sheetContext).pop('delete'),
                  ),
                ),
              ],
            ),
            ],
          ],
        ),
      );
    },
  );
}
