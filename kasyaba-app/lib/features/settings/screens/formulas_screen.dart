import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../shared/widgets/formula_examples.dart';
import '../../../shared/widgets/formula_help.dart';

/// "How we calculate": every formula the app uses in one searchable list, so
/// any number on screen can be traced back to how it is worked out.
class FormulasScreen extends StatefulWidget {
  const FormulasScreen({super.key});

  @override
  State<FormulasScreen> createState() => _FormulasScreenState();
}

class _FormulasScreenState extends State<FormulasScreen> {
  String _query = '';
  final Map<String, List<String>> _samples = FormulaExamples.samples();

  bool _matches(FormulaHelp item) {
    final text = [
      item.title,
      item.meaning,
      ...item.formula,
      ...?_samples[item.title],
      ?item.note,
    ].join(' ').toLowerCase();
    return _query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .every(text.contains);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final items = Formulas.all.where(_matches).toList();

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
                          : context.go('/settings'),
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        'How we calculate',
                        style: GoogleFonts.bricolageGrotesque(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: TextField(
                  key: const ValueKey('formulas-search'),
                  onChanged: (value) => setState(() => _query = value),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: 'Search a number, e.g. personal spending',
                  ),
                ),
              ),
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: Text(
                          'No formula matches that.',
                          key: const ValueKey('formulas-empty'),
                          style: GoogleFonts.dmSans(
                            fontSize: 15,
                            color: colors.textSecondary,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) =>
                            _FormulaCard(
                              item: items[index],
                              sample: _samples[items[index].title],
                            ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FormulaCard extends StatelessWidget {
  final FormulaHelp item;
  final List<String>? sample;

  const _FormulaCard({required this.item, this.sample});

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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.title,
            style: GoogleFonts.bricolageGrotesque(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            item.meaning,
            style: GoogleFonts.dmSans(
              fontSize: 14,
              height: 1.4,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.canvas.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in item.formula)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      line,
                      style: GoogleFonts.dmSans(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (sample != null && sample!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'EXAMPLE',
              style: GoogleFonts.dmSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              key: ValueKey('formula-sample-${item.title}'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.cardHero,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.cardBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in sample!)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        line,
                        style: GoogleFonts.dmSans(
                          fontSize: 14,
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
          if (item.note != null) ...[
            const SizedBox(height: 8),
            Text(
              item.note!,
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
