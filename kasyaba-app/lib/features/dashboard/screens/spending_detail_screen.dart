import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/utils/category_icon_helper.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/percent.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/formula_examples.dart';
import '../widgets/dashboard_tokens.dart';

const String spendingDetailRoute = '/spending';

/// The categories, biggest first, leaving out any with nothing spent.
List<CategorySpend> categoriesBySpend(Iterable<CategorySpend> categories) => [
  for (final category in categories)
    if (category.total > 0) category,
]..sort((a, b) => b.total.compareTo(a.total));

/// One plain sentence about where the money goes: "Most of your money goes to
/// food." when one category is over half, otherwise the biggest one's share.
/// Null when nothing was spent.
String? spendingHabitSentence(List<CategorySpend> sorted) {
  if (sorted.isEmpty) return null;
  final total = sorted.fold<double>(0, (sum, c) => sum + c.total);
  if (total <= 0) return null;
  final top = sorted.first;
  final name = top.name.trim().toLowerCase();
  final share = top.total / total;
  if (share > 0.5) return 'Most of your money goes to $name.';
  // Rounded down, like every other percent, so it never reads higher than it is.
  return 'Your biggest spending is $name, ${percentDone(top.total, total)}% of '
      'the total.';
}

/// "Where it went": this month's spending, one sentence about the habit, and
/// every category with its share.
class SpendingDetailScreen extends ConsumerWidget {
  const SpendingDetailScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.kColors;
    final allocation = ref.watch(allocationProvider);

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
                            'Spending habits',
                            style: GoogleFonts.bricolageGrotesque(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                          Text(
                            DateFormat('MMMM yyyy').format(DateTime.now()),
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
                child: allocation.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Padding(
                    padding: const EdgeInsets.all(20),
                    child: KasyabaErrorCard(
                      message: friendlyErrorMessage(e),
                      onRetry: () => ref.invalidate(allocationProvider),
                    ),
                  ),
                  data: (summary) => _Body(summary: summary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The bar colors, from the same palette as the split on Home.
List<Color> _shades(KasyabaColorScheme colors) => [
  colors.textPrimary,
  colors.partSavings,
  colors.partExtras,
  colors.textSecondary,
];

class _Body extends StatelessWidget {
  final SplitSummary summary;

  const _Body({required this.summary});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final sorted = categoriesBySpend(summary.byCategory);
    final categoryTotal = sorted.fold<double>(0, (sum, c) => sum + c.total);
    final total = categoryTotal > 0 ? categoryTotal : summary.spentThisPeriod;
    final sentence = spendingHabitSentence(sorted);
    final shades = _shades(colors);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        20,
        16,
        20,
        DashboardTokens.dockClearance,
      ),
      children: [
        const SizedBox(height: 8),
        Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              CurrencyFormatter.format(total),
              key: const ValueKey('spending-total'),
              style: GoogleFonts.bricolageGrotesque(
                fontSize: 46,
                fontWeight: FontWeight.bold,
                color: colors.textPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Center(
          child: Text(
            'spent this month',
            style: GoogleFonts.dmSans(
              fontSize: 15,
              color: colors.textSecondary,
            ),
          ),
        ),
        const SizedBox(height: 22),
        if (sentence != null) ...[
          _Card(
            child: Row(
              children: [
                Icon(
                  CategoryIconHelper.getIcon(sorted.first.name),
                  color: colors.textPrimary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    sentence,
                    key: const ValueKey('spending-habit'),
                    style: GoogleFonts.dmSans(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                FormulaExamples.categoryShare(
                  sorted.first.name,
                  sorted.first.total,
                  categoryTotal,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (sorted.isEmpty)
          _Card(
            child: Text(
              'No spending recorded yet this month. Add an expense and it '
              'shows up here.',
              style: GoogleFonts.dmSans(
                fontSize: 14,
                height: 1.4,
                color: colors.textSecondary,
              ),
            ),
          )
        else
          for (var i = 0; i < sorted.length; i++) ...[
            _CategoryRow(
              category: sorted[i],
              share: categoryTotal > 0 ? sorted[i].total / categoryTotal : 0,
              color: shades[i < shades.length ? i : shades.length - 1],
              total: categoryTotal,
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }
}

class _Card extends StatelessWidget {
  final Widget child;

  const _Card({required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.cardBorder),
      ),
      child: child,
    );
  }
}

class _CategoryRow extends StatelessWidget {
  final CategorySpend category;

  /// This category's share of everything spent, 0 to 1.
  final double share;
  final Color color;
  final double total;

  const _CategoryRow({
    required this.category,
    required this.share,
    required this.color,
    required this.total,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                CategoryIconHelper.getIcon(category.name),
                color: colors.textPrimary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  category.name,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.dmSans(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                CurrencyFormatter.format(category.total),
                style: GoogleFonts.dmSans(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: colors.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              FormulaExamples.categoryShare(
                category.name,
                category.total,
                total,
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: share.clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: colors.secondaryBorder.withValues(alpha: 0.3),
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
