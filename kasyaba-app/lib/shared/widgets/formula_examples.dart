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

  /// [from] is the part the purchase would come out of.
  static FormulaHelp kasyaVerdict(
    KasyaCheck check, {
    String? subject,
    String from = 'Savings',
  }) {
    final what = subject ?? 'the cost';
    final available = check.safeCash > 0 ? check.safeCash : 0.0;
    if (available <= 0) {
      return Formulas.kasyaVerdict.withExample([
        '${_m(check.costToday)} $what',
        'Nothing is in $from, so nothing can be spent.',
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
      '÷ ${_m(available)} in $from',
      '× 100 = $exact%',
      if (shown != null && exact != '$shown')
        'Shown as $shown%, so the number matches the answer.',
      '= $label',
    ]);
  }

  static FormulaHelp leftAfterBuying(
    KasyaCheck check, {
    String from = 'Savings',
  }) {
    final available = check.safeCash > 0 ? check.safeCash : 0.0;
    return Formulas.leftAfterBuying.withExample([
      '${_m(available)} in $from',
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

  /// Sample sums for the "How we calculate" page, which has no one's numbers:
  /// a \u20b150,000 monthly pay, a phone and so on. Keyed by the formula's title.
  static Map<String, List<String>> samples() {
    const phone = KasyaCheck(costToday: 50000, safeCash: 32000);
    final plan = calculateInstallmentComparison(
      purchaseAmount: 50000,
      tenureMonths: 12,
      monthlyInterestRatePercent: 1.5,
    );
    final helps = <FormulaHelp>[
      Formulas.splitShare.withExample([
        '${_m(50000)} monthly pay \u00d7 20% Savings',
        '= ${_m(10000)}',
      ]),
      Formulas.partLeft.withExample([
        '${_m(15000)} share of this pay',
        _less(4000, 'spent from it'),
        _less(2000, 'bills still due'),
        '= ${_m(9000)} left',
      ]),
      Formulas.leftToSpend.withExample([
        '${_m(0)} left in Recurring bills',
        '+ ${_m(12000)} left in Personal spending',
        '= ${_m(12000)}',
      ]),
      Formulas.perDay.withExample([
        '${_m(12000)} left',
        '\u00f7 20 days until payday',
        '= ${_m(600)} a day',
      ]),
      Formulas.spendingPace.withExample([
        '${_m(8000)} spent \u00f7 10 days = ${_m(800)} a day',
        '${_m(12000)} left \u00f7 ${_m(800)}',
        '= 15 days',
      ]),
      Formulas.payBack.withExample([
        '${_m(300)} taken for Personal spending',
        '+ ${_m(200)} taken for Recurring bills',
        '= ${_m(500)}',
      ]),
      kasyaVerdict(phone, subject: 'phone'),
      leftAfterBuying(phone),
      installmentMonthly(plan),
      totalInterest(plan),
      goalRemaining(30000, 500),
      goalPerPayday(remaining: 29500, paysLeft: 6, perPayday: 4916.67),
      netThisMonth(25000, 18000),
    ];
    return {for (final h in helps) h.title: h.example};
  }
}
