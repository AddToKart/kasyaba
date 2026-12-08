import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/auth/auth_provider.dart';
import 'package:kasyaba/core/providers/onboarding_provider.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/app/router/router.dart';
import 'package:kasyaba/features/onboarding/screens/onboarding_screen.dart';
import 'package:kasyaba/features/tour/tour.dart';
import 'package:kasyaba/shared/widgets/pill_button.dart';

import 'support/qa_harness.dart';

Future<void> _continue(WidgetTester tester) async {
  await tester.tap(find.text('Continue'));
  await qaSettle(tester);
}

bool _canContinue(WidgetTester tester) =>
    tester.widget<PillButton>(find.byType(PillButton)).onPressed != null;

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await qaSettle(tester);
}

bool _anyChipSelected(WidgetTester tester) => tester
    .widgetList<FilterChip>(find.byType(FilterChip))
    .any((chip) => chip.selected);

Future<void> _enter(WidgetTester tester, String key, String value) async {
  await tester.enterText(find.byKey(ValueKey(key)), value);
  await qaSettle(tester);
}

Future<QaHarness> _open(
  WidgetTester tester, {
  Size? viewport,
  bool answerFit = true,
}) async {
  final harness = QaHarness();
  await harness.pumpScreen(
    tester,
    const OnboardingScreen(),
    overrides: qaDefaultDataOverrides(),
    viewport: viewport ?? const Size(800, 1600),
  );
  harness.adapter.responder = (request) {
    if (request.path == '/accounts') {
      return QaHttpResponse.ok(<String, dynamic>{
        'data': request.isPost ? <String, dynamic>{} : <dynamic>[],
      });
    }
    return QaHttpResponse.ok(<String, dynamic>{
      'data': request.path == '/auth/me'
          ? harness.adapter.authProfile
          : <String, dynamic>{},
    });
  };
  // A running app has restored the session before onboarding appears.
  ProviderScope.containerOf(
    tester.element(find.byType(OnboardingScreen)),
  ).read(authProvider);
  await qaSettle(tester);
  if (answerFit) await _tap(tester, 'Yes, this is for me');
  return harness;
}

Future<void> _finish(WidgetTester tester) async {
  await tester.tap(find.text('Go to Home'));
  // The app's router replaces the screen once saving ends; without it the
  // button keeps spinning, so pump fixed frames instead of settling.
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pickDay(WidgetTester tester, String key, String day) =>
    _pick(tester, key, day);

/// Opens a list by its key and picks [text] from it.
Future<void> _pick(WidgetTester tester, String key, String text) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.tap(find.byKey(ValueKey(key)));
  await qaSettle(tester);
  // A long list only builds the rows near the top, so scroll to the one wanted.
  if (find.text(text).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.text(text),
      80,
      scrollable: find.byType(Scrollable).last,
    );
  }
  await tester.tap(find.text(text).last);
  await qaSettle(tester);
}

Future<void> _scrollTap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.tap(find.text(text));
  await qaSettle(tester);
}

/// The bills page: one row's name, amount and due day.
Future<void> _bill(
  WidgetTester tester,
  int row,
  String name,
  String amount,
  String day,
) async {
  await _pick(tester, 'bill-choice-$row', name);
  await _enter(tester, 'bill-amount-$row', amount);
  await _pickDay(tester, 'bill-day-$row', day);
}

void main() {
  testWidgets('asks "Is KasyaBa for you?" once, before question 1', (
    tester,
  ) async {
    await _open(tester, answerFit: false);

    expect(find.text('Is KasyaBa for you?'), findsOneWidget);
    expect(
      find.textContaining(
        'It is not for business bookkeeping or tracking investments.',
      ),
      findsOneWidget,
    );
    // "Not sure" shows the tour, then comes back to question 1.
    await _tap(tester, 'Not sure, show me how it works');
    expect(find.text('Your money after bills'), findsOneWidget);
    await _tap(tester, 'Next');
    expect(find.text('Add an activity'), findsOneWidget);
    await _tap(tester, 'Skip');
    expect(find.text('QUESTION 1 OF 4'), findsOneWidget);
    expect(find.text('Is KasyaBa for you?'), findsNothing);
  });

  testWidgets('twice a month saves the pay each time, the wallets and the bills', (
    tester,
  ) async {
    final harness = await _open(tester);

    await _tap(tester, 'Employee');
    await _continue(tester);

    expect(find.text('How do you usually get paid?'), findsOneWidget);
    expect(find.text('HOW OFTEN'), findsNothing);
    // The four answers, in this order, with nothing chosen for the user.
    final labels = [
      'Daily (arawan)',
      'Weekly',
      'Twice a month (kinsenas)',
      'Monthly',
    ];
    // In reading order: line by line, then left to right.
    final order = [
      for (final l in labels)
        tester.getTopLeft(find.text(l)).dy * 10000 +
            tester.getTopLeft(find.text(l)).dx,
    ];
    expect(order, [...order]..sort());
    expect(_anyChipSelected(tester), isFalse);

    await _tap(tester, 'Twice a month (kinsenas)');
    expect(_canContinue(tester), isFalse);
    expect(find.text('Take-home pay each time'), findsOneWidget);
    await _enter(tester, 'onboarding-amount', '20000');
    expect(
      find.textContaining('₱20,000 every 15th and 30th'),
      findsOneWidget,
    );
    await _continue(tester);

    expect(find.text('Where is your money?'), findsOneWidget);
    await _enter(tester, 'onboarding-cash', '3000');
    // A bank is picked from a list, and an e-wallet is added the same way.
    expect(find.byKey(const ValueKey('ewallet-none')), findsOneWidget);
    await _pick(tester, 'bank-choice-0', 'BDO');
    await _enter(tester, 'bank-amount-0', '10000');
    await _scrollTap(tester, 'Add an e-wallet');
    await _pick(tester, 'ewallet-choice-0', 'GCash');
    await _enter(tester, 'ewallet-amount-0', '5000');
    expect(find.text('₱18,000'), findsOneWidget);
    await _continue(tester);

    // One row per bill: pick it, then its amount and due day.
    expect(find.text('Set a bill'), findsOneWidget);
    expect(_canContinue(tester), isFalse);
    await _bill(tester, 0, 'Electricity', '2500', '5th');
    await _scrollTap(tester, 'Add a bill');
    await _bill(tester, 1, 'Internet', '1500', '6th');
    expect(find.text('₱4,000'), findsOneWidget);
    expect(_canContinue(tester), isTrue);
    await _continue(tester);

    // The result is the same card as Home: the daily budget.
    expect(find.text('DAILY BUDGET'), findsOneWidget);
    expect(find.text('/ day'), findsOneWidget);
    expect(find.text('All your money'), findsOneWidget);
    expect(find.text('₱18,000'), findsOneWidget);
    expect(find.textContaining('For the next'), findsNothing);

    // Nothing is written before the user confirms the summary.
    expect(harness.adapter.calls('POST', '/accounts'), isEmpty);
    expect(harness.adapter.calls('PATCH', '/auth/me'), isEmpty);
    await _finish(tester);

    final profile = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
    expect(profile['incomeType'], 'salary');
    expect(profile['salaryAmount'], '20000.00');
    expect(profile['paydayFrequency'], 'semi-monthly');
    expect(profile['paydaySchedule'], '15th & 30th');

    final wallets = harness.adapter.calls('POST', '/accounts');
    expect(
      wallets.map((r) => (r.jsonBody!['name'], r.jsonBody!['openingBalance'])),
      [
        ('Cash on hand', '3000.00'),
        ('BDO', '10000.00'),
        ('GCash', '5000.00'),
      ],
    );
    final bills = harness.adapter.calls('POST', '/bill-templates');
    expect(
      bills.map((r) => (
        r.jsonBody!['name'],
        r.jsonBody!['defaultAmount'],
        r.jsonBody!['dayOfMonth'],
      )),
      [('Electricity', '2500.00', 5), ('Internet', '1500.00', 6)],
    );
    // The tutorial starts once setup is done.
    expect(
      ProviderScope.containerOf(
        tester.element(find.byType(OnboardingScreen)),
      ).read(tourStepProvider),
      0,
    );
  });

  testWidgets('twice a month is two pay dates, with no other choice', (
    tester,
  ) async {
    final harness = await _open(tester);

    await _tap(tester, 'Employee');
    await _continue(tester);
    await _tap(tester, 'Twice a month (kinsenas)');

    expect(find.text('WHEN DOES IT COME?'), findsNothing);
    expect(find.text('Every 2 weeks (same weekday)'), findsNothing);
    expect(find.text('Fixed dates (15 & 30)'), findsNothing);
    expect(find.byKey(const ValueKey('first-payday')), findsOneWidget);
    expect(find.byKey(const ValueKey('second-payday')), findsOneWidget);

    await _enter(tester, 'onboarding-amount', '15000');
    await _continue(tester);
    await _continue(tester);
    await _tap(tester, 'I am not currently paying bills');
    await _finish(tester);

    final profile = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
    expect(profile['salaryAmount'], '15000.00');
    expect(profile['paydayFrequency'], 'semi-monthly');
    expect(profile['paydaySchedule'], '15th & 30th');
  });

  testWidgets('daily pay is the rate × workdays, paid on Saturday', (
    tester,
  ) async {
    final harness = await _open(tester);

    await _tap(tester, 'Employee');
    await _continue(tester);
    await _tap(tester, 'Daily (arawan)');
    await _enter(tester, 'onboarding-daily-rate', '600');
    // Only the daily amount is asked: six days, paid on Saturday.
    expect(find.textContaining('₱3,600 every Saturday'), findsOneWidget);
    expect(find.text('PAID EVERY'), findsNothing);
    expect(find.text('WORKDAYS PER WEEK'), findsNothing);
    expect(find.text('SCHOOL DAYS PER WEEK'), findsNothing);
    await _continue(tester);
    await _continue(tester);
    await _tap(tester, 'I am not currently paying bills');
    await _finish(tester);

    final profile = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
    expect(profile['salaryAmount'], '3600.00');
    expect(profile['paydayFrequency'], 'daily');
    expect(profile['dailyRate'], '600.00');
    expect(profile['workdaysPerWeek'], 6);
    final next = DateTime.parse(
      (profile['paydaySchedule'] as String).substring(5),
    );
    expect(next.weekday, DateTime.saturday);
  });

  testWidgets('a bill needs a name, an amount and a due day; any bill can be custom', (
    tester,
  ) async {
    final harness = await _open(tester);

    await _tap(tester, 'Employee');
    await _continue(tester);
    await _tap(tester, 'Monthly');
    await _enter(tester, 'onboarding-amount', '30000');
    await _continue(tester);
    await _enter(tester, 'onboarding-cash', '100000');
    await _continue(tester);

    expect(_canContinue(tester), isFalse);
    await _pick(tester, 'bill-choice-0', 'Rent');
    expect(_canContinue(tester), isFalse);
    await _enter(tester, 'bill-amount-0', '12000');
    expect(_canContinue(tester), isFalse);
    await _pickDay(tester, 'bill-day-0', '3rd');
    expect(_canContinue(tester), isTrue);

    // A bill that is not listed is typed in, and counts once it has a name.
    await _scrollTap(tester, 'Add a bill');
    await _pick(tester, 'bill-choice-1', 'Other bill');
    await _enter(tester, 'bill-amount-1', '800');
    await _pickDay(tester, 'bill-day-1', '6th');
    expect(_canContinue(tester), isFalse);
    await _enter(tester, 'bill-name-1', 'Gym');
    expect(_canContinue(tester), isTrue);
    expect(find.text('₱12,800'), findsOneWidget);

    // A row can be taken out again.
    await _scrollTap(tester, 'Add a bill');
    expect(find.byKey(const ValueKey('bill-choice-2')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('bill-remove-2')));
    await tester.tap(find.byKey(const ValueKey('bill-remove-2')));
    await qaSettle(tester);
    expect(find.byKey(const ValueKey('bill-choice-2')), findsNothing);

    await _continue(tester);
    expect(find.text('DAILY BUDGET'), findsOneWidget);
    await _finish(tester);

    final bills = harness.adapter.calls('POST', '/bill-templates');
    expect(
      bills.map((r) => (
        r.jsonBody!['name'],
        r.jsonBody!['defaultAmount'],
        r.jsonBody!['dayOfMonth'],
      )),
      [('Rent', '12000.00', 3), ('Gym', '800.00', 6)],
    );
    expect(
      harness.storage.values['onboarding_bills_$qaTestUserId'],
      '["Rent","Gym"]',
    );
  });

  testWidgets('banks and e-wallets: listed or custom names, one wallet per name', (
    tester,
  ) async {
    final harness = await _open(tester);

    await _tap(tester, 'Student');
    await _continue(tester);
    await _tap(tester, 'Monthly');
    await _enter(tester, 'onboarding-amount', '4000');
    await _continue(tester);

    expect(find.text('Type how much is in each. Leave it blank if you have none.'), findsOneWidget);
    // The list ends with "Other bank", which asks for a name.
    await _pick(tester, 'bank-choice-0', 'Other bank');
    await _enter(tester, 'bank-name-0', 'Landbank');
    await _enter(tester, 'bank-amount-0', '2000');
    // The same bank twice is one wallet with both amounts.
    await _scrollTap(tester, 'Add a bank');
    await _pick(tester, 'bank-choice-1', 'BPI');
    await _enter(tester, 'bank-amount-1', '300');
    await _scrollTap(tester, 'Add a bank');
    await _pick(tester, 'bank-choice-2', 'BPI');
    await _enter(tester, 'bank-amount-2', '200');
    await _scrollTap(tester, 'Add an e-wallet');
    await _pick(tester, 'ewallet-choice-0', 'Other e-wallet');
    await _enter(tester, 'ewallet-name-0', 'Coins.ph');
    // A row that is taken out is not counted.
    await _scrollTap(tester, 'Add an e-wallet');
    await _pick(tester, 'ewallet-choice-1', 'Maya');
    await _enter(tester, 'ewallet-amount-1', '999');
    await tester.ensureVisible(find.byKey(const ValueKey('ewallet-remove-1')));
    await tester.tap(find.byKey(const ValueKey('ewallet-remove-1')));
    await qaSettle(tester);
    expect(find.text('₱2,500'), findsOneWidget);

    await _continue(tester);
    await _tap(tester, 'I am not currently paying bills');
    await _finish(tester);

    expect(
      harness.adapter
          .calls('POST', '/accounts')
          .map((r) => (r.jsonBody!['name'], r.jsonBody!['type'], r.jsonBody!['openingBalance'])),
      [
        ('Cash on hand', 'cash', '0.00'),
        ('Landbank', 'bank', '2000.00'),
        ('BPI', 'bank', '500.00'),
        ('Coins.ph', 'ewallet', '0.00'),
      ],
    );
    expect(harness.adapter.calls('POST', '/bill-templates'), isEmpty);
  });

  testWidgets('"I am not currently paying bills" goes to the result with no bills', (
    tester,
  ) async {
    final harness = await _open(tester);
    await _tap(tester, 'Employee');
    await _continue(tester);
    await _tap(tester, 'Monthly');
    await _enter(tester, 'onboarding-amount', '25000');
    await _continue(tester);
    await _continue(tester);

    expect(find.text('QUESTION 4 OF 4'), findsOneWidget);
    expect(find.text('Set a bill'), findsOneWidget);
    expect(find.textContaining('PSA Family Income and'), findsOneWidget);
    // Half a bill is not kept when saying there are none.
    await _pick(tester, 'bill-choice-0', 'Rent');
    await _tap(tester, 'I am not currently paying bills');
    expect(find.text('ALL DONE'), findsOneWidget);
    await _finish(tester);
    expect(harness.adapter.calls('POST', '/bill-templates'), isEmpty);
  });

  testWidgets('income is Employee, Student or Prefer not to say', (tester) async {
    await _open(tester);

    expect(find.text('Employee'), findsOneWidget);
    expect(find.text('Student'), findsOneWidget);
    expect(find.text('Prefer not to say'), findsOneWidget);
    for (final gone in ['Salary', 'Allowance', 'Something else']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
  });

  testWidgets('a student chooses Daily, Weekly or Monthly, never twice a month', (
    tester,
  ) async {
    await _open(tester);

    await tester.tap(find.text('Student'));
    await qaSettle(tester);
    await _continue(tester);

    for (final label in ['Daily', 'Weekly', 'Monthly']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Twice a month (kinsenas)'), findsNothing);
    expect(find.text('Twice a month'), findsNothing);
    expect(find.text('Daily (arawan)'), findsNothing);

    await tester.tap(find.text('Weekly'));
    await qaSettle(tester);
    expect(find.text('GET IT EVERY'), findsOneWidget);
    expect(find.text('PAID EVERY'), findsNothing);
    expect(find.text('How much allowance each time?'), findsOneWidget);

    await tester.tap(find.text('Daily'));
    await qaSettle(tester);
    expect(find.text('Daily allowance'), findsOneWidget);
  });

  testWidgets('an employee still has all four ways to get paid', (
    tester,
  ) async {
    await _open(tester);
    await _tap(tester, 'Employee');
    await _continue(tester);
    expect(find.text('Twice a month (kinsenas)'), findsOneWidget);
    expect(find.text('Daily (arawan)'), findsOneWidget);
  });

  testWidgets('a student is saved to the account as having an allowance', (
    tester,
  ) async {
    final harness = await _open(tester);

    await tester.tap(find.text('Student'));
    await qaSettle(tester);
    await _continue(tester);
    expect(find.text('How do you usually get your allowance?'), findsOneWidget);
    expect(_anyChipSelected(tester), isFalse);
    await tester.tap(find.text('Monthly'));
    await qaSettle(tester);
    expect(find.text('How much allowance each time?'), findsOneWidget);
    expect(find.text('DAY YOU GET IT'), findsOneWidget);
    expect(find.textContaining('PAYDAY'), findsNothing);
    await _enter(tester, 'onboarding-amount', '4000');
    await _continue(tester);
    await _continue(tester);
    await _tap(tester, 'I am not currently paying bills');
    await _finish(tester);

    final profile = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
    expect(profile['incomeType'], 'allowance');
    expect(profile['salaryAmount'], '4000.00');

    // Question 3 was left empty, and all three wallets still exist at zero.
    expect(
      harness.adapter
          .calls('POST', '/accounts')
          .map((r) => (r.jsonBody!['type'], r.jsonBody!['openingBalance'])),
      [('cash', '0.00')],
    );
  });

  testWidgets('every page can be skipped, and the header only goes back', (
    tester,
  ) async {
    await _open(tester);

    expect(find.byKey(const ValueKey('onboarding-skip-step')), findsOneWidget);
    expect(find.byKey(const ValueKey('onboarding-skip-setup')), findsOneWidget);
    expect(find.textContaining('STEP '), findsNothing);
    expect(find.byTooltip('Back'), findsNothing);

    await _tap(tester, 'Employee');
    await _continue(tester);
    expect(find.byKey(const ValueKey('onboarding-skip-step')), findsOneWidget);
    expect(find.byKey(const ValueKey('onboarding-skip-setup')), findsOneWidget);
    expect(find.textContaining('STEP '), findsNothing);
    expect(find.byTooltip('Back'), findsOneWidget);
  });

  testWidgets('skipping every page saves no pay but still makes the wallets', (
    tester,
  ) async {
    final harness = await _open(tester);

    Future<void> skip() async {
      await tester.tap(find.byKey(const ValueKey('onboarding-skip-step')));
      await qaSettle(tester);
    }

    await skip();
    expect(find.text('How do you usually get paid?'), findsOneWidget);
    expect(_canContinue(tester), isFalse);
    await skip();
    expect(find.text('Where is your money?'), findsOneWidget);
    await skip();
    expect(find.text('Set a bill'), findsOneWidget);
    // On this page the skip button says what it means.
    expect(find.text('I am not currently paying bills'), findsOneWidget);
    await skip();

    // No pay, so no daily budget yet, and a note about where to add it.
    expect(find.text('ALL DONE'), findsOneWidget);
    expect(find.text('Your pay is not added yet'), findsOneWidget);
    expect(find.text('DAILY BUDGET'), findsNothing);
    await _finish(tester);

    expect(harness.adapter.calls('PATCH', '/auth/me'), isEmpty);
    expect(harness.adapter.calls('POST', '/bill-templates'), isEmpty);
    expect(harness.adapter.calls('POST', '/accounts'), hasLength(1));
    expect(
      harness.storage.values.containsKey('onboarding_income_type_$qaTestUserId'),
      isFalse,
    );
  });

  testWidgets('"Skip setup" ends setup and keeps what was answered', (
    tester,
  ) async {
    final harness = await _open(tester);

    await _tap(tester, 'Employee');
    await _continue(tester);
    await _tap(tester, 'Monthly');
    await _enter(tester, 'onboarding-amount', '30000');
    await _continue(tester);
    await _enter(tester, 'onboarding-cash', '4000');

    await tester.tap(find.byKey(const ValueKey('onboarding-skip-setup')));
    await qaSettle(tester);
    expect(find.text('Skip the setup?'), findsOneWidget);
    // Nothing is saved until it is confirmed.
    expect(harness.adapter.calls('PATCH', '/auth/me'), isEmpty);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('skip-setup-dialog')),
        matching: find.text('Skip setup'),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final profile = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
    expect(profile['incomeType'], 'salary');
    expect(profile['salaryAmount'], '30000.00');
    expect(
      harness.adapter
          .calls('POST', '/accounts')
          .map((r) => (r.jsonBody!['type'], r.jsonBody!['openingBalance'])),
      [('cash', '4000.00')],
    );
  });

  testWidgets('"Keep going" in the skip dialog leaves setup as it was', (
    tester,
  ) async {
    final harness = await _open(tester);

    await tester.tap(find.byKey(const ValueKey('onboarding-skip-setup')));
    await qaSettle(tester);
    await _tap(tester, 'Keep going');

    expect(find.text('Skip the setup?'), findsNothing);
    expect(find.text('QUESTION 1 OF 4'), findsOneWidget);
    expect(harness.adapter.calls('POST', '/accounts'), isEmpty);
  });

  testWidgets('not working or studying: a page that says the app is not for them', (
    tester,
  ) async {
    await _open(tester);

    expect(find.text('Are you working or studying?'), findsOneWidget);
    expect(find.text('I have a job and get a salary'), findsOneWidget);
    expect(find.text('I am not working or studying'), findsOneWidget);

    await _tap(tester, 'I am not working or studying');
    expect(find.text('Sorry, this app is not for you yet'), findsOneWidget);
    expect(find.textContaining('made for employees and students'), findsOneWidget);
    expect(find.text('Why?'), findsOneWidget);
    expect(
      find.textContaining('If you start working or studying, come back'),
      findsOneWidget,
    );
    expect(find.text('Go back'), findsOneWidget);

    // The arrow goes back to the question.
    await tester.tap(find.byTooltip('Back'));
    await qaSettle(tester);
    expect(find.text('Sorry, this app is not for you yet'), findsNothing);
    expect(find.text('Are you working or studying?'), findsOneWidget);
  });

  testWidgets('"Go back" on that page signs out, so the app returns to login', (
    tester,
  ) async {
    final harness = await _open(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(OnboardingScreen)),
    );
    expect(container.read(authProvider).isAuthenticated, isTrue);

    await _tap(tester, 'I am not working or studying');
    await tester.tap(find.text('Go back'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(container.read(authProvider).isAuthenticated, isFalse);
    expect(harness.adapter.calls('POST', '/auth/logout'), hasLength(1));
    // Nothing was saved for an account that is not for them.
    expect(harness.adapter.calls('PATCH', '/auth/me'), isEmpty);
    expect(harness.adapter.calls('POST', '/accounts'), isEmpty);
  });

  testWidgets('every question fits a small phone', (tester) async {
    await _open(tester, viewport: const Size(360, 740));

    await tester.tap(find.text('Student'));
    await qaSettle(tester);
    await _continue(tester);
    await _tap(tester, 'Weekly');
    expect(find.text('GET IT EVERY'), findsOneWidget);
    await _tap(tester, 'Daily');
    expect(find.text('SCHOOL DAYS PER WEEK'), findsNothing);
    await _enter(tester, 'onboarding-daily-rate', '300');
    await _continue(tester);

    // Banks, e-wallets and bills all fit across, with other names typed in.
    await _pick(tester, 'bank-choice-0', 'Other bank');
    await _enter(tester, 'bank-name-0', 'Security Bank of the Philippines');
    await _scrollTap(tester, 'Add an e-wallet');
    await _pick(tester, 'ewallet-choice-0', 'Other e-wallet');
    expect(tester.takeException(), isNull);
    await _continue(tester);
    await _pick(tester, 'bill-choice-0', 'Other bill');
    await _enter(tester, 'bill-amount-0', '1234567');
    expect(tester.takeException(), isNull);
  });

  test('starting or failing a sign-up does not rebuild the router', () async {
    final harness = QaHarness(authenticated: false);
    final container = ProviderContainer(overrides: harness.baseOverrides);
    addTearDown(container.dispose);

    var rebuilds = 0;
    container.listen(routerProvider, (_, _) => rebuilds++);
    // Let the startup session check finish before measuring.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final router = container.read(routerProvider);
    rebuilds = 0;

    container.read(onboardingProvider.notifier).begin();
    await Future<void>.delayed(Duration.zero);
    expect(identical(container.read(routerProvider), router), isTrue);
    container.read(onboardingProvider.notifier).abort();
    await Future<void>.delayed(Duration.zero);
    expect(identical(container.read(routerProvider), router), isTrue);
    expect(rebuilds, 0);
  });

  test('a new account gets no automatic wallet before onboarding', () async {
    final harness = QaHarness(authenticated: false);
    final container = ProviderContainer(overrides: harness.baseOverrides);
    addTearDown(container.dispose);
    harness.adapter.responder = (request) => QaHttpResponse.ok(
      <String, dynamic>{
        'data': request.path == '/accounts'
            ? <dynamic>[]
            : <String, dynamic>{
                'accessToken': 'a',
                'refreshToken': 'r',
                'user': <String, dynamic>{
                  'id': qaTestUserId,
                  'email': qaTestEmail,
                },
              },
      },
    );

    container.read(accountBootstrapProvider);
    await Future<void>.delayed(Duration.zero);
    container.read(onboardingProvider.notifier).begin();
    await container
        .read(authProvider.notifier)
        .register(qaTestEmail, 'password123');
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(container.read(needsOnboardingProvider), isTrue);
    expect(harness.adapter.calls('POST', '/accounts'), isEmpty);
    expect(harness.storage.values['onboarding_pending_user'], qaTestUserId);

    await container.read(onboardingProvider.notifier).complete();
    expect(container.read(needsOnboardingProvider), isFalse);
  });

  test('only a registration turns onboarding on, and a failure clears it', () {
    final harness = QaHarness(authenticated: false);
    final container = ProviderContainer(overrides: harness.baseOverrides);
    addTearDown(container.dispose);

    expect(container.read(onboardingProvider), isFalse);
    container.read(onboardingProvider.notifier).begin();
    expect(container.read(onboardingProvider), isTrue);
    container.read(onboardingProvider.notifier).abort();
    expect(container.read(onboardingProvider), isFalse);
  });
}
