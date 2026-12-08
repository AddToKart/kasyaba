import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/preference_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/money_coming.dart';
import '../../../core/utils/month_end.dart';
import '../../../shared/widgets/formula_help.dart';
import '../../planning/widgets/forecast_blocks.dart' show LinkRowCard;
import '../widgets/dashboard_tokens.dart';

/// "Money coming in": the next pay, the paydays and extra money after it, and
/// what you may have by the end of the month.
class MoneyComingInScreen extends ConsumerWidget {
  const MoneyComingInScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.kColors;
    final today = DateTime.now();
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final planned = ref.watch(plannedTransactionsProvider).valueOrNull ?? const [];
    final coming = computeMoneyComing(
      today: today,
      profile: profile,
      planned: planned,
      limit: 6,
    );
    final dashboard = ref.watch(dashboardProvider).valueOrNull;
    final monthEnd = dashboard == null
        ? null
        : computeMonthEnd(
            today: today,
            cash: adjustedLiquidBalance(
              dashboardTotalBalance: dashboard.totalBalance,
              accountBalances: ref.watch(accountBalancesProvider).valueOrNull,
              excludedAccountIds: ref.watch(excludedAccountsProvider),
            ),
            profile: profile,
            bills: ref.watch(billsProvider).valueOrNull ?? const [],
            goals: ref.watch(goalsProvider).valueOrNull ?? const [],
            planned: planned,
            excludedAccountIds: ref.watch(excludedAccountsProvider),
          );

    return Scaffold(
      backgroundColor: colors.canvas,
      body: Container(
        decoration: BoxDecoration(gradient: colors.backgroundGradient),
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: Row(
                  children: [
                    IconButton.outlined(
                      tooltip: 'Back',
                      onPressed: () => context.canPop()
                          ? context.pop()
                          : context.go('/dashboard'),
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Money coming in',
                            style: GoogleFonts.bricolageGrotesque(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                          Text(
                            DateFormat('MMMM yyyy').format(today),
                            style: GoogleFonts.dmSans(
                              fontSize: 13,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    20,
                    12,
                    20,
                    DashboardTokens.dockClearance,
                  ),
                  children: [
                    if (coming.nextPay != null) ...[
                      _NextPayCard(coming: coming, today: today),
                      const SizedBox(height: 22),
                    ],
                    if (coming.isEmpty)
                      _Panel(
                        child: Text(
                          'Add your pay and when you get it in Profile to see when '
                          'money is coming in.',
                          key: const ValueKey('coming-in-empty'),
                          style: GoogleFonts.dmSans(
                            fontSize: 14,
                            height: 1.4,
                            color: colors.textSecondary,
                          ),
                        ),
                      )
                    else ...[
                      Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 10),
                        child: Text(
                          'NEXT PAYS',
                          style: GoogleFonts.dmSans(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.0,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                      _Panel(
                        child: Column(
                          children: [
                            for (final item in coming.items)
                              _ItemRow(item: item),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        'Expecting extra money, like a 13th month pay? Add it '
                        'as income with a date ahead, and it shows up here.',
                        style: GoogleFonts.dmSans(
                          fontSize: 13,
                          height: 1.4,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (monthEnd != null) _MonthEndCard(monthEnd: monthEnd),
                    const SizedBox(height: 14),
                    LinkRowCard(
                      title: 'Tips and what is scheduled',
                      subtitle: 'Your spending habits and planned items',
                      onTap: () => context.push('/planning/overview'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  final Widget child;

  const _Panel({required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.cardBorder),
      ),
      child: child,
    );
  }
}

class _NextPayCard extends StatelessWidget {
  final MoneyComing coming;
  final DateTime today;

  const _NextPayCard({required this.coming, required this.today});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final next = coming.nextPay!;
    final days = coming.daysLeft(today);
    final last = coming.lastPay;
    final small = GoogleFonts.dmSans(fontSize: 13, color: colors.textSecondary);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.cardHero,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: colors.cardBorderStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'NEXT PAY',
            style: GoogleFonts.dmSans(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.0,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '+${CurrencyFormatter.format(coming.payAmount)}',
                        key: const ValueKey('next-pay-amount'),
                        style: GoogleFonts.bricolageGrotesque(
                          fontSize: 38,
                          fontWeight: FontWeight.bold,
                          color: colors.success,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Text(
                      '${coming.payTitle} on ${DateFormat('EEE, MMM d').format(next)}',
                      style: GoogleFonts.dmSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: colors.canvas.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    Text(
                      '$days',
                      style: GoogleFonts.bricolageGrotesque(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(days == 1 ? 'day left' : 'days left', style: small),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: coming.progress(today),
              minHeight: 8,
              backgroundColor: colors.secondaryBorder.withValues(alpha: 0.3),
              color: colors.success,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  last == null
                      ? ''
                      : 'Last pay, ${DateFormat('MMM d').format(last)}',
                  style: small,
                ),
              ),
              Text(DateFormat('MMM d').format(next), style: small),
            ],
          ),
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  final IncomingItem item;

  const _ItemRow({required this.item});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final date = item.isExtra
        ? 'By ${DateFormat('MMM d').format(item.date)}'
        : DateFormat('EEE, MMM d').format(item.date);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Icon(
            item.isExtra ? Icons.card_giftcard_rounded : Icons.payments_outlined,
            color: colors.textPrimary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.dmSans(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                Text.rich(
                  TextSpan(
                    style: GoogleFonts.dmSans(
                      fontSize: 13,
                      color: colors.textSecondary,
                    ),
                    children: [
                      if (item.isExtra)
                        TextSpan(
                          text: 'Extra',
                          style: TextStyle(
                            color: colors.warning,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      if (item.isExtra) const TextSpan(text: ' · '),
                      TextSpan(text: date),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '+${CurrencyFormatter.format(item.amount)}',
            style: GoogleFonts.dmSans(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: colors.success,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// "By Dec 31, you will have": money now, plus what is coming, minus what is
/// due. Plain adding and taking away, with every line shown.
class _MonthEndCard extends StatelessWidget {
  final MonthEnd monthEnd;

  const _MonthEndCard({required this.monthEnd});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final m = monthEnd;

    Widget row(String label, double value, {bool take = false, bool bold = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: GoogleFonts.dmSans(
                    fontSize: 14,
                    fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                    color: bold ? colors.textPrimary : colors.textSecondary,
                  ),
                ),
              ),
              Text(
                take ? '−${CurrencyFormatter.format(value)}' : CurrencyFormatter.format(value),
                style: GoogleFonts.dmSans(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: take ? colors.danger : colors.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );

    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  'BY ${DateFormat('MMM d').format(m.lastDay).toUpperCase()}, '
                  'YOU WILL HAVE',
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.0,
                    color: colors.textSecondary,
                  ),
                ),
              ),
              Formulas.byMonthEnd,
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              CurrencyFormatter.format(m.left),
              key: const ValueKey('month-end-amount'),
              style: GoogleFonts.bricolageGrotesque(
                fontSize: 38,
                fontWeight: FontWeight.bold,
                color: m.isShort ? colors.danger : colors.success,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Container(height: 1, color: colors.cardBorder),
          const SizedBox(height: 6),
          row('Your money now', m.moneyNow),
          if (m.payComing > 0)
            row(
              m.paydaysLeft == 1
                  ? 'Pay coming (1 time)'
                  : 'Pay coming (${m.paydaysLeft} times)',
              m.payComing,
            ),
          if (m.extraIncome > 0) row('Extra money coming', m.extraIncome),
          if (m.bills > 0) row('Bills to pay', m.bills, take: true),
          if (m.goalSavings > 0) row('Savings for goals', m.goalSavings, take: true),
          if (m.plannedExpenses > 0)
            row('Planned expenses', m.plannedExpenses, take: true),
          const SizedBox(height: 4),
          if (m.isShort)
            Text(
              'Money may run short before the month ends.',
              style: GoogleFonts.dmSans(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: colors.danger,
              ),
            )
          else ...[
            Container(height: 1, color: colors.cardBorder),
            const SizedBox(height: 8),
            Text(
              m.perDay > 0
                  ? 'That is ${CurrencyFormatter.format(m.perDay)} a day for '
                        'everyday spending, for the ${m.daysLeft} '
                        '${m.daysLeft == 1 ? 'day' : 'days'} left.'
                  : 'Nothing is left for everyday spending.',
              key: const ValueKey('month-end-per-day'),
              style: GoogleFonts.dmSans(
                fontSize: 13,
                height: 1.4,
                color: colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
