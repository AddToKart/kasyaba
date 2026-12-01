// "How we calculate", opened from the Forecast page, on a small phone.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/features/planning/screens/math_breakdown_screen.dart';

import 'support/qa_harness.dart';

void main() {
  testWidgets('long rows and large amounts fit a 360px phone', (tester) async {
    await QaHarness().pumpScreen(
      tester,
      MathBreakdownScreen(
        calculation: DailySafeSpendCalculation(
          totalLiquidBalance: 12345678.9,
          unpaidBillsDue: 1234567.89,
          unpaidBillsCount: 3,
          plannedExpensesDue: 1234567.89,
          scheduledGoalContributions: 1234567.89,
          activeGoalsCount: 12,
          daysUntilPayday: 14,
          nextPayday: DateTime(2026, 12, 15),
          numerator: 8641975.23,
          dailySafeSpend: 617283.95,
          paydaySchedule: '15th & 30th',
          paydayFrequency: 'semi-monthly',
        ),
      ),
      overrides: qaDefaultDataOverrides(),
      viewport: const Size(360, 2400),
    );

    // The harness fails on any overflow; the amounts are also inside the page.
    expect(tester.takeException(), isNull);
    for (final finder in [
      find.text('- ₱1,234,567.89').first,
      find.text('₱617,283.95 / day'),
    ]) {
      expect(tester.getTopRight(finder).dx, lessThanOrEqualTo(360));
    }
    // The written formula names everything that is taken off.
    expect(
      find.textContaining('Planned Expenses Before Payday'),
      findsOneWidget,
    );
  });
}
