import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../app/theme/kasyaba_color_scheme.dart';
import 'app_sheet.dart';

/// A small "?" that opens the formula behind a number. Put it next to the
/// title of anything the app calculates.
class FormulaHelp extends StatelessWidget {
  /// Shown as the sheet title, e.g. "Safe to spend".
  final String title;

  /// One plain sentence about what the number means.
  final String meaning;

  /// The formula, one line each, e.g. "Cash", "− bills due before payday".
  final List<String> formula;

  /// An optional note under the formula.
  final String? note;

  final double size;

  const FormulaHelp({
    super.key,
    required this.title,
    required this.meaning,
    required this.formula,
    this.note,
    this.size = 18,
  });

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
                'HOW WE WORK IT OUT',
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
      label: 'How $title is worked out',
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
    title: 'Safe to spend',
    meaning: 'The money you can spend until your next payday without missing '
        'a bill or a savings goal.',
    formula: [
      'Cash in your wallets',
      '− bills due before payday',
      '− savings for your goals this payday',
      '− planned expenses before payday',
    ],
  );

  static const dailyLimit = FormulaHelp(
    title: 'Daily budget',
    meaning: 'The most you can spend each day and still reach payday.',
    formula: ['Safe to spend ÷ days until payday'],
    note: 'Payday itself counts as the last day.',
  );

  static const moneyLasts = FormulaHelp(
    title: 'How long your money lasts',
    meaning: 'How many days your safe-to-spend lasts at the pace you spend now.',
    formula: [
      'Safe to spend ÷ average daily spend',
      'Average daily spend = spent this month ÷ days so far',
    ],
  );

  static const budgetLeft = FormulaHelp(
    title: 'Budget left',
    meaning: 'What is left of the budget you set for this month.',
    formula: ['Budget − spent so far this month'],
  );

  static const goalPerPayday = FormulaHelp(
    title: 'Save per payday',
    meaning: 'How much to put aside each payday to reach your goal on time.',
    formula: [
      '(Goal amount − saved so far)',
      '÷ paydays left until the target date',
      'Rounded up to a whole peso',
    ],
    note: 'A goal you pause or skip is not counted in your safe-to-spend.',
  );

  static const kasyaVerdict = FormulaHelp(
    title: 'Kasya, Medyo kasya, Hindi kasya',
    meaning: 'Whether a purchase fits in your safe-to-spend.',
    formula: [
      'Cost ÷ safe to spend',
      'Up to 50% → Kasya',
      'Up to 100% → Medyo kasya',
      'More than 100% → Hindi kasya',
    ],
  );

  static const monthEnd = FormulaHelp(
    title: 'End of this month',
    meaning: 'Where your money is likely to be on the last day of the month.',
    formula: [
      'Cash now',
      '+ pay still to come this month',
      '− bills still to pay',
      '− average daily spend × days left',
    ],
    note: 'It assumes you are paid as expected and keep spending the same.',
  );

  static const outlook = FormulaHelp(
    title: 'The next 12 months',
    meaning: 'Your money month by month if nothing changes.',
    formula: [
      'Pay for the month (pay × paydays)',
      '− bills',
      '− savings for goals',
      '− usual spending',
    ],
  );

  static const moneyHealth = FormulaHelp(
    title: 'Money health',
    meaning: 'A score out of 100 from the last 30 days.',
    formula: [
      'Savings up to 40: saved 20% of income or more gets 40',
      'Bills on time up to 30: 95% paid on time or more gets 30',
      'Spending up to 30: spent 90% of income or less gets 30',
      'Excellent 85+, Good 70+, Fair 50+',
    ],
  );
}
