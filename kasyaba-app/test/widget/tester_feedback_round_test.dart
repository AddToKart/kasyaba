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

Future<void> _toSplitStep(WidgetTester tester, {String pay = '10000'}) async {
  await _toIncomeStep(tester);
  await tester.enterText(find.byKey(const ValueKey('setup-monthly-pay')), pay);
  await tester.pump();
  await tester.tap(find.text('Continue'));
  await qaSettle(tester);
}

Future<void> _setPercents(
  WidgetTester tester, {
  required String needs,
  required String savings,
  required String wants,
}) async {
  await tester.enterText(
    find.byKey(const ValueKey('setup-percent-needs')),
    needs,
  );
  await tester.enterText(
    find.byKey(const ValueKey('setup-percent-savings')),
    savings,
  );
  await tester.enterText(
    find.byKey(const ValueKey('setup-percent-wants')),
    wants,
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

      expect(find.text('QUESTION 2 OF 3'), findsOneWidget);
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
      expect(
        find.text(
          'This is only an estimate. You can replace it with your real '
          'salary later.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('there is no bills page and no Add Part', (tester) async {
      await _openSetup(tester);
      await _toSplitStep(tester);

      // Income, then straight to the split: three steps in all.
      expect(find.text('What are your monthly bills?'), findsNothing);
      expect(find.byKey(const ValueKey('setup-add-bill')), findsNothing);
      expect(find.text('Add Part'), findsNothing);
      for (final key in ['needs', 'savings', 'wants']) {
        expect(
          find.byKey(ValueKey('setup-percent-$key')),
          findsOneWidget,
          reason: key,
        );
      }
    });

    testWidgets('the three percents must total 100 before Continue', (
      tester,
    ) async {
      await _openSetup(tester);
      await _toSplitStep(tester, pay: '50000');

      PillButton next() => tester.widget<PillButton>(
        find.widgetWithText(PillButton, 'Finish setup'),
      );

      await _setPercents(tester, needs: '50', savings: '20', wants: '20');
      expect(find.text('REMAINING'), findsOneWidget);
      expect(next().onPressed, isNull);

      await _setPercents(tester, needs: '50', savings: '30', wants: '30');
      expect(find.text('OVER BY'), findsOneWidget);
      expect(find.textContaining('Lower'), findsWidgets);
      expect(next().onPressed, isNull);

      await _setPercents(tester, needs: '50', savings: '30', wants: '20');
      expect(find.text('✓ 100%'), findsOneWidget);
      expect(next().onPressed, isNotNull);
      // Each part shows its share of the estimate.
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('setup-amount-needs')))
            .data,
        '₱25,000.00',
      );
    });

    testWidgets('percents are typed to 2 decimals and still add up', (
      tester,
    ) async {
      await _openSetup(tester);
      await _toSplitStep(tester, pay: '50000');

      await _setPercents(tester, needs: '24.69', savings: '75.31', wants: '0');
      expect(find.text('✓ 100%'), findsOneWidget);
      await _setPercents(tester, needs: '24.69', savings: '75.32', wants: '0');
      expect(find.text('OVER BY'), findsOneWidget);
    });

    testWidgets('Savings can stay at 0% and setup still finishes', (
      tester,
    ) async {
      final harness = await _openSetup(tester);
      await _toSplitStep(tester);

      await _setPercents(tester, needs: '50', savings: '0', wants: '50');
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
      expect(plan['monthlyIncome'], '10000.00');
    });

    testWidgets('finishing setup sends the plan and no bills', (tester) async {
      final harness = await _openSetup(tester);
      await _toSplitStep(tester, pay: '20000');
      await _setPercents(tester, needs: '40', savings: '30', wants: '30');

      await tester.tap(find.text('Finish setup'));
      await qaSettle(tester);
      expect(find.textContaining('estimate'), findsWidgets);
      await tester.tap(find.text('Open my dashboard'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      final plan = harness.adapter.calls('PUT', '/allocation').single.jsonBody!;
      final percents = {
        for (final part in plan['buckets'] as List)
          part['kind']: part['percent'],
      };
      expect(percents, {'needs': 40, 'savings': 30, 'wants': 30});
      // Setup records no income and creates no bill.
      expect(harness.adapter.calls('POST', '/income'), isEmpty);
      expect(harness.adapter.calls('POST', '/bill-templates'), isEmpty);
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

      // No day is assumed for the person: not the 30th, not a pay schedule.
      expect(find.text('no day yet. Tap to choose'), findsOneWidget);
      expect(find.textContaining('30th'), findsNothing);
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
      expect(find.text('no day yet. Tap to choose'), findsNothing);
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
