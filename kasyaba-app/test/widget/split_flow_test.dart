// The monthly split: Home, the "Did you get paid?" card, the used-up sheet,
// quick setup, My setup and the part shown on each Activity line.

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kasyaba/core/auth/auth_provider.dart';
import 'package:kasyaba/core/database/cache_service.dart';
import 'package:kasyaba/core/database/database.dart';
import 'package:kasyaba/core/database/database_provider.dart';
import 'package:kasyaba/core/providers/allocation_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/split_math.dart';
import 'package:kasyaba/features/dashboard/screens/dashboard_screen.dart';
import 'package:kasyaba/features/setup/screens/my_setup_screen.dart';
import 'package:kasyaba/features/setup/screens/setup_screen.dart';
import 'package:kasyaba/features/transactions/screens/add_transaction_screen.dart';
import 'package:kasyaba/shared/widgets/pill_button.dart';

import 'support/qa_harness.dart';

const _tall = Size(420, 3200);

List<Override> _data(Map<String, dynamic> split, {List<BillItem>? bills}) =>
    qaDefaultDataOverrides(split: SplitSummary.fromJson(split), bills: bills);

QaHttpResponse _ok(Object? data) =>
    QaHttpResponse.ok(<String, dynamic>{'data': data});

Future<void> _addBill(
  WidgetTester tester, {
  required int row,
  required String name,
  required String amount,
  required int day,
}) async {
  await tester.tap(find.byKey(const ValueKey('setup-add-bill')));
  await qaSettle(tester);
  await tester.enterText(find.byKey(ValueKey('setup-bill-name-$row')), name);
  await tester.enterText(
    find.byKey(ValueKey('setup-bill-amount-$row')),
    amount,
  );
  await tester.pump();
  await tester.tap(find.byKey(ValueKey('setup-bill-day-$row')));
  await qaSettle(tester);
  await tester.tap(find.byKey(ValueKey('due-day-$day')));
  await qaSettle(tester);
}

void main() {
  testWidgets('Home lists what is left of each part this month', (tester) async {
    final json = qaSplitJson(wantsLeft: 1700);
    // The ₱65,000 of bills is paid: nothing is in the part or held for it.
    final needs = (json['buckets'] as List).first as Map;
    needs['balance'] = 0;
    needs['reserved'] = 0;
    final now = DateTime.now();
    await QaHarness().pumpScreen(
      tester,
      const DashboardScreen(),
      overrides: qaDefaultDataOverrides(
        split: SplitSummary.fromJson(json),
        bills: [
          BillItem(
            id: 'rent',
            name: 'Rent',
            amount: 65000,
            dueDate: DateTime(now.year, now.month, 1),
            status: 'paid',
          ),
        ],
      ),
      viewport: const Size(390, 2000),
    );
    await qaSettle(tester);

    String text(String key) =>
        tester.widget<Text>(find.byKey(ValueKey(key))).data!;
    expect(find.text('Your money this month'), findsOneWidget);
    expect(find.byKey(const ValueKey('money-bills-paid')), findsOneWidget);
    expect(text('money-left-needs'), '₱0.00');
    expect(text('money-total-needs'), '₱65,000.00');
    expect(text('money-left-savings'), '₱25,000.00');
    expect(text('money-left-wants'), '₱1,700.00');
    // ₱0 + ₱25,000 + ₱1,700 of the ₱100,000 pay.
    expect(text('money-left-total'), '₱26,700.00');
    expect(text('money-total-total'), '₱100,000.00');

    // The eye hides these too.
    await tester.tap(find.byKey(const ValueKey('left-to-spend-visibility')));
    await tester.pump();
    expect(text('money-left-total'), '₱•••••');
  });

  test('the two default parts show their new names, older plans too', () {
    expect(partDisplayName('Needs', 'needs'), 'Recurring bills');
    expect(partDisplayName('Bills', 'needs'), 'Recurring bills');
    expect(partDisplayName('Wants', 'wants'), 'Personal spending');
    expect(partDisplayName('Extras', 'wants'), 'Personal spending');
    // A name the user typed stays.
    expect(partDisplayName('Fun', 'wants'), 'Fun');
    expect(partDisplayName('Bills', 'custom'), 'Bills');
  });
  group('Home', () {
    testWidgets('shows what is left outside Savings and how it was split', (
      tester,
    ) async {
      await QaHarness().pumpScreen(
        tester,
        const DashboardScreen(),
        overrides: _data(qaSplitJson()),
        viewport: _tall,
      );

      final amount = find.byKey(const ValueKey('left-to-spend-amount'));
      expect(amount, findsOneWidget);
      expect(
        find.descendant(
          of: amount,
          matching: find.textContaining('1,200'),
          matchRoot: true,
        ),
        findsWidgets,
      );
      expect(find.byKey(const ValueKey('money-this-month')), findsOneWidget);
      expect(find.text('Your split'), findsNothing);
      // The eye is at the far right; the "?" stays by what it explains.
      final eye = find.byKey(const ValueKey('left-to-spend-visibility'));
      expect(
        tester.getTopLeft(eye).dx,
        greaterThan(tester.getTopRight(find.text('PERSONAL SPENDING')).dx + 36),
      );
      // The money table comes after the spending habits.
      expect(
        tester.getTopLeft(find.text('Your money this month')).dy,
        greaterThan(tester.getTopLeft(find.text('Spending habits')).dy),
      );
      expect(find.byKey(const ValueKey('payday-card')), findsNothing);
      expect(find.byKey(const ValueKey('savings-used-card')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('asks for the split when there is none yet', (tester) async {
      await QaHarness().pumpScreen(
        tester,
        const DashboardScreen(),
        overrides: qaDefaultDataOverrides(split: SplitSummary.empty()),
        viewport: _tall,
      );

      expect(find.byKey(const ValueKey('setup-prompt')), findsOneWidget);
      expect(find.text('Set up my split'), findsOneWidget);
    });

    testWidgets('Home never asks "Did you get paid?": setup counted the pay', (
      tester,
    ) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const DashboardScreen(),
        // Even a summary with no pay in yet (a new pay period) shows the money
        // that is there, with no card in the way.
        overrides: _data(qaSplitJson(paid: false)),
        viewport: _tall,
      );

      expect(find.byKey(const ValueKey('payday-card')), findsNothing);
      expect(find.text('Yes, I got paid'), findsNothing);
      expect(find.text('Did you get paid?'), findsNothing);
      expect(find.byKey(const ValueKey('left-to-spend-amount')), findsOneWidget);
      expect(find.byKey(const ValueKey('money-this-month')), findsOneWidget);
      expect(harness.adapter.calls('POST', '/allocation/pay'), isEmpty);
    });

    group('adding the salary by hand', () {
      Future<void> pumpIncome(WidgetTester tester, QaHarness harness) async {
        final database = AppDatabase(NativeDatabase.memory());
        addTearDown(database.close);
        await harness.pumpScreen(
          tester,
          const AddTransactionScreen(),
          overrides: [
            ..._data(qaSplitJson()),
            databaseProvider.overrideWithValue(database),
            cacheServiceProvider.overrideWithValue(CacheService(database)),
          ],
          viewport: _tall,
        );
        harness.adapter.responder = (request) {
          if (request.path == '/auth/me') {
            return _ok(harness.adapter.authProfile);
          }
          return _ok(<String, dynamic>{});
        };
        // A running app has already restored the session before any save.
        ProviderScope.containerOf(
          tester.element(find.byType(AddTransactionScreen)),
        ).read(authProvider);
        await qaSettle(tester);
        await tester.tap(find.text('Income'));
        await qaSettle(tester);
      }

      testWidgets('a salary is split like the monthly pay', (tester) async {
        final harness = QaHarness();
        await pumpIncome(tester, harness);
        await tester.enterText(
          find.byKey(const ValueKey('transaction-amount')),
          '60000',
        );
        await tester.pump();

        // Only the three parts are listed; there is no separate "split" choice
        // and none of them is picked: a salary is split by the percentages.
        expect(find.byKey(const ValueKey('destination-split')), findsNothing);
        expect(find.text('Split it like my monthly pay'), findsNothing);
        for (final key in ['needs', 'savings', 'wants']) {
          expect(find.byKey(ValueKey('destination-$key')), findsOneWidget);
        }
        expect(
          find.byKey(const ValueKey('destination-pay-note')),
          findsOneWidget,
        );
        await tester.tap(find.widgetWithText(PillButton, 'Save income'));
        await tester.pumpAndSettle(const Duration(seconds: 5));

        final sent = harness.adapter.calls('POST', '/allocation/pay').single;
        expect(sent.jsonBody!['amount'], '60000.00');
        expect(harness.adapter.calls('POST', '/income'), isEmpty);
      });

      testWidgets('a part tapped for a salary gets all of it, and can be undone', (
        tester,
      ) async {
        final harness = QaHarness();
        await pumpIncome(tester, harness);
        await tester.enterText(
          find.byKey(const ValueKey('transaction-amount')),
          '500',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('destination-savings')));
        await tester.pump();
        expect(
          find.byKey(const ValueKey('destination-pay-note')),
          findsNothing,
        );
        // Tapping it again takes the salary back to the split.
        await tester.tap(find.byKey(const ValueKey('destination-savings')));
        await tester.pump();
        expect(
          find.byKey(const ValueKey('destination-pay-note')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('destination-savings')));
        await tester.pump();
        await tester.tap(find.widgetWithText(PillButton, 'Save income'));
        await tester.pumpAndSettle(const Duration(seconds: 5));

        expect(harness.adapter.calls('POST', '/allocation/pay'), isEmpty);
        final sent = harness.adapter.calls('POST', '/income').single.jsonBody!;
        expect(sent['bucketKey'], 'savings');
      });

      testWidgets('other income goes to Personal spending unless a part is tapped', (
        tester,
      ) async {
        final harness = QaHarness();
        await pumpIncome(tester, harness);
        await tester.tap(find.text('Freelance'));
        await tester.pump();
        await tester.enterText(
          find.byKey(const ValueKey('transaction-amount')),
          '800',
        );
        await tester.pump();
        expect(
          find.byKey(const ValueKey('destination-pay-note')),
          findsNothing,
        );
        await tester.tap(find.widgetWithText(PillButton, 'Save income'));
        await tester.pumpAndSettle(const Duration(seconds: 5));

        expect(harness.adapter.calls('POST', '/allocation/pay'), isEmpty);
        final sent = harness.adapter.calls('POST', '/income').single.jsonBody!;
        expect(sent['bucketKey'], 'wants');
      });
    });

    testWidgets('Savings that was used can be paid back or not', (
      tester,
    ) async {
      await QaHarness().pumpScreen(
        tester,
        const DashboardScreen(),
        overrides: _data(qaSplitJson(owedToSavings: 500)),
        viewport: _tall,
      );

      expect(find.byKey(const ValueKey('savings-used-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('pay-back-switch')), findsOneWidget);
    });
  });

  group('Add expense', () {
    testWidgets('more than the part holds asks where the rest comes from', (
      tester,
    ) async {
      final harness = QaHarness();
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      await harness.pumpScreen(
        tester,
        const AddTransactionScreen(),
        overrides: [
          ..._data(qaSplitJson()),
          databaseProvider.overrideWithValue(database),
          cacheServiceProvider.overrideWithValue(CacheService(database)),
        ],
        viewport: _tall,
      );
      harness.adapter.responder = (request) {
        if (request.path == '/auth/me') return _ok(harness.adapter.authProfile);
        if (request.path == '/expense-categories') {
          return _ok(
            request.isPost
                ? <String, dynamic>{
                    'id': '44444444-4444-4444-8444-444444444444',
                  }
                : <dynamic>[],
          );
        }
        return _ok(<String, dynamic>{});
      };
      ProviderScope.containerOf(
        tester.element(find.byType(AddTransactionScreen)),
      ).read(authProvider);
      await qaSettle(tester);

      await tester.enterText(
        find.byKey(const ValueKey('transaction-amount')),
        '1700',
      );
      await tester.pump();
      await tester.tap(find.text('More'));
      await qaSettle(tester);
      await tester.tap(find.text('Groceries'));
      await qaSettle(tester);

      await tester.tap(find.text('Save expense'));
      await qaSettle(tester);

      // Personal spending has ₱1,200, so ₱500 has to come from elsewhere.
      expect(find.byKey(const ValueKey('used-up-title')), findsOneWidget);
      expect(find.text('Not enough in Personal spending'), findsOneWidget);
      expect(harness.adapter.calls('POST', '/expenses'), isEmpty);

      await tester.tap(find.byKey(const ValueKey('take-from-savings')));
      await tester.pumpAndSettle(const Duration(seconds: 8));

      final sent = harness.adapter.calls('POST', '/expenses').single.jsonBody!;
      expect(sent['amount'], '1700.00');
      expect(sent['coverFrom'], 'savings');
    });
  });

  group('Quick setup', () {
    testWidgets('pay, bills, then percents that must reach 100', (
      tester,
    ) async {
      final harness = QaHarness();
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const SetupScreen()),
          GoRoute(path: '/dashboard', builder: (_, _) => const Text('home')),
        ],
      );
      addTearDown(router.dispose);
      await harness.pumpScreen(
        tester,
        MaterialApp.router(routerConfig: router),
        overrides: _data(qaSplitJson()),
        viewport: _tall,
      );
      harness.adapter.responder = (request) {
        if (request.path == '/auth/me') return _ok(harness.adapter.authProfile);
        if (request.path == '/bill-templates' && !request.isPost) {
          return _ok(<dynamic>[]);
        }
        return _ok(<String, dynamic>{});
      };

      await tester.tap(find.text('Employee'));
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);

      await tester.enterText(
        find.byKey(const ValueKey('setup-monthly-pay')),
        '100000',
      );
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);

      await _addBill(tester, row: 0, name: 'Rent', amount: '65000', day: 5);
      expect(find.text('Every 5th'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);

      // Bills is worked out from the bill and cannot be typed in.
      expect(find.text('QUESTION 4 OF 4'), findsOneWidget);
      expect(find.text('Split what is left'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('setup-meaning-needs')),
        findsOneWidget,
      );
      final bills = find.byKey(const ValueKey('setup-percent-needs'));
      expect(tester.widget<Text>(bills).data, '65%');

      Future<void> percent(String key, String value) async {
        await tester.enterText(
          find.byKey(ValueKey('setup-percent-$key')),
          value,
        );
        await tester.pump();
      }

      await percent('savings', '25');
      await tester.tap(find.text('Finish setup'));
      await qaSettle(tester);
      expect(find.text('Make the total 100% to continue.'), findsOneWidget);

      await percent('wants', '11');
      expect(find.text('OVER BY'), findsOneWidget);
      expect(find.text('₱1,000.00 (1%)'), findsOneWidget);
      expect(
        find.text(
          '₱101,000.00 out of ₱100,000.00. Lower Savings or Personal spending '
          'by 1% so it adds up to 100%.',
        ),
        findsOneWidget,
      );

      await percent('wants', '10');
      expect(find.text('ALL SET'), findsOneWidget);
      expect(
        find.text('₱100,000.00 out of ₱100,000.00. Every peso has a place.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Finish setup'));
      await qaSettle(tester);
      expect(find.text('Open my dashboard'), findsOneWidget);
      // Nothing is saved until the last page.
      expect(harness.adapter.calls('PUT', '/allocation'), isEmpty);

      // Nothing is asked here any more: whether the pay came is answered on
      // Home, and bills due earlier stay unpaid until marked in Bills.
      expect(find.textContaining('Did you get your'), findsNothing);
      expect(find.textContaining('Due earlier this month'), findsNothing);
      expect(find.byKey(const ValueKey('setup-got-paid')), findsNothing);

      await tester.tap(find.text('Open my dashboard'));
      await tester.pumpAndSettle(const Duration(seconds: 5));
      expect(harness.adapter.calls('POST', '/allocation/pay'), isEmpty);

      final plan = harness.adapter.calls('PUT', '/allocation').single.jsonBody!;
      expect(plan['monthlyIncome'], '100000.00');
      expect(
        [for (final part in plan['buckets'] as List) part['percent']],
        [65, 25, 10],
      );
      final bill = harness.adapter
          .calls('POST', '/bill-templates')
          .single
          .jsonBody!;
      expect(bill['name'], 'Rent');
      expect(bill['dayOfMonth'], 5);
      // A due day that already passed is done, not overdue: only the next due
      // date is recorded, never one before today.
      final startsOn = DateTime.parse(bill['startsOn'].toString());
      final now = DateTime.now();
      expect(startsOn.isBefore(DateTime(now.year, now.month, now.day)), isFalse);
      expect(plan['payday'], 30);
      expect(
        [for (final part in plan['buckets'] as List) part['name']],
        ['Recurring bills', 'Savings', 'Personal spending'],
      );
    });

    testWidgets('someone not working or studying cannot use the app', (
      tester,
    ) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const SetupScreen(),
        overrides: _data(qaSplitJson()),
        viewport: _tall,
      );
      final link = find.byKey(const ValueKey('setup-not-working-or-studying'));
      final title = find.byKey(const ValueKey('not-for-you-title'));

      await tester.tap(link);
      await qaSettle(tester);
      expect(title, findsOneWidget);
      expect(find.text('Continue'), findsNothing);

      // The arrow returns to the question.
      await tester.tap(find.byTooltip('Back'));
      await qaSettle(tester);
      expect(title, findsNothing);
      expect(find.text('Employee'), findsOneWidget);

      // "Go back" signs them out.
      await tester.tap(link);
      await qaSettle(tester);
      await tester.tap(find.text('Go back'));
      await qaSettle(tester);
      expect(harness.storage.values['access_token'], isNull);
    });

    testWidgets('having no monthly bills goes on to the split', (
      tester,
    ) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const SetupScreen(),
        overrides: _data(qaSplitJson()),
        viewport: _tall,
      );
      final none = find.byKey(const ValueKey('setup-no-bills'));

      await tester.tap(find.text('Employee'));
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('setup-monthly-pay')),
        '10000',
      );
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);
      await tester.tap(none);
      await qaSettle(tester);

      expect(find.text('QUESTION 4 OF 4'), findsOneWidget);
      expect(
        find.textContaining('You have no monthly bills.'),
        findsOneWidget,
      );
    });

    testWidgets('a half-filled bill is not let through', (tester) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const SetupScreen(),
        overrides: _data(qaSplitJson()),
        viewport: _tall,
      );
      harness.adapter.responder = (request) {
        if (request.path == '/auth/me') return _ok(harness.adapter.authProfile);
        return _ok(<dynamic>[]);
      };

      await tester.tap(find.text('Employee'));
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);
      // Pay day is no longer asked: it is the 30th.
      expect(
        find.text('Which day of the month do you get it?'),
        findsNothing,
      );
      await tester.enterText(
        find.byKey(const ValueKey('setup-monthly-pay')),
        '10000',
      );
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);

      await tester.tap(find.byKey(const ValueKey('setup-add-bill')));
      await qaSettle(tester);
      expect(find.text('Type a name'), findsOneWidget);
      expect(find.text('Every 1st'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('setup-bill-amount-0')),
        '500',
      );
      await tester.pump();
      expect(
        find.text('Give each bill a name and an amount.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);
      expect(find.text('What are your monthly bills?'), findsOneWidget);

      // Removed from the due day sheet.
      await tester.tap(find.byKey(const ValueKey('setup-bill-day-0')));
      await qaSettle(tester);
      await tester.tap(find.byKey(const ValueKey('setup-bill-remove')));
      await qaSettle(tester);
      expect(find.text('Type a name'), findsNothing);
      expect(find.text('Give each bill a name and an amount.'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('What the setup note asked for', () {
    testWidgets('leftover money can be moved to a part the user picks', (
      tester,
    ) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const DashboardScreen(),
        overrides: _data(qaSplitJson()),
        viewport: _tall,
      );

      await tester.tap(find.byKey(const ValueKey('move-money')));
      await qaSettle(tester);
      // It goes to Savings unless the user says otherwise.
      await tester.tap(find.byKey(const ValueKey('move-to-needs')));
      await tester.enterText(find.byKey(const ValueKey('move-amount')), '1500');
      await tester.pump();
      expect(
        find.text('Personal spending only has ₱1,200.00.'),
        findsOneWidget,
      );

      await tester.enterText(find.byKey(const ValueKey('move-amount')), '700');
      await tester.pump();
      await tester.tap(find.widgetWithText(PillButton, 'Move'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      final sent = harness.adapter
          .calls('POST', '/allocation/moves')
          .single
          .jsonBody!;
      expect(
        [sent['fromKey'], sent['toKey'], sent['amount']],
        ['wants', 'needs', '700.00'],
      );
    });

    testWidgets('an expense can be taken from another part', (tester) async {
      final harness = QaHarness();
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      await harness.pumpScreen(
        tester,
        const AddTransactionScreen(),
        overrides: [
          ..._data(qaSplitJson(needsLeft: 5000)),
          databaseProvider.overrideWithValue(database),
          cacheServiceProvider.overrideWithValue(CacheService(database)),
        ],
        viewport: _tall,
      );
      harness.adapter.responder = (request) {
        if (request.path == '/auth/me') return _ok(harness.adapter.authProfile);
        if (request.path == '/expense-categories') {
          return _ok(
            request.isPost
                ? <String, dynamic>{
                    'id': '44444444-4444-4444-8444-444444444444',
                  }
                : <dynamic>[],
          );
        }
        return _ok(<String, dynamic>{});
      };
      ProviderScope.containerOf(
        tester.element(find.byType(AddTransactionScreen)),
      ).read(authProvider);
      await qaSettle(tester);

      await tester.enterText(
        find.byKey(const ValueKey('transaction-amount')),
        '1700',
      );
      await tester.pump();
      await tester.tap(find.text('More'));
      await qaSettle(tester);
      await tester.tap(find.text('Groceries'));
      await qaSettle(tester);
      await tester.tap(find.byKey(const ValueKey('change-from')));
      await qaSettle(tester);
      await tester.tap(find.byKey(const ValueKey('from-choice-needs')));
      await qaSettle(tester);
      expect(
        find.text('From Recurring bills: ₱5,000.00 → ₱3,300.00'),
        findsOneWidget,
      );

      await tester.tap(find.text('Save expense'));
      await tester.pumpAndSettle(const Duration(seconds: 8));

      final sent = harness.adapter.calls('POST', '/expenses').single.jsonBody!;
      expect(sent['bucketKey'], 'needs');
      expect(sent.containsKey('coverFrom'), isFalse);
    });

    testWidgets('the split page explains each part and can add one', (
      tester,
    ) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const SetupScreen(),
        overrides: _data(qaSplitJson()),
        viewport: _tall,
      );
      harness.adapter.responder = (request) {
        if (request.path == '/auth/me') return _ok(harness.adapter.authProfile);
        return _ok(<dynamic>[]);
      };

      Future<void> next() async {
        await tester.tap(find.text('Continue'));
        await qaSettle(tester);
      }

      await tester.tap(find.text('Student'));
      await tester.pump();
      await next();
      await tester.enterText(
        find.byKey(const ValueKey('setup-monthly-pay')),
        '10000',
      );
      await tester.pump();
      await next();
      await next();

      expect(
        find.text(
          'You have no monthly bills. Split your pay between Savings and '
          'Personal spending so the total is 100%.',
        ),
        findsOneWidget,
      );
      for (final gone in [
        'Set from your bills',
        'Set aside',
        'Free to spend',
        'Choose where each category comes from',
        'Where do you keep your savings?',
        'Tap a part to rename it.',
      ]) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
      await tester.tap(find.byKey(const ValueKey('setup-meaning-savings')));
      await qaSettle(tester);
      expect(
        find.text('The money you set aside. Your goals are paid from it.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Got it'));
      await qaSettle(tester);

      await tester.tap(find.byKey(const ValueKey('setup-add-part')));
      await qaSettle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('setup-part-name')),
        'Family',
      );
      await tester.tap(find.text('Add'));
      await qaSettle(tester);
      expect(find.text('Family'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove Family'));
      await qaSettle(tester);
      expect(find.text('Family'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a new monthly pay replaces the one filled in', (
      tester,
    ) async {
      final harness = QaHarness();
      final router = GoRouter(
        initialLocation: '/edit',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Text('home')),
          GoRoute(
            path: '/edit',
            builder: (_, _) => const SetupScreen(editing: true),
          ),
        ],
      );
      addTearDown(router.dispose);
      harness.adapter.responder = (request) {
        if (request.path == '/auth/me') return _ok(harness.adapter.authProfile);
        if (request.path == '/bill-templates') return _ok(<dynamic>[]);
        return _ok(<String, dynamic>{});
      };
      await harness.pumpScreen(
        tester,
        MaterialApp.router(routerConfig: router),
        overrides: _data(qaSplitJson()),
        viewport: _tall,
      );
      await qaSettle(tester);

      final field = find.byKey(const ValueKey('setup-monthly-pay'));
      String text() => tester.widget<TextField>(field).controller!.text;
      expect(text(), '100,000.00');
      // The figure filled in, commas and all, can be typed over.
      await tester.enterText(field, '100,0005');
      await tester.pump();
      expect(text(), '1,000,005');
      await tester.enterText(field, '120,000');
      await tester.pump();

      await tester.tap(find.text('Continue'));
      await qaSettle(tester);
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('setup-percent-savings')),
        '90',
      );
      await tester.pump();
      await tester.tap(find.text('Review changes'));
      await qaSettle(tester);
      expect(
        find.textContaining('This month’s pay becomes ₱120,000.00'),
        findsOneWidget,
      );
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      final plan = harness.adapter.calls('PUT', '/allocation').single.jsonBody!;
      expect(plan['monthlyIncome'], '120000.00');
      expect(plan['startNow'], true);
      // The pay already in follows, so Home shows the new figure.
      final pay = harness.adapter
          .calls('POST', '/allocation/pay')
          .single
          .jsonBody!;
      expect(pay['amount'], '120000.00');
    });

    testWidgets(
      'editing the setup in a period with no pay in does not make one up',
      (tester) async {
        final harness = QaHarness();
        final router = GoRouter(
          initialLocation: '/edit',
          routes: [
            GoRoute(path: '/', builder: (_, _) => const Text('home')),
            GoRoute(
              path: '/edit',
              builder: (_, _) => const SetupScreen(editing: true),
            ),
          ],
        );
        addTearDown(router.dispose);
        harness.adapter.responder = (request) {
          if (request.path == '/auth/me') {
            return _ok(harness.adapter.authProfile);
          }
          if (request.path == '/bill-templates') return _ok(<dynamic>[]);
          return _ok(<String, dynamic>{});
        };
        await harness.pumpScreen(
          tester,
          MaterialApp.router(routerConfig: router),
          // A new pay period: the salary has not been added yet.
          overrides: _data(qaSplitJson(paid: false)),
          viewport: _tall,
        );
        await qaSettle(tester);

        await tester.enterText(
          find.byKey(const ValueKey('setup-monthly-pay')),
          '120,000',
        );
        await tester.pump();
        await tester.tap(find.text('Continue'));
        await qaSettle(tester);
        await tester.tap(find.text('Continue'));
        await qaSettle(tester);
        await tester.enterText(
          find.byKey(const ValueKey('setup-percent-savings')),
          '90',
        );
        await tester.pump();
        await tester.tap(find.text('Review changes'));
        await qaSettle(tester);
        expect(find.textContaining('This month’s pay becomes'), findsNothing);
        await tester.tap(find.text('Save changes'));
        await tester.pumpAndSettle(const Duration(seconds: 5));

        expect(harness.adapter.calls('PUT', '/allocation'), hasLength(1));
        expect(harness.adapter.calls('POST', '/allocation/pay'), isEmpty);
      },
    );

    testWidgets('money is moved by hand from Activity\'s add sheet', (
      tester,
    ) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const AddTransactionScreen(),
        overrides: _data(qaSplitJson()),
        viewport: _tall,
      );
      await tester.tap(find.text('Transfer'));
      await qaSettle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('transaction-amount')),
        '1300',
      );
      await tester.pump();
      // Spending money goes to Savings unless changed, and only what is there.
      expect(
        find.text('Personal spending only has ₱1,200.00.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('transaction-amount')),
        '200',
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(PillButton, 'Move money'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      final sent = harness.adapter
          .calls('POST', '/allocation/moves')
          .single
          .jsonBody!;
      expect(sent['fromKey'], 'wants');
      expect(sent['toKey'], 'savings');
      expect(sent['amount'], '200.00');
    });

    testWidgets('Edit my setup reads like the pictures', (tester) async {
      final harness = QaHarness();
      final router = GoRouter(
        initialLocation: '/edit',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Text('home')),
          GoRoute(
            path: '/edit',
            builder: (_, _) => const SetupScreen(editing: true),
          ),
        ],
      );
      addTearDown(router.dispose);
      harness.adapter.responder = (request) {
        if (request.path == '/auth/me') return _ok(harness.adapter.authProfile);
        if (request.path == '/bill-templates' && !request.isPost) {
          return _ok(<dynamic>[
            {
              'id': 't1',
              'name': 'Rent',
              'defaultAmount': '65000.00',
              'recurrence': 'monthly',
              'dayOfMonth': 5,
            },
          ]);
        }
        return _ok(<String, dynamic>{});
      };
      await harness.pumpScreen(
        tester,
        MaterialApp.router(routerConfig: router),
        overrides: _data(qaSplitJson()),
        viewport: _tall,
      );
      await qaSettle(tester);

      Future<void> next(String label) async {
        await tester.tap(find.text(label));
        await qaSettle(tester);
      }

      expect(find.text('EDIT MY SETUP'), findsOneWidget);
      await next('Continue');
      await _addBill(tester, row: 1, name: 'Phone plan', amount: '1000', day: 5);
      await next('Continue');

      expect(find.text('STEP 3 OF 3'), findsOneWidget);
      expect(
        find.text(
          'Your Recurring bills went up to 66%. Fix Savings or Personal '
          'spending so the total is 100%.',
        ),
        findsOneWidget,
      );
      expect(find.text('OVER BY'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('setup-percent-wants')),
        '9',
      );
      await tester.pump();
      await next('Review changes');

      for (final text in [
        'Check your changes',
        'Here is your new split. Monthly pay stays ₱100,000.00.',
        '65% → 66% · added Phone plan',
        '25% · no change',
        '10% → 9%',
        '✓ 100% · ₱100,000.00',
        'WHEN SHOULD THIS START?',
        'This month stays the same. Best if you already spent from your '
            'Personal spending.',
        'Your Personal spending left changes today: ₱1,200.00 → ₱200.00.',
        'Save changes',
        'Calculated on your device. Your numbers stay yours.',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a saved bill is changed in its own row', (tester) async {
      final harness = QaHarness();
      final router = GoRouter(
        initialLocation: '/edit',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Text('home')),
          GoRoute(
            path: '/edit',
            builder: (_, _) => const SetupScreen(editing: true),
          ),
        ],
      );
      addTearDown(router.dispose);
      harness.adapter.responder = (request) {
        if (request.path == '/auth/me') return _ok(harness.adapter.authProfile);
        if (request.path == '/bill-templates' && !request.isPost) {
          return _ok(<dynamic>[
            {
              'id': 't1',
              'name': 'Rent',
              'defaultAmount': '17000.00',
              'recurrence': 'monthly',
              'dayOfMonth': 5,
            },
          ]);
        }
        return _ok(<String, dynamic>{});
      };
      await harness.pumpScreen(
        tester,
        MaterialApp.router(routerConfig: router),
        overrides: _data(qaSplitJson()),
        viewport: _tall,
      );
      await qaSettle(tester);
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);

      expect(find.text('17,000.00'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('setup-bill-amount-0')),
        '18000',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('setup-bill-day-0')));
      await qaSettle(tester);
      await tester.tap(find.byKey(const ValueKey('due-day-20')));
      await qaSettle(tester);
      expect(find.text('Every 20th'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await qaSettle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('setup-percent-wants')),
        '57',
      );
      await tester.pump();
      await tester.tap(find.text('Review changes'));
      await qaSettle(tester);
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      final sent = harness.adapter
          .calls('PATCH', '/bill-templates/t1')
          .single
          .jsonBody!;
      expect(sent['defaultAmount'], '18000.00');
      expect(sent['dayOfMonth'], 20);
    });
  });

  testWidgets('My setup shows the pay, the split and the monthly bills', (
    tester,
  ) async {
    await QaHarness().pumpScreen(
      tester,
      const MySetupScreen(),
      overrides: _data(
        qaSplitJson(),
        bills: [
          BillItem(
            id: 'b1',
            name: 'Rent',
            amount: 17000,
            dueDate: DateTime(2027, 1, 5),
            recurrence: 'monthly',
          ),
          BillItem(
            id: 'b2',
            name: 'Phone installment',
            amount: 1500,
            dueDate: DateTime(2027, 1, 6),
            recurrence: 'monthly',
            bucketKey: 'savings',
          ),
        ],
      ),
      viewport: _tall,
    );

    expect(find.byKey(const ValueKey('my-setup-pay')), findsOneWidget);
    for (final name in [
      'Recurring bills',
      'Savings',
      'Personal spending',
      'Rent',
    ]) {
      expect(find.text(name), findsWidgets, reason: name);
    }
    expect(find.text('YOUR BILLS · 1'), findsOneWidget);
    // A plan paid from Savings is not one of the bills.
    expect(find.text('Phone installment'), findsNothing);
    expect(find.text('Edit my setup'), findsOneWidget);
  });

  test('an Activity line names the part it came from', () {
    final split = SplitSummary.fromJson(qaSplitJson());
    TransactionEntry entry({String? bucketKey, String? coveredFrom}) =>
        TransactionEntry(
          id: '1',
          title: 'Lunch',
          amount: 500,
          isExpense: true,
          date: DateTime(2026, 12, 10),
          categoryName: 'Food',
          bucketKey: bucketKey,
          coveredFrom: coveredFrom,
        );

    expect(
      split.noteFor(entry(bucketKey: 'wants')),
      'from Personal spending',
    );
    expect(
      split.noteFor(entry(bucketKey: 'wants', coveredFrom: 'savings')),
      'from Savings',
    );
    expect(split.noteFor(entry()), isNull);
  });

  test('a deposit into a bought goal is marked Goal done', () {
    TransactionEntry deposit(String categoryName) => TransactionEntry(
      id: 'd1',
      title: 'Deposit to New phone',
      amount: 3000,
      isExpense: false,
      type: 'goal_deposit',
      date: DateTime(2026, 12, 13),
      categoryName: categoryName,
    );

    expect(deposit('Goal done').isGoalDone, isTrue);
    expect(deposit('Goal done').categoryUnderTitle, 'Goal deposit');
    expect(deposit('Goal deposit').isGoalDone, isFalse);
  });

  test('a bought goal is filed under Goal, not Shopping', () {
    TransactionEntry purchase(String categoryName) => TransactionEntry(
      id: 'e1',
      title: 'New phone',
      amount: 5000,
      isExpense: true,
      date: DateTime(2026, 12, 13),
      categoryName: categoryName,
      bucketKey: 'savings',
    );

    expect(purchase('Goal').isGoalPurchase, isTrue);
    // No category line under the name: the Goal achieved tag says it.
    expect(purchase('Goal').categoryUnderTitle, isNull);
    expect(purchase('Shopping').isGoalPurchase, isFalse);
    expect(purchase('Shopping').categoryUnderTitle, 'Shopping');
    expect(
      SplitSummary.fromJson(qaSplitJson()).noteFor(purchase('Goal')),
      'from Savings',
    );
  });

  test('money taken back off a goal is marked and names no part', () {
    final split = SplitSummary.fromJson(qaSplitJson());
    final entry = TransactionEntry(
      id: 't1',
      title: 'Taken out of New phone',
      amount: 1000,
      isExpense: false,
      type: 'goal_deposit',
      date: DateTime(2026, 12, 13),
      categoryName: 'Goal lowered',
    );

    expect(entry.isGoalTakeOut, isTrue);
    expect(entry.isMovement, isTrue);
    expect(entry.destinationName, isNull);
    expect(entry.categoryUnderTitle, 'Goal lowered');
    expect(split.noteFor(entry), isNull);
  });

  test('a goal deposit says which part paid for it', () {
    final split = SplitSummary.fromJson(qaSplitJson());
    TransactionEntry deposit({String? from}) => TransactionEntry(
      id: 'd2',
      title: 'Deposit to New phone',
      amount: 5000,
      isExpense: false,
      type: 'goal_deposit',
      date: DateTime(2026, 12, 13),
      categoryName: 'Goal deposit',
      coveredFrom: from,
    );

    expect(split.noteFor(deposit()), 'from Savings');
    expect(split.noteFor(deposit(from: 'wants')), 'from Personal spending');
  });
}
