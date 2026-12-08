import 'dart:math' as math;

import '../providers/api_providers.dart';
import 'currency_formatter.dart';
import 'deterministic_math.dart';
import 'money_coming.dart';

/// Money left at the end of this month, worked out with plain adding and
/// taking away. Every line is a number the person can see in the app:
///
///   Left = Money now + Pay coming + Extra income
///          − Bills − Goal savings − Planned expenses
///
/// There is no guess about everyday spending. What is left is the money for
/// everyday spending, and dividing it by the days left gives a daily amount.
class MonthEnd {
  final DateTime lastDay;
  final double moneyNow;
  final int paydaysLeft;
  final double payComing;
  final double extraIncome;
  final double bills;
  final double goalSavings;
  final double plannedExpenses;
  final int daysLeft;

  const MonthEnd({
    required this.lastDay,
    required this.moneyNow,
    required this.paydaysLeft,
    required this.payComing,
    required this.extraIncome,
    required this.bills,
    required this.goalSavings,
    required this.plannedExpenses,
    required this.daysLeft,
  });

  /// Pay and extra income still to come this month.
  double get coming => payComing + extraIncome;

  /// Bills, goal savings and planned expenses still to pay this month.
  double get going => bills + goalSavings + plannedExpenses;

  /// Money left at the end of the month, below zero when short. Added up in
  /// centavos so what is shown is exactly the sum of the lines.
  double get left => roundCentavo(moneyNow + coming - going);

  bool get isShort => left < 0;

  /// What can be spent each day on everyday things: Left ÷ Days left, rounded
  /// down to the centavo. Zero when nothing is left.
  double get perDay => left <= 0 ? 0 : floorCentavo(left / daysLeft);
}

/// The money left by the last day of the month of [today].
///
/// * Money now is [cash]: what money after bills starts from.
/// * Pay coming is the pay for each payday after today up to the last day.
/// * Extra income is planned income that is not the regular pay.
/// * Bills are unpaid ones due by the last day, overdue ones included.
/// * Goal savings are save per payday × paydays left this month, never more
///   than what the goal still needs; a goal past its date is due now.
/// * Planned expenses are those planned up to the last day, including ones
///   whose date has passed but are not confirmed yet.
MonthEnd computeMonthEnd({
  required DateTime today,
  required double cash,
  required UserProfile? profile,
  required List<BillItem> bills,
  required List<SavingsGoal> goals,
  required List<TransactionEntry> planned,
  Set<String> excludedAccountIds = const {},
}) {
  DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
  final now = day(today);
  final lastDay = DateTime(now.year, now.month + 1, 0);
  final pay = profile?.salaryAmount ?? 0;
  final hasPay = pay > 0;
  final frequency = profile?.paydayFrequency ?? 'semi-monthly';
  final schedule = profile?.paydaySchedule ?? '15th & 30th';

  final paydays = hasPay
      ? paydaysBetween(now, lastDay, frequency: frequency, schedule: schedule)
      : const <DateTime>[];

  var extra = 0.0;
  var plannedOut = 0.0;
  for (final entry in planned) {
    if (entry.status != 'planned' || entry.amount <= 0) continue;
    // A planned entry whose date has passed is not confirmed yet, so it is not
    // in the cash and still counts, the same as in money after bills.
    final date = day(entry.date);
    if (date.isAfter(lastDay)) continue;
    if (excludedAccountIds.contains(entry.accountId)) continue;
    if (entry.isExpense) {
      plannedOut += entry.amount;
    } else if (entry.type == 'income') {
      // With pay set up, a planned "salary" is the pay already counted.
      if (hasPay && kPaySourcePattern.hasMatch(entry.title)) continue;
      extra += entry.amount;
    }
  }

  var billTotal = 0.0;
  for (final bill in bills) {
    final status = bill.status.trim().toLowerCase();
    if (status == 'paid' || status == 'cancelled') continue;
    if (!day(bill.dueDate).isAfter(lastDay)) billTotal += bill.amount;
  }

  var goalTotal = 0.0;
  for (final goal in goals) {
    if (!countsInReserve(goal, now)) continue;
    final target = goal.targetDay!;
    final remaining = goal.remainingAmount;
    final left = paydaysLeftForGoal(
      goal,
      today: now,
      frequency: frequency,
      schedule: schedule,
    );
    if (left == 0) {
      // The goal date has passed: what is left is due now.
      goalTotal += remaining;
      continue;
    }
    final thisMonth = paydays.where((d) => !d.isAfter(target)).length;
    final perPayday = savePerPayday(
      goal,
      today: now,
      frequency: frequency,
      schedule: schedule,
    );
    goalTotal += math.min(remaining, perPayday * thisMonth);
  }

  return MonthEnd(
    lastDay: lastDay,
    moneyNow: cash,
    paydaysLeft: paydays.length,
    payComing: pay * paydays.length,
    extraIncome: extra,
    bills: billTotal,
    goalSavings: goalTotal,
    plannedExpenses: plannedOut,
    daysLeft: math.max(1, daysBetween(now, lastDay)),
  );
}
