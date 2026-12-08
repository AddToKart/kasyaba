import 'dart:math' as math;

import '../providers/api_providers.dart';
import 'deterministic_math.dart';

/// Estimated money after bills from the next paycheck, for a purchase made on payday.
///
/// The rule is deliberately cautious: money left over from before payday is
/// never counted, but a shortfall is carried forward. It covers everything due
/// after that payday up to the following one.
class NextPaydayEstimate {
  final DateTime payday;
  final DateTime followingPayday;
  final double paycheck;
  final double bills;
  final double plannedExpenses;
  final double goalSavings;

  /// How far today's money falls short of what is due before payday.
  final double shortfall;

  /// Bills are only generated about two months ahead, so a very long period
  /// may be missing some near its end.
  final bool billsMayBeIncomplete;

  const NextPaydayEstimate({
    required this.payday,
    required this.followingPayday,
    required this.paycheck,
    required this.bills,
    required this.plannedExpenses,
    required this.goalSavings,
    required this.shortfall,
    required this.billsMayBeIncomplete,
  });

  double get safeCash =>
      paycheck - bills - plannedExpenses - goalSavings - shortfall;

  int get days => math.max(
    1,
    DateTime.utc(
      followingPayday.year,
      followingPayday.month,
      followingPayday.day,
    ).difference(DateTime.utc(payday.year, payday.month, payday.day)).inDays,
  );
}

/// Null when no pay is set up, because there is nothing to estimate from.
NextPaydayEstimate? estimateNextPayday({
  required SafeToSpendCalculation current,
  List<SavingsGoal> goals = const [],
  required UserProfile? profile,
  required List<BillItem> bills,
  List<TransactionEntry> planned = const [],
  Set<String> excludedAccountIds = const {},
  DateTime? now,
}) {
  // Pay is saved per payout, exactly as entered.
  final paycheck = profile?.salaryAmount ?? 0;
  if (paycheck <= 0) return null;

  DateTime day(DateTime value) => DateTime(value.year, value.month, value.day);
  final today = day(now ?? DateTime.now());
  final payday = day(current.nextPayday);
  final following = day(
    computeNextPayday(
      payday,
      frequency: current.paydayFrequency,
      schedule: current.paydaySchedule,
    ),
  );

  // Bills due on payday itself are already reserved from today's money.
  final billTotal = bills
      .where((bill) {
        final status = bill.status.trim().toLowerCase();
        if (status == 'paid' || status == 'cancelled') return false;
        final due = day(bill.dueDate);
        return due.isAfter(payday) && !due.isAfter(following);
      })
      .fold(0.0, (sum, bill) => sum + bill.amount);

  // A planned expense on payday is paid from that paycheck. Planned income is
  // ignored: the paycheck already comes from the pay settings.
  final plannedTotal = planned
      .where((entry) {
        final date = day(entry.date);
        return entry.isExpense &&
            entry.status == 'planned' &&
            !excludedAccountIds.contains(entry.accountId) &&
            !date.isBefore(payday) &&
            date.isBefore(following);
      })
      .fold(0.0, (sum, entry) => sum + entry.amount);

  // That payday's own contribution for each goal counted on it.
  final goalTotal = goals
      .where((goal) => countsInReserve(goal, payday))
      .fold(
        0.0,
        (sum, goal) =>
            sum +
            savePerPayday(
              goal,
              today: today,
              frequency: current.paydayFrequency,
              schedule: current.paydaySchedule,
            ),
      );

  return NextPaydayEstimate(
    payday: payday,
    followingPayday: following,
    paycheck: paycheck,
    bills: billTotal,
    plannedExpenses: plannedTotal,
    goalSavings: goalTotal,
    shortfall: current.shortBy,
    billsMayBeIncomplete: following.isAfter(
      DateTime(today.year, today.month + 2, today.day),
    ),
  );
}
