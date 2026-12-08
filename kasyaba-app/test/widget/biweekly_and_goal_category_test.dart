import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/bills/screens/add_bill_screen.dart';
import 'package:kasyaba/features/savings/screens/create_goal_screen.dart';

import 'support/qa_harness.dart';

void main() {
  test('a goal sends its category, and only changed edits send it', () async {
    final harness = QaHarness();
    final container = ProviderContainer(overrides: harness.baseOverrides);
    addTearDown(container.dispose);
    final repository = container.read(budgetRepositoryProvider);
    harness.adapter.responder = (request) =>
        QaHttpResponse.ok(<String, dynamic>{'data': null});

    await repository.addGoal(
      name: 'Phone',
      targetAmount: 100,
      category: 'Shopping',
    );
    await repository.addGoal(name: 'No category', targetAmount: 100);
    await repository.updateGoal(goalId: 'g1', name: 'A', targetAmount: 1);
    await repository.updateGoal(
      goalId: 'g1',
      name: 'A',
      targetAmount: 1,
      changeCategory: true,
    );

    final created = harness.adapter.calls('POST', '/goals');
    expect(created.first.jsonBody!['category'], 'Shopping');
    expect(created.last.jsonBody!.containsKey('category'), isFalse);
    final edits = harness.adapter.calls('PATCH', '/goals/g1');
    expect(edits.first.jsonBody!.containsKey('category'), isFalse);
    expect(edits.last.jsonBody!.containsKey('category'), isTrue);
    expect(edits.last.jsonBody!['category'], isNull);
  });

  test('a goal reads its category from the server, and tolerates none', () {
    final base = <String, dynamic>{
      'id': 'g',
      'name': 'Trip',
      'targetAmount': 10,
      'currentAmount': 0,
    };
    expect(SavingsGoal.fromJson(base).category, isNull);
    expect(
      SavingsGoal.fromJson({...base, 'category': 'Travel'}).category,
      'Travel',
    );
  });

  testWidgets('add bill offers every two weeks', (tester) async {
    await QaHarness().pumpScreen(
      tester,
      const AddBillScreen(),
      overrides: qaDefaultDataOverrides(),
    );

    expect(find.text('Every 2 weeks'), findsOneWidget);
  });

  testWidgets('a new goal offers five quick names and Others', (tester) async {
    await QaHarness().pumpScreen(
      tester,
      const CreateGoalScreen(),
      overrides: qaDefaultDataOverrides(),
    );

    expect(find.text('GOAL'), findsOneWidget);
    for (final name in [
      'Emergency fund',
      'New phone',
      'Laptop',
      'Travel',
      'Tuition',
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.text('Others'), findsOneWidget);
    expect(find.text('CATEGORY (OPTIONAL)'), findsNothing);

    // The name box only shows once "Others" is chosen.
    expect(find.byKey(const ValueKey('goal-name')), findsNothing);
    await tester.tap(find.text('Others'));
    await tester.pump();
    expect(find.byKey(const ValueKey('goal-name')), findsOneWidget);
  });

  for (final typed in [false, true]) {
    testWidgets(
      typed
          ? 'a goal named under Others is saved with that name'
          : 'a tapped quick pick is the saved goal name',
      (tester) async {
        final harness = QaHarness();
        await harness.pumpScreen(
          tester,
          const CreateGoalScreen(),
          overrides: qaDefaultDataOverrides(),
          viewport: const Size(400, 2400),
        );
        harness.adapter.responder = (request) =>
            QaHttpResponse.ok(<String, dynamic>{
              'data': request.isPost
                  ? <String, dynamic>{
                      'id': 'g1',
                      'name': 'x',
                      'targetAmount': '5000',
                      'currentAmount': '0',
                    }
                  : <dynamic>[],
            });

        await tester.enterText(find.byKey(const ValueKey('goal-amount')), '5000');
        if (typed) {
          await tester.tap(find.text('Others'));
          await qaSettle(tester);
          await tester.enterText(
            find.byKey(const ValueKey('goal-name')),
            'Wedding gift',
          );
        } else {
          await tester.tap(find.text('Travel'));
        }
        await qaSettle(tester);
        await tester.tap(find.text('Save when I can'));
        await qaSettle(tester);
        await tester.ensureVisible(find.text('Create Goal'));
        await tester.tap(find.text('Create Goal'));
        await tester.pumpAndSettle(const Duration(seconds: 2));

        final sent = harness.adapter.calls('POST', '/goals').single.jsonBody!;
        expect(sent['name'], typed ? 'Wedding gift' : 'Travel');
        expect(sent['targetAmount'], '5000.00');
      },
    );
  }
}
