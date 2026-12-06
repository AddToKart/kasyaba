import 'package:intl/intl.dart';

import 'currency_formatter.dart';
import 'deterministic_math.dart';

/// How the money until payday looks.
enum SafeSpendStatus { onTrack, tight, short }

/// Short: bills, savings and planned expenses are bigger than the cash before
/// payday. Tight: a fifth of the cash or less is safe to spend.
SafeSpendStatus safeSpendStatus(SafeToSpendCalculation calc) {
  if (calc.isShort) return SafeSpendStatus.short;
  return calc.total <= calc.cash * 0.2
      ? SafeSpendStatus.tight
      : SafeSpendStatus.onTrack;
}

/// The warning shown when money is short, in plain words.
String shortMessage(SafeToSpendCalculation calc) =>
    'Your bills and savings are ${CurrencyFormatter.format(calc.shortBy)} '
    'more than your cash before payday.';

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

/// What to do next. Every amount comes from the same calculation as "Safe to
/// spend until payday", and [shortfallOn] from the 12-month outlook, so the
/// steps cannot disagree with what the rest of the app shows.
List<RecoveryStep> buildRecoverySteps(
  SafeToSpendCalculation calc, {
  DateTime? shortfallOn,
}) {
  final payday = DateFormat('MMM d').format(calc.nextPayday);
  final reserved = reservedUntilPayday(calc);
  final steps = <RecoveryStep>[];

  if (calc.isShort) {
    steps.add(
      RecoveryStep(
        'Hold off on new spending',
        '${shortMessage(calc)} Your next pay is on $payday.',
      ),
    );
    if (reserved > 0) {
      steps.add(
        RecoveryStep(
          'Pay what is due first',
          '${CurrencyFormatter.format(reserved)} in ${_reservedKinds(calc)} '
              'comes before anything else.',
        ),
      );
    }
    if (calc.savings > 0) {
      steps.add(
        const RecoveryStep(
          'Pause a goal for now',
          'A paused goal is not set aside, which gives you more room until '
              'payday. Turn it on again in Goals.',
        ),
      );
    }
  } else if (CurrencyFormatter.toPesos(calc.amount) == 0) {
    steps.add(
      RecoveryStep(
        'Wait for payday if you can',
        'Nothing is left to spend safely until $payday.',
      ),
    );
  } else {
    steps.add(
      RecoveryStep(
        'Keep within ${CurrencyFormatter.format(calc.amount)} until $payday',
        'That is all you can spend safely until your next pay, after bills, '
            'savings and planned expenses.',
      ),
    );
  }

  if (shortfallOn != null) {
    steps.add(
      RecoveryStep(
        'Get ready for ${DateFormat('MMM d, yyyy').format(shortfallOn)}',
        'Your outlook shows money may run short then. Open See Outlook, then '
            'Next 12 months.',
      ),
    );
  }
  if (!calc.isShort && reserved > 0) {
    steps.add(
      RecoveryStep(
        'Keep ${CurrencyFormatter.format(reserved)} aside',
        'It covers the ${_reservedKinds(calc)} due before your next pay.',
      ),
    );
  }
  steps.add(
    const RecoveryStep(
      'Check before a big buy',
      'Use Test a purchase to see if it fits your safe to spend.',
    ),
  );
  return steps;
}
