import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/features/planning/screens/math_breakdown_screen.dart';

void main() {
  testWidgets(
    '"How we calculate" shows one total until payday, never a daily amount',
    (tester) async {
      // Juan (revision plan): ₱18,000 − ₱4,000 − ₱1,800 − ₱500 = ₱11,700.
      final calc = SafeToSpendCalculation(
        cash: 18000,
        billsDue: 4000,
        billsCount: 2,
        savings: 1800,
        goalReserves: const [
          GoalReserve(
            title: 'Phone',
            savePerPayday: 1800,
            savedSinceLastPayday: 0,
            paydaysLeft: 5,
          ),
        ],
        pausedGoals: 1,
        plannedExpenses: 500,
        nextPayday: DateTime(2026, 12, 15),
        daysUntilPayday: 10,
        paydaySchedule: '15th & 30th',
        paydayFrequency: 'semi-monthly',
      );

      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(home: MathBreakdownScreen(calculation: calc)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('How we calculate'), findsOneWidget);
      expect(find.text('The formula'), findsOneWidget);
      expect(
        find.textContaining(
          'Safe to spend = Cash − Bills due on or before payday − Savings for this payday − Planned expenses before payday',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('It is not divided by days'), findsOneWidget);
      expect(find.text('₱18,000'), findsOneWidget);
      expect(find.text('Bills due on or before payday (2)'), findsOneWidget);
      expect(
        find.text('Savings for this payday (1 goal) · 1 paused'),
        findsOneWidget,
      );
      expect(
        find.text('Phone: ₱1,800 per payday (left to save ÷ 5 paydays)'),
        findsOneWidget,
      );
      expect(find.text('Paid every 15th and 30th'), findsOneWidget);
      expect(find.text('Dec 15, 2026'), findsOneWidget);
      expect(find.text('SAFE TO SPEND UNTIL DEC 15'), findsOneWidget);
      expect(find.text('₱11,700'), findsNWidgets(2));
      expect(find.textContaining('/ day'), findsNothing);
      expect(find.textContaining('a day'), findsNothing);
    },
  );
}
