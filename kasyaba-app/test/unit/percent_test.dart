import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/kasya_verdict.dart';
import 'package:kasyaba/core/utils/percent.dart';

void main() {
  group('goal progress is rounded down', () {
    test('99.9% is 99%, never 100% before the goal is reached', () {
      expect(percentDone(4995, 5000), 99);
      expect(percentDone(5000, 5000), 100);
      expect(percentDone(6000, 5000), 100);
    });

    test('plain examples', () {
      expect(percentDone(1500, 6000), 25);
      expect(percentDone(0, 6000), 0);
      expect(percentDone(100, 0), 0);
      // 1 ÷ 3 × 100 = 33.33…
      expect(percentDone(1, 3), 33);
    });
  });

  group('budget percent is the nearest whole, never 100% before it is reached', () {
    test('99.6% shows 99%, not a red 100% with money left', () {
      expect(budgetPercentShown(99.6), 99);
      expect(budgetPercentShown(99.9), 99);
    });

    test('everything else is the nearest whole percent', () {
      expect(budgetPercentShown(0), 0);
      expect(budgetPercentShown(95), 95);
      expect(budgetPercentShown(42.4), 42);
      expect(budgetPercentShown(42.5), 43);
      expect(budgetPercentShown(100), 100);
      expect(budgetPercentShown(120.4), 120);
    });
  });

  group('KasyaBa? percent is the nearest whole and never contradicts the answer', () {
    KasyaCheck check(double cost, double available) =>
        KasyaCheck(costToday: cost, safeCash: available);

    test('exactly 50% is Kasya and shows 50%', () {
      final c = check(7500, 15000);
      expect(c.percentUsed, 50);
      expect(c.verdict, KasyaVerdict.kasya);
    });

    test('50.4% shows 51% and is Medyo kasya', () {
      final c = check(7560, 15000);
      expect(c.percentUsed, 51);
      expect(c.verdict, KasyaVerdict.medyoKasya);
    });

    test('exactly 100% is Medyo kasya and shows 100%', () {
      final c = check(15000, 15000);
      expect(c.percentUsed, 100);
      expect(c.verdict, KasyaVerdict.medyoKasya);
    });

    test('100.2% shows 101% and is Hindi kasya', () {
      final c = check(15030, 15000);
      expect(c.percentUsed, 101);
      expect(c.verdict, KasyaVerdict.hindiKasya);
    });

    test('the docs examples: 40%, 60%, 107%', () {
      expect(check(6000, 15000).percentUsed, 40);
      expect(check(9000, 15000).percentUsed, 60);
      expect(check(16000, 15000).percentUsed, 107);
    });

    test('nothing left after bills has no percent', () {
      expect(check(100, 0).percentUsed, isNull);
    });

    test('shown percent and answer always agree', () {
      for (var cost = 0; cost <= 20000; cost += 37) {
        final c = check(cost.toDouble(), 15000);
        final shown = c.percentUsed!;
        final expected = shown <= 50
            ? KasyaVerdict.kasya
            : shown <= 100
            ? KasyaVerdict.medyoKasya
            : KasyaVerdict.hindiKasya;
        expect(c.verdict, expected, reason: 'cost $cost shows $shown%');
      }
    });
  });
}
