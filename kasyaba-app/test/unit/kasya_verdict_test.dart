import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/kasya_verdict.dart';

KasyaCheck _check(double cost, {double safe = 1000, double buffer = 0}) =>
    KasyaCheck(
      costToday: cost,
      safeCash: safe,
      daysUntilPayday: 14,
      safetyBuffer: buffer,
    );

void main() {
  test('verdict boundaries at 50% and 100% of safe cash', () {
    expect(_check(500).verdict, KasyaVerdict.kasya);
    expect(_check(500.01).verdict, KasyaVerdict.medyoKasya);
    expect(_check(1000).verdict, KasyaVerdict.medyoKasya);
    expect(_check(1000.01).verdict, KasyaVerdict.hindiKasya);
  });

  test('matches the Figma sample numbers', () {
    const check = KasyaCheck(
      costToday: 50000,
      safeCash: 84945.28,
      daysUntilPayday: 14,
    );
    expect(check.verdict, KasyaVerdict.medyoKasya);
    expect((check.shareUsed! * 100).round(), 59);
    expect(check.safeCashLeft, closeTo(34945.28, 0.001));
    expect(check.safePerDayAfter, closeTo(2496.09, 0.005));
  });

  test('no or negative safe cash is Hindi kasya with the full shortfall', () {
    final check = _check(90, safe: -200);
    expect(check.verdict, KasyaVerdict.hindiKasya);
    expect(check.shareUsed, isNull);
    expect(check.shortBy, 90);
    expect(check.safeCashLeft, 0);
  });

  test('warns only when an affordable purchase dips into the buffer', () {
    expect(_check(400, buffer: 700).dipsIntoBuffer, isTrue);
    expect(_check(200, buffer: 700).dipsIntoBuffer, isFalse);
    expect(_check(1200, buffer: 700).dipsIntoBuffer, isFalse);
    expect(_check(400).dipsIntoBuffer, isFalse);
  });
}
