import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/app_info.dart';
import '../../dashboard/widgets/dashboard_tokens.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../shared/widgets/pill_button.dart';

/// Opens a hosted legal page in the platform browser. The in-app summary stays
/// readable offline; only this external action needs a connection.
Future<void> _openHostedUrl(BuildContext context, String url) async {
  var hasConnection = true;
  try {
    final results = await Connectivity().checkConnectivity();
    hasConnection = results.any((result) => result != ConnectivityResult.none);
  } catch (_) {
    // Connectivity is unavailable (e.g. widget tests) — attempt to open anyway.
  }

  if (!hasConnection) {
    if (context.mounted) {
      KasyabaToast.showError(
        context,
        'You are offline.',
        subtitle:
            'Reconnect to open the full hosted policy. The summary above still works offline.',
      );
    }
    return;
  }

  var opened = false;
  try {
    opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    opened = false;
  }

  if (!opened && context.mounted) {
    KasyabaToast.showError(
      context,
      'Could not open the link.',
      subtitle: 'Check your connection and try again.',
    );
  }
}

const String _policySummary =
    '• Zero AI & No Trackers: KasyaBa? never shares or submits your numbers, salary, or account transactions to third-party AI models (OpenAI, Gemini, etc.) or ad networks.\n\n'
    '• Online-first + on-device math: Your ledger lives on our server. Daily safe-to-spend math, payday countdowns, statutory deductions, KasyaBa?\'s check of money until payday, and simulator math run deterministically on your device for instant feedback. When you are online, our server also checks the next 12 months, and KasyaBa? answers Hindi Kasya if the purchase does not fit them. KasyaBa? sends the item name and price to our server to estimate goal delays and a safer date, and to show the coming months also the amounts, number of installments and date. Planning, health scores, snapshots, forecasts, and the 12-month outlook are computed on our server.\n\n'
    '• Secure sync: Your records are encrypted in transit (HTTPS/TLS) and sync to your private KasyaBa? account so you can access your wallets across devices.\n\n'
    '• Data Privacy Act (RA 10173): We respect your privacy rights. We use no advertising or analytics trackers and never sell your personal information. Spending patterns and forecasts are worked out from your own records, to show them to you.\n\n'
    '• Deleting your account: deletion happens 30 days after you ask. Signing in during those days lets you keep the account, and its email cannot be used for a new account until it is deleted.';

/// ─────────────────────────────────────────────────────────────
///  Privacy policy (Figma Node 42:6959)
/// ─────────────────────────────────────────────────────────────
class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  /// With [confirmReading], used at sign-up, the user confirms having read it
  /// with a button at the end. Returns true when they do.
  static Future<bool> showPrivacyPolicySheet(
    BuildContext context, {
    bool confirmReading = false,
  }) async {
    AppHaptics.selectionClick();
    final read = await showKasyabaSheet<bool>(
      context: context,
      builder: (ctx) => AppSheet(
        color: context.kColors.canvas,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Privacy Policy',
              style: GoogleFonts.bricolageGrotesque(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: context.kColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _policySummary,
              style: GoogleFonts.dmSans(
                fontSize: 14,
                color: context.kColors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'This summary is available offline. The full hosted policy has the complete details.',
              style: GoogleFonts.dmSans(
                fontSize: 12,
                color: context.kColors.textSecondary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 20),
            PillButton(
              label: 'Read full policy',
              icon: Icons.open_in_new_rounded,
              onPressed: () => _openHostedUrl(ctx, kPrivacyPolicyUrl),
            ),
            const SizedBox(height: 10),
            if (confirmReading) ...[
              PillButton(
                label: 'I have read the Privacy Policy',
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
              const SizedBox(height: 10),
            ] else ...[
              PillButton(
                label: 'Terms',
                variant: PillButtonVariant.secondary,
                onPressed: () => _openHostedUrl(ctx, kTermsUrl),
              ),
              const SizedBox(height: 10),
            ],
            PillButton(
              label: 'Close',
              variant: PillButtonVariant.secondary,
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ],
        ),
      ),
    );
    return read ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;

    return _InfoPage(
      title: 'Privacy policy',
      children: [
        FadeSlideEntrance.staggered(
          index: 1,
          child: Container(
            padding: const EdgeInsets.all(19),
            decoration: BoxDecoration(
              color: colors.cardHero,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: colors.cardBorderStrong, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your numbers stay yours',
                  style: GoogleFonts.bricolageGrotesque(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Your ledger lives on our server. Day-to-day money math runs instantly on your device. Your data is never shared with third-party advertisers, trackers, or commercial AI models.',
                  style: GoogleFonts.dmSans(
                    fontSize: 14,
                    color: colors.textPrimary,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),

        FadeSlideEntrance.staggered(
          index: 2,
          child: _sectionTitle(context, 'What we keep'),
        ),
        FadeSlideEntrance.staggered(
          index: 3,
          child: _infoCard(
            context,
            vertical: 13,
            child: Column(
              children: [
                _buildKeyValueRow(
                  context: context,
                  label: 'Your records',
                  value: 'Server-backed with offline cache',
                ),
                const SizedBox(height: 12),
                _buildKeyValueRow(
                  context: context,
                  label: 'Calculations',
                  value: 'Daily math on-device; planning & forecasts on server',
                ),
                const SizedBox(height: 12),
                _buildKeyValueRow(
                  context: context,
                  label: 'AI',
                  value: 'None (100% deterministic)',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),

        FadeSlideEntrance.staggered(
          index: 4,
          child: _sectionTitle(context, 'The policy in short'),
        ),
        FadeSlideEntrance.staggered(
          index: 5,
          child: _infoCard(
            context,
            vertical: 17,
            child: Text(
              _policySummary,
              style: GoogleFonts.dmSans(
                fontSize: 14,
                color: colors.textSecondary,
                height: 1.5,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        PillButton(
          label: 'Read full policy',
          icon: Icons.open_in_new_rounded,
          onPressed: () => _openHostedUrl(context, kPrivacyPolicyUrl),
        ),
      ],
    );
  }
}

/// ─────────────────────────────────────────────────────────────
///  About Kasyaba
/// ─────────────────────────────────────────────────────────────
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  /// With [confirmReading], used at sign-up, the user confirms having read
  /// them with a button at the end. Returns true when they do.
  static Future<bool> showTermsSheet(
    BuildContext context, {
    bool confirmReading = false,
  }) async {
    AppHaptics.selectionClick();
    final read = await showKasyabaSheet<bool>(
      context: context,
      builder: (ctx) => AppSheet(
        color: context.kColors.canvas,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Terms of Service',
              style: GoogleFonts.bricolageGrotesque(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: context.kColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '1. Purpose: KasyaBa? provides deterministic personal financial calculations (safe-to-spend, cash buffer, payday countdown, installment math).\n\n'
              '2. No Financial Advice: KasyaBa? is a financial calculation and budgeting tool, not a registered investment or banking advisor.\n\n'
              '3. Data Ownership: You own 100% of your financial data. You can download your records at any time without penalty. If you delete your account, it is removed after a 30-day waiting period; signing in during that time keeps it.\n\n'
              '4. Online-first architecture: your ledger syncs to your private authenticated account; day-to-day math and KasyaBa?\'s check of money until payday run on-device for instant feedback; its 12-month check, which can change the answer to Hindi Kasya, goal delays, a safer purchase date, planning, health scoring, forecasts, and the 12-month outlook are computed on our server.',
              style: GoogleFonts.dmSans(
                fontSize: 14,
                color: context.kColors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 24),
            if (confirmReading) ...[
              PillButton(
                label: 'I have read the Terms',
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
              const SizedBox(height: 10),
            ],
            PillButton(
              label: 'Close',
              variant: confirmReading
                  ? PillButtonVariant.secondary
                  : PillButtonVariant.primary,
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ],
        ),
      ),
    );
    return read ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;

    return _InfoPage(
      title: 'About KasyaBa?',
      children: [
        FadeSlideEntrance.staggered(
          index: 1,
          child: _infoCard(
            context,
            vertical: 6,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      Image.asset(
                        'assets/images/brand/splash_logo.png',
                        width: 44,
                        height: 44,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'KasyaBa?',
                        style: GoogleFonts.bricolageGrotesque(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                _buildDivider(context),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: _buildKeyValueRow(
                    context: context,
                    label: 'Version',
                    value: kAppVersionLabel,
                  ),
                ),
                _buildDivider(context),
                _buildActionRow(
                  context: context,
                  title: 'Terms of service',
                  actionText: 'Read',
                  onTap: () => showTermsSheet(context),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A settings page with a back button and a title.
class _InfoPage extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _InfoPage({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;

    return Scaffold(
      backgroundColor: colors.canvas,
      body: Container(
        decoration: BoxDecoration(
          color: colors.canvas,
          gradient: colors.backgroundGradient,
        ),
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              20,
              16,
              20,
              DashboardTokens.dockClearance,
            ),
            children: [
              // Header: 50x50 Squircle Back + Title (Figma Node 11:1062)
              FadeSlideEntrance.staggered(
                index: 0,
                child: Row(
                  children: [
                    SpringTouch(
                      onTap: () {
                        AppHaptics.lightImpact();
                        if (context.canPop()) {
                          context.pop();
                        } else {
                          context.go('/settings');
                        }
                      },
                      child: Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          color: colors.card,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: colors.cardBorder,
                            width: 1,
                          ),
                        ),
                        child: Center(
                          child: Icon(
                            Icons.chevron_left_rounded,
                            color: colors.textPrimary,
                            size: 24,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        title,
                        style: GoogleFonts.bricolageGrotesque(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

Widget _sectionTitle(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.only(top: 6, bottom: 8),
  child: Text(
    text,
    style: GoogleFonts.bricolageGrotesque(
      fontSize: 19,
      fontWeight: FontWeight.w700,
      color: context.kColors.textPrimary,
    ),
  ),
);

Widget _infoCard(
  BuildContext context, {
  required double vertical,
  required Widget child,
}) => Container(
  width: double.infinity,
  padding: EdgeInsets.symmetric(horizontal: 19, vertical: vertical),
  decoration: BoxDecoration(
    color: context.kColors.card,
    borderRadius: BorderRadius.circular(28),
    border: Border.all(color: context.kColors.cardBorder, width: 1),
  ),
  child: child,
);

Widget _buildKeyValueRow({
  required BuildContext context,
  required String label,
  required String value,
}) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: GoogleFonts.dmSans(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: context.kColors.textSecondary,
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: GoogleFonts.dmSans(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: context.kColors.textPrimary,
          ),
        ),
      ),
    ],
  );
}

Widget _buildActionRow({
  required BuildContext context,
  required String title,
  required String actionText,
  required VoidCallback onTap,
}) {
  return SpringTouch(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: GoogleFonts.dmSans(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: context.kColors.textPrimary,
            ),
          ),
          Text(
            actionText,
            style: GoogleFonts.dmSans(
              fontSize: 16,
              fontWeight: FontWeight.w400,
              color: context.kColors.textSecondary,
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _buildDivider(BuildContext context) {
  return Container(
    height: 1,
    color: context.kColors.divider,
  );
}
