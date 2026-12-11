import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/allocation_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/bills/screens/bills_screen.dart';
import 'package:kasyaba/features/savings/screens/create_goal_screen.dart';
import 'package:kasyaba/features/savings/screens/goals_screen.dart';

import 'support/qa_harness.dart';

/// A goal two months out; Savings holds ₱25,000 and gets ₱25,000 a pay.
SavingsGoal _goal(double target) {
  final now = DateTime.now();
  return SavingsGoal(
    id: 'g1',
    name: 'Phone',
    targetAmount: target,
    currentAmount: 0,
    targetDate: DateTime(
      now.year,
      now.month,
      now.day + 70,
    ).toIso8601String(),
  );
}

Future<void> _open(
  WidgetTester tester,
  Widget screen, {
  List<SavingsGoal> goals = const [],
}) async {
  await QaHarness().pumpScreen(
    tester,
    screen,
    overrides: qaDefaultDataOverrides(
      split: SplitSummary.fromJson(qaSplitJson()),
      goals: goals,
    ),
    viewport: const Size(360, 2400),
  );
  await qaSettle(tester);
}

void main() {
  final note = find.byKey(const ValueKey('goal-fit-note'));

  testWidgets('a goal Savings cannot cover in time says so', (tester) async {
    final goal = _goal(500000);
    await _open(tester, CreateGoalScreen(existingGoal: goal), goals: [goal]);

    expect(note, findsOneWidget);
    expect(find.text('Not enough in time'), findsOneWidget);
    expect(find.textContaining('this goal needs ₱500,000.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a goal that fits shows no warning', (tester) async {
    final goal = _goal(30000);
    await _open(tester, CreateGoalScreen(existingGoal: goal), goals: [goal]);

    expect(note, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Goals and Bills say which part pays', (tester) async {
    await _open(tester, const GoalsScreen());
    expect(find.textContaining('Goals are paid from your Savings.'),
        findsOneWidget);

    await _open(tester, const BillsScreen());
    expect(
      find.textContaining('Bills are paid from your Recurring bills part.'),
      findsOneWidget,
    );
  });
}
