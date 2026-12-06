import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:reactive_forms/reactive_forms.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../core/utils/password_rules.dart';
import '../widgets/auth_widgets.dart';

class NewPasswordScreen extends ConsumerStatefulWidget {
  final String email;
  final String resetToken;

  const NewPasswordScreen({
    super.key,
    required this.email,
    required this.resetToken,
  });

  @override
  ConsumerState<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends ConsumerState<NewPasswordScreen> {
  final formGroup = FormGroup(
    {
      'newPassword': FormControl<String>(
        validators: [
          Validators.required,
          Validators.delegate(
            (c) => passwordCharacterRules.every(
                  (rule) => rule.test((c.value as String?) ?? ''),
                )
                ? null
                : {'passwordRules': true},
          ),
        ],
      ),
      'confirmPassword': FormControl<String>(validators: [Validators.required]),
    },
    validators: [Validators.mustMatch('newPassword', 'confirmPassword')],
  );

  String? _localError;

  @override
  void dispose() {
    formGroup.dispose();
    super.dispose();
  }

  Future<void> _handleResetPassword() async {
    if (ref.read(authProvider).isLoading) return;
    formGroup.markAllAsTouched();
    if (!formGroup.valid) return;

    final newPassword = formGroup.control('newPassword').value as String;
    if (!passwordPassesAll(newPassword, email: widget.email)) return;

    setState(() {
      _localError = null;
    });

    try {
      await ref
          .read(authProvider.notifier)
          .resetPassword(
            resetToken: widget.resetToken,
            newPassword: newPassword,
          );

      if (!mounted) return;

      KasyabaToast.showSuccess(
        context,
        'Password updated! Please sign in with your new password.',
      );
      context.go('/login');
    } catch (_) {
      if (mounted) {
        final authError = ref.read(authProvider).error;
        if (authError != null && authError.toLowerCase().contains('expired')) {
          KasyabaToast.showError(
            context,
            'Reset session expired. Please request a new verification code.',
          );
          context.go('/forgot-password');
        } else {
          setState(() {
            _localError = authError ?? 'Failed to update password. Try again.';
          });
        }
      }
    }
  }

  void _handleBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/forgot-password');
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final size = MediaQuery.sizeOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = context.kColors;
    final errorMessage = _localError ?? authState.error;

    return Scaffold(
      backgroundColor: colors.canvas,
      body: Stack(
        children: [
          AuthForgotPassBackground(size: size, isDark: isDark),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 350),
                        child: ReactiveForm(
                          formGroup: formGroup,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Align(
                                alignment: Alignment.centerLeft,
                                child: AuthBackButton(onPressed: _handleBack),
                              ),
                              const SizedBox(height: 24),
                              Text(
                                'New password',
                                style: GoogleFonts.bricolageGrotesque(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 32,
                                  height: 1.1,
                                  color: colors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Set a strong password to secure your KasyaBa? account.',
                                style: GoogleFonts.dmSans(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w400,
                                  height: 1.45,
                                  color: colors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 20),

                              // ── Form Card (Node 11:806, 342px, r=32) ──
                              AuthFormCard(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (errorMessage != null) ...[
                                      AuthErrorBanner(message: errorMessage),
                                      const SizedBox(height: 14),
                                    ],

                                    // NEW PASSWORD Field
                                    AuthReactiveField(
                                      formControlName: 'newPassword',
                                      label: 'New password',
                                      hintText: '••••••••',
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
                                            (form.control('newPassword').value
                                                as String?) ??
                                            '';
                                        return PasswordStrengthBar(
                                          password: password,
                                          email: widget.email,
                                        );
                                      },
                                    ),
                                    const SizedBox(height: 14),

                                    // CONFIRM PASSWORD Field
                                    AuthReactiveField(
                                      formControlName: 'confirmPassword',
                                      label: 'Confirm password',
                                      hintText: '••••••••',
                                      isPasswordField: true,
                                      textInputAction: TextInputAction.done,
                                      onSubmitted: _handleResetPassword,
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
                                            (form.control('newPassword').value
                                                as String?) ??
                                            '';
                                        final confirm =
                                            (form
                                                    .control('confirmPassword')
                                                    .value
                                                as String?) ??
                                            '';
                                        final field = form.control(
                                          'confirmPassword',
                                        );
                                        return PasswordMatchIndicator(
                                          isMatching:
                                              password.isNotEmpty &&
                                              confirm.isNotEmpty &&
                                              password == confirm,
                                          hasConfirmText:
                                              confirm.isNotEmpty &&
                                              !(field.touched &&
                                                  field.hasErrors),
                                        );
                                      },
                                    ),
                                    const SizedBox(height: 20),

                                    // Primary Pill Button matching Login
                                    AuthPrimaryPillButton(
                                      isLoading: authState.isLoading,
                                      onPressed: _handleResetPassword,
                                      label: 'Reset password',
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
