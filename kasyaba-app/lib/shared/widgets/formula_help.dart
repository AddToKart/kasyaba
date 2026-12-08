import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../app/theme/kasyaba_color_scheme.dart';
import 'app_sheet.dart';

/// A small "?" that opens the formula behind a number. Put it next to the
/// title of anything the app calculates.
class FormulaHelp extends StatelessWidget {
  /// Shown as the sheet title, e.g. "Money after bills".
  final String title;

  /// One plain sentence about what the number means.
  final String meaning;

  /// The formula, one line each, e.g. "Cash", "− bills due before payday".
  final List<String> formula;

  /// An optional note under the formula.
  final String? note;

  /// The same formula worked out with real numbers, one line each. A line that
  /// starts with "=" is the answer. Empty when there are no numbers to show.
  final List<String> example;

  /// The small heading above [example].
  final String exampleLabel;

  final double size;

  const FormulaHelp({
    super.key,
    required this.title,
    required this.meaning,
    required this.formula,
    this.note,
    this.example = const [],
    this.exampleLabel = 'With your numbers',
    this.size = 18,
  });

  /// This formula with [lines] worked out under it.
  FormulaHelp withExample(
    List<String> lines, {
    String label = 'With your numbers',
    String? extraNote,
  }) => FormulaHelp(
    title: title,
    meaning: meaning,
    formula: formula,
    note: extraNote == null
        ? note
        : (note == null ? extraNote : '$note $extraNote'),
    example: lines,
    exampleLabel: label,
    size: size,
  );

  Future<void> _open(BuildContext context) {
    return showKasyabaSheet<void>(
      context: context,
      builder: (sheetContext) {
        final colors = sheetContext.kColors;
        return AppSheet(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: GoogleFonts.bricolageGrotesque(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                meaning,
                style: GoogleFonts.dmSans(
                  fontSize: 14,
                  height: 1.4,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'How we calculate',
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final line in formula)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text(
                          line,
                          style: GoogleFonts.dmSans(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (example.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  exampleLabel.toUpperCase(),
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  key: const ValueKey('formula-example'),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colors.cardHero,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: colors.cardBorderStrong),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final line in example)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Text(
                            line,
                            style: GoogleFonts.dmSans(
                              fontSize: 15,
                              fontWeight: line.startsWith('=')
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (note != null) ...[
                const SizedBox(height: 12),
                Text(
                  note!,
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
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Semantics(
      button: true,
      label: 'How we calculate $title',
      child: InkResponse(
        onTap: () => _open(context),
        radius: 22,
        child: SizedBox(
          width: 36,
          height: 36,
          child: Center(
            child: Icon(
              Icons.help_outline_rounded,
              size: size,
              color: colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// The formulas the app uses, kept in one place so every page words them the
/// same way.
abstract final class Formulas {
  static const safeToSpend = FormulaHelp(
    title: 'Money after bills',
    meaning: 'The money you have left until your next pay after your bills '
        'and savings goals are taken out.',
    formula: [
      'Cash in your wallets',
      '− bills due before your next pay',
      '− savings for your goals this pay',
      '− planned expenses before your next pay',
    ],
  );

  static const dailyLimit = FormulaHelp(
    title: 'Daily budget',
    meaning: 'Your money after bills shared evenly over the days until your '
        'next pay.',
    formula: ['Money after bills ÷ days until your next pay'],
    note: 'The day you get paid counts as the last day.',
  );

  static const budgetLeft = FormulaHelp(
    title: 'Budget left',
    meaning: 'What is left of the budget you set for this month.',
    formula: ['Budget − spent so far this month'],
  );

  static const goalPerPayday = FormulaHelp(
    title: 'Save each pay',
    meaning: 'How much goes to your goal each pay to reach it on time.',
    formula: [
      '(Goal amount − saved so far)',
      '÷ pays left until the target date',
      'Rounded up to the centavo',
    ],
    note: 'A goal you pause or skip is not counted in your money after bills.',
  );

  static const kasyaVerdict = FormulaHelp(
    title: 'Kasya, Medyo kasya, Hindi kasya',
    meaning: 'Whether a purchase fits in your money after bills.',
    formula: [
      'Cost ÷ money after bills',
      'Up to 50% → Kasya',
      'Up to 100% → Medyo kasya',
      'More than 100% → Hindi kasya',
    ],
  );

  static const byMonthEnd = FormulaHelp(
    title: 'By the end of the month',
    meaning: 'The money you will have left on the last day of this month, '
        'before everyday spending.',
    formula: [
      'Your money now',
      '+ pay still coming this month',
      '+ extra money you planned',
      '− bills still to pay',
      '− savings for your goals',
      '− planned expenses',
    ],
    note: 'Divide it by the days left to see a daily amount for everyday '
        'spending.',
  );

  static const totalBalance = FormulaHelp(
    title: 'Total Balance',
    meaning: 'All the money you have right now in the wallets that count.',
    formula: [
      'Cash on hand',
      '+ bank accounts',
      '+ e-wallets',
    ],
    note: 'A wallet you hide or leave out is not counted.',
  );

  static const spentThisMonth = FormulaHelp(
    title: 'Spending Habits',
    meaning: 'Everything you spent so far this month.',
    formula: [
      'Add up all your expenses from the 1st of this month until today',
    ],
    note: 'Money moved between your own wallets is not spending.',
  );

  static const futureEarnings = FormulaHelp(
    title: 'Future Earnings',
    meaning: 'The next money you expect to receive.',
    formula: [
      'Your pay each time (from your Profile)',
      '+ extra income you added with a date ahead',
    ],
    note: 'The dates come from your payday schedule.',
  );

  static const goalRemaining = FormulaHelp(
    title: 'Remaining',
    meaning: 'How much is still needed to reach this goal.',
    formula: ['Goal amount − saved so far'],
  );

  static const paysLeft = FormulaHelp(
    title: 'Pays left',
    meaning: 'How many paydays come before the target date.',
    formula: ['Count your paydays from today until the target date'],
    note: 'The day you get paid counts.',
  );

  static const incomeThisMonth = FormulaHelp(
    title: 'Income',
    meaning: 'All the money that came in this month.',
    formula: ['Add up every income entry this month'],
    note: 'Money moved between your own wallets is not income.',
  );

  static const spentThisMonthTotal = FormulaHelp(
    title: 'Spent',
    meaning: 'All the money you spent this month.',
    formula: ['Add up every expense this month'],
    note: 'Money moved between your own wallets is not spending.',
  );

  static const netThisMonth = FormulaHelp(
    title: 'Net',
    meaning: 'How much more came in than went out this month.',
    formula: ['Income − spent'],
  );

  static const leftAfterBuying = FormulaHelp(
    title: 'Left after buying',
    meaning: 'What is left of your money after bills once you pay the first '
        'amount.',
    formula: ['Money after bills − what you pay now'],
    note: 'If this is below zero, it shows as "Short by".',
  );

  static const installmentMonthly = FormulaHelp(
    title: 'Each month',
    meaning: 'What you pay every month for an installment.',
    formula: [
      '(Price + total interest) ÷ number of months',
      'Rounded up to the centavo',
    ],
  );

  static const totalInterest = FormulaHelp(
    title: 'Total interest',
    meaning: 'The extra you pay for spreading it over months.',
    formula: ['Price × interest per month × number of months'],
  );

  static const freeMoneyEachMonth = FormulaHelp(
    title: 'Free money each month',
    meaning: 'What is left in your lowest-paid month after the fixed costs.',
    formula: [
      'Pay in your lowest-paid month',
      '− bills each month',
      '− savings for your goals',
    ],
  );

  static const estimatedAfterBills = FormulaHelp(
    title: 'Estimated money after bills',
    meaning: 'A guess of your money after bills from that later pay.',
    formula: [
      'Expected pay',
      '− bills after it',
      '− planned expenses',
      '− savings for your goals',
    ],
  );

  static const totalSaved = FormulaHelp(
    title: 'Total saved',
    meaning: 'How much you have put into all your goals so far.',
    formula: [
      'Saved in goal 1',
      '+ saved in goal 2',
      '+ … every goal',
    ],
  );

  static const leftToday = FormulaHelp(
    title: 'Left today',
    meaning: 'What you can still spend today and stay on your daily budget.',
    formula: ['Daily budget − spent today'],
    note: 'If you spent more than the daily budget, it shows how much over.',
  );

  static const monthEndPerDay = FormulaHelp(
    title: 'A day until the month ends',
    meaning: 'The money you will have by the end of the month, shared over '
        'the days left.',
    formula: [
      'Money you will have by the end of the month',
      '÷ days left in the month',
      'Rounded down to the centavo',
    ],
  );

  static const budgetSpent = FormulaHelp(
    title: 'Spent and budget',
    meaning: 'What you spent against what you set for this month.',
    formula: [
      'Spent = all expenses this month in your budgets',
      'Budget = the amounts you set',
      'Percent used = spent ÷ budget × 100',
    ],
    note: 'It never shows 100% until the budget is really used up.',
  );

  static const categoryShare = FormulaHelp(
    title: 'Share of spending',
    meaning: 'How much of your spending went to one category.',
    formula: ['Spent in the category ÷ total spent × 100'],
    note: 'Each share is rounded, so the shares may add up to 99% or 101%.',
  );

  static const plannedOutThisWeek = FormulaHelp(
    title: 'Planned out this week',
    meaning: 'Bills and planned expenses due in the next 7 days.',
    formula: ['Add up the bills and planned expenses due this week'],
  );

  /// Every formula, for the "How we calculate" page.
  static const List<FormulaHelp> all = [
    safeToSpend,
    dailyLimit,
    leftToday,
    totalBalance,
    spentThisMonth,
    spentThisMonthTotal,
    incomeThisMonth,
    netThisMonth,
    categoryShare,
    futureEarnings,
    byMonthEnd,
    monthEndPerDay,
    totalSaved,
    goalRemaining,
    goalPerPayday,
    paysLeft,
    budgetLeft,
    budgetSpent,
    plannedOutThisWeek,
    kasyaVerdict,
    leftAfterBuying,
    installmentMonthly,
    totalInterest,
    freeMoneyEachMonth,
    estimatedAfterBills,
  ];
}
