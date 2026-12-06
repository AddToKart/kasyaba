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
    '16: ₱9,500 a month is 81% Medyo kasya, but bigger than the room: Hindi kasya',
    () {
      final first = check(9500);
      expect(first.percentUsed, 81);
      expect(first.verdict, KasyaVerdict.medyoKasya);
      expect(roomVerdict(9500, 8900), KasyaVerdict.hindiKasya);
      expect(
        lowerVerdict(first.verdict, roomVerdict(9500, 8900)),
        KasyaVerdict.hindiKasya,
      );
    },
  );

  test('warns when what is left drops below the safety buffer', () {
    expect(
      const KasyaCheck(
        costToday: 4000,
        safeCash: 11700,
        safetyBuffer: 8000,
      ).dipsIntoBuffer,
      isTrue,
    );
    expect(
      const KasyaCheck(
        costToday: 4000,
        safeCash: 11700,
        safetyBuffer: 5000,
      ).dipsIntoBuffer,
      isFalse,
    );
  });
}
