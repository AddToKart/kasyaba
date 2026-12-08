import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/auth/auth_provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/profile_summary.dart';
import 'package:kasyaba/features/settings/screens/settings_screen.dart';
import 'package:kasyaba/features/settings/widgets/edit_profile_sheet.dart';

import 'support/qa_harness.dart';

class _FakeAuth extends StateNotifier<AuthState> implements AuthNotifier {
  _FakeAuth({bool hasPassword = true})
    : super(
        AuthState(
          isAuthenticated: true,
          userId: qaTestUserId,
          email: qaTestEmail,
          displayName: 'QA User',
          hasPassword: hasPassword,
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Override _signedIn({bool hasPassword = true}) =>
    authProvider.overrideWith((ref) => _FakeAuth(hasPassword: hasPassword));

UserProfile _profile({
  String? incomeType = 'salary',
  double? amount = 15000,
  String frequency = 'semi-monthly',
  String schedule = '15th & 30th',
  double? dailyRate,
  String? avatarUrl,
}) => UserProfile(
  id: qaTestUserId,
  email: qaTestEmail,
  displayName: 'QA User',
  incomeType: incomeType,
  salaryAmount: amount,
  paydayFrequency: frequency,
  paydaySchedule: schedule,
  dailyRate: dailyRate,
  avatarUrl: avatarUrl,
);

const _cash = Account(id: 'a-cash', name: 'Cash on hand', type: 'cash');
const _bdo = Account(id: 'a-bdo', name: 'BDO', type: 'bank');
const _gcash = Account(id: 'a-gcash', name: 'GCash', type: 'ewallet');
const _balances = {'a-cash': 4750.0, 'a-bdo': 10000.0, 'a-gcash': 3000.0};

Future<QaHarness> _open(
  WidgetTester tester, {
  UserProfile? profile,
  List<Account> accounts = const [_cash, _bdo, _gcash],
}) async {
  final harness = QaHarness();
  await harness.pumpScreen(
    tester,
    const SettingsScreen(),
    overrides: [
      _signedIn(),
      ...qaDefaultDataOverrides(
        profile: profile ?? _profile(),
        accounts: accounts,
        balances: _balances,
      ),
      budgetStatusProvider.overrideWith((ref) async => BudgetStatus.empty()),
    ],
    viewport: const Size(800, 2400),
  );
  return harness;
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await qaSettle(tester);
  await tester.tap(finder);
  await qaSettle(tester);
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final finder = find.text(text).hitTestable();
  await tester.ensureVisible(find.text(text));
  await qaSettle(tester);
  await tester.tap(finder.first);
  await qaSettle(tester);
}

void main() {
  group('summary words', () {
    test('the salary reads in plain words', () {
      String? say(double? pay, String f, String s, {double? daily}) =>
          describeSalary(salary: pay, dailyRate: daily, frequency: f, schedule: s);
      expect(
        say(15000, 'semi-monthly', '15th & 30th'),
        '₱15,000.00, 2 times a month (15th and 30th)',
      );
      expect(say(20000, 'monthly', '30th'), '₱20,000.00 once a month (30th)');
      // Nov 17, 2026 is a Tuesday.
      expect(
        say(3000, 'weekly', 'from 2026-11-17'),
        '₱3,000.00 every week (Tuesday)',
      );
      expect(
        say(3600, 'daily', 'from 2026-11-21', daily: 600),
        '₱600.00 a day, paid every Saturday',
      );
      expect(say(null, 'monthly', '30th'), isNull);
      expect(say(0, 'monthly', '30th'), isNull);
    });

    test('the answers have their names', () {
      expect(incomeTypeLabel('salary'), 'Employee');
      expect(incomeTypeLabel('allowance'), 'Student');
      expect(incomeTypeLabel('other'), 'Prefer not to say');
      expect(incomeTypeLabel(null), isNull);
      expect(payNoun('allowance'), 'Allowance');
      expect(payNoun('other'), 'Money received');
      expect(payNoun('salary'), 'Salary');
    });

    test('where the money is lists the kinds and the total', () {
      expect(
        describeMoney(
          accounts: [
            (type: 'cash', balance: 4750),
            (type: 'bank', balance: 10000),
            (type: 'ewallet', balance: 3000),
          ],
        ),
        'Cash, Banks, E-wallets · ₱17,750.00',
      );
      expect(describeMoney(accounts: const []), 'Nothing added yet');
    });
  });

  group('Profile', () {
    testWidgets('shows the name, email and My setup', (tester) async {
      await _open(tester);
      expect(find.text('Profile'), findsOneWidget);
      expect(find.text('QA User'), findsOneWidget);
      expect(find.text(qaTestEmail), findsOneWidget);
      expect(find.text('My setup'), findsOneWidget);
      expect(
        find.text('Everything you answered when you started. Tap Edit to change it.'),
        findsOneWidget,
      );
      expect(find.text('I am'), findsOneWidget);
      expect(find.text('Employee'), findsOneWidget);
      expect(find.text('Salary'), findsOneWidget);
      expect(
        find.text('₱15,000.00, 2 times a month (15th and 30th)'),
        findsOneWidget,
      );
      expect(find.textContaining('Next: '), findsOneWidget);
      expect(find.text('Where my money is'), findsOneWidget);
      expect(find.text('Cash, Banks, E-wallets · ₱17,750.00'), findsOneWidget);
      // Nothing on this page calls it payday.
      expect(find.textContaining('payday'), findsNothing);
      expect(find.textContaining('Payday'), findsNothing);
    });

    testWidgets('a student sees Allowance, never Salary', (tester) async {
      await _open(tester, profile: _profile(incomeType: 'allowance', amount: 4000));
      expect(find.text('Student'), findsOneWidget);
      expect(find.text('Allowance'), findsOneWidget);
      expect(find.text('Salary'), findsNothing);
    });

    testWidgets('with nothing answered it says Not set', (tester) async {
      await _open(tester, profile: _profile(incomeType: null, amount: null));
      expect(find.text('Not set'), findsNWidgets(2));
    });

    testWidgets('shows the profile picture when there is one', (tester) async {
      // A 1x1 transparent png.
      const png =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR4nGNgYAAAAAMAAWgmWQ0AAAAASUVORK5CYII=';
      await _open(
        tester,
        profile: _profile(avatarUrl: 'data:image/png;base64,$png'),
      );
      expect(find.byKey(const ValueKey('profile-avatar-image')), findsOneWidget);
    });
  });

  group('Edit: I am...', () {
    testWidgets('saving a new answer then asks about the salary again', (
      tester,
    ) async {
      final harness = await _open(tester);
      await _tapKey(tester, 'setup-type');
      expect(find.text('Edit: I am...'), findsOneWidget);
      expect(find.text('Employee'), findsWidgets);
      expect(find.text('Student'), findsOneWidget);
      expect(find.text('Prefer not to say'), findsWidgets);
      expect(
        find.text('If you change this, we will ask about your salary or allowance again.'),
        findsOneWidget,
      );
      expect(find.text('Saving updates your daily budget right away.'), findsOneWidget);

      await _tapKey(tester, 'income-type-allowance');
      await _tapKey(tester, 'edit-sheet-save');

      final sent = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
      expect(sent, {'incomeType': 'allowance'});
      // The salary question comes back, in the new words.
      expect(find.text('Edit: Allowance'), findsOneWidget);
    });

    testWidgets('keeping the same answer saves nothing', (tester) async {
      final harness = await _open(tester);
      await _tapKey(tester, 'setup-type');
      await _tapKey(tester, 'edit-sheet-save');
      expect(harness.adapter.calls('PATCH', '/auth/me'), isEmpty);
      expect(find.text('Edit: I am...'), findsNothing);
    });

    testWidgets('Cancel leaves it alone', (tester) async {
      final harness = await _open(tester);
      await _tapKey(tester, 'setup-type');
      await _tapKey(tester, 'income-type-other');
      await _tapKey(tester, 'edit-sheet-cancel');
      expect(harness.adapter.calls('PATCH', '/auth/me'), isEmpty);
      expect(find.text('Edit: I am...'), findsNothing);
    });
  });

  group('Edit: Salary', () {
    testWidgets('opens with the saved answers, in the quick-setup choices', (
      tester,
    ) async {
      await _open(tester);
      await _tapKey(tester, 'setup-pay');
      expect(find.text('Edit: Salary'), findsOneWidget);
      for (final choice in [
        'Daily',
        'Weekly',
        'Monthly',
        'Twice a Month',
      ]) {
        expect(find.text(choice), findsOneWidget, reason: choice);
      }
      final amount = tester.widget<TextField>(find.byKey(const ValueKey('pay-amount')));
      expect(amount.controller!.text, '15000');
      expect(find.text('15th'), findsOneWidget);
      expect(find.text('30th'), findsOneWidget);
      expect(find.text('INCOME FREQUENCY'), findsOneWidget);
      expect(find.text('A day past the end of a month becomes its last day.'), findsNothing);
    });

    testWidgets('a student sees Daily, Weekly and Monthly only', (tester) async {
      await _open(
        tester,
        profile: _profile(
          incomeType: 'allowance',
          amount: 4000,
          frequency: 'monthly',
          schedule: '1st',
        ),
      );
      await _tapKey(tester, 'setup-pay');
      expect(find.text('Edit: Allowance'), findsOneWidget);
      for (final label in ['Daily', 'Weekly', 'Monthly']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('Twice a Month'), findsNothing);
      expect(find.text('PAYDAY'), findsOneWidget);
    });

    testWidgets('a student who had twice a month has to choose again', (
      tester,
    ) async {
      final harness = await _open(
        tester,
        profile: _profile(incomeType: 'allowance', amount: 4000),
      );
      await _tapKey(tester, 'setup-pay');
      expect(find.text('Choose how you get it.'), findsOneWidget);
      // Nothing is chosen, so Save does nothing yet.
      await tester.ensureVisible(find.byKey(const ValueKey('edit-sheet-save')));
      await tester.tap(find.byKey(const ValueKey('edit-sheet-save')));
      await qaSettle(tester);
      expect(harness.adapter.calls('PATCH', '/auth/me'), isEmpty);

      await _tapText(tester, 'Monthly');
      await tester.enterText(find.byKey(const ValueKey('pay-amount')), '4000');
      await qaSettle(tester);
      await _tapKey(tester, 'edit-sheet-save');
      final sent = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
      expect(sent['paydayFrequency'], 'monthly');
    });

    testWidgets('saves a changed amount for the same schedule', (tester) async {
      final harness = await _open(tester);
      await _tapKey(tester, 'setup-pay');
      await tester.enterText(find.byKey(const ValueKey('pay-amount')), '18000');
      await qaSettle(tester);
      await _tapKey(tester, 'edit-sheet-save');

      final sent = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
      expect(sent['salaryAmount'], '18000.00');
      expect(sent['paydayFrequency'], 'semi-monthly');
      expect(sent['paydaySchedule'], '15th & 30th');
      expect(sent.containsKey('incomeType'), isFalse);
      expect(find.text('Edit: Salary'), findsNothing);
    });

    testWidgets('switching to daily pay saves the rate and clears nothing else', (
      tester,
    ) async {
      final harness = await _open(tester);
      await _tapKey(tester, 'setup-pay');
      await _tapText(tester, 'Daily');
      await tester.enterText(find.byKey(const ValueKey('pay-daily-rate')), '600');
      await qaSettle(tester);
      await _tapKey(tester, 'edit-sheet-save');

      final sent = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
      // 600 a day, 6 days a week.
      expect(sent['salaryAmount'], '3600.00');
      expect(sent['paydayFrequency'], 'daily');
      expect(sent['dailyRate'], '600.00');
      expect(sent['workdaysPerWeek'], 6);
    });

    testWidgets('weekly pay needs a day of the week', (tester) async {
      final harness = await _open(tester);
      await _tapKey(tester, 'setup-pay');
      await _tapText(tester, 'Weekly');
      await tester.enterText(find.byKey(const ValueKey('pay-amount')), '3000');
      await qaSettle(tester);
      // No day yet, so Save is off.
      await tester.ensureVisible(find.byKey(const ValueKey('edit-sheet-save')));
      await tester.tap(find.byKey(const ValueKey('edit-sheet-save')));
      await qaSettle(tester);
      expect(harness.adapter.calls('PATCH', '/auth/me'), isEmpty);

      await _tapText(tester, 'Fri');
      await _tapKey(tester, 'edit-sheet-save');
      final sent = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
      expect(sent['paydayFrequency'], 'weekly');
      expect(sent['paydaySchedule'], startsWith('from '));
    });

    testWidgets('an empty amount cannot be saved', (tester) async {
      final harness = await _open(
        tester,
        profile: _profile(amount: null),
      );
      await _tapKey(tester, 'setup-pay');
      await tester.ensureVisible(find.byKey(const ValueKey('edit-sheet-save')));
      await tester.tap(find.byKey(const ValueKey('edit-sheet-save')));
      await qaSettle(tester);
      expect(harness.adapter.calls('PATCH', '/auth/me'), isEmpty);
    });
  });

  group('Edit: Where my money is', () {
    testWidgets('lists every wallet with its balance and the total', (
      tester,
    ) async {
      await _open(tester);
      await _tapKey(tester, 'setup-money');
      expect(find.text('Edit: Where my money is'), findsOneWidget);
      expect(find.text('Cash'), findsOneWidget);
      expect(find.text('BDO'), findsOneWidget);
      expect(find.text('GCash'), findsOneWidget);
      expect(find.text('Add a bank or e-wallet'), findsOneWidget);
      expect(find.text('Fix these if they do not match your real balance.'), findsOneWidget);
      expect(find.byKey(const ValueKey('money-total')), findsOneWidget);
      expect(find.text('₱17,750.00'), findsWidgets);
    });

    testWidgets('a lower balance is logged as an adjustment, a higher one too', (
      tester,
    ) async {
      final harness = await _open(tester);
      harness.adapter.responder = (request) => QaHttpResponse.ok(
        request.method == 'GET' && request.path == '/expense-categories'
            ? {
                'data': [
                  {
                    'id': '11111111-1111-4111-8111-111111111111',
                    'name': 'Balance Adjustment',
                  },
                ],
              }
            : {'data': <String, dynamic>{}},
      );
      await _tapKey(tester, 'setup-money');
      // Cash 4,750 -> 4,000 (spent 750), BDO 10,000 -> 12,000 (added 2,000).
      await tester.enterText(find.byKey(const ValueKey('wallet-amount-a-cash')), '4000');
      await tester.enterText(find.byKey(const ValueKey('wallet-amount-a-bdo')), '12000');
      await qaSettle(tester);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('money-total'))).data,
        '₱19,000.00',
      );
      await _tapKey(tester, 'edit-sheet-save');

      final expense = harness.adapter.calls('POST', '/expenses').single.jsonBody!;
      expect(expense['amount'], '750.00');
      expect(expense['accountId'], 'a-cash');
      final income = harness.adapter.calls('POST', '/income').single.jsonBody!;
      expect(income['amount'], '2000.00');
      expect(income['accountId'], 'a-bdo');
      // GCash was not touched.
      expect(find.text('Edit: Where my money is'), findsNothing);
    });

    testWidgets('nothing changed posts nothing', (tester) async {
      final harness = await _open(tester);
      await _tapKey(tester, 'setup-money');
      await _tapKey(tester, 'edit-sheet-save');
      expect(harness.adapter.calls('POST', '/expenses'), isEmpty);
      expect(harness.adapter.calls('POST', '/income'), isEmpty);
      expect(harness.adapter.calls('POST', '/accounts'), isEmpty);
    });

    testWidgets('adds a bank with its balance', (tester) async {
      final harness = await _open(tester);
      await _tapKey(tester, 'setup-money');
      await _tapKey(tester, 'add-bank-or-ewallet');
      await _tapKey(tester, 'add-type-bank');
      await tester.tap(find.byKey(const ValueKey('new-wallet-choice-0')));
      await qaSettle(tester);
      await tester.tap(find.text('BPI').last);
      await qaSettle(tester);
      await tester.enterText(find.byKey(const ValueKey('new-wallet-amount-0')), '5000');
      await qaSettle(tester);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('money-total'))).data,
        '₱22,750.00',
      );
      await _tapKey(tester, 'edit-sheet-save');

      final sent = harness.adapter.calls('POST', '/accounts').single.jsonBody!;
      expect(sent['name'], 'BPI');
      expect(sent['type'], 'bank');
      expect(sent['openingBalance'], '5000.00');
    });

    testWidgets('a bank can be typed when it is not listed', (tester) async {
      final harness = await _open(tester);
      await _tapKey(tester, 'setup-money');
      await _tapKey(tester, 'add-bank-or-ewallet');
      await _tapKey(tester, 'add-type-bank');
      await tester.tap(find.byKey(const ValueKey('new-wallet-choice-0')));
      await qaSettle(tester);
      await tester.tap(find.text('Other bank').last);
      await qaSettle(tester);
      await tester.enterText(find.byKey(const ValueKey('new-wallet-name-0')), 'Landbank');
      await tester.enterText(find.byKey(const ValueKey('new-wallet-amount-0')), '800');
      await qaSettle(tester);
      await _tapKey(tester, 'edit-sheet-save');
      expect(
        harness.adapter.calls('POST', '/accounts').single.jsonBody!['name'],
        'Landbank',
      );
    });

    testWidgets('a name that is already there is refused', (tester) async {
      final harness = await _open(tester);
      await _tapKey(tester, 'setup-money');
      await _tapKey(tester, 'add-bank-or-ewallet');
      await _tapKey(tester, 'add-type-bank');
      await tester.tap(find.byKey(const ValueKey('new-wallet-choice-0')));
      await qaSettle(tester);
      await tester.tap(find.text('Other bank').last);
      await qaSettle(tester);
      await tester.enterText(find.byKey(const ValueKey('new-wallet-name-0')), 'bdo');
      await qaSettle(tester);
      await _tapKey(tester, 'edit-sheet-save');
      expect(find.text('You already have bdo.'), findsOneWidget);
      expect(harness.adapter.calls('POST', '/accounts'), isEmpty);
    });
  });

  group('Edit profile', () {
    Future<QaHarness> openSheet(
      WidgetTester tester, {
      Future<XFile?> Function()? pick,
      UserProfile? profile,
      bool hasPassword = true,
    }) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showEditProfileSheet(context, pickImage: pick),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        overrides: [
          _signedIn(hasPassword: hasPassword),
          ...qaDefaultDataOverrides(profile: profile ?? _profile()),
        ],
        viewport: const Size(800, 2000),
      );
      // Let the sign-in check finish, so the sheet opens with the account's
      // name and email like it does in the app.
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('open'));
      await qaSettle(tester);
      return harness;
    }

    testWidgets('changes the name only', (tester) async {
      final harness = await openSheet(tester);
      expect(find.text('Edit profile'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('profile-name')), 'Juan Dela Cruz');
      await qaSettle(tester);
      await _tapKey(tester, 'edit-sheet-save');
      final sent = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
      expect(sent, {'displayName': 'Juan Dela Cruz'});
    });

    testWidgets('an empty name is refused', (tester) async {
      final harness = await openSheet(tester);
      await tester.enterText(find.byKey(const ValueKey('profile-name')), '  ');
      await qaSettle(tester);
      await _tapKey(tester, 'edit-sheet-save');
      expect(find.text('Your name cannot be empty.'), findsOneWidget);
      expect(harness.adapter.calls('PATCH', '/auth/me'), isEmpty);
    });

    testWidgets('a new email asks for the password', (tester) async {
      final harness = await openSheet(tester);
      expect(find.byKey(const ValueKey('profile-password')), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('profile-email')), 'new@kasyaba.app');
      await qaSettle(tester);
      expect(find.byKey(const ValueKey('profile-password')), findsOneWidget);

      await _tapKey(tester, 'edit-sheet-save');
      expect(find.text('Enter your password to change your email.'), findsOneWidget);
      expect(harness.adapter.calls('PATCH', '/auth/me'), isEmpty);

      await tester.enterText(find.byKey(const ValueKey('profile-password')), 'Secret123!');
      await qaSettle(tester);
      await _tapKey(tester, 'edit-sheet-save');
      final sent = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
      expect(sent['email'], 'new@kasyaba.app');
      expect(sent['currentPassword'], 'Secret123!');
      expect(sent.containsKey('displayName'), isFalse);
    });

    testWidgets('a Google account cannot change its email here', (tester) async {
      await openSheet(tester, hasPassword: false);
      final field = tester.widget<TextField>(find.byKey(const ValueKey('profile-email')));
      expect(field.enabled, isFalse);
      expect(
        find.text('Your email comes from Google, so it cannot be changed here.'),
        findsOneWidget,
      );
    });

    testWidgets('an email that is not one is refused', (tester) async {
      final harness = await openSheet(tester);
      await tester.enterText(find.byKey(const ValueKey('profile-email')), 'nope');
      await qaSettle(tester);
      await _tapKey(tester, 'edit-sheet-save');
      expect(find.text('That email does not look right.'), findsOneWidget);
      expect(harness.adapter.calls('PATCH', '/auth/me'), isEmpty);
    });

    testWidgets('adds a picture from the gallery', (tester) async {
      final jpeg = <int>[0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4];
      final harness = await openSheet(
        tester,
        pick: () async => XFile.fromData(
          Uint8List.fromList(jpeg),
          name: 'me.jpg',
        ),
      );
      expect(find.text('Add a picture'), findsOneWidget);
      await _tapKey(tester, 'profile-change-picture');
      expect(find.text('Change picture'), findsOneWidget);
      await _tapKey(tester, 'edit-sheet-save');

      final sent = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
      expect(
        sent['avatarUrl'],
        'data:image/jpeg;base64,${base64Encode(jpeg)}',
      );
    });

    testWidgets('a file that is not a picture is refused', (tester) async {
      final harness = await openSheet(
        tester,
        pick: () async => XFile.fromData(
          Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]),
          name: 'x.txt',
        ),
      );
      await _tapKey(tester, 'profile-change-picture');
      expect(
        find.text('Could not use that photo. Try a different one.'),
        findsOneWidget,
      );
      await _tapKey(tester, 'edit-sheet-save');
      expect(
        harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!.containsKey('avatarUrl'),
        isFalse,
      );
    });

    testWidgets('removes the picture', (tester) async {
      const png =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR4nGNgYAAAAAMAAWgmWQ0AAAAASUVORK5CYII=';
      final harness = await openSheet(
        tester,
        profile: _profile(avatarUrl: 'data:image/png;base64,$png'),
      );
      await _tapKey(tester, 'profile-remove-picture');
      expect(find.text('Add a picture'), findsOneWidget);
      await _tapKey(tester, 'edit-sheet-save');
      final sent = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
      expect(sent.containsKey('avatarUrl'), isTrue);
      expect(sent['avatarUrl'], isNull);
    });

    test('the data url only takes pictures that are small enough', () {
      expect(avatarDataUrl([0xFF, 0xD8, 0xFF, 0xE0, 1]), startsWith('data:image/jpeg;base64,'));
      expect(avatarDataUrl([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1]), startsWith('data:image/png;base64,'));
      expect(avatarDataUrl([1, 2, 3, 4, 5]), isNull);
      expect(avatarDataUrl([0xFF, 0xD8, 0xFF, ...List.filled(200000, 7)]), isNull);
    });
  });
}
