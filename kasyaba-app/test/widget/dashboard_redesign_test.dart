import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/auth/auth_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/dashboard/screens/dashboard_screen.dart';

class FakeAuthNotifier extends StateNotifier<AuthState> implements AuthNotifier {
  FakeAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  group('DashboardScreen 1:1 Figma Redesign (Node 11:5943)', () {
    testWidgets('renders all Figma sections: Header, Safe Spend Hero, Stats, KasyaBa CTA, Forecast, Spending, More', (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const testDashboardData = DashboardData(
        totalBalance: 825149.80,
        income: 1000000.0,
        expenses: 123000.0,
        savings: 60000.0,
        budgetUsedPercent: 122.0,
        healthScore: 'Good',
        predictedMonthEnd: 757499.80,
        categoryExpenses: [
          CategoryExpenseSummary(
            categoryName: 'Shopping',
            total: 51000.0,
          ),
          CategoryExpenseSummary(
            categoryName: 'Entertainment',
            total: 50000.0,
          ),
          CategoryExpenseSummary(
            categoryName: 'Education',
            total: 17000.0,
          ),
        ],
        dailyBalance: [
          DailyBalancePoint(
            date: '2026-11-01',
            balance: 800000.0,
            projected: 790000.0,
          ),
          DailyBalancePoint(
            date: '2026-11-15',
            balance: 770000.0,
            projected: 757499.80,
          ),
          DailyBalancePoint(
            date: '2026-11-30',
            balance: 760000.0,
            projected: 757499.80,
          ),
        ],
      );

      final testGoals = [
        const SavingsGoal(
          id: 'g1',
          name: 'Emergency Fund',
          targetAmount: 200000.0,
          currentAmount: 50000.0,
          targetDate: '2027-06-01',
        ),
      ];

      final testBills = [
        BillItem(
          id: 'b1',
          name: 'Electric Meralco',
          amount: 4500.0,
          dueDate: DateTime.now().add(const Duration(days: 7)),
          status: 'unpaid',
        ),
      ];

      final testTransactions = [
        TransactionEntry(
          id: 't1',
          title: 'Salary Deposit',
          amount: 1000000.0,
          isExpense: false,
          categoryName: 'Salary',
          date: DateTime.now(),
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => FakeAuthNotifier(
                const AuthState(
                  isAuthenticated: true,
                  displayName: 'Mary Jane',
                ),
              ),
            ),
            dashboardProvider.overrideWith((ref) => testDashboardData),
            userProfileProvider.overrideWith(
              (ref) => const UserProfile(
                id: 'u1',
                email: 'mary@example.com',
                paydaySchedule: '15th & 30th',
              ),
            ),
            billsProvider.overrideWith((ref) => testBills),
            goalsProvider.overrideWith((ref) => testGoals),
            transactionsProvider.overrideWith((ref) => testTransactions),
            budgetStatusProvider.overrideWith((ref) => BudgetStatus.empty()),
          ],
          child: const MaterialApp(
            home: DashboardScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // 1. Header Bar: Initial "M", name "Mary"
      expect(find.text('M'), findsOneWidget);
      expect(find.text('Mary'), findsOneWidget);

      // 2. Hero Card: one total until payday, with cash in its breakdown
      expect(find.textContaining('SAFE TO SPEND UNTIL'), findsOneWidget);
      expect(find.textContaining('Spent today'), findsNothing);
      expect(find.textContaining('/ day'), findsNothing);
      expect(find.text('Cash'), findsOneWidget);
      expect(find.text('₱825,150'), findsOneWidget);

      // The home card has no Expense or Income buttons; those are in Activity.
      expect(find.text('Expense'), findsNothing);
      expect(find.text('Income'), findsNothing);
      expect(find.text('Transfer'), findsNothing);
      // A daily budget sits under the total, with a "?" for its formula.
      expect(find.textContaining('Daily budget'), findsOneWidget);
      expect(find.byIcon(Icons.help_outline_rounded), findsWidgets);

      // 3. One card: how long the money lasts. Saved and Budget used are gone.
      expect(find.text('Your money lasts'), findsOneWidget);
      expect(find.text('Saved'), findsNothing);
      expect(find.text('Budget used'), findsNothing);
      expect(find.text('Buffer'), findsNothing);

      // 4. "KasyaBa?" CTA Card
      expect(find.text('KasyaBa?'), findsOneWidget);
      expect(find.text('Test a purchase if you can afford it.'), findsOneWidget);

      // 5. Spending card; Home no longer carries the month-end forecast.
      expect(find.text('Month-end forecast'), findsNothing);
      expect(find.textContaining('spent this month'), findsOneWidget);
      expect(find.text('Shopping'), findsOneWidget);
      expect(find.text('Entertainment'), findsOneWidget);
      expect(find.text('Education'), findsOneWidget);
      expect(find.text('₱51,000'), findsOneWidget);

      // 7. "More" Card
      expect(find.text('Recent activity'), findsOneWidget);
    });
  });
}
