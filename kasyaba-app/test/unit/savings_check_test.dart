import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/savings_check.dart';

void main() {
  test('counts the paydays up to and including a date', () {
    final today = DateTime(2026, 12, 10);
    expect(paydaysThrough(today, today, 30), 0);
    expect(paydaysThrough(today, DateTime(2026, 12, 29), 30), 0);
    expect(paydaysThrough(today, DateTime(2026, 12, 30), 30), 1);
    expect(paydaysThrough(today, DateTime(2027, 2, 28), 30), 3);
  });

  test('a payday that is today is not counted again', () {
    final payday = DateTime(2026, 12, 30);
    expect(paydaysThrough(payday, payday, 30), 0);
  });

  test('Savings on a later day adds a share per payday, less planned', () {
    const outlook = SavingsOutlook(
      now: 25000.10,
      planned: 1000.05,
      monthly: 20000,
      paydays: 2,
    );
    expect(outlook.available, 64000.05);
    expect(outlook.morePaydaysFor(64000.05), 0);
    expect(outlook.morePaydaysFor(64000.06), 1);
    expect(outlook.morePaydaysFor(104000.06), 3);
  });

  test('with nothing going into Savings there is no later date', () {
    const outlook = SavingsOutlook(
      now: 100,
      planned: 0,
      monthly: 0,
      paydays: 0,
    );
    expect(outlook.morePaydaysFor(101), isNull);
    expect(outlook.morePaydaysFor(100), 0);
  });

  test('a payment plan stops counting after its last payment', () {
    final today = DateTime(2026, 12, 10);
    // Payday the 30th, today Dec 10. ₱2,000 a month until Feb 15, so the
    // paydays of Dec 30 and Jan 30 still pay it; Feb 28 and Mar 30 do not.
    final plans = [(amount: 2000.0, endsOn: DateTime.utc(2027, 2, 15))];
    expect(freedByEndedPlans(today, DateTime(2027, 1, 30), 30, plans), 0);
    expect(freedByEndedPlans(today, DateTime(2027, 3, 30), 30, plans), 4000);
    // A bill with no end keeps being paid.
    expect(
      freedByEndedPlans(today, DateTime(2027, 3, 30), 30, [
        (amount: 2000.0, endsOn: null),
      ]),
      0,
    );
    const outlook = SavingsOutlook(
      now: 1000,
      planned: 0,
      monthly: 8000,
      paydays: 4,
      freed: 4000,
    );
    expect(outlook.available, 37000);
  });

  test('the date is that many paydays further on', () {
    expect(paydayAfter(DateTime(2026, 12, 10), 31, 3), DateTime(2027, 2, 28));
  });
}
