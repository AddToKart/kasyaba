import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/features/splash/screens/splash_screen.dart';
import 'package:kasyaba/shared/widgets/app_state_widgets.dart';
import 'package:kasyaba/shared/widgets/pill_button.dart';

void main() {
  testWidgets('splash screen shows the logo and name, as in Figma', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SplashScreen()));

    expect(find.bySemanticsLabel('Kasyaba, loading'), findsOneWidget);
    expect(find.byType(Image), findsNWidgets(2));
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('empty state renders its copy and fires the action', (
    tester,
  ) async {
    var tapped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KasyabaEmptyState(
            title: 'No transactions yet',
            message: 'Add your first income or expense to get started.',
            icon: Icons.receipt_long_outlined,
            action: PillButton(
              label: 'Add transaction',
              onPressed: () => tapped = true,
              expand: false,
            ),
          ),
        ),
      ),
    );

    expect(find.text('No transactions yet'), findsOneWidget);
    expect(find.text('Add your first income or expense to get started.'), findsOneWidget);

    await tester.tap(find.text('Add transaction'));
    expect(tapped, isTrue);
  });
}
