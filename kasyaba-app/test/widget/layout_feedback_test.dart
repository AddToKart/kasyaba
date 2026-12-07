// Toast position, the Home stats, the Plan tab and its add popups.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/auth/auth_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/bills/screens/add_bill_screen.dart';
import 'package:kasyaba/features/budgets/screens/budgets_screen.dart';
import 'package:kasyaba/features/dashboard/widgets/money_lasts_card.dart';
import 'package:kasyaba/features/plan/screens/plan_screen.dart';
import 'package:kasyaba/features/transactions/screens/transactions_screen.dart';
import 'package:kasyaba/shared/widgets/app_state_widgets.dart';
import 'package:kasyaba/shared/widgets/kasyaba_card.dart';
import 'package:kasyaba/shared/widgets/kasyaba_toast.dart';
import 'package:kasyaba/shared/widgets/popup_form.dart';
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

  for (final scale in const [1.0, 1.3]) {
    testWidgets('"Your money lasts" is never cut off (text scale $scale)', (
      tester,
    ) async {
      await QaHarness().pumpScreen(
        tester,
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: MoneyLastsCard(days: 45, onTap: () {}),
          ),
        ),
        viewport: const Size(320, 700),
        textScaler: TextScaler.linear(scale),
      );

      final label = find.text('Your money lasts');
      expect(
        tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
        isFalse,
      );
      final card = find
          .ancestor(of: label, matching: find.byType(Container))
          .first;
      expect(
        tester.getRect(label).right,
        lessThanOrEqualTo(tester.getRect(card).right),
      );
    });
  }

  for (final hasTransfer in const [true, false]) {
    testWidgets('Activity explains transfers (transfer: $hasTransfer)', (
      tester,
    ) async {
      final today = DateUtils.dateOnly(DateTime.now());
      TransactionEntry entry(String id, String type, double amount) =>
          TransactionEntry(
            id: id,
            title: 'Entry $id',
            amount: amount,
            isExpense: type == 'expense',
            type: type,
            categoryName: type == 'expense' ? 'Food' : type,
            date: today,
          );
      await QaHarness().pumpScreen(
        tester,
        const TransactionsScreen(),
        overrides: qaDefaultDataOverrides(
          transactions: [
            entry('in', 'income', 800),
            entry('out', 'expense', 150),
            if (hasTransfer) entry('move', 'transfer', 500),
          ],
        ),
        viewport: const Size(360, 800),
      );

      // The transfer is in neither total.
      expect(find.text('₱800'), findsOneWidget);
      expect(find.text('₱150'), findsOneWidget);
      expect(
        find.textContaining('₱500 moved between your wallets'),
        hasTransfer ? findsOneWidget : findsNothing,
      );
    });
  }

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

  testWidgets('Bills shows the filters and "No bills yet"', (tester) async {
    final harness = QaHarness();
    harness.storage.values['onboarding_bills_$qaTestUserId'] = '["Rent"]';
    await harness.pumpScreen(
      tester,
      const PlanScreen(tab: PlanTab.bills),
      overrides: qaDefaultDataOverrides(),
    );

    for (final filter in ['All', 'Upcoming', 'Paid', 'Overdue']) {
      expect(find.text(filter), findsOneWidget);
    }
    expect(find.text('No bills yet'), findsOneWidget);
    expect(find.textContaining('FROM YOUR SETUP'), findsNothing);
    expect(find.byType(ActionChip), findsNothing);
  });

  testWidgets('all four bill filters show in full on a small phone', (
    tester,
  ) async {
    await QaHarness().pumpScreen(
      tester,
      const PlanScreen(tab: PlanTab.bills),
      overrides: qaDefaultDataOverrides(),
      viewport: const Size(360, 740),
    );

    for (final filter in ['All', 'Upcoming', 'Paid', 'Overdue']) {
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

  testWidgets('New budget opens as a popup that closes', (tester) async {
    await QaHarness().pumpScreen(
      tester,
      QaSheetLauncher(label: 'Add budget', onLaunch: showCreateBudgetSheet),
      overrides: qaDefaultDataOverrides(),
    );

    await tester.tap(find.text('Add budget'));
    await qaSettle(tester);
    expect(find.byType(KasyabaPopupForm), findsOneWidget);
    expect(find.text('Set a budget'), findsOneWidget);
    expect(find.byKey(const ValueKey('budget-limit')), findsOneWidget);
    // The screen behind stays visible around the popup.
    expect(find.text('Add budget'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await qaSettle(tester);
    expect(find.byType(KasyabaPopupForm), findsNothing);
  });

  testWidgets('New bill suggests the bills picked during setup first', (
    tester,
  ) async {
    final harness = QaHarness();
    harness.storage.values['onboarding_bills_$qaTestUserId'] =
        '["Tuition","Load and data"]';
    await harness.pumpScreen(
      tester,
      const AddBillScreen(),
      overrides: qaDefaultDataOverrides(
        // One of the picks has been added, so it is no longer pushed forward.
        bills: [
          BillItem(
            id: 'b1',
            name: 'Load and data',
            amount: 300,
            dueDate: DateTime.now(),
          ),
        ],
      ),
    );
    ProviderScope.containerOf(
      tester.element(find.byType(AddBillScreen)),
    ).read(authProvider);
    await qaSettle(tester);

    Offset at(String name) => tester.getTopLeft(find.text(name));
    expect(find.text('Load and data'), findsNothing);
    expect(at('Tuition').dy, lessThanOrEqualTo(at('Rent').dy));
    expect(
      at('Tuition').dy < at('Rent').dy || at('Tuition').dx < at('Rent').dx,
      isTrue,
    );
    expect(find.text('Electricity'), findsOneWidget);
  });
}
