import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';

void main() {
  group('computeNextPayday', () {
    test('calculates 15th if today is before the 15th', () {
      final now = DateTime(2026, 10, 5);
      final nextPayday = computeNextPayday(now, schedule: '15th & 30th');
      expect(nextPayday.year, 2026);
      expect(nextPayday.month, 10);
      expect(nextPayday.day, 15);
    });

    test(
      'calculates 30th if today is after the 15th and before the 30th (14 days left)',
      () {
        final now = DateTime(2026, 10, 16);
        final nextPayday = computeNextPayday(now, schedule: '15th & 30th');
        expect(nextPayday.year, 2026);
        expect(nextPayday.month, 10);
        expect(nextPayday.day, 30);
        expect(nextPayday.difference(now).inDays, 14);
      },
    );

    test('calculates 15th of next month if today is past 30th', () {
      final now = DateTime(2026, 10, 31);
      final nextPayday = computeNextPayday(now, schedule: '15th & 30th');
      expect(nextPayday.year, 2026);
      expect(nextPayday.month, 11);
      expect(nextPayday.day, 15);
    });

    test('handles February correctly for 30th schedule (clamps to 28)', () {
      final now = DateTime(2026, 2, 16);
      final nextPayday = computeNextPayday(now, schedule: '15th & 30th');
      expect(nextPayday.year, 2026);
      expect(nextPayday.month, 2);
      expect(nextPayday.day, 28);
    });

    test('handles 1st & 15th schedule', () {
      final now = DateTime(2026, 10, 10);
      final nextPayday = computeNextPayday(now, schedule: '1st & 15th');
      expect(nextPayday.day, 15);

      final now2 = DateTime(2026, 10, 20);
      final nextPayday2 = computeNextPayday(now2, schedule: '1st & 15th');
      expect(nextPayday2.month, 11);
      expect(nextPayday2.day, 1);
    });

    test('handles 10th & 25th before the 10th', () {
      final nextPayday = computeNextPayday(
        DateTime(2026, 10, 5),
        schedule: '10th & 25th',
      );
      expect(nextPayday.year, 2026);
      expect(nextPayday.month, 10);
      expect(nextPayday.day, 10);
    });

    test('handles 10th & 25th after the 10th', () {
      final nextPayday = computeNextPayday(
        DateTime(2026, 10, 16),
        schedule: '10th & 25th',
      );
      expect(nextPayday.year, 2026);
      expect(nextPayday.month, 10);
      expect(nextPayday.day, 25);
    });

    test('handles 10th & 25th on a pay by moving to the next one', () {
      final nextPayday = computeNextPayday(
        DateTime(2026, 10, 10),
        schedule: '10th & 25th',
      );
      expect(nextPayday.month, 10);
      expect(nextPayday.day, 25);
    });

    test('handles 10th & 25th after the 25th with month rollover', () {
      final nextPayday = computeNextPayday(
        DateTime(2026, 10, 26),
        schedule: '10th & 25th',
      );
      expect(nextPayday.year, 2026);
      expect(nextPayday.month, 11);
      expect(nextPayday.day, 10);
    });

    test('handles 10th & 25th year rollover', () {
      final nextPayday = computeNextPayday(
        DateTime(2026, 12, 26),
        schedule: '10th & 25th',
      );
      expect(nextPayday.year, 2027);
      expect(nextPayday.month, 1);
      expect(nextPayday.day, 10);
    });

    test('supports bi-weekly frequency without a known pay', () {
      final now = DateTime(2026, 10, 5);
      final nextPayday = computeNextPayday(now, frequency: 'bi-weekly');
      expect(nextPayday.difference(now).inDays, 14);
    });

    test('supports weekly frequency', () {
      final now = DateTime(2026, 10, 5);
      final nextPayday = computeNextPayday(now, frequency: 'weekly');
      expect(nextPayday.difference(now).inDays, 7);
    });

    test('parses a custom single-day schedule', () {
      final nextPayday = computeNextPayday(
        DateTime(2026, 10, 5),
        schedule: 'Custom: 20th',
      );
      expect(nextPayday.month, 10);
      expect(nextPayday.day, 20);

      final rollover = computeNextPayday(
        DateTime(2026, 10, 25),
        schedule: 'Custom: 20th',
      );
      expect(rollover.month, 11);
      expect(rollover.day, 20);
    });

    test('parses a custom parenthesized day', () {
      final nextPayday = computeNextPayday(
        DateTime(2026, 10, 2),
        schedule: 'Other (5th)',
      );
      expect(nextPayday.month, 10);
      expect(nextPayday.day, 5);
    });

    test('falls back to 15th & 30th for custom without a day number', () {
      final nextPayday = computeNextPayday(
        DateTime(2026, 10, 5),
        schedule: 'Custom / Other',
      );
      expect(nextPayday.month, 10);
      expect(nextPayday.day, 15);
    });
  });

  // Revision plan test cases. Today is Sat Dec 5, 2026.
  final dec5 = DateTime(2026, 12, 5);
  const twice = UserProfile(
    id: 'u1',
    email: 'juan@example.com',
    paydayFrequency: 'semi-monthly',
    paydaySchedule: '15th & 30th',
    salaryAmount: 20000,
  );
  BillItem bill(String name, double amount, DateTime due, [String? status]) =>
      BillItem(
        id: name,
        name: name,
        amount: amount,
        dueDate: due,
        status: status ?? 'upcoming',
      );
  const phone = SavingsGoal(
    id: 'phone',
    name: 'Phone',
    targetAmount: 12000,
    currentAmount: 3000,
    targetDate: '2027-02-15',
  );
  TransactionEntry gift() => TransactionEntry(
    id: 'gift',
    title: 'Birthday gift',
    accountId: 'a1',
    amount: 500,
    isExpense: true,
    date: DateTime(2026, 12, 10),
    categoryName: 'Gifts',
    status: 'planned',
  );

  group('pays (formula 2)', () {
    test('5: twice a month on the 15th and 30th pays next on Dec 15', () {
      expect(
        computeNextPayday(
          dec5,
          frequency: 'semi-monthly',
          schedule: '15th & 30th',
        ),
        DateTime(2026, 12, 15),
      );
    });

    test('6: February 2027 pays on the 15th and 28th', () {
      expect(
        paydaysInMonth(
          DateTime(2027, 2),
          frequency: 'semi-monthly',
          schedule: '15th & 30th',
        ),
        [DateTime(2027, 2, 15), DateTime(2027, 2, 28)],
      );
    });

    test(
      '7: every 2 weeks from Nov 27 pays Dec 11, Dec 25 and 3 times in April',
      () {
        const every2 = 'from 2026-11-27';
        expect(
          paydaysInMonth(
            DateTime(2026, 12),
            frequency: 'bi-weekly',
            schedule: every2,
          ),
          [DateTime(2026, 12, 11), DateTime(2026, 12, 25)],
        );
        expect(
          paydaysInMonth(
            DateTime(2027, 4),
            frequency: 'bi-weekly',
            schedule: every2,
          ),
          [DateTime(2027, 4, 2), DateTime(2027, 4, 16), DateTime(2027, 4, 30)],
        );
        expect(
          payInMonth(
            15000,
            DateTime(2027, 4),
            frequency: 'bi-weekly',
            schedule: every2,
          ),
          45000,
        );
      },
    );

    test('8: daily pay is paid weekly on Saturday, next on Dec 12', () {
      expect(
        computeNextPayday(
          dec5,
          frequency: 'daily',
          schedule: 'from 2026-12-12',
        ),
        DateTime(2026, 12, 12),
      );
    });

    test('9: ₱20,000.00 twice a month is ₱40,000.00 in December', () {
      expect(
        payInMonth(
          20000,
          DateTime(2026, 12),
          frequency: 'semi-monthly',
          schedule: '15th & 30th',
        ),
        40000,
      );
    });

    test('finds the last pay on or before today', () {
      expect(
        lastPayday(dec5, frequency: 'semi-monthly', schedule: '15th & 30th'),
        DateTime(2026, 11, 30),
      );
    });
  });

  group('money after bills until your next pay (formula 4)', () {
    test(
      '2: the screen the panel flagged is ₱89,500.00 until Dec 6, one total',
      () {
        final calc = calculateSafeToSpend(
          cash: 100000,
          bills: [
            bill('Rent', 8000, DateTime(2026, 12, 6)),
            bill('Electricity', 2500, DateTime(2026, 12, 6)),
          ],
          goals: const [],
          profile: const UserProfile(
            id: 'u',
            email: 'e@example.com',
            paydayFrequency: 'monthly',
            paydaySchedule: '6th',
          ),
          now: dec5,
        );
        expect(calc.nextPayday, DateTime(2026, 12, 6));
        expect(calc.amount, 89500);
        expect(calc.isShort, isFalse);
      },
    );

    test('3: Juan has ₱11,700.00 money after bills until Dec 15', () {
      final calc = calculateSafeToSpend(
        cash: 18000,
        bills: [
          bill('Electricity', 2500, DateTime(2026, 12, 10)),
          bill('Internet', 1500, DateTime(2026, 12, 15)),
          // After payday, so not counted yet.
          bill('Rent', 8000, DateTime(2026, 12, 20)),
          // Paid and cancelled bills are never counted.
          bill('Water', 400, DateTime(2026, 12, 8), 'paid'),
          bill('Gym', 900, DateTime(2026, 12, 8), 'cancelled'),
        ],
        goals: const [phone],
        profile: twice,
        planned: [gift()],
        now: dec5,
      );
      expect(calc.billsDue, 4000);
      expect(calc.billsCount, 2);
      expect(calc.savings, 1800);
      expect(calc.goalReserves.single.paydaysLeft, 5);
      expect(calc.plannedExpenses, 500);
      expect(calc.amount, 11700);
      expect(calc.daysUntilPayday, 10);
    });

    test('with the phone goal paused, Juan has ₱13,500.00', () {
      final calc = calculateSafeToSpend(
        cash: 18000,
        bills: [
          bill('Electricity', 2500, DateTime(2026, 12, 10)),
          bill('Internet', 1500, DateTime(2026, 12, 15)),
        ],
        goals: [phone.copyWith(status: GoalStatus.paused)],
        profile: twice,
        planned: [gift()],
        now: dec5,
      );
      expect(calc.savings, 0);
      expect(calc.pausedGoals, 1);
      expect(calc.amount, 13500);
    });

    test(
      '4: ₱3,000.00 cash and ₱4,000.00 of bills shows ₱0.00, short by ₱1,000.00',
      () {
        final calc = calculateSafeToSpend(
          cash: 3000,
          bills: [bill('Electricity', 4000, DateTime(2026, 12, 10))],
          goals: const [],
          profile: twice,
          now: dec5,
        );
        expect(calc.amount, 0);
        expect(calc.isShort, isTrue);
        expect(calc.shortBy, 1000);
      },
    );

    test(
      'counts an overdue bill and takes saved-since-pay off the goal',
      () {
        final calc = calculateSafeToSpend(
          cash: 18000,
          bills: [bill('Water', 400, DateTime(2026, 11, 28), 'overdue')],
          goals: [phone.copyWith(savedSinceLastPayday: 500)],
          profile: twice,
          now: dec5,
        );
        expect(calc.billsDue, 400);
        expect(calc.savings, 1300);
      },
    );
  });

  group('savings goals (formula 5)', () {
    test('10: ₱9,000.00 left over 5 pays is ₱1,800.00 each pay', () {
      expect(
        paydaysLeftForGoal(
          phone,
          today: dec5,
          frequency: 'semi-monthly',
          schedule: '15th & 30th',
        ),
        5,
      );
      expect(
        savePerPayday(
          phone,
          today: dec5,
          frequency: 'semi-monthly',
          schedule: '15th & 30th',
        ),
        1800,
      );
    });

    test('saving each pay is rounded up to the centavo', () {
      // ₱9,000.00 left over 7 paydays is ₱1,285.7142…, asked as ₱1,285.72.
      const goal = SavingsGoal(
        id: 'g',
        name: 'Trip',
        targetAmount: 12000,
        currentAmount: 3000,
        targetDate: '2027-03-15',
      );
      expect(
        savePerPayday(
          goal,
          today: dec5,
          frequency: 'semi-monthly',
          schedule: '15th & 30th',
        ),
        1285.72,
      );
    });

    test(
      'resuming in January: keep Feb 15 is ₱3,000.00, move to Mar 15 is ₱1,800.00',
      () {
        final jan14 = DateTime(2027, 1, 14);
        double perPayday(SavingsGoal goal) => savePerPayday(
          goal,
          today: jan14,
          frequency: 'semi-monthly',
          schedule: '15th & 30th',
        );
        expect(perPayday(phone), 3000);
        expect(perPayday(phone.copyWith(targetDate: '2027-03-15')), 1800);
      },
    );

    test('a skipped goal counts again from its next pay', () {
      final skipped = phone.copyWith(
        status: GoalStatus.skipThisPayday,
        skipUntil: '2026-12-15',
      );
      expect(countsInReserve(skipped, dec5), isFalse);
      expect(countsInReserve(skipped, DateTime(2026, 12, 15)), isTrue);
    });

    test(
      '"Save when I can" goals have no amount each pay and never count',
      () {
        final flexible = phone.copyWith(
          status: GoalStatus.flexible,
          targetDate: null,
        );
        expect(
          savePerPayday(flexible, today: dec5, frequency: 'semi-monthly'),
          0,
        );
        expect(countsInReserve(flexible, dec5), isFalse);
      },
    );

    test('asks for all that is left once no pay is left', () {
      expect(
        savePerPayday(
          phone,
          today: DateTime(2027, 2, 20),
          frequency: 'semi-monthly',
          schedule: '15th & 30th',
        ),
        9000,
      );
    });
  });

  group('installments (formula 7)', () {
    test('centavos: interest to the centavo, the payment rounded up', () {
      // ₱1,234.56 at 2% for 3 months: 74.0736 interest, so ₱74.07.
      // (1,234.56 + 74.07) ÷ 3 = 436.21 exactly.
      final exact = calculateInstallmentComparison(
        purchaseAmount: 1234.56,
        tenureMonths: 3,
        monthlyInterestRatePercent: 2,
      );
      expect(exact.totalInterest, 74.07);
      expect(exact.totalCost, closeTo(1308.63, 1e-9));
      expect(exact.monthlyInstallment, 436.21);
      // ₱10,000 at 1.5% for 6 months: 10,900 ÷ 6 = 1,816.666…, so ₱1,816.67.
      final rounded = calculateInstallmentComparison(
        purchaseAmount: 10000,
        tenureMonths: 6,
        monthlyInterestRatePercent: 1.5,
      );
      expect(rounded.monthlyInstallment, 1816.67);
    });

    test('15: a ₱24,000.00 laptop at 1.5% for 12 months is ₱2,360.00 a month', () {
      final plan = calculateInstallmentComparison(
        purchaseAmount: 24000,
        tenureMonths: 12,
        monthlyInterestRatePercent: 1.5,
      );
      expect(plan.totalInterest, closeTo(4320, 0.001));
      expect(plan.monthlyInstallment, closeTo(2360, 0.001));
    });

    test('15: Juan free money each month is ₱24,400.00', () {
      const room = MonthlyRoom(
        payPerPayout: 20000,
        lowestPaydays: 2,
        monthlyBills: 12000,
        goalSavingsPerPayday: 1800,
      );
      // 2 × 20,000 = 40,000 pay; 2 × 1,800 = 3,600 goals.
      expect(room.lowestMonthPay, 40000);
      expect(room.goalSavings, 3600);
      // 40,000 − 12,000 − 3,600 = 24,400.
      expect(room.room, 24400);
    });

    test(
      'adds up the bills due this month, paid or not, but not cancelled',
      () {
        expect(
          monthlyBillsIn([
            bill('Electricity', 2500, DateTime(2026, 12, 10)),
            bill('Internet', 1500, DateTime(2026, 12, 15), 'paid'),
            bill('Rent', 8000, DateTime(2026, 12, 20)),
            bill('Gym', 900, DateTime(2026, 12, 8), 'cancelled'),
            bill('Rent', 8000, DateTime(2027, 1, 20)),
          ], dec5),
          12000,
        );
      },
    );

    test('knows the pays in the lowest-paid month', () {
      expect(lowestPaydaysInMonth('monthly'), 1);
      expect(lowestPaydaysInMonth('semi-monthly'), 2);
      expect(lowestPaydaysInMonth('bi-weekly'), 2);
      expect(lowestPaydaysInMonth('weekly'), 4);
      expect(lowestPaydaysInMonth('daily'), 4);
    });
  });

  group('adjustedLiquidBalance', () {
    test('falls back to dashboard total when balances are unavailable', () {
      expect(
        adjustedLiquidBalance(
          dashboardTotalBalance: 10000,
          accountBalances: null,
          excludedAccountIds: {'a1'},
        ),
        10000.0,
      );
      expect(
        adjustedLiquidBalance(
          dashboardTotalBalance: 10000,
          accountBalances: const {},
          excludedAccountIds: {'a1'},
        ),
        10000.0,
      );
    });

    test('falls back to dashboard total when nothing is excluded', () {
      expect(
        adjustedLiquidBalance(
          dashboardTotalBalance: 10000,
          accountBalances: const {'a1': 4000, 'a2': 6000},
          excludedAccountIds: const {},
        ),
        10000.0,
      );
    });

    test('sums only the non-excluded accounts', () {
      expect(
        adjustedLiquidBalance(
          dashboardTotalBalance: 10000,
          accountBalances: const {'a1': 4000, 'a2': 6000, 'a3': 2500},
          excludedAccountIds: const {'a2'},
        ),
        6500.0,
      );
    });

    test('returns raw negative sums for callers to clamp', () {
      expect(
        adjustedLiquidBalance(
          dashboardTotalBalance: 10000,
          accountBalances: const {'a1': -500, 'a2': 1000},
          excludedAccountIds: const {'a2'},
        ),
        -500.0,
      );
    });
  });

  group('daily budget', () {
    SafeToSpendCalculation calc({double cash = 18000, double bills = 4000}) =>
        SafeToSpendCalculation(
          cash: cash,
          billsDue: bills,
          billsCount: 1,
          savings: 1800,
          plannedExpenses: 500,
          nextPayday: DateTime(2026, 12, 15),
          daysUntilPayday: 10,
          paydayFrequency: 'semi-monthly',
          paydaySchedule: '15th & 30th',
        );

    test('is money after bills over the days until your next pay, to the centavo', () {
      final budget = calculateDailyBudget(calc());
      expect(budget.perDay, 1170); // 11,700 ÷ 10
      expect(budget.days, 10);
      expect(budget.left, 1170);
      // 11,701 ÷ 10 = 1,170.10, exactly, with no peso rounded away.
      expect(calculateDailyBudget(calc(cash: 18001)).perDay, 1170.1);
      // 10,000 ÷ 7 = 1,428.5714…, rounded down to the centavo, never up.
      final sevenDays = SafeToSpendCalculation(
        cash: 10000,
        billsDue: 0,
        billsCount: 0,
        savings: 0,
        plannedExpenses: 0,
        nextPayday: DateTime(2026, 12, 15),
        daysUntilPayday: 7,
        paydayFrequency: 'semi-monthly',
        paydaySchedule: '15th & 30th',
      );
      expect(calculateDailyBudget(sevenDays).perDay, 1428.57);
      // ₱11,500 ÷ 8 days = ₱1,437.50: all of it is spent by payday, to the centavo.
      final eightDays = SafeToSpendCalculation(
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
      expect(calculateDailyBudget(eightDays).perDay * 8, 11500);
    });

    test('spending today lowers what is left, not the budget', () {
      // The ₱250.00 is already out of the cash, so it is added back.
      final budget = calculateDailyBudget(calc(cash: 17750), spentToday: 250);
      expect(budget.perDay, 1170);
      expect(budget.left, 920);
      expect(budget.usedShare, closeTo(250 / 1170, 1e-9));
    });

    test('going over shows how much, and the bar stops at full', () {
      final budget = calculateDailyBudget(calc(cash: 16500), spentToday: 1500);
      expect(budget.perDay, 1170);
      expect(budget.over, 330);
      expect(budget.left, 0);
      expect(budget.usedShare, 1);
    });

    test('is ₱0.00 when bills and savings are more than the cash', () {
      final budget = calculateDailyBudget(
        calc(cash: 3000, bills: 4000),
        spentToday: 300,
      );
      expect(budget.perDay, 0);
      expect(budget.left, 0);
    });

    test('pay itself counts as a day, so it never divides by zero', () {
      final today = SafeToSpendCalculation(
        cash: 900,
        billsDue: 0,
        billsCount: 0,
        savings: 0,
        plannedExpenses: 0,
        nextPayday: DateTime(2026, 12, 8),
        daysUntilPayday: 0,
        paydayFrequency: 'semi-monthly',
        paydaySchedule: '15th & 30th',
      );
      expect(calculateDailyBudget(today).perDay, 900);
    });

    test('spent today counts only posted expenses that are not bills', () {
      final day = DateTime(2026, 12, 8, 15);
      TransactionEntry entry(
        double amount, {
        bool isExpense = true,
        String type = 'expense',
        String status = 'posted',
        bool isBill = false,
        DateTime? date,
        String? accountId,
      }) => TransactionEntry(
        id: '$amount$type$status$isBill',
        title: 'x',
        amount: amount,
        isExpense: isExpense,
        date: date ?? DateTime(2026, 12, 8, 9),
        categoryName: 'Food',
        type: type,
        status: status,
        isBill: isBill,
        accountId: accountId,
      );
      final entries = [
        entry(100),
        entry(50, status: 'pending_sync'),
        entry(25, isBill: true), // paid bills are already set aside
        entry(30, status: 'planned'),
        entry(40, status: 'cancelled'),
        entry(500, isExpense: false, type: 'income'),
        entry(60, isExpense: false, type: 'transfer'),
        entry(70, date: DateTime(2026, 12, 7, 23)), // yesterday
        entry(80, accountId: 'left-out'),
      ];
      expect(spentOnDay(entries, day), 100 + 50 + 80);
      expect(
        spentOnDay(entries, day, excludedAccountIds: {'left-out'}),
        150,
      );
    });
  });

  group('exact to the centavo', () {
    test('calendar days are counted whole, even across a clock change', () {
      // A 23-hour or 25-hour day is still one day.
      expect(daysBetween(DateTime(2026, 3, 7), DateTime(2026, 3, 9)), 2);
      expect(daysBetween(DateTime(2026, 10, 30), DateTime(2026, 11, 2)), 3);
      expect(daysBetween(DateTime(2026, 12, 8), DateTime(2026, 12, 16)), 8);
      expect(daysBetween(DateTime(2026, 12, 16), DateTime(2026, 12, 8)), -8);
    });

    test('a goal left to save is Goal − Saved to the centavo', () {
      // 1000.10 − 500.05 is 500.04999999999995 in a double.
      const goal = SavingsGoal(
        id: 'g',
        name: 'Fan',
        targetAmount: 1000.10,
        currentAmount: 500.05,
        targetDate: '2027-02-15',
      );
      expect(goal.remainingAmount, 500.05);
      expect(
        const SavingsGoal(
          id: 'g2',
          name: 'Done',
          targetAmount: 100,
          currentAmount: 150,
        ).remainingAmount,
        0,
      );
    });

    test('money after bills is the exact sum of its lines', () {
      // 0.1 + 0.2 style noise never reaches the screen.
      final calc = SafeToSpendCalculation(
        cash: 100.10,
        billsDue: 50.05,
        billsCount: 1,
        savings: 0.10,
        plannedExpenses: 0.20,
        nextPayday: DateTime(2026, 12, 16),
        daysUntilPayday: 5,
        paydayFrequency: 'semi-monthly',
        paydaySchedule: '15th & 30th',
      );
      expect(calc.total, 49.75);
      expect(calculateDailyBudget(calc).perDay, 9.95); // 49.75 ÷ 5
      expect(calculateDailyBudget(calc).perDay * 5, calc.total);
    });
  });
}
