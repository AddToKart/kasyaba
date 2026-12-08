import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/features/dashboard/screens/dashboard_screen.dart';
import 'package:kasyaba/features/planning/screens/math_breakdown_screen.dart';

Widget _dashboardTestApp() {
  final router = GoRouter(
    initialLocation: '/dashboard',
    routes: [
      GoRoute(
        path: '/dashboard',
        builder: (context, state) => const DashboardScreen(),
      ),
      GoRoute(
        path: '/planning/breakdown',
        builder: (context, state) => MathBreakdownScreen(
          calculation: state.extra as SafeToSpendCalculation?,
        ),
      ),
    ],
  );
  return MaterialApp.router(routerConfig: router);
}

void main() {
  group('Safe to spend until your next pay card & breakdown', () {
    testWidgets('renders one total until your next pay and opens the breakdown', (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const dummyDashboardData = DashboardData(
        totalBalance: 12500.0,
        income: 30000.0,
        expenses: 17500.0,
        savings: 5000.0,
        healthScore: 'Good',
        predictedMonthEnd: 15000.0,
        categoryExpenses: [],
      );

      // Render the DashboardScreen with deterministic overrides
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dashboardProvider.overrideWith((ref) => dummyDashboardData),
            userProfileProvider.overrideWith(
              (ref) => const UserProfile(
                id: 'u1',
                email: 'test@example.com',
                salaryAmount: 20000,
                paydaySchedule: '15th & 30th',
              ),
            ),
            billsProvider.overrideWith((ref) => []),
            goalsProvider.overrideWith((ref) => []),
            transactionsProvider.overrideWith((ref) => []),
            budgetStatusProvider.overrideWith((ref) => BudgetStatus.empty()),
          ],
          child: _dashboardTestApp(),
        ),
      );

      await tester.pumpAndSettle();

      // The daily budget, with "How?" to see how it is worked out.
      expect(find.text('DAILY BUDGET'), findsOneWidget);
      expect(find.text('How?'), findsOneWidget);
      expect(find.text('All your money'), findsOneWidget);

      // Tap on "How?" to open the new-generation math breakdown route
      await tester.tap(find.text('How?'));
      await tester.pumpAndSettle();
      expect(find.textContaining('is worked out'), findsOneWidget);
      await tester.ensureVisible(find.text('See the full formula'));
      await tester.tap(find.text('See the full formula'));
      await tester.pumpAndSettle();

      // Verify breakdown screen contents
      expect(find.text('How we calculate'), findsOneWidget);
      expect(find.text('The formula'), findsOneWidget);
      expect(find.text('Your numbers'), findsOneWidget);
      expect(find.text('Your next pay'), findsOneWidget);

      // Navigate back to the dashboard
      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      await tester.pumpAndSettle();
      expect(find.text('How we calculate'), findsNothing);
    });

    testWidgets('fresh user with 0 transactions sees no setup guide and a goal proration breakdown', (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const freshDashboardData = DashboardData(
        totalBalance: 0.0,
        income: 0.0,
        expenses: 0.0,
        savings: 0.0,
        healthScore: 'Fair',
        predictedMonthEnd: 0.0,
        categoryExpenses: [],
      );

      final dummyGoal = SavingsGoal(
        id: 'g1',
        name: 'Tuition Fee',
        targetAmount: 60000.0,
        currentAmount: 0.0,
        targetDate: DateTime.now()
            .add(const Duration(days: 136))
            .toIso8601String()
            .substring(0, 10),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dashboardProvider.overrideWith((ref) => freshDashboardData),
            userProfileProvider.overrideWith(
              (ref) => const UserProfile(
                id: 'u1',
                email: 'fresh@example.com',
                salaryAmount: 20000,
                paydaySchedule: '15th & 30th',
              ),
            ),
            billsProvider.overrideWith((ref) => []),
            goalsProvider.overrideWith((ref) => [dummyGoal]),
            transactionsProvider.overrideWith((ref) => []),
            budgetStatusProvider.overrideWith((ref) => BudgetStatus.empty()),
          ],
          child: _dashboardTestApp(),
        ),
      );

      await tester.pumpAndSettle();

      // Setup can no longer be skipped, so Home has no setup guide.
      expect(find.text('QUICK SETUP GUIDE'), findsNothing);
      expect(find.text('+ Add Starting Cash'), findsNothing);

      // Open the new-generation math breakdown route
      await tester.tap(find.text('How?'));
      await tester.pumpAndSettle();
      expect(find.textContaining('is worked out'), findsOneWidget);
      await tester.ensureVisible(find.text('See the full formula'));
      await tester.tap(find.text('See the full formula'));
      await tester.pumpAndSettle();

      // Verify itemized goal contributions on the breakdown screen
      expect(find.text('How we calculate'), findsOneWidget);
      expect(find.textContaining('Savings for this pay (1 goal)'), findsOneWidget);
      expect(find.textContaining('Tuition Fee: '), findsOneWidget);

      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      await tester.pumpAndSettle();
    });

    testWidgets('existing user short before your next pay sees the plain-words warning', (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const existingUserDashboard = DashboardData(
        totalBalance: 500.0,
        income: 25000.0,
        expenses: 24500.0,
        savings: 0.0,
        healthScore: 'Poor',
        predictedMonthEnd: 0.0,
        categoryExpenses: [],
      );

      final dummyBill = BillItem(
        id: 'b1',
        name: 'Rent',
        amount: 8000.0,
        // Due today, so it always falls before the next payday on any date.
        dueDate: DateTime.now(),
        status: 'unpaid',
      );

      final pastTx = TransactionEntry(
        id: 'tx1',
        title: 'Food',
        amount: 500.0,
        isExpense: true,
        categoryName: 'Food',
        date: DateTime.now().subtract(const Duration(days: 1)),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dashboardProvider.overrideWith((ref) => existingUserDashboard),
            userProfileProvider.overrideWith(
              (ref) => const UserProfile(
                id: 'u1',
                email: 'existing@example.com',
                salaryAmount: 20000,
                paydaySchedule: '15th & 30th',
              ),
            ),
            billsProvider.overrideWith((ref) => [dummyBill]),
            goalsProvider.overrideWith((ref) => []),
            transactionsProvider.overrideWith((ref) => [pastTx]),
            budgetStatusProvider.overrideWith((ref) => BudgetStatus.empty()),
          ],
          child: _dashboardTestApp(),
        ),
      );

      await tester.pumpAndSettle();

      // Quick setup guide should NOT be displayed for an existing user
      expect(find.text('QUICK SETUP GUIDE'), findsNothing);

      // The warning is in plain words, not "Risky" or a deficit label.
      expect(
        find.text('Your bills are bigger than your cash before your next pay.'),
        findsOneWidget,
      );
      expect(find.text('₱0'), findsWidgets);
      expect(find.text('Add Income'), findsOneWidget);
      expect(find.text('Pause a goal'), findsOneWidget);
    });
  });
}
