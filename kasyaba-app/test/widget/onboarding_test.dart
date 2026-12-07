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
  await tester.tap(find.text('Open my dashboard'));
  // The app's router replaces the screen once saving ends; without it the
  // button keeps spinning, so pump fixed frames instead of settling.
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pickDay(WidgetTester tester, String key, String day) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.tap(find.byKey(ValueKey(key)));
  await qaSettle(tester);
  await tester.tap(find.text(day).last);
  await qaSettle(tester);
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
    expect(find.text('Your safe to spend'), findsOneWidget);
    await _tap(tester, 'Next');
    expect(find.text('Add an activity'), findsOneWidget);
    await _tap(tester, 'Skip');
    expect(find.text('QUESTION 1 OF 4'), findsOneWidget);
    expect(find.text('Is KasyaBa for you?'), findsNothing);
  });

  testWidgets('twice a month saves the pay per payout, the wallets and the bills', (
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
    expect(find.text('Take-home pay per payout'), findsOneWidget);
    await _enter(tester, 'onboarding-amount', '20000');
    expect(
      find.textContaining('₱20,000 every 15th and 30th'),
      findsOneWidget,
    );
    await _continue(tester);

    await _enter(tester, 'onboarding-cash', '3000');
    await _enter(tester, 'onboarding-bank', '10000');
    await _enter(tester, 'onboarding-ewallet', '5000');
    expect(find.text('e.g. GCash, Maya, BDO, BPI, etc.'), findsOneWidget);
    expect(find.text('₱18,000'), findsOneWidget);
    await _continue(tester);

    await _tap(tester, 'Electricity');
    await _tap(tester, 'Internet');
    await _continue(tester);

    // One row per ticked bill, with an amount and a due day.
    expect(find.text('How much are your bills?'), findsOneWidget);
    expect(_canContinue(tester), isFalse);
    await _enter(tester, 'bill-amount-Electricity', '2500');
    await _pickDay(tester, 'bill-day-Electricity', '5th');
    await _enter(tester, 'bill-amount-Internet', '1500');
    await _pickDay(tester, 'bill-day-Internet', '6th');
    expect(_canContinue(tester), isTrue);
    await _continue(tester);

    // The result is the same card as Home: one total until payday.
    expect(find.textContaining('SAFE TO SPEND UNTIL'), findsOneWidget);
    expect(find.textContaining('Next payday: '), findsOneWidget);
    expect(find.textContaining('₱20,000'), findsWidgets);
    expect(find.textContaining('/ day'), findsNothing);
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
        ('Bank', '10000.00'),
        ('E-wallet', '5000.00'),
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

  testWidgets('twice a month is two payday dates, with no other choice', (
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
    await _continue(tester);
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
    await _continue(tester);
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

  testWidgets('bills without amounts hold back the safe-to-spend number', (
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
    for (final bill in ['Rent', 'Electricity', 'Water']) {
      await _tap(tester, bill);
    }
    await _continue(tester);
    await _tap(tester, 'Skip for now');

    expect(
      find.text('Add the amounts of your 3 bills to see your safe-to-spend.'),
      findsOneWidget,
    );
    expect(find.text('₱100,000'), findsNothing);

    await _finish(tester);
    expect(harness.adapter.calls('POST', '/bill-templates'), isEmpty);
    // Remembered, so Home waits for the amounts too.
    expect(
      harness.storage.values['onboarding_bills_$qaTestUserId'],
      '["Rent","Electricity","Water"]',
    );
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
    expect(find.text('Allowance per payout'), findsOneWidget);
    await _enter(tester, 'onboarding-amount', '4000');
    await _continue(tester);
    await _continue(tester);
    await _tap(tester, 'I am not currently paying bills');
    await _continue(tester);
    await _finish(tester);

    final profile = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
    expect(profile['incomeType'], 'allowance');
    expect(profile['salaryAmount'], '4000.00');

    // Question 3 was left empty, and all three wallets still exist at zero.
    expect(
      harness.adapter
          .calls('POST', '/accounts')
          .map((r) => (r.jsonBody!['type'], r.jsonBody!['openingBalance'])),
      [('cash', '0.00'), ('bank', '0.00'), ('ewallet', '0.00')],
    );
  });

  testWidgets('setup cannot be skipped and its header only goes back', (
    tester,
  ) async {
    await _open(tester);

    expect(find.text('Skip for now'), findsNothing);
    expect(find.textContaining('STEP '), findsNothing);
    expect(find.byTooltip('Back'), findsNothing);

    await _tap(tester, 'Employee');
    await _continue(tester);
    expect(find.text('Skip for now'), findsNothing);
    expect(find.textContaining('STEP '), findsNothing);
    expect(find.byTooltip('Back'), findsOneWidget);
  });

  testWidgets('"I am not currently paying bills" clears the other bills and "Others" asks for a name', (
    tester,
  ) async {
    await _open(tester);
    await _tap(tester, 'Employee');
    await _continue(tester);
    await _tap(tester, 'Monthly');
    await _enter(tester, 'onboarding-amount', '25000');
    await _continue(tester);
    await _continue(tester);
    expect(find.text('QUESTION 4 OF 4'), findsOneWidget);
    expect(_canContinue(tester), isFalse);
    expect(find.textContaining('PSA Family Income and'), findsOneWidget);
    for (final gone in ['Something else', 'No regular bills']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }

    bool selected(String label) => tester
        .widget<FilterChip>(find.widgetWithText(FilterChip, label))
        .selected;

    await _tap(tester, 'Rent');
    await _tap(tester, 'I am not currently paying bills');
    expect(selected('Rent'), isFalse);
    expect(selected('I am not currently paying bills'), isTrue);
    await _tap(tester, 'Others');
    expect(selected('I am not currently paying bills'), isFalse);
    // "Others" needs a name before it counts.
    expect(_canContinue(tester), isFalse);
    await _enter(tester, 'onboarding-other-bill', 'Gym');
    expect(_canContinue(tester), isTrue);
    await _continue(tester);
    expect(find.text('Gym'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await qaSettle(tester);
    // Clearing the last choice locks Continue again.
    await _tap(tester, 'Others');
    expect(_canContinue(tester), isFalse);
  });

  testWidgets('every question fits a small phone', (tester) async {
    await _open(tester, viewport: const Size(360, 740));

    await tester.tap(find.text('Student'));
    await qaSettle(tester);
    await _continue(tester);
    await _tap(tester, 'Weekly');
    expect(find.text('PAID EVERY'), findsOneWidget);
    await _tap(tester, 'Daily (arawan)');
    expect(find.text('SCHOOL DAYS PER WEEK'), findsNothing);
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
