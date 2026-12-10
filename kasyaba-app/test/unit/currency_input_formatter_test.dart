// The amount fields take up to 12 digits and up to 2 centavo digits, with no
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
  group('currencyAmountInputFormatter accepts pesos and centavos', () {
    for (final text in [
      '',
      '0',
      '12',
      '123456789012',
      '000000000000',
      '12.5',
      '12.50',
      '12.', // while typing
      '.5',
      '0.07',
    ]) {
      test("accepts '$text'", () {
        final newValue = _value(text);
        expect(_edit(_value('7'), newValue), same(newValue));
      });
    }
  });

  group('currencyAmountInputFormatter rejects everything else', () {
    const rejected = <String>[
      '1234567890123', // 13 digits
      '12.505', // three centavo digits
      '12.5.5', // two decimal points
      '..',
      '1,000', // thousands separator
      '-5', // negative sign
      'abc',
      '1e5',
      ' 12',
      '12 ',
      '₱12.00', // currency symbol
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

    test('takes the decimal point and two centavo digits, not a third', () {
      expect(_edit(_value('12'), _value('12.')).text, '12.');
      expect(_edit(_value('12.5'), _value('12.50')).text, '12.50');
      expect(_edit(_value('12.50'), _value('12.509')).text, '12.50');
    });
  });

  group('groupedAmountInputFormatter', () {
    String edit(String from, String to, [int? cursor]) =>
        groupedAmountInputFormatter
            .formatEditUpdate(
              _value(from),
              TextEditingValue(
                text: to,
                selection: TextSelection.collapsed(
                  offset: cursor ?? to.length,
                ),
              ),
            )
            .text;

    test('adds the thousands separators as the figure is typed', () {
      expect(edit('', '6000'), '6,000');
      expect(edit('6,000', '6,0000'), '60,000');
      expect(edit('1,437', '1,437.5'), '1,437.5');
    });

    test('a figure filled in with commas can still be changed', () {
      expect(edit('20,000', '20,00'), '2,000');
      expect(edit('20,000', '25,000'), '25,000');
      // Backspace over the comma takes the digit before it.
      expect(edit('20,000', '20000', 2), '2,000');
      expect(edit('20,000', ''), '');
    });

    test('still turns down what is not an amount', () {
      expect(edit('500', '500a'), '500');
      expect(edit('1.50', '1.509'), '1.50');
    });
  });
}
