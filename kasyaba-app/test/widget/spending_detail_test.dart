import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/dashboard/screens/spending_detail_screen.dart';
import 'package:kasyaba/features/dashboard/widgets/spending_this_month_card.dart';

import 'support/qa_harness.dart';

const _food = CategoryExpenseSummary(
  categoryName: 'Food and groceries',
  total: 1150,
);
const _phone = CategoryExpenseSummary(categoryName: 'Phone load', total: 500);
const _fare = CategoryExpenseSummary(categoryName: 'Fare', total: 100);

DashboardData _data(List<CategoryExpenseSummary> cats) => DashboardData(
  totalBalance: 17750,
  income: 0,
  expenses: cats.fold<double>(0, (s, c) => s + c.total),
  savings: 0,
  healthScore: 'Good',
  predictedMonthEnd: 0,
  categoryExpenses: cats,
);

void main() {
  group('where the money goes', () {
    test('categories come biggest first, and empty ones are left out', () {
      final sorted = categoriesBySpend([
        _fare,
        _food,
        const CategoryExpenseSummary(categoryName: 'Zero', total: 0),
        _phone,
      ]);
      expect(sorted.map((c) => c.categoryName), [
        'Food and groceries',
        'Phone load',
        'Fare',
      ]);
    });

    test('one sentence about the habit', () {
      // 1,150 of 1,750 is 66%: most of it.
      expect(
        spendingHabitSentence(categoriesBySpend([_food, _phone, _fare])),
        'Most of your money goes to food and groceries.',
      );
      // No category over half: the share is shown instead.
      expect(
        spendingHabitSentence(
          categoriesBySpend([
            const CategoryExpenseSummary(categoryName: 'Food', total: 400),
            const CategoryExpenseSummary(categoryName: 'Fare', total: 350),
            const CategoryExpenseSummary(categoryName: 'Load', total: 250),
          ]),
        ),
        'Your biggest spending is food, 40% of the total.',
      );
      expect(spendingHabitSentence(const []), isNull);
    });

    test('icons follow the category name', () {
      IconData icon(String name) =>
          categoryIconFor(CategoryExpenseSummary(categoryName: name));
      expect(icon('Phone load'), Icons.smartphone_rounded);
      expect(icon('Food and groceries'), Icons.restaurant_rounded);
      expect(icon('Fare'), Icons.directions_bus_outlined);
      expect(icon('Something new'), Icons.category_outlined);
    });

    testWidgets('the screen shows the total, the sentence and each category', (
      tester,
    ) async {
      await QaHarness().pumpScreen(
        tester,
        const SpendingDetailScreen(),
        overrides: qaDefaultDataOverrides(
          dashboard: _data([_fare, _phone, _food]),
        ),
        viewport: const Size(800, 1600),
      );

      expect(find.text('Spending Habits'), findsOneWidget);
      expect(find.text('₱1,750.00'), findsOneWidget);
      expect(find.textContaining('spent in '), findsOneWidget);
      expect(
        find.text('Most of your money goes to food and groceries.'),
        findsOneWidget,
      );
      // Biggest first, each with its amount.
      final food = tester.getTopLeft(find.text('Food and groceries')).dy;
      final phone = tester.getTopLeft(find.text('Phone load')).dy;
      final fare = tester.getTopLeft(find.text('Fare')).dy;
      expect(food < phone && phone < fare, isTrue);
      expect(find.text('₱1,150.00'), findsOneWidget);
      expect(find.text('₱500.00'), findsOneWidget);
      expect(find.text('₱100.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with no spending it says so instead of showing a blank page', (
      tester,
    ) async {
      await QaHarness().pumpScreen(
        tester,
        const SpendingDetailScreen(),
        overrides: qaDefaultDataOverrides(dashboard: _data(const [])),
        viewport: const Size(800, 1600),
      );
      expect(find.byKey(const ValueKey('spending-habit')), findsNothing);
      expect(find.textContaining('No spending recorded yet'), findsOneWidget);
    });

    testWidgets('Home lists the biggest three and links to "See where it went"', (
      tester,
    ) async {
      var opened = 0;
      await QaHarness().pumpScreen(
        tester,
        Scaffold(
          body: SpendingThisMonthCard(
            // The server sends them in no particular order.
            data: _data([_fare, _food, _phone]),
            onTap: () => opened++,
          ),
        ),
        overrides: qaDefaultDataOverrides(),
        viewport: const Size(800, 1600),
      );
      expect(find.text('See where it went'), findsOneWidget);
      final food = tester.getTopLeft(find.text('Food and groceries')).dy;
      final phone = tester.getTopLeft(find.text('Phone load')).dy;
      expect(food < phone, isTrue);
      await tester.tap(find.text('See where it went'));
      expect(opened, 1);
    });

    testWidgets('Home has no link when nothing is spent', (tester) async {
      await QaHarness().pumpScreen(
        tester,
        Scaffold(
          body: SpendingThisMonthCard(data: _data(const [])),
        ),
        overrides: qaDefaultDataOverrides(),
        viewport: const Size(800, 1600),
      );
      expect(find.text('See where it went'), findsNothing);
    });
  });
}
