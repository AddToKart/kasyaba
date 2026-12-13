import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kasyaba/app/theme/app_theme.dart';
import 'package:kasyaba/core/auth/auth_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/providers/kasya_history_provider.dart';
import 'package:kasyaba/features/kasyaba/screens/kasya_check_screen.dart';
import 'package:kasyaba/features/kasyaba/screens/kasya_history_screen.dart';

import 'support/qa_harness.dart';

Future<GoRouter> _open(WidgetTester tester, String start) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = QaHarness();
  final router = GoRouter(
    initialLocation: start,
    routes: [
      GoRoute(
        path: '/dashboard',
        builder: (context, state) => const Scaffold(body: Text('home page')),
      ),
      // The Forecast tab opens the check itself.
      GoRoute(
        path: '/planning',
        builder: (context, state) => const KasyaCheckScreen(),
      ),
      GoRoute(
        path: kasyaCheckRoute,
        builder: (context, state) => KasyaCheckScreen(
          again: state.extra as KasyaHistoryEntry?,
        ),
      ),
      GoRoute(
        path: kasyaHistoryRoute,
        builder: (context, state) => const KasyaHistoryScreen(),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...harness.baseOverrides,
        ...qaDefaultDataOverrides(profile: qaDefaultProfile(salaryAmount: 30000)),
        budgetStatusProvider.overrideWith((ref) async => BudgetStatus.empty()),
      ],
      child: MaterialApp.router(
        theme: AppTheme().light,
        darkTheme: AppTheme().dark,
        themeMode: ThemeMode.dark,
        routerConfig: router,
      ),
    ),
  );
  // A running app has restored the session before the check is opened.
  ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  ).read(authProvider);
  await qaSettle(tester);
  return router;
}

void main() {
  testWidgets('the Forecast tab is the KasyaBa? check, with no back arrow', (
    tester,
  ) async {
    await _open(tester, '/planning');
    expect(find.text('KasyaBa?'), findsOneWidget);
    expect(find.text('How much is it?'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    expect(find.text('See past checks'), findsOneWidget);
  });

  testWidgets('opened from Home it keeps its back arrow', (tester) async {
    final router = await _open(tester, '/dashboard');
    router.push(kasyaCheckRoute);
    await qaSettle(tester);
    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await qaSettle(tester);
    expect(find.text('home page'), findsOneWidget);
  });

  testWidgets('History opens from the check and goes back to it', (
    tester,
  ) async {
    await _open(tester, '/planning');
    await tester.ensureVisible(find.byKey(const ValueKey('kasya-history-link')));
    await qaSettle(tester);
    await tester.tap(find.byKey(const ValueKey('kasya-history-link')));
    await qaSettle(tester);
    expect(find.text('Tap one to see its result.'), findsOneWidget);
    expect(find.byKey(const ValueKey('history-empty')), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await qaSettle(tester);
    expect(find.text('How much is it?'), findsOneWidget);
  });

  testWidgets('a check in History opens its result again', (tester) async {
    await _open(tester, '/planning');
    await tester.enterText(find.byKey(const ValueKey('kasya-amount')), '600');
    await tester.tap(find.byKey(const ValueKey('kasya-item')));
    await qaSettle(tester);
    await tester.enterText(
      find.byKey(const ValueKey('kasya-name-field')),
      'Shoes',
    );
    await tester.pump();
    await tester.tap(find.text('Done'));
    await qaSettle(tester);
    await tester.tap(find.byKey(const ValueKey('kasya-from')));
    await qaSettle(tester);
    await tester.tap(find.byKey(const ValueKey('kasya-from-savings')));
    await qaSettle(tester);
    await tester.tap(find.text('Check it'));
    await qaSettle(tester);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await qaSettle(tester);

    await tester.tap(find.byKey(const ValueKey('kasya-history-link')));
    await qaSettle(tester);
    await tester.tap(find.textContaining('Shoes'));
    await qaSettle(tester);

    // Straight to the result, with what to do next.
    expect(find.text('Kasya!'), findsOneWidget);
    expect(find.text('Your Savings'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Check another'), findsOneWidget);

    // Back from it is the form, still filled in.
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await qaSettle(tester);
    expect(find.text('Shoes'), findsOneWidget);
    expect(find.text('600'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('kasya-from'))).data,
      'Savings',
    );
  });

  testWidgets('the question mark explains KasyaBa?', (tester) async {
    await _open(tester, '/planning');
    await tester.tap(find.byKey(const ValueKey('kasya-help')));
    await qaSettle(tester);
    for (final text in [
      'What is KasyaBa?',
      'HOW TO USE',
      'Pick where the money comes from: Personal spending or Savings.',
      'WHAT THE ANSWER MEANS',
      'You can buy it and still have enough.',
      'Your bills are never used for this check.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await tester.tap(find.text('Got it'));
    await qaSettle(tester);
    expect(find.text('HOW TO USE'), findsNothing);
  });
}
