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
  // Pay per payout: ₱12,500 every 15th and 30th.
  double? salary = 12500,
  List<BillItem> bills = const [],
  List<TransactionEntry> planned = const [],
}) {
  final profile = _profile(salary);
  return estimateNextPayday(
    current: calculateSafeToSpend(
      cash: balance,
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
  test('takes only what falls due after pay, up to the following one', () {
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

  test('a shortfall before your next pay comes out of the pay', () {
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

  test('the pay is the pay each time, as entered', () {
    expect(_estimate(salary: 6000)!.paycheck, 6000);
  });

  test('a goal counted on that pay takes its save each pay', () {
    final profile = _profile(12500);
    final estimate = estimateNextPayday(
      current: calculateSafeToSpend(
        cash: 5000,
        bills: const [],
        goals: const [],
        profile: profile,
        now: _now,
      ),
      goals: const [
        // ₱3,000 left over Nov 30, Dec 15 and Dec 30: ₱1,000 per payday.
        SavingsGoal(
          id: 'g',
          name: 'Phone',
          targetAmount: 3000,
          currentAmount: 0,
          targetDate: '2026-12-30',
        ),
      ],
      profile: profile,
      bills: const [],
      now: _now,
    )!;
    expect(estimate.goalSavings, 1000);
    expect(estimate.safeCash, 11500);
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
    await open(tester, '500', 30000);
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
    await open(tester, '9000', 30000);
    await tap(tester, find.text('Installment'));

    expect(checkButton(tester).onPressed, isNull);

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
  });

  testWidgets('a purchase date does not answer the installment question', (
    tester,
  ) async {
    await open(tester, '500', 30000);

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

  testWidgets('a date after pay is checked against that pay', (
    tester,
  ) async {
    // ₱9,000 is Medyo kasya against today's money. The pay is ₱30,000 per
    // payout. Thirty days on is always past a payday.
    await open(tester, '9000', 30000);
    final later = daysFromToday(30);

    await pickKasyaDate(tester, later);
    await tap(tester, find.text('Check it'));

    expect(find.text('Estimate for your next pay'), findsOneWidget);
    expect(find.text('Expected pay'), findsOneWidget);
    expect(find.text('Kasya.'), findsOneWidget);
    expect(find.textContaining('Estimated safe to spend from'), findsOneWidget);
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
    final day = calculateSafeToSpend(
      cash: 0,
      bills: const [],
      goals: const [],
      profile: _profile(30000),
    ).nextPayday;
    return DateTime(day.year, day.month, day.day);
  }

  testWidgets('an installment due on pay uses the money held now', (
    tester,
  ) async {
    // Safe-to-spend holds a bill due on payday back from today's money.
    await open(tester, '9000', 30000);
    await tap(tester, find.text('Installment'));
    await pickKasyaDate(tester, nextPayday());
    await tap(tester, find.text('Check it'));

    expect(find.text('Estimate for your next pay'), findsNothing);
    expect(find.textContaining('Safe to spend until'), findsOneWidget);
  });

  testWidgets('an installment due after pay uses that pay', (
    tester,
  ) async {
    await open(tester, '9000', 30000);
    await tap(tester, find.text('Installment'));
    final payday = nextPayday();
    await pickKasyaDate(
      tester,
      DateTime(payday.year, payday.month, payday.day + 1),
    );
    await tap(tester, find.text('Check it'));

    expect(find.text('Estimate for your next pay'), findsOneWidget);
  });

  testWidgets('a purchase on pay itself uses that pay', (tester) async {
    await open(tester, '9000', 30000);
    await pickKasyaDate(tester, nextPayday());
    await tap(tester, find.text('Check it'));

    expect(find.text('Estimate for your next pay'), findsOneWidget);
  });

  testWidgets('today is checked against the money held now', (tester) async {
    await open(tester, '9000', 30000);

    await tap(tester, find.text('Check it'));

    expect(find.text('Medyo Kasya.'), findsOneWidget);
    expect(find.text('Estimate for your next pay'), findsNothing);
    expect(find.text('Paid today'), findsOneWidget);
  });

  testWidgets('without pay details a later date uses the money held now', (
    tester,
  ) async {
    await open(tester, '500', null);

    await pickKasyaDate(tester, daysFromToday(30));
    await tap(tester, find.text('Check it'));

    expect(find.text('Estimate for your next pay'), findsNothing);
    expect(find.textContaining('Safe to spend until'), findsOneWidget);
  });
}
