// The bold line is the typed name, or the category when there is none.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/dashboard/widgets/recent_activity_card.dart';

import 'support/qa_harness.dart';

TransactionEntry _entry(
  String title, {
  String category = 'Entertainment',
  String type = 'expense',
}) => TransactionEntry(
  id: '$type-$title',
  title: title,
  amount: 100,
  isExpense: type == 'expense',
  date: DateTime(2026, 11, 20),
  categoryName: category,
  type: type,
  accountId: qaAccountId,
);

void main() {
  test('only unnamed expenses borrow the category name', () {
    expect(_entry('Expense').displayTitle, 'Entertainment');
    expect(_entry('Expense').categoryUnderTitle, isNull);
    expect(_entry('Movie night').displayTitle, 'Movie night');
    expect(_entry('Movie night').categoryUnderTitle, 'Entertainment');
    // A name equal to the category is not repeated underneath.
    expect(_entry('Entertainment').categoryUnderTitle, isNull);

    final income = _entry('Salary', category: 'Income', type: 'income');
    expect(income.displayTitle, 'Salary');
    expect(income.categoryUnderTitle, 'Income');
    final transfer = _entry(
      'Transfer to GCash',
      category: 'Transfer',
      type: 'transfer',
    );
    expect(transfer.displayTitle, 'Transfer to GCash');
  });

  testWidgets('Recent activity shows the category once for unnamed spending', (
    tester,
  ) async {
    await QaHarness().pumpScreen(
      tester,
      Scaffold(
        body: RecentActivityCard(
          transactions: [_entry('Expense'), _entry('Movie night')],
          accountNames: const {qaAccountId: 'Cash Wallet'},
          onSeeAll: () {},
        ),
      ),
      overrides: qaDefaultDataOverrides(),
      viewport: const Size(360, 700),
    );

    expect(find.text('Expense'), findsNothing);
    expect(find.text('Entertainment'), findsOneWidget);
    expect(find.text('Cash Wallet'), findsOneWidget);
    expect(find.text('Movie night'), findsOneWidget);
    expect(find.text('Entertainment · Cash Wallet'), findsOneWidget);
  });
}
