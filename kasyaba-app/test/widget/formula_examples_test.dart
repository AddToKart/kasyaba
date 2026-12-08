// The "?" sheets show each formula worked out with the user's own numbers,
// for example a ₱50,000 phone checked against the money after bills.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/core/utils/kasya_verdict.dart';
import 'package:kasyaba/core/utils/month_end.dart';
import 'package:kasyaba/features/kasyaba/screens/kasya_check_screen.dart';
import 'package:kasyaba/shared/widgets/formula_examples.dart';
import 'package:kasyaba/shared/widgets/formula_help.dart';

import 'support/qa_harness.dart';

void main() {
  test('a ₱50,000 phone against ₱32,000 after bills is worked out', () {
    const check = KasyaCheck(costToday: 50000, safeCash: 32000);
    final help = FormulaExamples.kasyaVerdict(check, subject: 'phone');
    expect(help.example, [
      '₱50,000.00 phone',
      '÷ ₱32,000.00 money after bills',
      '× 100 = 156.25%',
      'Shown as 156%, so the number matches the answer.',
      '= Hindi kasya (over 100%)',
    ]);

    final left = FormulaExamples.leftAfterBuying(check);
    expect(left.example, [
      '₱32,000.00 money after bills',
      '− ₱50,000.00 paid now',
      '= −₱18,000.00, so you are short by ₱18,000.00',
    ]);
  });

  test('exactly half is Kasya and says so', () {
    const check = KasyaCheck(costToday: 16000, safeCash: 32000);
    final help = FormulaExamples.kasyaVerdict(check);
    expect(help.example, contains('× 100 = 50%'));
    expect(help.example.last, '= Kasya (50% or less)');
  });

  test('money after bills lists every amount that is taken out', () {
    final calc = SafeToSpendCalculation(
      cash: 40000,
      billsDue: 5000,
      billsCount: 2,
      savings: 2000,
      plannedExpenses: 1000,
      nextPayday: DateTime(2026, 12, 15),
      daysUntilPayday: 14,
      paydayFrequency: 'monthly',
      paydaySchedule: '15',
    );
    expect(FormulaExamples.moneyAfterBills(calc).example, [
      '₱40,000.00 cash in your wallets',
      '− ₱5,000.00 bills due by Dec 15',
      '− ₱2,000.00 savings for your goals',
      '− ₱1,000.00 planned expenses before Dec 15',
      '= ₱32,000.00',
    ]);

    final budget = calculateDailyBudget(calc);
    expect(FormulaExamples.dailyBudget(calc, budget).example, [
      '₱32,000.00 money after bills',
      '÷ 14 days until your next pay',
      '= ₱2,285.71 a day, rounded down to the centavo',
    ]);

    final spent = calculateDailyBudget(calc, spentToday: 500);
    expect(FormulaExamples.dailyBudget(calc, spent).example, contains(
      '+ ₱500.00 spent today, put back so today\'s spending does not shrink the budget',
    ));
    expect(FormulaExamples.leftToday(spent).example.last, startsWith('= '));
  });

  test('installment: price + interest ÷ months, rounded up', () {
    final plan = calculateInstallmentComparison(
      purchaseAmount: 50000,
      tenureMonths: 12,
      monthlyInterestRatePercent: 1.5,
    );
    expect(FormulaExamples.totalInterest(plan).example, [
      '₱50,000.00 price',
      '× 1.5% interest a month = ₱750.00 a month',
      '× 12 months',
      '= ₱9,000.00',
    ]);
    expect(FormulaExamples.installmentMonthly(plan).example, [
      '₱50,000.00 price',
      '+ ₱9,000.00 total interest',
      '= ₱59,000.00',
      '÷ 12 months',
      '= ₱4,916.67 a month, rounded up to the centavo',
    ]);
  });

  test('free money each month and the month-end figures add up', () {
    const room = MonthlyRoom(
      payPerPayout: 15000,
      lowestPaydays: 2,
      monthlyBills: 8000,
      goalSavingsPerPayday: 500,
    );
    expect(FormulaExamples.freeMoney(room, monthlyInstallment: 4916.67).example,
        [
      '2 pays × ₱15,000.00 = ₱30,000.00 in your lowest-paid month',
      '− ₱8,000.00 bills each month',
      '− ₱1,000.00 savings for your goals',
      '= ₱21,000.00 free each month',
      'Monthly payment ₱4,916.67 ÷ ₱21,000.00 × 100 = 23.41%',
    ]);

    final m = MonthEnd(
      lastDay: DateTime(2026, 12, 31),
      moneyNow: 10000,
      paydaysLeft: 1,
      payComing: 15000,
      extraIncome: 0,
      bills: 6000,
      goalSavings: 1000,
      plannedExpenses: 500,
      daysLeft: 20,
    );
    expect(FormulaExamples.byMonthEnd(m).example.last, '= ₱17,500.00');
    expect(FormulaExamples.monthEndPerDay(m).example, [
      '₱17,500.00 by the end of the month',
      '÷ 20 days left',
      '= ₱875.00 a day, rounded down to the centavo',
    ]);
  });

  testWidgets('the Kasya answer for a ₱50,000 phone opens its sums', (
    tester,
  ) async {
    final harness = QaHarness();
    await harness.pumpScreen(
      tester,
      const KasyaCheckScreen(),
      overrides: qaDefaultDataOverrides(),
      viewport: const Size(800, 1600),
    );
    await tester.enterText(find.byKey(const ValueKey('kasya-amount')), '50000');
    await tester.pump();
    await tester.tap(find.text('Check it'));
    await qaSettle(tester);

    expect(find.text('Hindi Kasya.'), findsOneWidget);

    final help = find.byWidgetPredicate(
      (w) => w is FormulaHelp && w.title.startsWith('Kasya, Medyo'),
    );
    await tester.ensureVisible(help);
    await tester.tap(
      find.descendant(of: help, matching: find.byIcon(Icons.help_outline_rounded)),
    );
    await qaSettle(tester);

    expect(find.text('WITH YOUR NUMBERS'), findsOneWidget);
    final sheet = find.byKey(const ValueKey('formula-example'));
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.textContaining('₱50,000.00')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: sheet,
        matching: find.text('÷ ₱12,345.67 money after bills'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: sheet,
        matching: find.text('= Hindi kasya (over 100%)'),
      ),
      findsOneWidget,
    );
  });
}
