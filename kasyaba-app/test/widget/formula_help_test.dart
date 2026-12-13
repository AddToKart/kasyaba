import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/features/settings/screens/formulas_screen.dart';
import 'package:kasyaba/shared/widgets/formula_help.dart';

import 'support/qa_harness.dart';

void main() {
  testWidgets('the "?" opens the formula behind a number', (tester) async {
    await QaHarness().pumpScreen(
      tester,
      Scaffold(body: Center(child: Formulas.leftToSpend)),
    );

    expect(find.text('Personal spending'), findsNothing);
    await tester.tap(find.byIcon(Icons.help_outline_rounded));
    await qaSettle(tester);

    expect(find.text('Personal spending'), findsOneWidget);
    expect(find.text('What you can spend until payday.'), findsOneWidget);
    expect(find.text('Money in Personal spending \u2212 what you spent'), findsOneWidget);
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
    expect(find.text('About a day'), findsOneWidget);
    expect(find.text('Personal spending ÷ days until payday'), findsOneWidget);
    for (final item in Formulas.all) {
      await tester.scrollUntilVisible(
        find.text(item.title),
        300,
        scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
      );
      expect(find.text(item.title), findsWidgets, reason: item.title);
    }
    await tester.scrollUntilVisible(
      find.text('About a day'),
      -300,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
    );

    await tester.enterText(find.byKey(const ValueKey('formulas-search')), 'installment');
    await qaSettle(tester);
    expect(find.text('Each month'), findsOneWidget);
    expect(find.text('About a day'), findsNothing);

    // Each card can show a worked example.
    await tester.enterText(find.byKey(const ValueKey('formulas-search')), 'medyo');
    await qaSettle(tester);
    expect(
      find.byKey(const ValueKey('formula-sample-Kasya or not?')),
      findsOneWidget,
    );
    expect(find.text('₱50,000.00 ÷ ₱32,000.00 in Savings'), findsOneWidget);
    expect(find.textContaining('% → Hindi kasya'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('formulas-search')), 'zzzz');
    await qaSettle(tester);
    expect(find.byKey(const ValueKey('formulas-empty')), findsOneWidget);
  });
}
