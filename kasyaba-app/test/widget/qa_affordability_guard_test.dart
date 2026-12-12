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
  await qaNamePurchase(tester);
}

Future<void> _payFromSavings(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('kasya-from')));
  await qaSettle(tester);
  await tester.tap(find.byKey(const ValueKey('kasya-from-savings')));
  await qaSettle(tester);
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

    expect(
      tester.widget<Text>(find.byKey(const ValueKey('kasya-from'))).data,
      'Personal spending',
    );
    await _type(tester, '600');
    await tester.tap(find.text('Check it'));
    await qaSettle(tester);

    // ₱600 of the ₱1,200 there is: exactly half stays "Kasya".
    expect(find.text('Kasya!'), findsOneWidget);
    expect(find.text('You can buy it.'), findsOneWidget);
    expect(find.text('Your Personal spending'), findsOneWidget);
    expect(find.text('Left after'), findsOneWidget);
    expect(find.text('₱600.00'), findsOneWidget);
    expect(
      find.textContaining('You still have about', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Save for it as a goal'), findsNothing);

    // The "?" next to the answer opens the sum.
    await tester.tap(find.byKey(const ValueKey('kasya-explain-icon')));
    await qaSettle(tester);
    expect(find.text('Your Personal spending right now'), findsOneWidget);
    expect(find.text('₱1,200.00 − ₱600.00'), findsOneWidget);
    expect(find.text('Per day until payday'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await qaSettle(tester);

    await tester.tap(find.text('Check another'));
    await qaSettle(tester);
    expect(find.text('Check it'), findsOneWidget);
    expect(_checkButton(tester).onPressed, isNull);
  });

  testWidgets('"Others" takes a typed number of months', (tester) async {
    await _open(tester);
    await _type(tester, '9000');
    await tester.tap(find.text('Installment'));
    await qaSettle(tester);
    expect(find.text('24 mos'), findsNothing);
    await tester.tap(find.text('Other'));
    await qaSettle(tester);
    await tester.enterText(find.byKey(const ValueKey('kasya-months')), '18');
    await tester.pump();
    await tester.tap(find.text('Done'));
    await qaSettle(tester);
    expect(find.text('18 mos'), findsOneWidget);
    await tester.tap(find.text('Check it'));
    await qaSettle(tester);

    expect(
      find.textContaining('for 18 months', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('payments to my plan'), findsNothing);
    await tester.tap(find.text('How did we get this?'));
    await qaSettle(tester);
    expect(find.text('₱9,000.00 ÷ 18 months'), findsOneWidget);
    expect(find.text('Left each month'), findsOneWidget);
  });

  testWidgets('Savings, when chosen, is judged on its own', (tester) async {
    final harness = await _open(tester);

    expect(_checkButton(tester).onPressed, isNull);
    await _payFromSavings(tester);

    // ₱25,000 is in Savings; the ₱65,000 held for bills is never counted.
    await _type(tester, '20000');
    await qaSettle(tester);
    // Nothing is judged until "Check it".
    expect(find.textContaining(RegExp('kasya ·|% of')), findsNothing);

    await tester.tap(find.text('Check it'));
    await qaSettle(tester);

    expect(find.text('Medyo kasya.'), findsOneWidget);
    expect(find.text('Your Savings'), findsOneWidget);
    expect(find.text('₱5,000.00'), findsOneWidget);
    expect(find.textContaining('Plan to buy it'), findsNothing);
    // Whatever the answer, the only way on is Done (or checking another).
    expect(find.text('Save for it as a goal'), findsNothing);
    expect(find.textContaining('Remind me on'), findsNothing);
    expect(find.text('Done'), findsOneWidget);
    expect(harness.adapter.calls('POST', '/forecasting/purchase-check'), isEmpty);

    await tester.tap(find.text('How did we get this?'));
    await qaSettle(tester);
    expect(find.text('₱25,000.00 − ₱20,000.00'), findsOneWidget);
    // A day's money is not worked out from Savings.
    expect(find.text('Per day until payday'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('kasya-rule-chosen')),
        matching: find.text('Less than half of your Savings is left.'),
      ),
      findsOneWidget,
    );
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

    await _payFromSavings(tester);
    await _type(tester, '30000');
    await tester.tap(find.text('Check it'));
    await qaSettle(tester);

    expect(find.text('Hindi kasya.'), findsOneWidget);
    expect(find.text('Short by'), findsOneWidget);
    expect(
      find.textContaining('₱5,000.00 more to buy this', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.text('How did we get this?'));
    await qaSettle(tester);
    expect(find.textContaining('You would have enough on'), findsOneWidget);
  });
}
