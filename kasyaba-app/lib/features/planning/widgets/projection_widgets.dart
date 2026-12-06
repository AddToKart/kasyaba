// Pieces shared by the 12-month outlook and the KasyaBa? result.
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/projection_provider.dart';
import '../../../core/utils/currency_formatter.dart';

TextStyle projectionMuted(BuildContext context) => GoogleFonts.dmSans(
  fontSize: 13,
  height: 1.45,
  color: context.kColors.textSecondary,
);

TextStyle projectionLabel(BuildContext context) => projectionMuted(
  context,
).copyWith(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8);

TextStyle projectionStrong(BuildContext context, double size, [Color? color]) =>
    GoogleFonts.dmSans(
      fontSize: size,
      fontWeight: FontWeight.w700,
      color: color ?? context.kColors.textPrimary,
    );

/// What the outlook assumes, in plain words.
String estimateNote(Projection data) {
  final everyday = CurrencyFormatter.format(data.everydayDaily);
  final recorded = data.everydayRecordedDays;
  final spending = switch (data.everydayBasis) {
    'history' =>
      'Everyday spending is taken as $everyday a day, your average over the last ${data.everydayDays} days.',
    'recent' =>
      'Everyday spending is taken as $everyday a day: what you spent in $recorded ${recorded == 1 ? 'day' : 'days'} of records, divided by ${data.everydayDays} days so one big purchase does not swing it.',
    _ =>
      'No everyday spending is recorded yet, so none is assumed. Add your expenses for a closer estimate.',
  };
  return 'An estimate, not a promise. Paydays, bills, loan payments, planned entries and goal savings are counted on their dates. $spending';
}

class ProjectionPanel extends StatelessWidget {
  final List<Widget> children;

  const ProjectionPanel({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: colors.cardBorder),
      ),
      child: DefaultTextStyle.merge(
        style: projectionMuted(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

/// A name on the left and an amount on the right.
class ProjectionLine extends StatelessWidget {
  final String label;
  final double amount;
  final bool strong;
  final bool indented;

  const ProjectionLine({
    super.key,
    required this.label,
    required this.amount,
    this.strong = false,
    this.indented = false,
  });

  @override
  Widget build(BuildContext context) {
    // Zero is never shown as "-₱0".
    final shown = CurrencyFormatter.toPesos(amount) == 0 ? 0.0 : amount;
    return Padding(
      padding: EdgeInsets.only(top: 6, left: indented ? 14 : 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: strong
                  ? projectionStrong(context, 13.5)
                  : projectionMuted(context),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            CurrencyFormatter.format(shown),
            style: indented
                ? projectionMuted(context)
                : projectionStrong(context, 13.5),
          ),
        ],
      ),
    );
  }
}
