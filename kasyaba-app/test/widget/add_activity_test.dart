// Adding activity: category tiles, the wallet dropdown, where a transfer goes,
// a custom income type and the phone keyboard.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/auth/auth_provider.dart';
import 'package:kasyaba/core/connectivity/connectivity_service.dart';
import 'package:kasyaba/core/database/cache_service.dart';
import 'package:kasyaba/core/database/database.dart';
import 'package:kasyaba/core/database/database_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/transactions/screens/add_transaction_screen.dart';
import 'package:kasyaba/features/transactions/widgets/wallet_picker_sheet.dart';
import 'package:kasyaba/shared/widgets/pill_button.dart';

import 'support/qa_harness.dart';

const _createdWalletId = '55555555-5555-4555-8555-555555555555';
const _bankId = '66666666-6666-4666-8666-666666666666';

const _cash = Account(id: qaAccountId, name: 'Cash Wallet', type: 'cash');
const _bank = Account(id: _bankId, name: 'BPI', type: 'bank');

/// The names the server creates for every account, in the order it sends them.
final _serverCategories = [
  for (final (index, name) in const [
    'Education',
    'Entertainment',
    'Food',
    'Healthcare',
    'Other',
    'Rent',
    'Shopping',
    'Transportation',
    'Utilities',
  ].indexed)
    Category(id: '7777777$index-7777-4777-8777-777777777777', name: name),
];

Future<QaHarness> _open(
  WidgetTester tester, {
  List<Account> accounts = const [_cash],
  String? type,
  bool online = true,
  Size viewport = const Size(800, 1600),
}) async {
  final harness = QaHarness();
  // The save path reads the offline cache, so give it an in-memory one.
  final database = AppDatabase(NativeDatabase.memory());
  addTearDown(database.close);
  await harness.pumpScreen(
    tester,
    AddTransactionScreen(initialType: type),
    overrides: [
      accountsProvider.overrideWith((ref) async => accounts),
      accountBalancesProvider.overrideWith(
        (ref) async => const {qaAccountId: 5000.0, _bankId: 900.0},
      ),
      categoriesProvider.overrideWith((ref) async => _serverCategories),
      userProfileProvider.overrideWith((ref) async => qaDefaultProfile()),
      databaseProvider.overrideWithValue(database),
      cacheServiceProvider.overrideWithValue(CacheService(database)),
      isOnlineProvider.overrideWithValue(online),
    ],
    viewport: viewport,
  );
  harness.adapter.responder = (request) {
    if (request.path == '/auth/me') {
      return QaHttpResponse.ok(<String, dynamic>{
        'data': harness.adapter.authProfile,
      });
    }
    if (request.path == '/accounts') {
      return QaHttpResponse.ok(<String, dynamic>{
        'data': request.isPost
            ? <String, dynamic>{'id': _createdWalletId}
            : [
                for (final a in accounts)
                  <String, dynamic>{'id': a.id, 'name': a.name},
              ],
      });
    }
    return QaHttpResponse.ok(<String, dynamic>{'data': <String, dynamic>{}});
  };
  // A running app has already restored the session before any save.
  ProviderScope.containerOf(
    tester.element(find.byType(AddTransactionScreen)),
  ).read(authProvider);
  await qaSettle(tester);
  return harness;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await qaSettle(tester);
  await tester.tap(finder);
  await qaSettle(tester);
}

Future<void> _amount(WidgetTester tester, String value) async {
  await tester.enterText(
    find.byKey(const ValueKey('transaction-amount')),
    value,
  );
  await tester.pump();
}

Future<void> _save(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle(const Duration(seconds: 5));
}

Finder _option(String walletId) =>
    find.byKey(ValueKey('wallet-option-$walletId'));

String _newId(String type, String name) => newWalletChoice(type, name).id;

void main() {
  group('category tiles', () {
    testWidgets('show each default once, in a fixed order, then More', (
      tester,
    ) async {
      await _open(tester);

      final tiles = tester
          .widgetList(
            find.byWidgetPredicate((w) {
              final key = w.key;
              return key is ValueKey<String> &&
                  key.value.startsWith('category-tile-');
            }),
          )
          .map(
            (w) => (w.key! as ValueKey<String>).value.substring(
              'category-tile-'.length,
            ),
          )
          .toList();
      expect(tiles, [
        'Food',
        'Transportation',
        'Utilities',
        'Rent',
        'Shopping',
        'Education',
        'Healthcare',
        'more',
      ]);
      // No second, differently named copy of the starting category.
      expect(find.text('Food & Dining'), findsNothing);
      expect(find.text('Transport'), findsOneWidget);
    });

    testWidgets('a category picked from More takes the last tile', (
      tester,
    ) async {
      final harness = await _open(tester);

      await _tap(tester, find.byKey(const ValueKey('category-tile-more')));
      await _tap(tester, find.text('Entertainment'));
      expect(
        find.byKey(const ValueKey('category-tile-Entertainment')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('category-tile-Healthcare')),
        findsNothing,
      );

      await _amount(tester, '50');
      await _save(tester, 'Save expense');
      final expense = harness.adapter
          .calls('POST', '/expenses')
          .single
          .jsonBody!;
      expect(expense['categoryId'], _serverCategories[1].id);
    });
  });

  group('wallet dropdown', () {
    testWidgets('always offers Cash, Bank and E-wallet', (tester) async {
      final harness = await _open(tester);

      await _tap(tester, find.text('Cash Wallet'));
      expect(_option(qaAccountId), findsOneWidget);
      expect(_option(_newId('bank', 'Bank')), findsOneWidget);
      expect(_option(_newId('ewallet', 'E-wallet')), findsOneWidget);
      expect(find.text('₱0.00'), findsNWidgets(2));

      // Choosing one creates nothing yet.
      await _tap(tester, _option(_newId('bank', 'Bank')));
      expect(find.textContaining('Balance after: ₱0.00'), findsOneWidget);
      expect(harness.adapter.calls('POST', '/accounts'), isEmpty);
    });

    testWidgets('a new wallet is created when the entry is saved', (
      tester,
    ) async {
      final harness = await _open(tester);

      await _tap(tester, find.text('Cash Wallet'));
      await _tap(tester, _option(_newId('ewallet', 'E-wallet')));
      await _amount(tester, '120');
      await _save(tester, 'Save expense');

      final wallet = harness.adapter
          .calls('POST', '/accounts')
          .single
          .jsonBody!;
      expect(wallet['name'], 'E-wallet');
      expect(wallet['type'], 'ewallet');
      expect(wallet['openingBalance'], '0.00');
      final expense = harness.adapter
          .calls('POST', '/expenses')
          .single
          .jsonBody!;
      expect(expense['accountId'], _createdWalletId);
    });

    testWidgets('offline, a wallet that does not exist yet is explained', (
      tester,
    ) async {
      final harness = await _open(tester, online: false);

      await _tap(tester, find.text('Cash Wallet'));
      await _tap(tester, _option(_newId('bank', 'Bank')));
      await _amount(tester, '120');
      await tester.tap(find.text('Save expense'));
      await tester.pump();

      expect(
        find.text('Connect to the internet to use Bank the first time.'),
        findsOneWidget,
      );
      expect(harness.adapter.calls('POST', '/accounts'), isEmpty);
      expect(harness.adapter.calls('POST', '/expenses'), isEmpty);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    test('keeps real wallets and fills in only the missing kinds', () {
      expect(walletChoices(const [_bank, _cash]).map((w) => w.name), [
        'Cash Wallet',
        'BPI',
        'E-wallet',
      ]);
      expect(walletChoices(const []).map((w) => w.type), [
        'cash',
        'bank',
        'ewallet',
      ]);
    });

    test('reads back a wallet name that contains a colon', () {
      final choice = parseNewWalletChoice(_newId('bank', 'My: bank'))!;
      expect(choice.name, 'My: bank');
      expect(choice.type, 'bank');
      expect(parseNewWalletChoice(qaAccountId), isNull);
    });
  });

  group('transfer destination', () {
    testWidgets('lists banks and e-wallets, without cash when sending cash', (
      tester,
    ) async {
      await _open(tester, type: 'transfer');

      await _tap(tester, find.text('To'));
      expect(find.text('Transfer to'), findsOneWidget);
      expect(find.text('Banks'), findsOneWidget);
      expect(find.text('E-wallets'), findsOneWidget);
      for (final name in [...kBankChoices, ...kEwalletChoices]) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      expect(find.text('Cash on hand'), findsNothing);
      expect(find.text('Other banks'), findsOneWidget);
      expect(find.text('Add more'), findsOneWidget);
    });

    testWidgets('keeps cash available when sending from a bank', (
      tester,
    ) async {
      await _open(tester, type: 'transfer', accounts: const [_bank, _cash]);

      await _tap(tester, find.text('To'));
      expect(find.text('Cash on hand'), findsOneWidget);
      // The wallet money comes from is not offered, even as a suggestion.
      expect(
        find.descendant(of: find.byType(Wrap), matching: find.text('BPI')),
        findsNothing,
      );
    });

    testWidgets('creates the chosen e-wallet and sends to it', (tester) async {
      final harness = await _open(tester, type: 'transfer');

      await _tap(tester, find.text('To'));
      await _tap(tester, find.text('GCash'));
      expect(harness.adapter.calls('POST', '/accounts'), isEmpty);

      await _amount(tester, '300');
      await _save(tester, 'Save transfer');

      final wallet = harness.adapter
          .calls('POST', '/accounts')
          .single
          .jsonBody!;
      expect(wallet['name'], 'GCash');
      expect(wallet['type'], 'ewallet');
      final transfer = harness.adapter
          .calls('POST', '/transfers')
          .single
          .jsonBody!;
      expect(transfer['fromAccountId'], qaAccountId);
      expect(transfer['toAccountId'], _createdWalletId);
      expect(transfer['notes'], 'Transfer: Cash Wallet → GCash');
    });

    testWidgets('Other banks takes a bank that is not listed', (tester) async {
      await _open(tester, type: 'transfer');

      await _tap(tester, find.text('To'));
      await _tap(tester, find.text('Other banks'));
      await tester.enterText(
        find.byKey(const ValueKey('new-wallet-name')),
        'Maribank',
      );
      await tester.pump();
      await _tap(tester, find.text('Use this wallet'));

      expect(find.text('Maribank'), findsOneWidget);
    });
  });

  group('income source "Other"', () {
    testWidgets('asks for the type and saves what was typed', (tester) async {
      final harness = await _open(tester, type: 'income');

      await _tap(tester, find.text('Other'));
      expect(find.text('What kind of income is it?'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Income type'),
        'Side job',
      );
      await _tap(tester, find.text('Done'));
      // The pill now carries the typed name.
      expect(find.text('Side job'), findsOneWidget);
      expect(find.text('Other'), findsNothing);

      await _amount(tester, '700');
      await _save(tester, 'Save income');
      final income = harness.adapter.calls('POST', '/income').single.jsonBody!;
      expect(income['source'], 'Side job');
    });

    testWidgets('choosing another source afterwards replaces it', (
      tester,
    ) async {
      final harness = await _open(tester, type: 'income');

      await _tap(tester, find.text('Other'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Income type'),
        'Gift',
      );
      await _tap(tester, find.text('Done'));
      await _tap(tester, find.text('Freelance'));
      await _amount(tester, '700');
      await _save(tester, 'Save income');

      expect(
        harness.adapter.calls('POST', '/income').single.jsonBody!['source'],
        'Freelance',
      );
    });

    testWidgets('an income name does not follow into an expense', (
      tester,
    ) async {
      final harness = await _open(tester, type: 'income');

      await _tap(tester, find.text('Other'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Income type'),
        'Gift',
      );
      await _tap(tester, find.text('Done'));
      await _tap(tester, find.text('Expense'));
      await _amount(tester, '40');
      await _save(tester, 'Save expense');

      expect(
        harness.adapter
            .calls('POST', '/expenses')
            .single
            .jsonBody!['description'],
        'Expense',
      );
    });
  });

  group('small phone labels', () {
    // The test font draws every letter far wider than the phone's font, so
    // text is scaled down to stand in for real letter widths.
    bool isCut(WidgetTester tester, String label) => tester
        .renderObject<RenderParagraph>(find.text(label))
        .didExceedMaxLines;

    testWidgets('date and note buttons are never cut off', (tester) async {
      await _open(tester, viewport: const Size(360, 740));
      expect(isCut(tester, 'Add note'), isFalse);
      expect(isCut(tester, 'Today'), isFalse);
    });

    testWidgets('transfer wallet names can use a second line', (tester) async {
      await _open(tester, type: 'transfer', viewport: const Size(360, 740));
      await _tap(tester, find.text('To'));
      await _tap(tester, find.text('BPI'));

      expect(tester.widget<Text>(find.text('BPI')).maxLines, 2);
      expect(tester.widget<Text>(find.text('Cash Wallet')).maxLines, 2);
    });
  });

  group('phone keyboard', () {
    testWidgets('opens for a new entry', (tester) async {
      await _open(tester);
      expect(tester.testTextInput.isVisible, isTrue);
    });

    for (final mode in ['expense', 'income', 'transfer']) {
      testWidgets('Save stays above the keyboard on a small phone ($mode)', (
        tester,
      ) async {
        await _open(tester, type: mode, viewport: const Size(360, 740));

        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        addTearDown(tester.view.resetViewInsets);
        await qaSettle(tester);

        final save = tester.getRect(find.byType(PillButton));
        expect(save.bottom, lessThanOrEqualTo(740 - 320));
        expect(save.top, greaterThan(0));
        // The amount stays in view too.
        final amount = tester.getRect(
          find.byKey(const ValueKey('transaction-amount')),
        );
        expect(amount.bottom, lessThanOrEqualTo(save.top));
      });
    }
  });
}
