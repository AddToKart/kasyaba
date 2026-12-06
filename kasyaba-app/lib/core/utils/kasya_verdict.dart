import 'dart:math' as math;

/// KasyaBa? verdict (revision plan, formula 7). Percent used = price (or the
/// monthly installment) ÷ safe to spend × 100: Kasya up to 50%, Medyo kasya up
/// to 100%, Hindi kasya above that or when nothing is safe to spend.
enum KasyaVerdict { kasya, medyoKasya, hindiKasya }

/// The lower of two verdicts.
KasyaVerdict lowerVerdict(KasyaVerdict a, KasyaVerdict b) =>
    a.index >= b.index ? a : b;

class KasyaCheck {
  /// What leaves the wallet: the full price or the first installment.
  final double costToday;
  final double safeCash;
  final double safetyBuffer;

  const KasyaCheck({
    required this.costToday,
    required this.safeCash,
    this.safetyBuffer = 0,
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

  /// Share of safe to spend used, or null when nothing is safe to spend.
  double? get shareUsed => _available > 0 ? costToday / _available : null;

  /// Percent used, rounded for display.
  int? get percentUsed => shareUsed == null ? null : (shareUsed! * 100).round();

  double get safeCashLeft => math.max(0.0, _available - costToday);

  double get shortBy => math.max(0.0, costToday - _available);

  /// A warning only: what is left after the purchase is below the user's
  /// safety buffer.
  bool get dipsIntoBuffer =>
      safetyBuffer > 0 &&
      verdict != KasyaVerdict.hindiKasya &&
      _available - costToday < safetyBuffer;
}

/// For installments: the monthly installment must also fit the monthly room,
/// so later months are covered too. Bigger than the room is Hindi kasya.
KasyaVerdict roomVerdict(double monthlyInstallment, double monthlyRoom) =>
    (monthlyInstallment * 100).round() > (monthlyRoom * 100).round()
    ? KasyaVerdict.hindiKasya
    : KasyaVerdict.kasya;
