import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/settings/screens/settings_screen.dart';

import 'support/qa_harness.dart';

void main() {
  for (final (frequency, schedule, shown) in [
    ('semi-monthly', '5th & 20th', ['5th', '20th']),
    // Nov 17, 2026 is a Tuesday.
    ('weekly', 'from 2026-11-17', ['Every Tuesday']),
  ]) {
    testWidgets('salary settings open with the schedule "$schedule"', (
      tester,
    ) async {
      await QaHarness().pumpScreen(
        tester,
        const SettingsScreen(),
        overrides: [
          userProfileProvider.overrideWith(
            (ref) async => UserProfile(
              id: qaTestUserId,
              email: qaTestEmail,
              paydayFrequency: frequency,
              paydaySchedule: schedule,
            ),
          ),
          budgetStatusProvider.overrideWith((ref) async => BudgetStatus.empty()),
        ],
      );

      await tester.tap(find.text('Set income'));
      await qaSettle(tester);

      for (final text in shown) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text('Custom / Other'), findsNothing);
    });
  }
}
