// Home's loading placeholders, the logo while KasyaBa? checks a price, and the
// name on the About page.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/dashboard/screens/dashboard_screen.dart';
import 'package:kasyaba/features/dashboard/widgets/dashboard_skeleton.dart';
import 'package:kasyaba/features/dashboard/widgets/kasyaba_affordability_card.dart';
import 'package:kasyaba/features/kasyaba/screens/kasya_check_screen.dart';
import 'package:kasyaba/features/settings/screens/privacy_about_screen.dart';

import 'support/qa_harness.dart';

/// Frames only: the placeholders animate for as long as they are shown.
Future<void> _frames(WidgetTester tester, [int count = 20]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<Completer<DashboardData>> _openHomeStillLoading(
  WidgetTester tester, {
  bool reduceMotion = false,
  double width = 360,
}) async {
  final answer = Completer<DashboardData>();
  await QaHarness().pumpScreen(
    tester,
    Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: const DashboardScreen(),
      ),
    ),
    overrides: [
      ...qaDefaultDataOverrides(),
      dashboardProvider.overrideWith((ref) => answer.future),
    ],
    viewport: Size(width, 1600),
    settle: false,
  );
  await _frames(tester);
  return answer;
}

void main() {
  testWidgets('KasyaBa? loads along with the other cards on Home', (
    tester,
  ) async {
    await _openHomeStillLoading(tester);

    expect(find.byType(HeroCardSkeleton), findsOneWidget);
    expect(find.byType(KasyaBaCardSkeleton), findsOneWidget);
    expect(find.byType(SpendingCardSkeleton), findsOneWidget);
    // The finished button no longer stands alone among empty boxes.
    expect(find.byType(KasyaBaAffordabilityCard), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('KasyaBa? also waits when Home reloads, as after signing in', (
    tester,
  ) async {
    // Something Home depends on changes, as the account does at sign-in. The
    // old figures are still held while the new ones are on their way.
    final account = StateProvider<int>((ref) => 1);
    final second = Completer<DashboardData>();
    await QaHarness().pumpScreen(
      tester,
      const DashboardScreen(),
      overrides: [
        ...qaDefaultDataOverrides(),
        dashboardProvider.overrideWith(
          (ref) => ref.watch(account) == 1
              ? Future.value(qaDefaultDashboard)
              : second.future,
        ),
      ],
      viewport: const Size(800, 1600),
    );
    expect(find.byType(KasyaBaAffordabilityCard), findsOneWidget);

    ProviderScope.containerOf(
      tester.element(find.byType(DashboardScreen)),
    ).read(account.notifier).state = 2;
    await _frames(tester);

    expect(find.byType(HeroCardSkeleton), findsOneWidget);
    expect(find.byType(KasyaBaCardSkeleton), findsOneWidget);
    expect(find.byType(KasyaBaAffordabilityCard), findsNothing);

    second.complete(qaDefaultDashboard);
    await _frames(tester, 40);
    expect(find.byType(KasyaBaAffordabilityCard), findsOneWidget);
  });

  testWidgets('the placeholders move, and the cards replace them', (
    tester,
  ) async {
    // Wide, because the loaded cards use a stand-in font in tests.
    final answer = await _openHomeStillLoading(tester, width: 800);
    expect(
      find.descendant(
        of: find.byType(HeroCardSkeleton),
        matching: find.byType(ShaderMask),
      ),
      findsOneWidget,
    );

    answer.complete(qaDefaultDashboard);
    await _frames(tester, 40);

    expect(find.byType(KasyaBaAffordabilityCard), findsOneWidget);
    expect(find.byType(HeroCardSkeleton), findsNothing);
    expect(find.byType(KasyaBaCardSkeleton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with animations off, the placeholders stay still', (
    tester,
  ) async {
    await _openHomeStillLoading(tester, reduceMotion: true);

    expect(find.byType(HeroCardSkeleton), findsOneWidget);
    expect(find.byType(ShaderMask), findsNothing);
    // Nothing keeps asking for new frames.
    await tester.pumpAndSettle();
  });

  testWidgets('the logo is shown while a price is checked', (tester) async {
    await QaHarness().pumpScreen(
      tester,
      const KasyaCheckScreen(),
      overrides: qaDefaultDataOverrides(),
      viewport: const Size(360, 740),
    );
    await tester.enterText(find.byKey(const ValueKey('kasya-amount')), '5');
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('Check it'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await qaSettle(tester);
    await tester.tap(find.text('Check it'));
    await tester.pump(const Duration(milliseconds: 200));

    final logo = tester.widget<Image>(
      find.byKey(const ValueKey('kasya-checking-logo')),
    );
    expect(
      (logo.image as AssetImage).assetName,
      'assets/images/brand/splash_logo.png',
    );
    expect(find.byIcon(Icons.calculate_outlined), findsNothing);
    // Large, in its own shape, and inside the circle around it.
    final size = tester.getSize(
      find.byKey(const ValueKey('kasya-checking-logo')),
    );
    final circle = tester.getSize(find.byType(CircularProgressIndicator));
    expect(size.width, greaterThanOrEqualTo(70));
    expect(size.height / size.width, closeTo(528 / 512, 0.01));
    expect(size.height, lessThan(circle.height * 0.75));
    expect(size.width, lessThan(circle.width * 0.75));
    await tester.pumpAndSettle(const Duration(seconds: 3));
  });

  testWidgets('the About page is named KasyaBa?', (tester) async {
    await QaHarness().pumpScreen(tester, const AboutScreen());

    expect(find.text('About KasyaBa?'), findsOneWidget);
    expect(find.text('KasyaBa?'), findsOneWidget);
    expect(find.text('Kasyaba'), findsNothing);
  });
}
