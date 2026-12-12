// Home's loading placeholders, the logo while KasyaBa? checks a price, and the
// name on the About page.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/features/kasyaba/screens/kasya_check_screen.dart';
import 'package:kasyaba/features/settings/screens/privacy_about_screen.dart';

import 'support/qa_harness.dart';

/// Frames only: the placeholders animate for as long as they are shown.
void main() {
  testWidgets('the logo is shown while a price is checked', (tester) async {
    await QaHarness().pumpScreen(
      tester,
      const KasyaCheckScreen(),
      overrides: qaDefaultDataOverrides(),
      viewport: const Size(360, 740),
    );
    await tester.enterText(find.byKey(const ValueKey('kasya-amount')), '5');
    await tester.pump();
    await qaNamePurchase(tester);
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
