import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kasyaba/features/kasyaba/screens/kasya_check_screen.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/providers/projection_provider.dart';
import 'package:kasyaba/features/planning/screens/outlook_screen.dart';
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
      'planning screen renders the Figma Forecast page (node 4:2041)',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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

    // Title and Header Subtitle (Figma node 4:2043)
    expect(find.text('KasyaBa?'), findsOneWidget);
    expect(find.text('Check a purchase before you spend.'), findsOneWidget);

    // Hero Card (Figma node 4:2054)
    expect(find.textContaining('SAFE TO SPEND UNTIL'), findsOneWidget);
    expect(find.textContaining('/ day'), findsNothing);
    expect(find.text('of ₱825,150'), findsOneWidget);
    expect(find.text('Bills  ₱0'), findsOneWidget);
    expect(find.text('Test a purchase'), findsOneWidget);

    // Your outlook and Scheduled (Figma node 4:2093)
    expect(find.text('See Outlook'), findsOneWidget);
    expect(find.text('Planned transactions'), findsOneWidget);

    // The planned days open under the row.
    await tester.tap(find.text('Planned transactions'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Next 31 days'), findsOneWidget);
    expect(find.text('-₱6,300 (bills)'), findsOneWidget);
    expect(find.text('-₱4,799'), findsOneWidget);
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

  testWidgets('tapping See Outlook opens the outlook, and back returns', (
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
          path: outlookRoute,
          builder: (context, state) => const OutlookScreen(),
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
          projectionProvider.overrideWith(
            (ref, query) => throw const ProjectionUnavailable(),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('See Outlook'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('Your outlook'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('See Outlook'), findsOneWidget);
  });
}
