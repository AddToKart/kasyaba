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
    // A third, rounded up at the sixth decimal, never below the bills.
    expect(percentNeeded(30000, 10000), 33.333334);
    expect(shareOf(30000, 33.333334), 10000);
  });

  test('2b. the bills part is exactly the bills, not up to ₱5 more', () {
    // 12,345.67 of 50,000 is 24.69134%. Rounded up to 0.01% it was 24.70%,
    // which is 12,350.00: ₱4.33 more than the bills.
    final percent = percentNeeded(50000, 12345.67);
    expect(percent, 24.69134);
    expect(shareOf(50000, percent), 12345.67);
    expect(percentText(percent), '24.69134');
    // The screen shows 2 decimals; nothing is rounded in the figure itself.
    expect(percentShown(percent), '24.69');
    expect(percentShown(65), '65');
    expect(percentShown(12.5), '12.5');
  });

  test('2c. the bills part is exact for any bills under a ₱1,000,000 pay', () {
    for (final pay in [1000.0, 7777.77, 15000.0, 28450.55, 50000.0, 123456.78]) {
      for (var bills = 0.01; bills <= pay; bills += pay / 37 + 0.01) {
        final owed = (bills * 100).round() / 100;
        final percent = percentNeeded(pay, owed);
        expect(shareOf(pay, percent), owed, reason: '$owed of $pay');
      }
    }
  });

  test('2d. the split counts as whole at 100%, or up to 0.01% under', () {
    final bills = percentNeeded(50000, 12345.67); // 24.69134
    expect(isWholeSplit(totalPercent([bills, 75.3])), isTrue); // 99.99134
    expect(isWholeSplit(totalPercent([bills, 75.31])), isFalse); // over 100
    expect(isWholeSplit(totalPercent([bills, 75.29])), isFalse); // 99.98134
    expect(isWholeSplit(totalPercent([65, 25, 10])), isTrue);
    expect(isWholeSplit(totalPercent([65, 25, 9.99])), isFalse);
    // What to add or take off never overshoots.
    expect(percentToPlace(totalPercent([bills, 35])), 40.3);
    expect(percentOver(totalPercent([bills, 75.31])), 0.01);
    expect(percentToPlace(totalPercent([bills, 75.3])), 0);
  });

  test('2e. the spare under 0.01% goes to Savings, so the parts add up', () {
    final bills = percentNeeded(50000, 12345.67);
    final amounts = splitPay(50000, [
      (kind: kNeeds, percent: bills),
      (kind: kSavings, percent: 75.3),
      (kind: kWants, percent: 0.0),
    ]);
    expect(amounts[0], 12345.67);
    expect(amounts[1], 37654.33); // 37,650.00 and the 4.33 not placed
    expect(amounts.fold<double>(0, (a, b) => a + b), closeTo(50000, 1e-9));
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
