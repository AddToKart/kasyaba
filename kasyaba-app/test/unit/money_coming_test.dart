import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/money_coming.dart';

UserProfile _profile({
  double? pay = 15000,
  String frequency = 'semi-monthly',
  String schedule = '15th & 30th',
  String? incomeType,
}) => UserProfile(
  id: 'u',
  email: 'e',
  salaryAmount: pay,
  paydayFrequency: frequency,
  paydaySchedule: schedule,
  incomeType: incomeType,
);

TransactionEntry _extra(String title, double amount, DateTime date) =>
    TransactionEntry(
      id: title,
      title: title,
      amount: amount,
      isExpense: false,
      date: date,
      categoryName: 'Income',
      type: 'income',
      status: 'planned',
    );

void main() {
  final today = DateTime(2026, 12, 7);

  test('the next paydays follow the schedule, with the amount per payout', () {
    final coming = computeMoneyComing(
      today: today,
      profile: _profile(),
      planned: const [],
    );
    expect(coming.items.map((i) => i.date), [
      DateTime(2026, 12, 15),
      DateTime(2026, 12, 30),
      DateTime(2027, 1, 15),
      DateTime(2027, 1, 30),
      DateTime(2027, 2, 15),
    ]);
    expect(coming.items.every((i) => i.amount == 15000), isTrue);
    expect(coming.nextPay, DateTime(2026, 12, 15));
    expect(coming.payTitle, 'Salary');
    expect(coming.daysLeft(today), 8);
  });

  test('the last pay is the payday behind us, and the bar sits between', () {
    final coming = computeMoneyComing(
      today: today,
      profile: _profile(),
      planned: const [],
    );
    expect(coming.lastPay, DateTime(2026, 11, 30));
    // 7 of the 15 days between Nov 30 and Dec 15.
    expect(coming.progress(today), closeTo(7 / 15, 1e-9));
  });

  test('on payday itself, today is the last pay and the next is ahead', () {
    final onPayday = DateTime(2026, 12, 15);
    final coming = computeMoneyComing(
      today: onPayday,
      profile: _profile(),
      planned: const [],
    );
    expect(coming.lastPay, onPayday);
    expect(coming.nextPay, DateTime(2026, 12, 30));
    expect(coming.progress(onPayday), 0);
  });

  test('weekly pay counts from its known payday', () {
    final coming = computeMoneyComing(
      today: today, // a Monday
      profile: _profile(
        pay: 3600,
        frequency: 'weekly',
        schedule: 'from 2026-12-05',
      ),
      planned: const [],
    );
    expect(coming.items.first.date, DateTime(2026, 12, 12));
    expect(coming.lastPay, DateTime(2026, 12, 5));
  });

  test('planned extra money sits in date order beside the pay', () {
    final coming = computeMoneyComing(
      today: today,
      profile: _profile(),
      planned: [_extra('13th month pay', 30000, DateTime(2026, 12, 24))],
    );
    expect(coming.items.map((i) => i.title), [
      'Salary',
      '13th month pay',
      'Salary',
      'Salary',
      'Salary',
    ]);
    final extra = coming.items[1];
    expect(extra.isExtra, isTrue);
    expect(extra.amount, 30000);
    expect(coming.nextPayItem!.date, DateTime(2026, 12, 15));
  });

  test('a planned salary is the paycheck already counted, not extra', () {
    final coming = computeMoneyComing(
      today: today,
      profile: _profile(),
      planned: [_extra('Salary', 15000, DateTime(2026, 12, 15))],
    );
    expect(coming.items.where((i) => i.isExtra), isEmpty);
  });

  test('past, expense and unplanned entries are ignored', () {
    final coming = computeMoneyComing(
      today: today,
      profile: _profile(),
      planned: [
        _extra('Old bonus', 500, DateTime(2026, 12, 1)),
        TransactionEntry(
          id: 'x',
          title: 'Spend',
          amount: 100,
          isExpense: true,
          date: DateTime(2026, 12, 20),
          categoryName: 'Food',
          status: 'planned',
        ),
        _extra('Posted', 100, DateTime(2026, 12, 20)).copyWith(status: 'posted'),
      ],
    );
    expect(coming.items.where((i) => i.isExtra), isEmpty);
  });

  test('without a pay setup only planned extra money is listed', () {
    final coming = computeMoneyComing(
      today: today,
      profile: _profile(pay: null),
      planned: [_extra('Salary', 15000, DateTime(2026, 12, 20))],
    );
    // With no pay, a planned salary is real expected money.
    expect(coming.items.single.title, 'Salary');
    expect(coming.nextPay, isNull);
    expect(coming.lastPay, isNull);
    expect(computeMoneyComing(today: today, profile: _profile(pay: null), planned: const []).isEmpty, isTrue);
  });

  test('students and others get their own word for the pay', () {
    String title(String? type) => computeMoneyComing(
      today: today,
      profile: _profile(incomeType: type),
      planned: const [],
    ).payTitle;
    expect(title('allowance'), 'Allowance');
    expect(title('other'), 'Money received');
    expect(title('salary'), 'Salary');
  });
}
