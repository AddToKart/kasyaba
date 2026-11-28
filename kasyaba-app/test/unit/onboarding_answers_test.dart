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
  test('writes schedules the payday calculation understands', () {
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

  test('weekly pay counts from the real payday', () {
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

  test('two-week pay counts from the real payday', () {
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

  test('converts each answer to the monthly amount that is saved', () {
    expect(monthlyAmount(25000, PayFrequency.twiceAMonth), 25000);
    expect(monthlyAmount(1200, PayFrequency.weekly), 5200);
    expect(monthlyAmount(1200, PayFrequency.every2Weeks), 2600);
    expect(amountPerPayday(25000, PayFrequency.twiceAMonth), 12500);
    expect(amountPerPayday(1200, PayFrequency.weekly), 1200);
  });
}
