import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/goal_fit.dart';
import 'package:kasyaba/core/utils/savings_check.dart';

final _today = DateTime(2026, 12, 12);

SavingsGoal _goal(
  String name,
  double target,
  String date, {
  double saved = 0,
  GoalStatus status = GoalStatus.active,
}) => SavingsGoal(
  id: name,
  name: name,
  targetAmount: target,
  currentAmount: saved,
  targetDate: date,
  status: status,
);

/// ₱2,700 goes to Savings on the 30th of each month.
GoalFit _check(List<SavingsGoal> goals, {double now = 0}) => checkGoalFit(
  goals: goals,
  today: _today,
  payday: 30,
  outlookOn: (date) => SavingsOutlook(
    now: now,
    planned: 0,
    monthly: 2700,
    paydays: paydaysThrough(_today, date, 30),
  ),
);

void main() {
  test('₱50,000 in two pays does not fit', () {
    final short = _check([_goal('Phone', 50000, '2027-02-10')]).shortfall!;

    expect(short.date, DateTime(2027, 2, 10));
    expect(short.needed, 50000);
    expect(short.outlook.paydays, 2);
    expect(short.outlook.available, 5400);
    // 19 pays in all at ₱2,700.
    expect(short.outlook.paydays + short.outlook.morePaydaysFor(50000)!, 19);
  });

  test('money already in Savings counts', () {
    final fit = _check([_goal('Phone', 50000, '2027-02-10')], now: 44600);

    expect(fit.shortfall, isNull);
    expect(fit.order, isNull);
  });

  test('two goals that fit only one after the other', () {
    // Given latest first: the check sorts them by date.
    final fit = _check([
      _goal('B', 10000, '2027-05-30'),
      _goal('A', 5000, '2027-01-30'),
    ]);

    expect(fit.shortfall, isNull);
    expect([for (final g in fit.order!.goals) g.name], ['A', 'B']);
    expect(fit.order!.eachPay, [2500, 1666.67]);
  });

  test('two goals that do not fit together, though each would alone', () {
    final a = _goal('A', 5000, '2027-01-30');
    final b = _goal('B', 14000, '2027-05-30');
    expect(_check([a]).fits, isTrue);
    expect(_check([b]).fits, isTrue);

    final short = _check([a, b]).shortfall!;
    expect(short.date, DateTime(2027, 5, 30));
    expect(short.needed, 19000);
    expect(short.outlook.available, 16200);
  });

  test('an exact fit is a fit', () {
    expect(_check([_goal('A', 5400, '2027-01-30')]).fits, isTrue);
    expect(_check([_goal('A', 5400.01, '2027-01-30')]).fits, isFalse);

    final two = _check([
      _goal('A', 2700, '2027-01-30'),
      _goal('B', 2700, '2027-01-30'),
    ]);
    expect(two.fits, isTrue);
    expect(two.order, isNull);
  });

  test('paused, bought and funded goals are left out', () {
    final fit = _check([
      _goal('Paused', 90000, '2027-01-30', status: GoalStatus.paused),
      _goal('Bought', 90000, '2027-01-30', status: GoalStatus.completed),
      _goal('Funded', 90000, '2027-01-30', saved: 90000),
      _goal('Open', 5000, '2027-01-30'),
    ]);

    expect(fit.fits, isTrue);
  });

  test('money still needed past its date counts toward later goals', () {
    final short = _check([
      _goal('Late', 15000, '2026-11-30'),
      _goal('Next', 5000, '2027-05-30'),
    ]).shortfall!;

    expect(short.date, DateTime(2027, 5, 30));
    expect(short.needed, 20000);
  });

  test('money put toward a goal stays in Savings but belongs to the goal', () {
    expect(
      goalMoneyHeld([
        _goal('Phone', 15000, '2027-03-01', saved: 5000.10),
        _goal('Trip', 8000, '2027-06-01', saved: 2000.20),
        // Bought: its money was spent. Cancelled: it is free again.
        _goal('Laptop', 40000, '2027-01-01', saved: 40000, status: GoalStatus.completed),
        _goal('Bike', 9000, '2027-01-01', saved: 900, status: GoalStatus.cancelled),
      ]),
      7000.30,
    );
    expect(goalMoneyHeld(const []), 0);
  });
}
