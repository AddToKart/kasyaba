import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/features/planning/screens/math_breakdown_screen.dart';

void main() {
  testWidgets(
    '"How we calculate" shows one total until your next pay, never a daily amount',
    (tester) async {
      // Juan (revision plan): ₱18,000.00 − ₱4,000.00 − ₱1,800.00 − ₱500.00 = ₱11,700.00.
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
          'Money after bills = Cash − Bills due by your next pay − Savings for this pay − Planned expenses before your next pay',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('It is not divided by days'), findsOneWidget);
      expect(find.text('₱18,000.00'), findsOneWidget);
      expect(find.text('Bills due by your next pay (2)'), findsOneWidget);
      expect(
        find.text('Savings for this pay (1 goal) · 1 paused'),
        findsOneWidget,
      );
      expect(
        find.text('Phone: ₱1,800.00 each pay (left to save ÷ 5 pays)'),
        findsOneWidget,
      );
      expect(find.text('Paid every 15th and 30th'), findsOneWidget);
      expect(find.text('Dec 15, 2026'), findsOneWidget);
      expect(find.text('MONEY AFTER BILLS UNTIL DEC 15'), findsOneWidget);
      expect(find.text('₱11,700.00'), findsNWidgets(2));
      expect(find.textContaining('/ day'), findsNothing);
      expect(find.textContaining('a day'), findsNothing);
    },
  );
}
