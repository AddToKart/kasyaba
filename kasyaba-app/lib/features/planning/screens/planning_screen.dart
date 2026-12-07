import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../shared/widgets/formula_help.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../core/providers/preference_providers.dart';
import '../../../core/providers/projection_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/calendar_day.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/forecast_guidance.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../dashboard/widgets/dashboard_tokens.dart';
import '../../dashboard/widgets/kasyaba_safe_spend_breakdown_sheet.dart';
import '../../kasyaba/screens/kasya_check_screen.dart';
import '../widgets/forecast_blocks.dart';
import '../widgets/step_carousel.dart';
import '../widgets/tips_section.dart';
import 'outlook_screen.dart';

/// ─────────────────────────────────────────────────────────────
///  "KasyaBa?", the Forecast tab (Figma node 4:2041)
/// ─────────────────────────────────────────────────────────────
class PlanningScreen extends ConsumerStatefulWidget {
  const PlanningScreen({super.key});

  @override
  ConsumerState<PlanningScreen> createState() => _PlanningScreenState();
}

class _PlanningScreenState extends ConsumerState<PlanningScreen> {
  @override
  Widget build(BuildContext context) {
    final dashboardAsync = ref.watch(dashboardProvider);
    final userProfileAsync = ref.watch(userProfileProvider);
    final billsAsync = ref.watch(billsProvider);
    final goalsAsync = ref.watch(goalsProvider);
    final accountBalancesAsync = ref.watch(accountBalancesProvider);
    final excludedAccountIds = ref.watch(excludedAccountsProvider);
    final planned =
        ref.watch(plannedTransactionsProvider).valueOrNull ?? const [];
    final isOnline = ref.watch(isOnlineProvider);
    // Also what "See Outlook" opens, so it is ready when tapped.
    final outlook = isOnline
        ? ref
              .watch(
                projectionProvider(
                  projectionQuery(excludedAccountIds: excludedAccountIds),
                ),
              )
              .valueOrNull
        : null;

    final hasInputError =
        billsAsync.hasError || goalsAsync.hasError || userProfileAsync.hasError;
    final missingBills = ref.watch(missingBillAmountsProvider).length;
    SafeToSpendCalculation calculate(double totalBalance) =>
        calculateSafeToSpend(
          cash: totalBalance,
          bills: billsAsync.valueOrNull ?? const [],
          goals: goalsAsync.valueOrNull ?? const [],
          profile: userProfileAsync.valueOrNull,
          planned: planned,
          excludedAccountIds: excludedAccountIds,
        );
    double liquid(double dashboardTotal) => adjustedLiquidBalance(
      dashboardTotalBalance: dashboardTotal,
      accountBalances: accountBalancesAsync.valueOrNull,
      excludedAccountIds: excludedAccountIds,
    );

    final topPadding = math.max(56.0, MediaQuery.paddingOf(context).top + 16.0);

    return Scaffold(
      backgroundColor: context.kColors.canvas,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          color: context.kColors.canvas,
          gradient: context.kColors.backgroundGradient,
        ),
        child: RefreshIndicator(
          color: context.kColors.textPrimary,
          backgroundColor: context.kColors.card,
          onRefresh: () async {
            ref.invalidate(planningProvider);
            ref.invalidate(dashboardProvider);
            ref.invalidate(projectionProvider);
            ref.invalidate(forecastInsightsProvider);
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              topPadding,
              20,
              DashboardTokens.dockClearance,
            ),
            children: [
              _ForecastingHeader(
                onHowWeCalculateTap: () {
                  AppHaptics.selectionClick();
                  showSafeSpendBreakdownSheet(
                    context,
                    calculate(
                      liquid(dashboardAsync.valueOrNull?.totalBalance ?? 0.0),
                    ),
                  );
                },
              ),
              const SizedBox(height: 24),

              if (!isOnline) ...[
                const NeedsInternetNotice(
                  message:
                      'Planning, health score, and forecasts need a connection.',
                ),
                const SizedBox(height: 16),
              ],

              dashboardAsync.when(
                loading: () => const _HeroLoadingState(),
                error: (err, _) => isOnline
                    ? _ErrorCard(
                        message: friendlyErrorMessage(err),
                        onRetry: () => ref.invalidate(dashboardProvider),
                      )
                    : const SizedBox.shrink(),
                data: (dashboard) {
                  final calc = calculate(liquid(dashboard.totalBalance));

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (hasInputError) ...[
                        if (isOnline)
                          KasyabaErrorCard(
                            message:
                                'Could not load your bills, goals, or profile. Safe-to-spend is hidden until all inputs load.',
                            onRetry: () {
                              ref.invalidate(billsProvider);
                              ref.invalidate(goalsProvider);
                              ref.invalidate(userProfileProvider);
                            },
                          ),
                      ] else
                        FadeSlideEntrance.staggered(
                          index: 0,
                          child: _SafeSpendHeroCard(
                            safeSpendCalc: calc,
                            status: safeSpendStatus(calc),
                            missingBills: missingBills,
                            recordsNote: _recordsNote(outlook),
                            onTestPurchaseTap: () {
                              AppHaptics.selectionClick();
                              openKasyaCheck(context);
                            },
                          ),
                        ),
                      const SizedBox(height: 24),

                      const SectionLabel('Your outlook'),
                      const SizedBox(height: 8),
                      LinkRowCard(
                        title: 'See Outlook',
                        subtitle: _outlookNote(outlook),
                        onTap: () {
                          AppHaptics.selectionClick();
                          context.push(outlookRoute);
                        },
                      ),
                      const SizedBox(height: 13),

                      const SectionLabel('Scheduled'),
                      const SizedBox(height: 8),
                      const _ScheduledCard(),
                      const SizedBox(height: 13),

                      const TipsSection(),
                      if (!hasInputError && missingBills == 0) ...[
                        const SizedBox(height: 13),
                        StepCarousel(
                          label: 'Recovery steps',
                          items: [
                            for (final step in buildRecoverySteps(
                              calc,
                              shortfallOn: outlook?.firstShortfallOn,
                            ))
                              (step.title, step.detail),
                          ],
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _outlookNote(Projection? outlook) {
    final rest = outlook?.months.firstOrNull;
    if (rest == null) return 'Month-end forecast and the next 12 months';
    final lastDay = DateTime(rest.month.year, rest.month.month + 1, 0);
    return 'Balance on ${DateFormat('MMM d').format(lastDay)}: '
        '${CurrencyFormatter.format(rest.closingBalance)}';
  }

  /// How much history the app has to go on. Null until that is known.
  static String? _recordsNote(Projection? outlook) {
    if (outlook == null) return null;
    final days = daysPhrase(
      outlook.everydayRecordedDays > 0
          ? outlook.everydayRecordedDays
          : outlook.everydayDays,
    );
    return switch (outlook.everydayBasis) {
      'history' => 'Based on $days of records',
      'recent' => 'Based on $days of records · gets better as you log',
      _ => 'No spending recorded yet · gets better as you log',
    };
  }
}

class _ForecastingHeader extends StatelessWidget {
  final VoidCallback onHowWeCalculateTap;

  const _ForecastingHeader({required this.onHowWeCalculateTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'KasyaBa?',
                style: GoogleFonts.bricolageGrotesque(
                  color: colors.textPrimary,
                  fontSize: 28,
                  height: 32 / 28,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Check a purchase before you spend.',
                style: GoogleFonts.dmSans(
                  color: colors.textSecondary,
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 14),
        Tooltip(
          message: 'How we calculate',
          child: Material(
            color: colors.card,
            shape: CircleBorder(side: BorderSide(color: colors.cardBorder)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onHowWeCalculateTap,
              child: SizedBox(
                width: 50,
                height: 50,
                child: Center(
                  child: SvgPicture.asset(
                    'assets/images/how_we_calculate.svg',
                    width: 22,
                    height: 22,
                    colorFilter: ColorFilter.mode(
                      colors.textPrimary,
                      BlendMode.srcIn,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SafeSpendHeroCard extends StatelessWidget {
  final SafeToSpendCalculation safeSpendCalc;
  final SafeSpendStatus status;
  final String? recordsNote;
  final VoidCallback onTestPurchaseTap;

  /// Bills ticked during setup that still have no amount.
  final int missingBills;

  const _SafeSpendHeroCard({
    required this.safeSpendCalc,
    required this.status,
    required this.recordsNote,
    required this.onTestPurchaseTap,
    this.missingBills = 0,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final paydayDateStr = DateFormat('MMM d').format(safeSpendCalc.nextPayday);

    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: colors.cardHero,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: colors.cardBorderStrong),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'SAFE TO SPEND UNTIL ${paydayDateStr.toUpperCase()}',
                      style: GoogleFonts.dmSans(
                        color: colors.icon,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                  if (missingBills == 0) Formulas.safeToSpend,
                  if (missingBills == 0) ...[
                    const SizedBox(width: 8),
                    _StatusPill(status: status),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              if (missingBills > 0) ...[
                Text(
                  'Add the amounts of your $missingBills ${missingBills == 1 ? 'bill' : 'bills'} to see your safe-to-spend.',
                  style: GoogleFonts.dmSans(
                    color: colors.textPrimary,
                    fontSize: 16,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => context.go('/bills'),
                    child: Text(
                      'Add bill amounts',
                      style: GoogleFonts.dmSans(
                        color: colors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ] else ...[
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    CurrencyFormatter.format(safeSpendCalc.amount),
                    style: GoogleFonts.bricolageGrotesque(
                      color: safeSpendCalc.isShort
                          ? colors.danger
                          : colors.textPrimary,
                      fontSize: 44,
                      height: 52 / 44,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  safeSpendCalc.isShort
                      ? shortMessage(safeSpendCalc)
                      : 'Next payday: $paydayDateStr (in ${daysPhrase(safeSpendCalc.daysUntilPayday)})',
                  style: GoogleFonts.dmSans(
                    color: safeSpendCalc.isShort
                        ? colors.danger
                        : colors.textSecondary,
                    fontSize: 14,
                    height: 18 / 14,
                  ),
                ),
                const SizedBox(height: 14),
                _ReservedBar(calc: safeSpendCalc),
              ],
              if (recordsNote != null) ...[
                const SizedBox(height: 10),
                Text(
                  recordsNote!,
                  style: GoogleFonts.dmSans(color: colors.icon, fontSize: 12),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                height: 54,
                child: SpringTouch(
                  scaleDown: 0.96,
                  onTap: onTestPurchaseTap,
                  child: Container(
                    decoration: BoxDecoration(
                      color: colors.primaryButton,
                      borderRadius: BorderRadius.circular(27),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Test a purchase',
                      style: GoogleFonts.dmSans(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: colors.onPrimaryButton,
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
}

class _StatusPill extends StatelessWidget {
  final SafeSpendStatus status;

  const _StatusPill({required this.status});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final (label, color) = switch (status) {
      SafeSpendStatus.onTrack => ('On track', colors.success),
      SafeSpendStatus.tight => ('Tight', colors.warning),
      SafeSpendStatus.short => ('Short', colors.danger),
    };
    return Container(
      constraints: const BoxConstraints(minHeight: 26),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Dot(color: color, size: 6),
          const SizedBox(width: 6),
          Text(
            label,
            style: GoogleFonts.dmSans(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  final Color color;
  final double size;

  const _Dot({required this.color, this.size = 8});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// How the balance splits into what is safe to spend and what is held back
/// until payday.
class _ReservedBar extends StatelessWidget {
  final SafeToSpendCalculation calc;

  const _ReservedBar({required this.calc});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final total = calc.cash;
    final safe = calc.amount;
    final held = reservedUntilPayday(calc);
    // Goals and planned expenses are held back as well as bills.
    final heldLabel = calc.savings > 0 || calc.plannedExpenses > 0
        ? 'Set aside'
        : 'Bills';
    final peso = NumberFormat.currency(symbol: '₱', decimalDigits: 0);
    final whole = safe + math.min(held, math.max(0.0, total));
    int flex(double part) => (part / whole * 1000).round().clamp(1, 1000);
    final legend = GoogleFonts.dmSans(
      color: colors.textSecondary,
      fontSize: 12,
      fontFeatures: CurrencyFormatter.tabularFigures,
    );

    Widget item(Color color, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Dot(color: color),
        const SizedBox(width: 6),
        Text(text, style: legend),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Container(
            height: 8,
            color: colors.canvas.withValues(alpha: 0.5),
            child: whole <= 0
                ? null
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (safe > 0)
                        Expanded(
                          flex: flex(safe),
                          child: _Segment(colors.textPrimary),
                        ),
                      if (safe > 0 && held > 0) const SizedBox(width: 3),
                      if (held > 0 && total > 0)
                        Expanded(
                          flex: flex(math.min(held, total)),
                          child: _Segment(colors.icon),
                        ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 6),
        // One line, as designed. It shrinks a little on a narrow phone or
        // with large amounts rather than breaking apart.
        LayoutBuilder(
          builder: (context, constraints) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  item(colors.textPrimary, 'Safe  ${peso.format(safe)}'),
                  const SizedBox(width: 10),
                  item(colors.icon, '$heldLabel  ${peso.format(held)}'),
                  const SizedBox(width: 10),
                  Text('of ${peso.format(total)}', style: legend),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Segment extends StatelessWidget {
  final Color color;

  const _Segment(this.color);

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(4),
    ),
  );
}

/// "Planned transactions": what is expected this week, opening to each planned
/// day in the planning window.
class _ScheduledCard extends ConsumerStatefulWidget {
  const _ScheduledCard();

  @override
  ConsumerState<_ScheduledCard> createState() => _ScheduledCardState();
}

class _ScheduledCardState extends ConsumerState<_ScheduledCard> {
  bool _isExpanded = false;

  /// Bills and planned entries due within seven days, including late ones.
  String? _weekNote() {
    final bills = ref.watch(billsProvider).valueOrNull;
    final planned = ref.watch(plannedTransactionsProvider).valueOrNull;
    if (bills == null || planned == null) return null;

    final now = DateTime.now();
    final nextWeek = DateTime(now.year, now.month, now.day + 7);
    final dueBills = bills.where((bill) {
      final status = bill.status.trim().toLowerCase();
      return status != 'paid' &&
          status != 'cancelled' &&
          bill.dueDate.isBefore(nextWeek);
    }).toList();
    final dueEntries = planned
        .where(
          (entry) => entry.status == 'planned' && entry.date.isBefore(nextWeek),
        )
        .toList();

    final count = dueBills.length + dueEntries.length;
    final out =
        dueBills.fold(0.0, (sum, bill) => sum + bill.amount) +
        dueEntries
            .where((entry) => entry.isExpense)
            .fold(0.0, (sum, entry) => sum + entry.amount);
    if (count == 0) return 'Nothing expected this week';
    // Centavos are shown only when there are some, so the line stays short.
    final amount = CurrencyFormatter.format(out);
    return '$count expected this week · '
        '${amount.endsWith('.00') ? amount.substring(0, amount.length - 3) : amount} '
        'planned out';
  }

  @override
  Widget build(BuildContext context) {
    // Loaded with the page, so the list is ready when the row is opened.
    final overview = ref.watch(planningProvider);
    return LinkRowCard(
      title: 'Planned transactions',
      subtitle: _weekNote() ?? 'See what is coming up',
      isExpanded: _isExpanded,
      onTap: () {
        AppHaptics.selectionClick();
        setState(() => _isExpanded = !_isExpanded);
      },
      details: _isExpanded ? _details(overview) : null,
    );
  }

  Widget _details(AsyncValue<PlanningOverview> planning) {
    final colors = context.kColors;
    final muted = GoogleFonts.dmSans(color: colors.textSecondary, fontSize: 12);

    Widget amount(String text, Color color) => Text(
      text,
      style: GoogleFonts.dmSans(
        color: color,
        fontSize: 12,
        fontWeight: FontWeight.bold,
        fontFeatures: CurrencyFormatter.tabularFigures,
      ),
    );

    final rows = planning.when<List<Widget>>(
      loading: () => [Text('Loading…', style: muted)],
      error: (err, _) => ref.watch(isOnlineProvider)
          ? [
              Text(friendlyErrorMessage(err), style: muted),
              TextButton(
                onPressed: () => ref.invalidate(planningProvider),
                child: const Text('Retry'),
              ),
            ]
          : [Text('This list needs a connection.', style: muted)],
      data: (overview) {
        final days = overview.days.where(
          (d) => d.expenses > 0 || d.bills > 0 || d.income > 0,
        );
        return [
          Text('Next ${daysPhrase(overview.daysInWindow)}', style: muted),
          if (days.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Nothing is planned yet.', style: muted),
            ),
          for (final day in days)
            for (final (value, kind) in [
              (day.income, 'income'),
              (day.bills, 'bills'),
              (day.expenses, 'expense'),
            ])
              if (value > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          DateFormat('MMM d, E').format(day.date),
                          style: muted,
                        ),
                      ),
                      switch (kind) {
                        'income' => amount(
                          '+${CurrencyFormatter.format(value)} (income)',
                          colors.success,
                        ),
                        'bills' => amount(
                          '-${CurrencyFormatter.format(value)} (bills)',
                          colors.textPrimary,
                        ),
                        _ => amount(
                          '-${CurrencyFormatter.format(value)}',
                          colors.textPrimary,
                        ),
                      },
                    ],
                  ),
                ),
        ];
      },
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(color: colors.cardBorder, height: 1),
          const SizedBox(height: 10),
          ...rows,
        ],
      ),
    );
  }
}

/// ── Loading & Error States ──────────────────────────────────────────────
class _HeroLoadingState extends StatelessWidget {
  const _HeroLoadingState();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 294,
      decoration: BoxDecoration(
        color: context.kColors.card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: context.kColors.cardBorder),
      ),
      child: Center(
        child: CircularProgressIndicator(color: context.kColors.textPrimary),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorCard({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.kColors.card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: context.kColors.danger.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        children: [
          Text(
            message,
            style: GoogleFonts.dmSans(
              color: context.kColors.danger,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: onRetry,
            icon: Icon(
              Icons.refresh,
              size: 16,
              color: context.kColors.textPrimary,
            ),
            label: Text(
              'Retry',
              style: GoogleFonts.dmSans(
                color: context.kColors.textPrimary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
