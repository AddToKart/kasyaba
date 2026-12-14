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

void main() {
  testWidgets('Home lists what is left of each part this month', (tester) async {
    final json = qaSplitJson(wantsLeft: 1700);
    // The ₱65,000 for recurring bills was spent: none of it is left.
    final needs = (json['buckets'] as List).first as Map;
    needs['balance'] = 0;
    needs['spent'] = 65000;
    final wants = (json['buckets'] as List).last as Map;
    wants['balance'] = 1700;
    await QaHarness().pumpScreen(
      tester,
      const DashboardScreen(),
      overrides: qaDefaultDataOverrides(split: SplitSummary.fromJson(json)),
      viewport: const Size(390, 2000),
    );
    await qaSettle(tester);

    String text(String key) =>
        tester.widget<Text>(find.byKey(ValueKey(key))).data!;
    expect(find.text('Your money this month'), findsOneWidget);
    // Left is what the part holds; the total adds what was spent from it.
    expect(text('money-left-needs'), '₱0.00');
    expect(text('money-total-needs'), '₱65,000.00');
    expect(text('money-left-savings'), '₱25,000.00');
    expect(text('money-total-savings'), '₱25,000.00');
    expect(text('money-left-wants'), '₱1,700.00');
    expect(text('money-total-wants'), '₱10,500.00');
    expect(text('money-left-total'), '₱26,700.00');
    expect(text('money-total-total'), '₱100,500.00');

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

    group('adding income in Activity', () {
      Future<void> pumpIncome(
        WidgetTester tester,
        QaHarness harness, {
        bool estimate = false,
      }) async {
        final database = AppDatabase(NativeDatabase.memory());
        addTearDown(database.close);
        await harness.pumpScreen(
          tester,
          const AddTransactionScreen(),
          overrides: [
            ..._data(qaSplitJson(estimate: estimate)),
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

      Future<void> amount(WidgetTester tester, String value) async {
        await tester.enterText(
          find.byKey(const ValueKey('transaction-amount')),
          value,
        );
        await tester.pump();
      }

      Future<void> place(WidgetTester tester, String part, String value) async {
        await tester.enterText(find.byKey(ValueKey('allocate-$part')), value);
        await tester.pump();
      }

      PillButton save(WidgetTester tester) => tester.widget<PillButton>(
        find.widgetWithText(PillButton, 'Save income'),
      );

      String status(WidgetTester tester) =>
          tester.widget<Text>(find.byKey(const ValueKey('allocate-status'))).data!;

      testWidgets('income is placed part by part, with no automatic split', (
        tester,
      ) async {
        final harness = QaHarness();
        await pumpIncome(tester, harness);
        await amount(tester, '60000');

        // One field for each part and nothing placed for you.
        expect(find.byKey(const ValueKey('destination-split')), findsNothing);
        expect(find.byKey(const ValueKey('destination-pay-note')), findsNothing);
        for (final key in ['needs', 'savings', 'wants']) {
          expect(find.byKey(ValueKey('allocate-$key')), findsOneWidget);
          expect(
            tester
                .widget<TextField>(find.byKey(ValueKey('allocate-$key')))
                .controller!
                .text,
            isEmpty,
            reason: key,
          );
        }
        expect(status(tester), '₱60,000.00 left to place.');
        expect(save(tester).onPressed, isNull);

        await place(tester, 'needs', '30000');
        await place(tester, 'savings', '20000');
        expect(status(tester), '₱10,000.00 left to place.');
        expect(save(tester).onPressed, isNull);
        await place(tester, 'wants', '10000');
        expect(status(tester), 'Every peso has a place.');
        expect(save(tester).onPressed, isNotNull);

        await tester.tap(find.widgetWithText(PillButton, 'Save income'));
        await tester.pumpAndSettle(const Duration(seconds: 5));

        // Each part gets its own entry; the total is the amount typed.
        expect(harness.adapter.calls('POST', '/allocation/pay'), isEmpty);
        final sent = harness.adapter
            .calls('POST', '/income')
            .map((call) => call.jsonBody!)
            .toList();
        expect({for (final body in sent) body['bucketKey']: body['amount']}, {
          'needs': '30000.00',
          'savings': '20000.00',
          'wants': '10000.00',
        });
        // No estimate to replace, so none is asked for.
        expect(sent.every((body) => !body.containsKey('replacesEstimate')), true);
      });

      testWidgets('Rest puts what is left in a part', (tester) async {
        final harness = QaHarness();
        await pumpIncome(tester, harness);
        await amount(tester, '500');
        await place(tester, 'needs', '100');
        await tester.tap(find.byKey(const ValueKey('allocate-rest-wants')));
        await tester.pump();

        expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('allocate-wants')))
              .controller!
              .text,
          '400',
        );
        expect(status(tester), 'Every peso has a place.');
        expect(save(tester).onPressed, isNotNull);
        // Nothing is left to place, so there is no more Rest.
        expect(find.byKey(const ValueKey('allocate-rest-wants')), findsNothing);
      });

      testWidgets('placing more than the income is refused', (tester) async {
        final harness = QaHarness();
        await pumpIncome(tester, harness);
        await amount(tester, '100');
        await place(tester, 'needs', '150');

        expect(status(tester), 'Over by ₱50.00.');
        expect(save(tester).onPressed, isNull);
        expect(harness.adapter.calls('POST', '/income'), isEmpty);
      });

      testWidgets('the first real salary replaces the estimate, once', (
        tester,
      ) async {
        final harness = QaHarness();
        await pumpIncome(tester, harness, estimate: true);
        await amount(tester, '100000');

        final replace = find.byKey(const ValueKey('replace-estimate'));
        expect(replace, findsOneWidget);
        expect(tester.widget<Switch>(replace).value, isTrue);

        await place(tester, 'needs', '65000');
        await place(tester, 'savings', '25000');
        await place(tester, 'wants', '10000');
        await tester.tap(find.widgetWithText(PillButton, 'Save income'));
        await tester.pumpAndSettle(const Duration(seconds: 5));

        final sent = harness.adapter
            .calls('POST', '/income')
            .map((call) => call.jsonBody!)
            .toList();
        expect(sent, hasLength(3));
        // Only the first entry asks the server to drop the estimate.
        expect(sent.where((b) => b['replacesEstimate'] == true), hasLength(1));
        expect(sent.first['replacesEstimate'], true);
      });

      testWidgets('the switch can be turned off for extra money', (tester) async {
        final harness = QaHarness();
        await pumpIncome(tester, harness, estimate: true);
        await amount(tester, '800');
        await tester.tap(find.byKey(const ValueKey('replace-estimate')));
        await tester.pump();
        await place(tester, 'wants', '800');
        await tester.tap(find.widgetWithText(PillButton, 'Save income'));
        await tester.pumpAndSettle(const Duration(seconds: 5));

        final sent = harness.adapter.calls('POST', '/income').single.jsonBody!;
        expect(sent['bucketKey'], 'wants');
        expect(sent.containsKey('replacesEstimate'), isFalse);
      });

      testWidgets('other income never replaces the estimate', (tester) async {
        final harness = QaHarness();
        await pumpIncome(tester, harness, estimate: true);
        await tester.tap(find.text('Freelance'));
        await tester.pump();
        await amount(tester, '800');

        expect(find.byKey(const ValueKey('replace-estimate')), findsNothing);
        await place(tester, 'wants', '800');
        await tester.tap(find.widgetWithText(PillButton, 'Save income'));
        await tester.pumpAndSettle(const Duration(seconds: 5));
        final sent = harness.adapter.calls('POST', '/income').single.jsonBody!;
        expect(sent.containsKey('replacesEstimate'), isFalse);
      });

      testWidgets('a save that stops part-way does not add a part twice', (
        tester,
      ) async {
        final harness = QaHarness();
        await pumpIncome(tester, harness, estimate: true);
        var incomeCalls = 0;
        harness.adapter.responder = (request) {
          if (request.path == '/auth/me') {
            return _ok(harness.adapter.authProfile);
          }
          if (request.path == '/income' && request.isPost) {
            incomeCalls++;
            // The second part fails the first time round.
            if (incomeCalls == 2) {
              return const QaHttpResponse(
                statusCode: 400,
                payload: <String, dynamic>{
                  'error': <String, dynamic>{
                    'code': 'VALIDATION_ERROR',
                    'message': 'No',
                  },
                },
              );
            }
          }
          return _ok(<String, dynamic>{});
        };
        await amount(tester, '1000');
        await place(tester, 'needs', '600');
        await place(tester, 'wants', '400');
        await tester.tap(find.widgetWithText(PillButton, 'Save income'));
        await tester.pumpAndSettle(const Duration(seconds: 5));
        // The error message covers the button until it fades.
        await tester.pump(const Duration(seconds: 10));
        await tester.pumpAndSettle(const Duration(seconds: 5));
        expect(save(tester).onPressed, isNotNull);
        await tester.tap(find.widgetWithText(PillButton, 'Save income'));
        await tester.pumpAndSettle(const Duration(seconds: 5));

        final sent = harness.adapter
            .calls('POST', '/income')
            .map((call) => call.jsonBody!)
            .toList();
        // needs once, wants twice (failed, then saved): never needs again.
        expect(sent.where((b) => b['bucketKey'] == 'needs'), hasLength(1));
        expect(sent.where((b) => b['bucketKey'] == 'wants'), hasLength(2));
        expect(sent.where((b) => b['replacesEstimate'] == true), hasLength(1));
      });

      testWidgets('there is no switch once a real salary is in', (tester) async {
        final harness = QaHarness();
        await pumpIncome(tester, harness);
        await amount(tester, '800');
        expect(find.byKey(const ValueKey('replace-estimate')), findsNothing);
      });
    });

    testWidgets('Savings that was used is a warning in words, with no switch', (
      tester,
    ) async {
      await QaHarness().pumpScreen(
        tester,
        const DashboardScreen(),
        overrides: _data(qaSplitJson(owedToSavings: 500)),
        viewport: _tall,
      );

      expect(find.byKey(const ValueKey('savings-used-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('savings-used-note')), findsOneWidget);
      // No toggle, and no promise to pay it back on payday.
      expect(find.byKey(const ValueKey('pay-back-switch')), findsNothing);
      expect(find.byType(Switch), findsNothing);
      expect(find.textContaining('Pay it back on'), findsNothing);
      expect(find.textContaining('on payday'), findsNothing);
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

    testWidgets('the split page explains each part and has no Add Part', (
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

      // A student sees "income", never "pay" or "salary".
      expect(find.text('Split your income'), findsOneWidget);
      for (final gone in [
        'Set from your bills',
        'Set aside',
        'Free to spend',
        'Where do you keep your savings?',
        'Tap a part to rename it.',
      ]) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
      // The three parts are fixed: none can be added or removed.
      expect(find.byKey(const ValueKey('setup-add-part')), findsNothing);
      expect(find.byTooltip('Remove Family'), findsNothing);
      for (final name in [
        'Recurring bills',
        'Savings',
        'Personal spending',
      ]) {
        expect(find.text(name), findsWidgets, reason: name);
      }
      await tester.tap(find.byKey(const ValueKey('setup-meaning-savings')));
      await qaSettle(tester);
      expect(
        find.text('The money you set aside. Your goals are paid from it.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Got it'));
      await qaSettle(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the first question is headed "Pick the one that fits you."', (
      tester,
    ) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const SetupScreen(),
        overrides: _data(qaSplitJson()),
        viewport: _tall,
      );
      expect(find.text('Pick the one that fits you.'), findsOneWidget);
      expect(find.text('How does your money come in?'), findsNothing);
      expect(find.text('Employee'), findsOneWidget);
    });

    testWidgets(
      'quick setup says income for a student, salary for an employee',
      (tester) async {
        Future<void> through(WidgetTester tester, String who) async {
          final harness = QaHarness();
          await harness.pumpScreen(
            tester,
            const SetupScreen(),
            overrides: _data(qaSplitJson()),
            viewport: _tall,
          );
          harness.adapter.responder = (request) {
            if (request.path == '/auth/me') {
              return _ok(harness.adapter.authProfile);
            }
            return _ok(<dynamic>[]);
          };
          await tester.tap(find.text(who));
          await tester.pump();
          await tester.tap(find.text('Continue'));
          await qaSettle(tester);
        }

        await through(tester, 'Student');
        expect(
          find.textContaining('replace it with your real income later'),
          findsOneWidget,
        );
        expect(find.textContaining('salary'), findsNothing);
        await tester.enterText(
          find.byKey(const ValueKey('setup-monthly-pay')),
          '10000',
        );
        await tester.pump();
        await tester.tap(find.text('Continue'));
        await qaSettle(tester);
        expect(find.text('Split your income'), findsOneWidget);
        expect(find.textContaining('salary'), findsNothing);
        for (final entry in {
          'needs': '50',
          'savings': '20',
          'wants': '30',
        }.entries) {
          await tester.enterText(
            find.byKey(ValueKey('setup-percent-${entry.key}')),
            entry.value,
          );
        }
        await tester.pump();
        await tester.tap(find.text('Finish setup'));
        await qaSettle(tester);
        expect(find.textContaining('real income'), findsOneWidget);
        expect(find.textContaining('salary'), findsNothing);

        // An employee keeps the salary words.
        await tester.pumpWidget(const SizedBox());
        await through(tester, 'Employee');
        expect(
          find.textContaining('replace it with your real salary later'),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const ValueKey('setup-monthly-pay')),
          '10000',
        );
        await tester.pump();
        await tester.tap(find.text('Continue'));
        await qaSettle(tester);
        expect(find.text('Split your pay'), findsOneWidget);
      },
    );

    testWidgets('editing after a real salary: the new split waits for payday', (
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
        return _ok(<String, dynamic>{});
      };
      await harness.pumpScreen(
        tester,
        MaterialApp.router(routerConfig: router),
        overrides: _data(qaSplitJson()),
        viewport: _tall,
      );
      await qaSettle(tester);

      expect(find.text('EDIT MY SETUP'), findsOneWidget);
      expect(find.text('What is your monthly income?'), findsOneWidget);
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
      expect(find.text('STEP 2 OF 2'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('setup-percent-savings')),
        '30',
      );
      await tester.enterText(
        find.byKey(const ValueKey('setup-percent-wants')),
        '5',
      );
      await tester.pump();
      await tester.tap(find.text('Review changes'));
      await qaSettle(tester);

      expect(find.text('Check your changes'), findsOneWidget);
      expect(find.byKey(const ValueKey('setup-review-note')), findsOneWidget);
      expect(find.textContaining('starts on your next payday'), findsOneWidget);
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      final plan = harness.adapter.calls('PUT', '/allocation').single.jsonBody!;
      expect(plan['monthlyIncome'], '120000.00');
      // Setup never writes a salary: income is added in Activity.
      expect(harness.adapter.calls('POST', '/allocation/pay'), isEmpty);
      expect(harness.adapter.calls('POST', '/income'), isEmpty);
    });

    testWidgets('editing with only an estimate asks for the actual salary', (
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
        return _ok(<String, dynamic>{});
      };
      await harness.pumpScreen(
        tester,
        MaterialApp.router(routerConfig: router),
        overrides: _data(qaSplitJson(estimate: true)),
        viewport: _tall,
      );
      await qaSettle(tester);

      expect(find.text('What salary did you actually receive?'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('setup-monthly-pay')),
        '18,000',
      );
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('setup-percent-needs')),
        '50',
      );
      await tester.enterText(
        find.byKey(const ValueKey('setup-percent-savings')),
        '30',
      );
      await tester.enterText(
        find.byKey(const ValueKey('setup-percent-wants')),
        '20',
      );
      await tester.pump();
      await tester.tap(find.text('Review changes'));
      await qaSettle(tester);

      expect(find.text('Check your actual salary'), findsOneWidget);
      expect(find.textContaining('replaced by this actual salary'), findsOneWidget);
      expect(find.text('50% · no change'), findsNothing);
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      final plan = harness.adapter.calls('PUT', '/allocation').single.jsonBody!;
      expect(plan['monthlyIncome'], '18000.00');
      final percents = {
        for (final part in plan['buckets'] as List) part['kind']: part['percent'],
      };
      expect(percents, {'needs': 50, 'savings': 30, 'wants': 20});
      // The server turns the estimate into the salary: nothing else is sent.
      expect(harness.adapter.calls('POST', '/allocation/pay'), isEmpty);
      expect(harness.adapter.calls('POST', '/income'), isEmpty);
    });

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

    testWidgets('taking from Savings or Recurring bills only warns', (
      tester,
    ) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const AddTransactionScreen(),
        overrides: _data(qaSplitJson(needsLeft: 5000)),
        viewport: _tall,
      );
      await tester.tap(find.text('Transfer'));
      await qaSettle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('transaction-amount')),
        '100',
      );
      await tester.pump();
      // Recurring bills is the first source: a warning, not a block.
      expect(find.textContaining('is money you set aside'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('transfer-from-wants')));
      await tester.pump();
      expect(find.byKey(const ValueKey('transfer-warning')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('transfer-from-savings')));
      await tester.pump();
      expect(find.byKey(const ValueKey('transfer-warning')), findsOneWidget);
      expect(find.textContaining('You are using your Savings'), findsOneWidget);
      expect(find.textContaining('on payday'), findsNothing);
      // Not forbidden: the move button is still there.
      expect(
        tester
            .widget<PillButton>(find.widgetWithText(PillButton, 'Move money'))
            .onPressed,
        isNotNull,
      );

      await tester.tap(find.byKey(const ValueKey('transfer-from-needs')));
      await tester.pump();
      expect(find.textContaining('is money you set aside'), findsOneWidget);
    });
  });

  testWidgets('My setup shows the pay and the split, with no bills', (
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
        ],
      ),
      viewport: _tall,
    );

    expect(find.byKey(const ValueKey('my-setup-pay')), findsOneWidget);
    for (final name in ['Recurring bills', 'Savings', 'Personal spending']) {
      expect(find.text(name), findsWidgets, reason: name);
    }
    expect(find.text('Monthly pay'), findsOneWidget);
    // Bills are reminders now: they are not part of the setup.
    expect(find.text('Rent'), findsNothing);
    expect(find.textContaining('YOUR BILLS'), findsNothing);
    expect(find.text('Edit my setup'), findsOneWidget);
  });

  testWidgets('My setup calls the pay an estimate until the salary is in', (
    tester,
  ) async {
    await QaHarness().pumpScreen(
      tester,
      const MySetupScreen(),
      overrides: _data(qaSplitJson(estimate: true)),
      viewport: _tall,
    );

    expect(find.text('Estimated monthly pay'), findsOneWidget);
    expect(find.text('Enter my actual salary'), findsOneWidget);
    expect(find.text('Edit my setup'), findsNothing);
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
