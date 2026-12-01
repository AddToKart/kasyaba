// Regression coverage for the KasyaBa? purchase check:
//  * live-data failure is visible and blocks the check
//  * the whole flow runs from the keypad to a verdict on the device
//  * no salary is fabricated when the profile has none

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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
        dashboardProvider.overrideWith(
          (ref) async => throw StateError('qa dashboard offline'),
        ),
        accountsProvider.overrideWith((ref) async => const <Account>[]),
        plannedTransactionsProvider.overrideWith(
          (ref) async => const <TransactionEntry>[],
        ),
        accountBalancesProvider.overrideWith(
          (ref) async => const <String, double>{},
        ),
        billsProvider.overrideWith((ref) async => const <BillItem>[]),
        goalsProvider.overrideWith((ref) async => const <SavingsGoal>[]),
        userProfileProvider.overrideWith((ref) async => qaDefaultProfile()),
      ],
    );

    await _type(tester, '500');
    await qaSettle(tester);

    expect(
      find.text('Live account data is unavailable. Reconnect and try again.'),
      findsOneWidget,
    );
    expect(_checkButton(tester).onPressed, isNull);
    expect(find.textContaining('of your safe money'), findsNothing);
  });

  testWidgets('keypad to verdict, from the money on the device', (
    tester,
  ) async {
    final harness = await _open(tester);

    expect(_checkButton(tester).onPressed, isNull);

    // Safe cash is the ₱12,345.67 fixture balance (no bills or goals).
    await _type(tester, '10000');
    await qaSettle(tester);
    // Nothing is judged until "Check it".
    expect(find.textContaining(RegExp('kasya ·|% of')), findsNothing);

    await tester.tap(find.text('Check it'));
    await qaSettle(tester);

    expect(find.text('Medyo Kasya.'), findsOneWidget);
    expect(find.text('PAY IN FULL'), findsOneWidget);
    expect(find.text('Add as planned expense'), findsOneWidget);
    expect(find.text('Save for it as a goal'), findsOneWidget);
    expect(find.textContaining('Remind me on'), findsOneWidget);
    expect(find.textContaining('45,000'), findsNothing);
    // The money until payday is worked out on the device. The purchase check
    // is asked once, for goal delays and timing from the saving habits.
    expect(
      harness.adapter.calls('POST', '/forecasting/purchase-check'),
      hasLength(1),
    );
    expect(find.text('If you buy it'), findsOneWidget);
    expect(find.textContaining('cannot be estimated yet'), findsOneWidget);

    // The tip switches to the shortest installment that becomes Kasya. A plan
    // has no date yet, so Try asks for one before checking it.
    await tester.tap(find.text('Try'));
    await qaSettle(tester);
    expect(find.text('First installment due'), findsOneWidget);
    expect(find.text('PAY IN INSTALLMENT (3 MONTHS)'), findsNothing);

    // Cancelling leaves the full-price result as it was.
    await tester.tap(find.text('Cancel'));
    await qaSettle(tester);
    expect(find.text('PAY IN FULL'), findsOneWidget);

    await tester.tap(find.text('Try'));
    await qaSettle(tester);
    await tester.tap(find.text('OK'));
    await qaSettle(tester);
    expect(find.text('Kasya.'), findsOneWidget);
    expect(find.text('PAY IN INSTALLMENT (3 MONTHS)'), findsOneWidget);

    await tester.ensureVisible(find.byIcon(Icons.info_outline_rounded));
    await tester.tap(find.byIcon(Icons.info_outline_rounded));
    await qaSettle(tester);
    expect(find.text('How we calculate?'), findsOneWidget);
    expect(find.text('Test your purchase'), findsOneWidget);
  });

  testWidgets('no verdict appears while the price is typed', (tester) async {
    await _open(tester);

    // From far within the safe cash to far beyond it.
    for (final amount in ['5', '500', '10000', '8653486']) {
      await _type(tester, amount);
      await qaSettle(tester);
      expect(
        find.textContaining(RegExp('until payday', caseSensitive: false)),
        findsNothing,
        reason: amount,
      );
      expect(
        find.textContaining(RegExp('hindi|medyo|% of', caseSensitive: false)),
        findsNothing,
        reason: amount,
      );
    }
    // The answer is still one tap away.
    expect(_checkButton(tester).onPressed, isNotNull);
  });

  testWidgets('a price above safe cash is Hindi Kasya with the shortfall', (
    tester,
  ) async {
    await _open(tester);

    await _type(tester, '20000');
    await tester.tap(find.text('Check it'));
    await qaSettle(tester);

    expect(find.text('Hindi Kasya.'), findsOneWidget);
    expect(find.text('Short by ₱7,654.33'), findsOneWidget);
  });
}
