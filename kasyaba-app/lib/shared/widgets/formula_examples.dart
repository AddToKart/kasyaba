import 'package:intl/intl.dart';

import '../../core/utils/currency_formatter.dart';
import '../../core/utils/deterministic_math.dart';
import '../../core/utils/kasya_verdict.dart';
import '../../core/utils/percent.dart';
import '../../core/utils/savings_check.dart';
import '../../core/utils/split_math.dart'
    show kNeeds, percentText, shareOf, totalPercent;
import 'formula_help.dart';

/// The formulas worked out with the user's own numbers.
///
/// Every builder reads the same objects the screens show, and writes each step
/// in the same order as the formula, so the sum on the sheet is exactly the
/// figure on the screen.
abstract final class FormulaExamples {
  static String _m(num value) => CurrencyFormatter.format(value);

  /// [part] as a percent of [whole], worked out in whole centavos.
  static String _share(double part, double whole) {
    final text =
        (CurrencyFormatter.toCentavos(part) *
                100 /
                CurrencyFormatter.toCentavos(whole))
            .toStringAsFixed(2);
    return text
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  /// [from] is the part the purchase would come out of.
  static FormulaHelp kasyaVerdict(KasyaCheck check, {String from = 'Savings'}) {
    final available = check.safeCash > 0 ? check.safeCash : 0.0;
    if (available <= 0) {
      return Formulas.kasyaVerdict.withExample([
        'Nothing in $from',
        '= Hindi kasya',
      ]);
    }
    // The shown percent is never rounded across a limit.
    final percent = check.percentUsed ?? _share(check.costToday, available);
    final label = switch (check.verdict) {
      KasyaVerdict.kasya => 'Kasya',
      KasyaVerdict.medyoKasya => 'Medyo kasya',
      KasyaVerdict.hindiKasya => 'Hindi kasya',
    };
    return Formulas.kasyaVerdict.withExample([
      '${_m(check.costToday)} \u00f7 ${_m(available)} in $from',
      '= $percent% \u2192 $label',
    ]);
  }

  static FormulaHelp leftAfterBuying(
    KasyaCheck check, {
    String from = 'Savings',
  }) {
    final available = check.safeCash > 0 ? check.safeCash : 0.0;
    return Formulas.leftAfterBuying.withExample([
      '${_m(available)} in $from \u2212 ${_m(check.costToday)}',
      check.shortBy > 0
          ? '= short by ${_m(check.shortBy)}'
          : '= ${_m(check.safeCashLeft)}',
    ]);
  }

  /// Each part of one month's pay.
  static FormulaHelp splitShare(
    double pay,
    List<({String name, double percent, double amount})> parts,
  ) => Formulas.splitShare.withExample([
    for (final part in parts)
      '${part.name}: ${_m(pay)} \u00d7 ${_p(part.percent)}% = ${_m(part.amount)}',
  ]);

  /// A pay that is not the planned amount: bills first, the rest shared.
  static FormulaHelp splitOtherPay({
    required double pay,
    required double plannedPay,
    required List<({String name, String kind, double percent, double amount})>
    parts,
  }) {
    final needs = parts.where((p) => p.kind == kNeeds).firstOrNull;
    if (needs == null) return Formulas.splitOtherPay;
    final planned = shareOf(plannedPay, needs.percent);
    final rest =
        (CurrencyFormatter.toCentavos(pay) -
            CurrencyFormatter.toCentavos(needs.amount)) /
        100;
    final others = [
      for (final p in parts)
        if (p.kind != kNeeds) p,
    ];
    final weight = totalPercent(others.map((p) => p.percent));
    return Formulas.splitOtherPay.withExample([
      '${needs.name}: ${_m(planned)} planned, up to your ${_m(pay)} '
          '= ${_m(needs.amount)}',
      'Rest: ${_m(pay)} − ${_m(needs.amount)} = ${_m(rest)}',
      for (final p in others)
        weight > 0
            ? '${p.name}: ${_m(rest)} × ${_p(p.percent)}% ÷ '
                  '${_p(weight)}% = ${_m(p.amount)}'
            : '${p.name}: ${_m(p.amount)}',
    ]);
  }

  /// 65, 12.50, or all the decimals when the percent was worked out to the
  /// centavo (24.69134).
  static String _p(double percent) {
    if (percent == percent.roundToDouble()) return '${percent.round()}';
    final cents = percent * 100;
    return (cents - cents.roundToDouble()).abs() < 1e-6
        ? percent.toStringAsFixed(2)
        : percentText(percent);
  }

  /// [amounts] added up, or only the total when there is nothing to add.
  static FormulaHelp _sum(
    FormulaHelp formula,
    List<double> amounts,
    double total,
  ) => formula.withExample([
    if (amounts.length > 1) amounts.map(_m).join(' + '),
    '= ${_m(total)}',
  ]);

  static FormulaHelp goalFit({
    required List<double> needed,
    required SavingsOutlook outlook,
  }) {
    final total = needed.fold<int>(
      0,
      (sum, n) => sum + CurrencyFormatter.toCentavos(n),
    );
    return Formulas.goalFit.withExample([
      if (needed.length > 1) 'Needed: ${needed.map(_m).join(' + ')}',
      'Needed: ${_m(total / 100)}',
      'Savings then: ${_m(outlook.now)} + ${_m(outlook.monthly)} '
          '\u00d7 ${outlook.paydays}'
          '${outlook.freed > 0 ? ' + ${_m(outlook.freed)} freed' : ''}'
          '${outlook.planned > 0 ? ' \u2212 ${_m(outlook.planned)} planned' : ''}',
      '= ${_m(outlook.available)}',
    ]);
  }

  static FormulaHelp goalOrder(List<double> eachPay, double monthly) {
    final total = eachPay.fold<int>(
      0,
      (sum, n) => sum + CurrencyFormatter.toCentavos(n),
    );
    return Formulas.goalOrder.withExample([
      eachPay.map(_m).join(' + '),
      '= ${_m(total / 100)} a pay',
      'Savings gets ${_m(monthly)} a pay',
    ]);
  }

  /// [spent] is what already came out of Personal spending this month.
  static FormulaHelp leftToSpend(double left, double spent) =>
      Formulas.leftToSpend.withExample([
        if (spent > 0) '${_m(left + spent)} \u2212 ${_m(spent)} spent',
        '= ${_m(left)}',
      ]);

  static FormulaHelp spent(List<double> byCategory, double total) =>
      _sum(Formulas.spentThisMonthTotal, byCategory, total);

  static FormulaHelp payBack(List<double> taken, double total) =>
      _sum(Formulas.payBack, taken, total);

  static FormulaHelp perDay(double left, int days, double aDay) =>
      Formulas.perDay.withExample([
        '${_m(left)} \u00f7 $days ${days == 1 ? 'day' : 'days'}',
        '= ${_m(aDay)} a day',
      ]);

  static FormulaHelp spendingPace(double left, double pace, DateTime until) =>
      Formulas.spendingPace.withExample([
        '${_m(left)} \u00f7 ${_m(pace)} a day',
        '= until ${DateFormat('MMM d').format(until)}',
      ]);

  /// [balance] is what the part holds, below zero when it was overspent.
  static FormulaHelp partShort(double balance, double reserved) {
    final short = reserved - balance;
    return Formulas.partShort.withExample([
      balance < 0
          ? '${_m(reserved)} bills + ${_m(-balance)} overspent'
          : '${_m(reserved)} bills \u2212 ${_m(balance)} in it',
      '= ${_m(short)}',
    ]);
  }

  static FormulaHelp billsTotal(
    List<double> bills,
    double total,
    double pay,
    double percent,
  ) => Formulas.billsTotal.withExample([
    if (bills.length > 1) bills.map(_m).join(' + '),
    '= ${_m(total)}',
    '${_m(total)} \u00f7 ${_m(pay)} \u00d7 100',
    '= ${_p(percent)}%',
  ]);

  static FormulaHelp goalProgress(double saved, double target, int percent) =>
      Formulas.goalProgress.withExample([
        '${_m(saved)} \u00f7 ${_m(target)} \u00d7 100',
        '= $percent%',
      ]);

  static FormulaHelp categoryShare(String name, double spent, double total) =>
      Formulas.categoryShare.withExample([
        '${_m(spent)} \u00f7 ${_m(total)} \u00d7 100',
        '= ${percentDone(spent, total)}% on $name',
      ]);

  static FormulaHelp afterSpending(
    double available,
    double amount,
    double after,
  ) => Formulas.afterSpending.withExample([
    '${_m(available)} \u2212 ${_m(amount)}',
    after < 0 ? '= \u2212${_m(-after)}' : '= ${_m(after)}',
  ]);

  static FormulaHelp moneyThisMonth(
    List<({String name, double left, double total})> parts,
    double left,
  ) => Formulas.moneyThisMonth.withExample([
    for (final part in parts)
      '${part.name}: ${_m(part.left)} of ${_m(part.total)}',
    if (parts.length > 1) parts.map((p) => _m(p.left)).join(' + '),
    '= ${_m(left)} left',
  ]);

  static FormulaHelp installmentMonthly(InstallmentComparison plan) =>
      Formulas.installmentMonthly.withExample([
        '${_m(plan.purchaseAmount)} \u00f7 ${plan.tenureMonths} months',
        '= ${_m(plan.monthlyInstallment)} a month',
      ]);

  static FormulaHelp goalRemaining(double target, double saved) =>
      Formulas.goalRemaining.withExample([
        '${_m(target)} \u2212 ${_m(saved)}',
        '= ${_m((target - saved) < 0 ? 0 : target - saved)}',
      ]);

  static FormulaHelp goalPerPayday({
    required double remaining,
    required int paysLeft,
    required double perPayday,
  }) => Formulas.goalPerPayday.withExample([
    paysLeft > 0
        ? '${_m(remaining)} \u00f7 $paysLeft ${paysLeft == 1 ? 'pay' : 'pays'}'
        : 'The date is here',
    '= ${_m(perPayday)}${paysLeft > 0 ? ' a pay' : ' now'}',
  ]);

  static FormulaHelp paysLeft(int paysLeft, DateTime? target) =>
      Formulas.paysLeft.withExample([
        if (target != null) 'Until ${DateFormat('MMM d, yyyy').format(target)}',
        '= $paysLeft ${paysLeft == 1 ? 'payday' : 'paydays'}',
      ]);

  static FormulaHelp totalSaved(List<double> saved, double total) =>
      Formulas.totalSaved.withExample([
        if (saved.isNotEmpty) saved.map(_m).join(' + '),
        '= ${_m(total)}',
      ]);

  static FormulaHelp netThisMonth(double income, double spent) =>
      Formulas.netThisMonth.withExample([
        '${_m(income)} \u2212 ${_m(spent)}',
        income >= spent
            ? '= ${_m(income - spent)}'
            : '= ${_m(spent - income)} more spent than earned',
      ]);

  static FormulaHelp incomeThisMonth(double income, int entries) =>
      Formulas.incomeThisMonth.withExample([
        '$entries ${entries == 1 ? 'entry' : 'entries'}',
        '= ${_m(income)}',
      ]);

  static FormulaHelp spentThisMonthTotal(double spent, int entries) =>
      Formulas.spentThisMonthTotal.withExample([
        '$entries ${entries == 1 ? 'expense' : 'expenses'}',
        '= ${_m(spent)}',
      ]);

  /// Sample sums for the "How we calculate" page, which has no one's numbers:
  /// a \u20b150,000 monthly pay, a phone and so on. Keyed by the formula's title.
  static Map<String, List<String>> samples() {
    const phone = KasyaCheck(costToday: 50000, safeCash: 32000);
    final plan = calculateInstallmentComparison(
      purchaseAmount: 50000,
      tenureMonths: 12,
      monthlyInterestRatePercent: 0,
    );
    final helps = <FormulaHelp>[
      Formulas.splitShare.withExample([
        '${_m(50000)} \u00d7 20%',
        '= ${_m(10000)}',
      ]),
      splitOtherPay(
        pay: 60000,
        plannedPay: 50000,
        parts: const [
          (name: 'Recurring bills', kind: 'needs', percent: 20, amount: 10000),
          (name: 'Savings', kind: 'savings', percent: 50, amount: 31250),
          (name: 'Personal spending', kind: 'wants', percent: 30, amount: 18750),
        ],
      ),
      Formulas.partLeft.withExample([
        '${_m(15000)} \u2212 ${_m(4000)} \u2212 ${_m(2000)}',
        '= ${_m(9000)}',
      ]),
      Formulas.leftToSpend.withExample([
        '${_m(0)} + ${_m(12000)}',
        '= ${_m(12000)}',
      ]),
      Formulas.perDay.withExample([
        '${_m(12000)} \u00f7 20 days',
        '= ${_m(600)} a day',
      ]),
      Formulas.spendingPace.withExample([
        '${_m(12000)} \u00f7 ${_m(800)} a day',
        '= 15 days',
      ]),
      Formulas.payBack.withExample([
        '${_m(300)} + ${_m(200)}',
        '= ${_m(500)}',
      ]),
      kasyaVerdict(phone),
      leftAfterBuying(phone),
      installmentMonthly(plan),
      partShort(1000, 1500),
      billsTotal([6000, 2000, 1000], 9000, 20000, 45),
      moneyThisMonth([
        (name: 'Recurring bills', left: 0, total: 500),
        (name: 'Savings', left: 7500, total: 7500),
        (name: 'Personal spending', left: 1700, total: 2000),
      ], 9200),
      afterSpending(1200, 200, 1000),
      categoryShare('Food', 3000, 6000),
      goalProgress(5000, 20000, 25),
      goalRemaining(30000, 500),
      goalPerPayday(remaining: 29500, paysLeft: 6, perPayday: 4916.67),
      netThisMonth(25000, 18000),
    ];
    return {for (final h in helps) h.title: h.example};
  }
}
