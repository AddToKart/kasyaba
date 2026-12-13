// A pay that is not the planned pay: bills first, then the rest is shared.
// The same cases as the server's tests, so both sides cut a pay the same way.

import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/split_math.dart';

typedef _Part = ({String kind, double percent});

const List<_Part> _plan = [
  (kind: 'needs', percent: 65),
  (kind: 'savings', percent: 25),
  (kind: 'wants', percent: 10),
];

void main() {
  test('the planned pay is the planned split', () {
    expect(splitPay(100000, _plan, plannedPay: 100000), [65000, 25000, 10000]);
  });

  test('without a planned pay nothing changes', () {
    expect(splitPay(120000, _plan), [78000, 30000, 12000]);
  });

  test('a bigger pay keeps bills as planned and shares the rest 25 : 10', () {
    expect(splitPay(120000, _plan, plannedPay: 100000), [
      65000,
      39285.72,
      15714.28,
    ]);
  });

  test('a smaller pay pays the bills in full first', () {
    expect(splitPay(80000, _plan, plannedPay: 100000), [
      65000,
      10714.29,
      4285.71,
    ]);
  });

  test('a pay below the bills all goes to bills', () {
    expect(splitPay(50000, _plan, plannedPay: 100000), [50000, 0, 0]);
  });

  test('the extra goes to Savings when no other part has a percent', () {
    const onlyBills = <_Part>[
      (kind: 'needs', percent: 100),
      (kind: 'savings', percent: 0),
      (kind: 'wants', percent: 0),
    ];
    expect(splitPay(120000, onlyBills, plannedPay: 100000), [
      100000,
      20000,
      0,
    ]);
  });

  test('a custom part shares the extra too', () {
    const withCustom = <_Part>[
      (kind: 'needs', percent: 50),
      (kind: 'savings', percent: 20),
      (kind: 'wants', percent: 20),
      (kind: 'custom', percent: 10),
    ];
    expect(splitPay(70000, withCustom, plannedPay: 100000), [
      50000,
      8000,
      8000,
      4000,
    ]);
  });

  test('bills worked out to the centavo stay exact on another pay', () {
    // 24.69134% of 50,000 is ₱12,345.67 of bills, whatever the pay.
    const exact = <_Part>[
      (kind: 'needs', percent: 24.69134),
      (kind: 'savings', percent: 25),
      (kind: 'wants', percent: 50.3),
    ];
    final bigger = splitPay(60000, exact, plannedPay: 50000);
    expect(bigger[0], 12345.67);
    expect(
      bigger.fold<int>(0, (sum, a) => sum + (a * 100).round()),
      6000000,
    );
  });

  test('always adds up to the pay, bills never over plan, none negative', () {
    var seed = 24681357;
    int next() => seed = (seed * 1103515245 + 12345) & 0x7fffffff;
    for (var i = 0; i < 2000; i++) {
      final planned = (next() % 20000000 + 1) / 100;
      final pay = (next() % 30000000 + 1) / 100;
      final a = next() % 10001;
      final b = next() % (10001 - a);
      final set = <_Part>[
        (kind: 'needs', percent: a / 100),
        (kind: 'savings', percent: b / 100),
        (kind: 'wants', percent: (10000 - a - b) / 100),
      ];
      final parts = splitPay(pay, set, plannedPay: planned);
      expect(
        parts.fold<int>(0, (sum, p) => sum + (p * 100).round()),
        (pay * 100).round(),
      );
      final plannedBills = shareOf(planned, a / 100);
      expect(parts[0] <= (pay < plannedBills ? pay : plannedBills), isTrue);
      expect(parts.every((p) => p >= 0), isTrue);
    }
  });
}
