import 'package:intl/intl.dart';

import 'currency_formatter.dart';
import 'deterministic_math.dart';
import 'onboarding_answers.dart';

/// "Employee", "Student" or "Prefer not to say". Null when never answered.
String? incomeTypeLabel(String? incomeType) => switch (incomeType) {
  'salary' => 'Employee',
  'allowance' => 'Student',
  'other' => 'Prefer not to say',
  _ => null,
};

/// What the pay is called: Salary, Allowance, or Money received.
String payNoun(String? incomeType) => switch (incomeType) {
  'allowance' => 'Allowance',
  'other' => 'Money received',
  _ => 'Salary',
};

/// The days in a saved schedule such as "15th & 30th", as numbers.
List<int> scheduleDays(String? schedule) =>
    RegExp(r'\d{1,2}')
        .allMatches(schedule ?? '')
        .map((m) => int.parse(m.group(0)!))
        .where((d) => d >= 1 && d <= 31)
        .toSet()
        .toList()
      ..sort();

/// The weekday (Monday is 1) in a saved "from 2026-11-17" schedule.
int? scheduleWeekday(String? schedule) {
  final match = RegExp(
    r'^from (\d{4}-\d{2}-\d{2})$',
  ).firstMatch((schedule ?? '').trim());
  return DateTime.tryParse(match?.group(1) ?? '')?.weekday;
}

/// The salary in plain words: "₱15,000, 2 times a month (15th and 30th)".
/// Null when no salary was set.
String? describeSalary({
  required double? salary,
  required double? dailyRate,
  required String? frequency,
  required String? schedule,
}) {
  if (salary == null || salary <= 0) return null;
  final freq = PayFrequency.parse(frequency);
  final days = scheduleDays(schedule);
  final weekday = scheduleWeekday(schedule);
  final amount = CurrencyFormatter.format(salary);
  switch (freq) {
    case PayFrequency.daily:
      final rate = dailyRate ?? salary / kDailyWorkdays;
      return '${CurrencyFormatter.format(rate)} a day, paid every Saturday';
    case PayFrequency.weekly:
      return weekday == null
          ? '$amount every week'
          : '$amount every week (${weekdayNames[weekday - 1]})';
    case PayFrequency.every2Weeks:
      return '$amount every 2 weeks';
    case PayFrequency.monthly:
      return days.isEmpty
          ? '$amount once a month'
          : '$amount once a month (${ordinalDay(days.first)})';
    case PayFrequency.twiceAMonth:
    case null:
      if (days.length >= 2) {
        return '$amount, 2 times a month '
            '(${ordinalDay(days[0])} and ${ordinalDay(days[1])})';
      }
      return '$amount, 2 times a month';
  }
}

/// "Next: Tue, Dec 15" for the saved pay.
String nextPayText({
  required DateTime today,
  required String? frequency,
  required String? schedule,
}) {
  final next = computeNextPayday(today, frequency: frequency, schedule: schedule);
  return 'Next: ${DateFormat('EEE, MMM d').format(next)}';
}

/// "Cash, Banks, E-wallets · ₱17,750".
String describeMoney({
  required List<({String type, double balance})> accounts,
}) {
  final types = {for (final a in accounts) a.type};
  final kinds = [
    if (types.contains('cash')) 'Cash',
    if (types.contains('bank')) 'Banks',
    if (types.contains('ewallet')) 'E-wallets',
    if (types.any((t) => t != 'cash' && t != 'bank' && t != 'ewallet'))
      'Other',
  ];
  final total = accounts.fold<double>(0, (sum, a) => sum + a.balance);
  if (kinds.isEmpty) return 'Nothing added yet';
  return '${kinds.join(', ')} · ${CurrencyFormatter.format(total)}';
}
