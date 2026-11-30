import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/features/auth/screens/login_screen.dart';
import 'package:kasyaba/features/auth/screens/register_screen.dart';
import 'package:kasyaba/features/auth/screens/forgot_password_screen.dart';
import 'package:kasyaba/features/auth/screens/otp_verification_screen.dart';
import 'package:kasyaba/features/auth/screens/new_password_screen.dart';
import 'package:kasyaba/features/auth/widgets/auth_widgets.dart';

void main() {
  testWidgets('LoginScreen renders brand lockup, explicit labels, demo button, and trust footer',
      (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: LoginScreen(),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));

    // Brand lockup and runway badge
    expect(find.text('KasyaBa?'), findsOneWidget);
    expect(find.text('Can I afford it?'), findsOneWidget);

    // Title and subtitle
    expect(find.text('Welcome back.'), findsOneWidget);
    expect(find.text('Pick up where your runway left off.'), findsOneWidget);

    // Explicit typography labels
    expect(find.text('EMAIL'), findsOneWidget);
    expect(find.text('PASSWORD'), findsOneWidget);

    // Forgot password link
    expect(find.text('Forgot password?'), findsOneWidget);

    // Primary Sign in button
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('OR'), findsNothing);
    expect(find.text('Continue with Demo Account'), findsNothing);

    // Bottom reassurance footnote
    expect(find.text('Server-backed security. Instant on-device math.'), findsOneWidget);

    // Test Forgot Password dialog
    await tester.ensureVisible(find.text('Forgot password?'));
    await tester.tap(find.text('Forgot password?'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Reset Password'), findsOneWidget);
    expect(find.text('Understood'), findsOneWidget);

    await tester.tap(find.text('Understood'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Reset Password'), findsNothing);
  });

  testWidgets('RegisterScreen renders exact Figma elements, form card, and continue button',
      (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: RegisterScreen(),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));

    // No step counter above the form.
    expect(find.textContaining('STEP '), findsNothing);

    // Screen Title and Subtitle
    expect(find.text('Create your account.'), findsOneWidget);
    expect(find.text('Takes a minute. Then we tailor KasyaBa? to you.'), findsOneWidget);

    // Explicit field labels
    expect(find.text('FULL NAME'), findsOneWidget);
    expect(find.text('EMAIL'), findsOneWidget);
    expect(find.text('PASSWORD'), findsOneWidget);
    expect(find.text('CONFIRM PASSWORD'), findsOneWidget);

    // Primary Continue button
    expect(find.text('Continue'), findsOneWidget);

    // Trust footer
    expect(find.text('Server-backed security. Instant on-device math.'), findsOneWidget);

    // Fill form and check validity
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(4));
    await tester.enterText(fields.at(0), 'Juan Dela Cruz');
    await tester.enterText(fields.at(1), 'juan@example.com');
    await tester.enterText(fields.at(2), 'Password123!');
    await tester.enterText(fields.at(3), 'Password123!');
    await tester.pump();

    // Password strength and match indicators are wired to the form
    expect(find.text('8+ characters'), findsOneWidget);
    expect(find.text('A number'), findsOneWidget);
    expect(find.text('Strong'), findsOneWidget);
    expect(find.text('Passwords match'), findsOneWidget);

    // Terms & Conditions checkbox rendered
    expect(find.text('Terms & Conditions'), findsOneWidget);
    expect(find.text('Privacy Policy'), findsOneWidget);

    // Tapping Continue without checking triggers validation message
    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('You must accept the Terms & Conditions to proceed'),
      findsOneWidget,
    );

    final box = find.descendant(
      of: find.byType(AuthTermsCheckbox),
      matching: find.byType(AnimatedContainer),
    );
    bool isTicked() => find
        .descendant(of: box, matching: find.byIcon(Icons.check_rounded))
        .evaluate()
        .isNotEmpty;
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tapIt(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pump();
      await tester.tap(finder);
      await settle();
    }

    // The box cannot be ticked first: tapping it opens the terms to read.
    await tapIt(box);
    expect(isTicked(), isFalse);
    expect(find.text('Terms of Service'), findsOneWidget);
    // Closing without confirming does not count as read.
    await tapIt(find.text('Close'));
    expect(find.text('Open and read both before ticking this box.'), findsOneWidget);

    await tapIt(box);
    await tapIt(find.text('I have read the Terms'));
    expect(find.text('Terms read. Now read the privacy policy.'), findsOneWidget);
    expect(isTicked(), isFalse);

    // With only one read, tapping the box opens the other.
    await tapIt(box);
    await tapIt(find.text('I have read the Privacy Policy'));
    expect(find.textContaining('before ticking'), findsNothing);
    expect(isTicked(), isFalse);

    // Now it ticks, which clears the validation error.
    await tapIt(box);
    expect(isTicked(), isTrue);
    expect(
      find.text('You must accept the Terms & Conditions to proceed'),
      findsNothing,
    );
  });

  test('password strength follows the two requirements', () {
    expect(passwordStrengthLevel(''), 0);
    expect(passwordStrengthLevel('abc1'), 1);
    expect(passwordStrengthLevel('abcdefgh'), 2);
    // Figma's filled example: ten characters with a number reads "Good".
    expect(passwordStrengthLevel('abcdefgh12'), 3);
    expect(passwordStrengthLevel('Password123!'), 4);
  });

  testWidgets('sign-up needs a number and ticks each requirement', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: RegisterScreen())),
    );
    await tester.pump(const Duration(milliseconds: 1000));
    final fields = find.byType(TextField);

    await tester.enterText(fields.at(2), 'abcdefgh');
    await tester.pump();
    expect(find.text('Fair'), findsOneWidget);
    // Only the length is ticked so far.
    expect(find.byIcon(Icons.circle_outlined), findsOneWidget);

    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Add at least one number'), findsOneWidget);

    await tester.enterText(fields.at(2), 'abcdefgh12');
    await tester.pump();
    expect(find.text('Good'), findsOneWidget);
    expect(find.byIcon(Icons.circle_outlined), findsNothing);
    expect(find.text('Add at least one number'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ForgotPasswordScreen renders exact Figma elements, back button, inline field, and action button',
      (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: ForgotPasswordScreen(),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Title and Subtitle
    expect(find.text('Reset your password'), findsOneWidget);
    expect(find.textContaining('Enter the email you signed up with'), findsOneWidget);

    // Inline capsule email field and label
    expect(find.text('Email'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    // Sign in link
    expect(find.text('Remembered it? '), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);

    // Primary Action Button
    expect(find.text('Send code'), findsOneWidget);
  });

  testWidgets('OtpVerificationScreen renders verification code title, cells, expiry, and action button',
      (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: OtpVerificationScreen(email: 'test@kasyaba.app'),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Verification Code'), findsOneWidget);
    expect(
      find.text('Enter the 6-digit code sent to test@kasyaba.app.'),
      findsOneWidget,
    );
    expect(find.textContaining('Code expires in'), findsOneWidget);
    expect(find.textContaining('Resend'), findsOneWidget);
    expect(find.text('Verify code'), findsOneWidget);
  });

  testWidgets('NewPasswordScreen renders new password, confirm password, and action button',
      (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: NewPasswordScreen(
            email: 'test@kasyaba.app',
            resetToken: 'mock-token',
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('New password'), findsOneWidget);
    expect(find.text('Set a strong password to secure your KasyaBa? account.'), findsOneWidget);
    expect(find.text('NEW PASSWORD'), findsOneWidget);
    expect(find.text('CONFIRM PASSWORD'), findsOneWidget);
    expect(find.text('Reset password'), findsOneWidget);

    // Visibility toggle eye icon
    final eyeIcons = find.byIcon(Icons.visibility_off_outlined);
    expect(eyeIcons, findsNWidgets(2));

    // Tap first eye icon to reveal password
    await tester.tap(eyeIcons.first);
    await tester.pump();
    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
  });
}
