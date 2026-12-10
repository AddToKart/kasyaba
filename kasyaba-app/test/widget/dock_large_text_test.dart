// Fixed-size controls, the bottom bar and filter buttons, must cope with large
// phone text.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/app/router/app_shell.dart';
import 'package:kasyaba/shared/widgets/motion_components.dart';

import 'support/qa_harness.dart';

void main() {
  testWidgets('filter buttons show whole words with large text', (
    tester,
  ) async {
    const filters = ['All', 'Expenses', 'Income', 'Transfers'];
    await QaHarness().pumpScreen(
      tester,
      Scaffold(
        body: SlidingSegmentedPill(
          items: filters,
          selectedIndex: 0,
          onChanged: (_) {},
        ),
      ),
      viewport: const Size(320, 640),
      textScaler: const TextScaler.linear(1.6),
    );

    expect(tester.takeException(), isNull);
    for (final label in filters) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
      expect(paragraph.didExceedMaxLines, isFalse, reason: label);
      // Laid out at its full width, then scaled to the button.
      expect(
        paragraph.size.width,
        greaterThanOrEqualTo(
          paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5,
        ),
        reason: label,
      );
    }
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('the bottom bar fits its labels at text size $scale', (
      tester,
    ) async {
      await QaHarness().pumpScreen(
        tester,
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: const AppShell(location: '/planning', child: SizedBox()),
          ),
        ),
        overrides: qaDefaultDataOverrides(),
        viewport: const Size(360, 740),
      );

      expect(tester.takeException(), isNull);
      for (final label in ['Home', 'Activity', 'KasyaBa?', 'Plan', 'Profile']) {
        expect(find.text(label), findsOneWidget);
      }
    });
  }
}
