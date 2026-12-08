import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/core/utils/onboarding_answers.dart';

String _schedule(PayFrequency frequency, {int first = 15, int second = 30}) =>
    buildPaydaySchedule(
      frequency: frequency,
      firstDay: first,
      secondDay: second,
      nextDate: DateTime(2026, 11, 17),
    );

DateTime _next(DateTime now, String frequency, String schedule) =>
    computeNextPayday(now, frequency: frequency, schedule: schedule);

void main() {
  test('writes schedules the pay calculation understands', () {
    expect(_schedule(PayFrequency.twiceAMonth, first: 30), '30th & 30th');
    expect(
      _schedule(PayFrequency.twiceAMonth, first: 20, second: 5),
      '5th & 20th',
    );
    expect(_schedule(PayFrequency.monthly, first: 1), '1st');
    expect(_schedule(PayFrequency.weekly), 'from 2026-11-17');
    expect(ordinalDay(11), '11th');
    expect(ordinalDay(22), '22nd');
  });

  test('weekly pay counts from the real pay', () {
    const schedule = 'from 2026-11-17';
    expect(
      _next(DateTime(2026, 11, 12), 'weekly', schedule),
      DateTime(2026, 11, 17),
    );
    // On payday itself, the next one is a week later.
    expect(
      _next(DateTime(2026, 11, 17), 'weekly', schedule),
      DateTime(2026, 11, 24),
    );
    expect(
      _next(DateTime(2026, 12, 3), 'weekly', schedule),
      DateTime(2026, 12, 8),
    );
  });

  test('two-week pay counts from the real pay', () {
    expect(
      _next(DateTime(2026, 11, 20), 'bi-weekly', 'from 2026-11-17'),
      DateTime(2026, 12, 1),
    );
  });

  test('schedules without a date behave as before', () {
    expect(
      _next(DateTime(2026, 11, 12), 'weekly', '15th & 30th'),
      DateTime(2026, 11, 19),
    );
    expect(
      _next(DateTime(2026, 11, 12), 'semi-monthly', '15th & 30th'),
      DateTime(2026, 11, 15),
    );
    // A dated schedule left over after switching to monthly keeps its day.
    expect(
      _next(DateTime(2026, 11, 20), 'monthly', 'from 2026-11-17'),
      DateTime(2026, 12, 17),
    );
  });

  test('9: the Profile reads "₱20,000 every 15th and 30th"', () {
    expect(
      describePay(20000, 'semi-monthly', '15th & 30th'),
      '₱20,000 every 15th and 30th',
    );
    expect(
      describePay(100000, 'bi-weekly', 'from 2026-12-06'),
      '₱100,000 every other Sunday',
    );
    expect(describePay(30000, 'monthly', '30th'), '₱30,000 every 30th');
    expect(
      describePay(3600, 'daily', 'from 2026-12-12'),
      '₱3,600 every Saturday',
    );
  });

  test(
    '8: daily pay is the daily rate × workdays, paid on the next Saturday',
    () {
      expect(dailyPayPerPayout(600, 6), 3600);
      // Today is Saturday Dec 5, so the next Saturday is Dec 12.
      expect(
        nextWeekday(DateTime(2026, 12, 5), DateTime.saturday),
        DateTime(2026, 12, 12),
      );
      expect(
        nextWeekday(DateTime(2026, 12, 3), DateTime.saturday),
        DateTime(2026, 12, 5),
      );
    },
  );

  test('reads the saved frequency back into the four answers', () {
    expect(
      PaySchedule.of(PayFrequency.parse('bi-weekly')!),
      PaySchedule.twiceAMonth,
    );
    expect(
      PaySchedule.of(PayFrequency.parse('semi-monthly')!),
      PaySchedule.twiceAMonth,
    );
    expect(PayFrequency.parse('biweekly'), PayFrequency.every2Weeks);
    expect(PaySchedule.values.map((s) => s.label), [
      'Daily (arawan)',
      'Weekly',
      'Twice a month (kinsenas)',
      'Monthly',
    ]);
  });

  test('a student chooses only Daily, Weekly or Monthly', () {
    expect(paySchedulesFor('allowance'), [
      PaySchedule.daily,
      PaySchedule.weekly,
      PaySchedule.monthly,
    ]);
    expect(
      paySchedulesFor('allowance').map(
        (s) => payScheduleLabel(s, isStudent: true),
      ),
      ['Daily', 'Weekly', 'Monthly'],
    );
    // Everyone else keeps all four, with the usual words.
    for (final type in ['salary', 'other', null]) {
      expect(paySchedulesFor(type), PaySchedule.values);
    }
    expect(
      payScheduleLabel(PaySchedule.twiceAMonth, isStudent: false),
      'Twice a month (kinsenas)',
    );
  });
}
