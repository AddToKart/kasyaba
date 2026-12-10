import 'package:flutter/services.dart';

/// Server-aligned text limits for free-form finance fields.
const int kMaxNameLength = 200;
const int kMaxDescriptionLength = 500;
const int kMaxNotesLength = 500;

/// The keyboard for an amount: digits and a decimal point.
const TextInputType kAmountKeyboard = TextInputType.numberWithOptions(
  decimal: true,
);

/// A peso amount: up to 12 digits and up to 2 centavo digits, with no signs
/// or separators. 1437.5 and 1437.50 are both fine.
final TextInputFormatter currencyAmountInputFormatter =
    TextInputFormatter.withFunction((oldValue, newValue) {
      return RegExp(r'^\d{0,12}(\.\d{0,2})?$').hasMatch(newValue.text)
          ? newValue
          : oldValue;
    });

/// A peso amount typed with thousands separators, like 6,000.50. A figure
/// filled in with commas stays editable: they are taken out and put back.
final TextInputFormatter groupedAmountInputFormatter =
    TextInputFormatter.withFunction((oldValue, newValue) {
      var text = newValue.text;
      var cursor = newValue.selection.end;
      if (cursor < 0) cursor = text.length;
      // Backspace over a comma takes the digit before it.
      if (cursor > 0 &&
          text.length == oldValue.text.length - 1 &&
          text.replaceAll(',', '') == oldValue.text.replaceAll(',', '')) {
        text = text.substring(0, cursor - 1) + text.substring(cursor);
        cursor--;
      }
      final raw = text.replaceAll(',', '');
      if (!RegExp(r'^\d{0,12}(\.\d{0,2})?$').hasMatch(raw)) return oldValue;

      final point = raw.indexOf('.');
      final whole = point < 0 ? raw : raw.substring(0, point);
      final grouped = StringBuffer();
      for (var i = 0; i < whole.length; i++) {
        if (i > 0 && (whole.length - i) % 3 == 0) grouped.write(',');
        grouped.write(whole[i]);
      }
      if (point >= 0) grouped.write(raw.substring(point));
      final result = grouped.toString();

      // The cursor stays after the same number of typed characters.
      var typed = text.substring(0, cursor).replaceAll(',', '').length;
      var at = 0;
      while (at < result.length && typed > 0) {
        if (result[at] != ',') typed--;
        at++;
      }
      return TextEditingValue(
        text: result,
        selection: TextSelection.collapsed(offset: at),
      );
    });
