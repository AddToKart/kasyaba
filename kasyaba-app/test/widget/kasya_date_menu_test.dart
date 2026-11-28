import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/core/utils/next_payday_estimate.dart';
import 'package:kasyaba/features/kasyaba/screens/kasya_check_screen.dart';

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

  Future<void> check(WidgetTester tester, String amount, double? salary) async {
    await QaHarness().pumpScreen(
      tester,
      const KasyaCheckScreen(),
      overrides: qaDefaultDataOverrides(profile: _profile(salary)),
      viewport: const Size(400, 1800),
    );
    for (final key in amount.split('')) {
      await tester.tap(find.byKey(ValueKey('keypad-$key')));
      await tester.pump();
    }
    await tester.tap(find.text('Check it'));
    await qaSettle(tester);
    await tester.tap(find.byTooltip('Choose when to buy'));
    await qaSettle(tester);
  }

  testWidgets('choosing the next payday re-checks and says it is an estimate', (
    tester,
  ) async {
    // ₱9,000 is Medyo kasya against today's money. A ₱60,000 monthly salary
    // pays ₱30,000 per half month.
    await check(tester, '9000', 60000);

    await tester.tap(find.textContaining('Next payday ·'));
    await qaSettle(tester);

    expect(find.text('Estimate for your next paycheck'), findsOneWidget);
    expect(find.text('Expected paycheck'), findsOneWidget);
    // ₱9,000 of a ₱30,000 paycheck.
    expect(find.text('Kasya.'), findsOneWidget);
    expect(find.textContaining('Estimated safe money from'), findsOneWidget);
    expect(find.textContaining('Paid on'), findsOneWidget);

    // Back to today restores today's verdict.
    await tester.tap(find.byTooltip('Choose when to buy'));
    await qaSettle(tester);
    await tester.tap(find.text('Today').last);
    await qaSettle(tester);
    expect(find.text('Medyo Kasya.'), findsOneWidget);
    expect(find.text('Estimate for your next paycheck'), findsNothing);
  });

  testWidgets('without pay details the payday choice is disabled', (
    tester,
  ) async {
    await check(tester, '500', null);

    expect(find.text('Next payday: set up your pay in Profile'), findsOneWidget);
    await tester.tap(
      find.text('Next payday: set up your pay in Profile'),
    );
    await qaSettle(tester);
    expect(find.text('Estimate for your next paycheck'), findsNothing);
  });
}
