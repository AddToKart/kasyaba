// Regression coverage for the goal-deposit sheet:
//  * goal money comes from Savings, with its real figure
//  * more than Savings holds is refused before anything is sent
//  * the amount field starts empty

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/savings/widgets/goal_deposit_sheet.dart';

import 'support/qa_harness.dart';

void main() {
  const goal = SavingsGoal(
    id: 'goal-qa-1',
    name: 'QA Emergency Fund',
    targetAmount: 50000,
    currentAmount: 10000,
  );

  testWidgets('a deposit comes from Savings and cannot be more than it', (
    tester,
  ) async {
    final harness = QaHarness();
    await harness.pumpScreen(
      tester,
      QaSheetLauncher(
        label: 'Open deposit',
        onLaunch: (context) => showGoalDepositSheet(context, goal),
      ),
      overrides: qaDefaultDataOverrides(),
    );
    await tester.tap(find.text('Open deposit'));
    await tester.pumpAndSettle();

    expect(find.text('Deposit to QA Emergency Fund'), findsOneWidget);
    expect(find.text('Savings'), findsOneWidget);
    expect(find.text('₱25,000.00'), findsOneWidget);
    final amount = tester.widget<TextField>(find.byType(TextField));
    expect(amount.controller?.text ?? '', isEmpty);

    await tester.enterText(find.byType(TextField), '25000.01');
    await tester.tap(find.text('Save deposit'));
    await tester.pumpAndSettle();

    expect(find.text('Savings only has ₱25,000.00.'), findsOneWidget);
    expect(
      harness.adapter.requests.where((r) => r.method == 'POST'),
      isEmpty,
    );
  });
}
