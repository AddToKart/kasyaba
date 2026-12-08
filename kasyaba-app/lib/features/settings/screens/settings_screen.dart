import 'package:flutter/material.dart';
import '../../auth/widgets/auth_widgets.dart';
import '../widgets/edit_income_type_sheet.dart';
import '../widgets/edit_money_sheet.dart';
import '../widgets/edit_pay_sheet.dart';
import '../widgets/edit_profile_sheet.dart';
import '../widgets/profile_avatar.dart';
import '../../../core/utils/profile_summary.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../tour/tour.dart';
import '../../transactions/widgets/category_picker_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../app/theme/kasyaba_tokens.dart';
import '../../../core/app_info.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/theme_provider.dart';
import '../../../core/utils/password_rules.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../shared/widgets/pill_button.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  Widget _sheetPasswordInputField({
    required String label,
    required TextEditingController controller,
    required String hint,
    required bool obscure,
    required VoidCallback onToggleObscure,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 8),
          child: Text(
            label,
            style: GoogleFonts.dmSans(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
              color: context.kColors.textSecondary,
            ),
          ),
        ),
        TextField(
          controller: controller,
          obscureText: obscure,
          style: GoogleFonts.dmSans(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: context.kColors.textPrimary,
          ),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: GoogleFonts.dmSans(
              fontSize: 15,
              color: context.kColors.icon.withValues(alpha: 0.4),
            ),
            filled: true,
            fillColor: context.kColors.inputFill,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 22,
              vertical: 17,
            ),
            suffixIcon: GestureDetector(
              onTap: onToggleObscure,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.only(right: 18, left: 10),
                child: Icon(
                  obscure
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  color: context.kColors.icon,
                  size: 20,
                ),
              ),
            ),
            suffixIconConstraints: const BoxConstraints(
              minWidth: 44,
              minHeight: 44,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: BorderSide(
                color: context.kColors.cardBorder,
                width: 1.0,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: BorderSide(
                color: context.kColors.icon,
                width: 1.5,
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _showChangePasswordSheet() {
    AppHaptics.selectionClick();
    final currentPasswordController = TextEditingController();
    final newPasswordController = TextEditingController();
    final confirmPasswordController = TextEditingController();
    var isSubmitting = false;
    var obscureCurrent = true;
    var obscureNew = true;
    var obscureConfirm = true;
    String? sheetError;

    showKasyabaSheet<void>(
      context: context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;

          return AppSheet(
            color: context.kColors.canvas,
            padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Change Password',
                  style: GoogleFonts.bricolageGrotesque(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: context.kColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Use at least 8 characters, including a number.',
                  style: GoogleFonts.dmSans(
                    fontSize: 14,
                    color: context.kColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                if (sheetError != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: context.kColors.dangerTint,
                      border: Border.all(
                        color: context.kColors.danger.withValues(alpha: 0.35),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          color: context.kColors.danger,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            sheetError!,
                            style: GoogleFonts.dmSans(
                              color: context.kColors.danger,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                _sheetPasswordInputField(
                  label: 'CURRENT PASSWORD',
                  controller: currentPasswordController,
                  hint: 'Enter your current password',
                  obscure: obscureCurrent,
                  onToggleObscure: () =>
                      setModalState(() => obscureCurrent = !obscureCurrent),
                ),
                const SizedBox(height: 14),
                _sheetPasswordInputField(
                  label: 'NEW PASSWORD',
                  controller: newPasswordController,
                  hint: 'At least 8 characters',
                  obscure: obscureNew,
                  onToggleObscure: () =>
                      setModalState(() => obscureNew = !obscureNew),
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: newPasswordController,
                  builder: (_, value, _) =>
                      PasswordStrengthBar(
                        password: value.text,
                        name: ref.read(userProfileProvider).valueOrNull?.displayName,
                        email: ref.read(userProfileProvider).valueOrNull?.email,
                      ),
                ),
                const SizedBox(height: 14),
                _sheetPasswordInputField(
                  label: 'CONFIRM NEW PASSWORD',
                  controller: confirmPasswordController,
                  hint: 'Re-enter your new password',
                  obscure: obscureConfirm,
                  onToggleObscure: () =>
                      setModalState(() => obscureConfirm = !obscureConfirm),
                ),
                const SizedBox(height: 24),
                PillButton(
                  label: isSubmitting ? 'Updating...' : 'Update Password',
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final currentPass = currentPasswordController.text;
                          final newPass = newPasswordController.text;
                          final confirmPass = confirmPasswordController.text;

                          if (currentPass.isEmpty) {
                            setModalState(
                              () => sheetError =
                                  'Please enter your current password.',
                            );
                            return;
                          }
                          final profile = ref
                              .read(userProfileProvider)
                              .valueOrNull;
                          if (!passwordPassesAll(
                            newPass,
                            name: profile?.displayName,
                            email: profile?.email,
                          )) {
                            setModalState(
                              () => sheetError =
                                  'The new password must meet every rule shown.',
                            );
                            return;
                          }
                          if (newPass != confirmPass) {
                            setModalState(
                              () => sheetError =
                                  'New passwords do not match.',
                            );
                            return;
                          }
                          if (currentPass == newPass) {
                            setModalState(
                              () => sheetError =
                                  'New password must be different from your current password.',
                            );
                            return;
                          }

                          setModalState(() {
                            isSubmitting = true;
                            sheetError = null;
                          });
                          try {
                            await ref
                                .read(authProvider.notifier)
                                .changePassword(
                                  currentPassword: currentPass,
                                  newPassword: newPass,
                                );
                            if (sheetContext.mounted) {
                              Navigator.of(sheetContext).pop();
                            }
                            if (mounted) {
                              KasyabaToast.showSuccess(
                                context,
                                'Password updated successfully.',
                              );
                            }
                          } catch (error) {
                            if (sheetContext.mounted) {
                              setModalState(
                                () => sheetError = friendlyErrorMessage(
                                  error,
                                  fallback: 'Failed to update password.',
                                ),
                              );
                            }
                          } finally {
                            if (sheetContext.mounted) {
                              setModalState(() => isSubmitting = false);
                            }
                          }
                        },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _themeModeLabel(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'Light';
      case ThemeMode.system:
        return 'System (follow device)';
      case ThemeMode.dark:
        return 'Dark';
    }
  }

  void _showAppearanceSheet() {
    AppHaptics.selectionClick();
    showKasyabaSheet<void>(
      context: context,
      builder: (sheetContext) {
        final current = ref.read(themeModeProvider);

        void select(ThemeMode mode) {
          AppHaptics.selectionClick();
          ref.read(themeModeProvider.notifier).setThemeMode(mode);
          Navigator.of(sheetContext).pop();
        }

        Widget option({
          required String label,
          required IconData icon,
          required ThemeMode mode,
        }) {
          final selected = current == mode;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: PillButton(
              label: label,
              icon: icon,
              height: 50,
              variant: selected
                  ? PillButtonVariant.primary
                  : PillButtonVariant.secondary,
              onPressed: () => select(mode),
            ),
          );
        }

        return AppSheet(
          color: context.kColors.canvas,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Appearance',
                style: GoogleFonts.bricolageGrotesque(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: context.kColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Choose how KasyaBa? looks on this device.',
                style: GoogleFonts.dmSans(
                  fontSize: 14,
                  color: context.kColors.textSecondary,
                ),
              ),
              const SizedBox(height: 18),
              option(
                label: 'Dark',
                icon: Icons.dark_mode_rounded,
                mode: ThemeMode.dark,
              ),
              option(
                label: 'Light',
                icon: Icons.light_mode_rounded,
                mode: ThemeMode.light,
              ),
              option(
                label: 'System',
                icon: Icons.brightness_auto_rounded,
                mode: ThemeMode.system,
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final profileAsync = ref.watch(userProfileProvider);
    final themeMode = ref.watch(themeModeProvider);

    final displayName = authState.displayName ?? 'User';

    return Scaffold(
      backgroundColor: context.kColors.canvas,
      body: Container(
        decoration: BoxDecoration(gradient: context.kColors.backgroundGradient),
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              20,
              16,
              20,
              KasyabaTokens.dockClearance,
            ),
            children: [
              FadeSlideEntrance.staggered(
                index: 0,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Profile',
                    style: GoogleFonts.bricolageGrotesque(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      color: context.kColors.textPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FadeSlideEntrance.staggered(
                index: 1,
                child: _ProfileCard(
                  name: displayName,
                  email: authState.email ?? 'No email set',
                  avatarUrl: profileAsync.valueOrNull?.avatarUrl,
                  onEdit: () => showEditProfileSheet(context),
                ),
              ),
              const SizedBox(height: 24),
              FadeSlideEntrance.staggered(
                index: 2,
                child: _MySetup(
                  profileAsync: profileAsync,
                  onEditType: _editIncomeType,
                  onEditPay: _editPay,
                  onEditMoney: () => showEditMoneySheet(context),
                  moneyText: _moneyText(),
                ),
              ),
              const SizedBox(height: 20),
              FadeSlideEntrance.staggered(
                index: 3,
                child: _sectionHeader('NOTIFICATIONS'),
              ),
              const SizedBox(height: 6),
              FadeSlideEntrance.staggered(
                index: 4,
                child: _settingsCard([
                  _SettingsRow(
                    icon: Icons.notifications_none_rounded,
                    title: 'Notifications',
                    subtitle: 'Choose which alerts you get',
                    onTap: () => context.push('/settings/notifications'),
                  ),
                ]),
              ),
              const SizedBox(height: 20),
              FadeSlideEntrance.staggered(
                index: 5,
                child: _sectionHeader('MORE'),
              ),
              const SizedBox(height: 6),
              FadeSlideEntrance.staggered(
                index: 6,
                child: _settingsCard([
                  _SettingsRow(
                    title: 'Appearance',
                    subtitle: _themeModeLabel(themeMode),
                    onTap: _showAppearanceSheet,
                  ),
                  _divider(),
                  _SettingsRow(
                    icon: Icons.account_balance_wallet_outlined,
                    title: 'Accounts and wallets',
                    subtitle: 'See, hide or remove a wallet',
                    onTap: () => context.push('/accounts'),
                  ),
                  _divider(),
                  _SettingsRow(
                    icon: Icons.receipt_long_outlined,
                    title: 'Categories',
                    subtitle: 'Groups for your spending',
                    onTap: () =>
                        showCategoryPickerSheet(context, selectedName: null),
                  ),
                  _divider(),
                  _SettingsRow(
                    title: 'Take the tour',
                    subtitle: 'A one-minute walk through the app',
                    onTap: () =>
                        ref.read(tourStepProvider.notifier).state = 0,
                  ),
                ]),
              ),
              const SizedBox(height: 20),
              FadeSlideEntrance.staggered(
                index: 7,
                child: _sectionHeader('ACCOUNT'),
              ),
              const SizedBox(height: 6),
              FadeSlideEntrance.staggered(
                index: 8,
                child: _settingsCard([
                  _SettingsRow(
                    title: 'Change password',
                    subtitle: 'Change how you sign in',
                    onTap: _showChangePasswordSheet,
                  ),
                  _divider(),
                  _SettingsRow(
                    title: 'Download my data',
                    subtitle: 'Save a copy of your records',
                    onTap: () => context.push('/settings/backup'),
                  ),
                  _divider(),
                  _SettingsRow(
                    title: 'Privacy policy',
                    subtitle: 'How we handle your data',
                    onTap: () => context.push('/settings/privacy'),
                  ),
                  _divider(),
                  _SettingsRow(
                    title: 'About KasyaBa?',
                    subtitle: 'Version $kAppVersionLabel',
                    onTap: () => context.push('/settings/about'),
                  ),
                ]),
              ),
              const SizedBox(height: 24),
              FadeSlideEntrance.staggered(
                index: 7,
                child: PillButton(
                  label: 'Sign out',
                  variant: PillButtonVariant.secondary,
                  onPressed: () async {
                    await ref.read(authProvider.notifier).logout();
                    if (context.mounted) context.go('/login');
                  },
                ),
              ),
              const SizedBox(height: 14),
              FadeSlideEntrance.staggered(
                index: 8,
                child: Center(
                  child: SpringTouch(
                    onTap: () => context.push('/settings/delete-account'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 16,
                      ),
                      child: Text(
                        'Delete account and data',
                        style: GoogleFonts.dmSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: context.kColors.danger,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// "Cash, Banks, E-wallets · ₱17,750", once both figures have loaded.
  String _moneyText() {
    final accounts = ref.watch(accountsProvider).valueOrNull;
    final balances = ref.watch(accountBalancesProvider).valueOrNull;
    if (accounts == null || balances == null) return 'Cash, banks and e-wallets';
    return describeMoney(
      accounts: [
        for (final a in accounts)
          (type: a.type, balance: balances[a.id] ?? 0.0),
      ],
    );
  }

  /// The type the person gave: the account's own answer, or the one kept on
  /// this phone for older accounts.
  String? _incomeTypeOf(UserProfile profile) =>
      profile.incomeType ?? ref.read(incomeTypeProvider).valueOrNull;

  Future<void> _editIncomeType(UserProfile profile) async {
    final changedTo = await showEditIncomeTypeSheet(
      context,
      current: _incomeTypeOf(profile),
    );
    if (changedTo == null || !mounted) return;
    // The answer changed, so the salary or allowance is asked about again.
    final fresh = await ref.read(userProfileProvider.future);
    if (!mounted) return;
    await showEditPaySheet(context, profile: fresh, incomeType: changedTo);
  }

  Future<void> _editPay(UserProfile profile) => showEditPaySheet(
    context,
    profile: profile,
    incomeType: _incomeTypeOf(profile),
  );

  Widget _sectionHeader(String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Text(
        label,
        style: GoogleFonts.dmSans(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.0,
          color: context.kColors.textSecondary,
        ),
      ),
    );
  }

  Widget _settingsCard(List<Widget> children) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 3),
      decoration: BoxDecoration(
        color: context.kColors.card,
        borderRadius: BorderRadius.circular(KasyabaTokens.radiusCard),
        border: Border.all(color: context.kColors.cardBorder, width: 1),
      ),
      child: Column(children: children),
    );
  }

  Widget _divider() {
    return Container(height: 1, color: context.kColors.divider);
  }
}

class _SettingsRow extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SettingsRow({
    this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SpringTouch(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 15),
        child: Row(
          children: [
            if (icon != null) ...[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: context.kColors.cardBorderStrong),
                ),
                child: Icon(icon, size: 20, color: context.kColors.textPrimary),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.dmSans(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: context.kColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: GoogleFonts.dmSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                      color: context.kColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: context.kColors.textSecondary,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}

/// The picture, name and email at the top of Profile.
class _ProfileCard extends StatelessWidget {
  final String name;
  final String email;
  final String? avatarUrl;
  final VoidCallback onEdit;

  const _ProfileCard({
    required this.name,
    required this.email,
    required this.avatarUrl,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Container(
      padding: const EdgeInsets.all(19),
      decoration: BoxDecoration(
        color: colors.cardHero,
        borderRadius: BorderRadius.circular(KasyabaTokens.radiusCard),
        border: Border.all(color: colors.cardBorderStrong, width: 1),
      ),
      child: Row(
        children: [
          ProfileAvatar(name: name, avatarUrl: avatarUrl, size: 60),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  key: const ValueKey('profile-name-text'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.bricolageGrotesque(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  email,
                  key: const ValueKey('profile-email-text'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.dmSans(
                    fontSize: 14,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _EditPill(
            keyName: 'profile-edit',
            label: 'Edit',
            semantics: 'Edit profile',
            onTap: onEdit,
          ),
        ],
      ),
    );
  }
}

class _EditPill extends StatelessWidget {
  final String keyName;
  final String label;
  final String semantics;
  final VoidCallback onTap;

  const _EditPill({
    required this.keyName,
    required this.label,
    required this.semantics,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Semantics(
      button: true,
      label: semantics,
      child: SpringTouch(
        key: ValueKey(keyName),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: colors.cardBorderStrong),
          ),
          child: Text(
            label,
            style: GoogleFonts.dmSans(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

/// "My setup": what was answered when the person started, each with Edit.
class _MySetup extends ConsumerWidget {
  final AsyncValue<UserProfile> profileAsync;
  final void Function(UserProfile) onEditType;
  final void Function(UserProfile) onEditPay;
  final VoidCallback onEditMoney;
  final String moneyText;

  const _MySetup({
    required this.profileAsync,
    required this.onEditType,
    required this.onEditPay,
    required this.onEditMoney,
    required this.moneyText,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.kColors;
    final profile = profileAsync.valueOrNull;
    final remembered = ref.watch(incomeTypeProvider).valueOrNull;
    final type = profile?.incomeType ?? remembered;
    final noun = payNoun(type);
    final salary = profile == null
        ? null
        : describeSalary(
            salary: profile.salaryAmount,
            dailyRate: profile.dailyRate,
            frequency: profile.paydayFrequency,
            schedule: profile.paydaySchedule,
          );

    Widget row({
      required IconData icon,
      required String label,
      required String value,
      String? extra,
      required String keyName,
      required VoidCallback? onEdit,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.canvas.withValues(alpha: 0.5),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 22, color: colors.textPrimary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: GoogleFonts.dmSans(
                    fontSize: 13,
                    color: colors.textSecondary,
                  ),
                ),
                Text(
                  value,
                  key: ValueKey('$keyName-value'),
                  style: GoogleFonts.dmSans(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                if (extra != null)
                  Text(
                    extra,
                    key: ValueKey('$keyName-extra'),
                    style: GoogleFonts.dmSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: colors.success,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _EditPill(
            keyName: keyName,
            label: 'Edit',
            semantics: 'Edit $label',
            onTap: onEdit ?? () {},
          ),
        ],
      ),
    );

    final Widget body;
    if (profileAsync.hasError && profile == null) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Text(
          'Could not load your setup.',
          style: GoogleFonts.dmSans(fontSize: 14, color: colors.textSecondary),
        ),
      );
    } else if (profile == null) {
      body = const Padding(
        padding: EdgeInsets.symmetric(vertical: 14),
        child: KasyabaLoadingSkeleton(lines: 3),
      );
    } else {
      body = Column(
        children: [
          row(
            icon: Icons.work_outline_rounded,
            label: 'I am',
            value: incomeTypeLabel(type) ?? 'Not set',
            keyName: 'setup-type',
            onEdit: () => onEditType(profile),
          ),
          Container(height: 1, color: colors.divider),
          row(
            icon: Icons.payments_outlined,
            label: noun,
            value: salary ?? 'Not set',
            extra: salary == null
                ? null
                : nextPayText(
                    today: DateTime.now(),
                    frequency: profile.paydayFrequency,
                    schedule: profile.paydaySchedule,
                  ),
            keyName: 'setup-pay',
            onEdit: () => onEditPay(profile),
          ),
          Container(height: 1, color: colors.divider),
          row(
            icon: Icons.account_balance_wallet_outlined,
            label: 'Where my money is',
            value: moneyText,
            keyName: 'setup-money',
            onEdit: onEditMoney,
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'My setup',
            style: GoogleFonts.bricolageGrotesque(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
          child: Text(
            'Everything you answered when you started. Tap Edit to change it.',
            style: GoogleFonts.dmSans(
              fontSize: 14,
              height: 1.4,
              color: colors.textSecondary,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(KasyabaTokens.radiusCard),
            border: Border.all(color: colors.cardBorder),
          ),
          child: body,
        ),
      ],
    );
  }
}
