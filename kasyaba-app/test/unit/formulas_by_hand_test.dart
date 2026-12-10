// The examples in docs/FORMULAS.md that the app works out itself. The ones the
// server works out are in kasyaba-backend/src/lib/allocation.test.ts.
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/core/utils/kasya_verdict.dart';
import 'package:kasyaba/core/utils/savings_check.dart';
import 'package:kasyaba/core/utils/split_math.dart';

void main() {
  test('1. split: 100,000 at 65, 25 and 10 percent', () {
    expect(shareOf(100000, 65), 65000);
    expect(shareOf(100000, 25), 25000);
    expect(shareOf(100000, 10), 10000);
    expect(totalPercent([65, 25, 10]), 100);
  });

  test('1. spare centavos go to Savings, so the parts add up exactly', () {
    const parts = [
      (kind: kNeeds, percent: 65.0),
      (kind: kSavings, percent: 25.0),
      (kind: kWants, percent: 10.0),
    ];
    expect(splitPay(100000.01, parts), [65000, 25000.01, 10000]);
    expect(splitPay(0.07, parts), [0.04, 0.03, 0.0]);
    // Every centavo is accounted for, whatever the pay.
    for (var centavos = 1; centavos < 40000; centavos += 7) {
      final amounts = splitPay(centavos / 100, parts);
      expect(
        amounts.fold<int>(0, (sum, a) => sum + (a * 100).round()),
        centavos,
      );
    }
  });

  test('1. while the percents are short of 100, nothing extra is handed out', () {
    expect(
      splitPay(1000, const [
        (kind: kNeeds, percent: 50.0),
        (kind: kSavings, percent: 20.0),
      ]),
      [500, 200],
    );
  });

  test('2. bills of 18,500 need 18.5 percent; the percent rounds up', () {
    expect(percentNeeded(100000, 18500), 18.5);
    expect(percentNeeded(30000, 10000), 33.34);
  });

  test('6. goal: (6,000 − 1,500) ÷ 3 pays, and 10,000 ÷ 3 rounds up', () {
    final today = DateTime(2026, 12, 18);
    double each(double target, double saved) => savePerPayday(
      SavingsGoal(
        id: 'g',
        name: 'Phone',
        targetAmount: target,
        currentAmount: saved,
        targetDate: '2027-02-28',
      ),
      today: today,
      frequency: 'monthly',
      schedule: '30th',
    );
    expect(each(6000, 1500), 1500);
    expect(each(10000, 0), 3333.34);
  });

  test('7. installment: 24,000 at 1.5% for 12 months is 2,360 a month', () {
    final plan = calculateInstallmentComparison(
      purchaseAmount: 24000,
      tenureMonths: 12,
      monthlyInterestRatePercent: 1.5,
    );
    expect(plan.totalInterest, 4320);
    expect(plan.monthlyInstallment, 2360);
  });

  test('8. KasyaBa?: against 25,000 in Savings', () {
    KasyaCheck check(double cost) =>
        KasyaCheck(costToday: cost, safeCash: 25000);
    expect(check(10000).percentUsed, 40);
    expect(check(10000).verdict, KasyaVerdict.kasya);
    expect(check(20000).percentUsed, 80);
    expect(check(20000).verdict, KasyaVerdict.medyoKasya);
    expect(check(30000).verdict, KasyaVerdict.hindiKasya);
    expect(check(30000).shortBy, 5000);
  });

  test('8. Savings on Jan 31: two more paydays, less what is planned', () {
    final today = DateTime(2026, 12, 18);
    final paydays = paydaysThrough(today, DateTime(2027, 1, 31), 30);
    expect(paydays, 2);
    final outlook = SavingsOutlook(
      now: 25000,
      planned: 5000,
      monthly: 25000,
      paydays: paydays,
    );
    expect(outlook.available, 70000);
  });

  test('8. monthly check: 25,000 − 1,500 = 23,500 free', () {
    expect(roomVerdict(2360, 23500), KasyaVerdict.kasya);
    expect(roomVerdict(13000, 23500), KasyaVerdict.medyoKasya);
  });
}
