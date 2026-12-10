import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/core/utils/month_end.dart';

// Reference model: whole centavos only, written from the formulas on paper and
// sharing none of the app's rounding helpers. Random scenarios must match it
// to the centavo: money after bills, the daily budget and month-end.
int ceilDiv(int a, int b) => (a + b - 1) ~/ b;
int c(double pesos) => (pesos * 100).round();

/// The payday after [next] for "15th & 30th", worked out on its own: the 30th
/// (or the last day of a shorter month) after the 15th, else the next 15th.
DateTime followingPayday(DateTime next) {
  final lastOfMonth = DateTime(next.year, next.month + 1, 0).day;
  return next.day == 15
      ? DateTime(next.year, next.month, min(30, lastOfMonth))
      : DateTime(next.year, next.month + 1, 15);
}

void main() {
  test('3000 random scenarios match the integer-centavo reference', () {
    final r = Random(7);
    final problems = <String>[];
    const sched = '15th & 30th';
    for (var i = 0; i < 3000; i++) {
      final today = DateTime(2026, 1, 1).add(Duration(days: r.nextInt(700)));
      final cashC = r.nextInt(30000000) - 2000000; // can be negative
      final payC = 100 + r.nextInt(8000000);
      final nBills = r.nextInt(5);
      final next = computeNextPayday(today, frequency: 'semi-monthly', schedule: sched);
      final lastDay = DateTime(today.year, today.month + 1, 0);
      final bills = [
        for (var b = 0; b < nBills; b++)
          BillItem(
            id: 'b$b',
            name: 'b$b',
            amount: (100 + r.nextInt(2000000)) / 100,
            dueDate: today.add(Duration(days: r.nextInt(70) - 5)),
            status: r.nextInt(6) == 0 ? 'paid' : 'upcoming',
          ),
      ];
      final goals = [
        for (var g = 0; g < r.nextInt(3); g++)
          () {
            final target = 100 + r.nextInt(6000000);
            final saved = r.nextInt(target + 100000);
            return SavingsGoal(
              id: 'g$g',
              name: 'g$g',
              targetAmount: target / 100,
              currentAmount: saved / 100,
              targetDate: _iso(today.add(Duration(days: r.nextInt(300) - 3))),
              savedSinceLastPayday: r.nextInt(3) == 0 ? r.nextInt(50000) / 100 : 0,
            );
          }(),
      ];
      final planned = [
        for (var p = 0; p < r.nextInt(4); p++)
          TransactionEntry(
            id: 'p$p',
            title: 'p$p',
            amount: (100 + r.nextInt(500000)) / 100,
            isExpense: true,
            date: today.add(Duration(days: r.nextInt(45) - 3)),
            categoryName: 'x',
            type: 'expense',
            status: 'planned',
          ),
      ];
      final spentTodayC = r.nextInt(300000);
      final profile = UserProfile(
        id: 'u',
        email: 'e',
        salaryAmount: payC / 100,
        paydayFrequency: 'semi-monthly',
        paydaySchedule: sched,
      );

      // ---- reference: money after bills until payday ----
      final days = max(1, next.difference(DateTime(today.year, today.month, today.day)).inDays);
      var billsC = 0;
      for (final b in bills) {
        final d = DateTime(b.dueDate.year, b.dueDate.month, b.dueDate.day);
        if (b.status != 'paid' && !d.isAfter(next)) billsC += c(b.amount);
      }
      var plannedC = 0;
      for (final p in planned) {
        final d = DateTime(p.date.year, p.date.month, p.date.day);
        if (d.isBefore(next)) plannedC += c(p.amount);
      }
      var savingsC = 0;
      var monthGoalsC = 0;
      final paydaysToMonthEnd = paydaysBetween(today, lastDay, frequency: 'semi-monthly', schedule: sched);
      for (final g in goals) {
        final remC = max(0, c(g.targetAmount) - c(g.currentAmount));
        if (remC == 0) continue;
        final target = DateTime.parse(g.targetDate!);
        final left = paydaysBetween(today, target, frequency: 'semi-monthly', schedule: sched).length;
        final perC = left == 0 ? remC : ceilDiv(remC, left);
        savingsC += max(0, perC - c(g.savedSinceLastPayday));
        if (left == 0) {
          monthGoalsC += remC;
        } else {
          final thisMonth = paydaysToMonthEnd.where((d) => !d.isAfter(target)).length;
          monthGoalsC += min(remC, perC * thisMonth);
        }
      }
      final totalC = cashC - billsC - savingsC - plannedC;
      // With payday 2 days away or less, bills due after it, up to the payday
      // after, are set aside before the money is shared.
      final following = followingPayday(next);
      var heldC = 0;
      if (days <= 2) {
        for (final b in bills) {
          final d = DateTime(b.dueDate.year, b.dueDate.month, b.dueDate.day);
          if (b.status != 'paid' && d.isAfter(next) && !d.isAfter(following)) {
            heldC += c(b.amount);
          }
        }
      }
      final poolC = totalC < 0 ? 0 : max(0, totalC + spentTodayC - heldC);
      final perDayC = poolC ~/ days; // floor

      final calc = calculateSafeToSpend(
        cash: cashC / 100,
        bills: bills,
        goals: goals,
        profile: profile,
        now: today,
        planned: planned,
      );
      final budget = calculateDailyBudget(calc, spentToday: spentTodayC / 100);
      if (c(calc.total) != totalC || c(budget.perDay) != perDayC) {
        problems.add('SAFE i=$i total ${c(calc.total)} vs $totalC | perDay ${c(budget.perDay)} vs $perDayC');
      }
      // The daily budget never promises more than the money.
      if (perDayC * days > poolC) problems.add('OVER i=$i');

      // ---- reference: month end ----
      final payComingC = payC * paydaysToMonthEnd.length;
      var plannedMonthC = 0;
      for (final p in planned) {
        final d = DateTime(p.date.year, p.date.month, p.date.day);
        if (!d.isAfter(lastDay)) plannedMonthC += c(p.amount);
      }
      var billsMonthC = 0;
      for (final b in bills) {
        final d = DateTime(b.dueDate.year, b.dueDate.month, b.dueDate.day);
        if (b.status != 'paid' && !d.isAfter(lastDay)) billsMonthC += c(b.amount);
      }
      final leftC = cashC + payComingC - billsMonthC - monthGoalsC - plannedMonthC;
      final daysLeft = max(1, lastDay.difference(DateTime(today.year, today.month, today.day)).inDays);
      final dayC = leftC <= 0 ? 0 : leftC ~/ daysLeft;
      final me = computeMonthEnd(
        today: today,
        cash: cashC / 100,
        profile: profile,
        bills: bills,
        goals: goals,
        planned: planned,
      );
      if (c(me.left) != leftC || c(me.perDay) != dayC) {
        problems.add('MONTH i=$i left ${c(me.left)} vs $leftC | perDay ${c(me.perDay)} vs $dayC');
      }
    }
    expect(problems.take(10).toList(), isEmpty, reason: '${problems.length} mismatches');
  });
}

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
