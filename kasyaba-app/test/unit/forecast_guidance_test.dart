import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/core/utils/forecast_guidance.dart';

DailySafeSpendCalculation _calc({
  double balance = 45000,
  double bills = 5000,
  double goals = 0,
  double planned = 0,
  int days = 15,
}) {
  final numerator = balance - bills - goals - planned;
  return DailySafeSpendCalculation(
    totalLiquidBalance: balance,
    unpaidBillsDue: bills,
    unpaidBillsCount: bills > 0 ? 1 : 0,
    scheduledGoalContributions: goals,
    activeGoalsCount: goals > 0 ? 1 : 0,
    plannedExpensesDue: planned,
    daysUntilPayday: days,
    nextPayday: DateTime(2026, 12, 15),
    numerator: numerator,
    dailySafeSpend: numerator > 0 ? numerator / days : 0,
    paydaySchedule: '15th & 30th',
    paydayFrequency: 'semi-monthly',
  );
}

TodayAllowance _today(double spent, [double limit = 1000]) =>
    TodayAllowance(limit: limit, spent: spent);

void main() {
  group('safe-to-spend status', () {
    test('is on track with room left today and before payday', () {
      expect(safeSpendStatus(_calc(), _today(0)), SafeSpendStatus.onTrack);
      expect(safeSpendStatus(_calc(), _today(799)), SafeSpendStatus.onTrack);
    });

    test('is tight once most of today is used', () {
      expect(safeSpendStatus(_calc(), _today(800)), SafeSpendStatus.tight);
      expect(safeSpendStatus(_calc(), _today(1000)), SafeSpendStatus.tight);
    });

    test('is tight when a fifth of the balance or less is safe', () {
      expect(
        safeSpendStatus(_calc(balance: 10000, bills: 8000), _today(0)),
        SafeSpendStatus.tight,
      );
      expect(
        safeSpendStatus(_calc(balance: 10000, bills: 7999), _today(0)),
        SafeSpendStatus.onTrack,
      );
    });

    test('is over when today or the payday plan is exceeded', () {
      expect(safeSpendStatus(_calc(), _today(1001)), SafeSpendStatus.over);
      expect(
        safeSpendStatus(_calc(balance: 4000), _today(0)),
        SafeSpendStatus.over,
      );
    });
  });

  group('recovery steps', () {
    List<String> titles(List<RecoveryStep> steps) => [
      for (final step in steps) step.title,
    ];

    test('start with the safe-to-spend amount, as in the design', () {
      final steps = buildRecoverySteps(_calc(), _today(0));

      expect(steps.first.title, 'Keep under ₱2,666.67 a day');
      expect(
        steps.first.detail,
        'That\'s your safe amount until Dec 15. Whatever you don\'t spend '
        'adds to tomorrow\'s.',
      );
      expect(titles(steps), [
        'Keep under ₱2,666.67 a day',
        'Keep ₱5,000.00 aside',
        'Check before a big buy',
      ]);
    });

    test('name what is held back', () {
      final steps = buildRecoverySteps(
        _calc(goals: 1000, planned: 500),
        _today(0),
      );

      expect(
        steps[1].detail,
        'It covers the bills, goal savings and planned expenses due before '
        'your next pay.',
      );
    });

    test('say how far over today went', () {
      final steps = buildRecoverySteps(_calc(), _today(1250));

      expect(steps.first.detail, startsWith('You went ₱250.00 over'));
    });

    test('hold off when more is due than there is', () {
      final steps = buildRecoverySteps(_calc(balance: 4000), _today(0));

      expect(titles(steps), [
        'Hold off on new spending',
        'Pay what is due first',
        'Check before a big buy',
      ]);
      expect(steps.first.detail, contains('₱1,000.00 more than your balance'));
    });

    test('wait for payday when nothing is left', () {
      final steps = buildRecoverySteps(_calc(balance: 5000), _today(0));

      expect(steps.first.title, 'Wait for payday if you can');
    });

    test('warn about the date the outlook runs short', () {
      expect(
        titles(buildRecoverySteps(_calc(), _today(0))),
        isNot(contains(startsWith('Get ready for'))),
      );

      final steps = buildRecoverySteps(
        _calc(),
        _today(0),
        shortfallOn: DateTime(2027, 3, 10),
      );
      expect(steps[1].title, 'Get ready for Mar 10, 2027');
    });
  });
}
