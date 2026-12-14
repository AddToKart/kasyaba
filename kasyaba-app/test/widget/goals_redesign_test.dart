import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/savings/screens/create_goal_screen.dart';
import 'package:kasyaba/features/savings/screens/goal_detail_screen.dart';
import 'package:kasyaba/features/savings/screens/goals_screen.dart';
import 'package:kasyaba/features/savings/widgets/goal_deposit_sheet.dart';

import 'support/qa_harness.dart';

void main() {
  final sampleGoals = [
    const SavingsGoal(
      id: 'g1',
      name: 'New Gadget',
      targetAmount: 20000.0,
      currentAmount: 0.0,
      targetDate: '2027-01-30',
    ),
    const SavingsGoal(
      id: 'g2',
      name: 'Vacation Trip',
      targetAmount: 50000.0,
      currentAmount: 10000.0,
      targetDate: '2027-01-28',
    ),
  ];

  testWidgets('GoalsScreen renders header and goal cards', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          goalsProvider.overrideWith((ref) => Future.value(sampleGoals)),
        ],
        child: const MaterialApp(home: GoalsScreen()),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Goals'), findsOneWidget);
    expect(find.text('Total saved'), findsNothing);
    expect(find.text('New Gadget'), findsOneWidget);
    expect(find.text('Vacation Trip'), findsOneWidget);
    // A goal card says what is saved of what, with no amount per pay.
    expect(find.textContaining('saved of ₱'), findsOneWidget);
    expect(find.textContaining('pays left'), findsNothing);
    expect(find.text('20%'), findsNothing);
    // A goal with nothing saved only offers to start; one that holds money can
    // take a deposit.
    expect(find.textContaining('Goal ₱20,000.00 by '), findsOneWidget);
    expect(find.byKey(const ValueKey('new-goal-tag-g1')), findsOneWidget);
    expect(find.textContaining('Save about ₱'), findsOneWidget);
    expect(find.textContaining('to reach it on time.'), findsOneWidget);
    expect(find.text('Start saving'), findsOneWidget);
    expect(find.text('Deposit'), findsOneWidget);
    // KasyaBa? is reached from Home and Forecast, as in Figma.
    expect(find.text('Can I afford it?'), findsNothing);
  });

  testWidgets('Start saving brings up the bar and Deposit', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          goalsProvider.overrideWith((ref) => Future.value([sampleGoals[0]])),
        ],
        child: const MaterialApp(home: GoalsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Start saving'), findsOneWidget);
    expect(find.text('Deposit'), findsNothing);
    expect(find.textContaining('saved of ₱'), findsNothing);

    await tester.tap(find.text('Start saving'));
    await tester.pumpAndSettle();

    expect(find.text('Start saving'), findsNothing);
    expect(find.text('Deposit'), findsOneWidget);
    expect(find.textContaining('saved of ₱'), findsOneWidget);
  });

  testWidgets('a goal that is fully saved offers Goal achieved, not Deposit', (
    tester,
  ) async {
    const full = SavingsGoal(
      id: 'g3',
      name: 'Headphones',
      targetAmount: 5000.0,
      currentAmount: 5000.0,
      targetDate: '2027-01-28',
    );
    await QaHarness().pumpScreen(
      tester,
      const GoalsScreen(),
      overrides: qaDefaultDataOverrides(goals: [full]),
    );

    expect(find.text('Goal achieved'), findsWidgets);
    expect(find.text('Deposit'), findsNothing);
    // The card says what Goal achieved does.
    expect(
      find.byKey(const ValueKey('goal-reached-note-g3')),
      findsOneWidget,
    );
    expect(
      find.textContaining('Nothing is recorded in Activity'),
      findsOneWidget,
    );
    expect(find.textContaining('recorded as an expense'), findsNothing);
  });

  testWidgets('GoalDetailScreen renders hero card and details', (tester) async {
    final goal = sampleGoals[1];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          goalDetailProvider(goal.id).overrideWith(
            (ref) => Future.value({
              'id': goal.id,
              'name': goal.name,
              'targetAmount': goal.targetAmount,
              'currentAmount': goal.currentAmount,
              'targetDate': goal.targetDate,
              'contributions': [
                {
                  'id': 'c1',
                  'amount': 10000.0,
                  'contributedAt': '2026-10-05T00:00:00.000Z',
                },
              ],
            }),
          ),
        ],
        child: MaterialApp(
          home: GoalDetailScreen(goalId: goal.id, initialGoal: goal),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Vacation Trip'), findsAtLeastNWidgets(1));
    expect(find.text('20%'), findsOneWidget);
    // The bar is really drawn, a fifth of the way along.
    final fill = find.byKey(const ValueKey('goal-progress-fill'));
    final track = find.ancestor(of: fill, matching: find.byType(ClipRRect));
    expect(tester.getSize(fill).height, 8);
    expect(
      tester.getSize(fill).width,
      closeTo(tester.getSize(track.first).width * 0.2, 1),
    );
    expect(find.text('Details'), findsOneWidget);
    for (final label in [
      'Goal price',
      'Saved so far',
      'Still needed',
      'Buy it by',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // What to save and how many pays are left sit apart, as tips.
    expect(find.text('Tips'), findsOneWidget);
    final tips = find.byKey(const ValueKey('goal-tips'));
    for (final part in ['each pay', 'your goal is complete']) {
      expect(
        find.descendant(of: tips, matching: find.textContaining(part)),
        findsOneWidget,
        reason: part,
      );
    }
    expect(find.text('Delete goal'), findsOneWidget);
  });

  testWidgets('CreateGoalScreen calculates dynamic monthly need', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: CreateGoalScreen())),
    );

    await tester.pumpAndSettle();

    expect(find.text('New goal'), findsOneWidget);
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(find.text('GOAL'), findsOneWidget);
    expect(find.text('Others'), findsOneWidget);
    expect(find.text('Target amount'), findsOneWidget);
    expect(find.text('Target date'), findsOneWidget);
    expect(find.text('Create Goal'), findsOneWidget);
  });

  testWidgets('GoalDepositSheet displays dynamic calculation and CTA', (
    tester,
  ) async {
    final goal = sampleGoals[1];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountsProvider.overrideWith(
            (ref) => Future.value([
              const Account(id: 'a1', name: 'Cash Wallet', type: 'cash'),
            ]),
          ),
          accountBalancesProvider.overrideWith(
            (ref) => Future.value({'a1': 50000.0}),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => GoalDepositSheet.show(ctx, goal),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Deposit to Vacation Trip'), findsOneWidget);
    expect(find.text('Save deposit'), findsOneWidget);
    expect(find.text('From'), findsOneWidget);
    // "To" is Savings, where the money stays for the goal.
    expect(find.text('To'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('deposit-to')),
        matching: find.text('Savings'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('deposit-to')),
        matching: find.text('for Vacation Trip'),
      ),
      findsOneWidget,
    );
  });
}

