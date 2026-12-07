import '../providers/api_providers.dart';
import 'deterministic_math.dart';

/// The same pattern the server uses for an income that is the regular pay
/// itself, so a planned "Salary" is not counted on top of the paycheck.
final RegExp kPaySourcePattern = RegExp(
  r'salary|payday|pay ?check|allowance|sweldo',
  caseSensitive: false,
);

/// One amount of money that is expected: a payday, or extra money such as a
/// 13th month pay that the user planned.
class IncomingItem {
  final DateTime date;
  final double amount;
  final String title;

  /// Extra money the user planned, as opposed to the regular pay.
  final bool isExtra;

  const IncomingItem({
    required this.date,
    required this.amount,
    required this.title,
    this.isExtra = false,
  });
}

/// What is coming in, in date order, and where the pay cycle stands.
class MoneyComing {
  /// Regular paydays and planned extra money, soonest first.
  final List<IncomingItem> items;

  /// The payday just behind us, and the one ahead. Null without a pay setup.
  final DateTime? lastPay;
  final DateTime? nextPay;
  final double payAmount;
  final String payTitle;

  const MoneyComing({
    required this.items,
    required this.lastPay,
    required this.nextPay,
    required this.payAmount,
    required this.payTitle,
  });

  bool get isEmpty => items.isEmpty;

  /// The regular payday that is next.
  IncomingItem? get nextPayItem {
    for (final item in items) {
      if (!item.isExtra) return item;
    }
    return null;
  }

  /// Whatever is expected after [first].
  IncomingItem? after(IncomingItem first) {
    for (final item in items) {
      if (!identical(item, first)) return item;
    }
    return null;
  }

  /// Days from [today] to the next payday, at least 1.
  int daysLeft(DateTime today) {
    final next = nextPay;
    if (next == null) return 0;
    final days = DateTime(
      next.year,
      next.month,
      next.day,
    ).difference(DateTime(today.year, today.month, today.day)).inDays;
    return days < 1 ? 1 : days;
  }

  /// How far through the cycle between the last and the next payday, 0 to 1.
  double progress(DateTime today) {
    final last = lastPay;
    final next = nextPay;
    if (last == null || next == null) return 0;
    final span = next.difference(last).inDays;
    if (span <= 0) return 0;
    final done = DateTime(
      today.year,
      today.month,
      today.day,
    ).difference(last).inDays;
    return (done / span).clamp(0.0, 1.0);
  }
}

DateTime _day(DateTime date) => DateTime(date.year, date.month, date.day);

/// The payday on or before [today]: the latest day whose next payday is itself.
DateTime? previousPayday(
  DateTime today, {
  required String? frequency,
  required String? schedule,
}) {
  final start = _day(today);
  for (var back = 0; back <= 70; back++) {
    final day = DateTime(start.year, start.month, start.day - back);
    final before = DateTime(day.year, day.month, day.day - 1);
    final next = computeNextPayday(
      before,
      frequency: frequency,
      schedule: schedule,
    );
    if (_day(next) == day) return day;
  }
  return null;
}

/// Works out the list behind "Money coming in" from the pay setup and the
/// extra income the user planned. [limit] is how many items to keep.
MoneyComing computeMoneyComing({
  required DateTime today,
  required UserProfile? profile,
  required List<TransactionEntry> planned,
  int limit = 5,
}) {
  final day = _day(today);
  final pay = profile?.salaryAmount ?? 0;
  final hasPay = pay > 0;
  final payTitle = switch (profile?.incomeType) {
    'allowance' => 'Allowance',
    'other' => 'Money received',
    _ => 'Salary',
  };

  final items = <IncomingItem>[];
  DateTime? lastPay;
  DateTime? nextPay;
  if (hasPay) {
    final frequency = profile?.paydayFrequency;
    final schedule = profile?.paydaySchedule;
    final paydays = paydaysBetween(
      day,
      DateTime(day.year, day.month, day.day + 190),
      frequency: frequency,
      schedule: schedule,
    ).take(limit);
    for (final payday in paydays) {
      items.add(IncomingItem(date: payday, amount: pay, title: payTitle));
    }
    nextPay = items.isEmpty ? null : items.first.date;
    lastPay = previousPayday(day, frequency: frequency, schedule: schedule);
  }

  for (final entry in planned) {
    if (entry.isExpense || entry.type != 'income') continue;
    if (entry.status != 'planned' || entry.amount <= 0) continue;
    if (_day(entry.date).isBefore(day)) continue;
    // With pay set up, a planned "salary" is the paycheck already counted.
    if (hasPay && kPaySourcePattern.hasMatch(entry.title)) continue;
    items.add(
      IncomingItem(
        date: _day(entry.date),
        amount: entry.amount,
        title: entry.title.trim().isEmpty ? 'Extra income' : entry.title.trim(),
        isExtra: true,
      ),
    );
  }

  // Soonest first; on the same day the regular pay comes before extras.
  items.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    if (byDate != 0) return byDate;
    return (a.isExtra ? 1 : 0).compareTo(b.isExtra ? 1 : 0);
  });

  return MoneyComing(
    items: items.take(limit).toList(),
    lastPay: lastPay,
    nextPay: nextPay,
    payAmount: pay,
    payTitle: payTitle,
  );
}
