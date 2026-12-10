import 'support/qa_harness.dart';
import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/bills/screens/add_bill_screen.dart';
import 'package:kasyaba/features/bills/screens/bills_screen.dart';
import 'package:kasyaba/features/transactions/widgets/category_picker_sheet.dart';

void main() {
  final now = DateTime.now();
  final monthStart = DateTime(now.year, now.month, 1);
  final monthEnd = DateTime(now.year, now.month + 1, 0);

  final sampleBills = [
    BillItem(
      id: 'bill-1',
      name: 'Internet (Fiber)',
      amount: 1699.0,
      dueDate: monthEnd,
      status: 'upcoming',
    ),
    BillItem(
      id: 'bill-2',
      name: 'Electricity',
      amount: 3450.0,
      // Server says upcoming; the screen must resolve overdue locally.
      dueDate: monthStart,
      status: 'upcoming',
    ),
    BillItem(
      id: 'bill-3',
      name: 'Water Utility',
      amount: 450.0,
      dueDate: monthStart,
      status: 'paid',
    ),
    BillItem(
      id: 'bill-4',
      name: 'Cancelled Gym',
      amount: 999.0,
      dueDate: monthEnd,
      status: 'cancelled',
    ),
  ];

  final sampleAccounts = [
    const Account(id: 'acc-1', name: 'BDO Checking', type: 'bank'),
    const Account(id: 'acc-2', name: 'GCash Wallet', type: 'e-wallet'),
  ];

  testWidgets(
    'BillsScreen 1:1 Figma Redesign renders controls, filters, and bills',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            billsProvider.overrideWith((ref) => Future.value(sampleBills)),
            accountsProvider.overrideWith(
              (ref) => Future.value(sampleAccounts),
            ),
          ],
          child: const MaterialApp(home: BillsScreen()),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Bills'), findsOneWidget);
      // One chip per filter, and a week strip instead of a month header.
      for (final filter in ['All', 'Upcoming', 'Paid', 'Overdue']) {
        expect(find.text(filter), findsWidgets);
      }
      expect(find.text('QUICK ADD'), findsNothing);

      // "All" groups every active bill. Cancelled ones appear nowhere.
      expect(find.text('Internet (Fiber)'), findsOneWidget);
      expect(find.text('Cancelled Gym'), findsNothing);

      Finder chip(String label) => find.widgetWithText(CategoryChoicePill, label);

      await tester.tap(chip('Paid'));
      await tester.pumpAndSettle();
      expect(find.text('Water Utility'), findsOneWidget);
      expect(find.text('Internet (Fiber)'), findsNothing);
      expect(find.text('Cancelled Gym'), findsNothing);

      await tester.tap(chip('Overdue'));
      await tester.pumpAndSettle();
      // On the 1st of a month this bill is due today, not yet overdue.
      if (now.day == 1) return;
      expect(find.text('Electricity'), findsOneWidget);
      expect(find.text('Water Utility'), findsNothing);

      // Action sheet uses the same locally resolved status as the tab.
      await tester.tap(find.text('Electricity').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('· OVERDUE'), findsOneWidget);
      expect(find.text('Mark as Paid'), findsOneWidget);
    },
  );

  testWidgets('AddBillScreen 1:1 Figma Redesign renders form cards and chips', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountsProvider.overrideWith((ref) => Future.value(sampleAccounts)),
        ],
        child: const MaterialApp(home: AddBillScreen(initialName: 'Netflix')),
      ),
    );

    await tester.pumpAndSettle();

    // Verify screen title & prefilled name
    expect(find.text('New bill'), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);

    // Verify repeat chips
    expect(find.text('REPEATS'), findsOneWidget);
    expect(find.text('Once'), findsOneWidget);
    expect(find.text('Weekly'), findsOneWidget);
    expect(find.text('Monthly'), findsOneWidget);

    // Verify reminder chips
    expect(find.text('REMIND ME'), findsOneWidget);
    expect(find.text('On the day'), findsOneWidget);
    expect(find.text('1 day before'), findsOneWidget);
    expect(find.text('3 days before'), findsOneWidget);
    expect(find.text('1 week before'), findsOneWidget);

    // The name is typed: no quick picks, no category and no "Pay from".
    for (final name in ['Rent', 'Electricity', 'Water', 'Internet', 'Others']) {
      expect(find.text(name), findsNothing, reason: name);
    }
    expect(find.byKey(const ValueKey('bill-name')), findsOneWidget);
    expect(find.text('Category'), findsNothing);
    expect(find.text('Select category'), findsNothing);
    expect(find.text('Pay from'), findsNothing);
    // The name is no longer typed inside the amount card.
    expect(find.text('Bill amount'), findsOneWidget);

    // Verify Save bill CTA
    expect(find.text('Save bill'), findsOneWidget);
  });

  testWidgets('next month and paid bills are listed under their month', (
    tester,
  ) async {
    final now = DateTime.now();
    BillItem bill(String name, int monthsAhead, {String status = 'upcoming'}) =>
        BillItem(
          id: name,
          name: name,
          amount: 500,
          dueDate: DateTime(now.year, now.month + monthsAhead, 15),
          status: status,
          recurrence: 'monthly',
        );
    await QaHarness().pumpScreen(
      tester,
      const BillsScreen(),
      overrides: qaDefaultDataOverrides(
        bills: [
          bill('Water', 1),
          bill('Internet', 2),
          bill('Rent', 0, status: 'paid'),
          bill('Load', -1, status: 'paid'),
        ],
      ),
      viewport: const Size(420, 2000),
    );
    await qaSettle(tester);

    String month(int ahead) {
      final day = DateTime(now.year, now.month + ahead);
      // A paid month of another year says which year.
      return DateFormat(ahead > 0 || day.year == now.year ? 'MMMM' : 'MMMM yyyy')
          .format(day)
          .toUpperCase();
    }

    expect(find.text('COMING UP'), findsNothing);
    expect(find.text('PAID'), findsOneWidget);
    for (final ahead in [1, 0, -1]) {
      expect(find.text(month(ahead)), findsOneWidget, reason: '$ahead');
    }
    // The month heading is all the date there is.
    expect(find.textContaining('repeats'), findsNothing);
    expect(find.textContaining('Due '), findsNothing);
    // Two months ahead is not listed yet.
    expect(find.text('Internet'), findsNothing);

    // On the Paid tab the months stand on their own.
    await tester.tap(find.text('Paid'));
    await qaSettle(tester);
    expect(find.text('PAID'), findsNothing);
    expect(find.text(month(0)), findsOneWidget);
    expect(find.text(month(-1)), findsOneWidget);
  });
}
