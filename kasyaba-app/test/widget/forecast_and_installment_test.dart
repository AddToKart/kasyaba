// Money left after expenses and obligations, the 12-month outlook, quick picks,
// installments and loan bills.
import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:kasyaba/core/auth/auth_provider.dart';
import 'package:kasyaba/core/connectivity/connectivity_service.dart';
import 'package:kasyaba/core/database/cache_service.dart';
import 'package:kasyaba/core/database/database.dart';
import 'package:kasyaba/core/database/database_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/providers/projection_provider.dart';
import 'package:kasyaba/core/utils/bill_schedule.dart';
import 'package:kasyaba/core/utils/category_icon_helper.dart';
import 'package:kasyaba/features/bills/screens/add_bill_screen.dart';
import 'package:kasyaba/features/kasyaba/data/purchase_presets.dart';
import 'package:kasyaba/features/kasyaba/screens/kasya_check_screen.dart';
import 'package:kasyaba/features/kasyaba/widgets/coming_months_panel.dart';
import 'package:kasyaba/features/kasyaba/widgets/quick_picks.dart';
import 'package:kasyaba/features/planning/screens/outlook_screen.dart';
import 'package:kasyaba/features/planning/screens/planning_screen.dart';
import 'package:kasyaba/features/planning/widgets/tips_section.dart';
import 'package:kasyaba/features/savings/screens/create_goal_screen.dart';
import 'package:kasyaba/features/transactions/widgets/category_picker_sheet.dart';
import 'package:kasyaba/shared/widgets/pill_button.dart';

import 'support/kasya_date.dart';
import 'support/qa_harness.dart';

const _amortizationId = '88888888-8888-4888-8888-888888888888';

const _categories = [
  Category(id: '99999999-9999-4999-8999-999999999999', name: 'Shopping'),
  Category(id: _amortizationId, name: 'Amortization'),
];

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await qaSettle(tester);
  await tester.tap(finder);
  await qaSettle(tester);
}

/// A screen with an in-memory offline cache and the Amortization category.
Future<QaHarness> _open(
  WidgetTester tester,
  Widget screen, {
  List<Map<String, dynamic>> payments = const [],
  List<ProjectionQuery>? asked,
  Map<String, dynamic>? outlook,
  Future<Projection> Function(ProjectionQuery query)? projection,
  bool online = true,
}) async {
  final harness = QaHarness();
  final database = AppDatabase(NativeDatabase.memory());
  addTearDown(database.close);
  await harness.pumpScreen(
    tester,
    screen,
    overrides: [
      ...qaDefaultDataOverrides(
        profile: qaDefaultProfile(salaryAmount: 30000),
        categories: _categories,
        projection:
            projection ??
            (query) async {
              asked?.add(query);
              return Projection.fromJson(
                outlook ?? qaProjectionJson(payments: payments),
              );
            },
      ),
      if (!online) isOnlineProvider.overrideWithValue(false),
      databaseProvider.overrideWithValue(database),
      cacheServiceProvider.overrideWithValue(CacheService(database)),
    ],
    viewport: const Size(400, 2400),
  );
  harness.adapter.responder = (request) => QaHttpResponse.ok(<String, dynamic>{
    if (request.path == '/expense-categories')
      'data': [
        for (final c in _categories) {'id': c.id, 'name': c.name},
      ]
    else
      'data': request.path == '/auth/me'
          ? harness.adapter.authProfile
          : <String, dynamic>{},
  });
  ProviderScope.containerOf(
    tester.element(find.byType(screen.runtimeType)),
  ).read(authProvider);
  await qaSettle(tester);
  return harness;
}

Future<void> _type(WidgetTester tester, String amount) async {
  await tester.enterText(find.byKey(const ValueKey('kasya-amount')), amount);
  await tester.pump();
}

String _amountText(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(const ValueKey('kasya-amount')))
    .controller!
    .text;

void main() {
  group('payment dates', () {
    test('keep the day, using the last day of shorter months', () {
      expect(addMonthsClamped(DateTime(2027, 1, 31), 1), DateTime(2027, 2, 28));
      expect(addMonthsClamped(DateTime(2027, 1, 31), 2), DateTime(2027, 3, 31));
    });

    test('find the last of a number of payments', () {
      final first = DateTime(2026, 12, 5);
      expect(lastPaymentDate(first, 'monthly', 12), DateTime(2027, 11, 5));
      expect(lastPaymentDate(first, 'weekly', 3), DateTime(2026, 12, 19));
      expect(lastPaymentDate(first, 'biweekly', 2), DateTime(2026, 12, 19));
      expect(lastPaymentDate(first, 'monthly', 1), first);
    });
  });

  String monthName() => DateFormat('MMMM').format(DateTime.now());

  /// The last day of this month, as the Outlook heading writes it.
  String monthEnd() => DateFormat(
    'MMM d',
  ).format(DateTime(DateTime.now().year, DateTime.now().month + 1, 0));

  group('Your outlook', () {
    Future<void> pump(
      WidgetTester tester, {
      Map<String, dynamic>? outlook,
      Future<Projection> Function(ProjectionQuery)? projection,
      List<CategoryExpenseSummary> categories = const [
        CategoryExpenseSummary(categoryName: 'Transport', total: 10),
        CategoryExpenseSummary(categoryName: 'Food', total: 40),
      ],
      Size viewport = const Size(400, 2600),
      bool online = true,
      TextScaler? textScaler,
    }) => QaHarness().pumpScreen(
      tester,
      const OutlookScreen(),
      overrides: [
        ...qaDefaultDataOverrides(
          dashboard: qaDefaultDashboard.copyWith(categoryExpenses: categories),
          projection:
              projection ??
              (_) async => Projection.fromJson(outlook ?? qaProjectionJson()),
        ),
        if (!online) isOnlineProvider.overrideWithValue(false),
      ],
      viewport: viewport,
      textScaler: textScaler,
    );

    testWidgets('breaks down the month-end forecast', (tester) async {
      await pump(tester);

      expect(find.text('Your outlook'), findsOneWidget);
      expect(
        find.text('BALANCE ON ${monthEnd().toUpperCase()}'),
        findsOneWidget,
      );
      expect(find.text('₱12,000.00'), findsOneWidget);
      // It adds up: 10,000 now + 30,000 in - 28,000 out.
      expect(
        find.text(
          '₱10,000.00 now, plus ₱30,000.00 still expected in, less '
          '₱28,000.00 still expected out.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('dates a shortfall from its first day, not its lowest', (
      tester,
    ) async {
      final now = DateTime.now();
      final first = DateTime(now.year, now.month, 5);
      final lowest = DateTime(now.year, now.month, 14);
      String iso(DateTime date) => DateFormat('yyyy-MM-dd').format(date);
      final json = qaProjectionJson(firstShortfallOn: iso(first));
      ((json['months'] as List).first as Map<String, dynamic>)
        ..['lowestBalance'] = '-6585.00'
        ..['lowestOn'] = iso(lowest);
      await pump(tester, outlook: json);

      expect(
        find.text(
          'Money may run short on ${DateFormat('MMM d').format(first)}. '
          'The lowest point is -₱6,585.00 on '
          '${DateFormat('MMM d').format(lowest)}.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('says when nothing more is expected this month', (
      tester,
    ) async {
      final json = qaProjectionJson();
      ((json['months'] as List).first as Map<String, dynamic>)
        ..['income'] = '0.00'
        ..['leftOver'] = '0.00'
        ..['closingBalance'] = '10000.00';
      await pump(tester, outlook: json);

      expect(
        find.text('Nothing else is expected in or out this month.'),
        findsOneWidget,
      );
    });

    testWidgets('shows the month in and out, and the money left', (
      tester,
    ) async {
      await pump(tester);

      expect(
        find.text('${monthName().toUpperCase()} IN AND OUT'),
        findsOneWidget,
      );
      expect(
        find.text('MONEY LEFT AFTER EXPENSES AND OBLIGATIONS'),
        findsOneWidget,
      );
      expect(
        find.text(
          'DISPOSABLE (DISCRETIONARY) INCOME FOR ${monthName().toUpperCase()}',
        ),
        findsOneWidget,
      );
      for (final label in [
        'Money in',
        'Everyday spending',
        'Planned expenses',
        'Bills, loans & goals',
        'Left to spend freely',
        'Income',
        'Expense',
        'Financial obligations',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      // 30,000 - 12,000 - 500 - 9,000, the same in both cards.
      expect(find.text('₱8,500.00'), findsNWidgets(2));
      expect(find.text('+₱30,000.00'), findsNWidgets(2));
      expect(find.text('−₱9,000.00'), findsNWidgets(2));
      expect(find.text('−₱12,000.00'), findsOneWidget);
      expect(find.text('−₱500.00'), findsOneWidget);
      expect(find.text('−₱12,500.00'), findsOneWidget);
    });

    testWidgets('shows where the spending went, biggest first', (tester) async {
      await pump(tester);

      expect(find.text('Where your spending went'), findsOneWidget);
      expect(find.text('₱50.00'), findsOneWidget);
      expect(find.text('Food 80%'), findsOneWidget);
      expect(find.text('Transport 20%'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Food 80%')).dx,
        lessThan(tester.getTopLeft(find.text('Transport 20%')).dx),
      );
    });

    testWidgets('groups the smaller categories, so the parts add up', (
      tester,
    ) async {
      await pump(
        tester,
        categories: [
          for (final (name, total) in [
            ('A', 40.0),
            ('B', 25.0),
            ('C', 15.0),
            ('D', 10.0),
            ('E', 6.0),
            ('F', 4.0),
          ])
            CategoryExpenseSummary(categoryName: name, total: total),
        ],
      );

      expect(find.text('Everything else 10%'), findsOneWidget);
      expect(find.text('E 6%'), findsNothing);
    });

    testWidgets('says when nothing was spent this month', (tester) async {
      await pump(tester, categories: const []);

      expect(find.text('No spending recorded this month yet.'), findsOneWidget);
    });

    testWidgets('shows 12 months, the next payday and how it is estimated', (
      tester,
    ) async {
      await pump(tester);
      // The year is on its own tab.
      expect(find.textContaining('BALANCE BY THE END OF'), findsNothing);
      await _tap(tester, find.text('Next 12 months'));

      expect(find.textContaining('BALANCE BY THE END OF'), findsOneWidget);
      // The end of the last month, not just the end of this one.
      expect(find.text('₱36,000.00'), findsWidgets);
      expect(find.textContaining('Next payday:'), findsOneWidget);
      expect(find.textContaining('You stay above ₱0.'), findsOneWidget);
      expect(
        find.textContaining('your average over the last 90 days'),
        findsOneWidget,
      );
      expect(find.text('Where your spending went'), findsNothing);
      expect(find.text('Left to spend freely'), findsNothing);

      Finder rows() => find.byWidgetPredicate((w) {
        final key = w.key;
        return key is ValueKey<String> && key.value.startsWith('month-');
      });
      expect(rows(), findsNWidgets(13));

      expect(find.text('Starts with'), findsNothing);
      await _tap(tester, rows().at(1));
      expect(find.text('Starts with'), findsOneWidget);
      expect(find.textContaining('Paydays:'), findsOneWidget);
    });

    testWidgets('offline, keeps the saved spending and asks for a connection', (
      tester,
    ) async {
      await pump(tester, online: false);

      expect(find.text('Your outlook needs a connection.'), findsOneWidget);
      expect(find.text('Left to spend freely'), findsNothing);
      expect(find.text('Food 80%'), findsOneWidget);
    });

    testWidgets('says so when the server cannot make an outlook', (
      tester,
    ) async {
      await pump(
        tester,
        projection: (_) async => throw const ProjectionUnavailable(),
      );

      expect(find.text('Your outlook is not available yet.'), findsOneWidget);
    });

    testWidgets('fits a narrow phone with large text', (tester) async {
      await pump(
        tester,
        viewport: const Size(360, 3200),
        textScaler: const TextScaler.linear(1.3),
      );
      await _tap(tester, find.text('Next 12 months'));
      expect(tester.takeException(), isNull);
    });
  });

  group('the Forecast page', () {
    testWidgets('keeps the breakdowns for the Outlook page', (tester) async {
      await _open(tester, const PlanningScreen());

      for (final text in [
        'MONEY LEFT AFTER EXPENSES AND OBLIGATIONS',
        'Left to spend freely',
        'Where your spending went',
        'Next 12 months',
        'MONTH-END FORECAST',
        'YOUR SPENDING PATTERNS',
      ]) {
        expect(find.text(text), findsNothing, reason: text);
      }
      expect(find.textContaining('IN AND OUT'), findsNothing);
      expect(find.textContaining('WHERE TODAY'), findsNothing);
    });

    testWidgets('is laid out as in the design', (tester) async {
      await _open(tester, const PlanningScreen());

      expect(find.text('Check a purchase before you spend.'), findsOneWidget);
      expect(find.byTooltip('How we calculate'), findsOneWidget);
      final tops = [
        for (final text in [
          'SAFE TO SPEND TODAY',
          'Test a purchase',
          'YOUR OUTLOOK',
          'See Outlook',
          'SCHEDULED',
          'Planned transactions',
          'TIP FOR YOU',
          'RECOVERY STEPS',
        ])
          tester.getTopLeft(find.text(text)).dy,
      ];
      expect(tops, [...tops]..sort());
      // The month-end figure the Outlook opens with.
      expect(
        find.text('Balance on ${monthEnd()}: ₱12,000.00'),
        findsOneWidget,
      );
      expect(find.text('Based on 90 days of records'), findsOneWidget);
      expect(find.text('Nothing expected this week'), findsOneWidget);
    });

    testWidgets('leaves the quick picks to KasyaBa?', (tester) async {
      await _open(tester, const PlanningScreen());

      // One place to pick from: inside KasyaBa?, opened by this button.
      expect(find.text('Test a purchase'), findsOneWidget);
      expect(find.byType(QuickPicks), findsNothing);
      for (final category in kPurchasePresets) {
        expect(find.text(category.name), findsNothing);
      }
    });

    testWidgets('shows the tips one at a time', (tester) async {
      final harness = QaHarness();
      harness.adapter.responder = (request) =>
          QaHttpResponse.ok(<String, dynamic>{
            'data': <String, dynamic>{
              'insights': [
                for (final n in [1, 2, 3])
                  {'tone': 'info', 'title': 'Tip $n', 'detail': 'About $n'},
              ],
            },
          });
      await harness.pumpScreen(
        tester,
        const PlanningScreen(),
        overrides: qaDefaultDataOverrides(),
        viewport: const Size(400, 2400),
      );

      Finder inTips(Finder matching) =>
          find.descendant(of: find.byType(TipsSection), matching: matching);
      for (final n in [1, 2, 3, 1]) {
        expect(find.text('Tip $n'), findsOneWidget);
        expect(inTips(find.text('$n of 3')), findsOneWidget);
        await _tap(tester, inTips(find.text('Next tip')));
      }
    });

    testWidgets('recovery steps agree with safe to spend', (tester) async {
      await _open(tester, const PlanningScreen());

      final title = tester
          .widget<Text>(find.textContaining('Keep under '))
          .data!;
      final perDay = title.replaceAll(RegExp('Keep under | a day'), '');
      // The same figure as the large one on the card above.
      expect(find.text(perDay), findsOneWidget);
      expect(find.textContaining('cash flow deficit'), findsNothing);
    });
  });

  group('KasyaBa?', () {
    testWidgets('the price is typed with the phone keyboard', (tester) async {
      await _open(tester, const KasyaCheckScreen());

      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('kasya-amount')),
      );
      expect(
        field.keyboardType,
        const TextInputType.numberWithOptions(decimal: true),
      );
      expect(field.readOnly, isFalse);
      // The app's own number pad is gone.
      for (final digit in ['1', '5', '9']) {
        expect(find.text(digit), findsNothing, reason: digit);
      }
      // Letters and extra decimals never get in.
      await _type(tester, '12a');
      expect(_amountText(tester), '');
      await _type(tester, '1250.50');
      expect(_amountText(tester), '1250.50');
    });

    testWidgets('no warning when every later payment is covered', (
      tester,
    ) async {
      await _open(tester, const KasyaCheckScreen());

      await _type(tester, '3000');
      await _tap(tester, find.text('Installment'));
      await pickKasyaToday(tester);
      await _tap(tester, find.text('Check it'));

      expect(find.byType(ComingMonthsPanel), findsOneWidget);
      expect(find.byKey(const ValueKey('kasya-later-warning')), findsNothing);
      expect(find.text('Kasya.'), findsOneWidget);
    });

    testWidgets('paying in full is Hindi Kasya if money runs short later', (
      tester,
    ) async {
      await _open(
        tester,
        const KasyaCheckScreen(),
        projection: (query) async => Projection.fromJson(
          qaProjectionJson(
            firstShortfallOn: query.purchaseAmount == null ? '' : '2027-03-06',
          ),
        ),
      );

      await _type(tester, '3000');
      await _tap(tester, find.text('Check it'));

      expect(find.text('Hindi Kasya.'), findsOneWidget);
      expect(find.text('Not yet'), findsOneWidget);
      expect(
        find.text(
          'The price fits your safe money until payday, but the months after it do not.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Counting this purchase, money may run short on Mar 6, 2027.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Even without this purchase'), findsNothing);
      // The figures until payday are still the true ones.
      expect(find.textContaining('You keep'), findsOneWidget);
      expect(find.textContaining('Short by'), findsNothing);
    });

    testWidgets('does not blame a purchase for months already short', (
      tester,
    ) async {
      await _open(
        tester,
        const KasyaCheckScreen(),
        // Money runs short both with and without the purchase.
        projection: (query) async => Projection.fromJson(
          qaProjectionJson(
            firstShortfallOn: query.purchaseAmount == null
                ? '2027-02-10'
                : '2027-02-06',
          ),
        ),
      );

      await _type(tester, '500');
      await _tap(tester, find.text('Check it'));

      expect(find.text('Hindi Kasya.'), findsOneWidget);
      expect(
        find.text(
          'The price fits your safe money until payday, but your coming months are short even without it.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Even without this purchase, money may run short on Feb 10, 2027.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('says it once when the date is the same either way', (
      tester,
    ) async {
      await _open(
        tester,
        const KasyaCheckScreen(),
        outlook: qaProjectionJson(firstShortfallOn: '2027-02-06'),
      );

      await _type(tester, '500');
      await _tap(tester, find.text('Check it'));

      expect(find.text('Hindi Kasya.'), findsOneWidget);
      expect(
        find.text(
          'Money may run short on Feb 6, 2027, even without this purchase. See the next 12 months below.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Counting this purchase'), findsNothing);
    });

    testWidgets('no answer is shown until the coming months are checked', (
      tester,
    ) async {
      final answer = Completer<Projection>();
      await _open(
        tester,
        const KasyaCheckScreen(),
        projection: (_) => answer.future,
      );

      await _type(tester, '3000');
      await _tap(tester, find.text('Check it'));

      expect(find.text('Checking…'), findsOneWidget);
      expect(find.textContaining('Kasya.'), findsNothing);
      expect(
        tester
            .widget<PillButton>(
              find.widgetWithText(PillButton, 'Add as planned expense'),
            )
            .onPressed,
        isNull,
      );

      answer.complete(Projection.fromJson(qaProjectionJson()));
      await qaSettle(tester);

      expect(find.text('Checking…'), findsNothing);
      expect(find.text('Kasya.'), findsOneWidget);
    });

    testWidgets('says so when the coming months cannot be checked', (
      tester,
    ) async {
      await _open(
        tester,
        const KasyaCheckScreen(),
        projection: (_) async => throw const ProjectionUnavailable(),
      );

      await _type(tester, '3000');
      await _tap(tester, find.text('Check it'));

      expect(find.text('Kasya.'), findsOneWidget);
      expect(
        find.textContaining('This answer only covers money until payday'),
        findsOneWidget,
      );
    });

    testWidgets('offline, the answer says it only covers until payday', (
      tester,
    ) async {
      await _open(tester, const KasyaCheckScreen(), online: false);

      await _type(tester, '3000');
      await _tap(tester, find.text('Check it'));

      expect(find.text('Kasya.'), findsOneWidget);
      expect(
        find.textContaining('Checking the months after it needs a connection'),
        findsOneWidget,
      );
    });

    testWidgets('saving the plan does not change the answer on screen', (
      tester,
    ) async {
      var calls = 0;
      await _open(
        tester,
        const KasyaCheckScreen(),
        // Only the first reply finds a problem. Any later one says all is well.
        projection: (_) async => Projection.fromJson(
          qaProjectionJson(
            payments: calls++ > 0
                ? const []
                : [
                    {
                      'number': 2,
                      'date': '2027-02-05',
                      'amount': '1000.00',
                      'paydayBefore': '2027-01-30',
                      'balanceAfter': '-250.00',
                      'isCovered': false,
                    },
                  ],
          ),
        ),
      );

      await _type(tester, '3000');
      await _tap(tester, find.text('Installment'));
      await pickKasyaToday(tester);
      await _tap(tester, find.text('Check it'));
      expect(find.text('Hindi Kasya.'), findsOneWidget);

      await _tap(tester, find.text('Add all 3 payments to my plan'));
      await tester.pumpAndSettle(const Duration(seconds: 8));

      expect(find.text('Added to your plan'), findsOneWidget);
      expect(find.text('Hindi Kasya.'), findsOneWidget);
      expect(find.textContaining('Payment 2 on Feb 5, 2027'), findsOneWidget);
      // The list below is gone, so nothing points to it.
      expect(find.textContaining('See the next 12 months below'), findsNothing);
    });

    testWidgets('a quick pick fills in an item and price that can be changed', (
      tester,
    ) async {
      await _open(tester, const KasyaCheckScreen());

      expect(find.text('QUICK PICKS'), findsOneWidget);
      for (final category in kPurchasePresets) {
        expect(find.text(category.name), findsOneWidget);
      }
      await _tap(tester, find.text('Phones'));
      expect(find.textContaining('Suggested prices only'), findsOneWidget);
      await _tap(tester, find.text('iPhone 18 Pro 256GB'));

      expect(_amountText(tester), '94990');
      final item = tester.widget<TextField>(
        find.byKey(const ValueKey('kasya-item')),
      );
      expect(item.controller!.text, 'iPhone 18 Pro 256GB');

      // Both stay editable: here the price is changed on the keypad.
      await _type(tester, '89500');
      expect(_amountText(tester), '89500');
    });

    testWidgets('an installment is checked against every coming payday', (
      tester,
    ) async {
      final asked = <ProjectionQuery>[];
      await _open(
        tester,
        const KasyaCheckScreen(),
        asked: asked,
        payments: [
          {
            'number': 1,
            'date': '2027-01-05',
            'amount': '1000.00',
            'paydayBefore': null,
            'balanceAfter': '4000.00',
            'isCovered': true,
          },
          {
            'number': 2,
            'date': '2027-02-05',
            'amount': '1000.00',
            'paydayBefore': '2027-01-30',
            'balanceAfter': '-250.00',
            'isCovered': false,
          },
        ],
      );

      await _type(tester, '3000');
      await _tap(tester, find.text('Installment'));
      await pickKasyaToday(tester);
      await _tap(tester, find.text('Check it'));

      expect(find.byType(ComingMonthsPanel), findsOneWidget);
      final plan = asked.singleWhere((q) => q.installmentCount != null);
      expect(plan.installmentCount, 3);
      expect(plan.installmentMonthly, 1000);
      // Something does not fit, so the months without it are asked for too.
      expect(asked.where((q) => q.installmentCount == null), hasLength(1));
      expect(find.text('Due before your next pay arrives'), findsOneWidget);
      expect(find.text('After your Jan 30 pay'), findsOneWidget);
      expect(find.text('₱4,000.00 left'), findsOneWidget);
      expect(find.text('₱250.00 short'), findsOneWidget);
      expect(
        find.textContaining('Payment 2 on Feb 5, 2027 is not covered'),
        findsOneWidget,
      );
      // The answer at the top follows the list below it.
      expect(find.text('Hindi Kasya.'), findsOneWidget);
      expect(
        find.text(
          'The first payment fits your safe money until payday, but the months after it do not.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Payment 2 on Feb 5, 2027 would leave you ₱250.00 short. See the next 12 months below.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('every quick pick category is in view on a small phone', (
      tester,
    ) async {
      await QaHarness().pumpScreen(
        tester,
        const KasyaCheckScreen(),
        overrides: qaDefaultDataOverrides(),
        viewport: const Size(360, 2000),
      );

      for (final category in kPurchasePresets) {
        final rect = tester.getRect(find.text(category.name));
        expect(rect.left, greaterThanOrEqualTo(0), reason: category.name);
        expect(rect.right, lessThanOrEqualTo(360), reason: category.name);
      }
    });

    testWidgets('the chosen number of months is clear on a small phone', (
      tester,
    ) async {
      await QaHarness().pumpScreen(
        tester,
        const KasyaCheckScreen(),
        overrides: qaDefaultDataOverrides(),
        viewport: const Size(360, 2000),
      );
      await _tap(tester, find.text('Installment'));

      List<String> chosen() => [
        for (final pill in tester.widgetList<CategoryChoicePill>(
          find.byType(CategoryChoicePill),
        ))
          if (pill.isSelected) pill.label,
      ];
      expect(chosen(), ['3m']);
      await _tap(tester, find.text('12m'));
      expect(chosen(), ['12m']);
      // The interest box has room to be read and typed in.
      expect(
        tester.getSize(find.byKey(const ValueKey('kasya-interest'))).width,
        greaterThan(280),
      );
    });

    testWidgets('paying in full asks about the purchase itself', (
      tester,
    ) async {
      final asked = <ProjectionQuery>[];
      await _open(tester, const KasyaCheckScreen(), asked: asked);

      await _type(tester, '3000');
      await _tap(tester, find.text('Check it'));

      expect(asked.last.purchaseAmount, 3000);
      expect(asked.last.installmentCount, isNull);
      expect(find.textContaining('You stay above ₱0'), findsOneWidget);
    });

    String day(DateTime d) => d.toIso8601String().substring(0, 10);

    for (final (label, ahead) in [('today', 0), ('a later date', 20)]) {
      testWidgets('a plan starting $label saves the dates the forecast used', (
        tester,
      ) async {
        final asked = <ProjectionQuery>[];
        final harness = await _open(
          tester,
          const KasyaCheckScreen(),
          asked: asked,
        );
        final first = daysFromToday(ahead);

        await tester.enterText(
          find.byKey(const ValueKey('kasya-item')),
          'Laptop',
        );
        await _type(tester, '3000');
        await _tap(tester, find.text('Installment'));
        if (ahead > 0) {
          await pickKasyaDate(tester, first);
        } else {
          await pickKasyaToday(tester);
        }
        await _tap(tester, find.text('Check it'));

        // The forecast is asked about the chosen date. Today is left out,
        // which is what the server assumes.
        expect(asked.last.installmentStart, ahead > 0 ? day(first) : null);

        await _tap(tester, find.text('Add all 3 payments to my plan'));
        await tester.pumpAndSettle(const Duration(seconds: 8));

        // No second question about the date.
        expect(find.byType(DatePickerDialog), findsNothing);
        expect(find.text('Added to your plan'), findsOneWidget);
        // Every payment is in the one bill, so Plan shows the first date too.
        expect(harness.adapter.calls('POST', '/expenses'), isEmpty);
        final bill = harness.adapter
            .calls('POST', '/bill-templates')
            .single
            .jsonBody!;
        expect(bill['name'], 'Laptop installment');
        expect(bill['defaultAmount'], '1000.00');
        expect(bill['recurrence'], 'monthly');
        expect(bill['categoryId'], _amortizationId);
        expect('${bill['startsOn']}'.substring(0, 10), day(first));
        // Later months fall on the same day as the first.
        expect(bill['dayOfMonth'], first.day);
        expect(
          '${bill['endsOn']}'.substring(0, 10),
          day(addMonthsClamped(first, 2)),
        );
      });

      testWidgets('a purchase made $label stays planned on that date', (
        tester,
      ) async {
        final asked = <ProjectionQuery>[];
        final harness = await _open(
          tester,
          const KasyaCheckScreen(),
          asked: asked,
        );
        final when = daysFromToday(ahead);

        await _type(tester, '3000');
        if (ahead > 0) await pickKasyaDate(tester, when);
        await _tap(tester, find.text('Check it'));
        expect(asked.last.purchaseDate, ahead > 0 ? day(when) : null);

        await _tap(tester, find.text('Add as planned expense'));
        await tester.pumpAndSettle(const Duration(seconds: 8));

        expect(find.byType(DatePickerDialog), findsNothing);
        final saved = harness.adapter
            .calls('POST', '/expenses')
            .single
            .jsonBody!;
        expect('${saved['spentAt']}'.substring(0, 10), day(when));
        // Even today, nothing leaves the balance until it is confirmed.
        expect(saved['status'], 'planned');
      });
    }

    testWidgets('a payment plan waits for a connection', (tester) async {
      await _open(tester, const KasyaCheckScreen(), online: false);

      await _type(tester, '3000');
      await _tap(tester, find.text('Installment'));
      await pickKasyaToday(tester);
      await _tap(tester, find.text('Check it'));

      expect(
        find.text('Adding a payment plan needs a connection.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<PillButton>(
              find.widgetWithText(PillButton, 'Add all 3 payments to my plan'),
            )
            .onPressed,
        isNull,
      );
    });
  });

  group('loan bills', () {
    testWidgets('a loan name fills the category and takes a payment count', (
      tester,
    ) async {
      final harness = await _open(tester, const AddBillScreen());

      await _tap(tester, find.text('Car amortization'));
      expect(find.text('Amortization'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('bill-amount')), '8500');
      await tester.ensureVisible(find.byKey(const ValueKey('bill-payments')));
      await tester.enterText(find.byKey(const ValueKey('bill-payments')), '36');
      await qaSettle(tester);
      expect(find.textContaining('Last payment:'), findsOneWidget);

      await _tap(tester, find.text('Save bill'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      final bill = harness.adapter
          .calls('POST', '/bill-templates')
          .single
          .jsonBody!;
      expect(bill['categoryId'], _amortizationId);
      final startsOn = DateTime.parse('${bill['startsOn']}'.substring(0, 10));
      expect(
        DateTime.parse('${bill['endsOn']}'.substring(0, 10)),
        addMonthsClamped(startsOn, 35),
      );
    });

    testWidgets('an ordinary bill has no end', (tester) async {
      final harness = await _open(tester, const AddBillScreen());

      await _tap(tester, find.text('Rent'));
      await tester.enterText(find.byKey(const ValueKey('bill-amount')), '900');
      await _tap(tester, find.text('Save bill'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      expect(
        harness.adapter.calls('POST', '/bill-templates').single.jsonBody,
        isNot(contains('endsOn')),
      );
    });

    testWidgets('"Once" asks for no number of payments', (tester) async {
      await _open(tester, const AddBillScreen());

      expect(find.byKey(const ValueKey('bill-payments')), findsOneWidget);
      await _tap(tester, find.text('Once'));
      expect(find.byKey(const ValueKey('bill-payments')), findsNothing);
    });

    test('amortization has its own icon, even for a car', () {
      expect(
        CategoryIconHelper.getIcon('Car amortization'),
        CategoryIconHelper.getIcon('Amortization'),
      );
      expect(
        CategoryIconHelper.getIcon('Car amortization'),
        isNot(CategoryIconHelper.getIcon('Transportation')),
      );
    });

    testWidgets('a savings goal does not offer Amortization', (tester) async {
      await _open(tester, const CreateGoalScreen());
      expect(find.text('Shopping'), findsOneWidget);
      expect(find.text('Amortization'), findsNothing);
    });
  });

  test('an older server without the outlook is reported plainly', () async {
    final harness = QaHarness();
    harness.adapter.responder = (request) =>
        const QaHttpResponse(statusCode: 404, payload: {'error': {}});
    final container = ProviderContainer(overrides: harness.baseOverrides);
    addTearDown(container.dispose);
    final query = projectionQuery();
    final subscription = container.listen(projectionProvider(query), (_, _) {});
    addTearDown(subscription.close);

    await expectLater(
      container.read(projectionProvider(query).future),
      throwsA(isA<ProjectionUnavailable>()),
    );
  });
}
