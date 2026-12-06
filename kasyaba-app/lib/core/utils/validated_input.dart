import 'package:flutter/services.dart';

/// Server-aligned text limits for free-form finance fields.
const int kMaxNameLength = 200;
const int kMaxDescriptionLength = 500;
const int kMaxNotesLength = 500;

/// Whole pesos only: up to 12 digits, with no signs, separators or
/// centavos, so every amount the app adds up is a whole peso.
final TextInputFormatter currencyAmountInputFormatter =
    TextInputFormatter.withFunction((oldValue, newValue) {
      return RegExp(r'^\d{0,12}$').hasMatch(newValue.text)
          ? newValue
          : oldValue;
    });
