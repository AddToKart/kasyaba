import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/pill_button.dart';

TextStyle setupDisplay(BuildContext context, double size) =>
    GoogleFonts.bricolageGrotesque(
      fontSize: size,
      height: 1.15,
      fontWeight: FontWeight.w700,
      color: context.kColors.textPrimary,
    );

TextStyle setupStrong(BuildContext context, double size) => GoogleFonts.dmSans(
  fontSize: size,
  fontWeight: FontWeight.w700,
  color: context.kColors.textPrimary,
);

TextStyle setupMuted(BuildContext context, double size) => GoogleFonts.dmSans(
  fontSize: size,
  height: 1.4,
  color: context.kColors.textSecondary,
);

/// The rounded panel used all through setup.
class SetupCard extends StatelessWidget {
  const SetupCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderColor,
    this.tint,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;

  /// A wash of colour over the card, for a state such as "over by".
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: tint == null
            ? colors.card
            : Color.alphaBlend(tint!, colors.card),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: borderColor ?? colors.cardBorder),
      ),
      // So a switch or list row inside paints on the card, not behind it.
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

/// Back button, where the user is, and a bar with one segment per page.
class SetupHeader extends StatelessWidget {
  const SetupHeader({
    super.key,
    required this.label,
    required this.page,
    required this.pages,
    this.onBack,
  });

  final String label;
  final int page;
  final int pages;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Column(
      children: [
        // One height, so the bar does not move between pages.
        SizedBox(
          height: 48,
          child: Row(
            children: [
              if (onBack != null)
                IconButton.outlined(
                  tooltip: 'Back',
                  onPressed: onBack,
                  icon: Icon(
                    Icons.arrow_back_rounded,
                    color: colors.textPrimary,
                  ),
                ),
              const Spacer(),
              Text(
                label,
                style: setupMuted(
                  context,
                  12,
                ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            // No bar on a page that is not one of the steps.
            for (var i = 0; i < pages; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: i <= page
                        ? colors.textPrimary
                        : colors.textSecondary.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// A dot in a part's color, the same on every screen.
Color partColor(BuildContext context, String kind, [int index = 0]) {
  final colors = context.kColors;
  return switch (kind) {
    'needs' => colors.textPrimary,
    'savings' => colors.partSavings,
    'wants' => colors.partExtras,
    _ => index.isEven ? colors.warning : colors.success,
  };
}

/// The thin bar showing how the pay is divided.
class SplitBar extends StatelessWidget {
  const SplitBar({super.key, required this.shares, this.height = 10});

  /// (color, percent) in order; anything short of 100 stays empty.
  final List<(Color, double)> shares;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final total = shares.fold<double>(0, (sum, s) => sum + s.$2);
    // Past 100 the parts stop at the end of the bar and the excess shows red.
    var room = 100.0;
    final shown = <(Color, double)>[];
    for (final (color, percent) in shares) {
      final fits = percent < room ? percent : room;
      shown.add((color, fits));
      room -= fits;
    }
    if (total > 100) shown.add((colors.danger, total - 100));
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: Container(
          height: height,
          color: colors.textSecondary.withValues(alpha: 0.18),
          child: Row(
            children: [
              for (final (color, percent) in shown)
                if (percent > 0)
                  Expanded(
                    flex: (percent * 100).round(),
                    child: Container(
                      margin: const EdgeInsets.only(right: 2),
                      color: color,
                    ),
                  ),
              if (total < 100) Spacer(flex: ((100 - total) * 100).round()),
            ],
          ),
        ),
      ),
    );
  }
}

/// "How to compute your monthly pay".
Future<void> showMonthlyPayGuide(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      Widget row(
        IconData icon,
        String title,
        String formula,
        String sum,
        double answer,
      ) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: sheetContext.kColors.textPrimary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title, style: setupStrong(sheetContext, 15)),
                  Text(formula, style: setupMuted(sheetContext, 13)),
                  const SizedBox(height: 6),
                  SetupCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'For example: $sum',
                            style: setupMuted(sheetContext, 13),
                          ),
                        ),
                        Text(
                          '= ${CurrencyFormatter.format(answer, decimalDigits: 0)}',
                          style: setupStrong(sheetContext, 14),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

      return AppSheet(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'How to compute your monthly pay',
              style: setupDisplay(sheetContext, 22),
            ),
            const SizedBox(height: 6),
            Text(
              'Find how you get paid, then use the formula. Put the answer '
              'in Monthly pay.',
              style: setupMuted(sheetContext, 13),
            ),
            const SizedBox(height: 18),
            row(
              Icons.wb_sunny_outlined,
              'Paid daily',
              'Daily pay × days you work in a month',
              '₱500 × 22 days',
              11000,
            ),
            row(
              Icons.calendar_today_outlined,
              'Paid weekly',
              'Weekly pay × 4 weeks',
              '₱3,000 × 4',
              12000,
            ),
            row(
              Icons.event_repeat_outlined,
              'Paid twice a month',
              'Each pay × 2',
              '₱6,000 × 2',
              12000,
            ),
            row(
              Icons.add_rounded,
              'More than one source',
              'Add everything you get this month',
              '₱8,000 + ₱2,000 allowance',
              10000,
            ),
            Text(
              'Not sure? Use the smaller number. It is safer to plan with '
              'less.',
              style: setupMuted(sheetContext, 13),
            ),
            const SizedBox(height: 16),
            PillButton(
              label: 'Got it',
              onPressed: () => Navigator.of(sheetContext).pop(),
            ),
          ],
        ),
      );
    },
  );
}
