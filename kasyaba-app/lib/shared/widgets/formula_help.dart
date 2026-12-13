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

  final double size;

  const FormulaHelp({
    super.key,
    required this.title,
    required this.meaning,
    required this.formula,
    this.note,
    this.example = const [],
    this.size = 18,
  });

  /// This formula with [lines] worked out under it.
  FormulaHelp withExample(List<String> lines) => FormulaHelp(
    title: title,
    meaning: meaning,
    formula: formula,
    note: note,
    example: lines,
    size: size,
  );

  Future<void> _open(BuildContext context) {
    return showKasyabaSheet<void>(
      context: context,
      builder: (sheetContext) {
        final colors = sheetContext.kColors;
        TextStyle muted(double size) => GoogleFonts.dmSans(
          fontSize: size,
          height: 1.4,
          color: colors.textSecondary,
        );
        // One box: the user's numbers, or the formula when there are none.
        final lines = example.isEmpty ? formula : example;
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
              const SizedBox(height: 4),
              Text(meaning, style: muted(14)),
              const SizedBox(height: 14),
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
                    for (final line in lines)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text(
                          line,
                          style: GoogleFonts.dmSans(
                            fontSize: 16,
                            fontWeight: line.startsWith('=')
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (note != null) ...[
                const SizedBox(height: 10),
                Text(note!, style: muted(13)),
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
  static const splitShare = FormulaHelp(
    title: 'Your split',
    meaning: 'Each part\u2019s share of your pay.',
    formula: ['Pay \u00d7 percent'],
  );

  static const splitOtherPay = FormulaHelp(
    title: 'Your pay, split',
    meaning:
        'When your pay is not the planned amount, bills come first and the '
        'rest is shared.',
    formula: [
      'Bills = what your planned pay gives them (never more than the pay)',
      'Rest = pay − bills',
      'Each other part = rest × its percent ÷ the other percents added up',
    ],
    note: 'Spare centavos go to Savings.',
  );

  static const partLeft = FormulaHelp(
    title: 'Left in a part',
    meaning: 'What is still in it.',
    formula: ['Money in \u2212 money out \u2212 bills to pay'],
  );

  static const leftToSpend = FormulaHelp(
    title: 'Personal spending',
    meaning: 'What you can spend until payday.',
    formula: ['Personal spending money \u2212 what you spent'],
  );

  static const perDay = FormulaHelp(
    title: 'About a day',
    meaning: 'What you can spend each day.',
    formula: ['Personal spending \u00f7 days until payday'],
  );

  static const spendingPace = FormulaHelp(
    title: 'At this pace',
    meaning: 'When your money would run out.',
    formula: ['Personal spending \u00f7 what you spend a day'],
  );

  static const payBack = FormulaHelp(
    title: 'Pay back to Savings',
    meaning: 'What you took from Savings.',
    formula: ['Add up what is not paid back yet'],
  );

  static const goalPerPayday = FormulaHelp(
    title: 'Save each pay',
    meaning: 'What to save every pay to make it on time.',
    formula: ['Still needed \u00f7 pays left'],
  );

  static const goalFit = FormulaHelp(
    title: 'Do your goals fit?',
    meaning: 'Whether Savings can pay for them in time.',
    formula: [
      'Needed: what the goals due by a date still need',
      'Savings then: Savings now + each pay \u00d7 pays until then',
    ],
    note: 'Payment plans and planned purchases from Savings come off first.',
  );

  static const goalOrder = FormulaHelp(
    title: 'Save in this order',
    meaning: 'All goals at once is more than a pay gives Savings.',
    formula: ['Save each pay of every goal, added up'],
  );

  static const goalRemaining = FormulaHelp(
    title: 'Still needed',
    meaning: 'What you still have to save.',
    formula: ['Goal price \u2212 saved so far'],
  );

  static const paysLeft = FormulaHelp(
    title: 'Pays left',
    meaning: 'Paydays before your goal date.',
    formula: ['Count them from today'],
  );

  static const totalSaved = FormulaHelp(
    title: 'Total saved',
    meaning: 'What you have saved in all goals.',
    formula: ['Add up every goal'],
  );

  static const kasyaVerdict = FormulaHelp(
    title: 'Kasya or not?',
    meaning: 'How much of your money it takes.',
    formula: ['Cost \u00f7 your money \u00d7 100'],
    note:
        'Kasya: up to 50%. Medyo kasya: up to 100%. Hindi kasya: over 100%.',
  );

  static const leftAfterBuying = FormulaHelp(
    title: 'Left after buying',
    meaning: 'What stays after you pay.',
    formula: ['Your money \u2212 what you pay'],
  );

  static const installmentMonthly = FormulaHelp(
    title: 'Each month',
    meaning: 'What an installment costs a month.',
    formula: ['Price \u00f7 months'],
  );

  static const incomeThisMonth = FormulaHelp(
    title: 'Income',
    meaning: 'Money that came in this month.',
    formula: ['Add up all income'],
  );

  static const spentThisMonthTotal = FormulaHelp(
    title: 'Spent',
    meaning: 'Money you spent this month.',
    formula: ['Add up all expenses'],
  );

  static const netThisMonth = FormulaHelp(
    title: 'Net',
    meaning: 'What is left of this month\u2019s income.',
    formula: ['Income \u2212 spent'],
  );

  static const partShort = FormulaHelp(
    title: 'Short by',
    meaning: 'What a part is missing.',
    formula: ['Bills to pay \u2212 money in the part'],
  );

  static const billsTotal = FormulaHelp(
    title: 'Bills a month',
    meaning: 'What your bills take from your pay.',
    formula: ['Add up your bills', 'Bills \u00f7 pay \u00d7 100'],
  );

  static const goalProgress = FormulaHelp(
    title: 'Progress',
    meaning: 'How far along your goal is.',
    formula: ['Saved \u00f7 goal price \u00d7 100'],
  );

  static const categoryShare = FormulaHelp(
    title: 'Share of spending',
    meaning: 'How much of what you spent went to one thing.',
    formula: ['Spent on it \u00f7 everything spent \u00d7 100'],
  );

  static const afterSpending = FormulaHelp(
    title: 'After this expense',
    meaning: 'What the part will have left.',
    formula: ['Left now \u2212 this expense'],
  );

  static const moneyThisMonth = FormulaHelp(
    title: 'Your money this month',
    meaning: 'What is still in each part of your pay.',
    formula: [
      'Left: money still in the part',
      'Total: its share of this month\u2019s pay',
    ],
  );

  /// Every formula, for the "How we calculate" page.
  static const List<FormulaHelp> all = [
    splitShare,
    splitOtherPay,
    moneyThisMonth,
    partLeft,
    partShort,
    billsTotal,
    afterSpending,
    categoryShare,
    leftToSpend,
    perDay,
    spendingPace,
    payBack,
    incomeThisMonth,
    spentThisMonthTotal,
    netThisMonth,
    totalSaved,
    goalProgress,
    goalRemaining,
    goalPerPayday,
    paysLeft,
    goalFit,
    kasyaVerdict,
    leftAfterBuying,
    installmentMonthly,
  ];
}
