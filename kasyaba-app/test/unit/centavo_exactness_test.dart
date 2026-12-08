import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/currency_formatter.dart';

/// Checks the centavo rounding against exact whole-number division, so no
/// float noise can make a figure one centavo off.
void main() {
  final random = Random(42);

  int cents(double pesos) => (pesos * 100).round();

  test('floorCentavo equals exact integer division (spending is never over)',
      () {
    for (var i = 0; i < 200000; i++) {
      final total = random.nextInt(2000000000) + 1; // up to 20,000,000.00
      final parts = random.nextInt(400) + 1;
      final got = cents(floorCentavo(total / 100 / parts));
      expect(got, total ~/ parts, reason: '$total centavos / $parts');
      // Hand check: parts of it never add up to more than the money.
      expect(got * parts <= total, isTrue);
      expect(total - got * parts < parts, isTrue);
    }
  });

  test('ceilCentavo equals exact rounding up (a payment is never short)', () {
    for (var i = 0; i < 200000; i++) {
      final total = random.nextInt(2000000000) + 1;
      final parts = random.nextInt(400) + 1;
      final got = cents(ceilCentavo(total / 100 / parts));
      final exact = (total + parts - 1) ~/ parts;
      expect(got, exact, reason: '$total centavos / $parts');
      expect(got * parts >= total, isTrue);
      expect(got * parts - total < parts, isTrue);
    }
  });

  test('whole results stay whole: 11,500.00 / 8 days = 1,437.50 exactly', () {
    expect(floorCentavo(11500 / 8), 1437.5);
    expect(ceilCentavo(11500 / 8), 1437.5);
    expect(floorCentavo(11500 / 8) * 8, 11500);
  });

  test('amounts typed to the centavo survive formatting', () {
    for (var i = 0; i < 50000; i++) {
      final c = random.nextInt(1000000000);
      final text = CurrencyFormatter.format(c / 100);
      final back = double.parse(text.replaceAll('₱', '').replaceAll(',', ''));
      expect(cents(back), c, reason: text);
    }
  });
}
