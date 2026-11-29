import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/preference_providers.dart';
import '../../../core/providers/projection_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import 'projection_widgets.dart';

/// This month's money left after expenses and obligations, then the projected
/// balance over the next 12 months.
class ProjectionSection extends ConsumerWidget {
  const ProjectionSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Offline, the page already says that forecasts need a connection.
    if (!ref.watch(isOnlineProvider)) return const SizedBox.shrink();

    final query = projectionQuery(
      excludedAccountIds: ref.watch(excludedAccountsProvider),
    );
    final projection = ref.watch(projectionProvider(query));

    return projection.when(
      loading: () => const Padding(
        padding: EdgeInsets.only(bottom: 16),
        child: KasyabaLoadingSkeleton(lines: 4),
      ),
      error: (error, _) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: error is ProjectionUnavailable
            ? const ProjectionPanel(
                children: [Text('The 12-month outlook is not available yet.')],
              )
            : KasyabaErrorCard(
                message: friendlyErrorMessage(
                  error,
                  fallback: 'Could not load your 12-month outlook.',
                ),
                onRetry: () => ref.invalidate(projectionProvider(query)),
              ),
      ),
      data: (data) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MoneyLeftCard(money: data.thisMonth),
          const SizedBox(height: 16),
          TwelveMonthCard(projection: data),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

/// Income this month, less expenses, less financial obligations.
class MoneyLeftCard extends StatelessWidget {
  final MonthMoney money;

  const MoneyLeftCard({super.key, required this.money});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final month = DateFormat('MMMM').format(money.month);
    final isShort = money.moneyLeft < 0;

    return ProjectionPanel(
      children: [
        Text(
          'MONEY LEFT AFTER EXPENSES AND OBLIGATIONS',
          style: projectionLabel(context),
        ),
        const SizedBox(height: 8),
        FittedBox(
          alignment: Alignment.centerLeft,
          fit: BoxFit.scaleDown,
          child: Text(
            CurrencyFormatter.format(money.moneyLeft),
            style: GoogleFonts.bricolageGrotesque(
              fontSize: 30,
              fontWeight: FontWeight.w700,
              color: isShort ? colors.danger : colors.textPrimary,
            ),
          ),
        ),
        Text(
          isShort
              ? '$month spending and obligations are higher than its income.'
              : 'Your disposable (discretionary) income for $month.',
          style: projectionMuted(context),
        ),
        const SizedBox(height: 6),
        ProjectionLine(label: 'Income', amount: money.income),
        ProjectionLine(
          label: 'Expenses',
          amount: -money.expenses,
          strong: true,
        ),
        ProjectionLine(
          label: 'Everyday spending',
          amount: -money.everyday,
          indented: true,
        ),
        if (money.plannedExpenses > 0)
          ProjectionLine(
            label: 'Planned expenses',
            amount: -money.plannedExpenses,
            indented: true,
          ),
        ProjectionLine(
          label: 'Financial obligations',
          amount: -money.obligations,
          strong: true,
        ),
        ProjectionLine(label: 'Bills', amount: -money.bills, indented: true),
        ProjectionLine(
          label: 'Loans and installments',
          amount: -money.loans,
          indented: true,
        ),
        ProjectionLine(
          label: 'Goal savings',
          amount: -money.goalSavings,
          indented: true,
        ),
        const SizedBox(height: 10),
        Text(
          'For the whole month: what has happened plus what is still expected. Pay from earlier paydays is counted even if you did not record it.',
          style: projectionMuted(context).copyWith(fontSize: 12),
        ),
      ],
    );
  }
}

/// Where the balance is heading, month by month.
class TwelveMonthCard extends StatefulWidget {
  final Projection projection;

  const TwelveMonthCard({super.key, required this.projection});

  @override
  State<TwelveMonthCard> createState() => _TwelveMonthCardState();
}

class _TwelveMonthCardState extends State<TwelveMonthCard> {
  static const int _shortList = 4;

  bool _showAll = false;
  DateTime? _open;

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final data = widget.projection;
    if (data.months.isEmpty) return const SizedBox.shrink();

    final last = data.months.last;
    final shortfall = data.firstShortfallOn;
    final shown = _showAll
        ? data.months
        : data.months.take(_shortList).toList();
    String day(DateTime? date) =>
        date == null ? '' : DateFormat('MMM d, yyyy').format(date);

    return ProjectionPanel(
      children: [
        Text('NEXT 12 MONTHS', style: projectionLabel(context)),
        const SizedBox(height: 8),
        Text(
          'Balance by the end of ${DateFormat('MMMM yyyy').format(last.month)}',
          style: projectionMuted(context),
        ),
        FittedBox(
          alignment: Alignment.centerLeft,
          fit: BoxFit.scaleDown,
          child: Text(
            CurrencyFormatter.format(last.closingBalance),
            style: GoogleFonts.bricolageGrotesque(
              fontSize: 30,
              fontWeight: FontWeight.w700,
              color: last.closingBalance < 0
                  ? colors.danger
                  : colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          shortfall != null
              ? 'Money may run short on ${day(shortfall)}. The lowest point is ${CurrencyFormatter.format(data.lowestBalance)} on ${day(data.lowestOn)}.'
              : 'You stay above ₱0. The lowest point is ${CurrencyFormatter.format(data.lowestBalance)} on ${day(data.lowestOn)}.',
          style: projectionMuted(context).copyWith(
            color: shortfall != null ? colors.danger : colors.success,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          data.nextPayday != null
              ? 'Next payday: ${day(data.nextPayday)} · ${CurrencyFormatter.format(data.nextPaydayAmount)}'
              : data.hasPay
              ? 'No payday found in this period.'
              : 'Set up your pay in Profile so paydays are included.',
          style: projectionMuted(context),
        ),
        const SizedBox(height: 8),
        for (final month in shown)
          _MonthRow(
            month: month,
            isOpen: _open == month.month,
            onTap: () {
              AppHaptics.selectionClick();
              setState(() => _open = _open == month.month ? null : month.month);
            },
          ),
        if (data.months.length > _shortList)
          TextButton(
            onPressed: () => setState(() => _showAll = !_showAll),
            child: Text(
              _showAll ? 'Show fewer months' : 'Show all 12 months',
              style: GoogleFonts.dmSans(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
        const SizedBox(height: 4),
        Text(
          estimateNote(data),
          style: projectionMuted(context).copyWith(fontSize: 12),
        ),
      ],
    );
  }
}

class _MonthRow extends StatelessWidget {
  final ProjectionMonth month;
  final bool isOpen;
  final VoidCallback onTap;

  const _MonthRow({
    required this.month,
    required this.isOpen,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final name = month.isRestOfMonth
        ? 'Rest of ${DateFormat('MMMM').format(month.month)}'
        : DateFormat('MMMM yyyy').format(month.month);
    final runsShort = month.lowestBalance < 0;
    final paydays = [
      for (final day in month.paydays) DateFormat('MMM d').format(day),
    ].join(', ');

    return Semantics(
      button: true,
      expanded: isOpen,
      child: InkWell(
        key: ValueKey('month-${DateFormat('yyyy-MM').format(month.month)}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: projectionStrong(context, 14)),
                        Text(
                          runsShort
                              ? 'Runs short: ${CurrencyFormatter.format(month.lowestBalance)} on ${DateFormat('MMM d').format(month.lowestOn ?? month.month)}'
                              : '${month.leftOver >= 0 ? '+' : ''}${CurrencyFormatter.format(month.leftOver)} this month',
                          style: projectionMuted(context).copyWith(
                            fontSize: 12,
                            color: runsShort ? colors.danger : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    CurrencyFormatter.format(month.closingBalance),
                    style: projectionStrong(
                      context,
                      14,
                      month.closingBalance < 0 ? colors.danger : null,
                    ),
                  ),
                  Icon(
                    isOpen
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: colors.textSecondary,
                  ),
                ],
              ),
              if (isOpen) ...[
                const SizedBox(height: 4),
                ProjectionLine(
                  label: 'Starts with',
                  amount: month.openingBalance,
                ),
                ProjectionLine(label: 'Income', amount: month.income),
                if (paydays.isNotEmpty)
                  Text(
                    'Paydays: $paydays',
                    style: projectionMuted(context).copyWith(fontSize: 12),
                  ),
                for (final (label, amount) in [
                  ('Everyday spending', month.everydaySpending),
                  ('Bills', month.bills),
                  ('Loans and installments', month.loans),
                  ('Goal savings', month.goalSavings),
                  ('Planned expenses', month.plannedExpenses),
                  ('This installment', month.installment),
                  ('This purchase', month.purchase),
                ])
                  if (amount > 0) ProjectionLine(label: label, amount: -amount),
                ProjectionLine(
                  label: 'Ends with',
                  amount: month.closingBalance,
                  strong: true,
                ),
              ],
              Divider(height: 1, color: colors.divider),
            ],
          ),
        ),
      ),
    );
  }
}
