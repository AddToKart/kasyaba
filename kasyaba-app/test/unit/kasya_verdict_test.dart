import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/kasya_verdict.dart';

void main() {
  // Juan: ₱11,700 safe to spend until Dec 15 (revision plan, formula 7).
  KasyaCheck check(double price, {double safe = 11700}) =>
      KasyaCheck(costToday: price, safeCash: safe);

  test('14: 34% is Kasya, 77% Medyo kasya, 128% Hindi kasya', () {
    expect(check(4000).verdict, KasyaVerdict.kasya);
    expect(check(4000).percentUsed, 34);
    expect(check(9000).verdict, KasyaVerdict.medyoKasya);
    expect(check(9000).percentUsed, 77);
    expect(check(15000).verdict, KasyaVerdict.hindiKasya);
    expect(check(15000).percentUsed, 128);
  });

  test('exactly half is still Kasya and exactly all is Medyo kasya', () {
    expect(check(5850).verdict, KasyaVerdict.kasya);
    expect(check(11700).verdict, KasyaVerdict.medyoKasya);
  });

  test('nothing safe to spend is Hindi kasya', () {
    expect(check(10, safe: 0).verdict, KasyaVerdict.hindiKasya);
    expect(check(10, safe: -500).verdict, KasyaVerdict.hindiKasya);
    expect(check(10, safe: 0).percentUsed, isNull);
  });

  test(
    'with the phone goal active a ₱13,000 item is Hindi kasya; paused, Medyo kasya',
    () {
      expect(check(13000).verdict, KasyaVerdict.hindiKasya);
      expect(check(13000).percentUsed, 111);
      expect(check(13000, safe: 13500).verdict, KasyaVerdict.medyoKasya);
      expect(check(13000, safe: 13500).percentUsed, 96);
    },
  );

  test('15: a ₱2,360 installment uses 20% and fits the ₱8,900 room: Kasya', () {
    final first = check(2360);
    expect(first.percentUsed, 20);
    expect(
      lowerVerdict(first.verdict, roomVerdict(2360, 8900)),
      KasyaVerdict.kasya,
    );
  });

  test(
    '16: a monthly payment uses the same limits against the free money each month',
    () {
      // Free money each month: ₱8,900.
      // Up to half (₱4,450) is Kasya.
      expect(roomVerdict(4450, 8900), KasyaVerdict.kasya);
      // Over half, up to all of it, is Medyo kasya: 5,000 ÷ 8,900 = 56%.
      expect(roomVerdict(5000, 8900), KasyaVerdict.medyoKasya);
      expect(roomVerdict(8900, 8900), KasyaVerdict.medyoKasya);
      // More than all of it is Hindi kasya.
      expect(roomVerdict(9500, 8900), KasyaVerdict.hindiKasya);
      // Nothing free is Hindi kasya.
      expect(roomVerdict(100, 0), KasyaVerdict.hindiKasya);
      expect(roomVerdict(100, -500), KasyaVerdict.hindiKasya);
    },
  );

  test('16: the final answer is the lower of the two checks', () {
    final first = check(9500);
    expect(first.percentUsed, 81);
    expect(first.verdict, KasyaVerdict.medyoKasya);
    expect(
      lowerVerdict(first.verdict, roomVerdict(9500, 8900)),
      KasyaVerdict.hindiKasya,
    );
    // A bigger first-payment problem is not hidden by a roomy month.
    expect(
      lowerVerdict(first.verdict, roomVerdict(1000, 80000)),
      KasyaVerdict.medyoKasya,
    );
  });
}
