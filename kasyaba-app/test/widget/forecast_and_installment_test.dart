// Money left after expenses and obligations, the 12-month outlook, quick picks,
// installments and loan bills.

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
import 'package:kasyaba/core/providers/kasya_history_provider.dart';
import 'package:kasyaba/core/utils/kasya_verdict.dart';
import 'package:kasyaba/core/utils/bill_schedule.dart';
import 'package:kasyaba/core/utils/category_icon_helper.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/features/bills/screens/add_bill_screen.dart';
import 'package:kasyaba/features/kasyaba/data/purchase_presets.dart';
import 'package:kasyaba/features/kasyaba/screens/kasya_check_screen.dart';
import 'package:kasyaba/features/kasyaba/widgets/quick_picks.dart';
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
  double? salary = 30000,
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
        profile: qaDefaultProfile(salaryAmount: salary),
        categories: _categories,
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
  group('the Forecast page', () {
    testWidgets('is laid out as in the design', (tester) async {
      await _open(tester, const PlanningScreen());

      expect(
        find.text('Your spending habits and what is planned.'),
        findsOneWidget,
      );
      expect(find.byTooltip('How we calculate'), findsOneWidget);
      final tops = [
        for (final text in [
          'MONEY AFTER BILLS UNTIL ${DateFormat('MMM d').format(calculateSafeToSpend(cash: 0, bills: const [], goals: const []).nextPayday).toUpperCase()}',
          'Test a purchase',
          'SCHEDULED',
          'Planned transactions',
          'TIP FOR YOU',
          'WHERE YOU STAND',
        ])
          tester.getTopLeft(find.text(text)).dy,
      ];
      expect(tops, [...tops]..sort());
      // The forecast pages are gone: nothing here needs the server's guess.
      expect(find.text('See Outlook'), findsNothing);
      expect(find.text('YOUR OUTLOOK'), findsNothing);
      expect(find.textContaining('records'), findsNothing);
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

    testWidgets('recovery steps agree with money after bills', (tester) async {
      await _open(tester, const PlanningScreen());

      final title = tester
          .widget<Text>(find.textContaining(' after bills until '))
          .data!;
      final total = title.replaceAll(RegExp(r' after bills until .*'), '');
      // The same figure as the large one on the card above, never a daily one.
      expect(find.text(total), findsOneWidget);
      expect(find.textContaining('a day'), findsNothing);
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
        // Pesos and centavos, so the number pad has a decimal point.
        const TextInputType.numberWithOptions(decimal: true),
      );
      expect(field.readOnly, isFalse);
      // The app's own number pad is gone.
      for (final digit in ['1', '5', '9']) {
        expect(find.text(digit), findsNothing, reason: digit);
      }
      // Letters, a third centavo digit and a second decimal point never get in.
      await _type(tester, '12a');
      expect(_amountText(tester), '');
      await _type(tester, '1250.505');
      expect(_amountText(tester), '');
      await _type(tester, '1250.50');
      expect(_amountText(tester), '1250.50');
      await _type(tester, '1250');
      expect(_amountText(tester), '1250');
    });

    testWidgets('paying in full gets one verdict from the percent used', (
      tester,
    ) async {
      await _open(tester, const KasyaCheckScreen());

      await _type(tester, '3000');
      await _tap(tester, find.text('Check it'));

      expect(find.text('Kasya.'), findsOneWidget);
      // The cost is shown without a percent of the money used.
      expect(find.textContaining('This costs'), findsOneWidget);
      expect(find.textContaining('% used'), findsNothing);
      expect(find.textContaining('the months after'), findsNothing);
      expect(find.textContaining('/ day'), findsNothing);
    });

    testWidgets('an installment that fits the month keeps its verdict', (
      tester,
    ) async {
      // Two ₱30,000.00 paydays are ₱60,000.00 free. ₱1,000.00 a month is under half.
      await _open(tester, const KasyaCheckScreen());

      await _type(tester, '3000');
      await _tap(tester, find.text('Installment'));
      await pickKasyaToday(tester);
      await _tap(tester, find.text('Check it'));

      expect(find.text('Kasya.'), findsOneWidget);
      expect(find.text('Free money each month'), findsOneWidget);
    });

    testWidgets('a monthly payment over half the free money is Medyo kasya', (
      tester,
    ) async {
      // 2 paydays × ₱800.00 = ₱1,600.00 free. ₱1,000.00 ÷ ₱1,600.00 = 62%.
      await _open(tester, const KasyaCheckScreen(), salary: 800);

      await _type(tester, '3000');
      await _tap(tester, find.text('Installment'));
      await pickKasyaToday(tester);
      await _tap(tester, find.text('Check it'));

      expect(find.text('Medyo Kasya.'), findsOneWidget);
      expect(
        find.textContaining('is too much of your free ₱1,600.00 each month'),
        findsOneWidget,
      );
    });

    testWidgets('a monthly payment bigger than the free money is Hindi kasya', (
      tester,
    ) async {
      // 2 paydays × ₱400.00 = ₱800.00 free. ₱1,000.00 is more than all of it.
      await _open(tester, const KasyaCheckScreen(), salary: 400);

      await _type(tester, '3000');
      await _tap(tester, find.text('Installment'));
      await pickKasyaToday(tester);
      await _tap(tester, find.text('Check it'));

      expect(find.text('Hindi Kasya.'), findsOneWidget);
      expect(find.text('Free money each month'), findsOneWidget);
    });

    testWidgets('offline, an installment is still checked on the device', (
      tester,
    ) async {
      await _open(tester, const KasyaCheckScreen(), online: false);

      await _type(tester, '3000');
      await _tap(tester, find.text('Installment'));
      await pickKasyaToday(tester);
      await _tap(tester, find.text('Check it'));

      expect(find.text('Kasya.'), findsOneWidget);
      expect(find.text('Free money each month'), findsOneWidget);
      expect(find.byKey(const ValueKey('kasya-room-unknown')), findsNothing);
    });

    testWidgets('without a salary an installment only covers money after bills', (
      tester,
    ) async {
      await _open(tester, const KasyaCheckScreen(), salary: null);

      await _type(tester, '3000');
      await _tap(tester, find.text('Installment'));
      await pickKasyaToday(tester);
      await _tap(tester, find.text('Check it'));

      expect(find.byKey(const ValueKey('kasya-room-unknown')), findsOneWidget);
      expect(find.text('Free money each month'), findsNothing);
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

    String day(DateTime d) => d.toIso8601String().substring(0, 10);

    for (final (label, ahead) in [('today', 0), ('a later date', 20)]) {
      testWidgets('a plan starting $label saves the dates it showed', (
        tester,
      ) async {
        final harness = await _open(tester, const KasyaCheckScreen());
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
        final harness = await _open(tester, const KasyaCheckScreen());
        final when = daysFromToday(ahead);

        await _type(tester, '3000');
        if (ahead > 0) await pickKasyaDate(tester, when);
        await _tap(tester, find.text('Check it'));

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
    testWidgets('a loan is typed under Others and takes a payment count', (
      tester,
    ) async {
      final harness = await _open(tester, const AddBillScreen());

      await _tap(tester, find.text('Others'));
      await tester.enterText(find.byKey(const ValueKey('bill-name')), 'Car loan');
      await qaSettle(tester);
      // No category is asked for, and no amortization wording is shown.
      expect(find.text('Category'), findsNothing);
      expect(find.text('Amortization'), findsNothing);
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
      expect(bill['name'], 'Car loan');
      expect(bill, isNot(contains('categoryId')));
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

      final saved = harness.adapter.calls('POST', '/bill-templates').single.jsonBody!;
      // The tapped quick pick is the bill's name, and nothing else is asked.
      expect(saved['name'], 'Rent');
      expect(saved, isNot(contains('endsOn')));
      expect(saved, isNot(contains('categoryId')));
    });

    testWidgets('"Once" asks for no number of payments', (tester) async {
      await _open(tester, const AddBillScreen());

      expect(find.byKey(const ValueKey('bill-payments')), findsOneWidget);
      await _tap(tester, find.text('Once'));
      expect(find.byKey(const ValueKey('bill-payments')), findsNothing);
    });

    test('amortization has its own icon, even for a car', () {
      expect(
        CategoryIconHelper.getIcon('Car loan'),
        CategoryIconHelper.getIcon('Amortization'),
      );
      expect(
        CategoryIconHelper.getIcon('Car loan'),
        isNot(CategoryIconHelper.getIcon('Transportation')),
      );
    });

    testWidgets('a savings goal does not offer Amortization', (tester) async {
      await _open(tester, const CreateGoalScreen());
      expect(find.text('Emergency fund'), findsOneWidget);
      expect(find.text('Amortization'), findsNothing);
    });
  });

  group('History', () {
    testWidgets('the check screen has a History link under Check it', (
      tester,
    ) async {
      await _open(tester, const KasyaCheckScreen());
      expect(find.text('History'), findsOneWidget);
      expect(find.text('Your checks'), findsOneWidget);
      final check = tester.getTopLeft(find.text('Check it')).dy;
      final link = tester.getTopLeft(find.text('History')).dy;
      expect(link, greaterThan(check));
    });

    testWidgets('a check is kept in History, once', (tester) async {
      await _open(tester, const KasyaCheckScreen());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(KasyaCheckScreen)),
      );
      expect(container.read(kasyaHistoryProvider), isEmpty);

      await tester.enterText(find.byKey(const ValueKey('kasya-amount')), '3000');
      await tester.pump();
      await _tap(tester, find.text('Check it'));
      // The result rebuilds on every frame; it must still be one entry.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final entries = container.read(kasyaHistoryProvider);
      expect(entries, hasLength(1));
      expect(entries.single.amount, 3000);
      expect(entries.single.verdict, KasyaVerdict.kasya);
      expect(entries.single.item, 'This purchase');
      expect(entries.single.isInstallment, isFalse);
    });

    testWidgets('going back and checking again adds another', (tester) async {
      await _open(tester, const KasyaCheckScreen());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(KasyaCheckScreen)),
      );
      await tester.enterText(find.byKey(const ValueKey('kasya-amount')), '3000');
      await tester.pump();
      await _tap(tester, find.text('Check it'));
      await _tap(tester, find.byIcon(Icons.arrow_back_rounded));
      await tester.enterText(find.byKey(const ValueKey('kasya-amount')), '90000');
      await tester.pump();
      await _tap(tester, find.text('Check it'));

      final entries = container.read(kasyaHistoryProvider);
      expect(entries.map((e) => e.amount), [90000, 3000]);
      expect(entries.first.verdict, KasyaVerdict.hindiKasya);
    });
  });
}
