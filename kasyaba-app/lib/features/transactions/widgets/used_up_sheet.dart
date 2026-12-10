import 'package:flutter/material.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../setup/widgets/setup_widgets.dart';

/// The part that makes up a shortfall.
class Cover {
  const Cover(this.fromKey, this.name, this.amount);

  final String fromKey;
  final String name;
  final double amount;
}

/// What the user chose; [cover] is null to save without taking from anywhere.
class UsedUpChoice {
  const UsedUpChoice([this.cover]);

  final Cover? cover;
}

/// "Your Wants is used up." Returns null when cancelled.
Future<UsedUpChoice?> showUsedUpSheet(
  BuildContext context, {
  required SplitSummary summary,
  required SplitPart part,
  required double available,
  required double amount,
}) {
  final left = available > 0 ? available : 0.0;
  final short =
      (CurrencyFormatter.toCentavos(amount) -
          CurrencyFormatter.toCentavos(left)) /
      100;
  // Savings first, as that is what people usually mean.
  final sources = [
    for (final p in summary.parts)
      if (p.key != part.key && p.left >= short) p,
  ]..sort((a, b) => (a.isSavings ? 0 : 1).compareTo(b.isSavings ? 0 : 1));
  String money(double value) => CurrencyFormatter.format(value);

  return showModalBottomSheet<UsedUpChoice>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final colors = sheetContext.kColors;
      Widget row(String label, String value, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(child: Text(label, style: setupMuted(sheetContext, 14))),
            Text(
              value,
              style: setupStrong(sheetContext, 14).copyWith(color: color),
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
            Icon(Icons.warning_amber_rounded, color: colors.danger, size: 40),
            const SizedBox(height: 10),
            Text(
              left > 0
                  ? 'Not enough in ${part.name}'
                  : 'Your ${part.name} is used up',
              key: const ValueKey('used-up-title'),
              textAlign: TextAlign.center,
              style: setupDisplay(sheetContext, 22),
            ),
            const SizedBox(height: 8),
            Text(
              'You have ${money(left)} left in ${part.name} and '
              '${summary.daysLeft} ${summary.daysLeft == 1 ? 'day' : 'days'} '
              'until payday. '
              '${sources.isEmpty ? 'No other part has ${money(short)} either.' : 'Choose where the ${money(short)} comes from.'}',
              textAlign: TextAlign.center,
              style: setupMuted(sheetContext, 14),
            ),
            const SizedBox(height: 14),
            SetupCard(
              child: Column(
                children: [
                  row(part.name, money(left)),
                  for (final source in sources)
                    row(
                      source.name,
                      '${money(source.left)} → ${money(source.left - short)}',
                      color: colors.danger,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            for (final source in sources) ...[
              PillButton(
                key: ValueKey('take-from-${source.key}'),
                label: 'Take ${money(short)} from ${source.name}',
                variant: source == sources.first
                    ? PillButtonVariant.primary
                    : PillButtonVariant.secondary,
                onPressed: () => Navigator.of(
                  sheetContext,
                ).pop(UsedUpChoice(Cover(source.key, source.name, short))),
              ),
              const SizedBox(height: 8),
            ],
            if (sources.isEmpty) ...[
              PillButton(
                label: 'Save it anyway',
                onPressed: () =>
                    Navigator.of(sheetContext).pop(const UsedUpChoice()),
              ),
              const SizedBox(height: 8),
            ],
            PillButton(
              label: 'Cancel',
              variant: PillButtonVariant.secondary,
              onPressed: () => Navigator.of(sheetContext).pop(),
            ),
          ],
        ),
      );
    },
  );
}
