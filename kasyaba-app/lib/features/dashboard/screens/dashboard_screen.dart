import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../setup/widgets/setup_widgets.dart';
import '../../tour/tour.dart';
import '../../transactions/widgets/planned_due_card.dart';
import '../widgets/dashboard_header.dart';
import '../widgets/dashboard_skeleton.dart';
import '../widgets/dashboard_tokens.dart';
import '../widgets/split_cards.dart';
import '../widgets/welcome_dialog.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  bool _showAmounts = true;

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final authState = ref.watch(authProvider);
    // Show the welcome once, right after setup.
    if (ref.watch(justOnboardedProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || !ref.read(justOnboardedProvider)) return;
        ref.read(justOnboardedProvider.notifier).state = false;
        showWelcomeDialog(context, name: authState.displayName ?? '');
      });
    }
    final split = ref.watch(allocationProvider);
    final waiting = ref.watch(pendingSyncCountProvider);

    return Scaffold(
      backgroundColor: colors.canvas,
      body: KasyabaBackground(
        child: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            color: colors.textPrimary,
            backgroundColor: colors.card,
            onRefresh: () async {
              ref.invalidate(plannedTransactionsProvider);
              ref.invalidate(allocationProvider);
              await ref.read(allocationProvider.future);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                20,
                16,
                20,
                DashboardTokens.dockClearance,
              ),
              children: [
                DashboardHeader(
                  displayName: authState.displayName ?? 'User',
                  onNotificationsTap: () => context.push('/alerts'),
                ),
                const SizedBox(height: 14),
                if (waiting > 0) ...[
                  SetupCard(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      '$waiting ${waiting == 1 ? 'entry' : 'entries'} saved '
                      'offline. They will sync when you are connected.',
                      style: setupMuted(context, 13),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                ...split.when(
                  // Keeps what is shown while it reloads.
                  skipLoadingOnReload: true,
                  loading: () => const [HeroCardSkeleton()],
                  error: (e, _) => [
                    KasyabaErrorCard(
                      message: friendlyErrorMessage(e),
                      onRetry: () => ref.invalidate(allocationProvider),
                    ),
                  ],
                  data: (summary) =>
                      summary.isConfigured ? _cards(summary) : [_setupPrompt()],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _cards(SplitSummary summary) {
    void explain() => showSplitExplanation(context, summary);
    return [
      if (!summary.isPaid) ...[
        PaydayCard(summary: summary),
        const SizedBox(height: 14),
      ],
      TourAnchor(
        id: TourTargets.hero,
        child: LeftToSpendCard(
          summary: summary,
          isVisible: _showAmounts,
          onToggleVisibility: () =>
              setState(() => _showAmounts = !_showAmounts),
          onExplain: explain,
        ),
      ),
      const SizedBox(height: 14),
      // Before the pay is in, the payday card asks about this itself.
      if (summary.isPaid && summary.owedToSavings > 0) ...[
        SavingsUsedCard(summary: summary),
        const SizedBox(height: 14),
      ],
      // Only once the pay is in: before that every part is simply waiting.
      if (summary.isPaid)
        for (final part in summary.parts)
          if (part.left < 0) ...[
            ShortPartCard(summary: summary, part: part),
            const SizedBox(height: 14),
          ],
      const PlannedDueCard(),
      MoneyThisMonthCard(summary: summary, isVisible: _showAmounts),
      const SizedBox(height: 18),
      Text('Spending habits', style: setupStrong(context, 16)),
      const SizedBox(height: 8),
      SpendingHabitsCard(
        summary: summary,
        onSeeAll: () => context.go('/transactions'),
      ),
      const SizedBox(height: 18),
      Text('Your split', style: setupStrong(context, 16)),
      const SizedBox(height: 8),
      SplitBreakdownCard(summary: summary, onExplain: explain),
    ];
  }

  /// For an account made before the split.
  Widget _setupPrompt() => SetupCard(
    key: const ValueKey('setup-prompt'),
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Know where your money goes before you spend it',
          style: setupDisplay(context, 22),
        ),
        const SizedBox(height: 8),
        Text(
          'Tell us your monthly pay and bills, then split what is left into '
          'Recurring bills, Savings and Personal spending.',
          style: setupMuted(context, 14),
        ),
        const SizedBox(height: 16),
        PillButton(
          label: 'Set up my split',
          onPressed: () => context.push('/setup'),
        ),
      ],
    ),
  );
}
