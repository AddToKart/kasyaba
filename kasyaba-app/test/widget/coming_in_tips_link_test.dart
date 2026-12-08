import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/app/router/router.dart';
import 'package:kasyaba/app/theme/app_theme.dart';

import 'support/qa_harness.dart';

/// Runs the app's real router, which the other widget tests do not. Money
/// coming in ("Future Earnings") used to have a "Tips and what is scheduled"
/// row that pushed a page from inside the bottom-bar shell onto one outside
/// it, and the page stayed blank. The row is gone; the page must still open.
void main() {
  testWidgets('Future Earnings opens in the real router without the Tips row', (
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
    expect(find.text('Future Earnings'), findsOneWidget);
    expect(find.text('Tips and what is scheduled'), findsNothing);
    expect(find.text('NEXT PAYS'), findsNothing);
    expect(tester.takeException(), isNull);
    expect(router.state.matchedLocation, '/coming-in');
  });
}
