// The manual-tracker flow: bills are reminders only, quick setup is only an
// estimate, and income that was recorded cannot be edited.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/allocation_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/bills/screens/add_bill_screen.dart';
import 'package:kasyaba/features/bills/screens/bills_screen.dart';
import 'package:kasyaba/features/dashboard/screens/dashboard_screen.dart';
import 'package:kasyaba/features/dashboard/widgets/split_cards.dart';
import 'package:kasyaba/features/transactions/widgets/transaction_detail_sheet.dart';
import 'package:kasyaba/shared/widgets/pill_button.dart';

import 'support/qa_harness.dart';

const _tall = Size(420, 3200);

QaHttpResponse _ok(Object? data) =>
    QaHttpResponse.ok(<String, dynamic>{'data': data});

void main() {
  group('Reminders', () {
    testWidgets('Add Reminder saves a name and a date, with no amount', (
      tester,
    ) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const AddBillScreen(initialName: 'Electricity'),
        overrides: qaDefaultDataOverrides(),
        viewport: _tall,
      );
      harness.adapter.responder = (request) => _ok(<String, dynamic>{});

      await tester.tap(find.widgetWithText(PillButton, 'Save reminder'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      final sent = harness.adapter
          .calls('POST', '/bill-templates')
          .single
          .jsonBody!;
      expect(sent['name'], 'Electricity');
      expect(sent['recurrence'], 'none');
      expect(sent.containsKey('defaultAmount'), isFalse);
      expect(sent.containsKey('startsOn'), isTrue);
    });

    testWidgets('a reminder needs a name', (tester) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const AddBillScreen(),
        overrides: qaDefaultDataOverrides(),
        viewport: _tall,
      );
      await tester.tap(find.widgetWithText(PillButton, 'Save reminder'));
      await tester.pumpAndSettle(const Duration(seconds: 5));
      expect(harness.adapter.calls('POST', '/bill-templates'), isEmpty);
    });

    group('the Bills tab', () {
      final now = DateTime.now();
      BillItem bill(String id, String name, int day, {String status = 'upcoming'}) =>
          BillItem(
            id: id,
            name: name,
            amount: 777,
            dueDate: DateTime(now.year, now.month, now.day + day),
            status: status,
          );

      testWidgets('shows no amounts and says it moves no money', (
        tester,
      ) async {
        await QaHarness().pumpScreen(
          tester,
          const BillsScreen(),
          overrides: qaDefaultDataOverrides(
            bills: [
              bill('b1', 'Rent', 3),
              bill('b2', 'Water', -2),
              bill('b3', 'Internet', -5, status: 'paid'),
            ],
          ),
          viewport: _tall,
        );

        // Exactly three tabs: Upcoming first, each with its own reminders.
        for (final tab in ['Upcoming', 'Paid', 'Overdue']) {
          expect(find.text(tab), findsOneWidget, reason: tab);
        }
        expect(find.text('All'), findsNothing);
        expect(find.text('Rent'), findsOneWidget);
        expect(find.text('Water'), findsNothing);
        await tester.tap(find.text('Overdue'));
        await qaSettle(tester);
        expect(find.text('Water'), findsOneWidget);
        expect(find.text('Rent'), findsNothing);
        await tester.tap(find.text('Paid'));
        await qaSettle(tester);
        expect(find.text('Internet'), findsOneWidget);
        // A legacy bill may still carry an amount; it is never shown.
        expect(find.textContaining('777'), findsNothing);
        expect(find.byTooltip('Add Reminder'), findsOneWidget);
        expect(
          find.textContaining('Bills only remind you of due dates.'),
          findsOneWidget,
        );
      });

      testWidgets('Mark as Paid asks how much and which part, then deducts', (
        tester,
      ) async {
        final harness = QaHarness();
        await harness.pumpScreen(
          tester,
          const BillsScreen(),
          overrides: qaDefaultDataOverrides(bills: [bill('b1', 'Rent', 3)]),
          viewport: _tall,
        );
        harness.adapter.responder = (request) => _ok(<String, dynamic>{});

        await tester.tap(find.text('Rent'));
        await qaSettle(tester);
        expect(find.textContaining('777'), findsNothing);
        // Step 1: Mark as Paid. Nothing is sent yet.
        await tester.tap(find.text('Mark as Paid'));
        await qaSettle(tester);
        expect(harness.adapter.calls('POST', '/bills/b1/mark-paid'), isEmpty);

        // Step 2: how much was paid. Step 3: from which part.
        expect(find.text('How much did you pay?'), findsOneWidget);
        expect(find.byKey(const ValueKey('bill-paid-amount')), findsOneWidget);
        for (final key in ['needs', 'savings', 'wants']) {
          expect(find.byKey(ValueKey('bill-from-$key')), findsOneWidget);
        }
        // Save waits for an amount.
        expect(
          tester
              .widget<PillButton>(find.byKey(const ValueKey('bill-paid-save')))
              .onPressed,
          isNull,
        );
        await tester.enterText(
          find.byKey(const ValueKey('bill-paid-amount')),
          '1850.50',
        );
        await tester.tap(find.byKey(const ValueKey('bill-from-savings')));
        await tester.pump();
        expect(find.text('This is taken from Savings.'), findsOneWidget);

        // Step 4: Save.
        await tester.tap(find.byKey(const ValueKey('bill-paid-save')));
        await tester.pumpAndSettle(const Duration(seconds: 5));

        final sent = harness.adapter
            .calls('POST', '/bills/b1/mark-paid')
            .single
            .jsonBody!;
        expect(sent['amount'], '1850.50');
        expect(sent['fromKey'], 'savings');
      });

      testWidgets('the part defaults to Recurring bills', (tester) async {
        final harness = QaHarness();
        await harness.pumpScreen(
          tester,
          const BillsScreen(),
          overrides: qaDefaultDataOverrides(bills: [bill('b1', 'Rent', 3)]),
          viewport: _tall,
        );
        harness.adapter.responder = (request) => _ok(<String, dynamic>{});
        await tester.tap(find.text('Rent'));
        await qaSettle(tester);
        await tester.tap(find.text('Mark as Paid'));
        await qaSettle(tester);
        await tester.enterText(
          find.byKey(const ValueKey('bill-paid-amount')),
          '500',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('bill-paid-save')));
        await tester.pumpAndSettle(const Duration(seconds: 5));
        final sent = harness.adapter
            .calls('POST', '/bills/b1/mark-paid')
            .single
            .jsonBody!;
        expect(sent['amount'], '500.00');
        expect(sent['fromKey'], 'needs');
      });
    });
  });

  group('The estimate on Home', () {
    testWidgets('shows the three parts, their percents and the estimate', (
      tester,
    ) async {
      await QaHarness().pumpScreen(
        tester,
        const DashboardScreen(),
        overrides: qaDefaultDataOverrides(
          split: SplitSummary.fromJson(qaSplitJson(estimate: true)),
        ),
        viewport: _tall,
      );

      expect(find.byKey(const ValueKey('estimate-note')), findsOneWidget);
      for (final key in ['needs', 'savings', 'wants']) {
        expect(find.byKey(ValueKey('money-percent-$key')), findsOneWidget);
      }
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('money-percent-needs'))).data,
        contains('65'),
      );
    });

    testWidgets('a real salary has no estimate note', (tester) async {
      await QaHarness().pumpScreen(
        tester,
        const DashboardScreen(),
        overrides: qaDefaultDataOverrides(
          split: SplitSummary.fromJson(qaSplitJson()),
        ),
        viewport: _tall,
      );

      expect(find.byKey(const ValueKey('estimate-note')), findsNothing);
      expect(find.byKey(const ValueKey('money-percent-needs')), findsNothing);
    });

    test('money this month is what a part holds plus what it spent', () {
      final json = qaSplitJson();
      final parts = json['buckets'] as List;
      (parts[0] as Map)['balance'] = 100.10;
      (parts[0] as Map)['spent'] = 0.20;
      (parts[1] as Map)['balance'] = 0;
      (parts[1] as Map)['spent'] = 0;
      (parts[2] as Map)['balance'] = -50;
      (parts[2] as Map)['spent'] = 10;
      final totals = moneyThisMonthTotals(SplitSummary.fromJson(json));
      // Exactly the cents, and never below zero.
      expect(totals, [100.30, 0, 0]);
    });
  });

  group('Income in Activity', () {
    Future<void> openSheet(
      WidgetTester tester,
      TransactionEntry entry,
    ) async {
      await QaHarness().pumpScreen(
        tester,
        Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () =>
                  showTransactionDetailSheet(context, transaction: entry),
              child: const Text('open'),
            ),
          ),
        ),
        overrides: qaDefaultDataOverrides(),
        viewport: _tall,
      );
      await tester.tap(find.text('open'));
      await qaSettle(tester);
    }

    testWidgets('a recorded income cannot be edited, only deleted', (
      tester,
    ) async {
      await openSheet(
        tester,
        TransactionEntry(
          id: 'i1',
          title: 'Salary',
          amount: 5000,
          isExpense: false,
          date: DateTime.now(),
          categoryName: 'Salary',
          type: 'income',
        ),
      );

      expect(find.byKey(const ValueKey('income-not-editable')), findsOneWidget);
      expect(find.widgetWithText(PillButton, 'Edit'), findsNothing);
      expect(find.widgetWithText(PillButton, 'Delete'), findsOneWidget);
    });

    testWidgets('an expense can still be edited', (tester) async {
      await openSheet(
        tester,
        TransactionEntry(
          id: 'e1',
          title: 'Lunch',
          amount: 120,
          isExpense: true,
          date: DateTime.now(),
          categoryName: 'Food',
        ),
      );

      expect(find.byKey(const ValueKey('income-not-editable')), findsNothing);
      expect(find.widgetWithText(PillButton, 'Edit'), findsOneWidget);
    });
  });
}
