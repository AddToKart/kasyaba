import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/features/plan/screens/plan_screen.dart';

import 'support/qa_harness.dart';

void main() {
  for (final mode in <ThemeMode>[ThemeMode.dark, ThemeMode.light]) {
    for (final tab in PlanTab.values) {
      testWidgets('Plan ${tab.label} lays out in ${mode.name}', (tester) async {
        await QaHarness().pumpScreen(
          tester,
          PlanScreen(tab: tab),
          overrides: qaDefaultDataOverrides(),
          themeMode: mode,
        );

        // One shared header; the embedded screen must not repeat its own.
        expect(find.text('Plan'), findsOneWidget);
        expect(find.text(tab.label), findsOneWidget);
        expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
        expect(find.byIcon(Icons.chevron_left_rounded), findsNothing);
      });
    }
  }

  testWidgets('Plan has no + above; each tab adds its own', (tester) async {
    await QaHarness().pumpScreen(
      tester,
      const PlanScreen(tab: PlanTab.goals),
      overrides: qaDefaultDataOverrides(),
    );
    expect(find.bySemanticsLabel('Add to plan'), findsNothing);
    expect(find.byIcon(Icons.add_rounded), findsOneWidget);
    expect(find.byKey(const ValueKey('add-goal')), findsOneWidget);
    expect(find.text('Add a goal'), findsOneWidget);

    await QaHarness().pumpScreen(
      tester,
      const PlanScreen(tab: PlanTab.bills),
      overrides: qaDefaultDataOverrides(),
    );
    expect(find.bySemanticsLabel('Add to plan'), findsNothing);
    expect(find.byKey(const ValueKey('add-bill')), findsOneWidget);
    expect(find.text('Add Reminder'), findsOneWidget);
  });
}
