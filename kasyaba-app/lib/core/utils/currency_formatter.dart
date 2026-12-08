import 'package:flutter/painting.dart';
import 'package:intl/intl.dart';

/// Rounds a peso amount to the centavo. [floor] and [ceil] are used where the
/// direction matters: what you may spend rounds down, what you must pay or
/// save rounds up. A tiny float error such as 1437.4999999 never changes the
/// answer.
double roundCentavo(double value) => (value * 100 + _noise(value)).round() / 100;
double floorCentavo(double value) =>
    (value * 100 + 1e-6).floorToDouble() / 100;
double ceilCentavo(double value) => (value * 100 - 1e-6).ceilToDouble() / 100;

double _noise(double value) => value < 0 ? -1e-6 : 1e-6;

/// Central currency formatter. Every amount is shown to the centavo
/// (₱60,372.00, ₱1,437.50), with tabular figures. The calculations are
/// plain adding, taking away, dividing and multiplying, rounded to the
/// centavo only at the end, so every figure can be checked by hand.
class CurrencyFormatter {
  CurrencyFormatter._();

  static final NumberFormat _amount = NumberFormat('#,##0.00', 'en_PH');

  /// Tabular font feature ensuring all digits align vertically in tables & cards
  static const TextStyle tabularStyle = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const List<FontFeature> tabularFigures = [
    FontFeature.tabularFigures(),
  ];

  /// The amount in whole centavos, rounded half up: 1,234.505 becomes 123451.
  static int toCentavos(num amount) {
    final scaled = amount.abs() * 100 + 1e-6;
    final centavos = scaled.floor() + (scaled - scaled.floor() >= 0.5 ? 1 : 0);
    return amount < 0 ? -centavos : centavos;
  }

  static String _plain(num amount) => _amount.format(toCentavos(amount).abs() / 100);

  /// ₱60,372.00 or -₱2,100.50. [decimalDigits] is kept for older callers;
  /// amounts always show both centavo digits.
  // ignore: avoid_unused_constructor_parameters
  static String format(num amount, {int? decimalDigits}) =>
      toCentavos(amount) < 0 ? '-₱${_plain(amount)}' : '₱${_plain(amount)}';

  /// True when the amount shows as ₱0.00 (0.004 and -0.004 both do).
  static bool isZero(num amount) => toCentavos(amount) == 0;

  /// With an explicit plus or minus: +₱5,000.00 or -₱2,100.50. An amount that
  /// shows as ₱0.00 gets no sign at all, so you never see "-₱0.00".
  static String formatSigned(num amount, {bool isExpense = false}) {
    final absFormatted = '₱${_plain(amount.abs())}';
    if (isZero(amount)) return absFormatted;
    if (isExpense || amount < 0) return '-$absFormatted';
    return '+$absFormatted';
  }

  /// Puts [sign] ('+', '−' or '-') in front of the amount, but only when the
  /// amount is not ₱0.00. Use it wherever a screen adds its own sign.
  static String withSign(String sign, num amount) {
    final text = format(amount.abs());
    return isZero(amount) ? text : '$sign$text';
  }

  /// Compact currency formatting for space-constrained badges: ₱1.5K or ₱1.2M
  static String formatCompact(num amount) {
    if (amount.abs() >= 1000000) {
      final sign = amount < 0 ? '-' : '';
      return '$sign₱${(amount.abs() / 1000000).toStringAsFixed(1)}M';
    }
    if (amount.abs() >= 10000) {
      final sign = amount < 0 ? '-' : '';
      return '$sign₱${(amount.abs() / 1000).toStringAsFixed(1)}K';
    }
    return format(amount);
  }
}

/// An amount for a text field: 1437 when there are no centavos, 1437.50 when
/// there are.
String plainAmount(double value) {
  final centavos = CurrencyFormatter.toCentavos(value);
  if (centavos % 100 == 0) return (centavos ~/ 100).toString();
  return (centavos / 100).toStringAsFixed(2);
}
