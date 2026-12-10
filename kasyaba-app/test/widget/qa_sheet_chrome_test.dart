// Sheet-unification regression coverage.
//
// Every migrated bottom sheet must render exactly one shared `AppSheet` chrome
// (r32 top corners + the 44x5 token handle) and no legacy hand-drawn handle.
//
// NOTE: four surfaces currently fail this contract (they switched from
// `showModalBottomSheet` to `showKasyabaSheet` without wrapping their content
// in `AppSheet`). Those failures are intentional regression findings.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/bills/screens/bills_screen.dart';
import 'package:kasyaba/features/savings/widgets/goal_deposit_sheet.dart';
import 'package:kasyaba/features/settings/screens/backup_export_screen.dart';
import 'package:kasyaba/features/settings/screens/privacy_about_screen.dart';
import 'package:kasyaba/features/transactions/screens/transactions_screen.dart';

import 'package:kasyaba/shared/widgets/pill_button.dart';

import 'support/qa_harness.dart';

void main() {
  const qaGoal = SavingsGoal(
    id: 'goal-qa-1',
    name: 'QA Emergency Fund',
    targetAmount: 50000,
    currentAmount: 10000,
  );

  testWidgets('transactions action sheet uses the shared AppSheet chrome', (
    tester,
  ) async {
    final transaction = TransactionEntry(
      id: 'tx-qa-1',
      title: 'QA Coffee',
      amount: 150,
      isExpense: true,
      date: DateTime.now(),
      categoryName: 'Food & Dining',
      type: 'expense',
      status: 'posted',
      accountId: qaAccountId,
    );

    final harness = QaHarness();
    await harness.pumpScreen(
      tester,
      const TransactionsScreen(),
      overrides: <Override>[
        billsProvider.overrideWith((ref) async => const <BillItem>[]),
        paginatedTransactionsProvider.overrideWith(
          (ref) async => PaginatedTransactions(
            items: <TransactionEntry>[transaction],
            page: 1,
            limit: 50,
            totalCount: 1,
          ),
        ),
      ],
    );

    await qaTapVisible(tester, find.text('QA Coffee'));
    await qaSettle(tester);

    // The sheet did open; only its chrome is missing.
    expect(find.text('Delete'), findsOneWidget);
    qaExpectAppSheetChrome(tester);
  });

  testWidgets('bills mark-paid sheet uses the shared AppSheet chrome', (
    tester,
  ) async {
    final bill = BillItem(
      id: 'bill-qa-1',
      name: 'QA Internet',
      amount: 1500,
      dueDate: DateTime.now(),
      status: 'unpaid',
    );

    final harness = QaHarness();
    await harness.pumpScreen(
      tester,
      const BillsScreen(),
      overrides: <Override>[
        billsProvider.overrideWith((ref) async => <BillItem>[bill]),
        accountsProvider.overrideWith(
          (ref) async => const <Account>[qaDefaultAccount],
        ),
        accountBalancesProvider.overrideWith(
          (ref) async => const <String, double>{qaAccountId: 5000},
        ),
      ],
    );

    await qaTapVisible(tester, find.text('QA Internet'));
    await qaSettle(tester);

    // The sheet did open; only its chrome is missing.
    expect(find.text('Mark as Paid'), findsOneWidget);
    qaExpectAppSheetChrome(tester);
  });

  testWidgets('goal deposit sheet uses the shared AppSheet chrome', (
    tester,
  ) async {
    final harness = QaHarness();
    await harness.pumpScreen(
      tester,
      QaSheetLauncher(
        label: 'Open deposit',
        onLaunch: (context) => showGoalDepositSheet(context, qaGoal),
      ),
      overrides: <Override>[
        accountsProvider.overrideWith(
          (ref) async => const <Account>[qaDefaultAccount],
        ),
        accountBalancesProvider.overrideWith(
          (ref) async => const <String, double>{qaAccountId: 5000},
        ),
      ],
    );

    await tester.tap(find.text('Open deposit'));
    await qaSettle(tester);

    qaExpectAppSheetChrome(tester);
  });

  testWidgets('backup export sheet uses the shared AppSheet chrome', (
    tester,
  ) async {
    final harness = QaHarness();
    await harness.pumpScreen(tester, const BackupExportScreen());

    await tester.tap(find.widgetWithText(PillButton, 'Download data'));
    await qaSettle(tester);

    qaExpectAppSheetChrome(tester);
  });

  testWidgets('backup restore sheet uses the shared AppSheet chrome', (
    tester,
  ) async {
    final harness = QaHarness();
    await harness.pumpScreen(tester, const BackupExportScreen());

    await tester.tap(find.text('Choose file'));
    await qaSettle(tester);

    qaExpectAppSheetChrome(tester);
  });

  testWidgets('CSV export sheet uses the shared AppSheet chrome', (
    tester,
  ) async {
    final harness = QaHarness();
    await harness.pumpScreen(
      tester,
      const BackupExportScreen(),
      overrides: qaDefaultDataOverrides(),
    );

    await tester.tap(find.text('Download transactions'));
    await qaSettle(tester);

    qaExpectAppSheetChrome(tester);
  });

  testWidgets('privacy and about sheets use the shared AppSheet chrome', (
    tester,
  ) async {
    final harness = QaHarness();
    await harness.pumpScreen(tester, const AboutScreen());

    await tester.tap(find.text('Terms of service'));
    await qaSettle(tester);
    qaExpectAppSheetChrome(tester);

    await tester.tap(find.text('Close'));
    await qaSettle(tester);

    // The privacy summary sheet is the one opened from sign-up.
    await harness.pumpScreen(
      tester,
      QaSheetLauncher(
        label: 'Open privacy summary',
        onLaunch: PrivacyPolicyScreen.showPrivacyPolicySheet,
      ),
    );
    await tester.tap(find.text('Open privacy summary'));
    await qaSettle(tester);
    qaExpectAppSheetChrome(tester);
  });

}
