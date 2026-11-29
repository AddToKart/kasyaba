import 'dart:math' as math;

/// KasyaBa? verdict. Until payday it is decided by how much of the safe cash a
/// purchase takes: Kasya up to 50%, Medyo kasya up to 100%, Hindi kasya above
/// that. A purchase that does not fit the months after is Hindi kasya too.
enum KasyaVerdict { kasya, medyoKasya, hindiKasya }

/// What is known about the 12 months with the purchase in them.
enum LaterMonths { checking, fits, doNotFit, unknown }

/// The answer to show, from the one until payday and the months after it. Null
/// while those months are still being checked, so a "Kasya" is never shown and
/// then taken back.
KasyaVerdict? overallVerdict(KasyaVerdict untilPayday, LaterMonths later) {
  if (untilPayday == KasyaVerdict.hindiKasya) return untilPayday;
  return switch (later) {
    LaterMonths.checking => null,
    LaterMonths.doNotFit => KasyaVerdict.hindiKasya,
    LaterMonths.fits || LaterMonths.unknown => untilPayday,
  };
}

class KasyaCheck {
  /// What leaves the wallet today: the full price or the first installment.
  final double costToday;
  final double safeCash;
  final int daysUntilPayday;
  final double safetyBuffer;

  const KasyaCheck({
    required this.costToday,
    required this.safeCash,
    required this.daysUntilPayday,
    this.safetyBuffer = 0,
  });

  double get _available => math.max(0.0, safeCash);

  int get _days => math.max(1, daysUntilPayday);

  KasyaVerdict get verdict {
    // Compare in centavos so a purchase of exactly half stays "Kasya".
    final cost = (costToday * 100).round();
    final available = (_available * 100).round();
    if (cost > available) return KasyaVerdict.hindiKasya;
    if (cost * 2 <= available) return KasyaVerdict.kasya;
    return KasyaVerdict.medyoKasya;
  }

  /// Share of safe cash used, or null when there is no safe cash to share.
  double? get shareUsed => _available > 0 ? costToday / _available : null;

  double get safeCashLeft => math.max(0.0, _available - costToday);

  double get shortBy => math.max(0.0, costToday - _available);

  double get safePerDayBefore => _available / _days;

  double get safePerDayAfter => safeCashLeft / _days;

  /// The purchase fits, but leaves less than the user's safety buffer.
  bool get dipsIntoBuffer =>
      safetyBuffer > 0 &&
      verdict != KasyaVerdict.hindiKasya &&
      safeCashLeft < safetyBuffer;
}
