import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../core/database/cache_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/providers/preference_providers.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/offline_status.dart';
import '../widgets/dashboard_skeleton.dart';
import '../widgets/dashboard_tokens.dart';
import '../widgets/dashboard_header.dart';
import '../widgets/safe_to_spend_card.dart';
import '../widgets/quick_stats_row.dart';
import '../widgets/kasyaba_affordability_card.dart';
import '../../kasyaba/screens/kasya_check_screen.dart';
import '../widgets/kasyaba_safe_spend_breakdown_sheet.dart';
import '../widgets/recent_activity_card.dart';
import '../widgets/welcome_dialog.dart';
import '../widgets/safe_spend_dialog.dart';
import '../../transactions/widgets/planned_due_card.dart';
import '../../settings/widgets/money_setup_card.dart';
import '../../tour/tour.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../widgets/spending_this_month_card.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  bool _isBalanceVisible = true;

  void _showBufferHealthSheet(
    BuildContext context,
    DashboardData data,
    int? runwayDays,
    double liquidBalance,
  ) {
    final now = DateTime.now();
    final dayOfMonth = now.day.clamp(1, 31);
    final expenses = data.expenses.toDouble();
    final dailyBurn = expenses > 0 ? (expenses / dayOfMonth) : 0.0;
    final healthScore = data.healthScore;
    final colors = context.kColors;

    Color healthColor(String grade) => switch (grade.toLowerCase()) {
      'excellent' => colors.success,
      'good' => colors.success,
      'fair' => colors.icon,
      'poor' => colors.danger,
      'needs attention' => colors.danger,
      'not enough data' => colors.textSecondary,
      _ => colors.success,
    };

    Widget buildHealthInfoRow({
      required String label,
      required String value,
      required IconData icon,
    }) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: colors.canvas.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.cardBorder),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: colors.success),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: GoogleFonts.dmSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: colors.textSecondary,
                ),
              ),
            ),
            Text(
              value,
              style: GoogleFonts.dmSans(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: colors.textPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
    }

    showKasyabaSheet(
      context: context,
      builder: (sheetContext) => AppSheet(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Cash Buffer & Health',
              style: GoogleFonts.bricolageGrotesque(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Deterministic calculation of your liquid runway and spending capacity.',
              style: GoogleFonts.dmSans(
                fontSize: 13,
                height: 1.35,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.cardBorder),
              ),
              child: Row(
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      color: healthColor(healthScore).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: healthColor(healthScore).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Icon(
                      Icons.shield_outlined,
                      color: healthColor(healthScore),
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          runwayDays == null
                              ? 'Unknown Days Buffer'
                              : '${runwayDays >= 90 ? "90+" : runwayDays} Days Buffer',
                          style: GoogleFonts.bricolageGrotesque(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Status: $healthScore',
                          style: GoogleFonts.dmSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: healthColor(healthScore),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            buildHealthInfoRow(
              label: 'Total Liquid Balance',
              value: CurrencyFormatter.format(liquidBalance),
              icon: Icons.account_balance_wallet_outlined,
            ),
            const SizedBox(height: 10),
            buildHealthInfoRow(
              label: 'Average Daily Spend',
              value: dailyBurn > 0
                  ? '${CurrencyFormatter.format(dailyBurn)} a day'
                  : 'No spending history yet',
              icon: Icons.local_fire_department_outlined,
            ),
            const SizedBox(height: 10),
            buildHealthInfoRow(
              label: 'Estimated Survival Buffer',
              value: runwayDays == null
                  ? 'Unknown without spending history'
                  : '$runwayDays days without new income',
              icon: Icons.timer_outlined,
            ),
            const SizedBox(height: 16),

            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.canvas.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.cardBorder),
              ),
              child: Text(
                'Your cash buffer estimates how long your current liquid accounts can cover typical daily living costs. A buffer over 30 days is healthy, while over 90 days provides strong financial resilience.',
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  color: colors.textSecondary,
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: 18),

            FilledButton.icon(
              onPressed: () {
                Navigator.of(sheetContext).pop();
                context.push('/alerts');
              },
              icon: const Icon(Icons.notifications_outlined, size: 18),
              label: const Text('View Financial Alerts'),
              style: FilledButton.styleFrom(
                backgroundColor: colors.primaryButton,
                foregroundColor: colors.onPrimaryButton,
                textStyle: GoogleFonts.dmSans(fontWeight: FontWeight.bold),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                minimumSize: const Size.fromHeight(48),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// Days of runway from the safe-to-spend pool (balance minus unpaid bills
  /// and scheduled goal contributions) divided by the current daily burn.
  /// Returns null when there is no spending history to derive a burn rate.
  static int? _calculateRunway(
    SafeToSpendCalculation calc,
    double expenses,
  ) {
    final now = DateTime.now();
    final dayOfMonth = now.day.clamp(1, 31);
    final dailyBurn = expenses > 0 ? (expenses / dayOfMonth) : 0.0;
    if (dailyBurn <= 0) return null;
    final available = calc.total;
    if (available <= 0) return 0;
    final days = (available / dailyBurn).floor();
    return days.clamp(0, 999);
  }

  Future<void> _openBreakdown(
    SafeToSpendCalculation calc,
    double safetyBuffer,
  ) async {
    final action = await showSafeSpendDialog(context, calc);
    if (!mounted) return;
    switch (action) {
      case SafeSpendAction.safetyBuffer:
        await showSafetyBufferSheet(context, ref, safetyBuffer);
      case SafeSpendAction.fullFormula:
        showSafeSpendBreakdownSheet(context, calc);
      case null:
        break;
    }
  }

  /// For someone who no longer pays the bills picked during setup.
  Future<void> _forgetSetupBills() async {
    final userId = ref.read(authProvider).userId;
    if (userId == null) return;
    await ref.read(onboardingProvider.notifier).forgetBills(userId);
    ref.invalidate(onboardingBillsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final authState = ref.watch(authProvider);
    // Show the welcome once, right after onboarding.
    if (ref.watch(justOnboardedProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || !ref.read(justOnboardedProvider)) return;
        ref.read(justOnboardedProvider.notifier).state = false;
        showWelcomeDialog(context, name: authState.displayName ?? '');
      });
    }
    final dashboardAsync = ref.watch(dashboardProvider);
    final transactionsAsync = ref.watch(transactionsProvider);
    final goalsAsync = ref.watch(goalsProvider);
    final billsAsync = ref.watch(billsProvider);
    final budgetStatusAsync = ref.watch(budgetStatusProvider);
    final userProfileAsync = ref.watch(userProfileProvider);
    final pendingSyncCount = ref.watch(pendingSyncCountProvider);
    final accountBalancesAsync = ref.watch(accountBalancesProvider);
    final excludedAccountIds = ref.watch(excludedAccountsProvider);

    final displayName = authState.displayName ?? 'User';
    final transactions = transactionsAsync.valueOrNull ?? const [];
    final dashboardData = dashboardAsync.valueOrNull;
    final isBrandNewUser =
        transactions.isEmpty &&
        (dashboardData == null ||
            (dashboardData.income == 0 && dashboardData.expenses == 0));

    final totalBalance = (dashboardData?.totalBalance ?? 0.0).toDouble();
    final adjustedBalance = adjustedLiquidBalance(
      dashboardTotalBalance: totalBalance,
      accountBalances: accountBalancesAsync.valueOrNull,
      excludedAccountIds: excludedAccountIds,
    );
    final safeSpendCalc = calculateSafeToSpend(
      cash: adjustedBalance,
      bills: billsAsync.valueOrNull ?? const [],
      goals: goalsAsync.valueOrNull ?? const [],
      profile: userProfileAsync.valueOrNull,
      planned:
          ref.watch(plannedTransactionsProvider).valueOrNull ?? const [],
      excludedAccountIds: excludedAccountIds,
    );

    final missingBillAmounts = ref.watch(missingBillAmountsProvider);

    final runwayDays = _calculateRunway(
      safeSpendCalc,
      (dashboardData?.expenses ?? 0.0).toDouble(),
    );

    // The same rule the other cards follow, so all of them wait together: the
    // first load, and a reload such as after signing in. A refresh keeps what
    // is already shown.
    final isHomeLoading = dashboardAsync.maybeWhen(
      loading: () => true,
      orElse: () => false,
    );

    return Scaffold(
      backgroundColor: colors.canvas,
      body: Stack(
        children: [
          // Background Gradient (radial Kashmir Blue glow at top-right)
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: colors.canvas,
                gradient: colors.backgroundGradient,
              ),
            ),
          ),

          // Main Refreshable Content
          SafeArea(
            bottom: false,
            child: RefreshIndicator(
              color: colors.textPrimary,
              backgroundColor: colors.card,
              onRefresh: () async {
                await Future.wait([
                  ref.refresh(dashboardProvider.future),
                  ref.refresh(transactionsProvider.future),
                  ref.refresh(goalsProvider.future),
                  ref.refresh(billsProvider.future),
                  ref.refresh(budgetStatusProvider.future),
                  ref.refresh(userProfileProvider.future),
                ]);
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  DashboardTokens.dockClearance,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Header Bar (Avatar, Greeting, Bell Squircle) ──
                    DashboardHeader(
                      displayName: displayName,
                      onNotificationsTap: () => context.push('/alerts'),
                    ),
                    const SizedBox(height: 10),
                    const OfflineStatusBadge(
                      snapshotKey: CacheService.snapshotKeyDashboard,
                    ),
                    const SizedBox(height: 4),

                    // ── Offline / Pending Sync Status Banner ──
                    if ((dashboardData?.isFromCache ?? false) ||
                        pendingSyncCount > 0) ...[
                      _OfflineSyncBanner(
                        isFromCache: dashboardData?.isFromCache ?? false,
                        pendingCount: pendingSyncCount,
                      ),
                      const SizedBox(height: 14),
                    ],

                    // ── Hero Balance Card: "Safe to spend today" ──
                    FadeSlideEntrance.staggered(
                      index: 0,
                      child: LoadingSwap(
                        isLoading: isHomeLoading,
                        skeleton: const HeroCardSkeleton(),
                        child: () => dashboardAsync.when(
                          loading: () => const HeroCardSkeleton(),
                          error: (e, _) => _DashboardErrorCard(
                            message: friendlyErrorMessage(e),
                            onRetry: () => ref.invalidate(dashboardProvider),
                          ),
                          data: (data) => TourAnchor(
                            id: TourTargets.hero,
                            child: SafeToSpendCard(
                              calc: safeSpendCalc,
                              payPerPayout:
                                  userProfileAsync.valueOrNull?.salaryAmount,
                              missingBillAmounts: missingBillAmounts.length,
                              onAddBillAmounts: () => context.go('/bills'),
                              onForgetBills: _forgetSetupBills,
                              isVisible: _isBalanceVisible,
                              onToggleVisibility: () => setState(
                                () => _isBalanceVisible = !_isBalanceVisible,
                              ),
                              onExpense: () => context.push(
                                '/transactions/add',
                                extra: 'expense',
                              ),
                              onIncome: () => context.push(
                                '/transactions/add',
                                extra: 'income',
                              ),
                              onTapBreakdown: () => _openBreakdown(
                                safeSpendCalc,
                                userProfileAsync
                                        .valueOrNull
                                        ?.minimumBalanceThreshold ??
                                    0,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    const PlannedDueCard(),

                    // ── Deficit Alert (Existing Users Low on Cash) ──
                    if (!isBrandNewUser &&
                        missingBillAmounts.isEmpty &&
                        safeSpendCalc.isShort) ...[
                      FadeSlideEntrance.staggered(
                        index: 1,
                        child: _DeficitAlertCard(
                          deficitAmount: safeSpendCalc.shortBy,
                          nextPayday: safeSpendCalc.nextPayday,
                          onAddIncome: () =>
                              context.push('/transactions/add', extra: 'income'),
                          onAdjustGoals: () => context.go('/goals'),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // ── "KasyaBa?" Purchase Affordability CTA ──
                    FadeSlideEntrance.staggered(
                      index: 3,
                      child: LoadingSwap(
                        isLoading: isHomeLoading,
                        skeleton: const KasyaBaCardSkeleton(),
                        child: () => KasyaBaAffordabilityCard(
                          onTap: () => openKasyaCheck(context),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // ── 3 Metric Quick Cards (Saved, Budget used, Buffer) ──
                    FadeSlideEntrance.staggered(
                      index: 2,
                      child: dashboardAsync.when(
                        loading: () => const QuickStatsSkeleton(),
                        error: (e, _) => KasyabaErrorCard(
                          message: friendlyErrorMessage(e),
                          onRetry: () => ref.invalidate(dashboardProvider),
                        ),
                        data: (data) => QuickStatsRow(
                          savings: (data.savings as num).toDouble(),
                          budgetPercent:
                              (budgetStatusAsync.valueOrNull?.overallPercent ??
                              (data.budgetUsedPercent as num).toDouble()),
                          safetyBuffer:
                              userProfileAsync
                                  .valueOrNull
                                  ?.minimumBalanceThreshold ??
                              0,
                          onSavedTap: () => context.go('/goals'),
                          onBudgetTap: () => context.go('/budgets'),
                          onBufferTap: () => _showBufferHealthSheet(
                            context,
                            data,
                            runwayDays,
                            adjustedBalance,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // ── "Spending this month" Card ──
                    FadeSlideEntrance.staggered(
                      index: 5,
                      child: dashboardAsync.when(
                        loading: () => const SpendingCardSkeleton(),
                        error: (e, _) => KasyabaErrorCard(
                          message: friendlyErrorMessage(e),
                          onRetry: () => ref.invalidate(dashboardProvider),
                        ),
                        data: (data) => SpendingThisMonthCard(
                          data: data,
                          onTap: () => context.go('/transactions'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // ── Recent activity ──
                    FadeSlideEntrance.staggered(
                      index: 5,
                      child: transactionsAsync.when(
                        loading: () => const ActivityCardSkeleton(),
                        error: (e, _) => KasyabaErrorCard(
                          message: friendlyErrorMessage(e),
                          onRetry: () => ref.invalidate(transactionsProvider),
                        ),
                        data: (items) => RecentActivityCard(
                          transactions: items,
                          accountNames: {
                            for (final account
                                in ref.watch(accountsProvider).valueOrNull ??
                                    const <Account>[])
                              account.id: account.name,
                          },
                          onSeeAll: () => context.go('/transactions'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Offline Sync Banner ──────────────────────────────────────────

class _OfflineSyncBanner extends StatelessWidget {
  final bool isFromCache;
  final int pendingCount;

  const _OfflineSyncBanner({
    required this.isFromCache,
    required this.pendingCount,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final hasPending = pendingCount > 0;
    final message = hasPending
        ? '$pendingCount transaction${pendingCount > 1 ? 's' : ''} saved offline • Will sync when connected'
        : 'Offline mode • Showing cached balances';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: hasPending ? colors.danger : colors.cardBorder,
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Icon(
            hasPending ? Icons.sync_rounded : Icons.cloud_off_rounded,
            size: 16,
            color: hasPending ? colors.danger : colors.textSecondary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.dmSans(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: hasPending ? colors.danger : colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Deficit Alert Card (Existing Users Low on Cash) ──────────────

class _DeficitAlertCard extends StatelessWidget {
  final double deficitAmount;
  final DateTime nextPayday;
  final VoidCallback onAddIncome;
  final VoidCallback onAdjustGoals;

  const _DeficitAlertCard({
    required this.deficitAmount,
    required this.nextPayday,
    required this.onAddIncome,
    required this.onAdjustGoals,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final formattedPayday = DateFormat('MMM d').format(nextPayday);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: colors.danger.withValues(alpha: 0.35),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.danger.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: colors.danger.withValues(alpha: 0.35),
                    width: 1.0,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.warning_amber_rounded,
                  size: 20,
                  color: colors.danger,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'BEFORE PAYDAY',
                      style: GoogleFonts.dmSans(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.9,
                        color: colors.danger,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Your bills are bigger than your cash before payday.',
                      style: GoogleFonts.bricolageGrotesque(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Your bills and savings are ${CurrencyFormatter.format(deficitAmount)} more than your cash before payday on $formattedPayday. Add income you have received, or pause a goal so it is not set aside.',
            style: GoogleFonts.dmSans(
              fontSize: 13,
              color: colors.textSecondary,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    AppHaptics.mediumImpact();
                    onAddIncome();
                  },
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    height: 48,
                    decoration: BoxDecoration(
                      color: colors.primaryButton,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.add_rounded,
                          size: 18,
                          color: colors.onPrimaryButton,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Add Income',
                          style: GoogleFonts.dmSans(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: colors.onPrimaryButton,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    AppHaptics.selectionClick();
                    onAdjustGoals();
                  },
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    height: 48,
                    decoration: BoxDecoration(
                      color: colors.cardBorder,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: colors.cardBorderStrong,
                        width: 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.tune_rounded,
                          size: 17,
                          color: colors.textPrimary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Pause a goal',
                          style: GoogleFonts.dmSans(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Skeletons & Errors ──────────────────────────────────────────

class _DashboardErrorCard extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _DashboardErrorCard({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.danger.withValues(alpha: 0.35)),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.danger.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: colors.danger.withValues(alpha: 0.35),
                    width: 1,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.error_outline_rounded,
                  color: colors.danger,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  message,
                  style: GoogleFonts.dmSans(
                    color: colors.danger,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: GestureDetector(
              onTap: () {
                AppHaptics.selectionClick();
                onRetry();
              },
              behavior: HitTestBehavior.opaque,
              child: Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                decoration: BoxDecoration(
                  color: colors.danger.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(21),
                  border: Border.all(
                    color: colors.danger.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.refresh_rounded, size: 16, color: colors.danger),
                    const SizedBox(width: 6),
                    Text(
                      'Retry',
                      style: GoogleFonts.dmSans(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: colors.danger,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
