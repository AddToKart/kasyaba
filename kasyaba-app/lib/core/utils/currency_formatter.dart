import 'package:flutter/painting.dart';
import 'package:intl/intl.dart';

/// Central currency formatter. Every amount is shown in whole pesos
/// (₱60,372), rounded half up, with tabular figures. The calculations round
/// each result to whole pesos too, so what is shown is what is added up.
class CurrencyFormatter {
  CurrencyFormatter._();

  static final NumberFormat _whole = NumberFormat('#,##0', 'en_PH');

  /// Tabular font feature ensuring all digits align vertically in tables & cards
  static const TextStyle tabularStyle = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const List<FontFeature> tabularFigures = [
    FontFeature.tabularFigures(),
  ];

  /// Whole pesos, rounded half up: 1,234.50 becomes 1,235.
  static int toPesos(num amount) =>
      amount < 0 ? -(-amount + 0.5).floor() : (amount + 0.5).floor();

  static String _pesos(num amount) => _whole.format(toPesos(amount).abs());

  /// ₱60,372 or -₱2,100. [decimalDigits] is kept for older callers; amounts
  /// are always shown in whole pesos.
  // ignore: avoid_unused_constructor_parameters
  static String format(num amount, {int? decimalDigits}) =>
      toPesos(amount) < 0 ? '-₱${_pesos(amount)}' : '₱${_pesos(amount)}';

  /// True when the amount shows as ₱0 (0.4 and -0.4 both do).
  static bool isZero(num amount) => toPesos(amount) == 0;

  /// With an explicit plus or minus: +₱5,000 or -₱2,100. An amount that
  /// shows as ₱0 gets no sign at all, so you never see "-₱0" or "+₱0".
  static String formatSigned(num amount, {bool isExpense = false}) {
    final absFormatted = '₱${_pesos(amount.abs())}';
    if (isZero(amount)) return absFormatted;
    if (isExpense || amount < 0) return '-$absFormatted';
    return '+$absFormatted';
  }

  /// Puts [sign] ('+', '−' or '-') in front of the amount, but only when the
  /// amount is not ₱0. Use it wherever a screen adds its own sign.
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
