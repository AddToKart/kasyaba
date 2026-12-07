import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../shared/widgets/formula_help.dart';
import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/projection_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import 'forecast_blocks.dart';
import 'projection_widgets.dart';

/// Outlook, "This month": the month-end forecast, the money in and out, and
/// what is left after expenses and obligations (Figma node 4:1953).
class ThisMonthOutlook extends StatelessWidget {
  final Projection projection;

  const ThisMonthOutlook({super.key, required this.projection});

  @override
  Widget build(BuildContext context) {
    final money = projection.thisMonth;
    final month = DateFormat('MMMM').format(money.month);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (projection.months.isNotEmpty) ...[
          MonthEndCard(
            rest: projection.months.first,
            shortfallOn: projection.firstShortfallOn,
          ),
          const SizedBox(height: 14),
        ],
        SectionLabel('$month in and out'),
        const SizedBox(height: 14),
        MonthInOutCard(money: money),
        const SizedBox(height: 14),
        const SectionLabel('Money left after expenses and obligations'),
        const SizedBox(height: 14),
        MoneyLeftCard(money: money),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'These cover the whole month: what has happened plus what is still '
            'expected. Pay from earlier paydays is counted even if you did not '
            'record it.',
            style: projectionMuted(context).copyWith(fontSize: 12),
          ),
        ),
      ],
    );
  }
}

/// The month-end forecast, and what gets the balance from today's to it.
class MonthEndCard extends StatelessWidget {
  /// The rest of this month.
  final ProjectionMonth rest;

  /// The first day the outlook finds money running short, in any month.
  final DateTime? shortfallOn;

  const MonthEndCard({super.key, required this.rest, this.shortfallOn});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final lastDay = DateTime(rest.month.year, rest.month.month + 1, 0);
    // The same first day as the 12-month tab and the recovery steps. The
    // lowest point can come later.
    final startsThisMonth =
        shortfallOn != null && !shortfallOn!.isAfter(lastDay);
    final comingIn = rest.income;
    final goingOut = rest.income - rest.leftOver;
    final isQuiet = comingIn.abs() < 0.005 && goingOut.abs() < 0.005;
    String money(double amount) => CurrencyFormatter.format(amount);

    return ForecastCard(
      hero: true,
      padding: const EdgeInsets.all(20),
      children: [
        CardLabel(
          'Balance on ${DateFormat('MMM d').format(lastDay)}',
          help: Formulas.monthEnd,
        ),
        const SizedBox(height: 4),
        HeroAmount(rest.closingBalance),
        const SizedBox(height: 4),
        Text(
          isQuiet
              ? 'Nothing else is expected in or out this month.'
              : '${money(rest.openingBalance)} now, plus ${money(comingIn)} '
                    'still expected in, less ${money(goingOut)} still expected '
                    'out.',
          style: GoogleFonts.dmSans(
            fontSize: 14,
            height: 20 / 14,
            color: colors.textSecondary,
          ),
        ),
        if (rest.lowestBalance < 0) ...[
          const SizedBox(height: 6),
          Text(
            'Money may run short '
            '${startsThisMonth ? 'on ${DateFormat('MMM d').format(shortfallOn!)}' : 'this month'}. '
            'The lowest point is ${money(rest.lowestBalance)} on '
            '${DateFormat('MMM d').format(rest.lowestOn ?? lastDay)}.',
            style: GoogleFonts.dmSans(
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w700,
              color: colors.danger,
            ),
          ),
        ],
      ],
    );
  }
}

/// A heading inside a card, without the outer heading's side padding.
class CardLabel extends StatelessWidget {
  final String text;
  final double fontSize;
  final double letterSpacing;

  /// A "?" shown beside the label, such as [Formulas.monthEnd].
  final Widget? help;

  const CardLabel(
    this.text, {
    super.key,
    this.fontSize = 12,
    this.letterSpacing = 1,
    this.help,
  });

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text.toUpperCase(),
      style: GoogleFonts.dmSans(
        color: context.kColors.icon,
        fontSize: fontSize,
        fontWeight: FontWeight.w700,
        letterSpacing: letterSpacing,
      ),
    );
    if (help == null) return label;
    return Row(children: [Flexible(child: label), help!]);
  }
}

Widget _rule(BuildContext context) =>
    Divider(height: 1, thickness: 1, color: context.kColors.cardBorder);

/// This month's money in, what takes it, and what is left to spend.
class MonthInOutCard extends StatelessWidget {
  final MonthMoney money;

  const MonthInOutCard({super.key, required this.money});

  @override
  Widget build(BuildContext context) {
    return ForecastCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      children: [
        MoneyRow('Money in', money.income, MoneyKind.moneyIn),
        MoneyRow('Everyday spending', money.everyday, MoneyKind.moneyOut),
        if (money.plannedExpenses > 0)
          MoneyRow(
            'Planned expenses',
            money.plannedExpenses,
            MoneyKind.moneyOut,
          ),
        MoneyRow('Bills, loans & goals', money.obligations, MoneyKind.moneyOut),
        _rule(context),
        MoneyRow('Left to spend freely', money.moneyLeft, MoneyKind.result),
      ],
    );
  }
}

/// Income, less expenses, less financial obligations.
class MoneyLeftCard extends StatelessWidget {
  final MonthMoney money;

  const MoneyLeftCard({super.key, required this.money});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final month = DateFormat('MMMM').format(money.month);

    return ForecastCard(
      hero: true,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      children: [
        CardLabel(
          'Disposable (discretionary) income for $month',
          fontSize: 10,
          letterSpacing: 0.25,
        ),
        const SizedBox(height: 5),
        HeroAmount(money.moneyLeft),
        if (money.moneyLeft < 0)
          Text(
            '$month spending and obligations are higher than its income.',
            style: projectionMuted(context).copyWith(color: colors.danger),
          ),
        const SizedBox(height: 5),
        _rule(context),
        MoneyRow('Income', money.income, MoneyKind.moneyIn),
        MoneyRow('Expense', money.expenses, MoneyKind.moneyOut),
        MoneyRow(
          'Financial obligations',
          money.obligations,
          MoneyKind.moneyOut,
        ),
      ],
    );
  }
}

/// This month's recorded spending by category.
class SpendingBreakdownCard extends StatelessWidget {
  final List<CategoryExpenseSummary> categories;

  const SpendingBreakdownCard({super.key, required this.categories});

  static const int _named = 4;

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final sorted = [
      for (final category in categories)
        if (category.total > 0) category,
    ]..sort((a, b) => b.total.compareTo(a.total));
    final total = sorted.fold(0.0, (sum, c) => sum + c.total);
    // A fifth category and beyond are shown together.
    final isGrouped = sorted.length > _named + 1;
    final parts = [
      for (final c in isGrouped ? sorted.take(_named) : sorted)
        (c.categoryName, c.total),
      if (isGrouped)
        (
          'Everything else',
          sorted.skip(_named).fold(0.0, (sum, c) => sum + c.total),
        ),
    ];
    final shades = [
      colors.accentViolet,
      colors.accentTeal,
      colors.warning,
      colors.icon,
      colors.secondaryBorder,
    ];
    String percent(double amount) {
      final share = amount / total * 100;
      return share < 1 ? 'under 1%' : '${share.round()}%';
    }

    final muted = GoogleFonts.dmSans(fontSize: 14, color: colors.textSecondary);

    return ForecastCard(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Where your spending went',
                style: GoogleFonts.dmSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(CurrencyFormatter.format(total), style: muted),
          ],
        ),
        const SizedBox(height: 10),
        if (parts.isEmpty)
          Text(
            'No spending recorded this month yet.',
            style: muted.copyWith(fontSize: 13),
          )
        else ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 8,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < parts.length; i++) ...[
                    if (i > 0) const SizedBox(width: 3),
                    Expanded(
                      flex: (parts[i].$2 / total * 1000).round().clamp(1, 1000),
                      child: ColoredBox(color: shades[i]),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              for (var i = 0; i < parts.length; i++)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: shades[i],
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        '${parts[i].$1} ${percent(parts[i].$2)}',
                        style: muted.copyWith(fontSize: 12),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Spending recorded this month, bill payments included.',
            style: muted.copyWith(fontSize: 12, color: colors.textMuted),
          ),
        ],
      ],
    );
  }
}

/// Outlook, "Next 12 months": where the balance is heading, month by month.
class YearOutlook extends StatefulWidget {
  final Projection projection;

  const YearOutlook({super.key, required this.projection});

  @override
  State<YearOutlook> createState() => _YearOutlookState();
}

class _YearOutlookState extends State<YearOutlook> {
  DateTime? _open;

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final data = widget.projection;
    if (data.months.isEmpty) {
      return const ForecastCard(
        children: [Text('There is nothing to show for the coming months.')],
      );
    }

    final last = data.months.last;
    final shortfall = data.firstShortfallOn;
    String day(DateTime? date) =>
        date == null ? '' : DateFormat('MMM d, yyyy').format(date);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ForecastCard(
          hero: true,
          padding: const EdgeInsets.all(20),
          children: [
            CardLabel(
              'Balance by the end of ${DateFormat('MMMM yyyy').format(last.month)}',
              help: Formulas.outlook,
            ),
            const SizedBox(height: 4),
            HeroAmount(last.closingBalance),
            const SizedBox(height: 4),
            Text(
              shortfall != null
                  ? 'Money may run short on ${day(shortfall)}. The lowest point is ${CurrencyFormatter.format(data.lowestBalance)} on ${day(data.lowestOn)}.'
                  : 'You stay above ₱0. The lowest point is ${CurrencyFormatter.format(data.lowestBalance)} on ${day(data.lowestOn)}.',
              style: projectionMuted(context).copyWith(
                fontSize: 14,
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
          ],
        ),
        const SizedBox(height: 14),
        const SectionLabel('Month by month'),
        const SizedBox(height: 14),
        ForecastCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          children: [
            for (final month in data.months)
              _MonthRow(
                month: month,
                isLast: month == last,
                isOpen: _open == month.month,
                onTap: () {
                  AppHaptics.selectionClick();
                  setState(
                    () => _open = _open == month.month ? null : month.month,
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            estimateNote(data),
            style: projectionMuted(context).copyWith(fontSize: 12),
          ),
        ),
      ],
    );
  }
}

class _MonthRow extends StatelessWidget {
  final ProjectionMonth month;
  final bool isOpen;
  final bool isLast;
  final VoidCallback onTap;

  const _MonthRow({
    required this.month,
    required this.isOpen,
    required this.isLast,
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
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('month-${DateFormat('yyyy-MM').format(month.month)}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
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
                    if (amount > 0)
                      ProjectionLine(label: label, amount: -amount),
                  ProjectionLine(
                    label: 'Ends with',
                    amount: month.closingBalance,
                    strong: true,
                  ),
                ],
                const SizedBox(height: 10),
                if (!isLast) Divider(height: 1, color: colors.divider),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
