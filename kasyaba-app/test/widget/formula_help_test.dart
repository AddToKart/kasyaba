import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/shared/widgets/formula_help.dart';

import 'support/qa_harness.dart';

void main() {
  testWidgets('the "?" opens the formula behind a number', (tester) async {
    await QaHarness().pumpScreen(
      tester,
      Scaffold(body: Center(child: Formulas.safeToSpend)),
    );

    expect(find.text('HOW WE WORK IT OUT'), findsNothing);
    await tester.tap(find.byIcon(Icons.help_outline_rounded));
    await qaSettle(tester);

    expect(find.text('Safe to spend'), findsOneWidget);
    expect(find.text('HOW WE WORK IT OUT'), findsOneWidget);
    expect(find.text('− bills due before your next pay'), findsOneWidget);
  });

  testWidgets('daily budget names its formula', (tester) async {
    await QaHarness().pumpScreen(
      tester,
      Scaffold(body: Center(child: Formulas.dailyLimit)),
    );

    await tester.tap(find.byIcon(Icons.help_outline_rounded));
    await qaSettle(tester);

    expect(find.text('Safe to spend ÷ days until your next pay'), findsOneWidget);
  });
}
