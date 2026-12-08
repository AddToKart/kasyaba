import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/database/cache_service.dart';
import 'package:kasyaba/core/database/database.dart';
import 'package:kasyaba/core/database/database_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/transactions/screens/transactions_screen.dart';

import 'support/qa_harness.dart';

const _txId = '55555555-5555-4555-8555-555555555555';

/// Real Activity providers against a fake server and an in-memory cache.
Future<QaHarness> _open(WidgetTester tester, {Object? balanceAfter}) async {
  final harness = QaHarness();
  final database = AppDatabase(NativeDatabase.memory());
  addTearDown(database.close);
  harness.adapter.responder = (request) {
    if (request.path == '/transactions') {
      return QaHttpResponse.ok(<String, dynamic>{
        'data': <dynamic>[
          <String, dynamic>{
            'id': _txId,
            'title': 'Internet (paid bill)',
            'amount': '1299.00',
            'date': DateTime.now().toIso8601String(),
            'type': 'expense',
            'status': 'posted',
            'categoryName': 'Utilities',
            'accountId': qaAccountId,
            'isBill': true,
          },
        ],
        'meta': <String, dynamic>{'total': 1},
      });
    }
    if (request.path.endsWith('/balance-after')) {
      return QaHttpResponse.ok(<String, dynamic>{
        'data': <String, dynamic>{'balanceAfter': balanceAfter},
      });
    }
    return QaHttpResponse.ok(<String, dynamic>{'data': <dynamic>[]});
  };

  await harness.pumpScreen(
    tester,
    const TransactionsScreen(),
    overrides: <Override>[
      accountsProvider.overrideWith(
        (ref) async => const <Account>[qaDefaultAccount],
      ),
      databaseProvider.overrideWithValue(database),
      cacheServiceProvider.overrideWithValue(CacheService(database)),
    ],
    viewport: const Size(400, 900),
  );
  // The list reads the offline cache before the server answers.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await qaSettle(tester);
  return harness;
}

void main() {
  testWidgets('bill payments are tagged and details show the balance after', (
    tester,
  ) async {
    await _open(tester, balanceAfter: '8701.00');

    expect(find.text('Bill'), findsOneWidget);

    await tester.tap(find.text('Internet (paid bill)'));
    await qaSettle(tester);

    expect(find.text('Balance after'), findsOneWidget);
    expect(find.text('₱8,701.00'), findsOneWidget);
  });

  testWidgets('no balance row when the server has none', (tester) async {
    await _open(tester);

    await tester.tap(find.text('Internet (paid bill)'));
    await qaSettle(tester);

    expect(find.text('Balance after'), findsNothing);
    expect(find.text('Delete'), findsOneWidget);
  });

  testWidgets('search asks the server once typing pauses', (tester) async {
    final harness = await _open(tester);

    await tester.tap(find.byIcon(Icons.search_rounded));
    await qaSettle(tester);
    harness.adapter.requests.clear();

    await tester.enterText(
      find.byKey(const ValueKey('activity-search')),
      'internet',
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      harness.adapter.requests.where(
        (r) => r.queryParameters['search'] != null,
      ),
      isEmpty,
    );

    await tester.pump(const Duration(milliseconds: 400));
    await qaSettle(tester);

    final searched = harness.adapter.calls('GET', '/transactions').last;
    expect(searched.queryParameters['search'], 'internet');
    expect(searched.queryParameters.containsKey('from'), isFalse);
    expect(find.text('1 RESULT'), findsOneWidget);

    // Leaving search returns to the month, without the search term.
    await tester.tap(find.text('Cancel'));
    await qaSettle(tester);
    final month = harness.adapter.calls('GET', '/transactions').last;
    expect(month.queryParameters.containsKey('search'), isFalse);
    expect(month.queryParameters.containsKey('from'), isTrue);
  });
}
