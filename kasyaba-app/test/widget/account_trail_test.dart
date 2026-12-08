// Goal deposits and transfers say which wallet the money came from, and a
// deposit cannot take more than the wallet holds.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/database/cache_service.dart';
import 'package:kasyaba/core/database/database.dart';
import 'package:kasyaba/core/auth/auth_provider.dart';
import 'package:kasyaba/core/connectivity/connectivity_service.dart';
import 'package:kasyaba/core/database/database_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/savings/screens/goal_detail_screen.dart';
import 'package:kasyaba/features/savings/widgets/goal_deposit_sheet.dart';
import 'package:kasyaba/features/transactions/screens/transactions_screen.dart';

import 'support/qa_harness.dart';

Future<QaHarness> _openActivity(
  WidgetTester tester,
  List<Map<String, dynamic>> rows,
) async {
  final harness = QaHarness();
  final database = AppDatabase(NativeDatabase.memory());
  addTearDown(database.close);
  harness.adapter.responder = (request) {
    if (request.path == '/transactions') {
      return QaHttpResponse.ok(<String, dynamic>{
        'data': rows,
        'meta': <String, dynamic>{'total': rows.length},
      });
    }
    return QaHttpResponse.ok(<String, dynamic>{'data': <dynamic>[]});
  };
  await harness.pumpScreen(
    tester,
    const TransactionsScreen(),
    overrides: <Override>[
      accountsProvider.overrideWith(
        (ref) async => const <Account>[qaDefaultAccount, qaSecondAccount],
      ),
      databaseProvider.overrideWithValue(database),
      cacheServiceProvider.overrideWithValue(CacheService(database)),
    ],
    viewport: const Size(400, 900),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await qaSettle(tester);
  return harness;
}

Map<String, dynamic> _row(String id, String title, String type, String cat) =>
    <String, dynamic>{
      'id': id,
      'title': title,
      'amount': '500.00',
      'date': DateTime.now().toIso8601String(),
      'type': type,
      'status': 'posted',
      'categoryName': cat,
      'accountId': qaAccountId,
      'isBill': false,
    };

void main() {
  testWidgets('a goal deposit is logged with the wallet it came from', (
    tester,
  ) async {
    await _openActivity(tester, [
      _row('d1', 'Deposit to Laptop', 'goal_deposit', 'Goal deposit'),
    ]);

    expect(find.text('Deposit to Laptop'), findsOneWidget);
    expect(find.textContaining('Cash Wallet → Laptop'), findsOneWidget);
    // It is not counted as money spent or earned.
    expect(find.text('+₱500.00'), findsNothing);
    expect(find.text('−₱500.00'), findsNothing);

    await tester.tap(find.text('Deposit to Laptop'));
    await qaSettle(tester);

    expect(find.text('From'), findsOneWidget);
    expect(find.text('Cash Wallet'), findsOneWidget);
    expect(find.text('To'), findsOneWidget);
    expect(find.text('Laptop (goal)'), findsOneWidget);
    // Deposits are managed on the goal, not edited or deleted here.
    expect(find.text('Delete'), findsNothing);
    expect(find.text('Edit'), findsNothing);
  });

  testWidgets('a transfer details sheet shows From and To wallets', (
    tester,
  ) async {
    await _openActivity(tester, [
      _row('t1', 'Transfer to GCash', 'transfer', 'Transfer'),
    ]);

    expect(find.textContaining('Cash Wallet → GCash'), findsOneWidget);

    await tester.tap(find.text('Transfer to GCash'));
    await qaSettle(tester);

    expect(find.text('From'), findsOneWidget);
    expect(find.text('Cash Wallet'), findsOneWidget);
    expect(find.text('To'), findsOneWidget);
    expect(find.text('GCash'), findsOneWidget);
  });

  testWidgets('the goal lists each deposit with the wallet it came from', (
    tester,
  ) async {
    const goal = SavingsGoal(
      id: 'g1',
      name: 'Laptop',
      targetAmount: 30000,
      currentAmount: 500,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          goalDetailProvider(goal.id).overrideWith(
            (ref) => Future.value({
              'id': goal.id,
              'name': goal.name,
              'targetAmount': goal.targetAmount,
              'currentAmount': goal.currentAmount,
              'contributions': [
                {
                  'id': 'c1',
                  'amount': '500.00',
                  'contributedAt': '2026-10-05T00:00:00.000Z',
                  'account': {'id': 'a1', 'name': 'GCash'},
                },
              ],
            }),
          ),
        ],
        child: const MaterialApp(
          home: GoalDetailScreen(goalId: 'g1', initialGoal: goal),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('deposit-from')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('From GCash'), findsOneWidget);
  });

  testWidgets('a deposit cannot be more than the wallet holds', (
    tester,
  ) async {
    const goal = SavingsGoal(
      id: 'g2',
      name: 'Laptop',
      targetAmount: 30000,
      currentAmount: 0,
    );
    final harness = QaHarness();
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await harness.pumpScreen(
      tester,
      QaSheetLauncher(
        label: 'Open deposit',
        onLaunch: (context) => showGoalDepositSheet(context, goal),
      ),
      overrides: <Override>[
        isOnlineProvider.overrideWithValue(true),
        databaseProvider.overrideWithValue(database),
        cacheServiceProvider.overrideWithValue(CacheService(database)),
        accountsProvider.overrideWith(
          (ref) async => const <Account>[qaDefaultAccount],
        ),
        accountBalancesProvider.overrideWith(
          (ref) async => <String, double>{qaAccountId: 300},
        ),
      ],
    );
    // A running app has already restored the session before any save.
    ProviderScope.containerOf(
      tester.element(find.byType(QaSheetLauncher)),
    ).read(authProvider);
    await qaSettle(tester);
    await tester.tap(find.text('Open deposit'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '500');
    await tester.tap(find.text('Save deposit'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Cash Wallet only has ₱300.00. Pick a wallet with enough money.',
      ),
      findsOneWidget,
    );
    expect(harness.adapter.calls('POST', '/contributions', exact: false), isEmpty);

    // Within the balance, it goes through and names the wallet.
    await tester.enterText(find.byType(TextField), '250');
    await tester.tap(find.text('Save deposit'));
    await qaSettle(tester);

    final calls = harness.adapter.calls('POST', '/goals/g2/contributions');
    expect(calls, hasLength(1));
    expect((calls.single.data as Map)['accountId'], qaAccountId);
  });
}
