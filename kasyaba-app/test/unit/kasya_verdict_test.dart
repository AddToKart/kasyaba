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

  group('with the months after payday', () {
    const kasya = KasyaVerdict.kasya;
    const medyo = KasyaVerdict.medyoKasya;
    const hindi = KasyaVerdict.hindiKasya;

    test('a purchase that does not fit them is Hindi kasya', () {
      expect(overallVerdict(kasya, LaterMonths.doNotFit), hindi);
      expect(overallVerdict(medyo, LaterMonths.doNotFit), hindi);
    });

    test('one that fits them keeps the answer until payday', () {
      expect(overallVerdict(kasya, LaterMonths.fits), kasya);
      expect(overallVerdict(medyo, LaterMonths.fits), medyo);
    });

    test('no answer is given while they are being checked', () {
      expect(overallVerdict(kasya, LaterMonths.checking), isNull);
      expect(overallVerdict(medyo, LaterMonths.checking), isNull);
    });

    test('when they cannot be checked, the answer until payday stands', () {
      expect(overallVerdict(kasya, LaterMonths.unknown), kasya);
    });

    test('Hindi kasya until payday stays Hindi kasya', () {
      for (final later in LaterMonths.values) {
        expect(overallVerdict(hindi, later), hindi, reason: later.name);
      }
    });
  });

  test('warns only when an affordable purchase dips into the buffer', () {
    expect(_check(400, buffer: 700).dipsIntoBuffer, isTrue);
    expect(_check(200, buffer: 700).dipsIntoBuffer, isFalse);
    expect(_check(1200, buffer: 700).dipsIntoBuffer, isFalse);
    expect(_check(400).dipsIntoBuffer, isFalse);
  });
}
