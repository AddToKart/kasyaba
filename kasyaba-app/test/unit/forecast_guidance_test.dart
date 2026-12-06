import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/core/utils/forecast_guidance.dart';

SafeToSpendCalculation _calc({
  double cash = 45000,
  double bills = 5000,
  double savings = 0,
  double planned = 0,
}) => SafeToSpendCalculation(
  cash: cash,
  billsDue: bills,
  billsCount: bills > 0 ? 1 : 0,
  savings: savings,
  plannedExpenses: planned,
  nextPayday: DateTime(2026, 12, 15),
  daysUntilPayday: 10,
  paydaySchedule: '15th & 30th',
  paydayFrequency: 'semi-monthly',
);

void main() {
  group('safe-to-spend status', () {
    test('is on track with plenty left until payday', () {
      expect(safeSpendStatus(_calc()), SafeSpendStatus.onTrack);
    });

    test('is tight when a fifth of the cash or less is safe to spend', () {
      expect(safeSpendStatus(_calc(bills: 36000)), SafeSpendStatus.tight);
    });

    test('is short when bills and savings are bigger than the cash', () {
      final calc = _calc(cash: 3000, bills: 4000);
      expect(safeSpendStatus(calc), SafeSpendStatus.short);
      expect(
        shortMessage(calc),
        'Your bills and savings are ₱1,000 more than your cash before payday.',
      );
    });
  });

  group('recovery steps', () {
    String titles(SafeToSpendCalculation calc, {DateTime? shortfallOn}) =>
        buildRecoverySteps(
          calc,
          shortfallOn: shortfallOn,
        ).map((step) => step.title).join(' | ');

    test('never give a daily amount', () {
      for (final calc in [
        _calc(),
        _calc(cash: 3000, bills: 4000, savings: 500),
        _calc(bills: 45000),
      ]) {
        for (final step in buildRecoverySteps(calc)) {
          expect('${step.title} ${step.detail}', isNot(contains('a day')));
          expect('${step.title} ${step.detail}', isNot(contains('/ day')));
        }
      }
    });

    test('keep within the total until payday when there is room', () {
      expect(
        titles(_calc()),
        'Keep within ₱40,000 until Dec 15 | Keep ₱5,000 aside | '
        'Check before a big buy',
      );
    });

    test('hold off, pay what is due and pause a goal when short', () {
      expect(
        titles(_calc(cash: 3000, bills: 4000, savings: 500)),
        'Hold off on new spending | Pay what is due first | '
        'Pause a goal for now | Check before a big buy',
      );
    });

    test('wait for payday when nothing is left', () {
      expect(
        titles(_calc(bills: 45000)),
        startsWith('Wait for payday if you can'),
      );
    });

    test('point to the outlook when money runs short later', () {
      expect(
        titles(_calc(), shortfallOn: DateTime(2027, 1, 20)),
        contains('Get ready for Jan 20, 2027'),
      );
    });
  });
}
