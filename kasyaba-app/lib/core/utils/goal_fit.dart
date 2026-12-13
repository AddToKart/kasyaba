// Whether the goals with a date can all be paid for in time, out of Savings.

import '../providers/api_providers.dart' show GoalStatus, SavingsGoal;
import 'savings_check.dart';

/// Whether [goal] is being saved for and has a date to meet.
bool goalNeedsMoney(SavingsGoal goal) =>
    (goal.status == GoalStatus.active ||
        goal.status == GoalStatus.skipThisPayday) &&
    goal.targetDay != null &&
    goal.remainingAmount > 0;

/// Money put toward goals still being saved for. It stays in Savings (a goal
/// only labels it), so it is not free for anything else. A bought goal's money
/// was spent from Savings, and a cancelled goal's money is free again.
double goalMoneyHeld(Iterable<SavingsGoal> goals) =>
    goals
        .where(
          (g) =>
              g.status != GoalStatus.completed &&
              g.status != GoalStatus.cancelled,
        )
        .fold<int>(0, (sum, g) => sum + _centavos(g.currentAmount)) /
    100;

/// The first date by which Savings cannot cover the goals due.
class GoalShortfall {
  const GoalShortfall({
    required this.date,
    required this.goals,
    required this.outlook,
    required this.needed,
  });

  final DateTime date;

  /// Every goal due by [date].
  final List<SavingsGoal> goals;

  /// Savings on [date].
  final SavingsOutlook outlook;

  /// Still needed by [goals] together.
  final double needed;
}

/// Goals that all fit, but not by saving each one's amount at the same time.
class GoalOrder {
  const GoalOrder({
    required this.goals,
    required this.eachPay,
    required this.monthly,
  });

  /// Soonest first.
  final List<SavingsGoal> goals;

  /// "Save each pay" of each, in the same order.
  final List<double> eachPay;

  /// What goes to Savings each pay.
  final double monthly;
}

class GoalFit {
  const GoalFit({this.shortfall, this.order});

  final GoalShortfall? shortfall;
  final GoalOrder? order;

  bool get fits => shortfall == null;
}

int _centavos(double pesos) => (pesos * 100).round();

/// Checks the goals soonest first: everything due by a date has to be in
/// Savings by that date.
GoalFit checkGoalFit({
  required List<SavingsGoal> goals,
  required DateTime today,
  required int payday,
  required SavingsOutlook Function(DateTime date) outlookOn,
}) {
  final due = goals.where(goalNeedsMoney).toList()
    ..sort((a, b) => a.targetDay!.compareTo(b.targetDay!));
  if (due.isEmpty) return const GoalFit();

  var needed = 0;
  for (var i = 0; i < due.length; i++) {
    final date = due[i].targetDay!;
    needed += _centavos(due[i].remainingAmount);
    // Goals sharing a date are judged together. A date already gone has
    // nothing left to plan; its money is still needed by the later ones.
    if (i + 1 < due.length && due[i + 1].targetDay == date) continue;
    if (date.isBefore(today)) continue;
    final outlook = outlookOn(date);
    if (needed > _centavos(outlook.available)) {
      return GoalFit(
        shortfall: GoalShortfall(
          date: date,
          goals: due.sublist(0, i + 1),
          outlook: outlook,
          needed: needed / 100,
        ),
      );
    }
  }
  if (due.length < 2) return const GoalFit();

  final pays = [
    for (final goal in due) paydaysThrough(today, goal.targetDay!, payday),
  ];
  // "Save each pay", rounded up to the centavo as the goal screen shows it.
  final each = [
    for (var i = 0; i < due.length; i++)
      pays[i] == 0
          ? _centavos(due[i].remainingAmount)
          : (_centavos(due[i].remainingAmount) + pays[i] - 1) ~/ pays[i],
  ];
  final dates = [
    paydayAfter(today, payday, 1),
    for (final goal in due)
      if (!goal.targetDay!.isBefore(today)) goal.targetDay!,
  ];
  for (final date in dates) {
    final count = paydaysThrough(today, date, payday);
    var asked = 0;
    for (var i = 0; i < due.length; i++) {
      asked += pays[i] == 0
          ? each[i]
          : each[i] * (count < pays[i] ? count : pays[i]);
    }
    // A centavo a goal a pay is rounding, not a shortfall.
    if (asked > _centavos(outlookOn(date).available) + count * due.length) {
      return GoalFit(
        order: GoalOrder(
          goals: due,
          eachPay: [for (final e in each) e / 100],
          monthly: outlookOn(date).monthly,
        ),
      );
    }
  }
  return const GoalFit();
}
