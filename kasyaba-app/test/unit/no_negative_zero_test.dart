import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/currency_formatter.dart';

void main() {
  group('no -₱0 anywhere', () {
    test('format shows tiny negatives as plain ₱0', () {
      expect(CurrencyFormatter.format(-0.4), '₱0');
      expect(CurrencyFormatter.format(-0.0), '₱0');
      expect(CurrencyFormatter.format(0.4), '₱0');
    });

    test('format keeps real negatives', () {
      expect(CurrencyFormatter.format(-0.5), '-₱1');
      expect(CurrencyFormatter.format(-2100), '-₱2,100');
    });

    test('formatSigned gives ₱0 no sign', () {
      expect(CurrencyFormatter.formatSigned(-0.3), '₱0');
      expect(CurrencyFormatter.formatSigned(0.3), '₱0');
      expect(CurrencyFormatter.formatSigned(0.3, isExpense: true), '₱0');
      expect(CurrencyFormatter.formatSigned(5000), '+₱5,000');
      expect(CurrencyFormatter.formatSigned(2100, isExpense: true), '-₱2,100');
    });

    test('withSign leaves ₱0 bare and signs everything else', () {
      expect(CurrencyFormatter.withSign('−', 0.2), '₱0');
      expect(CurrencyFormatter.withSign('+', -0.2), '₱0');
      expect(CurrencyFormatter.withSign('+', 0), '₱0');
      expect(CurrencyFormatter.withSign('+', 1500), '+₱1,500');
      expect(CurrencyFormatter.withSign('−', -750), '−₱750');
    });

    test('isZero follows what is shown', () {
      expect(CurrencyFormatter.isZero(0.49), isTrue);
      expect(CurrencyFormatter.isZero(-0.49), isTrue);
      expect(CurrencyFormatter.isZero(0.5), isFalse);
    });
  });
}
