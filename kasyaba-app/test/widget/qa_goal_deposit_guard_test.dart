// Regression coverage for the goal-deposit sheet:
//  * the money comes From Personal spending (moved into Savings) or From
//    Savings, with the chosen part's real figure
//  * more than that part holds is refused before anything is sent
//  * a deposit from Personal spending moves the money first, then deposits it
//  * the amount field starts empty

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kasyaba/core/auth/auth_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/savings/widgets/goal_deposit_sheet.dart';

import 'support/qa_harness.dart';

class _SignedIn extends StateNotifier<AuthState> implements AuthNotifier {
  _SignedIn()
    : super(const AuthState(isAuthenticated: true, userId: 'qa-user'));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  const goal = SavingsGoal(
    id: 'goal-qa-1',
    name: 'QA Emergency Fund',
    targetAmount: 50000,
    currentAmount: 10000,
  );

  Future<QaHarness> open(WidgetTester tester) async {
    final harness = QaHarness();
    await harness.pumpScreen(
      tester,
      QaSheetLauncher(
        label: 'Open deposit',
        onLaunch: (context) => showGoalDepositSheet(context, goal),
      ),
      overrides: [
        ...qaDefaultDataOverrides(),
        authProvider.overrideWith((ref) => _SignedIn()),
      ],
    );
    await tester.tap(find.text('Open deposit'));
    await tester.pumpAndSettle();
    return harness;
  }

  testWidgets('a deposit starts From Personal spending and cannot be more', (
    tester,
  ) async {
    final harness = await open(tester);

    expect(find.text('Deposit to QA Emergency Fund'), findsOneWidget);
    // Both parts are offered; Personal spending is picked.
    expect(find.byKey(const ValueKey('deposit-from-spending')), findsOneWidget);
    expect(find.byKey(const ValueKey('deposit-from-savings')), findsOneWidget);
    expect(find.text('₱1,200.00'), findsOneWidget);
    final amount = tester.widget<TextField>(find.byType(TextField));
    expect(amount.controller?.text ?? '', isEmpty);

    await tester.enterText(find.byType(TextField), '1200.01');
    await tester.tap(find.text('Save deposit'));
    await tester.pumpAndSettle();

    expect(find.text('Personal spending only has ₱1,200.00.'), findsOneWidget);
    expect(harness.adapter.requests.where((r) => r.method == 'POST'), isEmpty);
  });

  testWidgets('Savings can be chosen, and cannot be overdrawn either', (
    tester,
  ) async {
    final harness = await open(tester);

    await tester.tap(find.byKey(const ValueKey('deposit-from-savings')));
    await tester.pumpAndSettle();
    expect(find.text('₱25,000.00'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '25000.01');
    await tester.tap(find.text('Save deposit'));
    await tester.pumpAndSettle();

    expect(find.text('Savings only has ₱25,000.00.'), findsOneWidget);
    expect(harness.adapter.requests.where((r) => r.method == 'POST'), isEmpty);
  });

  testWidgets('from Personal spending the money moves into Savings first', (
    tester,
  ) async {
    final harness = await open(tester);

    await tester.enterText(find.byType(TextField), '500');
    await tester.tap(find.text('Save deposit'));
    await tester.pumpAndSettle();

    final posts = [
      for (final r in harness.adapter.requests)
        if (r.method == 'POST') r.path,
    ];
    expect(posts.first, '/allocation/moves');
    expect(posts, contains('/goals/goal-qa-1/contributions'));
    expect(
      posts.indexOf('/allocation/moves'),
      lessThan(posts.indexOf('/goals/goal-qa-1/contributions')),
    );
  });
}
