import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:reactive_forms/reactive_forms.dart';
import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../settings/screens/privacy_about_screen.dart';
import '../../../core/utils/password_rules.dart';
import '../widgets/auth_widgets.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen>
    with TickerProviderStateMixin {
  final formGroup = FormGroup(
    {
      'name': FormControl<String>(validators: [Validators.required]),
      'email': FormControl<String>(
        validators: [Validators.required, Validators.email],
      ),
      'password': FormControl<String>(
        validators: [Validators.required, Validators.delegate(_characterRules)],
      ),
      'confirmPassword': FormControl<String>(validators: [Validators.required]),
      'agreeToTerms': FormControl<bool>(
        value: false,
        validators: [Validators.requiredTrue],
      ),
    },
    validators: [Validators.mustMatch('password', 'confirmPassword')],
  );

  /// Uppercase, lowercase, a number, a special character and 8+ characters.
  static Map<String, dynamic>? _characterRules(AbstractControl<dynamic> c) {
    final password = (c.value as String?) ?? '';
    if (password.isEmpty) return null;
    return passwordCharacterRules.every((rule) => rule.test(password))
        ? null
        : {'passwordRules': true};
  }

  // The box to agree unlocks once both documents have been read.
  bool _termsRead = false;
  bool _privacyRead = false;

  // Reading one document opens the other straight away. Once both are read,
  // the box is ticked, so nobody has to go back and forth.
  Future<void> _readTerms() async {
    final read = await AboutScreen.showTermsSheet(
      context,
      confirmReading: true,
    );
    if (!read || !mounted) return;
    setState(() => _termsRead = true);
    if (_privacyRead) {
      _tickAgreement();
    } else {
      await _readPrivacyPolicy();
    }
  }

  Future<void> _readPrivacyPolicy() async {
    final read = await PrivacyPolicyScreen.showPrivacyPolicySheet(
      context,
      confirmReading: true,
    );
    if (!read || !mounted) return;
    setState(() => _privacyRead = true);
    if (_termsRead) {
      _tickAgreement();
    } else {
      await _readTerms();
    }
  }

  void _tickAgreement() {
    final box = formGroup.control('agreeToTerms');
    box.value = true;
    box.markAsTouched();
  }

  late final AnimationController _bgController;
  late final AnimationController _entryController;
  late final Animation<double> _fadeIn;
  late final Animation<Offset> _slideUp;
  late final Animation<double> _bgRotate;

  @override
  void initState() {
    super.initState();
    _bgController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    )..repeat();
    _bgRotate = Tween<double>(begin: 0, end: 6.28).animate(_bgController);
    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _fadeIn = CurvedAnimation(parent: _entryController, curve: Curves.easeOut);
    _slideUp = Tween<Offset>(begin: const Offset(0, 0.05), end: Offset.zero)
        .animate(
          CurvedAnimation(parent: _entryController, curve: Curves.easeOutCubic),
        );
    _entryController.forward();
  }

  @override
  void dispose() {
    _bgController.dispose();
    _entryController.dispose();
    formGroup.dispose();
    super.dispose();
  }

  Future<void> _handleRegister() async {
    if (ref.read(authProvider).isLoading) return;
    formGroup.markAllAsTouched();
    final passwordOk = passwordPassesAll(
      (formGroup.control('password').value as String?) ?? '',
      name: formGroup.control('name').value as String?,
      email: formGroup.control('email').value as String?,
    );
    if (!formGroup.valid || !passwordOk) {
      AppHaptics.heavyImpact();
      return;
    }
    // Read first: a successful sign-up replaces this screen.
    final onboarding = ref.read(onboardingProvider.notifier);
    try {
      onboarding.begin();
      await ref
          .read(authProvider.notifier)
          .register(
            formGroup.control('email').value as String,
            formGroup.control('password').value as String,
            displayName: formGroup.control('name').value as String,
          );
      if (mounted) context.go('/onboarding');
    } catch (_) {
      onboarding.abort();
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final size = MediaQuery.sizeOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = context.kColors;

    return Scaffold(
      backgroundColor: colors.canvas,
      body: Stack(
        children: [
          // ── Background with exact Figma radial gradients & radar arcs (Node 11:738) ──
          AuthBackground(
            rotateAnimation: _bgRotate,
            isDark: isDark,
            size: size,
          ),

          // ── Scrollable Content ────────────────────────────
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 16,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 342),
                  child: FadeTransition(
                    opacity: _fadeIn,
                    child: SlideTransition(
                      position: _slideUp,
                      child: ReactiveForm(
                        formGroup: formGroup,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: 12),

                            // ── Top Navigation (Node 11:741-746) ──
                            Align(
                              alignment: Alignment.centerLeft,
                              child: AuthBackButton(
                                onPressed: () {
                                  if (context.canPop()) {
                                    context.pop();
                                  } else {
                                    context.go('/login');
                                  }
                                },
                                size: 46,
                                radius: 22,
                                backgroundColor: isDark
                                    ? colors.cardHero.withValues(alpha: 0.55)
                                    : colors.card,
                                borderColor: isDark
                                    ? colors.icon.withValues(alpha: 0.28)
                                    : colors.cardBorder,
                                hasBlur: true,
                              ),
                            ),
                            const SizedBox(height: 28),

                            // ── Title (Node 11:747-750) ──
                            Text(
                              'Create your account.',
                              style: GoogleFonts.bricolageGrotesque(
                                fontWeight: FontWeight.w700,
                                fontSize: 32,
                                height: 1.1,
                                color: colors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),

                            // ── Subtitle (Node 11:751-753) ──
                            Text(
                              'Takes a minute. Then we tailor KasyaBa? to you.',
                              style: GoogleFonts.dmSans(
                                fontSize: 15,
                                fontWeight: FontWeight.w400,
                                height: 1.45,
                                color: isDark
                                    ? colors.icon
                                    : colors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 24),

                            // ── Form Card (Node 11:754-775, width: 342, r: 32) ──
                            AuthFormCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (authState.error != null) ...[
                                    AuthErrorBanner(message: authState.error!),
                                    const SizedBox(height: 14),
                                  ],

                                  // FULL NAME Field (Node 11:756-761)
                                  AuthReactiveField(
                                    formControlName: 'name',
                                    label: 'Full name',
                                    hintText: 'Juan Dela Cruz',
                                    textInputAction: TextInputAction.next,
                                    validationMessages: {
                                      ValidationMessage.required: (_) =>
                                          'Please enter your name',
                                    },
                                  ),
                                  const SizedBox(height: 14),

                                  // EMAIL Field (Node 11:762-767)
                                  AuthReactiveField(
                                    formControlName: 'email',
                                    label: 'Email',
                                    hintText: 'name@example.com',
                                    keyboardType: TextInputType.emailAddress,
                                    textInputAction: TextInputAction.next,
                                    validationMessages: {
                                      ValidationMessage.required: (_) =>
                                          'Email is required',
                                      ValidationMessage.email: (_) =>
                                          'Enter a valid email address',
                                    },
                                  ),
                                  const SizedBox(height: 14),

                                  // PASSWORD Field (Node 11:768-773)
                                  AuthReactiveField(
                                    formControlName: 'password',
                                    label: 'Password',
                                    hintText: 'At least 8 characters',
                                    isPasswordField: true,
                                    textInputAction: TextInputAction.next,
                                    validationMessages: {
                                      ValidationMessage.required: (_) =>
                                          'Password is required',
                                      'passwordRules': (_) =>
                                          'Meet every rule below',
                                    },
                                  ),
                                  ReactiveFormConsumer(
                                    builder: (context, form, child) {
                                      final password =
                                          (form.control('password').value
                                              as String?) ??
                                          '';
                                      return PasswordStrengthBar(
                                        password: password,
                                        name: form.control('name').value
                                            as String?,
                                        email: form.control('email').value
                                            as String?,
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 14),

                                  // CONFIRM PASSWORD Field
                                  AuthReactiveField(
                                    formControlName: 'confirmPassword',
                                    label: 'Confirm password',
                                    hintText: 'Re-enter your password',
                                    isPasswordField: true,
                                    textInputAction: TextInputAction.done,
                                    onSubmitted: _handleRegister,
                                    validationMessages: {
                                      ValidationMessage.required: (_) =>
                                          'Please confirm your password',
                                      ValidationMessage.mustMatch: (_) =>
                                          'Passwords do not match',
                                    },
                                  ),
                                  ReactiveFormConsumer(
                                    builder: (context, form, child) {
                                      final password =
                                          (form.control('password').value
                                              as String?) ??
                                          '';
                                      final confirm =
                                          (form.control('confirmPassword').value
                                              as String?) ??
                                          '';
                                      // The field shows its own error once
                                      // checked; this line then steps aside.
                                      final field = form.control(
                                        'confirmPassword',
                                      );
                                      return PasswordMatchIndicator(
                                        isMatching: password == confirm,
                                        hasConfirmText:
                                            confirm.isNotEmpty &&
                                            !(field.touched && field.hasErrors),
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 16),

                                  // Terms & Conditions Checkbox (Figma Luxury Squircle)
                                  AuthTermsCheckbox(
                                    formControlName: 'agreeToTerms',
                                    termsRead: _termsRead,
                                    privacyRead: _privacyRead,
                                    onTapTerms: _readTerms,
                                    onTapPrivacy: _readPrivacyPolicy,
                                  ),
                                  const SizedBox(height: 18),

                                  // Continue Button (Node 11:774-775, height: 56, r: 28)
                                  // Disabled until the password is Good or
                                  // Strong.
                                  ReactiveFormConsumer(
                                    builder: (context, form, child) {
                                      final password =
                                          (form.control('password').value
                                              as String?) ??
                                          '';
                                      final strongEnough = passwordPassesAll(
                                        password,
                                        name: form.control('name').value
                                            as String?,
                                        email: form.control('email').value
                                            as String?,
                                      );
                                      return AuthPrimaryPillButton(
                                        isLoading: authState.isLoading,
                                        onPressed: strongEnough
                                            ? _handleRegister
                                            : null,
                                        label: 'Continue',
                                        height: 56,
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 28),

                            // ── Footnote (Node 11:776-778) ──
                            const AuthTrustFooter(),
                            const SizedBox(height: 16),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
