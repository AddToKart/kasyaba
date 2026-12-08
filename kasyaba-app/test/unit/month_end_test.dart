import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/month_end.dart';

// Every expected number below is worked out by hand in the comment above it.

const _profile = UserProfile(
  id: 'u',
  email: 'e',
  salaryAmount: 15000,
  paydayFrequency: 'semi-monthly',
  paydaySchedule: '15th & 30th',
);

BillItem _bill(String name, double amount, DateTime due, {String status = 'upcoming'}) =>
    BillItem(id: name, name: name, amount: amount, dueDate: due, status: status);

TransactionEntry _planned(
  String title,
  double amount,
  DateTime date, {
  bool expense = true,
  String? accountId,
}) => TransactionEntry(
  id: title,
  title: title,
  amount: amount,
  isExpense: expense,
  date: date,
  categoryName: 'x',
  type: expense ? 'expense' : 'income',
  status: 'planned',
  accountId: accountId,
);

void main() {
  // Today is Dec 7, 2026. The month ends on Dec 31, so 24 days are left.
  final today = DateTime(2026, 12, 7);

  test('the app and the server give the same answer for Juan (₱41,900.00)', () {
    // The same scenario is in the server's forecast tests, with the same
    // answer: paid ₱20,000 on the 15th and 30th, today Dec 5, 2026.
    final result = computeMonthEnd(
      today: DateTime(2026, 12, 5),
      cash: 18000,
      profile: const UserProfile(
        id: 'juan',
        email: 'j',
        salaryAmount: 20000,
        paydayFrequency: 'semi-monthly',
        paydaySchedule: '15th & 30th',
      ),
      bills: [
        _bill('Rent', 8000, DateTime(2026, 12, 10)),
        _bill('Bills', 4000, DateTime(2026, 12, 20)),
      ],
      goals: [
        // ₱9,000 left over 5 paydays (Dec 15, Dec 30, Jan 15, Jan 30, Feb 15)
        // is ₱1,800 each; 2 of them fall in December.
        const SavingsGoal(
          id: 'phone',
          name: 'Phone',
          targetAmount: 12000,
          currentAmount: 3000,
          targetDate: '2027-02-15',
        ),
      ],
      planned: [_planned('Gift', 500, DateTime(2026, 12, 12))],
    );
    expect(result.goalSavings, 3600);
    // 18,000 + 40,000 − 12,000 − 3,600 − 500
    expect(result.left, 41900);
  });

  test('worked example: every line adds up by hand', () {
    final result = computeMonthEnd(
      today: today,
      cash: 10000,
      profile: _profile,
      bills: [
        _bill('Rent', 3000, DateTime(2026, 12, 10)),
        _bill('Internet', 2000, DateTime(2026, 12, 20)),
        _bill('Paid already', 500, DateTime(2026, 12, 9), status: 'paid'),
        _bill('Next month', 4000, DateTime(2027, 1, 5)),
      ],
      goals: [
        // Needs 6,000 by Dec 30: paydays Dec 15 and Dec 30, so 3,000 each.
        const SavingsGoal(
          id: 'g',
          name: 'Phone',
          targetAmount: 6000,
          currentAmount: 0,
          targetDate: '2026-12-30',
        ),
      ],
      planned: [
        _planned('Gift', 1000, DateTime(2026, 12, 25)),
        _planned('13th month pay', 20000, DateTime(2026, 12, 24), expense: false),
        // The regular pay is already counted, so it is not extra money.
        _planned('Salary', 15000, DateTime(2026, 12, 15), expense: false),
      ],
    );

    // Paydays left: Dec 15 and Dec 30 = 2.
    expect(result.paydaysLeft, 2);
    // Pay coming: 2 × 15,000 = 30,000.
    expect(result.payComing, 30000);
    // Extra income: 20,000.
    expect(result.extraIncome, 20000);
    // Bills: 3,000 + 2,000 = 5,000 (paid and next month's are left out).
    expect(result.bills, 5000);
    // Goal savings: 3,000 × 2 paydays = 6,000.
    expect(result.goalSavings, 6000);
    // Planned expenses: 1,000.
    expect(result.plannedExpenses, 1000);
    // Coming 50,000, going 12,000.
    expect(result.coming, 50000);
    expect(result.going, 12000);
    // Left: 10,000 + 50,000 − 12,000 = 48,000.
    expect(result.left, 48000);
    // 24 days left (Dec 7 to Dec 31): 48,000 ÷ 24 = 2,000 a day.
    expect(result.daysLeft, 24);
    expect(result.perDay, 2000);
    expect(result.lastDay, DateTime(2026, 12, 31));
    expect(result.isShort, isFalse);
  });

  test('on the last day of the month there is at least one day to divide by', () {
    final result = computeMonthEnd(
      today: DateTime(2026, 12, 31),
      cash: 900,
      profile: _profile,
      bills: const [],
      goals: const [],
      planned: const [],
    );
    expect(result.daysLeft, 1);
    expect(result.perDay, 900);
  });

  test('a per-day amount is rounded down to the centavo', () {
    // 1,000 ÷ 24 = 41.6666…, rounded down to ₱41.66.
    final result = computeMonthEnd(
      today: today,
      cash: 1000,
      profile: const UserProfile(id: 'u', email: 'e'),
      bills: const [],
      goals: const [],
      planned: const [],
    );
    expect(result.perDay, 41.66);
  });

  test('without pay set up nothing is counted as coming', () {
    final result = computeMonthEnd(
      today: today,
      cash: 5000,
      profile: const UserProfile(id: 'u', email: 'e'),
      bills: [_bill('Rent', 3000, DateTime(2026, 12, 10))],
      goals: const [],
      planned: [_planned('Salary', 15000, DateTime(2026, 12, 20), expense: false)],
    );
    expect(result.payComing, 0);
    // With no pay, a planned salary is real expected money.
    expect(result.extraIncome, 15000);
    // 5,000 + 15,000 − 3,000 = 17,000.
    expect(result.left, 17000);
  });

  test('bills bigger than the money make it short, with nothing per day', () {
    final result = computeMonthEnd(
      today: today,
      cash: 1000,
      profile: _profile,
      bills: [_bill('Rent', 50000, DateTime(2026, 12, 10))],
      goals: const [],
      planned: const [],
    );
    // 1,000 + 30,000 − 50,000 = −19,000.
    expect(result.left, -19000);
    expect(result.isShort, isTrue);
    expect(result.perDay, 0);
  });

  test('an overdue bill counts, and a goal past its date is due now', () {
    final result = computeMonthEnd(
      today: today,
      cash: 0,
      profile: _profile,
      bills: [_bill('Late', 700, DateTime(2026, 11, 20), status: 'overdue')],
      goals: const [
        SavingsGoal(
          id: 'g',
          name: 'Late goal',
          targetAmount: 1000,
          currentAmount: 400,
          targetDate: '2026-12-01',
        ),
      ],
      planned: const [],
    );
    expect(result.bills, 700);
    // 600 is still needed and the date has passed.
    expect(result.goalSavings, 600);
  });

  test('a goal never takes more than it still needs', () {
    // ₱1,000.01 needed by Dec 30, over two paydays: each asks ₱500.01 (rounded
    // up), and 500.01 × 2 = 1,000.02 is more than the goal needs.
    final result = computeMonthEnd(
      today: today,
      cash: 0,
      profile: _profile,
      bills: const [],
      goals: const [
        SavingsGoal(
          id: 'g',
          name: 'Trip',
          targetAmount: 1000.01,
          currentAmount: 0,
          targetDate: '2026-12-30',
        ),
      ],
      planned: const [],
    );
    expect(result.goalSavings, 1000.01);
  });

  test('planned items on an excluded wallet, or after the month, are left out; '
      'one whose date passed but is not confirmed yet still counts', () {
    final result = computeMonthEnd(
      today: today,
      cash: 0,
      profile: _profile,
      bills: const [],
      goals: const [],
      planned: [
        _planned('On hidden wallet', 800, DateTime(2026, 12, 12), accountId: 'hidden'),
        _planned('Next month', 900, DateTime(2027, 1, 3)),
        // Not confirmed yet, so it is not in the cash: it is still to pay.
        _planned('Yesterday', 600, DateTime(2026, 12, 6)),
        _planned('Counted', 100, DateTime(2026, 12, 8)),
      ],
      excludedAccountIds: {'hidden'},
    );
    expect(result.plannedExpenses, 700);
  });
}
