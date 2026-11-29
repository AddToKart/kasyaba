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

Future<QaHarness> _open(WidgetTester tester, {Size? viewport}) async {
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
      'data': harness.adapter.authProfile,
    });
  };
  // A running app has restored the session before onboarding appears.
  ProviderScope.containerOf(
    tester.element(find.byType(OnboardingScreen)),
  ).read(authProvider);
  await qaSettle(tester);
  return harness;
}

void main() {
  testWidgets('salary answers save the profile and all three wallets', (
    tester,
  ) async {
    final harness = await _open(tester);

    expect(
      tester.widget<PillButton>(find.byType(PillButton)).onPressed,
      isNull,
    );
    await tester.tap(find.text('Salary'));
    await qaSettle(tester);
    await _continue(tester);

    // Nothing is chosen for the user, so Continue waits for a choice.
    expect(_anyChipSelected(tester), isFalse);
    await _enter(tester, 'onboarding-amount', '25000');
    expect(_canContinue(tester), isFalse);
    await _tap(tester, 'Twice a month');
    expect(_canContinue(tester), isTrue);
    await _continue(tester);

    await _enter(tester, 'onboarding-cash', '1500');
    await _enter(tester, 'onboarding-ewallet', '2700');
    expect(find.text('₱4,200.00'), findsOneWidget);
    await _continue(tester);

    expect(_canContinue(tester), isFalse);
    await _tap(tester, 'Rent');
    expect(_canContinue(tester), isTrue);
    await _continue(tester);

    // Nothing is written before the user confirms the summary.
    expect(harness.adapter.calls('POST', '/accounts'), isEmpty);
    expect(harness.adapter.calls('PATCH', '/auth/me'), isEmpty);

    await tester.tap(find.text('Open my dashboard'));
    // The app's router replaces the screen once saving ends; without it the
    // button keeps spinning, so pump fixed frames instead of settling.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final profile = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
    expect(profile['incomeType'], 'salary');
    expect(profile['salaryAmount'], '25000.00');
    expect(profile['paydayFrequency'], 'semi-monthly');
    expect(profile['paydaySchedule'], '15th & 30th');

    final wallets = harness.adapter.calls('POST', '/accounts');
    expect(
      wallets.map((r) => (r.jsonBody!['name'], r.jsonBody!['openingBalance'])),
      [('Cash Wallet', '1500.00'), ('Bank', '0.00'), ('E-wallet', '2700.00')],
    );
    expect(harness.storage.values['onboarding_bills_$qaTestUserId'], '["Rent"]');
    // The tutorial starts once setup is done.
    expect(
      ProviderScope.containerOf(
        tester.element(find.byType(OnboardingScreen)),
      ).read(tourStepProvider),
      0,
    );
  });

  testWidgets('other income skips the pay question', (tester) async {
    await _open(tester);

    await tester.tap(find.text('Something else'));
    await qaSettle(tester);
    await _continue(tester);

    expect(find.text('QUESTION 3 OF 4'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await qaSettle(tester);
    expect(find.text('QUESTION 1 OF 4'), findsOneWidget);
  });

  testWidgets('a student is saved to the account as having an allowance', (
    tester,
  ) async {
    final harness = await _open(tester);

    await tester.tap(find.text('Allowance'));
    await qaSettle(tester);
    await _continue(tester);
    expect(_anyChipSelected(tester), isFalse);
    await tester.tap(find.text('Monthly'));
    await qaSettle(tester);
    await _enter(tester, 'onboarding-amount', '4000');
    await tester.tap(find.text('Choose a date'));
    await qaSettle(tester);
    await tester.tap(find.text('OK'));
    await qaSettle(tester);
    await _continue(tester);
    await _continue(tester);
    await _tap(tester, 'No regular bills');
    await _continue(tester);
    await tester.tap(find.text('Open my dashboard'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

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

  testWidgets('no regular income saves the choice and no salary', (
    tester,
  ) async {
    final harness = await _open(tester);

    await tester.tap(find.text('Something else'));
    await qaSettle(tester);
    await _continue(tester);
    await _continue(tester);
    await _tap(tester, 'No regular bills');
    await _continue(tester);
    await tester.tap(find.text('Open my dashboard'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final profile = harness.adapter.calls('PATCH', '/auth/me').single.jsonBody!;
    expect(profile, {'incomeType': 'other'});
    // "No regular bills" is not remembered as a bill.
    expect(harness.storage.values['onboarding_bills_$qaTestUserId'], '[]');
  });

  testWidgets('setup cannot be skipped and its header only goes back', (
    tester,
  ) async {
    await _open(tester);

    expect(find.text('Skip for now'), findsNothing);
    expect(find.textContaining('STEP '), findsNothing);
    expect(find.byTooltip('Back'), findsNothing);

    await _tap(tester, 'Salary');
    await _continue(tester);
    expect(find.text('Skip for now'), findsNothing);
    expect(find.textContaining('STEP '), findsNothing);
    expect(find.byTooltip('Back'), findsOneWidget);
  });

  testWidgets('"No regular bills" cannot be combined with a bill', (
    tester,
  ) async {
    await _open(tester);
    await _tap(tester, 'Something else');
    await _continue(tester);
    await _continue(tester);
    expect(find.text('QUESTION 4 OF 4'), findsOneWidget);
    expect(_canContinue(tester), isFalse);

    bool selected(String label) => tester
        .widget<FilterChip>(find.widgetWithText(FilterChip, label))
        .selected;

    await _tap(tester, 'Rent');
    await _tap(tester, 'No regular bills');
    expect(selected('Rent'), isFalse);
    expect(selected('No regular bills'), isTrue);
    await _tap(tester, 'Water');
    expect(selected('No regular bills'), isFalse);
    expect(selected('Water'), isTrue);

    // Clearing the last choice locks Continue again.
    await _tap(tester, 'Water');
    expect(_canContinue(tester), isFalse);
  });

  testWidgets('every question fits a small phone', (tester) async {
    await _open(tester, viewport: const Size(360, 740));

    await tester.tap(find.text('Allowance'));
    await qaSettle(tester);
    await _continue(tester);
    expect(find.text('How much is your allowance?'), findsOneWidget);
    await _tap(tester, 'Weekly');
    expect(find.text('Choose a date'), findsOneWidget);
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
