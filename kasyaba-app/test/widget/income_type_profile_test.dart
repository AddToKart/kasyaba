import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/features/settings/screens/settings_screen.dart';

import 'support/qa_harness.dart';

UserProfile _profile({String? incomeType, double? amount}) => UserProfile(
  id: qaTestUserId,
  email: qaTestEmail,
  incomeType: incomeType,
  salaryAmount: amount,
  paydayFrequency: 'monthly',
  paydaySchedule: '15th',
);

Future<QaHarness> _open(WidgetTester tester, UserProfile profile) async {
  final harness = QaHarness();
  await harness.pumpScreen(
    tester,
    const SettingsScreen(),
    overrides: [
      userProfileProvider.overrideWith((ref) async => profile),
      budgetStatusProvider.overrideWith((ref) async => BudgetStatus.empty()),
    ],
  );
  return harness;
}

void main() {
  testWidgets('a salaried account shows Salary on Profile', (tester) async {
    await _open(tester, _profile(incomeType: 'salary', amount: 30000));

    // Pay per payout, as entered, with no hidden monthly figure.
    expect(find.text('Salary · ₱30,000 every 15th'), findsOneWidget);
    expect(find.text('Next payday'), findsOneWidget);
    expect(find.textContaining('a month'), findsNothing);
    expect(find.textContaining('Allowance'), findsNothing);
  });

  testWidgets('a student account shows Allowance and never Salary', (
    tester,
  ) async {
    await _open(tester, _profile(incomeType: 'allowance', amount: 4000));

    expect(find.text('Allowance · ₱4,000 every 15th'), findsOneWidget);
    expect(find.text('Next allowance'), findsOneWidget);
    expect(find.textContaining('Salary'), findsNothing);

    await tester.tap(find.byTooltip('Edit allowance settings'));
    await qaSettle(tester);

    expect(find.text('Allowance Settings'), findsOneWidget);
    expect(find.text('Allowance per payout'), findsOneWidget);
    // Payslip deductions are for salaries only.
    expect(find.text('PH Statutory Calc'), findsNothing);
  });

  testWidgets('no regular income is not asked for a salary', (tester) async {
    await _open(tester, _profile(incomeType: 'other'));

    expect(find.text('Add regular income'), findsOneWidget);
    expect(find.text('Set salary'), findsNothing);
  });

  testWidgets('switching to Allowance saves it to the account', (tester) async {
    final harness = await _open(
      tester,
      _profile(incomeType: 'salary', amount: 30000),
    );
    harness.adapter.responder = (request) => QaHttpResponse.ok(
      <String, dynamic>{'data': harness.adapter.authProfile},
    );

    await tester.tap(find.byTooltip('Edit salary & payday settings'));
    await qaSettle(tester);
    await tester.tap(find.text('Student'));
    await qaSettle(tester);
    expect(find.text('Allowance Settings'), findsOneWidget);

    final save = find.text('Save settings');
    await tester.ensureVisible(save);
    await qaSettle(tester);
    await tester.tap(save);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final sent = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
    expect(sent['incomeType'], 'allowance');
    expect(sent['salaryAmount'], '30000.00');
  });
}
