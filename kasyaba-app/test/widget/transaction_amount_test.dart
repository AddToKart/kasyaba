import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/auth/auth_provider.dart';
import 'package:kasyaba/core/database/cache_service.dart';
import 'package:kasyaba/core/database/database.dart';
import 'package:kasyaba/core/database/database_provider.dart';
import 'package:kasyaba/features/transactions/screens/add_transaction_screen.dart';

import 'support/qa_harness.dart';

Future<void> _typeAmount(WidgetTester tester, String amount) async {
  await tester.enterText(
    find.byKey(const ValueKey('transaction-amount')),
    amount,
  );
  await tester.pump();
}

void main() {
  testWidgets('typed amount and picked category are what gets saved', (
    tester,
  ) async {
    const groceriesId = '44444444-4444-4444-8444-444444444444';
    final harness = QaHarness();
    // The save path reads the offline cache, so give it an in-memory one.
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await harness.pumpScreen(
      tester,
      const AddTransactionScreen(),
      overrides: [
        ...qaDefaultDataOverrides(),
        databaseProvider.overrideWithValue(database),
        cacheServiceProvider.overrideWithValue(CacheService(database)),
      ],
      viewport: const Size(800, 1600),
    );
    harness.adapter.responder = (request) {
      if (request.path == '/auth/me') {
        return QaHttpResponse.ok(<String, dynamic>{
          'data': harness.adapter.authProfile,
        });
      }
      if (request.path == '/expense-categories') {
        return QaHttpResponse.ok(<String, dynamic>{
          'data': request.isPost
              ? <String, dynamic>{'id': groceriesId}
              : <dynamic>[],
        });
      }
      return QaHttpResponse.ok(<String, dynamic>{'data': <String, dynamic>{}});
    };

    // A running app has already restored the session before any save.
    ProviderScope.containerOf(
      tester.element(find.byType(AddTransactionScreen)),
    ).read(authProvider);
    await qaSettle(tester);

    // No keypad of the app's own: the field takes the phone's keyboard.
    expect(find.text('7'), findsNothing);
    await _typeAmount(tester, '1000.50');
    // It comes out of Personal spending: ₱1,200.00 − ₱1,000.50, to the centavo.
    expect(
      find.text('From Personal spending: ₱1,200.00 → ₱199.50'),
      findsOneWidget,
    );

    await tester.tap(find.text('More'));
    await qaSettle(tester);
    expect(find.text('Select category'), findsOneWidget);
    expect(find.text('Food & Drinks'), findsOneWidget);
    await tester.tap(find.text('Groceries'));
    await qaSettle(tester);

    await tester.tap(find.text('Save expense'));
    await tester.pumpAndSettle(const Duration(seconds: 5));

    // An unused suggestion is created on the server before the expense.
    final created = harness.adapter.calls('POST', '/expense-categories');
    expect(created.single.jsonBody?['name'], 'Groceries');
    final expense = harness.adapter.calls('POST', '/expenses').single.jsonBody!;
    expect(expense['amount'], '1000.50');
    expect(expense['categoryId'], groceriesId);
    // No wallet is chosen, and nothing had to be covered.
    expect(expense.containsKey('accountId'), isFalse);
    expect(expense.containsKey('coverFrom'), isFalse);
    expect(expense['status'], 'posted');
  });

  testWidgets('saving without an amount sends nothing', (tester) async {
    final harness = QaHarness();
    await harness.pumpScreen(
      tester,
      const AddTransactionScreen(),
      overrides: qaDefaultDataOverrides(),
      viewport: const Size(800, 1600),
    );

    await tester.tap(find.text('Save expense'));
    await tester.pump();

    expect(find.text('Enter an amount greater than zero.'), findsOneWidget);
    expect(harness.adapter.calls('POST', '/expenses'), isEmpty);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  for (final (size, theme) in const [
    (Size(360, 740), ThemeMode.dark),
    (Size(412, 915), ThemeMode.light),
  ]) {
    testWidgets('both modes fit a ${size.width.toInt()}px phone', (
      tester,
    ) async {
      await QaHarness().pumpScreen(
        tester,
        const AddTransactionScreen(),
        overrides: qaDefaultDataOverrides(),
        viewport: size,
        themeMode: theme,
      );
      for (final mode in ['Income', 'Expense']) {
        await tester.tap(find.text(mode));
        await qaSettle(tester);
      }
    });
  }
}
