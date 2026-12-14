// Activity adds up every entry of the month and lists money moved between
// parts; Goal achieved only marks the goal done.

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/database/cache_service.dart';
import 'package:kasyaba/core/database/database.dart';
import 'package:kasyaba/core/database/database_provider.dart';
import 'package:kasyaba/core/providers/allocation_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/savings/screens/goal_detail_screen.dart';
import 'package:kasyaba/features/transactions/screens/transactions_screen.dart';

import 'support/qa_harness.dart';

const _tall = Size(420, 3200);

QaHttpResponse _ok(Object? data, {int? total}) =>
    QaHttpResponse.ok(<String, dynamic>{
      'data': data,
      if (total != null) 'meta': <String, dynamic>{'total': total},
    });

/// Activity with the real transaction loading, against a faked server.
Future<void> _pumpActivity(WidgetTester tester, QaHarness harness) async {
  final database = AppDatabase(NativeDatabase.memory());
  addTearDown(database.close);
  await harness.pumpScreen(
    tester,
    const TransactionsScreen(),
    overrides: [
      allocationProvider.overrideWith(
        (ref) async => SplitSummary.fromJson(qaSplitJson()),
      ),
      plannedTransactionsProvider.overrideWith(
        (ref) async => const <TransactionEntry>[],
      ),
      databaseProvider.overrideWithValue(database),
      cacheServiceProvider.overrideWithValue(CacheService(database)),
    ],
    viewport: _tall,
  );
  await qaSettle(tester);
}

void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day).toIso8601String();

  Map<String, dynamic> expense(int i) => <String, dynamic>{
    'id': 'e$i',
    'title': 'Item $i',
    'amount': '10.00',
    'type': 'expense',
    'status': 'posted',
    'date': today,
    'categoryName': 'Food',
    'bucketKey': 'needs',
  };

  testWidgets('month totals count every entry, not only the first page', (
    tester,
  ) async {
    final harness = QaHarness();
    harness.adapter.responder = (request) {
      if (request.path == '/auth/me') return _ok(harness.adapter.authProfile);
      if (request.path != '/transactions') return _ok(const <Object>[]);
      final page = request.queryParameters['page'] as int;
      final all = [for (var i = 0; i < 150; i++) expense(i)];
      return _ok(all.skip((page - 1) * 100).take(100).toList(), total: 150);
    };

    await _pumpActivity(tester, harness);

    // 150 × ₱10: the first hundred alone would read ₱1,000.
    expect(find.textContaining('1,500'), findsWidgets);
    expect(
      harness.adapter
          .calls('GET', '/transactions')
          .where((r) => r.queryParameters['page'] == 2),
      isNotEmpty,
    );
    expect(find.text('Older'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('money moved between parts is on the record, not in the totals', (
    tester,
  ) async {
    final harness = QaHarness();
    harness.adapter.responder = (request) {
      if (request.path == '/auth/me') return _ok(harness.adapter.authProfile);
      if (request.path != '/transactions') return _ok(const <Object>[]);
      return _ok([
        expense(1),
        <String, dynamic>{
          'id': 'm1',
          'title': 'cover',
          'amount': '500.00',
          'type': 'part_move',
          'status': 'posted',
          'date': today,
          'categoryName': 'Moved',
          'bucketKey': 'wants',
          'coveredFrom': 'savings',
        },
      ], total: 2);
    };

    await _pumpActivity(tester, harness);

    expect(find.byKey(const ValueKey('move-m1')), findsOneWidget);
    expect(find.text('Savings → Personal spending'), findsOneWidget);
    expect(find.text('To make up what was short'), findsOneWidget);
    // Neither income nor spending.
    expect(find.textContaining('510'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  const phone = SavingsGoal(
    id: 'g1',
    name: 'Phone',
    targetAmount: 12000,
    currentAmount: 8000,
    status: GoalStatus.flexible,
  );

  testWidgets('"Goal Achieved" asks no price and records nothing', (
    tester,
  ) async {
    final harness = QaHarness();
    harness.adapter.responder = (request) =>
        _ok(<String, dynamic>{'contributions': <Object>[]});

    await harness.pumpScreen(
      tester,
      const GoalDetailScreen(goalId: 'g1', initialGoal: phone),
      overrides: qaDefaultDataOverrides(goals: const [phone]),
      viewport: const Size(800, 3200),
    );

    await tester.tap(find.byKey(const ValueKey('goal-bought')));
    await qaSettle(tester);

    // No "How much did it cost?" box, no price sent, no expense created.
    expect(find.text('How much did it cost?'), findsNothing);
    expect(find.byKey(const ValueKey('amount-dialog-field')), findsNothing);
    final sent = harness.adapter
        .calls('POST', '/allocation/goals/g1/bought')
        .single
        .jsonBody!;
    expect(sent, isEmpty);
    expect(harness.adapter.calls('POST', '/transactions'), isEmpty);
    expect(harness.adapter.calls('POST', '/allocation/moves'), isEmpty);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a bought goal takes no more money', (tester) async {
    final bought = phone.copyWith(status: GoalStatus.completed);
    await QaHarness().pumpScreen(
      tester,
      GoalDetailScreen(goalId: 'g1', initialGoal: bought),
      overrides: qaDefaultDataOverrides(goals: [bought]),
      viewport: const Size(800, 3200),
    );

    expect(find.byKey(const ValueKey('goal-bought-note')), findsOneWidget);
    expect(find.byKey(const ValueKey('goal-bought')), findsNothing);
    expect(find.text('Deposit'), findsNothing);
    expect(find.text('Edit goal'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
