import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/budgets/screens/budgets_screen.dart';

void main() {
  final sampleEmptyStatus = BudgetStatus(
    month: '2026-11',
    totalBudget: 0.0,
    totalSpent: 0.0,
    overallPercent: 0.0,
    budgetCount: 0,
    budgets: [],
  );

  final sampleActiveStatus = BudgetStatus(
    month: '2026-11',
    totalBudget: 15000.0,
    totalSpent: 4500.0,
    overallPercent: 30.0,
    budgetCount: 2,
    budgets: [
      BudgetItemStatus(
        budgetId: 'b1',
        categoryId: 'cat_food',
        amount: 10000.0,
        spent: 3500.0,
        remaining: 6500.0,
        percentUsed: 35.0,
        status: 'on_track',
      ),
      BudgetItemStatus(
        budgetId: 'b2',
        categoryId: 'cat_utilities',
        amount: 5000.0,
        spent: 1000.0,
        remaining: 4000.0,
        percentUsed: 20.0,
        status: 'on_track',
      ),
    ],
  );

  final sampleCategories = [
    const Category(id: 'cat_food', name: 'Food & Dining', iconKey: 'restaurant'),
    const Category(id: 'cat_utilities', name: 'Utilities', iconKey: 'power'),
  ];

  testWidgets('BudgetsScreen renders empty state with luxury tokens and CTA', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          budgetStatusProvider.overrideWith((ref) => Future.value(sampleEmptyStatus)),
          categoriesProvider.overrideWith((ref) => Future.value(sampleCategories)),
        ],
        child: const MaterialApp(home: BudgetsScreen()),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Budgets'), findsOneWidget);
    expect(find.text('No spending limits yet'), findsOneWidget);
    expect(
      find.text(
        'Pick a category and set a monthly limit. We track it as you spend.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('BudgetsScreen renders category budget items and hero overview', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          budgetStatusProvider.overrideWith((ref) => Future.value(sampleActiveStatus)),
          categoriesProvider.overrideWith((ref) => Future.value(sampleCategories)),
        ],
        child: const MaterialApp(home: BudgetsScreen()),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Budgets'), findsOneWidget);
    expect(find.text('BUDGET LEFT THIS MONTH'), findsOneWidget);
    expect(find.text('30% used'), findsOneWidget);
    expect(find.text('Food & Dining'), findsOneWidget);
    expect(find.text('Utilities'), findsOneWidget);
    expect(find.text('₱3,500.00 of ₱10,000.00'), findsOneWidget);
    expect(find.text('Good'), findsNWidgets(2));
  });

  testWidgets('adding a budget opens the spending limit form', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          budgetStatusProvider.overrideWith((ref) => Future.value(sampleActiveStatus)),
          categoriesProvider.overrideWith((ref) => Future.value(sampleCategories)),
        ],
        child: const MaterialApp(home: BudgetsScreen()),
      ),
    );

    await tester.pumpAndSettle();

    // The header's add button opens the spending-limit form.
    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pumpAndSettle();

    expect(find.text('New spending limit'), findsOneWidget);
    expect(find.text('CATEGORY'), findsOneWidget);
    expect(find.text('All spending'), findsOneWidget);
    expect(find.text('Save limit'), findsOneWidget);
  });
}
