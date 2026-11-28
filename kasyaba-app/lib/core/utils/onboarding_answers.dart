import 'package:intl/intl.dart';

/// How the user's money comes in.
enum IncomeType { salary, allowance, other }

/// What the pay is called on screen: students get an allowance, not a salary.
String incomeWord(String? incomeType) =>
    incomeType == 'allowance' ? 'allowance' : 'salary';

/// Values match the frequencies already used by Settings and the server.
enum PayFrequency {
  monthly('monthly', 'Monthly'),
  twiceAMonth('semi-monthly', 'Twice a month'),
  every2Weeks('bi-weekly', 'Every 2 weeks'),
  weekly('weekly', 'Weekly');

  const PayFrequency(this.value, this.label);

  final String value;
  final String label;

  /// Counted from a date rather than from days of the month.
  bool get usesDate => this == every2Weeks || this == weekly;
}

String ordinalDay(int day) {
  final suffix = switch (day % 100) {
    11 || 12 || 13 => 'th',
    _ => switch (day % 10) {
      1 => 'st',
      2 => 'nd',
      3 => 'rd',
      _ => 'th',
    },
  };
  return '$day$suffix';
}

/// The `paydaySchedule` string saved to the profile.
///
/// Day-of-month schedules look like `15th & 30th`. Weekly and two-week
/// schedules store a known payday as `from 2026-11-17`.
String buildPaydaySchedule({
  required PayFrequency frequency,
  required int firstDay,
  required int secondDay,
  required DateTime nextDate,
}) {
  if (frequency.usesDate) {
    return 'from ${DateFormat('yyyy-MM-dd').format(nextDate)}';
  }
  if (frequency == PayFrequency.monthly) return ordinalDay(firstDay);
  final days = [firstDay, secondDay]..sort();
  return '${ordinalDay(days[0])} & ${ordinalDay(days[1])}';
}

/// The server and safe-to-spend math treat salary as a monthly figure.
double monthlyAmount(double amount, PayFrequency frequency) =>
    switch (frequency) {
      PayFrequency.weekly => amount * 52 / 12,
      PayFrequency.every2Weeks => amount * 26 / 12,
      PayFrequency.monthly || PayFrequency.twiceAMonth => amount,
    };

/// What arrives on one payday, given what the user typed.
double amountPerPayday(double amount, PayFrequency frequency) =>
    frequency == PayFrequency.twiceAMonth ? amount / 2 : amount;
