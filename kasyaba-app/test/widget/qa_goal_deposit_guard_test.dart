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

  testWidgets('from Personal spending it is one request naming the part', (
    tester,
  ) async {
    final harness = await open(tester);

    await tester.enterText(find.byType(TextField), '500');
    await tester.tap(find.text('Save deposit'));
    await tester.pumpAndSettle();

    final posts = harness.adapter.requests.where((r) => r.method == 'POST');
    // The server moves it into Savings and into the goal as one step.
    expect(posts.map((r) => r.path), ['/goals/goal-qa-1/contributions']);
    expect(
      harness.adapter
          .calls('POST', '/goals/goal-qa-1/contributions')
          .single
          .jsonBody!['fromKey'],
      'wants',
    );
  });

  testWidgets('from Savings no part is named', (tester) async {
    final harness = await open(tester);

    await tester.tap(find.byKey(const ValueKey('deposit-from-savings')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '500');
    await tester.tap(find.text('Save deposit'));
    await tester.pumpAndSettle();

    final body = harness.adapter
        .calls('POST', '/goals/goal-qa-1/contributions')
        .single
        .jsonBody!;
    expect(body.containsKey('fromKey'), isFalse);
  });
}
