import 'package:intl/intl.dart';

import 'currency_formatter.dart';
import 'deterministic_math.dart';

/// How today looks next to the safe-to-spend figure.
enum SafeSpendStatus { onTrack, tight, over }

/// Over: more is due before payday than there is money, or today's spending
/// passed today's limit. Tight: 80% of today's limit is used, or a fifth of the
/// balance or less is safe to spend.
SafeSpendStatus safeSpendStatus(
  DailySafeSpendCalculation calc,
  TodayAllowance today,
) {
  if (calc.numerator < -0.005 || today.left < -0.005) {
    return SafeSpendStatus.over;
  }
  final isMostlyUsed = today.limit > 0 && today.spent >= today.limit * 0.8;
  final isLittleSafe = calc.numerator <= calc.totalLiquidBalance * 0.2;
  return isMostlyUsed || isLittleSafe
      ? SafeSpendStatus.tight
      : SafeSpendStatus.onTrack;
}

/// Money held back from the balance until payday: bills, goal savings and
/// planned expenses.
double reservedUntilPayday(DailySafeSpendCalculation calc) =>
    calc.unpaidBillsDue +
    calc.scheduledGoalContributions +
    calc.plannedExpensesDue;

String _reservedKinds(DailySafeSpendCalculation calc) {
  final kinds = [
    if (calc.unpaidBillsDue > 0) 'bills',
    if (calc.scheduledGoalContributions > 0) 'goal savings',
    if (calc.plannedExpensesDue > 0) 'planned expenses',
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
/// spend today", and [shortfallOn] from the 12-month outlook, so the steps
/// cannot disagree with what the rest of the app shows.
List<RecoveryStep> buildRecoverySteps(
  DailySafeSpendCalculation calc,
  TodayAllowance today, {
  DateTime? shortfallOn,
}) {
  final payday = DateFormat('MMM d').format(calc.nextPayday);
  final perDay = CurrencyFormatter.format(calc.dailySafeSpend);
  final reserved = reservedUntilPayday(calc);
  final steps = <RecoveryStep>[];

  if (calc.numerator < -0.005) {
    steps.add(
      RecoveryStep(
        'Hold off on new spending',
        'What is due before $payday is '
            '${CurrencyFormatter.format(-calc.numerator)} more than your balance.',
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
  } else if (calc.dailySafeSpend < 0.005) {
    steps.add(
      RecoveryStep(
        'Wait for payday if you can',
        'Nothing is left to spend safely until $payday.',
      ),
    );
  } else if (today.left < -0.005) {
    steps.add(
      RecoveryStep(
        'Keep under $perDay a day',
        'You went ${CurrencyFormatter.format(-today.left)} over today\'s limit. '
            'This is your safe amount a day until $payday.',
      ),
    );
  } else {
    steps.add(
      RecoveryStep(
        'Keep under $perDay a day',
        'That\'s your safe amount until $payday. Whatever you don\'t spend '
            'adds to tomorrow\'s.',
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
  if (calc.numerator >= -0.005 && reserved > 0) {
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
      'Use Test a purchase to see if it fits until payday and in the months '
          'after.',
    ),
  );
  return steps;
}
