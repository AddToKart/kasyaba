import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/money_coming.dart';
import 'package:kasyaba/features/dashboard/screens/dashboard_screen.dart';
import 'package:kasyaba/features/dashboard/screens/money_coming_in_screen.dart';
import 'package:kasyaba/features/dashboard/widgets/coming_in_card.dart';

import 'support/qa_harness.dart';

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

DateTime get _today {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

void main() {
  testWidgets('the screen shows the next pay, the list and the month end', (
    tester,
  ) async {
    final bonus = _extra(
      '13th month pay',
      30000,
      _today.add(const Duration(days: 3)),
    );
    await QaHarness().pumpScreen(
      tester,
      const MoneyComingInScreen(),
      overrides: [
        ...qaDefaultDataOverrides(profile: qaDefaultProfile(salaryAmount: 15000)),
        plannedTransactionsProvider.overrideWith(
          (ref) async => [bonus],
        ),
      ],
      viewport: const Size(800, 1800),
    );

    expect(find.text('Money coming in'), findsOneWidget);
    expect(find.text('NEXT PAY'), findsOneWidget);
    expect(find.byKey(const ValueKey('next-pay-amount')), findsOneWidget);
    expect(find.text('+₱15,000'), findsWidgets);
    expect(find.textContaining(' left'), findsWidgets);
    expect(find.textContaining('Last pay, '), findsOneWidget);

    expect(find.text('NEXT PAYS'), findsOneWidget);
    expect(find.text('13th month pay'), findsOneWidget);
    expect(find.textContaining('Extra · By '), findsOneWidget);
    expect(find.text('Salary'), findsWidgets);

    // The month-end card is the server's projection for the rest of the month.
    expect(find.textContaining('YOU MAY HAVE'), findsOneWidget);
    expect(find.text('₱12,000'), findsOneWidget);
    expect(find.text('Your money now'), findsOneWidget);
    expect(find.text('₱10,000'), findsOneWidget);
    expect(find.text('Pay coming in'), findsOneWidget);
    // The 13th month pay row, and the month's pay in the projection.
    expect(find.text('+₱30,000'), findsNWidgets(2));
    expect(find.text('−₱28,000'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a pay setup it asks for it instead of showing a number', (
    tester,
  ) async {
    await QaHarness().pumpScreen(
      tester,
      const MoneyComingInScreen(),
      overrides: qaDefaultDataOverrides(),
      viewport: const Size(800, 1800),
    );
    expect(find.byKey(const ValueKey('coming-in-empty')), findsOneWidget);
    expect(find.text('NEXT PAY'), findsNothing);
    expect(find.text('NEXT PAYS'), findsNothing);
  });

  testWidgets('a small phone fits it all', (tester) async {
    await QaHarness().pumpScreen(
      tester,
      const MoneyComingInScreen(),
      overrides: [
        ...qaDefaultDataOverrides(
          profile: qaDefaultProfile(salaryAmount: 1234567),
        ),
        plannedTransactionsProvider.overrideWith(
          (ref) async => [
            _extra(
              'A very long name for some extra money that is coming in',
              9999999,
              _today.add(const Duration(days: 2)),
            ),
          ],
        ),
      ],
      viewport: const Size(320, 700),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Home card shows the next pay, the one after it and a link', (
    tester,
  ) async {
    var opened = 0;
    final coming = computeMoneyComing(
      today: DateTime(2026, 12, 7),
      profile: qaDefaultProfile(salaryAmount: 15000),
      planned: const [],
    );
    await QaHarness().pumpScreen(
      tester,
      Scaffold(
        body: ComingInCard(
          coming: coming,
          today: DateTime(2026, 12, 7),
          onTap: () => opened++,
        ),
      ),
      overrides: qaDefaultDataOverrides(),
      viewport: const Size(800, 1000),
    );
    expect(find.text('COMING IN'), findsOneWidget);
    expect(find.text('Next pay: Dec 15'), findsOneWidget);
    expect(find.text('In 8 days · Salary'), findsOneWidget);
    expect(find.text('After that: Dec 30'), findsOneWidget);
    expect(find.text('+₱15,000'), findsNWidgets(2));
    await tester.tap(find.text('See money coming in'));
    expect(opened, 1);
  });

  testWidgets('Home has the coming-in card once there is a pay', (
    tester,
  ) async {
    await QaHarness().pumpScreen(
      tester,
      const DashboardScreen(),
      overrides: qaDefaultDataOverrides(
        profile: qaDefaultProfile(salaryAmount: 15000),
      ),
      viewport: const Size(800, 2400),
    );
    expect(find.text('COMING IN'), findsOneWidget);
    expect(find.text('See money coming in'), findsOneWidget);
  });

  testWidgets('Home has no coming-in card before a pay is set up', (
    tester,
  ) async {
    await QaHarness().pumpScreen(
      tester,
      const DashboardScreen(),
      overrides: qaDefaultDataOverrides(),
      viewport: const Size(800, 2400),
    );
    expect(find.text('COMING IN'), findsNothing);
  });
}
