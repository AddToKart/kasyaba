// Differences found when checking the rest of the Figma screens.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/bills/screens/add_bill_screen.dart';
import 'package:kasyaba/features/budgets/screens/budgets_screen.dart';
import 'package:kasyaba/features/transactions/screens/transactions_screen.dart';

import 'support/qa_harness.dart';

void main() {
  for (final mode in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('New bill is a popup that lays out in ${mode.name} mode', (
      tester,
    ) async {
      await qaPumpWithTheme(
        tester,
        const AddBillScreen(),
        mode,
        overrides: qaDefaultDataOverrides(),
        viewport: const Size(360, 780),
      );

      expect(find.text('New bill'), findsOneWidget);
      expect(find.byTooltip('Close'), findsOneWidget);
      // Figma's order, with Monthly first.
      expect(
        tester.getTopLeft(find.text('Monthly')).dx,
        lessThan(tester.getTopLeft(find.text('Weekly')).dx),
      );
    });
  }

  testWidgets('New bill still fits a small phone with the keyboard open', (
    tester,
  ) async {
    await QaHarness().pumpScreen(
      tester,
      const AddBillScreen(),
      overrides: qaDefaultDataOverrides(),
      viewport: const Size(360, 640),
    );
    tester.view.viewInsets = FakeViewPadding(
      bottom: 300 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.resetViewInsets);
    await qaSettle(tester);

    await tester.ensureVisible(find.text('Save bill'));
    await qaSettle(tester);
    expect(find.text('Save bill'), findsOneWidget);
  });

  testWidgets('a new spending limit offers eight categories, then More', (
    tester,
  ) async {
    const names = [
      'Pets',
      'Gifts',
      'Hobbies',
      'Travel',
      'Health',
      'Education',
      'Clothes',
      'Fees',
      'Rent',
      'Groceries',
    ];
    await QaHarness().pumpScreen(
      tester,
      const BudgetsScreen(),
      overrides: <Override>[
        ...qaDefaultDataOverrides(),
        categoriesProvider.overrideWith(
          (ref) async => [
            for (var i = 0; i < names.length; i++)
              Category(
                id: '00000000-0000-4000-8000-${'$i'.padLeft(12, '0')}',
                name: names[i],
              ),
          ],
        ),
      ],
      viewport: const Size(400, 1600),
    );
    showCreateBudgetSheet(tester.element(find.byType(BudgetsScreen)));
    await qaSettle(tester);

    // Common ones come first, so these two make the cut.
    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('Rent'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);
    expect(find.text('Fees'), findsNothing);
    expect(find.text('Clothes'), findsNothing);
  });

  testWidgets('a transfer shows both wallets', (tester) async {
    await QaHarness().pumpScreen(
      tester,
      const TransactionsScreen(),
      overrides: qaDefaultDataOverrides(
        transactions: [
          TransactionEntry(
            id: 'trf',
            title: 'Transfer to GCash',
            amount: 3000,
            isExpense: false,
            date: DateTime.now(),
            categoryName: 'Transfer',
            type: 'transfer',
            accountId: qaAccountId,
          ),
        ],
      ),
      viewport: const Size(400, 1200),
    );
    // The month header sets its filter after the first frame.
    await tester.pump();
    await qaSettle(tester);

    expect(find.text('Transfer · Cash Wallet → GCash'), findsOneWidget);
  });
}
