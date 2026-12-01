// The panel's suggestions: planned entries, forecasts, recovery steps and
// reminders.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/notifications/notification_preferences.dart';
import 'package:kasyaba/core/notifications/notification_service.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/features/planning/widgets/tips_section.dart';
import 'package:kasyaba/features/settings/screens/notification_settings_screen.dart';
import 'package:kasyaba/features/transactions/widgets/planned_due_card.dart';

import 'support/qa_harness.dart';

TransactionEntry _planned(
  String id,
  DateTime date, {
  double amount = 100,
  String type = 'expense',
  String? accountId = qaAccountId,
}) => TransactionEntry(
  id: id,
  title: 'Planned $id',
  amount: amount,
  isExpense: type == 'expense',
  date: date,
  categoryName: 'Shopping',
  type: type,
  status: 'planned',
  accountId: accountId,
);

void main() {
  final today = DateTime(2026, 11, 20);

  test('safe-to-spend reserves planned expenses due before payday', () {
    final calc = calculateDailySafeSpend(
      totalLiquidBalance: 10000,
      bills: const [],
      goals: const [],
      now: today, // next payday is Nov 30
      planned: [
        _planned('unconfirmed', DateTime(2026, 11, 18), amount: 500),
        _planned('before', DateTime(2026, 11, 25), amount: 1000),
        _planned('on-payday', DateTime(2026, 11, 30), amount: 250),
        _planned('after', DateTime(2026, 12, 1), amount: 9000),
        _planned('income', DateTime(2026, 11, 25), type: 'income'),
        _planned('excluded', DateTime(2026, 11, 25), accountId: 'other'),
      ],
      excludedAccountIds: {'other'},
    );

    // The one on payday comes out of that paycheck instead.
    expect(calc.plannedExpensesDue, 1500);
    // Planned income is never counted before it arrives.
    expect(calc.numerator, 8500);
  });

  test('only planned entries whose date has arrived need confirming', () {
    final now = DateTime.now();
    expect(_planned('a', now).isAwaitingConfirmation, isTrue);
    expect(
      _planned('b', now.add(const Duration(days: 2))).isAwaitingConfirmation,
      isFalse,
    );
  });

  testWidgets('due entries ask "Did this happen?" and Yes posts them', (
    tester,
  ) async {
    final harness = QaHarness();
    await harness.pumpScreen(
      tester,
      const Scaffold(body: SingleChildScrollView(child: PlannedDueCard())),
      overrides: <Override>[
        plannedTransactionsProvider.overrideWith(
          (ref) async => [
            _planned('due', DateTime.now(), type: 'income'),
            _planned('later', DateTime.now().add(const Duration(days: 9))),
          ],
        ),
      ],
      viewport: const Size(360, 740),
    );

    expect(find.text('Did this happen?'), findsOneWidget);
    expect(find.text('Planned due'), findsOneWidget);
    expect(find.text('Planned later'), findsNothing);

    await tester.tap(find.text('Yes, it happened'));
    await tester.pump(const Duration(milliseconds: 100));
    final patch = harness.adapter.calls('PATCH', '/income/due').single;
    expect(patch.jsonBody, {'status': 'posted'});
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('"Tip for you" shows what the server noticed', (tester) async {
    final harness = QaHarness();
    harness.adapter.responder = (request) =>
        QaHttpResponse.ok(<String, dynamic>{
          'data': <String, dynamic>{
            'insights': [
              <String, dynamic>{
                'tone': 'watch',
                'title': 'You are spending faster than usual',
                'detail': 'Details',
              },
            ],
          },
        });
    await harness.pumpScreen(
      tester,
      const Scaffold(body: SingleChildScrollView(child: TipsSection())),
      overrides: qaDefaultDataOverrides(),
    );

    expect(find.text('TIP FOR YOU'), findsOneWidget);
    expect(find.text('You are spending faster than usual'), findsOneWidget);
    expect(find.text('Details'), findsOneWidget);
    // A single tip has nothing to move on to.
    expect(find.text('Next tip'), findsNothing);
    expect(find.text('1 of 1'), findsNothing);
  });

  testWidgets('"Tip for you" says so when tips cannot be loaded', (
    tester,
  ) async {
    final harness = QaHarness();
    harness.adapter.responder = (request) =>
        const QaHttpResponse(statusCode: 404, payload: <String, dynamic>{});
    await harness.pumpScreen(
      tester,
      const Scaffold(body: SingleChildScrollView(child: TipsSection())),
      overrides: qaDefaultDataOverrides(),
    );

    expect(find.text('Tips are unavailable right now.'), findsOneWidget);
  });

  test('reminders use the suggested questions and fire in the future', () {
    expect(kPaydayPromptTitle, 'Sumahod ka na ba?');
    expect(kDailySpendingTitle, 'Ano ang ginastos mo today?');
    expect(kSavingsPromptTitle, 'Do you want to save money?');

    const evening = TimeOfDay(hour: 20, minute: 0);
    expect(
      nextDailyTime(DateTime(2026, 11, 20, 9), evening),
      DateTime(2026, 11, 20, 20),
    );
    expect(
      nextDailyTime(DateTime(2026, 11, 20, 21), evening),
      DateTime(2026, 11, 21, 20),
    );
    // Nov 20, 2026 is a Friday, so the next Wednesday is Nov 25.
    expect(
      nextWeeklyTime(DateTime(2026, 11, 20, 9), DateTime.wednesday, evening),
      DateTime(2026, 11, 25, 20),
    );
    expect(
      nextWeeklyTime(DateTime(2026, 11, 25, 21), DateTime.wednesday, evening),
      DateTime(2026, 12, 2, 20),
    );
  });

  testWidgets('both new reminders can be turned off', (tester) async {
    final harness = QaHarness();
    await harness.pumpScreen(
      tester,
      const NotificationSettingsScreen(),
      overrides: qaDefaultDataOverrides(),
      viewport: const Size(800, 1600),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotificationSettingsScreen)),
    );

    expect(find.text('Daily spending check'), findsOneWidget);
    expect(find.text('Savings prompt'), findsOneWidget);
    container
        .read(notificationPreferencesProvider.notifier)
        .setDailySpendingReminder(false);
    await qaSettle(tester);

    expect(
      harness.storage.values[NotificationPreferencesNotifier.dailySpendingKey],
      'false',
    );
  });
}
