import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/auth/auth_provider.dart';
import 'package:kasyaba/core/providers/allocation_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/settings/screens/settings_screen.dart';
import 'package:kasyaba/features/settings/screens/backup_export_screen.dart';
import 'package:kasyaba/features/settings/widgets/data_backup_sheets.dart';

import 'support/qa_harness.dart';

class FakeAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  FakeAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  const testProfile = UserProfile(
    id: 'user-1111-1111-1111-1111-111111111111',
    email: 'kurt@kasyaba.ph',
    displayName: 'Kurt C.',
    salaryAmount: 50000.0,
    paydayFrequency: 'semi-monthly',
    paydaySchedule: '15th & 30th',
    minimumBalanceThreshold: 2000.0,
  );

  group('SettingsScreen - 1:1 Figma Profile & Data Portability', () {
    testWidgets(
      'renders Profile with the profile card, My setup, and the groups',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              userProfileProvider.overrideWith((ref) async => testProfile),
              allocationProvider.overrideWith(
                (ref) async => SplitSummary.fromJson(qaSplitJson()),
              ),
              budgetStatusProvider.overrideWith(
                (ref) async => BudgetStatus.empty(),
              ),
              authProvider.overrideWith(
                (ref) => FakeAuthNotifier(
                  const AuthState(
                    isAuthenticated: true,
                    userId: 'user-1111-1111-1111-1111-111111111111',
                    email: 'kurt@kasyaba.ph',
                    displayName: 'Kurt C.',
                  ),
                ),
              ),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );

        await tester.pumpAndSettle();

        // Verify Header & Hero
        expect(find.text('Profile'), findsOneWidget);
        expect(find.text('Kurt C.'), findsOneWidget);
        expect(find.text('kurt@kasyaba.ph'), findsOneWidget);

        // One row leads to everything entered in quick setup.
        expect(find.text('My setup'), findsOneWidget);
        expect(find.textContaining('₱100,000.00 a month'), findsOneWidget);
        expect(find.text('I am'), findsOneWidget);

        expect(find.text('NOTIFICATIONS'), findsOneWidget);
        expect(find.text('Notifications'), findsOneWidget);
        expect(find.text('MORE'), findsOneWidget);
        // Accounts and categories are no longer on the Profile.
        expect(find.text('Accounts and wallets'), findsNothing);
        expect(find.text('Categories'), findsNothing);

        expect(find.text('ACCOUNT'), findsOneWidget);
        expect(find.text('Download my data'), findsOneWidget);
        expect(find.text('Privacy policy'), findsOneWidget);
        expect(find.text('About KasyaBa?'), findsOneWidget);

        expect(find.text('Sign out'), findsOneWidget);
        expect(find.text('Delete account and data'), findsOneWidget);
      },
    );

    testWidgets('renders BackupExportScreen with 1:1 Figma layout and CTAs', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userProfileProvider.overrideWith((ref) async => testProfile),
            budgetStatusProvider.overrideWith(
              (ref) async => BudgetStatus.empty(),
            ),
            authProvider.overrideWith(
              (ref) => FakeAuthNotifier(
                const AuthState(
                  isAuthenticated: true,
                  userId: 'user-1111-1111-1111-1111-111111111111',
                  email: 'kurt@kasyaba.ph',
                  displayName: 'Kurt C.',
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: BackupExportScreen()),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Download data'), findsNWidgets(2));
      expect(find.text('Last download'), findsOneWidget);
      expect(find.text('Never'), findsOneWidget);
      expect(find.text('All your data'), findsOneWidget);
      expect(find.text('Restore'), findsOneWidget);
      expect(find.text('Choose file'), findsOneWidget);
      expect(find.text('Transactions only'), findsOneWidget);
      expect(find.text('Download transactions'), findsOneWidget);
    });

    testWidgets('RestoreBackupSheet validates JSON schema live', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userProfileProvider.overrideWith((ref) async => testProfile),
            budgetStatusProvider.overrideWith(
              (ref) async => BudgetStatus.empty(),
            ),
            authProvider.overrideWith(
              (ref) => FakeAuthNotifier(
                const AuthState(
                  isAuthenticated: true,
                  userId: 'user-1111-1111-1111-1111-111111111111',
                  email: 'kurt@kasyaba.ph',
                  displayName: 'Kurt C.',
                ),
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  onPressed: () => showRestoreBackupSheet(context, ref),
                  child: const Text('Open Restore'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Open Restore sheet
      await tester.tap(find.text('Open Restore'));
      await tester.pumpAndSettle();

      expect(find.text('Restore data'), findsOneWidget);
      expect(find.text('SCHEMA VALIDATED'), findsOneWidget);

      // Type invalid JSON
      final inputField = find.byType(TextField);
      await tester.enterText(inputField, '{ invalid json');
      await tester.pumpAndSettle();

      expect(find.textContaining('Invalid JSON format:'), findsOneWidget);

      // Type valid JSON missing required fields
      await tester.enterText(inputField, '{"some": "data"}');
      await tester.pumpAndSettle();

      expect(find.textContaining('not a KasyaBa? data file'), findsOneWidget);

      // Type valid full backup JSON
      await tester.enterText(inputField, '''
      {
        "exportedAt": "2026-10-17T00:00:00.000Z",
        "user": {"email": "kurt@kasyaba.ph"},
        "accounts": [{"id": "acc-1", "name": "BDO"}],
        "expenses": [{"id": "exp-1", "amount": 100.0}]
      }
      ''');
      await tester.pumpAndSettle();

      expect(find.text('File checked (2 records)'), findsOneWidget);
      expect(find.text('Restore this file'), findsOneWidget);
    });
  });
}
