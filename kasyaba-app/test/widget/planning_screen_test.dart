import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kasyaba/features/kasyaba/screens/kasya_check_screen.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/planning/screens/planning_screen.dart';

void main() {
  final mockOverview = PlanningOverview(
    from: DateTime(2026, 10, 16),
    to: DateTime(2026, 11, 15),
    currentBalance: 825149.80,
    minimumBalanceThreshold: 0.0,
    totalPlannedIncome: 0.0,
    totalPlannedExpenses: 4799.0,
    totalUpcomingBills: 6300.0,
    projectedClosingBalance: 814050.80,
    availableBuffer: 814050.80,
    safeToSpendPerDay: 72967.09,
    daysInWindow: 31,
    status: 'clear',
    calculationNote: 'Planning window is 31 days.',
    days: [
      PlanningDay(
        date: DateTime(2026, 10, 16),
        income: 0,
        expenses: 4799.0,
        bills: 6300.0,
        net: -11099.0,
        projectedBalance: 814050.80,
        pressure: 'watch',
      ),
      for (int i = 1; i <= 30; i++)
        PlanningDay(
          date: DateTime(2026, 10, 16).add(Duration(days: i)),
          income: 0,
          expenses: 0,
          bills: 0,
          net: 0,
          projectedBalance: 814050.80,
          pressure: 'clear',
        ),
    ],
  );

  const mockDashboard = DashboardData(
    totalBalance: 825149.80,
    income: 150000.0,
    expenses: 45000.0,
    savings: 25000.0,
    healthScore: 'Good',
    predictedMonthEnd: 814050.80,
    budgetUsedPercent: 30.0,
    categoryExpenses: [],
  );

  testWidgets(
      'planning screen renders 1:1 Figma Affordability Forecasting (Node 85:110)',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          planningProvider.overrideWith((ref) async => mockOverview),
          dashboardProvider.overrideWith((ref) async => mockDashboard),
          billsProvider.overrideWith((ref) async => []),
          goalsProvider.overrideWith((ref) async => []),
        ],
        child: const MaterialApp(
          home: PlanningScreen(),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Title and Header Subtitle (Node 92:38)
    expect(find.text('KasyaBa?'), findsOneWidget);
    expect(
      find.text(
          'Simulate any purchase before you spend. Evaluates bill conflicts, cash buffer, and savings goal delays.'),
      findsOneWidget,
    );

    // Hero Card (Node 85:1085)
    expect(find.text('SAFE TO SPEND TODAY'), findsOneWidget);
    expect(find.text('Total balance'), findsOneWidget);
    expect(find.text('Test a purchase'), findsOneWidget);

    // Allocation Card (Node 92:57)
    expect(find.textContaining('WHERE TODAY’S'), findsOneWidget);
    expect(find.textContaining('Free'), findsOneWidget);
    expect(find.textContaining('Goals'), findsOneWidget);
    expect(find.textContaining('Bills'), findsOneWidget);

    // Assumptions Card (Node 92:106)
    expect(find.text('Planned transactions'), findsOneWidget);
  });

  testWidgets('tapping Test a purchase opens the KasyaBa check', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/planning',
      routes: [
        GoRoute(
          path: '/planning',
          builder: (context, state) => const PlanningScreen(),
        ),
        GoRoute(
          path: kasyaCheckRoute,
          builder: (context, state) =>
              const Scaffold(body: Text('kasya check opened')),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          planningProvider.overrideWith((ref) async => mockOverview),
          dashboardProvider.overrideWith((ref) async => mockDashboard),
          billsProvider.overrideWith((ref) async => []),
          goalsProvider.overrideWith((ref) async => []),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Test a purchase'));
    await tester.pumpAndSettle();

    expect(find.text('kasya check opened'), findsOneWidget);
  });
}
