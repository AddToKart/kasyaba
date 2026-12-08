import 'package:intl/intl.dart';

import '../../core/utils/currency_formatter.dart';
import '../../core/utils/deterministic_math.dart';
import '../../core/utils/kasya_verdict.dart';
import '../../core/utils/month_end.dart';
import '../../core/utils/next_payday_estimate.dart';
import 'formula_help.dart';

/// The formulas worked out with the user's own numbers.
///
/// Every builder reads the same objects the screens show, and writes each step
/// in the same order as the formula, so the sum on the sheet is exactly the
/// figure on the screen.
abstract final class FormulaExamples {
  static String _m(num value) => CurrencyFormatter.format(value);

  /// A step that is taken away: "− ₱5,000.00 bills".
  static String _less(num value, String what) => '− ${_m(value)} $what';

  /// A percent without trailing zeros: 156.25, 50, 12.5.
  static String _pct(double value) {
    final text = value.toStringAsFixed(2);
    return text
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  /// [part] as a percent of [whole], worked out in whole centavos.
  static String _share(double part, double whole) => _pct(
    CurrencyFormatter.toCentavos(part) *
        100 /
        CurrencyFormatter.toCentavos(whole),
  );

  static String _days(int n) => '$n ${n == 1 ? 'day' : 'days'}';

  static FormulaHelp moneyAfterBills(SafeToSpendCalculation c) {
    final payday = DateFormat('MMM d').format(c.nextPayday);
    return Formulas.safeToSpend.withExample([
      '${_m(c.cash)} cash in your wallets',
      _less(c.billsDue, 'bills due by $payday'),
      _less(c.savings, 'savings for your goals'),
      _less(c.plannedExpenses, 'planned expenses before $payday'),
      c.isShort
          ? '= −${_m(-c.total)}, shown as ₱0.00. You are short by ${_m(c.shortBy)}.'
          : '= ${_m(c.amount)}',
    ]);
  }

  static FormulaHelp dailyBudget(SafeToSpendCalculation c, DailyBudget b) {
    final pool = c.isShort ? 0.0 : c.amount + b.spentToday;
    return Formulas.dailyLimit.withExample([
      '${_m(c.amount)} money after bills',
      if (b.spentToday > 0) ...[
        '+ ${_m(b.spentToday)} spent today, put back so today\'s spending '
            'does not shrink the budget',
        '= ${_m(pool)}',
      ],
      '÷ ${_days(b.days)} until your next pay',
      '= ${_m(b.perDay)} a day, rounded down to the centavo',
    ]);
  }

  static FormulaHelp leftToday(DailyBudget b) =>
      Formulas.leftToday.withExample([
        '${_m(b.perDay)} daily budget',
        _less(b.spentToday, 'spent today'),
        b.spentToday > b.perDay
            ? '= ${_m(b.over)} over today\'s budget'
            : '= ${_m(b.left)} left today',
      ]);

  static FormulaHelp totalBalance(double cash) =>
      Formulas.totalBalance.withExample([
        '${_m(cash)} across the wallets that count',
      ]);

  static FormulaHelp kasyaVerdict(KasyaCheck check, {String? subject}) {
    final what = subject ?? 'the cost';
    final available = check.safeCash > 0 ? check.safeCash : 0.0;
    if (available <= 0) {
      return Formulas.kasyaVerdict.withExample([
        '${_m(check.costToday)} $what',
        'Nothing is left after bills, so nothing can be spent.',
        '= Hindi kasya',
      ]);
    }
    final exact = _share(check.costToday, available);
    final shown = check.percentUsed;
    final label = switch (check.verdict) {
      KasyaVerdict.kasya => 'Kasya (50% or less)',
      KasyaVerdict.medyoKasya => 'Medyo kasya (over 50%, up to 100%)',
      KasyaVerdict.hindiKasya => 'Hindi kasya (over 100%)',
    };
    return Formulas.kasyaVerdict.withExample([
      '${_m(check.costToday)} $what',
      '÷ ${_m(available)} money after bills',
      '× 100 = $exact%',
      if (shown != null && exact != '$shown')
        'Shown as $shown%, so the number matches the answer.',
      '= $label',
    ]);
  }

  static FormulaHelp leftAfterBuying(KasyaCheck check) {
    final available = check.safeCash > 0 ? check.safeCash : 0.0;
    return Formulas.leftAfterBuying.withExample([
      '${_m(available)} money after bills',
      _less(check.costToday, 'paid now'),
      check.shortBy > 0
          ? '= −${_m(check.shortBy)}, so you are short by ${_m(check.shortBy)}'
          : '= ${_m(check.safeCashLeft)}',
    ]);
  }

  static FormulaHelp installmentMonthly(InstallmentComparison plan) =>
      Formulas.installmentMonthly.withExample([
        '${_m(plan.purchaseAmount)} price',
        '+ ${_m(plan.totalInterest)} total interest',
        '= ${_m(plan.totalCost)}',
        '÷ ${plan.tenureMonths} months',
        '= ${_m(plan.monthlyInstallment)} a month, rounded up to the centavo',
      ]);

  static FormulaHelp totalInterest(InstallmentComparison plan) =>
      Formulas.totalInterest.withExample([
        '${_m(plan.purchaseAmount)} price',
        '× ${_pct(plan.monthlyInterestRatePercent)}% interest a month '
            '= ${_m(plan.monthlyInterestAmount)} a month',
        '× ${plan.tenureMonths} months',
        '= ${_m(plan.totalInterest)}',
      ]);

  static FormulaHelp freeMoney(MonthlyRoom room, {double? monthlyInstallment}) {
    final pays = room.lowestPaydays;
    return Formulas.freeMoneyEachMonth.withExample([
      '$pays ${pays == 1 ? 'pay' : 'pays'} × ${_m(room.payPerPayout)} '
          '= ${_m(room.lowestMonthPay)} in your lowest-paid month',
      _less(room.monthlyBills, 'bills each month'),
      _less(room.goalSavings, 'savings for your goals'),
      '= ${_m(room.room)} free each month',
      if (monthlyInstallment != null && room.room > 0)
        'Monthly payment ${_m(monthlyInstallment)} ÷ ${_m(room.room)} × 100 '
            '= ${_share(monthlyInstallment, room.room)}%',
    ]);
  }

  static FormulaHelp estimatedAfterBills(NextPaydayEstimate e) {
    final payday = DateFormat('MMM d').format(e.payday);
    return Formulas.estimatedAfterBills.withExample([
      '${_m(e.paycheck)} expected pay on $payday',
      _less(e.bills, 'bills after it'),
      if (e.plannedExpenses > 0) _less(e.plannedExpenses, 'planned expenses'),
      _less(e.goalSavings, 'goal savings'),
      if (e.shortfall > 0) _less(e.shortfall, 'short before your next pay'),
      '= ${_m(e.safeCash)}',
    ]);
  }

  static FormulaHelp byMonthEnd(MonthEnd m) =>
      Formulas.byMonthEnd.withExample([
        '${_m(m.moneyNow)} your money now',
        '+ ${_m(m.payComing)} pay still coming '
            '(${m.paydaysLeft} ${m.paydaysLeft == 1 ? 'pay' : 'pays'})',
        '+ ${_m(m.extraIncome)} extra money you planned',
        _less(m.bills, 'bills still to pay'),
        _less(m.goalSavings, 'savings for your goals'),
        _less(m.plannedExpenses, 'planned expenses'),
        m.isShort ? '= −${_m(-m.left)}' : '= ${_m(m.left)}',
      ]);

  static FormulaHelp monthEndPerDay(MonthEnd m) =>
      Formulas.monthEndPerDay.withExample([
        '${_m(m.left < 0 ? 0 : m.left)} by the end of the month',
        '÷ ${_days(m.daysLeft)} left',
        '= ${_m(m.perDay)} a day, rounded down to the centavo',
      ]);

  static FormulaHelp goalRemaining(double target, double saved) =>
      Formulas.goalRemaining.withExample([
        '${_m(target)} goal',
        _less(saved, 'saved so far'),
        '= ${_m((target - saved) < 0 ? 0 : target - saved)}',
      ]);

  static FormulaHelp goalPerPayday({
    required double remaining,
    required int paysLeft,
    required double perPayday,
  }) => Formulas.goalPerPayday.withExample([
    '${_m(remaining)} still needed',
    paysLeft > 0
        ? '÷ $paysLeft ${paysLeft == 1 ? 'pay' : 'pays'} left'
        : 'No pay is left before the target date, so all of it is due now.',
    '= ${_m(perPayday)} each pay, rounded up to the centavo',
  ]);

  static FormulaHelp paysLeft(int paysLeft, DateTime? target) =>
      Formulas.paysLeft.withExample([
        if (target != null)
          'From today until ${DateFormat('MMM d, yyyy').format(target)}',
        '= $paysLeft ${paysLeft == 1 ? 'payday' : 'paydays'}',
      ]);

  static FormulaHelp totalSaved(List<double> saved, double total) =>
      Formulas.totalSaved.withExample([
        for (var i = 0; i < saved.length; i++)
          '${i == 0 ? '' : '+ '}${_m(saved[i])} in goal ${i + 1}',
        '= ${_m(total)}',
      ]);

  static FormulaHelp netThisMonth(double income, double spent) =>
      Formulas.netThisMonth.withExample([
        '${_m(income)} income',
        _less(spent, 'spent'),
        income >= spent
            ? '= ${_m(income - spent)} more came in than went out'
            : '= −${_m(spent - income)} more went out than came in',
      ]);

  static FormulaHelp incomeThisMonth(double income, int entries) =>
      Formulas.incomeThisMonth.withExample([
        '$entries ${entries == 1 ? 'entry' : 'entries'} this month',
        '= ${_m(income)}',
      ]);

  static FormulaHelp spentThisMonthTotal(double spent, int entries) =>
      Formulas.spentThisMonthTotal.withExample([
        '$entries ${entries == 1 ? 'expense' : 'expenses'} this month',
        '= ${_m(spent)}',
      ]);

  static FormulaHelp budgetLeft(double budget, double spent) =>
      Formulas.budgetLeft.withExample([
        '${_m(budget)} budget',
        _less(spent, 'spent so far'),
        budget >= spent
            ? '= ${_m(budget - spent)} left'
            : '= ${_m(spent - budget)} over',
      ]);

  static FormulaHelp budgetSpent(
    double spent,
    double budget, {
    int? shownPercent,
  }) {
    final pct = budget > 0 ? _share(spent, budget) : null;
    return Formulas.budgetSpent.withExample([
      '${_m(spent)} spent ÷ ${_m(budget)} budget × 100',
      if (pct != null) '= $pct% used',
      if (pct != null && shownPercent != null && '$shownPercent' != pct)
        'Shown as $shownPercent%, rounded down so it is never 100% before '
            'the budget is used up.',
    ]);
  }

  static FormulaHelp categoryShare({
    required String category,
    required double spent,
    required double total,
  }) => Formulas.categoryShare.withExample([
    '${_m(spent)} on $category ÷ ${_m(total)} spent in all × 100',
    if (total > 0) '= ${_share(spent, total)}%',
  ]);

  static FormulaHelp spentByCategory(
    List<MapEntry<String, double>> parts,
    double total,
  ) => Formulas.spentThisMonth.withExample([
    for (var i = 0; i < parts.length; i++)
      '${i == 0 ? '' : '+ '}${_m(parts[i].value)} ${parts[i].key}',
    '= ${_m(total)} spent so far this month',
  ]);

  /// Sample sums for the "How we calculate" page, which has no one's numbers:
  /// a ₱50,000 phone, ₱40,000 cash and so on. Keyed by the formula's title.
  static Map<String, List<String>> samples() {
    final calc = SafeToSpendCalculation(
      cash: 40000,
      billsDue: 5000,
      billsCount: 2,
      savings: 2000,
      plannedExpenses: 1000,
      nextPayday: DateTime(2026, 12, 15),
      daysUntilPayday: 14,
      paydayFrequency: 'monthly',
      paydaySchedule: '15',
    );
    const phone = KasyaCheck(costToday: 50000, safeCash: 32000);
    final plan = calculateInstallmentComparison(
      purchaseAmount: 50000,
      tenureMonths: 12,
      monthlyInterestRatePercent: 1.5,
    );
    const room = MonthlyRoom(
      payPerPayout: 15000,
      lowestPaydays: 2,
      monthlyBills: 8000,
      goalSavingsPerPayday: 500,
    );
    final monthEnd = MonthEnd(
      lastDay: DateTime(2026, 12, 31),
      moneyNow: 10000,
      paydaysLeft: 1,
      payComing: 15000,
      extraIncome: 0,
      bills: 6000,
      goalSavings: 1000,
      plannedExpenses: 500,
      daysLeft: 20,
    );
    final helps = <FormulaHelp>[
      moneyAfterBills(calc),
      dailyBudget(calc, calculateDailyBudget(calc)),
      leftToday(calculateDailyBudget(calc, spentToday: 500)),
      kasyaVerdict(phone, subject: 'phone'),
      leftAfterBuying(phone),
      installmentMonthly(plan),
      totalInterest(plan),
      freeMoney(room, monthlyInstallment: plan.monthlyInstallment),
      byMonthEnd(monthEnd),
      monthEndPerDay(monthEnd),
      goalRemaining(30000, 500),
      goalPerPayday(remaining: 29500, paysLeft: 6, perPayday: 4916.67),
      netThisMonth(25000, 18000),
      budgetLeft(6000, 4500),
    ];
    return {for (final h in helps) h.title: h.example};
  }
}
