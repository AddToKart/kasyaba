// Differences found when checking the rest of the Figma screens.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/features/bills/screens/add_bill_screen.dart';

import 'support/qa_harness.dart';

void main() {
  for (final mode in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('New reminder is a popup that lays out in ${mode.name} mode', (
      tester,
    ) async {
      await qaPumpWithTheme(
        tester,
        const AddBillScreen(),
        mode,
        overrides: qaDefaultDataOverrides(),
        viewport: const Size(360, 780),
      );

      expect(find.text('New reminder'), findsOneWidget);
      expect(find.byTooltip('Close'), findsOneWidget);
      // The name comes first, then the due date.
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('bill-name'))).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const ValueKey('bill-due-date'))).dy,
        ),
      );
    });
  }

  testWidgets('New reminder still fits a small phone with the keyboard open', (
    tester,
  ) async {
    await QaHarness().pumpScreen(
      tester,
      const AddBillScreen(),
      overrides: qaDefaultDataOverrides(),
      viewport: const Size(360, 640),
    );
    tester.view.viewInsets = FakeViewPadding(
      bottom: 300 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.resetViewInsets);
    await qaSettle(tester);

    await tester.ensureVisible(find.text('Save reminder'));
    await qaSettle(tester);
    expect(find.text('Save reminder'), findsOneWidget);
  });

}
