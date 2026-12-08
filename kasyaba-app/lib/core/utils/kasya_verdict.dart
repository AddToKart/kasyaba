import 'dart:math' as math;

/// KasyaBa? verdict (revision plan, formula 7). Percent used = price (or the
/// monthly installment) ÷ money after bills × 100: Kasya up to 50%, Medyo kasya up
/// to 100%, Hindi kasya above that or when nothing is left after bills.
enum KasyaVerdict { kasya, medyoKasya, hindiKasya }

/// The lower of two verdicts.
KasyaVerdict lowerVerdict(KasyaVerdict a, KasyaVerdict b) =>
    a.index >= b.index ? a : b;

class KasyaCheck {
  /// What leaves the wallet: the full price or the first installment.
  final double costToday;
  final double safeCash;

  const KasyaCheck({
    required this.costToday,
    required this.safeCash,
  });

  double get _available => math.max(0.0, safeCash);

  KasyaVerdict get verdict {
    // Compare in centavos so a purchase of exactly half stays "Kasya".
    final cost = (costToday * 100).round();
    final available = (_available * 100).round();
    if (available <= 0 || cost > available) return KasyaVerdict.hindiKasya;
    if (cost * 2 <= available) return KasyaVerdict.kasya;
    return KasyaVerdict.medyoKasya;
  }

  /// Share of money after bills used, or null when nothing is left after bills.
  double? get shareUsed => _available > 0 ? costToday / _available : null;

  /// Percent used, to the nearest whole percent. The number never contradicts
  /// the answer: 50.4% is shown as 51% (Medyo kasya), not 50% (Kasya), and
  /// 100.2% as 101% (Hindi kasya), not 100%.
  int? get percentUsed {
    final share = shareUsed;
    if (share == null) return null;
    final nearest = (share * 100).round();
    return switch (verdict) {
      KasyaVerdict.kasya => math.min(nearest, 50),
      KasyaVerdict.medyoKasya => nearest.clamp(51, 100),
      KasyaVerdict.hindiKasya => math.max(nearest, 101),
    };
  }

  double get safeCashLeft => math.max(0.0, _available - costToday);

  double get shortBy => math.max(0.0, costToday - _available);
}

/// For installments: the monthly installment is also compared with the free
/// money each month, with the same 50% and 100% limits, so later months are
/// covered too.
KasyaVerdict roomVerdict(double monthlyInstallment, double freeEachMonth) =>
    KasyaCheck(costToday: monthlyInstallment, safeCash: freeEachMonth).verdict;
