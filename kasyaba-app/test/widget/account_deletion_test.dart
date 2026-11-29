// Deleting an account has a 30-day wait; signing in during it can keep it.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kasyaba/core/auth/auth_provider.dart';
import 'package:kasyaba/features/auth/screens/login_screen.dart';

import 'support/qa_harness.dart';

const _pending = QaHttpResponse(
  statusCode: 403,
  payload: {
    'error': {
      'code': 'ACCOUNT_PENDING_DELETION',
      'message': 'This account is set to be deleted on December 29, 2026.',
      'fields': {'deletionScheduledAt': '2026-12-29T04:00:00.000Z'},
    },
  },
);

const _session = {
  'data': {
    'accessToken': 'a',
    'refreshToken': 'r',
    'user': {'id': qaTestUserId, 'email': qaTestEmail},
  },
};

Future<QaHarness> _signIn(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final harness = QaHarness(authenticated: false);
  harness.adapter.responder = (request) {
    if (request.path != '/auth/login') {
      return QaHttpResponse.ok(<String, dynamic>{'data': <String, dynamic>{}});
    }
    return request.jsonBody?['cancelDeletion'] == true
        ? QaHttpResponse.ok(_session)
        : _pending;
  };
  final router = GoRouter(
    initialLocation: '/login',
    routes: [
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(
        path: '/dashboard',
        builder: (_, _) => const Scaffold(body: Text('Dashboard')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: harness.baseOverrides,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await _settle(tester);

  final fields = find.byType(TextField);
  await tester.enterText(fields.at(0), qaTestEmail);
  await tester.enterText(fields.at(1), 'Abcdefgh12');
  await tester.ensureVisible(find.text('Sign in'));
  await tester.tap(find.text('Sign in'));
  await _settle(tester);
  return harness;
}

// The sign-in screen animates for ever, so it never "settles".
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('signing in offers to keep an account waiting to be deleted', (
    tester,
  ) async {
    final harness = await _signIn(tester);

    expect(find.text('Keep your account?'), findsOneWidget);
    expect(find.textContaining('December 29, 2026'), findsOneWidget);
    expect(
      harness.adapter.calls('POST', '/auth/login').single.jsonBody,
      isNot(contains('cancelDeletion')),
    );

    await tester.tap(find.text('Keep my account'));
    await _settle(tester);

    expect(
      harness.adapter.calls('POST', '/auth/login').last.jsonBody,
      containsPair('cancelDeletion', true),
    );
    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Your account will not be deleted.'), findsOneWidget);
    await _settle(tester);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('"Not now" keeps the user signed out and the deletion set', (
    tester,
  ) async {
    final harness = await _signIn(tester);

    await tester.tap(find.text('Not now'));
    await _settle(tester);

    expect(harness.adapter.calls('POST', '/auth/login'), hasLength(1));
    expect(find.text('Dashboard'), findsNothing);
    expect(harness.storage.values['access_token'], isNull);
  });

  group('asking for deletion', () {
    Future<DateTime?> delete(QaHttpResponse reply) async {
      final harness = QaHarness();
      harness.adapter.responder = (request) => request.method == 'DELETE'
          ? reply
          : QaHttpResponse.ok(<String, dynamic>{
              'data': harness.adapter.authProfile,
            });
      final container = ProviderContainer(overrides: harness.baseOverrides);
      addTearDown(container.dispose);
      final notifier = container.read(authProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final date = await notifier.deleteAccount(password: 'Abcdefgh12');
      expect(container.read(authProvider).isAuthenticated, isFalse);
      return date;
    }

    test('signs out and reports the date', () async {
      final date = await delete(
        QaHttpResponse.ok(<String, dynamic>{
          'data': {'deletionScheduledAt': '2026-12-29T04:00:00.000Z'},
        }),
      );
      expect(date, DateTime.parse('2026-12-29T04:00:00.000Z'));
    });

    test('still works with a server that deletes at once', () async {
      expect(
        await delete(const QaHttpResponse(statusCode: 204, payload: null)),
        isNull,
      );
    });
  });
}
