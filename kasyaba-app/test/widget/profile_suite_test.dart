import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/app_info.dart';
import 'package:kasyaba/core/auth/auth_provider.dart';
import 'package:kasyaba/core/notifications/notification_preferences.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/storage/secure_storage_service.dart';
import 'package:kasyaba/features/settings/screens/notification_settings_screen.dart';
import 'package:kasyaba/features/settings/screens/delete_account_screen.dart';
import 'package:kasyaba/features/settings/screens/privacy_about_screen.dart';
import 'package:kasyaba/shared/widgets/figma_toggle_switch.dart';

class FakeAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  FakeAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeSecureStorage extends SecureStorageService {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> readRaw(String key) async => values[key];

  @override
  Future<void> writeRaw(String key, String value) async {
    values[key] = value;
  }
}

void main() {
  group('1:1 Figma Profile Suite Tests', () {
    testWidgets(
      'NotificationSettingsScreen renders persisted notification groups and time picker',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              userProfileProvider.overrideWith(
                (ref) async => const UserProfile(
                  id: 'user-profile-test',
                  email: 'kurt@kasyaba.ph',
                  displayName: 'Kurt C.',
                  salaryAmount: 50000.0,
                  paydayFrequency: 'semi-monthly',
                  paydaySchedule: '15th & 30th',
                ),
              ),
            ],
            child: const MaterialApp(home: NotificationSettingsScreen()),
          ),
        );

        await tester.pumpAndSettle();

        // Header
        expect(find.text('Notifications'), findsOneWidget);

        // Group 1
        expect(find.text('Bill reminders'), findsOneWidget);
        expect(find.text('Before each bill is due'), findsOneWidget);
        expect(find.text('Remind me '), findsOneWidget);
        expect(find.text('1 day before'), findsOneWidget);
        // Budgets and the balance forecast are gone, and so are their alerts.
        expect(find.text('Budget alerts'), findsNothing);
        expect(find.text('Pay reminder'), findsOneWidget);
        // The profile's pay schedule is not used: only the days the person picks.
        expect(
          find.text('Pick the days you want to be asked'),
          findsOneWidget,
        );
        expect(find.text('On the 15th & 30th'), findsNothing);

        // Group 2
        expect(find.text('Goal milestones'), findsOneWidget);
        expect(find.text('Progress at 25%, 50%, 75% and delays'), findsOneWidget);
        expect(find.text('Weekly summary'), findsOneWidget);
        // No schedule text under the weekly, daily and savings toggles.
        expect(find.text('Every Sunday evening'), findsNothing);
        expect(find.textContaining('8:00 PM'), findsNothing);
        expect(find.textContaining('Wednesdays'), findsNothing);
        expect(find.text('"Ano ang ginastos mo today?"'), findsOneWidget);
        expect(find.text('"Do you want to save money?"'), findsOneWidget);

        // Time picker row & footnote
        expect(find.text('Time'), findsOneWidget);
        expect(find.text('9:00 AM'), findsOneWidget);
        expect(
          find.text(
            'Reminders are scheduled on your device, so they work offline.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'DeleteAccountScreen renders 1:1 Figma danger layout, bullets, and confirmation input',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                (ref) => FakeAuthNotifier(
                  const AuthState(
                    isAuthenticated: true,
                    userId: 'test-user',
                    hasPassword: true,
                  ),
                ),
              ),
            ],
            child: const MaterialApp(home: DeleteAccountScreen()),
          ),
        );

        await tester.pumpAndSettle();

        expect(find.text('Delete your account?'), findsOneWidget);
        // The waiting period is explained before anything is asked.
        expect(find.textContaining('30 days after you ask'), findsOneWidget);
        expect(
          find.textContaining('Signing in again lets you keep your account'),
          findsOneWidget,
        );
        expect(find.text('Download my data first'), findsOneWidget);
        expect(find.text('Type'), findsOneWidget);
        expect(find.text('Password'), findsOneWidget);
        expect(find.text('Delete account and data'), findsOneWidget);
      },
    );
  });

  group('Persisted profile controls', () {
    testWidgets('notification controls persist preference changes', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final storage = _FakeSecureStorage();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStorageProvider.overrideWithValue(storage),
            userProfileProvider.overrideWith(
              (ref) async => const UserProfile(
                id: 'user-notification-test',
                email: 'kurt@kasyaba.ph',
                displayName: 'Kurt C.',
                paydayFrequency: 'semi-monthly',
                paydaySchedule: '15th & 30th',
              ),
            ),
          ],
          child: const MaterialApp(home: NotificationSettingsScreen()),
        ),
      );

      await tester.pumpAndSettle();

      await tester.tap(find.text('1 day before'));
      await tester.pumpAndSettle();
      expect(
        storage.values[NotificationPreferencesNotifier.remindDaysBeforeKey],
        '2',
      );

      await tester.tap(find.byType(FigmaToggleSwitch).first);
      await tester.pumpAndSettle();
      expect(
        storage.values[NotificationPreferencesNotifier.billRemindersKey],
        'false',
      );

      await tester.tap(find.byType(FigmaToggleSwitch).at(1));
      await tester.pumpAndSettle();
      expect(
        storage.values[NotificationPreferencesNotifier.paydayReminderKey],
        'false',
      );

      await tester.tap(find.byType(FigmaToggleSwitch).at(2));
      await tester.pumpAndSettle();
      expect(
        storage.values[NotificationPreferencesNotifier.goalMilestonesKey],
        'false',
      );

      await tester.tap(find.byType(FigmaToggleSwitch).at(3));
      await tester.pumpAndSettle();
      expect(
        storage.values[NotificationPreferencesNotifier.weeklySummaryKey],
        'true',
      );
    });

    testWidgets('AboutScreen shows only the app details and terms', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: AboutScreen()));
      await tester.pumpAndSettle();

      expect(find.text('About KasyaBa?'), findsOneWidget);
      expect(find.text('Version'), findsOneWidget);
      expect(find.text(kAppVersionLabel), findsOneWidget);
      expect(find.text('Read'), findsOneWidget);
      expect(find.text('Your numbers stay yours'), findsNothing);
      expect(find.text('What we keep'), findsNothing);
      expect(find.text('Privacy policy'), findsNothing);

      await tester.tap(find.text('Terms of service'));
      await tester.pumpAndSettle();
      expect(find.text('Terms of Service'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    });

    testWidgets('PrivacyPolicyScreen shows only the privacy policy', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: PrivacyPolicyScreen()),
      );

      await tester.pumpAndSettle();

      // Verify Header & Hero Card
      expect(find.text('Privacy policy'), findsOneWidget);
      expect(find.text('Your numbers stay yours'), findsOneWidget);
      expect(
        find.text(
          'Your records live on our server. Your money figures are plain sums of those records. Your data is never shared with third-party advertisers, trackers, or commercial AI models.',
        ),
        findsOneWidget,
      );

      // Verify "What we keep" section
      expect(find.text('What we keep'), findsOneWidget);
      expect(find.text('Your records'), findsOneWidget);
      expect(find.text('Server-backed with offline cache'), findsOneWidget);
      expect(find.text('Calculations'), findsOneWidget);
      expect(
        find.text('Plain sums, on our server and your device'),
        findsOneWidget,
      );
      expect(find.text('AI'), findsOneWidget);
      expect(find.text('None (just plain math)'), findsOneWidget);

      // The summary is on the page itself.
      expect(
        find.textContaining('Online-first + on-device math'),
        findsOneWidget,
      );
      expect(
        find.textContaining('encrypted in transit (HTTPS/TLS)'),
        findsOneWidget,
      );
      expect(find.text('Read full policy'), findsOneWidget);

      // Nothing from About is shown here.
      expect(find.text('Version'), findsNothing);
      expect(find.text(kAppVersionLabel), findsNothing);
      expect(find.text('Terms of service'), findsNothing);
    });
  });
}
