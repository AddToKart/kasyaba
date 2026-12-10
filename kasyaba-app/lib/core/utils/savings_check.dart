// What a purchase can draw on: the Savings part, never the money for bills.

import 'split_math.dart';

/// How many paydays fall after [today], up to and including [date].
int paydaysThrough(DateTime today, DateTime date, int payday) {
  var count = 0;
  var next = nextPaydayOn(today, payday);
  while (!next.isAfter(date)) {
    count++;
    next = nextPaydayOn(next, payday);
  }
  return count;
}

/// What plans that end before a coming payday give back to Savings, over every
/// payday after [today] up to and including [date].
double freedByEndedPlans(
  DateTime today,
  DateTime date,
  int payday,
  Iterable<({double amount, DateTime? endsOn})> plans,
) {
  var centavos = 0;
  var next = nextPaydayOn(today, payday);
  while (!next.isAfter(date)) {
    for (final plan in plans) {
      final ends = plan.endsOn;
      if (ends != null &&
          DateTime(ends.year, ends.month, ends.day).isBefore(next)) {
        centavos += (plan.amount * 100).round();
      }
    }
    next = nextPaydayOn(next, payday);
  }
  return centavos / 100;
}

/// Savings on the day of a purchase.
class SavingsOutlook {
  const SavingsOutlook({
    required this.now,
    required this.planned,
    required this.monthly,
    required this.paydays,
    this.freed = 0,
  });

  /// In Savings today, less bills already due from it.
  final double now;

  /// Purchases already planned from Savings.
  final double planned;

  /// What goes to Savings each payday.
  final double monthly;

  /// Paydays between today and the purchase.
  final int paydays;

  /// Monthly payments that will have ended by then, added back.
  final double freed;

  double get available =>
      (_centavos(now) -
          _centavos(planned) +
          paydays * _centavos(monthly) +
          _centavos(freed)) /
      100;

  /// More paydays needed after the purchase date before [cost] is covered:
  /// 0 when it already is, null when nothing is going into Savings.
  int? morePaydaysFor(double cost) {
    final short = _centavos(cost) - _centavos(available);
    if (short <= 0) return 0;
    final each = _centavos(monthly);
    return each <= 0 ? null : (short + each - 1) ~/ each;
  }

  static int _centavos(double pesos) => (pesos * 100).round();
}

/// The date [more] paydays after the first one following [from].
DateTime paydayAfter(DateTime from, int payday, int more) {
  var date = from;
  for (var i = 0; i < more; i++) {
    date = nextPaydayOn(date, payday);
  }
  return date;
}
