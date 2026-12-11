import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/bill_schedule.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/goal_fit.dart';
import '../../../core/utils/savings_check.dart';
import '../../../core/utils/split_math.dart';
import '../../../shared/widgets/formula_examples.dart';

/// Warns when [goal], with the other goals, cannot be paid for in time.
/// Nothing is shown when they fit, or while any figure is still loading: a
/// missing one must not read as ₱0.
class GoalFitNote extends ConsumerWidget {
  const GoalFitNote({super.key, required this.goal, this.takenNow = 0});

  /// The goal on screen, as typed or as saved.
  final SavingsGoal goal;

  /// Typed in as put into the goal now, so no longer in Savings.
  final double takenNow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final split = ref.watch(allocationProvider).valueOrNull;
    final goals = ref.watch(goalsProvider).valueOrNull;
    final bills = ref.watch(billsProvider).valueOrNull;
    final planned = ref.watch(plannedTransactionsProvider).valueOrNull;
    final savings = split?.savings;
    if (split == null ||
        !split.isConfigured ||
        savings == null ||
        goals == null ||
        bills == null ||
        planned == null ||
        !goalNeedsMoney(goal)) {
      return const SizedBox.shrink();
    }

    final payday = split.plan!.payday;
    final nextMonth = addMonthsClamped(split.today, 1);
    final running = [
      for (final bill in bills)
        if (bill.bucketKey == savings.key &&
            bill.status.trim().toLowerCase() != 'cancelled' &&
            bill.dueDate.year == nextMonth.year &&
            bill.dueDate.month == nextMonth.month)
          bill,
    ];
    // A change of split waiting for payday is what the coming pays will follow.
    final share = (split.pending ?? split.plan)!.parts
        .where((p) => p.kind == kSavings)
        .fold<double>(0, (sum, p) => sum + p.amount);
    // This month's pay, if not confirmed yet, is still to come.
    final now = savings.left + (split.isPaid ? 0 : savings.amount) - takenNow;

    final fit = checkGoalFit(
      goals: [
        for (final other in goals)
          if (other.id != goal.id) other,
        goal,
      ],
      today: split.today,
      payday: payday,
      outlookOn: (date) => SavingsOutlook(
        now: now,
        planned: planned
            .where(
              (p) =>
                  p.isExpense &&
                  p.bucketKey == savings.key &&
                  !p.date.isAfter(date),
            )
            .fold(0.0, (sum, p) => sum + p.amount),
        monthly: share - monthlyBillsIn(running, nextMonth),
        paydays: paydaysThrough(split.today, date, payday),
        freed: freedByEndedPlans(split.today, date, payday, [
          for (final bill in running)
            (amount: bill.amount, endsOn: bill.endsOn),
        ]),
      ),
    );

    String money(double value) => CurrencyFormatter.format(value);
    final colors = context.kColors;
    final String title;
    final String body;
    final Widget help;
    final Color tone;
    if (fit.shortfall case final short?) {
      final outlook = short.outlook;
      final single = short.goals.length == 1;
      final more = outlook.morePaydaysFor(short.needed);
      tone = colors.danger;
      title = 'Not enough in time';
      body = [
        'By ${DateFormat('MMM d, yyyy').format(short.date)} '
            '${single ? 'this goal needs' : 'your goals need'} '
            '${money(short.needed)}, but your ${savings.name} will have '
            '${money(outlook.available < 0 ? 0 : outlook.available)}.',
        if (!single)
          'Move a date, lower an amount or pause a goal.'
        else if (more == null)
          'Nothing is going into your ${savings.name}.'
        else
          'At ${money(outlook.monthly)} a pay it takes '
              '${outlook.paydays + more} more pays. Move the date or lower '
              'the amount.',
      ].join(' ');
      help = FormulaExamples.goalFit(
        needed: [for (final g in short.goals) g.remainingAmount],
        outlook: outlook,
      );
    } else if (fit.order case final order?) {
      final names = [for (final g in order.goals) g.name];
      tone = colors.warning;
      title = 'Save in this order';
      body =
          'These fit if you save for ${names.first} first, then '
          '${names.skip(1).join(', then ')}.';
      help = FormulaExamples.goalOrder(order.eachPay, order.monthly);
    } else {
      return const SizedBox.shrink();
    }

    return Container(
      key: const ValueKey('goal-fit-note'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tone.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  title,
                  style: GoogleFonts.dmSans(
                    color: tone,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              help,
            ],
          ),
          const SizedBox(height: 2),
          Text(
            body,
            style: GoogleFonts.dmSans(
              color: colors.textPrimary,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
