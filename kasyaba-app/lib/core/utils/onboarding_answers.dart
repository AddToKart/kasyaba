import 'package:intl/intl.dart';

import 'currency_formatter.dart';

/// How the user's money comes in.
enum IncomeType { salary, allowance, other }

/// What the pay is called on screen: students get an allowance, not a salary.
String incomeWord(String? incomeType) =>
    incomeType == 'allowance' ? 'allowance' : 'salary';

/// How the user is paid. [value] is what the server stores.
///
/// "Twice a month (kinsenas)" is one choice on screen, then asks whether pay
/// comes on fixed dates or every 2 weeks: every 2 weeks gives 26 paydays a
/// year, not 24, so the two are kept apart underneath.
enum PayFrequency {
  daily('daily', 'Daily (arawan)'),
  weekly('weekly', 'Weekly'),
  twiceAMonth('semi-monthly', 'Fixed dates (15 & 30)'),
  every2Weeks('bi-weekly', 'Every 2 weeks (same weekday)'),
  monthly('monthly', 'Monthly');

  const PayFrequency(this.value, this.label);

  final String value;
  final String label;

  /// Counted from a date rather than from days of the month.
  bool get usesDate => this == daily || this == weekly || this == every2Weeks;

  /// Shown under "Twice a month (kinsenas)".
  bool get isTwiceAMonth => this == twiceAMonth || this == every2Weeks;

  static PayFrequency? parse(String? value) {
    final normalized = (value ?? '').trim().toLowerCase();
    if (normalized == 'biweekly') return PayFrequency.every2Weeks;
    for (final frequency in PayFrequency.values) {
      if (frequency.value == normalized) return frequency;
    }
    return null;
  }
}

/// The four answers to "How do you usually get paid?", in this order.
enum PaySchedule {
  daily('Daily (arawan)'),
  weekly('Weekly'),
  twiceAMonth('Twice a month (kinsenas)'),
  monthly('Monthly');

  const PaySchedule(this.label);

  final String label;

  static PaySchedule of(PayFrequency frequency) => switch (frequency) {
    PayFrequency.daily => PaySchedule.daily,
    PayFrequency.weekly => PaySchedule.weekly,
    PayFrequency.twiceAMonth ||
    PayFrequency.every2Weeks => PaySchedule.twiceAMonth,
    PayFrequency.monthly => PaySchedule.monthly,
  };
}

/// The ways to get money that a person can choose from. A student gets an
/// allowance every day, every week or every month, so there is no twice a
/// month (kinsenas) for them.
List<PaySchedule> paySchedulesFor(String? incomeType) => incomeType == 'allowance'
    ? const [PaySchedule.daily, PaySchedule.weekly, PaySchedule.monthly]
    : PaySchedule.values;

/// The words on a schedule choice. Students see plain Daily, Weekly, Monthly.
String payScheduleLabel(PaySchedule schedule, {required bool isStudent}) =>
    isStudent
    ? switch (schedule) {
        PaySchedule.daily => 'Daily',
        PaySchedule.weekly => 'Weekly',
        PaySchedule.twiceAMonth => 'Twice a month',
        PaySchedule.monthly => 'Monthly',
      }
    : schedule.label;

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

/// Weekday names in [DateTime.weekday] order (Monday is 1).
const List<String> weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// The first [weekday] strictly after [today]. Paydays always come after today.
DateTime nextWeekday(DateTime today, int weekday) {
  final day = DateTime(today.year, today.month, today.day);
  final ahead = (weekday - day.weekday + 7) % 7;
  return DateTime(day.year, day.month, day.day + (ahead == 0 ? 7 : ahead));
}

/// Daily (arawan) pay asks only for the rate. It is counted as 6 working days
/// a week, paid every Saturday.
const int kDailyWorkdays = 6;
const int kDailyPayoutWeekday = DateTime.saturday;

/// Pay per payout for daily (arawan) work: daily rate × workdays per week,
/// paid once a week.
double dailyPayPerPayout(double dailyRate, int workdaysPerWeek) =>
    (dailyRate * workdaysPerWeek).roundToDouble();

/// The `paydaySchedule` string saved to the profile.
///
/// Day-of-month schedules look like `15th & 30th`. Daily and weekly pay save
/// the next payout date, and every-2-weeks pay the last payday, as
/// `from 2026-11-17`; paydays are then counted 7 or 14 days from it.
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

/// When pay arrives, in words: "every 15th and 30th", "every Saturday",
/// "every other Friday" or "every 30th".
String describePaydays(String? frequency, String? schedule) {
  final sched = (schedule ?? '').trim();
  final anchor = DateTime.tryParse(
    RegExp(r'^from (\d{4}-\d{2}-\d{2})$').firstMatch(sched)?.group(1) ?? '',
  );
  final weekday = anchor == null ? null : weekdayNames[anchor.weekday - 1];
  switch (PayFrequency.parse(frequency)) {
    case PayFrequency.daily:
    case PayFrequency.weekly:
      return weekday == null ? 'every week' : 'every $weekday';
    case PayFrequency.every2Weeks:
      return weekday == null ? 'every 2 weeks' : 'every other $weekday';
    case PayFrequency.monthly:
      final day = anchor?.day ?? _days(sched).firstOrNull;
      return day == null ? 'every month' : 'every ${ordinalDay(day)}';
    case PayFrequency.twiceAMonth:
    case null:
      if (sched.toLowerCase().contains('end')) {
        final first = _days(sched).firstOrNull ?? 15;
        return 'every ${ordinalDay(first)} and end of month';
      }
      final days = _days(sched);
      if (days.length >= 2) {
        return 'every ${ordinalDay(days[0])} and ${ordinalDay(days[1])}';
      }
      if (days.length == 1) return 'every ${ordinalDay(days[0])}';
      return 'every 15th and 30th';
  }
}

List<int> _days(String schedule) =>
    RegExp(r'\d{1,2}')
        .allMatches(schedule)
        .map((m) => int.parse(m.group(0)!))
        .where((d) => d >= 1 && d <= 31)
        .toSet()
        .toList()
      ..sort();

/// The pay as the user entered it: "₱20,000 every 15th and 30th".
String describePay(double payPerPayout, String? frequency, String? schedule) =>
    '${CurrencyFormatter.format(payPerPayout)} '
    '${describePaydays(frequency, schedule)}';
