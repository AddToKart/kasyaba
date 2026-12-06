// The amount fields take whole pesos only: up to 12 digits, with no centavos,
// signs, separators or spaces. An edit that would break that keeps the old
// value. The empty field is allowed; the forms require a positive amount.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/validated_input.dart';

TextEditingValue _value(String text) {
  return TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
}

/// Runs the real formatter exactly as Flutter does on an edit transition.
TextEditingValue _edit(TextEditingValue oldValue, TextEditingValue newValue) {
  return currencyAmountInputFormatter.formatEditUpdate(oldValue, newValue);
}

void main() {
  group('currencyAmountInputFormatter accepts whole pesos', () {
    for (final text in ['', '0', '12', '123456789012', '000000000000']) {
      test("accepts '$text'", () {
        final newValue = _value(text);
        expect(_edit(_value('7'), newValue), same(newValue));
      });
    }
  });

  group('currencyAmountInputFormatter rejects everything else', () {
    const rejected = <String>[
      '1234567890123', // 13 digits
      '12.5', // centavos
      '12.', // a decimal point
      '.5',
      '.',
      '1,000', // thousands separator
      '-5', // negative sign
      'abc',
      '1e5',
      ' 12',
      '12 ',
      '₱12', // currency symbol
    ];

    for (final text in rejected) {
      test("keeps the old value for '$text'", () {
        final oldValue = _value('12');
        final result = _edit(oldValue, _value(text));
        expect(result, same(oldValue));
        expect(result.text, '12');
      });
    }
  });

  group('currencyAmountInputFormatter edit transitions', () {
    test('accepts deletion back to a shorter amount', () {
      final newValue = _value('5');
      expect(_edit(_value('55'), newValue), same(newValue));
    });

    test('accepts clearing the field', () {
      final newValue = _value('');
      expect(_edit(_value('1250'), newValue), same(newValue));
    });

    test('ignores the decimal point key', () {
      final oldValue = _value('12');
      expect(_edit(oldValue, _value('12.')).text, '12');
    });
  });
}
