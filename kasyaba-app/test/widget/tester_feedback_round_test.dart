// A round of tester feedback:
//  * quick setup: new monthly-income step, delete a bill with an x, the last
//    step needs a pay answer, bills that use all the pay can still finish
//  * Home "See where it went" opens the spending habits screen
//  * waiting (offline) expenses do not change Home's numbers
//  * the pay reminder can be set to chosen days of the month
//  * KasyaBa? needs a name before it checks

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kasyaba/core/api/api_client.dart';
import 'package:kasyaba/core/auth/auth_provider.dart';
import 'package:kasyaba/core/database/cache_service.dart';
import 'package:kasyaba/core/database/database.dart';
import 'package:kasyaba/core/database/database_provider.dart';
import 'package:kasyaba/core/notifications/notification_preferences.dart';
import 'package:kasyaba/core/providers/allocation_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/storage/secure_storage_service.dart';
import 'package:kasyaba/features/dashboard/screens/dashboard_screen.dart';
import 'package:kasyaba/features/dashboard/screens/spending_detail_screen.dart';
import 'package:kasyaba/features/kasyaba/screens/kasya_check_screen.dart';
import 'package:kasyaba/features/setup/screens/setup_screen.dart';
import 'package:kasyaba/shared/widgets/pill_button.dart';
import 'package:kasyaba/features/settings/screens/notification_settings_screen.dart';

import 'support/qa_harness.dart';

const _tall = Size(420, 3200);

QaHttpResponse _ok(Object? data) =>
    QaHttpResponse.ok(<String, dynamic>{'data': data});

class _SignedIn extends StateNotifier<AuthState> implements AuthNotifier {
  _SignedIn()
    : super(const AuthState(isAuthenticated: true, userId: 'qa-user'));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<QaHarness> _openSetup(WidgetTester tester) async {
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
    overrides: qaDefaultDataOverrides(
      split: SplitSummary.fromJson(qaSplitJson()),
    ),
    viewport: _tall,
  );
  harness.adapter.responder = (request) {
    if (request.path == '/auth/me') return _ok(harness.adapter.authProfile);
    if (request.path == '/bill-templates' && !request.isPost) {
      return _ok(<dynamic>[]);
    }
    return _ok(<String, dynamic>{});
  };
  return harness;
}

Future<void> _toIncomeStep(WidgetTester tester) async {
  await tester.tap(find.text('Employee'));
  await tester.pump();
  await tester.tap(find.text('Continue'));
  await qaSettle(tester);
}

Future<void> _addBill(
  WidgetTester tester, {
  required int row,
  required String name,
  required String amount,
}) async {
  await tester.tap(find.byKey(const ValueKey('setup-add-bill')));
  await qaSettle(tester);
  await tester.enterText(find.byKey(ValueKey('setup-bill-name-$row')), name);
  await tester.enterText(
    find.byKey(ValueKey('setup-bill-amount-$row')),
    amount,
  );
  await tester.pump();
}

void main() {
  group('Quick setup', () {
    testWidgets('the income step asks for the estimated monthly income', (
      tester,
    ) async {
      await _openSetup(tester);
      await _toIncomeStep(tester);

      expect(find.text('QUESTION 2 OF 4'), findsOneWidget);
      expect(
        find.text('What is your estimated monthly income?'),
        findsOneWidget,
      );
      expect(
        find.text('Enter your estimated total income for one month.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Paid daily, weekly, or twice a month? Add it all up for the month.',
        ),
        findsOneWidget,
      );
      expect(find.text('You can update this anytime.'), findsOneWidget);
    });

    testWidgets('Add a bill in My setup opens on the bills page', (
      tester,
    ) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const SetupScreen(editing: true, startOnBills: true),
        overrides: qaDefaultDataOverrides(
          split: SplitSummary.fromJson(qaSplitJson()),
        ),
        viewport: _tall,
      );
      harness.adapter.responder = (request) {
        if (request.path == '/auth/me') return _ok(harness.adapter.authProfile);
        if (request.path == '/bill-templates' && !request.isPost) {
          return _ok(<dynamic>[]);
        }
        return _ok(<String, dynamic>{});
      };
      await qaSettle(tester);

      expect(find.text('What are your monthly bills?'), findsOneWidget);
      expect(find.byKey(const ValueKey('setup-add-bill')), findsOneWidget);
    });

    testWidgets('a bill can be removed with its x', (tester) async {
      await _openSetup(tester);
      await _toIncomeStep(tester);
      await tester.enterText(
        find.byKey(const ValueKey('setup-monthly-pay')),
        '20000',
      );
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);

      await _addBill(tester, row: 0, name: 'Rent', amount: '5000');
      await _addBill(tester, row: 1, name: 'Wifi', amount: '1000');
      expect(find.byKey(const ValueKey('setup-bill-name-1')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('setup-bill-delete-0')));
      await qaSettle(tester);

      expect(find.byKey(const ValueKey('setup-bill-name-1')), findsNothing);
      final remaining = tester.widget<TextField>(
        find.byKey(const ValueKey('setup-bill-name-0')),
      );
      expect(remaining.controller?.text, 'Wifi');
    });

    group('many bills with centavos', () {
      Future<void> addManyBills(
        WidgetTester tester, {
        required int count,
        required String amount,
        required String pay,
      }) async {
        await _openSetup(tester);
        await _toIncomeStep(tester);
        await tester.enterText(
          find.byKey(const ValueKey('setup-monthly-pay')),
          pay,
        );
        await tester.pump();
        await tester.tap(find.text('Continue'));
        await qaSettle(tester);
        for (var i = 0; i < count; i++) {
          await _addBill(tester, row: i, name: 'Bill ${i + 1}', amount: amount);
        }
      }

      Text totalText(WidgetTester tester) =>
          tester.widget<Text>(find.byKey(const ValueKey('setup-bills-total')));

      testWidgets('twelve bills of 19.99 add up to the pay exactly', (
        tester,
      ) async {
        // Added as plain decimals these come to 239.88000000000002, which used
        // to read as "more than your pay" and block Continue.
        await addManyBills(tester, count: 12, amount: '19.99', pay: '239.88');

        expect(totalText(tester).data, '₱239.88');
        expect(find.text('That is 100% of your ₱239.88 pay.'), findsOneWidget);
        expect(find.textContaining('more than your pay'), findsNothing);
        final next = tester.widget<PillButton>(
          find.widgetWithText(PillButton, 'Continue'),
        );
        expect(next.onPressed, isNotNull);
      });

      testWidgets('thirty bills of 33.33 add up to 999.90', (tester) async {
        await addManyBills(tester, count: 30, amount: '33.33', pay: '999.90');

        expect(totalText(tester).data, '₱999.90');
        expect(find.textContaining('more than your pay'), findsNothing);
      });

      testWidgets('bills over the pay are flagged but setup can go on', (
        tester,
      ) async {
        await addManyBills(tester, count: 12, amount: '19.99', pay: '239.87');

        expect(totalText(tester).data, '₱239.88');
        expect(
          find.text(
            'Your bills are more than your pay by ₱0.01. You can still '
            'continue; Recurring bills will show what is short.',
          ),
          findsOneWidget,
        );
        final next = tester.widget<PillButton>(
          find.widgetWithText(PillButton, 'Continue'),
        );
        expect(next.onPressed, isNotNull);

        // Bills take the whole pay and nothing is left to split, as when the
        // bills are exactly the pay.
        await tester.tap(find.text('Continue'));
        await qaSettle(tester);
        expect(
          find.byKey(const ValueKey('setup-nothing-to-split')),
          findsOneWidget,
        );
        final finish = tester.widget<PillButton>(
          find.widgetWithText(PillButton, 'Finish setup'),
        );
        expect(finish.onPressed, isNotNull);
      });

      testWidgets('a bill amount with centavos is not cut off', (tester) async {
        await addManyBills(
          tester,
          count: 1,
          amount: '1,234,567.89',
          pay: '9,999,999.99',
        );

        final box = tester.getSize(
          find
              .ancestor(
                of: find.byKey(const ValueKey('setup-bill-amount-0')),
                matching: find.byType(Container),
              )
              .first,
        );
        final text = tester.widget<TextField>(
          find.byKey(const ValueKey('setup-bill-amount-0')),
        );
        expect(text.controller!.text, '1,234,567.89');
        expect(box.width, greaterThan(112));
      });
    });

    testWidgets('the bills part is exactly the bills, not rounded up', (
      tester,
    ) async {
      await _openSetup(tester);
      await _toIncomeStep(tester);
      await tester.enterText(
        find.byKey(const ValueKey('setup-monthly-pay')),
        '50000',
      );
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);
      await _addBill(tester, row: 0, name: 'Rent', amount: '12,345.67');
      expect(
        find.text('That is 24.69% of your ₱50,000.00 pay.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);

      // Rounded up to 24.70% it was ₱12,350.00: ₱4.33 more than the bills.
      // Shown to 2 decimals; the amount beside it is worked out from all 6.
      expect(find.text('24.69%'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('setup-amount-needs')))
            .data,
        '₱12,345.67',
      );

      // The rest is typed to 2 decimals and still adds up.
      await tester.enterText(
        find.byKey(const ValueKey('setup-percent-savings')),
        '75.3',
      );
      await tester.enterText(
        find.byKey(const ValueKey('setup-percent-wants')),
        '0',
      );
      await tester.pump();
      expect(find.text('✓ 100%'), findsOneWidget);
      // 75.31 would be over 100%: the screen says by how much.
      await tester.enterText(
        find.byKey(const ValueKey('setup-percent-savings')),
        '75.31',
      );
      await tester.pump();
      expect(find.text('OVER BY'), findsOneWidget);
      expect(find.textContaining('Lower'), findsWidgets);
    });

    testWidgets('Savings can stay at 0% and setup still finishes', (
      tester,
    ) async {
      final harness = await _openSetup(tester);
      await _toIncomeStep(tester);
      await tester.enterText(
        find.byKey(const ValueKey('setup-monthly-pay')),
        '10000',
      );
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);

      await _addBill(tester, row: 0, name: 'Rent', amount: '5000');
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);

      await tester.enterText(
        find.byKey(const ValueKey('setup-percent-savings')),
        '0',
      );
      await tester.enterText(
        find.byKey(const ValueKey('setup-percent-wants')),
        '50',
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('setup-savings-zero')), findsOneWidget);

      await tester.tap(find.text('Finish setup'));
      await qaSettle(tester);
      await tester.tap(find.text('Open my dashboard'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      final plan = harness.adapter.calls('PUT', '/allocation').single.jsonBody!;
      final savings = (plan['buckets'] as List).firstWhere(
        (part) => part['kind'] == 'savings',
      );
      expect(savings['percent'], 0);
    });

    testWidgets('bills that use all the pay can still finish setup', (
      tester,
    ) async {
      final harness = await _openSetup(tester);
      await _toIncomeStep(tester);
      await tester.enterText(
        find.byKey(const ValueKey('setup-monthly-pay')),
        '10000',
      );
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);

      await _addBill(tester, row: 0, name: 'Rent', amount: '10000');
      await tester.tap(find.text('Continue'));
      await qaSettle(tester);

      // Nothing is left to split; that is said, and setup can be finished.
      expect(find.text('Split what is left'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('setup-nothing-to-split')),
        findsOneWidget,
      );
      await tester.tap(find.text('Finish setup'));
      await qaSettle(tester);
      expect(find.text('Open my dashboard'), findsOneWidget);

      await tester.tap(find.text('Open my dashboard'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      final plan = harness.adapter.calls('PUT', '/allocation').single.jsonBody!;
      final needs = (plan['buckets'] as List).firstWhere(
        (part) => part['kind'] == 'needs',
      );
      expect(needs['percent'], 100);
    });
  });

  group('Home', () {
    testWidgets('See where it went opens the spending habits', (tester) async {
      final harness = QaHarness();
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const DashboardScreen()),
          GoRoute(
            path: spendingDetailRoute,
            builder: (_, _) => const SpendingDetailScreen(),
          ),
        ],
      );
      addTearDown(router.dispose);
      await harness.pumpScreen(
        tester,
        MaterialApp.router(routerConfig: router),
        overrides: qaDefaultDataOverrides(),
        viewport: _tall,
      );

      await tester.ensureVisible(find.text('See where it went'));
      await tester.tap(find.text('See where it went'));
      await qaSettle(tester);

      expect(find.text('Spending habits'), findsOneWidget);
      // The harness spent ₱5,200 on Food and nothing else.
      expect(find.text('Most of your money goes to food.'), findsOneWidget);
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('₱5,200.00'), findsWidgets);
    });

    test('the habit sentence names the biggest category', () {
      const food = CategorySpend('1', 'Food', 600);
      const fare = CategorySpend('2', 'Fare', 400);
      expect(spendingHabitSentence(const []), isNull);
      expect(
        spendingHabitSentence(categoriesBySpend([fare, food])),
        'Most of your money goes to food.',
      );
      const other = CategorySpend('3', 'Load', 500);
      expect(
        spendingHabitSentence(categoriesBySpend([other, food, fare])),
        'Your biggest spending is food, 40% of the total.',
      );
    });

    test(
      'an expense still waiting to be sent does not change the numbers',
      () async {
        final harness = QaHarness();
        final database = AppDatabase(NativeDatabase.memory());
        addTearDown(database.close);
        final waiting = OfflineTransaction(
          id: 'w1',
          userId: 'qa-user',
          type: 'expense',
          json:
              '{"amount":"500.00","spentAt":"${DateTime.now().toIso8601String()}",'
              '"description":"Lunch","bucketKey":"wants"}',
          createdAt: DateTime.now(),
          retryCount: 0,
        );
        final container = ProviderContainer(
          overrides: [
            dioProvider.overrideWithValue(harness.dio),
            secureStorageProvider.overrideWithValue(harness.storage),
            authProvider.overrideWith((ref) => _SignedIn()),
            databaseProvider.overrideWithValue(database),
            cacheServiceProvider.overrideWithValue(CacheService(database)),
            pendingSyncTransactionsProvider.overrideWith(
              (ref) => Stream<List<OfflineTransaction>>.value([waiting]),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(pendingSyncTransactionsProvider, (_, _) {});
        await container.read(pendingSyncTransactionsProvider.future);

        final summary = await container.read(allocationProvider.future);
        // The same figures the server sent: ₱1,200 left in Personal spending.
        expect(summary.spendable, 1200);
        expect(summary.spending!.left, 1200);
        expect(summary.spentThisPeriod, 8800);
      },
    );
  });

  group('Pay reminder days', () {
    testWidgets('the days of the month can be chosen', (tester) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const NotificationSettingsScreen(),
        overrides: qaDefaultDataOverrides(),
        viewport: const Size(420, 2200),
      );

      expect(find.text('my pay schedule'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('payday-days-row')));
      await tester.tap(find.byKey(const ValueKey('payday-days-row')));
      await qaSettle(tester);

      // Every day shows its number, two digits included.
      for (var day = 1; day <= 31; day++) {
        expect(find.text('$day'), findsOneWidget, reason: 'day $day');
      }
      final paragraph = tester.renderObject<RenderParagraph>(find.text('30'));
      expect(paragraph.didExceedMaxLines, isFalse);

      await tester.tap(find.byKey(const ValueKey('payday-day-15')));
      await tester.tap(find.byKey(const ValueKey('payday-day-30')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('payday-days-save')));
      await qaSettle(tester);

      expect(find.text('the 15th and 30th'), findsOneWidget);
      expect(harness.storage.values['notif_payday_reminder_days'], '15,30');
    });

    test('days are read back sorted and without junk', () async {
      final storage = _MemoryStorage()
        ..values['notif_payday_reminder_days'] = '30, 15,x,40,15';
      final container = ProviderContainer(
        overrides: [secureStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);
      container.read(notificationPreferencesProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        container.read(notificationPreferencesProvider).paydayReminderDays,
        [15, 30],
      );
    });
  });

  group('KasyaBa?', () {
    testWidgets('a name is needed before it checks', (tester) async {
      await QaHarness().pumpScreen(
        tester,
        const KasyaCheckScreen(),
        overrides: qaDefaultDataOverrides(),
        viewport: const Size(800, 1600),
      );
      await tester.enterText(find.byKey(const ValueKey('kasya-amount')), '500');
      await tester.pump();

      expect(find.byKey(const ValueKey('kasya-name-needed')), findsOneWidget);
      PillButton check() => tester.widget<PillButton>(
        find.widgetWithText(PillButton, 'Check it'),
      );
      expect(check().onPressed, isNull);

      await qaNamePurchase(tester, 'iPhone');
      expect(find.byKey(const ValueKey('kasya-name-needed')), findsNothing);
      expect(check().onPressed, isNotNull);
    });
  });
}

class _MemoryStorage extends SecureStorageService {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> readRaw(String key) async => values[key];

  @override
  Future<void> writeRaw(String key, String value) async {
    values[key] = value;
  }
}
