import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/app/router/router.dart';
import 'package:kasyaba/app/theme/app_theme.dart';
import 'package:kasyaba/features/planning/screens/planning_screen.dart';

import 'support/qa_harness.dart';

/// Runs the app's real router, which the other widget tests do not. The
/// "Tips and what is scheduled" row on Money coming in used to push a page
/// from inside the bottom-bar shell onto one outside it. The navigator threw
/// a duplicate-key error and the page stayed blank.
void main() {
  testWidgets('the Tips row on Money coming in opens the overview page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = QaHarness();
    final container = ProviderContainer(
      overrides: [
        ...harness.baseOverrides,
        ...qaDefaultDataOverrides(
          profile: qaDefaultProfile(salaryAmount: 15000),
        ),
      ],
    );
    addTearDown(container.dispose);

    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) => MaterialApp.router(
            theme: AppTheme().light,
            darkTheme: AppTheme().dark,
            themeMode: ThemeMode.dark,
            routerConfig: ref.watch(routerProvider),
          ),
        ),
      ),
    );
    await settle();
    final router = container.read(routerProvider);
    router.go('/dashboard');
    await settle();
    router.push('/coming-in');
    await settle();
    expect(find.text('Money coming in'), findsOneWidget);

    final row = find.text('Tips and what is scheduled');
    await tester.scrollUntilVisible(row, 200);
    await tester.tap(row);
    await settle();

    expect(tester.takeException(), isNull);
    expect(router.state.matchedLocation, '/planning/overview');
    expect(find.byType(PlanningScreen), findsOneWidget);
    expect(find.text('Tips and scheduled'), findsOneWidget);
    expect(find.text('WHERE YOU STAND'), findsOneWidget);
  });
}
