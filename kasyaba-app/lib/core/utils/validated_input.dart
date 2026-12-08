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
