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
        calculation: SafeToSpendCalculation(
          cash: 12345678.9,
          billsDue: 1234567.89,
          billsCount: 3,
          plannedExpenses: 1234567.89,
          savings: 1234567.89,
          pausedGoals: 2,
          daysUntilPayday: 14,
          nextPayday: DateTime(2026, 12, 15),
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
      find.text('₱8,641,975.23').first,
    ]) {
      expect(tester.getTopRight(finder).dx, lessThanOrEqualTo(360));
    }
    // The written formula names everything that is taken off.
    expect(find.textContaining('Planned expenses before your next pay'), findsWidgets);
  });
}
