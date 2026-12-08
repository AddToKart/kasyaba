import 'package:intl/intl.dart';

import 'currency_formatter.dart';
import 'deterministic_math.dart';

/// How the money until payday looks.
enum SafeSpendStatus { onTrack, tight, short }

/// Short: bills, savings and planned expenses are bigger than the cash before
/// payday. Tight: a fifth of the cash or less is money after bills.
SafeSpendStatus safeSpendStatus(SafeToSpendCalculation calc) {
  if (calc.isShort) return SafeSpendStatus.short;
  return calc.total <= calc.cash * 0.2
      ? SafeSpendStatus.tight
      : SafeSpendStatus.onTrack;
}

/// The warning shown when money is short, in plain words.
String shortMessage(SafeToSpendCalculation calc) =>
    'Your bills and savings are ${CurrencyFormatter.format(calc.shortBy)} '
    'more than your cash before your next pay.';

/// Money held back from the cash until payday: bills, goal savings and
/// planned expenses.
double reservedUntilPayday(SafeToSpendCalculation calc) =>
    calc.billsDue + calc.savings + calc.plannedExpenses;

String _reservedKinds(SafeToSpendCalculation calc) {
  final kinds = [
    if (calc.billsDue > 0) 'bills',
    if (calc.savings > 0) 'goal savings',
    if (calc.plannedExpenses > 0) 'planned expenses',
  ];
  return switch (kinds.length) {
    0 => 'what is due',
    1 => kinds.first,
    _ => '${kinds.sublist(0, kinds.length - 1).join(', ')} and ${kinds.last}',
  };
}

class RecoveryStep {
  final String title;
  final String detail;

  const RecoveryStep(this.title, this.detail);
}

/// Where your money stands, in plain facts that never tell you what to do.
/// Every amount comes from the same calculation as "Money after bills until
/// payday", so the cards cannot disagree with the rest of the app.
List<RecoveryStep> buildRecoverySteps(SafeToSpendCalculation calc) {
  final payday = DateFormat('MMM d').format(calc.nextPayday);
  final reserved = reservedUntilPayday(calc);
  final steps = <RecoveryStep>[];

  if (calc.isShort) {
    steps.add(
      RecoveryStep(
        'Short by ${CurrencyFormatter.format(calc.shortBy)}',
        '${shortMessage(calc)} Your next pay is on $payday.',
      ),
    );
    if (reserved > 0) {
      steps.add(
        RecoveryStep(
          'Due before your next pay',
          '${CurrencyFormatter.format(reserved)} in ${_reservedKinds(calc)} '
              'is due before $payday.',
        ),
      );
    }
    if (calc.savings > 0) {
      steps.add(
        const RecoveryStep(
          'A paused goal is not counted',
          'Goal savings are part of what is held back. A paused goal is left '
              'out until you turn it on again in Goals.',
        ),
      );
    }
  } else if (CurrencyFormatter.toPesos(calc.amount) == 0) {
    steps.add(
      RecoveryStep(
        'Nothing left after bills',
        'Your cash is all taken by bills, savings and planned expenses until '
            '$payday.',
      ),
    );
  } else {
    steps.add(
      RecoveryStep(
        '${CurrencyFormatter.format(calc.amount)} after bills until $payday',
        'This is what is left until your next pay, after bills, savings and '
            'planned expenses.',
      ),
    );
  }

  if (!calc.isShort && reserved > 0) {
    steps.add(
      RecoveryStep(
        '${CurrencyFormatter.format(reserved)} is held back',
        'It covers the ${_reservedKinds(calc)} due before your next pay.',
      ),
    );
  }
  steps.add(
    const RecoveryStep(
      'About a big buy',
      'KasyaBa? shows how much of your money after bills a purchase would '
          'use.',
    ),
  );
  return steps;
}
