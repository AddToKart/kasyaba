import 'package:intl/intl.dart';

import '../../core/utils/currency_formatter.dart';
import '../../core/utils/deterministic_math.dart';
import '../../core/utils/kasya_verdict.dart';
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
      goalRemaining(30000, 500),
      goalPerPayday(remaining: 29500, paysLeft: 6, perPayday: 4916.67),
      netThisMonth(25000, 18000),
    ];
    return {for (final h in helps) h.title: h.example};
  }
}
