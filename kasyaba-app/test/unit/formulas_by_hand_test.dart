// Every example in docs/FORMULAS.md, so the page and the app cannot drift.
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/core/utils/kasya_verdict.dart';

void main() {
  final today = DateTime(2026, 12, 7);

  BillItem bill(double amount, DateTime due) =>
      BillItem(id: '$amount', name: 'Bill', amount: amount, dueDate: due);

  SafeToSpendCalculation safe() => calculateSafeToSpend(
    now: today,
    cash: 20000,
    bills: [
      bill(2000, DateTime(2026, 12, 10)),
      bill(1000, DateTime(2026, 12, 12)),
    ],
    goals: const [
      SavingsGoal(
        id: 'g',
        name: 'Goal',
        targetAmount: 1500,
        currentAmount: 0,
        targetDate: '2026-12-15',
      ),
    ],
    planned: [
      TransactionEntry(
        id: 'p',
        title: 'Gift',
        amount: 500,
        isExpense: true,
        date: DateTime(2026, 12, 10),
        categoryName: 'x',
        status: 'planned',
      ),
    ],
  );

  test('1. money after bills: 20,000 − 3,000 − 1,500 − 500 = 15,000', () {
    final calc = safe();
    expect(calc.billsDue, 3000);
    expect(calc.savings, 1500);
    expect(calc.plannedExpenses, 500);
    expect(calc.amount, 15000);
  });

  test('2. daily budget: (15,000 + 400) ÷ 8 = 1,925, left today 1,525', () {
    final budget = calculateDailyBudget(safe(), spentToday: 400);
    expect(budget.days, 8);
    expect(budget.perDay, 1925);
    expect(budget.left, 1525);
  });

  test('3. goal: (6,000 − 1,500) ÷ 3 pays = 1,500 each pay', () {
    // Paydays after Dec 7 up to Dec 30: Dec 15, Dec 30 and, with a goal date
    // of Jan 15, Jan 15 = 3.
    final goal = const SavingsGoal(
      id: 'g',
      name: 'Phone',
      targetAmount: 6000,
      currentAmount: 1500,
      targetDate: '2027-01-15',
    );
    expect(paydaysLeftForGoal(goal, today: today), 3);
    expect(savePerPayday(goal, today: today), 1500);
  });

  test('2. centavos: 11,500 ÷ 8 days is exactly 1,437.50, nothing is dropped', () {
    final calc = SafeToSpendCalculation(
      cash: 11500,
      billsDue: 0,
      billsCount: 0,
      savings: 0,
      plannedExpenses: 0,
      nextPayday: DateTime(2026, 12, 16),
      daysUntilPayday: 8,
      paydayFrequency: 'semi-monthly',
      paydaySchedule: '15th & 30th',
    );
    expect(calculateDailyBudget(calc).perDay, 1437.5);
    // 10,000 ÷ 7 = 1,428.5714…, rounded down to the centavo.
    final seven = SafeToSpendCalculation(
      cash: 10000,
      billsDue: 0,
      billsCount: 0,
      savings: 0,
      plannedExpenses: 0,
      nextPayday: DateTime(2026, 12, 14),
      daysUntilPayday: 7,
      paydayFrequency: 'semi-monthly',
      paydaySchedule: '15th & 30th',
    );
    expect(calculateDailyBudget(seven).perDay, 1428.57);
  });

  test('3. goal: 10,000 ÷ 3 pays = 3,333.34 each pay, rounded up', () {
    const goal = SavingsGoal(
      id: 'g',
      name: 'Phone',
      targetAmount: 10000,
      currentAmount: 0,
      targetDate: '2027-01-15',
    );
    expect(savePerPayday(goal, today: today), 3333.34);
  });

  test('4. installment: 10,000 at 1% for 7 months is 1,528.58, rounded up', () {
    final plan = calculateInstallmentComparison(
      purchaseAmount: 10000,
      tenureMonths: 7,
      monthlyInterestRatePercent: 1,
    );
    expect(plan.totalInterest, 700);
    expect(plan.monthlyInstallment, 1528.58);
  });

  test('4. installment: 24,000 at 1.5% for 12 months is 2,360 a month', () {
    final plan = calculateInstallmentComparison(
      purchaseAmount: 24000,
      tenureMonths: 12,
      monthlyInterestRatePercent: 1.5,
    );
    expect(plan.totalInterest, 4320);
    expect(plan.totalCost, 28320);
    expect(plan.monthlyInstallment, 2360);
  });

  test('5. KasyaBa?: 6,000 is 40%, 9,000 is 60%, 16,000 is 107%', () {
    KasyaCheck check(double cost) =>
        KasyaCheck(costToday: cost, safeCash: 15000);
    expect(check(6000).percentUsed, 40);
    expect(check(6000).verdict, KasyaVerdict.kasya);
    expect(check(7500).verdict, KasyaVerdict.kasya); // exactly 50%
    expect(check(9000).percentUsed, 60);
    expect(check(9000).verdict, KasyaVerdict.medyoKasya);
    expect(check(16000).percentUsed, 107);
    expect(check(16000).verdict, KasyaVerdict.hindiKasya);
  });

  test('5. monthly check: 40,000 − 12,000 − 3,600 = 24,400 free', () {
    const room = MonthlyRoom(
      payPerPayout: 20000,
      lowestPaydays: 2,
      monthlyBills: 12000,
      goalSavingsPerPayday: 1800,
    );
    expect(room.room, 24400);
    // 2,360 is 10%.
    expect(roomVerdict(2360, room.room), KasyaVerdict.kasya);
    // 13,000 is 53%.
    expect(roomVerdict(13000, room.room), KasyaVerdict.medyoKasya);
  });
}
