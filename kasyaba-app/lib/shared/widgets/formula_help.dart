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
  static const splitShare = FormulaHelp(
    title: 'Your split',
    meaning: 'How much of your monthly pay goes to each part.',
    formula: [
      'Monthly pay × the part\u2019s percent',
      'Rounded down to the centavo',
    ],
    note: 'The parts add up to 100%. Spare centavos go to Savings.',
  );

  static const partLeft = FormulaHelp(
    title: 'Left in a part',
    meaning: 'What a part still has. It carries over from month to month.',
    formula: [
      'Its share of every pay you confirmed',
      '+ other money you put in it',
      '+ money moved in',
      '\u2212 spending from it',
      '\u2212 money moved out',
      '\u2212 goal deposits (Savings only)',
      '\u2212 bills still due before payday',
    ],
  );

  static const leftToSpend = FormulaHelp(
    title: 'Left to spend',
    meaning: 'What you can spend until payday. Savings is never counted.',
    formula: [
      'Left in Recurring bills',
      '+ left in Personal spending',
      '+ left in your other parts',
    ],
    note: 'Bills are taken out first.',
  );

  static const perDay = FormulaHelp(
    title: 'About a day',
    meaning: 'What you can spend a day and still reach payday.',
    formula: [
      'Left to spend \u00f7 days until payday, counting today',
      'Rounded down to the centavo',
    ],
  );

  static const spendingPace = FormulaHelp(
    title: 'At this pace',
    meaning: 'When your money would run out if you keep spending as you have.',
    formula: [
      'A day: spent this pay period \u00f7 days tracked',
      'Days it lasts: left to spend \u00f7 that amount',
    ],
    note: 'Bills are not counted. It shows after 3 days of records.',
  );

  static const payBack = FormulaHelp(
    title: 'Pay back to Savings',
    meaning: 'What you took from Savings because a part ran short.',
    formula: ['Add up what was taken from Savings and not yet paid back'],
    note: 'It is only paid back when you say yes.',
  );

  static const goalPerPayday = FormulaHelp(
    title: 'Save each pay',
    meaning: 'How much goes to your goal each pay to reach it on time.',
    formula: [
      '(Goal amount \u2212 saved so far)',
      '\u00f7 pays left until the target date',
      'Rounded up to the centavo',
    ],
    note: 'Goal money comes from Savings, never from the money for bills.',
  );

  static const goalRemaining = FormulaHelp(
    title: 'Remaining',
    meaning: 'How much is still needed to reach this goal.',
    formula: ['Goal amount \u2212 saved so far'],
  );

  static const paysLeft = FormulaHelp(
    title: 'Pays left',
    meaning: 'How many paydays come before the target date.',
    formula: ['Count your paydays from today until the target date'],
    note: 'The day you get paid counts.',
  );

  static const totalSaved = FormulaHelp(
    title: 'Total saved',
    meaning: 'How much you have put into all your goals so far.',
    formula: ['Saved in goal 1', '+ saved in goal 2', '+ \u2026 every goal'],
  );

  static const kasyaVerdict = FormulaHelp(
    title: 'Kasya, Medyo kasya, Hindi kasya',
    meaning: 'Whether the money you pay from covers a purchase.',
    formula: [
      'Cost \u00f7 your Personal spending or Savings on that day',
      'Up to 50% \u2192 Kasya',
      'Up to 100% \u2192 Medyo kasya',
      'More than 100% \u2192 Hindi kasya',
    ],
    note:
        'For a later date, that part\u2019s share of each payday before it is '
        'added, less monthly payments still running. A monthly installment '
        'is also compared with what goes to it each month.',
  );

  static const leftAfterBuying = FormulaHelp(
    title: 'Left after buying',
    meaning: 'What is left once you pay the first amount.',
    formula: ['What you pay from, on that day \u2212 what you pay'],
    note: 'If this is below zero, it shows as "Short by".',
  );

  static const installmentMonthly = FormulaHelp(
    title: 'Each month',
    meaning: 'What you pay every month for an installment.',
    formula: [
      '(Price + total interest) \u00f7 number of months',
      'Rounded up to the centavo',
    ],
  );

  static const totalInterest = FormulaHelp(
    title: 'Total interest',
    meaning: 'The extra you pay for spreading it over months.',
    formula: ['Price \u00d7 interest per month \u00d7 number of months'],
  );

  static const incomeThisMonth = FormulaHelp(
    title: 'Income',
    meaning: 'All the money that came in this month.',
    formula: ['Add up every income entry this month'],
    note: 'Money moved between parts is not income.',
  );

  static const spentThisMonthTotal = FormulaHelp(
    title: 'Spent',
    meaning: 'All the money you spent this month.',
    formula: ['Add up every expense this month'],
    note: 'Money moved to goals or between parts is not spending.',
  );

  static const netThisMonth = FormulaHelp(
    title: 'Net',
    meaning: 'How much more came in than went out this month.',
    formula: ['Income \u2212 spent'],
  );

  /// Every formula, for the "How we calculate" page.
  static const List<FormulaHelp> all = [
    splitShare,
    partLeft,
    leftToSpend,
    perDay,
    spendingPace,
    payBack,
    incomeThisMonth,
    spentThisMonthTotal,
    netThisMonth,
    totalSaved,
    goalRemaining,
    goalPerPayday,
    paysLeft,
    kasyaVerdict,
    leftAfterBuying,
    installmentMonthly,
    totalInterest,
  ];
}
