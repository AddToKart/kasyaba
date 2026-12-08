import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/features/settings/screens/formulas_screen.dart';
import 'package:kasyaba/shared/widgets/formula_help.dart';

import 'support/qa_harness.dart';

void main() {
  testWidgets('the "?" opens the formula behind a number', (tester) async {
    await QaHarness().pumpScreen(
      tester,
      Scaffold(body: Center(child: Formulas.safeToSpend)),
    );

    expect(find.text('How we calculate'), findsNothing);
    await tester.tap(find.byIcon(Icons.help_outline_rounded));
    await qaSettle(tester);

    expect(find.text('Money after bills'), findsOneWidget);
    expect(find.text('How we calculate'), findsOneWidget);
    expect(find.text('− bills due before your next pay'), findsOneWidget);
  });

  testWidgets('daily budget names its formula', (tester) async {
    await QaHarness().pumpScreen(
      tester,
      Scaffold(body: Center(child: Formulas.dailyLimit)),
    );

    await tester.tap(find.byIcon(Icons.help_outline_rounded));
    await qaSettle(tester);

    expect(find.text('Money after bills ÷ days until your next pay'), findsOneWidget);
  });

  testWidgets('"How we calculate" lists every formula and can be searched', (
    tester,
  ) async {
    await QaHarness().pumpScreen(
      tester,
      const FormulasScreen(),
      viewport: const Size(400, 6000),
    );

    // Every formula is on the page, with its lines.
    expect(find.text('Daily budget'), findsOneWidget);
    expect(find.text('Money after bills ÷ days until your next pay'), findsOneWidget);
    for (final item in Formulas.all) {
      await tester.scrollUntilVisible(
        find.text(item.title),
        300,
        scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
      );
      expect(find.text(item.title), findsWidgets, reason: item.title);
    }
    await tester.scrollUntilVisible(
      find.text('Daily budget'),
      -300,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
    );

    await tester.enterText(find.byKey(const ValueKey('formulas-search')), 'interest');
    await qaSettle(tester);
    expect(find.text('Total interest'), findsOneWidget);
    expect(find.text('Daily budget'), findsNothing);

    // Each card can show a worked example, e.g. a ₱50,000 phone.
    await tester.enterText(find.byKey(const ValueKey('formulas-search')), 'phone');
    await qaSettle(tester);
    expect(
      find.byKey(const ValueKey('formula-sample-Kasya, Medyo kasya, Hindi kasya')),
      findsOneWidget,
    );
    expect(find.text('× 100 = 156.25%'), findsOneWidget);
    expect(find.text('= Hindi kasya (over 100%)'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('formulas-search')), 'zzzz');
    await qaSettle(tester);
    expect(find.byKey(const ValueKey('formulas-empty')), findsOneWidget);
  });
}
