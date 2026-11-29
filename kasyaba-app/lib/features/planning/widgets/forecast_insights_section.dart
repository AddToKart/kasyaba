import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/preference_providers.dart';
import '../../../core/providers/projection_provider.dart';
import '../../../core/utils/currency_formatter.dart';

/// Month-end forecast, spending patterns and recovery steps, all worked out
/// by Kasyaba's own rules.
class ForecastInsightsSection extends ConsumerWidget {
  const ForecastInsightsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.kColors;
    final insights = ref.watch(forecastInsightsProvider);
    final data = insights.valueOrNull;
    // The 12-month outlook on this page also reaches the end of this month. Its
    // figure is used here, so the page never shows two different balances.
    final outlook = ref.watch(isOnlineProvider)
        ? ref.watch(
            projectionProvider(
              projectionQuery(
                excludedAccountIds: ref.watch(excludedAccountsProvider),
              ),
            ),
          )
        : null;
    final restOfMonth = outlook?.valueOrNull?.months.firstOrNull;
    // Nothing is shown while it loads, so the number never changes in view.
    final isWaiting =
        outlook != null && outlook.isLoading && !outlook.hasValue;
    // Without the outlook, the server's month-end estimate is used. The
    // dashboard carries it too, so it shows even if the insights cannot load.
    final predicted =
        restOfMonth?.closingBalance ??
        data?.predictedMonthEnd ??
        ref.watch(dashboardProvider).valueOrNull?.predictedMonthEnd.toDouble();
    if (predicted == null) return const SizedBox.shrink();

    final muted = GoogleFonts.dmSans(
      fontSize: 13,
      height: 1.45,
      color: colors.textSecondary,
    );
    TextStyle strong(double size, [Color? color]) => GoogleFonts.dmSans(
      fontSize: size,
      fontWeight: FontWeight.w700,
      color: color ?? colors.textPrimary,
    );
    final label = muted.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.8,
    );

    Widget panel(List<Widget> children) => Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );

    Widget line(String name, double amount) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(child: Text(name, style: muted)),
          Text(CurrencyFormatter.format(amount), style: strong(13.5)),
        ],
      ),
    );

    final recovery = data?.recovery;

    final today = DateTime.now();
    final monthEnd =
        restOfMonth?.month ?? DateTime(today.year, today.month);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isWaiting) panel([
          Text('MONTH-END FORECAST', style: label),
          const SizedBox(height: 8),
          FittedBox(
            alignment: Alignment.centerLeft,
            fit: BoxFit.scaleDown,
            child: Text(
              CurrencyFormatter.format(predicted),
              style: GoogleFonts.bricolageGrotesque(
                fontSize: 30,
                fontWeight: FontWeight.w700,
                color: predicted < 0 ? colors.danger : colors.textPrimary,
              ),
            ),
          ),
          Text(
            'Estimated balance on ${DateFormat('MMM d').format(DateTime(monthEnd.year, monthEnd.month + 1, 0))}',
            style: muted,
          ),
          if (restOfMonth != null) ...[
            line('Balance now', restOfMonth.openingBalance),
            line('Income still expected', restOfMonth.income),
            line(
              'Spending and payments still expected',
              restOfMonth.income - restOfMonth.leftOver,
            ),
            const SizedBox(height: 10),
            Text(
              'The same figure as "Rest of ${DateFormat('MMMM').format(restOfMonth.month)}" in your 12-month outlook. It counts paydays, bills, loan payments, planned entries, goal savings and estimated everyday spending.',
              style: muted.copyWith(fontSize: 12),
            ),
          ] else if (data != null) ...[
            line('Expected income this month', data.projectedIncome),
            line('Expected spending this month', data.projectedExpenses),
            const SizedBox(height: 10),
            Text(
              '${switch (data.confidence) {
                'high' => 'High',
                'medium' => 'Medium',
                _ => 'Low',
              }} confidence, based on how much history you have. It uses your past spending, pay, bills and planned entries.',
              style: muted.copyWith(fontSize: 12),
            ),
          ] else if (insights.isLoading)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Loading the details…', style: muted),
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Spending patterns are unavailable right now.',
                style: muted,
              ),
            ),
        ]),
        if (data != null)
          panel([
            Text('YOUR SPENDING PATTERNS', style: label),
            if (data.insights.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Record a few weeks of spending, bills and income to see patterns here.',
                  style: muted,
                ),
              ),
            for (final insight in data.insights)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      switch (insight.tone) {
                        'good' => Icons.check_circle_outline_rounded,
                        'watch' => Icons.error_outline_rounded,
                        _ => Icons.insights_rounded,
                      },
                      size: 20,
                      color: switch (insight.tone) {
                        'good' => colors.success,
                        'watch' => colors.warning,
                        _ => colors.textSecondary,
                      },
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(insight.title, style: strong(14)),
                          Text(insight.detail, style: muted),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ]),
        if (recovery != null)
          panel([
            Text('RECOVERY STEPS · ${data!.healthGrade}', style: label),
            const SizedBox(height: 8),
            Text(recovery.summary, style: muted),
            for (var i = 0; i < recovery.steps.length; i++)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${i + 1}. ${recovery.steps[i].$1}', style: strong(14)),
                    Text(recovery.steps[i].$2, style: muted),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            Text(
              'These amounts cover the rest of this month and keep your safety buffer, so they can differ from today\'s safe-to-spend. This is not financial advice.',
              style: muted.copyWith(fontSize: 12),
            ),
          ]),
      ],
    );
  }
}
