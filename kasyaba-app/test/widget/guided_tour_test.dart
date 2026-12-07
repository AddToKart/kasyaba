import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kasyaba/app/router/app_shell.dart';
import 'package:kasyaba/app/theme/app_theme.dart';
import 'package:kasyaba/core/providers/onboarding_provider.dart';
import 'package:kasyaba/features/tour/tour.dart';

import 'support/qa_harness.dart';

void main() {
  for (final size in const [Size(360, 740), Size(412, 915)]) {
    testWidgets('tour walks every step on a ${size.width.toInt()}px phone', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final visited = <String>[];
      // What Android is told: true means Back is sent to the app. When false,
      // Android closes the app without asking it.
      bool? appHandlesBack;
      final router = GoRouter(
        initialLocation: '/dashboard',
        routes: [
          ShellRoute(
            builder: (context, state, child) =>
                AppShell(location: state.matchedLocation, child: child),
            routes: [
              for (final path in {for (final s in kTourSteps) s.route})
                GoRoute(
                  path: path,
                  builder: (context, state) {
                    visited.add(path);
                    return Center(
                      child: TourAnchor(
                        id: TourTargets.hero,
                        child: Text('page $path'),
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
      );
      final harness = QaHarness();
      final container = ProviderContainer(overrides: harness.baseOverrides);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            onNavigationNotification: (notification) {
              appHandlesBack = notification.canHandlePop;
              return true;
            },
            theme: AppTheme().dark,
            routerConfig: router,
          ),
        ),
      );
      await qaSettle(tester);

      container.read(tourStepProvider.notifier).state = 0;
      await qaSettle(tester);
      expect(find.textContaining('Welcome to KasyaBa?'), findsOneWidget);
      expect(find.textContaining('Skip'), findsNothing);
      expect(appHandlesBack, isTrue);
      // Neither Android Back nor a tap outside the card closes it.
      await tester.binding.handlePopRoute();
      await tester.tapAt(const Offset(5, 5));
      await qaSettle(tester);
      expect(container.read(tourStepProvider), 0);
      await tester.tap(find.text('Start the tour'));
      await qaSettle(tester);

      for (var step = 1; step <= kTourSteps.length; step++) {
        expect(find.text('STEP $step OF ${kTourSteps.length}'), findsOneWidget);
        expect(find.textContaining('Skip'), findsNothing);
        expect(find.text(kTourSteps[step - 1].title), findsOneWidget);
        expect(appHandlesBack, isTrue, reason: 'Android Back at step $step');
        if (step == 1) {
          await tester.binding.handlePopRoute();
          await tester.tapAt(const Offset(5, 5));
          await qaSettle(tester);
          expect(container.read(tourStepProvider), 1);
        }
        expect(find.text('page ${kTourSteps[step - 1].route}'), findsOneWidget);
        if (step == 3) {
          await tester.tap(find.text('Back'));
          await qaSettle(tester);
          expect(find.text('STEP 2 OF ${kTourSteps.length}'), findsOneWidget);
          await tester.tap(find.text('Next'));
          await qaSettle(tester);
        }
        await tester.tap(
          find.text(step == kTourSteps.length ? 'Finish' : 'Next'),
        );
        await qaSettle(tester);
      }

      expect(container.read(tourStepProvider), isNull);
      // Afterwards Back behaves as usual again.
      expect(appHandlesBack, isFalse);
      expect(container.read(justOnboardedProvider), isTrue);
      expect(find.text('page /dashboard'), findsOneWidget);
    });
  }
}
