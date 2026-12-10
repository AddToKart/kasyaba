import 'dart:math' as math;
import '../providers/api_providers.dart';
import 'currency_formatter.dart';

// Calculations from the revision plan (Dec 5, 2026). Each uses only addition,
// subtraction, multiplication and division, so it can be checked by hand, and
// all of them run on the device.

DateTime _day(DateTime value) => DateTime(value.year, value.month, value.day);

/// Whole calendar days from [from] to [to], exact across daylight-saving
/// changes (a 23-hour day still counts as one day).
int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

int _daysBetween(DateTime from, DateTime to) => daysBetween(from, to);

// ── Paydays ──────────────────────────────────────────────────────────

/// Days between paydays for schedules counted from a date: daily and
/// weekly pay arrive every 7 days, every-2-weeks pay every 14.
int? payPeriodDays(String? frequency) =>
    switch ((frequency ?? '').trim().toLowerCase()) {
      'daily' || 'weekly' => 7,
      'bi-weekly' || 'biweekly' => 14,
      _ => null,
    };

DateTime? _anchorOf(String? schedule) {
  final match = RegExp(
    r'^from (\d{4}-\d{2}-\d{2})$',
  ).firstMatch((schedule ?? '').trim());
  return match == null ? null : DateTime.tryParse(match.group(1)!);
}

/// The next payday strictly after [now].
///
/// Weekly, daily and every-2-weeks pay count from a known payday saved as
/// `from 2026-11-17`. Day-of-month schedules such as `15th & 30th` move a day
/// past month-end to the last day (Feb 28 or 29).
DateTime computeNextPayday(
  DateTime now, {
  String? frequency,
  String? schedule,
}) {
  final today = _day(now);
  final anchor = _anchorOf(schedule);

  final periodDays = payPeriodDays(frequency);
  if (periodDays != null) {
    if (anchor == null) return today.add(Duration(days: periodDays));
    final elapsed = _daysBetween(anchor, today);
    final untilNext = elapsed < 0
        ? -elapsed
        : periodDays - (elapsed % periodDays);
    return DateTime(today.year, today.month, today.day + untilNext);
  }
  // A dated schedule left over after switching to monthly keeps its day.
  if (anchor != null) {
    return _nextOccurrenceForDays(today, <int>[anchor.day]);
  }

  final sched = (schedule ?? '15th & 30th').trim();
  final lowerSched = sched.toLowerCase();

  // "End of month" pays on the 30th, or the last day of a shorter month.
  if (lowerSched.contains('end')) {
    return _nextOccurrenceForDays(today, const <int>[30]);
  }

  final parsedDays =
      RegExp(r'\d{1,2}')
          .allMatches(sched)
          .map((match) => int.tryParse(match.group(0) ?? ''))
          .whereType<int>()
          .where((day) => day >= 1 && day <= 31)
          .toSet()
          .toList()
        ..sort();

  return _nextOccurrenceForDays(
    today,
    parsedDays.isNotEmpty ? parsedDays : const <int>[15, 30],
  );
}

/// Returns the first configured day-of-month occurrence strictly after [today].
DateTime _nextOccurrenceForDays(DateTime today, List<int> days) {
  final sortedDays = List<int>.from(days)..sort();
  for (var monthOffset = 0; monthOffset <= 2; monthOffset++) {
    final monthStart = DateTime(today.year, today.month + monthOffset, 1);
    final lastDayOfMonth = DateTime(
      monthStart.year,
      monthStart.month + 1,
      0,
    ).day;
    for (final day in sortedDays) {
      final candidate = DateTime(
        monthStart.year,
        monthStart.month,
        math.min(day, lastDayOfMonth),
      );
      if (candidate.isAfter(today)) return candidate;
    }
  }
  return DateTime(today.year, today.month + 1, sortedDays.first);
}

bool _isUndated(String? frequency, String? schedule) =>
    payPeriodDays(frequency) != null && _anchorOf(schedule) == null;

/// Every payday after [from], up to and including [to].
List<DateTime> paydaysBetween(
  DateTime from,
  DateTime to, {
  String? frequency,
  String? schedule,
}) {
  final end = _day(to);
  final days = <DateTime>[];
  final period = payPeriodDays(frequency);
  var next = computeNextPayday(from, frequency: frequency, schedule: schedule);
  while (!next.isAfter(end)) {
    days.add(next);
    // Without a known payday, periods are simply counted forward.
    next = _isUndated(frequency, schedule) && period != null
        ? DateTime(next.year, next.month, next.day + period)
        : computeNextPayday(next, frequency: frequency, schedule: schedule);
  }
  return days;
}

/// The paydays in the month of [month].
List<DateTime> paydaysInMonth(
  DateTime month, {
  String? frequency,
  String? schedule,
}) => paydaysBetween(
  DateTime(month.year, month.month, 0),
  DateTime(month.year, month.month + 1, 0),
  frequency: frequency,
  schedule: schedule,
);

/// Pay this month = pay per payout × the paydays in the month.
double payInMonth(
  double payPerPayout,
  DateTime month, {
  String? frequency,
  String? schedule,
}) =>
    payPerPayout *
    paydaysInMonth(month, frequency: frequency, schedule: schedule).length;

/// The latest payday on or before [today], or null when none is known.
DateTime? lastPayday(DateTime today, {String? frequency, String? schedule}) {
  if (_isUndated(frequency, schedule)) return null;
  final day = _day(today);
  final days = paydaysBetween(
    day.subtract(const Duration(days: 62)),
    day,
    frequency: frequency,
    schedule: schedule,
  );
  return days.isEmpty ? null : days.last;
}

/// Paydays in the lowest-paid month: 1 (monthly), 2 (twice a month or every 2
/// weeks) or 4 (weekly or daily).
int lowestPaydaysInMonth(String? frequency) =>
    switch ((frequency ?? '').trim().toLowerCase()) {
      'monthly' => 1,
      'daily' || 'weekly' => 4,
      _ => 2,
    };

// ── Savings goals (formula 5) ────────────────────────────────────────

/// Paydays after [today], up to and including the goal date.
int paydaysLeftForGoal(
  SavingsGoal goal, {
  required DateTime today,
  String? frequency,
  String? schedule,
}) {
  final target = goal.targetDay;
  if (target == null) return 0;
  return paydaysBetween(
    today,
    target,
    frequency: frequency,
    schedule: schedule,
  ).length;
}

/// Save per payday = (Goal − Saved) ÷ Paydays left until the goal date,
/// rounded up to the centavo so the goal is reached; the last payday then
/// asks only for what is left.
///
/// When no payday is left the whole remaining amount is due. A funded goal and
/// a "Save when I can" goal need nothing.
double savePerPayday(
  SavingsGoal goal, {
  required DateTime today,
  String? frequency,
  String? schedule,
}) {
  final remaining = goal.remainingAmount;
  if (remaining <= 0 || goal.targetDay == null || goal.isFlexible) return 0;
  final left = paydaysLeftForGoal(
    goal,
    today: today,
    frequency: frequency,
    schedule: schedule,
  );
  return left == 0 ? ceilCentavo(remaining) : ceilCentavo(remaining / left);
}

/// Whether a goal is set aside on [day]: Active goals, and skipped goals from
/// their next payday. Paused and "Save when I can" goals are never counted.
bool countsInReserve(SavingsGoal goal, DateTime day) {
  if (goal.remainingAmount <= 0 || goal.targetDay == null) return false;
  return switch (goal.status) {
    GoalStatus.active => true,
    GoalStatus.skipThisPayday =>
      goal.skipUntilDay == null || !_day(day).isBefore(goal.skipUntilDay!),
    _ => false,
  };
}

// ── Money after bills until payday (formula 4) ───────────────────────────

/// One goal's part of the savings set aside for this payday.
class GoalReserve {
  final String title;
  final double savePerPayday;
  final double savedSinceLastPayday;
  final int paydaysLeft;
  final DateTime? targetDate;

  const GoalReserve({
    required this.title,
    required this.savePerPayday,
    required this.savedSinceLastPayday,
    required this.paydaysLeft,
    this.targetDate,
  });

  /// max(0, Save per payday − Saved since the last payday).
  double get amount => math.max(0.0, savePerPayday - savedSinceLastPayday);
}

/// Money after bills = Cash − Bills due on or before payday − Savings for this
/// payday − Planned expenses before payday. One total until payday; it is
/// never divided by days.
class SafeToSpendCalculation {
  /// Cash on hand + bank + e-wallets, in the wallets that count.
  final double cash;
  final double billsDue;
  final int billsCount;
  final double savings;
  final List<GoalReserve> goalReserves;

  /// Unfinished goals left out this payday: paused or skipped.
  final int pausedGoals;
  final double plannedExpenses;
  final DateTime nextPayday;
  final int daysUntilPayday;
  final String paydayFrequency;
  final String paydaySchedule;

  /// Unpaid bills due after [nextPayday], up to and including the payday after
  /// it. They are not part of money after bills, but the daily budget holds
  /// them back when payday is only a day or two away.
  final double nextPeriodBills;
  final int nextPeriodBillsCount;

  /// The payday after [nextPayday], when it is known.
  final DateTime? followingPayday;

  const SafeToSpendCalculation({
    required this.cash,
    required this.billsDue,
    required this.billsCount,
    required this.savings,
    this.goalReserves = const [],
    this.pausedGoals = 0,
    required this.plannedExpenses,
    required this.nextPayday,
    required this.daysUntilPayday,
    required this.paydayFrequency,
    required this.paydaySchedule,
    this.nextPeriodBills = 0,
    this.nextPeriodBillsCount = 0,
    this.followingPayday,
  });

  /// What the daily budget sets aside for the next pay period's bills: only
  /// when payday is [kHoldBackWithinDays] days away or less. With a day to go
  /// the whole amount would otherwise look free, and then a bill due the week
  /// after payday takes it back.
  double get heldBackForDaily =>
      daysUntilPayday <= kHoldBackWithinDays ? nextPeriodBills : 0.0;

  /// The raw result, below zero when bills and savings are bigger than cash.
  /// Added up in centavos so it is exactly what the lines on screen add to.
  double get total => roundCentavo(cash - billsDue - savings - plannedExpenses);

  /// What is shown: never below ₱0.
  double get amount => math.max(0.0, total);

  /// How much is missing when [total] is below zero.
  double get shortBy => total < 0 ? -total : 0.0;

  /// Short by at least a centavo, as shown.
  bool get isShort => CurrencyFormatter.toCentavos(total) < 0;
}

SafeToSpendCalculation calculateSafeToSpend({
  required double cash,
  required List<BillItem> bills,
  required List<SavingsGoal> goals,
  UserProfile? profile,
  DateTime? now,
  List<TransactionEntry> planned = const [],
  Set<String> excludedAccountIds = const {},
}) {
  final today = _day(now ?? DateTime.now());
  final freq = profile?.paydayFrequency ?? 'semi-monthly';
  final sched = profile?.paydaySchedule ?? '15th & 30th';
  final nextPayday = computeNextPayday(today, frequency: freq, schedule: sched);

  // Unpaid bills due on or before payday, overdue ones included.
  final dueBills = bills.where((b) {
    final status = b.status.trim().toLowerCase();
    if (status == 'paid' || status == 'cancelled') return false;
    return !_day(b.dueDate).isAfter(nextPayday);
  }).toList();

  final reserves = <GoalReserve>[];
  var pausedGoals = 0;
  for (final goal in goals) {
    if (goal.remainingAmount <= 0) continue;
    if (!countsInReserve(goal, today)) {
      if (goal.status == GoalStatus.paused ||
          goal.status == GoalStatus.skipThisPayday) {
        pausedGoals++;
      }
      continue;
    }
    reserves.add(
      GoalReserve(
        title: goal.name,
        savePerPayday: savePerPayday(
          goal,
          today: today,
          frequency: freq,
          schedule: sched,
        ),
        savedSinceLastPayday: goal.savedSinceLastPayday,
        paydaysLeft: paydaysLeftForGoal(
          goal,
          today: today,
          frequency: freq,
          schedule: sched,
        ),
        targetDate: goal.targetDay,
      ),
    );
  }

  // Bills after payday, up to the payday after it: held back by the daily
  // budget when payday is close.
  final following = computeNextPayday(
    nextPayday,
    frequency: freq,
    schedule: sched,
  );
  final nextPeriod = bills.where((b) {
    final status = b.status.trim().toLowerCase();
    if (status == 'paid' || status == 'cancelled') return false;
    final due = _day(b.dueDate);
    return due.isAfter(nextPayday) && !due.isAfter(following);
  }).toList();

  final plannedExpenses = planned
      .where(
        (entry) =>
            entry.isExpense &&
            entry.status == 'planned' &&
            // On payday itself it is paid from the new paycheck.
            _day(entry.date).isBefore(nextPayday) &&
            !excludedAccountIds.contains(entry.accountId),
      )
      .fold(0.0, (sum, entry) => sum + entry.amount);

  return SafeToSpendCalculation(
    cash: cash,
    billsDue: dueBills.fold(0.0, (sum, b) => sum + b.amount),
    billsCount: dueBills.length,
    savings: reserves.fold(0.0, (sum, r) => sum + r.amount),
    goalReserves: reserves,
    pausedGoals: pausedGoals,
    plannedExpenses: plannedExpenses,
    nextPayday: nextPayday,
    daysUntilPayday: math.max(1, _daysBetween(today, nextPayday)),
    paydayFrequency: freq,
    paydaySchedule: sched,
    nextPeriodBills: nextPeriod.fold(0.0, (sum, b) => sum + b.amount),
    nextPeriodBillsCount: nextPeriod.length,
    followingPayday: following,
  );
}

// ── Daily budget ─────────────────────────────────────────────────────

/// What can be spent today, and how much of it is gone.
class DailyBudget {
  /// The most to spend each day until payday, rounded down to the centavo.
  final double perDay;
  final double spentToday;
  final int days;

  /// Set aside for the next pay period's bills before sharing the rest.
  final double heldBack;

  const DailyBudget({
    required this.perDay,
    required this.spentToday,
    required this.days,
    this.heldBack = 0,
  });

  double get left => math.max(0.0, perDay - spentToday);
  double get over => math.max(0.0, spentToday - perDay);

  /// How much of today's budget is used, from 0 to 1.
  double get usedShare {
    if (perDay <= 0) return spentToday > 0 ? 1.0 : 0.0;
    return (spentToday / perDay).clamp(0.0, 1.0);
  }
}

/// How close payday has to be, in days, for the daily budget to hold back the
/// next pay period's bills.
const int kHoldBackWithinDays = 2;

/// (Money after bills + Spent today − Bills held back) ÷ Days until payday,
/// payday included. Bills are held back only when payday is two days away or
/// less: the unpaid bills due after payday, up to the payday after it.
///
/// Today's spending is already out of the cash, so it is added back before
/// dividing. Otherwise the daily budget would shrink every time something is
/// bought and "left today" would count that spending twice.
DailyBudget calculateDailyBudget(
  SafeToSpendCalculation calc, {
  double spentToday = 0,
}) {
  final days = math.max(1, calc.daysUntilPayday);
  final held = calc.isShort ? 0.0 : calc.heldBackForDaily;
  final pool = calc.isShort
      ? 0.0
      : math.max(0.0, roundCentavo(calc.amount + spentToday - held));
  return DailyBudget(
    perDay: floorCentavo(pool / days),
    spentToday: spentToday,
    days: days,
    heldBack: held,
  );
}

/// What was spent on [day]. Bill payments are left out because they are
/// already taken off money after bills as bills; transfers and income never count.
double spentOnDay(
  Iterable<TransactionEntry> entries,
  DateTime day, {
  Set<String> excludedAccountIds = const {},
}) {
  final target = _day(day);
  var total = 0.0;
  for (final entry in entries) {
    if (!entry.isExpense || entry.type != 'expense' || entry.isBill) continue;
    if (entry.status != 'posted' && entry.status != 'pending_sync') continue;
    if (entry.accountId != null &&
        excludedAccountIds.contains(entry.accountId)) {
      continue;
    }
    if (_day(entry.date) == target) total += entry.amount;
  }
  return total;
}

// ── Purchases (formula 7) ────────────────────────────────────────────

/// Pay in full or in monthly installments, as a flat add-on estimate. The
/// lender's disclosed effective rate is the real cost.
class InstallmentComparison {
  final double purchaseAmount;
  final int tenureMonths;
  final double monthlyInterestRatePercent;
  final double monthlyInterestAmount;
  final double totalInterest;
  final double totalCost;
  final double monthlyInstallment;

  const InstallmentComparison({
    required this.purchaseAmount,
    required this.tenureMonths,
    required this.monthlyInterestRatePercent,
    required this.monthlyInterestAmount,
    required this.totalInterest,
    required this.totalCost,
    required this.monthlyInstallment,
  });
}

/// Monthly payment = (Price + Price × Monthly rate × Months) ÷ Months, in
/// centavos: the interest is rounded to the centavo and the monthly payment
/// rounded up, so the payments cover the total.
InstallmentComparison calculateInstallmentComparison({
  required double purchaseAmount,
  required int tenureMonths,
  required double monthlyInterestRatePercent,
}) {
  final monthlyInterest = purchaseAmount * (monthlyInterestRatePercent / 100.0);
  final totalInterest = roundCentavo(monthlyInterest * tenureMonths);
  final totalCost = purchaseAmount + totalInterest;
  return InstallmentComparison(
    purchaseAmount: purchaseAmount,
    tenureMonths: tenureMonths,
    monthlyInterestRatePercent: monthlyInterestRatePercent,
    monthlyInterestAmount: monthlyInterest,
    totalInterest: totalInterest,
    totalCost: totalCost,
    monthlyInstallment: ceilCentavo(
      tenureMonths > 0 ? totalCost / tenureMonths : totalCost,
    ),
  );
}

/// Free money each month = Pay in the lowest-paid month − Monthly bills −
/// Monthly goal savings. A monthly installment is compared with it the same
/// way a price is compared with money after bills: up to half is Kasya, up to all
/// of it is Medyo kasya, more is Hindi kasya.
class MonthlyRoom {
  final double payPerPayout;
  final int lowestPaydays;
  final double monthlyBills;
  final double goalSavingsPerPayday;

  const MonthlyRoom({
    required this.payPerPayout,
    required this.lowestPaydays,
    required this.monthlyBills,
    required this.goalSavingsPerPayday,
  });

  double get lowestMonthPay => payPerPayout * lowestPaydays;

  double get goalSavings => goalSavingsPerPayday * lowestPaydays;

  double get room => roundCentavo(lowestMonthPay - monthlyBills - goalSavings);
}

/// Bills due in the month of [month], paid or not; cancelled ones are left out.
double monthlyBillsIn(List<BillItem> bills, DateTime month) => bills
    .where(
      (b) =>
          b.status.trim().toLowerCase() != 'cancelled' &&
          b.dueDate.year == month.year &&
          b.dueDate.month == month.month,
    )
    .fold(0.0, (sum, b) => sum + b.amount);

/// Liquid balance that should count toward money after bills.
///
/// When per-account balances are available and at least one account is
/// excluded, this sums the balances of the non-excluded accounts. Otherwise it
/// falls back to [dashboardTotalBalance]. The result is returned as-is and may
/// be negative.
double adjustedLiquidBalance({
  required double dashboardTotalBalance,
  required Map<String, double>? accountBalances,
  required Set<String> excludedAccountIds,
}) {
  if (accountBalances == null ||
      accountBalances.isEmpty ||
      excludedAccountIds.isEmpty) {
    return dashboardTotalBalance;
  }

  var total = 0.0;
  for (final entry in accountBalances.entries) {
    if (!excludedAccountIds.contains(entry.key)) {
      total += entry.value;
    }
  }
  return total;
}
