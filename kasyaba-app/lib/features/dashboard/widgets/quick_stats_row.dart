import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../core/utils/currency_formatter.dart';

class QuickStatsRow extends StatelessWidget {
  final double savings;
  final double budgetPercent;

  /// The user's safety buffer; zero means none is set.
  final double safetyBuffer;
  final VoidCallback onSavedTap;
  final VoidCallback onBudgetTap;
  final VoidCallback onBufferTap;

  const QuickStatsRow({
    super.key,
    required this.savings,
    required this.budgetPercent,
    required this.safetyBuffer,
    required this.onSavedTap,
    required this.onBudgetTap,
    required this.onBufferTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final formattedSaved = CurrencyFormatter.formatCompact(savings);
    final formattedBudget = '${budgetPercent.toStringAsFixed(0)}%';
    final formattedBuffer = safetyBuffer > 0
        ? CurrencyFormatter.formatCompact(safetyBuffer)
        : 'Not set';
    final bufferColor = safetyBuffer > 0
        ? colors.textPrimary
        : colors.textSecondary;

    final budgetColor = budgetPercent >= 100
        ? colors.danger
        : (budgetPercent >= 80
              ? colors.danger.withValues(alpha: 0.9)
              : colors.success);

    return Row(
      children: [
        // Card 1: Saved
        Expanded(
          child: _QuickStatCard(
            value: formattedSaved,
            label: 'Saved',
            valueColor: colors.textPrimary,
            onTap: onSavedTap,
          ),
        ),
        const SizedBox(width: 10),

        // Card 2: Budget used
        Expanded(
          child: _QuickStatCard(
            value: formattedBudget,
            label: 'Budget used',
            valueColor: budgetColor,
            onTap: onBudgetTap,
          ),
        ),
        const SizedBox(width: 10),

        // Card 3: Buffer
        Expanded(
          child: _QuickStatCard(
            value: formattedBuffer,
            label: 'Buffer',
            valueColor: bufferColor,
            onTap: onBufferTap,
          ),
        ),
      ],
    );
  }
}

class _QuickStatCard extends StatelessWidget {
  final String value;
  final String label;
  final Color valueColor;
  final VoidCallback onTap;

  const _QuickStatCard({
    required this.value,
    required this.label,
    required this.valueColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return SpringTouch(
      scaleDown: 0.94,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 15),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: colors.cardBorder, width: 1.0),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: GoogleFonts.dmSans(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                  color: valueColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 2),
            // The whole label shows: on narrow phones or with large text it
            // shrinks to fit and is never cut off.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                label,
                maxLines: 1,
                style: GoogleFonts.dmSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.normal,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
