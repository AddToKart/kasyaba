import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/category_groups.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/formula_examples.dart';
import '../../transactions/widgets/category_picker_sheet.dart';
import '../widgets/dashboard_tokens.dart';

/// The categories, biggest first.
List<CategoryExpenseSummary> categoriesBySpend(
  Iterable<CategoryExpenseSummary> categories,
) => [
  for (final category in categories)
    if (category.total > 0) category,
]..sort((a, b) => b.total.compareTo(a.total));

/// One plain sentence about where the money goes: "Most of your money goes to
/// food." when one category is over half, otherwise the biggest one's share.
/// Null when nothing was spent.
String? spendingHabitSentence(List<CategoryExpenseSummary> sorted) {
  if (sorted.isEmpty) return null;
  final total = sorted.fold<double>(0, (sum, c) => sum + c.total);
  if (total <= 0) return null;
  final top = sorted.first;
  final name = top.categoryName.trim().toLowerCase();
  final share = top.total / total;
  if (share > 0.5) return 'Most of your money goes to $name.';
  return 'Your biggest spending is $name, ${(share * 100).round()}% of the '
      'total.';
}

/// An icon for a category: the one the user picked, otherwise by its name.
IconData categoryIconFor(CategoryExpenseSummary category) {
  final picked = kCategoryIconChoices[categoryIconName(category.iconKey)];
  if (picked != null) return picked;
  final name = category.categoryName.toLowerCase();
  bool has(List<String> words) => words.any(name.contains);
  if (has(['phone', 'load', 'data', 'mobile'])) {
    return Icons.smartphone_rounded;
  }
  if (has(['food', 'grocer', 'dining', 'eating', 'coffee', 'snack'])) {
    return Icons.restaurant_rounded;
  }
  if (has(['fare', 'transport', 'commute', 'fuel', 'vehicle', 'gas'])) {
    return Icons.directions_bus_outlined;
  }
  if (has(['shop', 'cloth', 'personal', 'makeup', 'houseware'])) {
    return Icons.shopping_bag_outlined;
  }
  if (has(['bill', 'rent', 'water', 'electric', 'internet', 'loan'])) {
    return Icons.receipt_long_outlined;
  }
  if (has(['school', 'tuition', 'education'])) return Icons.school_outlined;
  return Icons.category_outlined;
}

/// "Spent this month": the month's total, one sentence about where it goes,
/// and every category with its share.
class SpendingDetailScreen extends ConsumerWidget {
  const SpendingDetailScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.kColors;
    final dashboard = ref.watch(dashboardProvider);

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
                            'Spending Habits',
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
                child: dashboard.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Padding(
                    padding: const EdgeInsets.all(20),
                    child: KasyabaErrorCard(
                      message: friendlyErrorMessage(e),
                      onRetry: () => ref.invalidate(dashboardProvider),
                    ),
                  ),
                  data: (data) => _Body(data: data),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  final DashboardData data;

  const _Body({required this.data});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final sorted = categoriesBySpend(data.categoryExpenses);
    final categoryTotal = sorted.fold<double>(0, (sum, c) => sum + c.total);
    final total = categoryTotal > 0 ? categoryTotal : data.expenses.toDouble();
    final sentence = spendingHabitSentence(sorted);
    final month = DateFormat('MMMM').format(DateTime.now());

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
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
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
              FormulaExamples.spentByCategory([
                for (final c in sorted) MapEntry(c.categoryName, c.total),
              ], total),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Center(
          child: Text(
            'spent in $month so far',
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
                Icon(Icons.restaurant_rounded, color: colors.textPrimary),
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
                  category: sorted.first.categoryName,
                  spent: sorted.first.total,
                  total: categoryTotal,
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
          for (final category in sorted) ...[
            _CategoryRow(
              category: category,
              share: categoryTotal > 0 ? category.total / categoryTotal : 0,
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
  final CategoryExpenseSummary category;

  /// This category's share of everything spent, 0 to 1.
  final double share;

  const _CategoryRow({required this.category, required this.share});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(categoryIconFor(category), color: colors.textPrimary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  category.categoryName,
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
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: share.clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: colors.secondaryBorder.withValues(alpha: 0.3),
              color: colors.icon,
            ),
          ),
        ],
      ),
    );
  }
}
