import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/currency_formatter.dart';

void main() {
  group('amounts show to the centavo', () {
    test('two centavo digits, always', () {
      expect(CurrencyFormatter.format(1437.5), '₱1,437.50');
      expect(CurrencyFormatter.format(11500), '₱11,500.00');
      expect(CurrencyFormatter.format(0.07), '₱0.07');
      expect(CurrencyFormatter.format(-2100.5), '-₱2,100.50');
    });

    test('rounds half up at the third digit, ignoring float noise', () {
      expect(CurrencyFormatter.format(1.005), '₱1.01');
      expect(CurrencyFormatter.format(1437.4999999), '₱1,437.50');
      expect(CurrencyFormatter.format(0.004), '₱0.00');
    });
  });

  group('no -₱0.00 anywhere', () {
    test('format shows tiny negatives as plain ₱0.00', () {
      expect(CurrencyFormatter.format(-0.004), '₱0.00');
      expect(CurrencyFormatter.format(-0.0), '₱0.00');
      expect(CurrencyFormatter.format(0.004), '₱0.00');
    });

    test('format keeps real negatives', () {
      expect(CurrencyFormatter.format(-0.5), '-₱0.50');
      expect(CurrencyFormatter.format(-0.01), '-₱0.01');
      expect(CurrencyFormatter.format(-2100), '-₱2,100.00');
    });

    test('formatSigned gives ₱0.00 no sign', () {
      expect(CurrencyFormatter.formatSigned(-0.003), '₱0.00');
      expect(CurrencyFormatter.formatSigned(0.003), '₱0.00');
      expect(CurrencyFormatter.formatSigned(0.003, isExpense: true), '₱0.00');
      expect(CurrencyFormatter.formatSigned(5000), '+₱5,000.00');
      expect(
        CurrencyFormatter.formatSigned(2100, isExpense: true),
        '-₱2,100.00',
      );
    });

    test('withSign leaves ₱0.00 bare and signs everything else', () {
      expect(CurrencyFormatter.withSign('−', 0.002), '₱0.00');
      expect(CurrencyFormatter.withSign('+', -0.002), '₱0.00');
      expect(CurrencyFormatter.withSign('+', 0), '₱0.00');
      expect(CurrencyFormatter.withSign('+', 1500), '+₱1,500.00');
      expect(CurrencyFormatter.withSign('−', -750), '−₱750.00');
    });

    test('isZero follows what is shown', () {
      expect(CurrencyFormatter.isZero(0.004), isTrue);
      expect(CurrencyFormatter.isZero(-0.004), isTrue);
      expect(CurrencyFormatter.isZero(0.005), isFalse);
      expect(CurrencyFormatter.isZero(0.01), isFalse);
    });
  });

  group('centavo rounding for calculations', () {
    test('floor never goes over, ceil never goes under', () {
      expect(floorCentavo(1428.5714285), 1428.57);
      expect(ceilCentavo(1428.5714285), 1428.58);
      expect(roundCentavo(1428.5714285), 1428.57);
    });

    test('exact centavos are left alone, despite float noise', () {
      expect(floorCentavo(1437.5), 1437.5);
      expect(ceilCentavo(1437.5), 1437.5);
      expect(floorCentavo(0.1 + 0.2), 0.3);
      expect(ceilCentavo(0.1 + 0.2), 0.3);
    });

    test('plainAmount is what goes back into a text field', () {
      expect(plainAmount(1437), '1437');
      expect(plainAmount(1437.5), '1437.50');
      expect(plainAmount(0), '0');
    });
  });
}
