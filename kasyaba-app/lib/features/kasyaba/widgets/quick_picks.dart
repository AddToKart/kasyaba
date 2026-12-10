import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../data/purchase_presets.dart';

/// Categories of common purchases. Tapping one lists its items with suggested
/// prices; picking an item fills in KasyaBa?, where both can still be changed.
class QuickPicks extends StatelessWidget {
  final ValueChanged<PurchasePreset> onPick;

  const QuickPicks({super.key, required this.onPick});

  Future<void> _open(BuildContext context, PresetCategory category) async {
    AppHaptics.selectionClick();
    FocusScope.of(context).unfocus();
    final picked = await showKasyabaSheet<PurchasePreset>(
      context: context,
      builder: (_) => _PresetSheet(category: category),
    );
    if (picked != null) onPick(picked);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'QUICK PICKS',
          style: GoogleFonts.dmSans(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
            color: context.kColors.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        // Always two rows, with every category in view.
        for (final (i, row) in [
          kPurchasePresets.take(3),
          kPurchasePresets.skip(3),
        ].indexed) ...[
          if (i > 0) const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final category in row) ...[
                  _chip(context, category),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _chip(BuildContext context, PresetCategory category) {
    final colors = context.kColors;
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(context, category),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.cardBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(category.icon, size: 14, color: colors.textPrimary),
              const SizedBox(width: 6),
              Text(
                category.name,
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PresetSheet extends StatelessWidget {
  final PresetCategory category;

  const _PresetSheet({required this.category});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    TextStyle style(double size, FontWeight weight, Color color) =>
        GoogleFonts.dmSans(fontSize: size, fontWeight: weight, color: color);

    return AppSheet(
      color: colors.card,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            category.name,
            style: GoogleFonts.bricolageGrotesque(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Suggested prices only. Prices change, so edit the amount if yours is different.',
            style: style(13, FontWeight.w400, colors.textSecondary),
          ),
          const SizedBox(height: 8),
          for (final item in category.items)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              title: Text(
                item.name,
                style: style(15, FontWeight.w700, colors.textPrimary),
              ),
              trailing: Text(
                CurrencyFormatter.format(item.price),
                style: style(14, FontWeight.w600, colors.textSecondary),
              ),
              onTap: () => Navigator.of(context).pop(item),
            ),
        ],
      ),
    );
  }
}
