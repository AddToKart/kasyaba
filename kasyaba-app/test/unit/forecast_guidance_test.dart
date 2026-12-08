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
  group('money after bills status', () {
    test('is on track with plenty left until your next pay', () {
      expect(safeSpendStatus(_calc()), SafeSpendStatus.onTrack);
    });

    test('is tight when a fifth of the cash or less is money after bills', () {
      expect(safeSpendStatus(_calc(bills: 36000)), SafeSpendStatus.tight);
    });

    test('is short when bills and savings are bigger than the cash', () {
      final calc = _calc(cash: 3000, bills: 4000);
      expect(safeSpendStatus(calc), SafeSpendStatus.short);
      expect(
        shortMessage(calc),
        'Your bills and savings are ₱1,000.00 more than your cash before your next pay.',
      );
    });
  });

  group('recovery steps', () {
    String titles(SafeToSpendCalculation calc) =>
        buildRecoverySteps(calc).map((step) => step.title).join(' | ');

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

    test('state the money after bills until your next pay', () {
      expect(
        titles(_calc()),
        '₱40,000.00 after bills until Dec 15 | ₱5,000.00 is held back | '
        'About a big buy',
      );
    });

    test('state how short you are and what is due when short', () {
      expect(
        titles(_calc(cash: 3000, bills: 4000, savings: 500)),
        'Short by ₱1,500.00 | Due before your next pay | '
        'A paused goal is not counted | About a big buy',
      );
    });

    test('say so when nothing is left after bills', () {
      expect(
        titles(_calc(bills: 45000)),
        startsWith('Nothing left after bills'),
      );
    });

    test('never tell the user what to do', () {
      for (final calc in [
        _calc(),
        _calc(cash: 3000, bills: 4000, savings: 500),
        _calc(bills: 45000),
      ]) {
        for (final step in buildRecoverySteps(calc)) {
          final text = '${step.title} ${step.detail}'.toLowerCase();
          for (final word in ['hold off', 'keep within', 'wait for', 'should']) {
            expect(text, isNot(contains(word)));
          }
        }
      }
    });
  });
}
