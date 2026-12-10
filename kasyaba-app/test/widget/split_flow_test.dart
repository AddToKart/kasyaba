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

void main() {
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
      expect(find.byKey(const ValueKey('split-breakdown')), findsOneWidget);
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

    testWidgets('pay counts only after "Yes, I got paid"', (tester) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const DashboardScreen(),
        overrides: _data(qaSplitJson(paid: false)),
        viewport: _tall,
      );

      expect(find.byKey(const ValueKey('payday-card')), findsOneWidget);
      expect(harness.adapter.calls('POST', '/allocation/pay'), isEmpty);

      await tester.tap(find.text('Yes, I got paid'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      final sent = harness.adapter.calls('POST', '/allocation/pay').single;
      expect(sent.jsonBody!['amount'], '100000.00');
    });

    testWidgets('payday asks about paying Savings back on its own card', (
      tester,
    ) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const DashboardScreen(),
        overrides: _data(qaSplitJson(paid: false, owedToSavings: 500)),
        viewport: _tall,
      );

      expect(find.byKey(const ValueKey('payback-card')), findsNothing);
      expect(find.byKey(const ValueKey('savings-used-card')), findsNothing);
      await tester.tap(find.text('Yes, I got paid'));
      await qaSettle(tester);

      // Nothing is saved until the pay-back question is answered.
      expect(harness.adapter.calls('POST', '/allocation/pay'), isEmpty);
      expect(find.text('Pay back ₱500.00 to Savings?'), findsOneWidget);
      expect(
        find.text('You used it last month when your money ran out.'),
        findsOneWidget,
      );
      expect(find.text("THIS MONTH'S SPLIT"), findsOneWidget);
      final savings = tester.widget<Text>(
        find.byKey(const ValueKey('payback-preview-savings')),
      );
      expect(savings.data, '₱25,500.00');

      await tester.tap(find.text('Yes, pay it back'));
      await tester.pumpAndSettle(const Duration(seconds: 5));
      final sent = harness.adapter.calls('POST', '/allocation/pay').single;
      expect(sent.jsonBody!['payBack'], isTrue);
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

      // Wants has ₱1,200, so ₱500 has to come from somewhere else.
      expect(find.byKey(const ValueKey('used-up-title')), findsOneWidget);
      expect(find.text('Not enough in Wants'), findsOneWidget);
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

      await tester.tap(find.byKey(const ValueKey('setup-add-bill')));
      await qaSettle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('setup-bill-name')),
        'Rent',
      );
      await tester.enterText(
        find.byKey(const ValueKey('setup-bill-amount')),
        '65000',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('setup-bill-day')));
      await qaSettle(tester);
      await tester.tap(find.text('Every 5th').last);
      await qaSettle(tester);
      await tester.tap(find.widgetWithText(PillButton, 'Add bill'));
      await qaSettle(tester);
      expect(find.text('Rent'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);

      // Bills is worked out from the bill and cannot be typed in.
      expect(find.text('STEP 4 OF 4'), findsOneWidget);
      expect(find.text('Split what is left'), findsOneWidget);
      expect(find.text('Set from your bills'), findsOneWidget);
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
          '₱101,000.00 out of ₱100,000.00. Lower Savings or Extras by 1% so it '
          'adds up to 100%.',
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

      await tester.tap(find.text('Open my dashboard'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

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
      // Wants goes to Savings unless the user says otherwise.
      await tester.tap(find.byKey(const ValueKey('move-to-needs')));
      await tester.enterText(find.byKey(const ValueKey('move-amount')), '1500');
      await tester.pump();
      expect(find.text('Wants only has ₱1,200.00.'), findsOneWidget);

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
      expect(find.text('From Needs: ₱5,000.00 → ₱3,300.00'), findsOneWidget);

      await tester.tap(find.text('Save expense'));
      await tester.pumpAndSettle(const Duration(seconds: 8));

      final sent = harness.adapter.calls('POST', '/expenses').single.jsonBody!;
      expect(sent['bucketKey'], 'needs');
      expect(sent.containsKey('coverFrom'), isFalse);
    });

    testWidgets('setup shows what is inside each part and where savings are', (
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
          'Your Bills take 0%. Split the rest between Savings and Extras so '
          'the total is 100%.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('savings-place-Bank')));
      await tester.pump();
      for (final entry in const {'savings': '20', 'wants': '80'}.entries) {
        await tester.enterText(
          find.byKey(ValueKey('setup-percent-${entry.key}')),
          entry.value,
        );
        await tester.pump();
      }
      await tester.tap(find.text('Finish setup'));
      await qaSettle(tester);
      await tester.tap(find.text('Open my dashboard'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      final plan = harness.adapter.calls('PUT', '/allocation').single.jsonBody!;
      final savings = (plan['buckets'] as List)[1] as Map;
      expect(savings['note'], 'Bank');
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
      await tester.tap(find.byKey(const ValueKey('setup-add-bill')));
      await qaSettle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('setup-bill-name')),
        'Phone plan',
      );
      await tester.enterText(
        find.byKey(const ValueKey('setup-bill-amount')),
        '1000',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('setup-bill-day')));
      await qaSettle(tester);
      await tester.tap(find.text('Every 5th').last);
      await qaSettle(tester);
      await tester.tap(find.widgetWithText(PillButton, 'Add bill'));
      await qaSettle(tester);
      await next('Continue');

      expect(find.text('STEP 3 OF 3'), findsOneWidget);
      expect(
        find.text(
          'Your Bills went up to 66%. Fix Savings or Extras so the total is '
          '100%.',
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
            'Extras.',
        'Your Extras left changes today: ₱1,200.00 → ₱200.00.',
        'Save changes',
        'Calculated on your device. Your numbers stay yours.',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(tester.takeException(), isNull);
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
    for (final name in ['Needs', 'Savings', 'Wants', 'Rent']) {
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

    expect(split.noteFor(entry(bucketKey: 'wants')), 'from Wants');
    expect(
      split.noteFor(entry(bucketKey: 'wants', coveredFrom: 'savings')),
      'from Savings',
    );
    expect(split.noteFor(entry()), isNull);
  });
}
