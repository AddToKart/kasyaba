import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/core/utils/next_payday_estimate.dart';
import 'package:kasyaba/features/kasyaba/screens/kasya_check_screen.dart';
import 'package:kasyaba/shared/widgets/pill_button.dart';

import 'package:kasyaba/core/utils/bill_schedule.dart';

import 'support/kasya_date.dart';
import 'support/qa_harness.dart';

/// Nov 20, 2026 with the 15th & 30th schedule: payday Nov 30, then Dec 15.
final _now = DateTime(2026, 11, 20);

UserProfile _profile(double? salary) => UserProfile(
  id: qaTestUserId,
  email: qaTestEmail,
  salaryAmount: salary,
  paydayFrequency: 'semi-monthly',
  paydaySchedule: '15th & 30th',
  minimumBalanceThreshold: 0,
);

BillItem _bill(DateTime due, double amount, {String status = 'upcoming'}) =>
    BillItem(
      id: '$due',
      name: 'Bill',
      amount: amount,
      dueDate: due,
      status: status,
    );

TransactionEntry _planned(DateTime date, double amount) => TransactionEntry(
  id: '$date',
  title: 'Planned',
  amount: amount,
  isExpense: true,
  date: date,
  categoryName: 'Shopping',
  status: 'planned',
);

NextPaydayEstimate? _estimate({
  double balance = 5000,
  double? salary = 25000,
  List<BillItem> bills = const [],
  List<TransactionEntry> planned = const [],
}) {
  final profile = _profile(salary);
  return estimateNextPayday(
    current: calculateDailySafeSpend(
      totalLiquidBalance: balance,
      bills: bills,
      goals: const [],
      profile: profile,
      planned: planned,
      now: _now,
    ),
    profile: profile,
    bills: bills,
    planned: planned,
    now: _now,
  );
}

void main() {
  test('takes only what falls due after payday, up to the following one', () {
    final estimate = _estimate(
      bills: [
        _bill(DateTime(2026, 11, 30), 700), // payday: reserved from today
        _bill(DateTime(2026, 12, 1), 3000),
        _bill(DateTime(2026, 12, 15), 500),
        _bill(DateTime(2026, 12, 16), 9000), // next period
        _bill(DateTime(2026, 12, 2), 9000, status: 'paid'),
      ],
      planned: [
        _planned(DateTime(2026, 11, 25), 100), // before payday
        _planned(DateTime(2026, 11, 30), 500), // from the new paycheck
        _planned(DateTime(2026, 12, 15), 9000), // from the following one
      ],
    )!;

    expect(estimate.payday, DateTime(2026, 11, 30));
    expect(estimate.followingPayday, DateTime(2026, 12, 15));
    expect(estimate.days, 15);
    expect(estimate.paycheck, 12500);
    expect(estimate.bills, 3500);
    expect(estimate.plannedExpenses, 500);
    // Leftover money from before payday is not added.
    expect(estimate.safeCash, 8500);
    expect(estimate.billsMayBeIncomplete, isFalse);
  });

  test('a shortfall before payday comes out of the paycheck', () {
    final estimate = _estimate(
      balance: 1000,
      bills: [_bill(DateTime(2026, 11, 28), 3000)],
    )!;
    expect(estimate.shortfall, 2000);
    expect(estimate.safeCash, 10500);
  });

  test('there is no estimate without pay details', () {
    expect(_estimate(salary: null), isNull);
    expect(_estimate(salary: 0), isNull);
  });

  test('paychecks follow the pay frequency', () {
    expect(paycheckAmount(26000, 'weekly'), 6000);
    expect(paycheckAmount(26000, 'bi-weekly'), 12000);
    expect(paycheckAmount(26000, 'monthly'), 26000);
    expect(paycheckAmount(26000, 'semi-monthly'), 13000);
  });

  Future<void> open(WidgetTester tester, String amount, double? salary) async {
    await QaHarness().pumpScreen(
      tester,
      const KasyaCheckScreen(),
      overrides: qaDefaultDataOverrides(profile: _profile(salary)),
      viewport: const Size(400, 1800),
    );
    await tester.enterText(find.byKey(const ValueKey('kasya-amount')), amount);
    await tester.pump();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await qaSettle(tester);
    await tester.tap(finder);
    await qaSettle(tester);
  }

  testWidgets('the date is asked before checking', (tester) async {
    await open(tester, '500', 60000);
    final today = daysFromToday(0);

    expect(find.text('When will you buy it?'), findsOneWidget);
    expect(
      kasyaDateText(tester),
      'Today, ${DateFormat('MMM d').format(today)}',
    );
    await openKasyaDate(tester);
    var dialog = tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));
    expect(dialog.firstDate, today);
    // One purchase can be anywhere in the forecast year.
    expect(dialog.lastDate, addMonthsClamped(today, 12));
    await tap(tester, find.text('Cancel'));

    await tap(tester, find.text('Installment'));
    expect(
      find.text('When should your first installment be due?'),
      findsOneWidget,
    );
    // No date is assumed for a payment plan.
    expect(kasyaDateText(tester), 'Choose a date');
    await openKasyaDate(tester);
    dialog = tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));
    expect(dialog.firstDate, today);
    // Bills are only listed about two months ahead.
    expect(dialog.lastDate, addMonthsClamped(today, 2));
  });

  PillButton checkButton(WidgetTester tester) =>
      tester.widget<PillButton>(find.widgetWithText(PillButton, 'Check it'));

  testWidgets('a payment plan cannot be checked until a date is chosen', (
    tester,
  ) async {
    await open(tester, '9000', 60000);
    await tap(tester, find.text('Installment'));

    expect(checkButton(tester).onPressed, isNull);
    expect(
      find.text('Choose the first due date below to check it.'),
      findsOneWidget,
    );
    // No verdict is previewed against an assumed date either.
    expect(find.textContaining('Until payday:'), findsNothing);

    // Closing the calendar chooses nothing.
    await openKasyaDate(tester);
    await tap(tester, find.text('Cancel'));
    expect(kasyaDateText(tester), 'Choose a date');
    expect(checkButton(tester).onPressed, isNull);

    // Today can be chosen like any other day.
    await pickKasyaToday(tester);
    expect(
      kasyaDateText(tester),
      'Today, ${DateFormat('MMM d').format(daysFromToday(0))}',
    );
    expect(checkButton(tester).onPressed, isNotNull);
    expect(find.textContaining('Until payday:'), findsOneWidget);
  });

  testWidgets('a purchase date does not answer the installment question', (
    tester,
  ) async {
    await open(tester, '500', 60000);

    await pickKasyaDate(tester, daysFromToday(200));
    await tap(tester, find.text('Installment'));
    expect(kasyaDateText(tester), 'Choose a date');

    // Each question keeps its own answer.
    await pickKasyaDate(tester, daysFromToday(10));
    await tap(tester, find.text('Pay in full'));
    expect(
      kasyaDateText(tester),
      DateFormat('EEE, MMM d, yyyy').format(daysFromToday(200)),
    );
    await tap(tester, find.text('Installment'));
    expect(
      kasyaDateText(tester),
      DateFormat('EEE, MMM d, yyyy').format(daysFromToday(10)),
    );
  });

  testWidgets('a date after payday is checked against that paycheck', (
    tester,
  ) async {
    // ₱9,000 is Medyo kasya against today's money. A ₱60,000 monthly salary
    // pays ₱30,000 per half month. Thirty days on is always past a payday.
    await open(tester, '9000', 60000);
    final later = daysFromToday(30);

    await pickKasyaDate(tester, later);
    expect(find.textContaining('From '), findsOneWidget);
    await tap(tester, find.text('Check it'));

    expect(find.text('Estimate for your next paycheck'), findsOneWidget);
    expect(find.text('Expected paycheck'), findsOneWidget);
    expect(find.text('Kasya.'), findsOneWidget);
    expect(find.textContaining('Estimated safe money from'), findsOneWidget);
    expect(
      find.text('Paid on ${DateFormat('MMM d').format(later)}'),
      findsOneWidget,
    );
    // The result shows the date; there is no second date control on it.
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('kasya-result-date'))).data,
      DateFormat('MMM d').format(later),
    );
    expect(find.byTooltip('Choose when to buy'), findsNothing);
  });

  // The next payday on the test profile's schedule.
  DateTime nextPayday() {
    final day = calculateDailySafeSpend(
      totalLiquidBalance: 0,
      bills: const [],
      goals: const [],
      profile: _profile(60000),
    ).nextPayday;
    return DateTime(day.year, day.month, day.day);
  }

  testWidgets('an installment due on payday uses the money held now', (
    tester,
  ) async {
    // Safe-to-spend holds a bill due on payday back from today's money.
    await open(tester, '9000', 60000);
    await tap(tester, find.text('Installment'));
    await pickKasyaDate(tester, nextPayday());
    await tap(tester, find.text('Check it'));

    expect(find.text('Estimate for your next paycheck'), findsNothing);
    expect(find.textContaining('Safe money until'), findsOneWidget);
  });

  testWidgets('an installment due after payday uses that paycheck', (
    tester,
  ) async {
    await open(tester, '9000', 60000);
    await tap(tester, find.text('Installment'));
    final payday = nextPayday();
    await pickKasyaDate(
      tester,
      DateTime(payday.year, payday.month, payday.day + 1),
    );
    await tap(tester, find.text('Check it'));

    expect(find.text('Estimate for your next paycheck'), findsOneWidget);
  });

  testWidgets('a purchase on payday itself uses that paycheck', (tester) async {
    await open(tester, '9000', 60000);
    await pickKasyaDate(tester, nextPayday());
    await tap(tester, find.text('Check it'));

    expect(find.text('Estimate for your next paycheck'), findsOneWidget);
  });

  testWidgets('today is checked against the money held now', (tester) async {
    await open(tester, '9000', 60000);

    await tap(tester, find.text('Check it'));

    expect(find.text('Medyo Kasya.'), findsOneWidget);
    expect(find.text('Estimate for your next paycheck'), findsNothing);
    expect(find.text('Paid today'), findsOneWidget);
  });

  testWidgets('without pay details a later date uses the money held now', (
    tester,
  ) async {
    await open(tester, '500', null);

    await pickKasyaDate(tester, daysFromToday(30));
    await tap(tester, find.text('Check it'));

    expect(find.text('Estimate for your next paycheck'), findsNothing);
    expect(find.textContaining('Safe money until'), findsOneWidget);
  });
}
