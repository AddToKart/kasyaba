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

  testWidgets('a new goal offers optional categories', (tester) async {
    await QaHarness().pumpScreen(
      tester,
      const CreateGoalScreen(),
      overrides: qaDefaultDataOverrides(),
    );

    expect(find.text('CATEGORY (OPTIONAL)'), findsOneWidget);
    expect(find.text('Shopping'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);
  });
}
