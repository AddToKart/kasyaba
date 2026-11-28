import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/settings/screens/settings_screen.dart';

import 'support/qa_harness.dart';

void main() {
  for (final schedule in ['5th & 20th', 'from 2026-11-17']) {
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
              paydayFrequency: 'weekly',
              paydaySchedule: schedule,
            ),
          ),
          budgetStatusProvider.overrideWith((ref) async => BudgetStatus.empty()),
        ],
      );

      await tester.tap(find.text('Set income'));
      await qaSettle(tester);

      expect(
        // Nov 17, 2026 is a Tuesday.
        find.text(schedule.startsWith('from ') ? 'Every Tuesday' : schedule),
        findsOneWidget,
      );
    });
  }
}
