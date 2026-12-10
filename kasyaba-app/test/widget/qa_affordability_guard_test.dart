// Regression coverage for the KasyaBa? purchase check:
//  * live-data failure is visible and blocks the check
//  * only Savings is counted, never the money for bills
//  * the whole flow runs from the keypad to a verdict on the device

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kasyaba/core/providers/allocation_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/kasyaba/screens/kasya_check_screen.dart';
import 'package:kasyaba/shared/widgets/pill_button.dart';

import 'support/qa_harness.dart';

const _phone = Size(800, 1600);

Future<void> _type(WidgetTester tester, String amount) async {
  await tester.enterText(find.byKey(const ValueKey('kasya-amount')), amount);
  await tester.pump();
}

PillButton _checkButton(WidgetTester tester) =>
    tester.widget<PillButton>(find.widgetWithText(PillButton, 'Check it'));

Future<QaHarness> _open(
  WidgetTester tester, {
  List<Override>? overrides,
}) async {
  final harness = QaHarness();
  await harness.pumpScreen(
    tester,
    const KasyaCheckScreen(),
    overrides: overrides ?? qaDefaultDataOverrides(),
    viewport: _phone,
  );
  return harness;
}

void main() {
  testWidgets('a data error shows the warning and disables the check', (
    tester,
  ) async {
    await _open(
      tester,
      overrides: <Override>[
        allocationProvider.overrideWith(
          (ref) async => throw StateError('qa split offline'),
        ),
        plannedTransactionsProvider.overrideWith(
          (ref) async => const <TransactionEntry>[],
        ),
        billsProvider.overrideWith((ref) async => const <BillItem>[]),
      ],
    );

    await _type(tester, '500');
    await qaSettle(tester);

    expect(
      find.text('Your numbers could not be loaded. Reconnect and try again.'),
      findsOneWidget,
    );
    expect(_checkButton(tester).onPressed, isNull);
  });

  testWidgets('before setup there is no Savings to check against', (
    tester,
  ) async {
    await _open(
      tester,
      overrides: qaDefaultDataOverrides(split: SplitSummary.empty()),
    );

    await _type(tester, '500');
    await qaSettle(tester);

    expect(find.byKey(const ValueKey('kasya-needs-setup')), findsOneWidget);
    expect(_checkButton(tester).onPressed, isNull);
  });

  testWidgets('Personal spending is checked unless Savings is chosen', (
    tester,
  ) async {
    await _open(tester);

    expect(find.text('₱1,200.00 in Personal spending now'), findsOneWidget);
    await _type(tester, '600');
    await tester.tap(find.text('Check it'));
    await qaSettle(tester);

    expect(find.text('Kasya.'), findsOneWidget);
    expect(find.text('From Personal spending'), findsOneWidget);
    expect(find.text('You keep ₱600.00'), findsOneWidget);
    expect(find.text('Plan to buy it from Personal spending'), findsOneWidget);
  });

  testWidgets('"Others" takes a typed number of months', (tester) async {
    await _open(tester);
    await _type(tester, '9000');
    await tester.tap(find.text('Installment'));
    await qaSettle(tester);
    expect(find.text('24m'), findsNothing);
    await tester.tap(find.text('Others'));
    await qaSettle(tester);
    await tester.tap(find.byKey(const ValueKey('kasya-date')));
    await qaSettle(tester);
    await tester.tap(find.text('OK'));
    await qaSettle(tester);
    // No months typed yet.
    expect(_checkButton(tester).onPressed, isNull);

    await tester.enterText(find.byKey(const ValueKey('kasya-months')), '18');
    await tester.pump();
    await tester.tap(find.text('Check it'));
    await qaSettle(tester);

    expect(find.text('18 MONTHLY PAYMENTS'), findsOneWidget);
    expect(find.textContaining('payments to my plan'), findsNothing);
    expect(find.text('Save for it as a goal'), findsOneWidget);
  });

  testWidgets('Savings, when chosen, is judged on its own', (tester) async {
    final harness = await _open(tester);

    expect(_checkButton(tester).onPressed, isNull);
    await tester.tap(find.text('Savings'));
    await qaSettle(tester);

    // ₱25,000 is in Savings; the ₱65,000 held for bills is never counted.
    await _type(tester, '20000');
    await qaSettle(tester);
    // Nothing is judged until "Check it".
    expect(find.textContaining(RegExp('kasya ·|% of')), findsNothing);

    await tester.tap(find.text('Check it'));
    await qaSettle(tester);

    expect(find.text('Medyo Kasya.'), findsOneWidget);
    expect(find.text('From Savings'), findsOneWidget);
    expect(find.text('You keep ₱5,000.00'), findsOneWidget);
    expect(find.text('PAY IN FULL'), findsOneWidget);
    expect(find.text('Plan to buy it from Savings'), findsOneWidget);
    expect(find.text('Save for it as a goal'), findsOneWidget);
    expect(find.textContaining('Remind me on'), findsOneWidget);
    expect(harness.adapter.calls('POST', '/forecasting/purchase-check'), isEmpty);

    // The tip switches to the shortest installment that becomes Kasya. A plan
    // has no date yet, so Try asks for one before checking it.
    await tester.tap(find.text('Try'));
    await qaSettle(tester);
    expect(find.text('First installment due'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await qaSettle(tester);
    expect(find.text('Kasya.'), findsOneWidget);
    expect(find.text('3 MONTHLY PAYMENTS'), findsOneWidget);
  });

  testWidgets('no verdict appears while the price is typed', (tester) async {
    await _open(tester);

    for (final amount in ['5', '500', '10000', '8653486']) {
      await _type(tester, amount);
      await qaSettle(tester);
      expect(
        find.textContaining(RegExp('hindi|medyo|% of', caseSensitive: false)),
        findsNothing,
        reason: amount,
      );
    }
    expect(_checkButton(tester).onPressed, isNotNull);
  });

  testWidgets('more than Savings says when it would be enough', (tester) async {
    await _open(tester);

    await tester.tap(find.text('Savings'));
    await qaSettle(tester);
    await _type(tester, '30000');
    await tester.tap(find.text('Check it'));
    await qaSettle(tester);

    expect(find.text('Hindi Kasya.'), findsOneWidget);
    expect(find.text('Short by ₱5,000.00'), findsOneWidget);
    expect(find.textContaining('after 1 more payday'), findsOneWidget);
  });
}
