import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/database/cache_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/category_icon_helper.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/validated_input.dart';
import '../../dashboard/widgets/dashboard_tokens.dart';
import '../../transactions/widgets/category_picker_sheet.dart';
import '../../../shared/widgets/week_strip.dart';
import '../../../shared/widgets/app_dialog.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../../shared/widgets/pill_button.dart';

final _uuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);

/// Opens the spending limit page over the current tab, under the dock.
void showCreateBudgetSheet(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const _CreateBudgetScreen()),
  );
}

/// ─────────────────────────────────────────────────────────────
///  Luxury Design-System Aligned Budgets Screen
/// ─────────────────────────────────────────────────────────────
class BudgetsScreen extends ConsumerWidget {
  /// True inside the Plan tab, which supplies the header and background.
  final bool embedded;

  const BudgetsScreen({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budgetAsync = ref.watch(budgetStatusProvider);
    final categoriesAsync = ref.watch(categoriesProvider);
    final isOnline = ref.watch(isOnlineProvider);

    final categories = categoriesAsync.valueOrNull ?? defaultCategoriesList;
    final categoryMap = {for (final c in categories) c.id: c.name};

    return Scaffold(
      backgroundColor: embedded ? Colors.transparent : context.kColors.canvas,
      body: Container(
        decoration: BoxDecoration(
          gradient: embedded ? null : context.kColors.backgroundGradient,
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  color: context.kColors.textPrimary,
                  backgroundColor: context.kColors.card,
                  onRefresh: () async => ref.invalidate(budgetStatusProvider),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, DashboardTokens.dockClearance),
                    children: [
                      // Header Row: 50x50 Squircle Back Button + Title + 50x50 Squircle Add
                      if (!embedded) ...[
                        FadeSlideEntrance.staggered(
                          index: 0,
                          child: Row(
                            children: [
                              SpringTouch(
                                onTap: () {
                                  if (context.canPop()) {
                                    context.pop();
                                  } else {
                                    context.go('/dashboard');
                                  }
                                },
                                child: Container(
                                  width: 50,
                                  height: 50,
                                  decoration: BoxDecoration(
                                    color: context.kColors.card,
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(
                                      color: context.kColors.cardBorder,
                                      width: 1,
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.chevron_left_rounded,
                                    color: context.kColors.textPrimary,
                                    size: 26,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  'Budgets',
                                  style: GoogleFonts.bricolageGrotesque(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w700,
                                    color: context.kColors.textPrimary,
                                  ),
                                ),
                              ),
                              SpringTouch(
                                onTap: isOnline
                                    ? () => showCreateBudgetSheet(context)
                                    : null,
                                child: Opacity(
                                  opacity: isOnline ? 1 : 0.5,
                                  child: Container(
                                    width: 50,
                                    height: 50,
                                    decoration: BoxDecoration(
                                      color: context.kColors.card,
                                      borderRadius: BorderRadius.circular(24),
                                      border: Border.all(
                                        color: context.kColors.cardBorder,
                                        width: 1,
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.add_rounded,
                                      color: context.kColors.textPrimary,
                                      size: 26,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (!isOnline) ...[
                        const OfflineStatusBadge(
                          snapshotKey: CacheService.snapshotKeyBudgets,
                        ),
                        const SizedBox(height: 10),
                        const NeedsInternetNotice(
                          message:
                              'Creating or deleting budgets needs an internet connection.',
                        ),
                      ],
                      const SizedBox(height: 20),

                      // The week at a glance; budgets are monthly, so it
                      // only shows where today falls.
                      WeekStrip(
                        anchor: DateTime.now(),
                        highlighted: DateTime.now(),
                      ),
                      const SizedBox(height: 14),
                      ...budgetAsync.when<List<Widget>>(
                        loading: () => const [
                          KasyabaLoadingSkeleton(lines: 4),
                        ],
                        error: (err, _) => [
                          KasyabaErrorCard(
                            message: friendlyErrorMessage(err),
                            onRetry: () => ref.invalidate(budgetStatusProvider),
                          ),
                        ],
                        data: (status) => status.budgets.isEmpty
                            ? const [
                                KasyabaEmptyState(
                                  icon: Icons.shopping_bag_outlined,
                                  title: 'No spending limits yet',
                                  message:
                                      'Pick a category and set a monthly limit. We track it as you spend.',
                                ),
                              ]
                            : [
                                _buildOverview(context, status),
                                const SizedBox(height: 18),
                                Text(
                                  'Categories',
                                  style: GoogleFonts.bricolageGrotesque(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700,
                                    color: context.kColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: context.kColors.card,
                                    borderRadius: BorderRadius.circular(28),
                                    border: Border.all(
                                      color: context.kColors.cardBorder,
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      for (
                                        var i = 0;
                                        i < status.budgets.length;
                                        i++
                                      ) ...[
                                        if (i > 0)
                                          Container(
                                            height: 1,
                                            color: context.kColors.divider,
                                          ),
                                        _buildBudgetItem(
                                          context,
                                          ref,
                                          budget: status.budgets[i],
                                          categoryName:
                                              status.budgets[i].categoryId ==
                                                  null
                                              ? 'Overall Budget'
                                              : categoryMap[status
                                                        .budgets[i]
                                                        .categoryId] ??
                                                    'Uncategorized',
                                          isOnline: isOnline,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// "Budget left this month" with how much of the total is used.
  Widget _buildOverview(BuildContext context, BudgetStatus status) {
    final colors = context.kColors;
    final remaining = status.totalBudget - status.totalSpent;
    final percent = status.overallPercent;
    final muted = GoogleFonts.dmSans(fontSize: 13, color: colors.textSecondary);

    return Container(
      padding: const EdgeInsets.all(19),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: colors.cardBorderStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  remaining >= 0
                      ? 'BUDGET LEFT THIS MONTH'
                      : 'OVER BUDGET THIS MONTH',
                  style: muted.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: percent >= 100
                      ? colors.dangerTint
                      : colors.textSecondary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  '${percent.toStringAsFixed(0)}% used',
                  style: GoogleFonts.dmSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: percent >= 100 ? colors.danger : colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              CurrencyFormatter.format(remaining.abs()),
              style: GoogleFonts.bricolageGrotesque(
                fontSize: 36,
                fontWeight: FontWeight.w700,
                color: remaining >= 0 ? colors.textPrimary : colors.danger,
              ),
            ),
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: (percent / 100).clamp(0.0, 1.0),
              minHeight: 10,
              backgroundColor: colors.textSecondary.withValues(alpha: 0.2),
              color: percent >= 100 ? colors.danger : colors.icon,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                'Spent ${CurrencyFormatter.format(status.totalSpent)}',
                style: muted,
              ),
              Text(
                'Budget ${CurrencyFormatter.format(status.totalBudget)}',
                style: muted,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBudgetItem(
    BuildContext context,
    WidgetRef ref, {
    required BudgetItemStatus budget,
    required String categoryName,
    required bool isOnline,
  }) {
    final Color statusColor;
    final Color badgeBg;
    switch (budget.status) {
      case 'exceeded':
        statusColor = context.kColors.danger;
        badgeBg = context.kColors.dangerTint;
      case 'warning':
        statusColor = context.kColors.warning;
        badgeBg = context.kColors.warningTint;
      case 'on_track':
      default:
        statusColor = context.kColors.success;
        badgeBg = context.kColors.successTint;
    }

    final progress = (budget.percentUsed / 100).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: context.kColors.cardBorderStrong,
                    width: 1,
                  ),
                ),
                child: Center(
                  child: Icon(
                    CategoryIconHelper.getIcon(categoryName),
                    color: context.kColors.textPrimary,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      categoryName,
                      style: GoogleFonts.dmSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: context.kColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${CurrencyFormatter.format(budget.spent)} of ${CurrencyFormatter.format(budget.amount)}',
                      style: GoogleFonts.dmSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: context.kColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  switch (budget.status) {
                    'exceeded' => 'Over',
                    'warning' => 'Watch',
                    _ => 'Good',
                  },
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                icon: Icon(
                  Icons.more_vert_rounded,
                  color: context.kColors.textSecondary,
                  size: 20,
                ),
                color: context.kColors.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: context.kColors.cardBorder),
                ),
                onSelected: (action) async {
                  if (action == 'delete') {
                    if (!isOnline) {
                      KasyabaToast.showInfo(
                        context,
                        'Deleting budgets needs an internet connection.',
                      );
                      return;
                    }
                    final confirmed = await showKasyabaConfirmDialog(
                      context,
                      title: 'Delete $categoryName budget?',
                      message:
                          'This will remove this monthly spending limit. Your transaction history stays intact.',
                      confirmLabel: 'Delete',
                      destructive: true,
                    );

                    if (confirmed == true && context.mounted) {
                      try {
                        await ref
                            .read(budgetRepositoryProvider)
                            .deleteBudget(budget.budgetId);
                      } catch (e) {
                        if (context.mounted) {
                          KasyabaToast.showError(
                            context,
                            friendlyErrorMessage(
                              e,
                              fallback:
                                  'Unable to delete this budget. Please try again.',
                            ),
                          );
                        }
                      }
                    }
                  }
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem(
                    value: 'delete',
                    enabled: isOnline,
                    child: Row(
                      children: [
                        Icon(
                          Icons.delete_outline_rounded,
                          color: context.kColors.danger,
                          size: 18,
                        ),
                        SizedBox(width: 10),
                        Text(
                          isOnline
                              ? 'Delete budget'
                              : 'Delete (needs internet)',
                          style: GoogleFonts.dmSans(
                            color: context.kColors.danger,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: context.kColors.icon.withValues(alpha: 0.2),
              valueColor: AlwaysStoppedAnimation<Color>(statusColor),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  Create Budget Sheet (Matching Luxury Dark Design System)
// ─────────────────────────────────────────────────────────────

class _CreateBudgetScreen extends ConsumerStatefulWidget {
  const _CreateBudgetScreen();

  @override
  ConsumerState<_CreateBudgetScreen> createState() =>
      _CreateBudgetScreenState();
}

class _CreateBudgetScreenState extends ConsumerState<_CreateBudgetScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();

  bool _isSubmitting = false;
  String? _selectedCategoryId;

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  DateTime get _startsOn {
    final now = DateTime.now();
    return DateTime(now.year, now.month, 1);
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (!ref.read(isOnlineProvider)) {
      KasyabaToast.showInfo(
        context,
        'Creating budgets needs an internet connection.',
      );
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    final amount = double.tryParse(_amountController.text.trim());
    if (amount == null || !amount.isFinite || amount <= 0) return;

    setState(() => _isSubmitting = true);
    try {
      await ref
          .read(budgetRepositoryProvider)
          .createBudget(
            amount: amount,
            startsOn: _startsOn,
            categoryId: _selectedCategoryId,
          );

      if (!mounted) return;
      KasyabaToast.showSuccess(context, 'Monthly budget created!');
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      KasyabaToast.showError(
        context,
        friendlyErrorMessage(
          error,
          fallback: 'Unable to create this budget. Please try again.',
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Widget _formLabel(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text,
      style: GoogleFonts.dmSans(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 1,
        color: context.kColors.textSecondary,
      ),
    ),
  );

  static const List<String> _commonLimits = [
    'groceries',
    'rent',
    'electricity',
    'water',
    'internet',
    'transport',
    'eating out',
    'entertainment',
  ];

  /// Up to eight categories, common ones first, always showing the chosen one.
  List<Category> _quickCategories(List<Category> categories) {
    int rank(int index) {
      final common = _commonLimits.indexOf(categories[index].name.toLowerCase());
      return common < 0 ? _commonLimits.length + index : common;
    }

    final order = [for (var i = 0; i < categories.length; i++) i]
      ..sort((a, b) => rank(a).compareTo(rank(b)));
    final quick = [for (final i in order.take(8)) categories[i]];
    final chosen = categories.where((c) => c.id == _selectedCategoryId);
    if (chosen.isNotEmpty && !quick.contains(chosen.first)) {
      quick[quick.length - 1] = chosen.first;
    }
    return quick;
  }

  Future<void> _pickMoreCategory(List<Category> categories) async {
    final picked = await showCategoryPickerSheet(
      context,
      selectedName:
          categories
              .where((c) => c.id == _selectedCategoryId)
              .firstOrNull
              ?.name ??
          '',
    );
    if (picked == null || !mounted) return;
    if (!_uuidPattern.hasMatch(picked.id)) {
      KasyabaToast.showInfo(context, 'Reconnect to use this category.');
      return;
    }
    setState(() => _selectedCategoryId = picked.id);
  }

  /// What this month's spending already is, once a limit has been typed.
  Widget _spentSoFar(BuildContext context, List<Category> categories) {
    final dashboard = ref.watch(dashboardProvider).valueOrNull;
    final limit = double.tryParse(_amountController.text.trim()) ?? 0;
    if (dashboard == null || limit <= 0) return const SizedBox.shrink();

    final colors = context.kColors;
    final name = categories
        .where((c) => c.id == _selectedCategoryId)
        .firstOrNull
        ?.name;
    final spent = name == null
        ? dashboard.expenses.toDouble()
        : dashboard.categoryExpenses
              .where((c) => c.categoryName == name)
              .fold<double>(0, (sum, c) => sum + c.total);
    final left = limit - spent;
    final muted = GoogleFonts.dmSans(fontSize: 13, color: colors.textSecondary);

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Spent on ${name ?? 'everything'} so far',
                  style: muted,
                ),
              ),
              Text(
                CurrencyFormatter.format(spent),
                style: GoogleFonts.dmSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (spent / limit).clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: colors.textSecondary.withValues(alpha: 0.2),
              color: left < 0 ? colors.danger : colors.success,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            left >= 0
                ? '${CurrencyFormatter.format(left)} left this month'
                : '${CurrencyFormatter.format(-left)} over this limit already',
            style: muted,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(categoriesProvider);
    final isOnline = ref.watch(isOnlineProvider);
    final budgetCategories = (categoriesAsync.valueOrNull ?? const <Category>[])
        .where((category) => _uuidPattern.hasMatch(category.id))
        .toList();

    return Scaffold(
      backgroundColor: context.kColors.canvas,
      body: Container(
        decoration: BoxDecoration(gradient: context.kColors.backgroundGradient),
        child: SafeArea(
          bottom: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              20,
              14,
              20,
              DashboardTokens.dockClearance,
            ),
            child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
              Row(
                children: [
                  IconButton.outlined(
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: context.kColors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'New spending limit',
                      style: GoogleFonts.bricolageGrotesque(
                        fontSize: 23,
                        fontWeight: FontWeight.w700,
                        color: context.kColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _formLabel(context, 'CATEGORY'),
              Wrap(
                spacing: 8,
                runSpacing: 10,
                children: [
                  CategoryChoicePill(
                    label: 'All spending',
                    isSelected: _selectedCategoryId == null,
                    onTap: () => setState(() => _selectedCategoryId = null),
                  ),
                  for (final category in _quickCategories(budgetCategories))
                    CategoryChoicePill(
                      label: category.name,
                      isSelected: _selectedCategoryId == category.id,
                      onTap: () =>
                          setState(() => _selectedCategoryId = category.id),
                    ),
                  if (budgetCategories.length > 8)
                    CategoryChoicePill(
                      label: 'More',
                      isSelected: false,
                      onTap: () => _pickMoreCategory(budgetCategories),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 18,
                ),
                decoration: BoxDecoration(
                  color: context.kColors.card,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: context.kColors.cardBorder),
                ),
                child: Column(
                  children: [
                    TextFormField(
                      key: const ValueKey('budget-limit'),
                      controller: _amountController,
                      textAlign: TextAlign.center,
                      inputFormatters: [currencyAmountInputFormatter],
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textInputAction: TextInputAction.done,
                      onChanged: (_) => setState(() {}),
                      onFieldSubmitted: (_) => _submit(),
                      style: GoogleFonts.bricolageGrotesque(
                        fontSize: 36,
                        fontWeight: FontWeight.w700,
                        color: context.kColors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText: '₱ 0',
                        hintStyle: GoogleFonts.bricolageGrotesque(
                          fontSize: 36,
                          fontWeight: FontWeight.w700,
                          color: context.kColors.textSecondary,
                        ),
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        errorBorder: InputBorder.none,
                        focusedErrorBorder: InputBorder.none,
                        isDense: true,
                      ),
                      validator: (v) {
                        final parsed = double.tryParse(v?.trim() ?? '');
                        if (parsed == null ||
                            !parsed.isFinite ||
                            parsed <= 0) {
                          return 'Enter an amount greater than zero';
                        }
                        return null;
                      },
                    ),
                    Text(
                      'Monthly limit · repeats every month',
                      style: GoogleFonts.dmSans(
                        fontSize: 13,
                        color: context.kColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              _spentSoFar(context, budgetCategories),
              const SizedBox(height: 18),

              if (!isOnline) ...[
                const NeedsInternetNotice(
                  message:
                      'Creating budgets needs an internet connection. Budget limits live on the server.',
                ),
                const SizedBox(height: 12),
              ],

              // Submit Button
              PillButton(
                label: 'Save limit',
                isLoading: _isSubmitting,
                onPressed: _isSubmitting || !isOnline ? null : _submit,
              ),
          ],
        ),
      ),
          ),
        ),
      ),
    );
  }
}
