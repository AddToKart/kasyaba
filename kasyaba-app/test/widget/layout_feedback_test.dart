// Toast position, the Home stats, the Plan tab and its add popups.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/plan/screens/plan_screen.dart';
import 'package:kasyaba/shared/widgets/app_state_widgets.dart';
import 'package:kasyaba/shared/widgets/kasyaba_card.dart';
import 'package:kasyaba/shared/widgets/kasyaba_toast.dart';
import 'package:kasyaba/shared/widgets/week_strip.dart';

import 'support/qa_harness.dart';

void main() {
  testWidgets('a toast sits just above the bottom bar', (tester) async {
    const barKey = ValueKey('bar');
    await QaHarness().pumpScreen(
      tester,
      Scaffold(
        extendBody: true,
        bottomNavigationBar: const SizedBox(key: barKey, height: 96),
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () =>
                  KasyabaToast.showSuccess(context, 'New expense added!'),
              child: const Text('Show'),
            ),
          ),
        ),
      ),
      viewport: const Size(400, 800),
    );

    await tester.tap(find.text('Show'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final card = find
        .ancestor(
          of: find.text('New expense added!'),
          matching: find.byType(Container),
        )
        .first;
    final gap =
        tester.getRect(find.byKey(barKey)).top - tester.getRect(card).bottom;
    expect(gap, inInclusiveRange(0, 24));
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  for (final tab in PlanTab.values) {
    testWidgets('Plan ${tab.name}: one calendar, above the tabs', (
      tester,
    ) async {
      await QaHarness().pumpScreen(
        tester,
        PlanScreen(tab: tab),
        overrides: qaDefaultDataOverrides(),
      );

      expect(find.byType(WeekStrip), findsOneWidget);
      expect(
        tester.getRect(find.byType(WeekStrip)).bottom,
        lessThan(tester.getRect(find.text('Goals')).top),
      );
      // Only the Bills calendar can be tapped to filter.
      expect(
        tester.widget<WeekStrip>(find.byType(WeekStrip)).onSelected != null,
        tab == PlanTab.bills,
      );
    });
  }

  testWidgets('Bills shows the filters and "No upcoming reminders"', (tester) async {
    final harness = QaHarness();
    harness.storage.values['onboarding_bills_$qaTestUserId'] = '["Rent"]';
    await harness.pumpScreen(
      tester,
      const PlanScreen(tab: PlanTab.bills),
      overrides: qaDefaultDataOverrides(),
    );

    for (final filter in ['Upcoming', 'Paid', 'Overdue']) {
      expect(find.text(filter), findsOneWidget);
    }
    expect(find.text('No upcoming reminders'), findsOneWidget);
    expect(find.textContaining('FROM YOUR SETUP'), findsNothing);
    expect(find.byType(ActionChip), findsNothing);
  });

  testWidgets('all three bill tabs show in full on a small phone', (
    tester,
  ) async {
    await QaHarness().pumpScreen(
      tester,
      const PlanScreen(tab: PlanTab.bills),
      overrides: qaDefaultDataOverrides(),
      viewport: const Size(360, 740),
    );

    for (final filter in ['Upcoming', 'Paid', 'Overdue']) {
      final rect = tester.getRect(find.text(filter));
      expect(rect.left, greaterThanOrEqualTo(20), reason: filter);
      expect(rect.right, lessThanOrEqualTo(340), reason: filter);
    }
  });

  testWidgets('tapping a day in the Plan calendar filters the bills', (
    tester,
  ) async {
    final now = DateTime.now();
    await QaHarness().pumpScreen(
      tester,
      const PlanScreen(tab: PlanTab.bills),
      overrides: qaDefaultDataOverrides(
        bills: [
          BillItem(
            id: 'b1',
            name: 'Internet',
            amount: 1500,
            dueDate: DateTime(now.year, now.month, now.day),
          ),
        ],
      ),
    );
    expect(find.text('Internet'), findsOneWidget);

    // Another day of the same week has nothing due.
    final other = weekOf(now).firstWhere((d) => !DateUtils.isSameDay(d, now));
    Finder day(DateTime date) => find.descendant(
      of: find.byType(WeekStrip),
      matching: find.text('${date.day}'),
    );
    await tester.tap(day(other));
    await qaSettle(tester);
    expect(find.text('Internet'), findsNothing);
    expect(find.textContaining('Nothing due on'), findsOneWidget);

    // Tapping it again shows everything.
    await tester.tap(day(other));
    await qaSettle(tester);
    expect(find.text('Internet'), findsOneWidget);
  });

  testWidgets('the empty Goals tab looks like the other empty tabs', (
    tester,
  ) async {
    await QaHarness().pumpScreen(
      tester,
      const PlanScreen(tab: PlanTab.goals),
      overrides: qaDefaultDataOverrides(),
    );

    expect(find.text('No savings goals yet'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.byType(KasyabaEmptyState),
        matching: find.byType(KasyabaCard),
      ),
      findsNothing,
    );
  });

}
