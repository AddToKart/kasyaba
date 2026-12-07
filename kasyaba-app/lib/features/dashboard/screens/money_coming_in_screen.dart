import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/preference_providers.dart';
import '../../../core/providers/projection_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/money_coming.dart';
import '../../../shared/widgets/formula_help.dart';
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
    final projection = ref.watch(
      projectionProvider(
        projectionQuery(excludedAccountIds: ref.watch(excludedAccountsProvider)),
      ),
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
                          'Add your pay and payday in Profile to see when '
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
                    projection.maybeWhen(
                      data: (data) => _MonthEndCard(projection: data),
                      orElse: () => const SizedBox.shrink(),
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

/// "By Dec 31, you may have": the month-end balance from the server's
/// projection, with the three amounts behind it.
class _MonthEndCard extends StatelessWidget {
  final Projection projection;

  const _MonthEndCard({required this.projection});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final rest = projection.months.where((m) => m.isRestOfMonth).firstOrNull ??
        projection.months.firstOrNull;
    if (rest == null) return const SizedBox.shrink();
    final lastDay = DateTime(rest.month.year, rest.month.month + 1, 0);
    final goingOut = rest.income - rest.leftOver;

    Widget row(String label, String value, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.dmSans(
                fontSize: 14,
                color: colors.textSecondary,
              ),
            ),
          ),
          Text(
            value,
            style: GoogleFonts.dmSans(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: color ?? colors.textPrimary,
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
                  'BY ${DateFormat('MMM d').format(lastDay).toUpperCase()}, '
                  'YOU MAY HAVE',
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
              CurrencyFormatter.format(rest.closingBalance),
              key: const ValueKey('month-end-amount'),
              style: GoogleFonts.bricolageGrotesque(
                fontSize: 38,
                fontWeight: FontWeight.bold,
                color: rest.closingBalance < 0
                    ? colors.danger
                    : colors.success,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Container(height: 1, color: colors.cardBorder),
          const SizedBox(height: 6),
          row('Your money now', CurrencyFormatter.format(rest.openingBalance)),
          row(
            'Pay coming in',
            '+${CurrencyFormatter.format(rest.income)}',
            color: colors.success,
          ),
          row(
            'Bills, goals and usual spending',
            '−${CurrencyFormatter.format(goingOut)}',
          ),
          if (rest.closingBalance < 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Money may run short before the month ends.',
                style: GoogleFonts.dmSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.danger,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
