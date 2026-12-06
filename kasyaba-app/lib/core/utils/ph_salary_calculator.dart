import 'dart:math' as math;

/// Holds the complete, deterministic Philippine Gross-to-Net statutory breakdown.
class PhSalaryBreakdown {
  /// The base gross salary subject to statutory deductions.
  final double grossBasicSalary;

  /// De Minimis and non-taxable allowances exempt from statutory and withholding taxes.
  final double nonTaxableAllowances;

  /// Combined gross earnings (grossBasicSalary + nonTaxableAllowances).
  final double totalGrossEarnings;

  /// SSS employee contribution (2025 schedule, SSS Circular 2024-006).
  final double sssContribution;

  /// PhilHealth Employee contribution (5% split 50/50 = 2.5% employee share).
  final double philHealthContribution;

  /// Pag-IBIG (HDMF) Employee contribution (2% with standard ₱200 cap).
  final double pagIbigContribution;

  /// Total statutory contributions (SSS + PhilHealth + Pag-IBIG).
  final double totalStatutoryDeductions;

  /// Taxable income after deducting mandatory statutory contributions.
  final double taxableIncome;

  /// TRAIN Law (RA 10963) withholding tax.
  final double withholdingTax;

  /// Total monthly deductions (statutory + withholding tax).
  final double totalDeductions;

  /// Net take-home monthly pay (totalGrossEarnings - totalDeductions).
  final double netMonthlyPay;

  /// Take-home pay per payout when paid twice a month (net monthly ÷ 2).
  final double semiMonthlyPayout;

  /// Description of the applied TRAIN Law tax bracket.
  final String taxBracketLabel;

  const PhSalaryBreakdown({
    required this.grossBasicSalary,
    required this.nonTaxableAllowances,
    required this.totalGrossEarnings,
    required this.sssContribution,
    required this.philHealthContribution,
    required this.pagIbigContribution,
    required this.totalStatutoryDeductions,
    required this.taxableIncome,
    required this.withholdingTax,
    required this.totalDeductions,
    required this.netMonthlyPay,
    required this.semiMonthlyPayout,
    required this.taxBracketLabel,
  });
}

/// Philippine net pay estimate (revision plan, formula 3). Users who know
/// their take-home pay type it directly; this is only an estimate.
class PhSalaryCalculator {
  /// SSS monthly salary credit range from January 2025: ₱5,000 to ₱35,000.
  static const double maxSssMsc = 35000.0;
  static const double minSssMsc = 5000.0;

  /// SSS employee share: 5% of the monthly salary credit.
  static const double sssEmployeeRate = 0.05;

  /// PhilHealth employee premium share rate (5.0% split 50/50 = 2.5%).
  static const double philHealthEmployeeRate = 0.025;

  /// PhilHealth salary floor (₱10,000.00).
  static const double philHealthFloor = 10000.0;

  /// PhilHealth salary ceiling (₱100,000.00).
  static const double philHealthCeiling = 100000.0;

  /// Pag-IBIG maximum fund salary (₱10,000), so at most ₱200.
  static const double pagIbigMaxFundSalary = 10000.0;
  static const double pagIbigCap = 200.0;

  /// The salary rounded half up to the nearest ₱500, as the SSS table's
  /// ranges do (₱4,750 to ₱5,249.99 is a ₱5,000 credit).
  static double roundHalfUpTo500(double salary) =>
      (salary / 500.0 + 0.5).floorToDouble() * 500.0;

  /// SSS = 5% × clamp(salary rounded to ₱500, ₱5,000, ₱35,000).
  static double computeSss(double grossBasic) {
    if (grossBasic <= 0) return 0.0;
    final msc = math.min(
      maxSssMsc,
      math.max(minSssMsc, roundHalfUpTo500(grossBasic)),
    );
    return _peso(msc * sssEmployeeRate);
  }

  /// Computes the exact employee share for PhilHealth.
  /// 5.0% premium rate split 50/50 = 2.5% employee share.
  /// Floor ₱10,000 (₱250 min employee share), Ceiling ₱100,000 (₱2,500 max employee share).
  static double computePhilHealth(double grossBasic) {
    if (grossBasic <= 0) return 0.0;
    final clamped = math.min(philHealthCeiling, math.max(philHealthFloor, grossBasic));
    return _peso(clamped * philHealthEmployeeRate);
  }

  /// Pag-IBIG (HDMF, Circular 460): 1% at ₱1,500 and below, else 2%, of the
  /// salary up to ₱10,000, so at most ₱200.
  static double computePagIbig(double grossBasic) {
    if (grossBasic <= 0) return 0.0;
    final rate = grossBasic <= 1500.0 ? 0.01 : 0.02;
    return _peso(rate * math.min(grossBasic, pagIbigMaxFundSalary));
  }

  /// Monthly withholding tax from the BIR table (RR 11-2018, Annex E,
  /// effective January 1, 2023), with whole-peso thresholds.
  static (double tax, String bracketLabel) computeWithholdingTax(
    double taxableIncome,
  ) {
    final x = taxableIncome;
    if (x <= 20833) return (0.0, '0% (up to ₱20,833)');
    if (x < 33333) {
      return (_peso((x - 20833) * 0.15), '15% of the amount over ₱20,833');
    }
    if (x < 66667) {
      return (
        _peso(1875 + (x - 33333) * 0.20),
        '₱1,875 + 20% of the amount over ₱33,333',
      );
    }
    if (x < 166667) {
      return (
        _peso(8541.80 + (x - 66667) * 0.25),
        '₱8,541.80 + 25% of the amount over ₱66,667',
      );
    }
    if (x < 666667) {
      return (
        _peso(33541.80 + (x - 166667) * 0.30),
        '₱33,541.80 + 30% of the amount over ₱166,667',
      );
    }
    return (
      _peso(183541.80 + (x - 666667) * 0.35),
      '₱183,541.80 + 35% of the amount over ₱666,667',
    );
  }

  /// Rounded to a whole peso (half up), like every amount in the app.
  static double _peso(double value) => (value + 0.0000001).roundToDouble();

  /// Computes the complete deterministic Philippine Gross-to-Net breakdown.
  static PhSalaryBreakdown calculate({
    required double grossBasicSalary,
    double nonTaxableAllowances = 0.0,
  }) {
    final validBasic = math.max(0.0, grossBasicSalary);
    final validAllowances = math.max(0.0, nonTaxableAllowances);
    final totalGross = validBasic + validAllowances;

    final sss = computeSss(validBasic);
    final philHealth = computePhilHealth(validBasic);
    final pagIbig = computePagIbig(validBasic);
    final totalStatutory = sss + philHealth + pagIbig;

    final taxable = math.max(0.0, validBasic - totalStatutory);
    final (tax, bracketLabel) = computeWithholdingTax(taxable);

    final totalDeductions = totalStatutory + tax;
    final netMonthly = math.max(0.0, totalGross - totalDeductions);
    final semiMonthly = netMonthly / 2.0;

    return PhSalaryBreakdown(
      grossBasicSalary: validBasic,
      nonTaxableAllowances: validAllowances,
      totalGrossEarnings: totalGross,
      sssContribution: sss,
      philHealthContribution: philHealth,
      pagIbigContribution: pagIbig,
      totalStatutoryDeductions: totalStatutory,
      taxableIncome: taxable,
      withholdingTax: tax,
      totalDeductions: totalDeductions,
      netMonthlyPay: netMonthly,
      semiMonthlyPayout: semiMonthly,
      taxBracketLabel: bracketLabel,
    );
  }
}
