// The split screens on a small phone, in the states that carry the most text.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/allocation_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/dashboard/screens/dashboard_screen.dart';
import 'package:kasyaba/features/kasyaba/screens/kasya_check_screen.dart';
import 'package:kasyaba/features/setup/screens/my_setup_screen.dart';
import 'package:kasyaba/features/setup/screens/setup_screen.dart';
import 'package:kasyaba/features/transactions/screens/add_transaction_screen.dart';

import 'support/qa_harness.dart';

const _small = Size(360, 740);

void main() {
  final states = {
    'confirmed pay': qaSplitJson(),
    'payday': qaSplitJson(paid: false),
    'payday with Savings owed': qaSplitJson(paid: false, owedToSavings: 500),
    'used up': qaSplitJson(wantsLeft: 0, owedToSavings: 500),
    'a short part': qaSplitJson(needsLeft: -2500),
  };
  final screens = <String, Widget>{
    'Home': const DashboardScreen(),
    'My setup': const MySetupScreen(),
    'Add expense': const AddTransactionScreen(),
    'KasyaBa?': const KasyaCheckScreen(),
    'Quick setup': const SetupScreen(),
  };

  for (final screen in screens.entries) {
    for (final state in states.entries) {
      testWidgets('${screen.key} fits a small phone: ${state.key}', (
        tester,
      ) async {
        await QaHarness().pumpScreen(
          tester,
          screen.value,
          overrides: qaDefaultDataOverrides(
            split: SplitSummary.fromJson(state.value),
            bills: [
              BillItem(
                id: 'b1',
                name: 'Electricity and water for the apartment',
                amount: 1234567.89,
                dueDate: DateTime(2027, 1, 5),
                recurrence: 'monthly',
              ),
            ],
          ),
          viewport: _small,
        );
        // The rest of a long page is built as it is scrolled to.
        final list = find.byType(Scrollable);
        if (list.evaluate().isNotEmpty) {
          for (var i = 0; i < 6; i++) {
            await tester.drag(list.first, const Offset(0, -500));
            await tester.pump();
          }
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
