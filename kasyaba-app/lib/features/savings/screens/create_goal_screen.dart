import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../dashboard/widgets/dashboard_tokens.dart';
import '../../transactions/widgets/category_picker_sheet.dart';

/// ─────────────────────────────────────────────────────────────
///  Create / Edit Goal Screen (Figma Node 42:6654)
/// ─────────────────────────────────────────────────────────────
/// Values that pre-fill a new goal, e.g. from a KasyaBa? check.
class GoalDraft {
  final String name;
  final double amount;

  const GoalDraft({required this.name, required this.amount});
}

class CreateGoalScreen extends ConsumerStatefulWidget {
  final SavingsGoal? existingGoal;
  final GoalDraft? draft;

  const CreateGoalScreen({super.key, this.existingGoal, this.draft});

  @override
  ConsumerState<CreateGoalScreen> createState() => _CreateGoalScreenState();
}

class _CreateGoalScreenState extends ConsumerState<CreateGoalScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _amountController;
  late final TextEditingController _alreadySavedController;
  DateTime? _targetDate;
  String? _category;
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final g = widget.existingGoal;
    final draft = widget.draft;
    _nameController = TextEditingController(text: g?.name ?? draft?.name ?? '');
    final target = g?.targetAmount ?? draft?.amount;
    _amountController = TextEditingController(
      text: target != null ? target.toStringAsFixed(0) : '',
    );
    _alreadySavedController = TextEditingController(
      text: g != null ? g.currentAmount.toStringAsFixed(0) : '',
    );
    _category = g?.category;
    if (g?.targetDate != null) {
      _targetDate = DateTime.tryParse(g!.targetDate!);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _amountController.dispose();
    _alreadySavedController.dispose();
    super.dispose();
  }

  double get _targetAmount {
    return double.tryParse(_amountController.text.replaceAll(',', '').trim()) ??
        0.0;
  }

  double get _alreadySaved {
    return double.tryParse(
          _alreadySavedController.text.replaceAll(',', '').trim(),
        ) ??
        0.0;
  }

  double get _monthlyRequired {
    if (_targetAmount <= 0) return 0.0;

    return goalMonthlyNeed(
      SavingsGoal(
        id: widget.existingGoal?.id ?? 'preview',
        name: _nameController.text.trim(),
        targetAmount: _targetAmount,
        currentAmount: _alreadySaved,
        targetDate: _targetDate?.toIso8601String(),
      ),
    );
  }

  bool get _previewShortHorizon {
    if (_targetDate == null || _targetAmount <= 0) return false;
    final today = DateTime.now();
    final calendarToday = DateTime(today.year, today.month, today.day);
    final days = DateTime(_targetDate!.year, _targetDate!.month, _targetDate!.day)
        .difference(calendarToday)
        .inDays;
    return days < 31;
  }

  /// For horizons under a month, a "per month" run-rate reads absurd (it can
  /// exceed the goal itself), so the preview switches to an honest per-day pace.
  String get _previewPaceLabel {
    if (_targetAmount <= 0) return 'Enter a target amount';
    final remainingPreview =
        (_targetAmount - _alreadySaved).clamp(0.0, double.infinity);
    if (remainingPreview <= 0) return 'Goal already funded';

    if (!_previewShortHorizon) {
      return '${CurrencyFormatter.format(_monthlyRequired, decimalDigits: 0)} a month';
    }

    final today = DateTime.now();
    final calendarToday = DateTime(today.year, today.month, today.day);
    final days = DateTime(_targetDate!.year, _targetDate!.month, _targetDate!.day)
        .difference(calendarToday)
        .inDays;
    if (days <= 0) {
      return '${CurrencyFormatter.format(remainingPreview, decimalDigits: 0)} today';
    }

    final daily = remainingPreview / days;
    return '${CurrencyFormatter.format(daily, decimalDigits: 2)} a day for the next $days days';
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _targetDate ?? DateTime(now.year, now.month + 6, now.day),
      firstDate: now,
      lastDate: DateTime(now.year + 10),
      builder: (context, child) {
        return Theme(data: kasyabaDatePickerTheme(context), child: child!);
      },
    );
    if (picked != null) {
      setState(() => _targetDate = picked);
    }
  }

  /// Optional category pills. Tapping the chosen one again clears it.
  Widget _buildCategoryPicker() {
    final fetched = ref.watch(categoriesProvider).valueOrNull;
    final categories = (fetched == null || fetched.isEmpty)
        ? defaultCategoriesList
        : fetched;
    final names = [
      for (final category in categories.take(8)) category.name,
    ];
    // A category chosen from "More" stays visible.
    final chosen = _category;
    if (chosen != null && !names.contains(chosen)) names.insert(0, chosen);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'CATEGORY (OPTIONAL)',
            style: GoogleFonts.dmSans(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
              color: context.kColors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 10,
            children: [
              for (final name in names)
                CategoryChoicePill(
                  label: name,
                  isSelected: name == _category,
                  onTap: () => setState(
                    () => _category = name == _category ? null : name,
                  ),
                ),
              CategoryChoicePill(
                label: 'More',
                isSelected: false,
                onTap: () async {
                  final picked = await showCategoryPickerSheet(
                    context,
                    selectedName: _category,
                  );
                  if (picked != null && mounted) {
                    setState(() => _category = picked.name);
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _handleSubmit() async {
    if (!ref.read(isOnlineProvider)) {
      setState(
        () => _errorMessage =
            'Creating or editing goals needs an internet connection.',
      );
      return;
    }
    final name = _nameController.text.trim();
    final target = _targetAmount;
    final initialSaved = _alreadySaved;

    if (name.isEmpty) {
      setState(() => _errorMessage = 'Please enter a goal name');
      return;
    }
    if (target <= 0) {
      setState(() => _errorMessage = 'Please enter a valid target amount');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      AppHaptics.mediumImpact();
      final repo = ref.read(budgetRepositoryProvider);
      if (widget.existingGoal != null) {
        await repo.updateGoal(
          goalId: widget.existingGoal!.id,
          name: name,
          targetAmount: target,
          targetDate: _targetDate,
          category: _category,
          changeCategory: _category != widget.existingGoal!.category,
        );
      } else {
        final created = await repo.addGoal(
          name: name,
          targetAmount: target,
          targetDate: _targetDate,
          category: _category,
        );

        if (created != null && initialSaved > 0) {
          await repo.addGoalContribution(
            goalId: created.id,
            amount: initialSaved,
            notes: 'Initial savings deposit',
          );
        }
      }

      if (mounted) {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/goals');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = friendlyErrorMessage(
            e,
            fallback: 'Could not save goal. Please try again.',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.paddingOf(context).top;
    final isEditing = widget.existingGoal != null;
    final isOnline = ref.watch(isOnlineProvider);

    final dateText = _targetDate != null
        ? DateFormat('MMM d, yyyy').format(_targetDate!)
        : 'Pick date';

    // Dark keeps the legacy poloBlue30 hint exactly; light needs a readable
    // muted hint on the porcelain surfaces.
    final hintColor = Theme.of(context).brightness == Brightness.dark
        ? context.kColors.cardBorderStrong
        : context.kColors.textMuted;

    return Theme(
      data: Theme.of(context).copyWith(
        inputDecorationTheme: const InputDecorationTheme(
          filled: false,
          fillColor: Colors.transparent,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      child: Scaffold(
        backgroundColor: context.kColors.canvas,
        body: KasyabaBackground(
          child: SizedBox.expand(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                topPadding + 14,
                20,
                DashboardTokens.dockClearance,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── Top Header (Node 11:1825) ──────────────────────────
                  FadeSlideEntrance.staggered(
                    index: 0,
                    child: Row(
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            AppHaptics.selectionClick();
                            if (context.canPop()) {
                              context.pop();
                            } else {
                              context.go('/goals');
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
                              ),
                            ),
                            child: Icon(
                              Icons.arrow_back_rounded,
                              color: context.kColors.textPrimary,
                              size: 22,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Text(
                          isEditing ? 'Edit goal' : 'Add a new goal',
                          style: GoogleFonts.bricolageGrotesque(
                            color: context.kColors.textPrimary,
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ── Goal Form Fields ──────────────────────────────────
                  FadeSlideEntrance.staggered(
                    index: 1,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // ── Goal Name Field (Node 11:1831) ──────────────────────
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 21,
                            vertical: 18.5,
                          ),
                          decoration: BoxDecoration(
                            color: context.kColors.card,
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color: context.kColors.cardBorder,
                            ),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 96,
                                child: Text(
                                  'Name',
                                  style: GoogleFonts.dmSans(
                                    color: context.kColors.textSecondary,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: TextField(
                                  controller: _nameController,
                                  maxLength: kMaxNameLength,
                                  buildCounter:
                                      (
                                        context, {
                                        required currentLength,
                                        required isFocused,
                                        maxLength,
                                      }) => null,
                                  style: GoogleFonts.dmSans(
                                    color: context.kColors.textPrimary,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    hintText: 'e.g. New phone',
                                    hintStyle: TextStyle(color: hintColor),
                                    filled: false,
                                    fillColor: Colors.transparent,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    errorBorder: InputBorder.none,
                                    disabledBorder: InputBorder.none,
                                    contentPadding: EdgeInsets.zero,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        _buildCategoryPicker(),

                        // ── Target Amount Hero Box (Node 11:1836) ────────────────
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 21,
                            vertical: 18,
                          ),
                          decoration: BoxDecoration(
                            color: context.kColors.cardHero,
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color: context.kColors.cardBorderStrong,
                            ),
                          ),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Text(
                                    '₱',
                                    style: GoogleFonts.bricolageGrotesque(
                                      color: context.kColors.textSecondary,
                                      fontSize: 26,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  IntrinsicWidth(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minWidth: 96,
                                      ),
                                      child: TextField(
                                        controller: _amountController,
                                        inputFormatters: [
                                          currencyAmountInputFormatter,
                                        ],
                                        keyboardType:
                                            const TextInputType.numberWithOptions(
                                              decimal: true,
                                            ),
                                        textAlign: TextAlign.center,
                                        onChanged: (_) => setState(() {}),
                                        style: GoogleFonts.bricolageGrotesque(
                                          color: context.kColors.textPrimary,
                                          fontSize: 40,
                                          fontWeight: FontWeight.bold,
                                        ),
                                        decoration: const InputDecoration(
                                          isDense: true,
                                          filled: false,
                                          fillColor: Colors.transparent,
                                          border: InputBorder.none,
                                          enabledBorder: InputBorder.none,
                                          focusedBorder: InputBorder.none,
                                          errorBorder: InputBorder.none,
                                          disabledBorder: InputBorder.none,
                                          contentPadding: EdgeInsets.zero,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Target amount',
                                style: GoogleFonts.dmSans(
                                  color: context.kColors.textSecondary,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // ── Target Date Field (Node 11:1842) ────────────────────
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _pickDate,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 21,
                              vertical: 18.5,
                            ),
                            decoration: BoxDecoration(
                              color: context.kColors.card,
                              borderRadius: BorderRadius.circular(28),
                              border: Border.all(
                                color: context.kColors.cardBorder,
                              ),
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 96,
                                  child: Text(
                                    'Target date',
                                    style: GoogleFonts.dmSans(
                                      color: context.kColors.textSecondary,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    dateText,
                                    style: GoogleFonts.dmSans(
                                      color: context.kColors.textPrimary,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.calendar_today_rounded,
                                  size: 18,
                                  color: context.kColors.textSecondary,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // ── Already Saved Field (Node 11:1847) ───────────────────
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 21,
                            vertical: 18.5,
                          ),
                          decoration: BoxDecoration(
                            color: context.kColors.card,
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color: context.kColors.cardBorder,
                            ),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 96,
                                child: Text(
                                  'Already saved',
                                  style: GoogleFonts.dmSans(
                                    color: context.kColors.textSecondary,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              Text(
                                '₱',
                                style: GoogleFonts.dmSans(
                                  color: context.kColors.textPrimary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: TextField(
                                  controller: _alreadySavedController,
                                  inputFormatters: [
                                    currencyAmountInputFormatter,
                                  ],
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  onChanged: (_) => setState(() {}),
                                  style: GoogleFonts.dmSans(
                                    color: context.kColors.textPrimary,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    hintText: '0',
                                    hintStyle: TextStyle(color: hintColor),
                                    filled: false,
                                    fillColor: Colors.transparent,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    errorBorder: InputBorder.none,
                                    disabledBorder: InputBorder.none,
                                    contentPadding: EdgeInsets.zero,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── Calculation Preview Box (Node 11:1852) ───────────────
                  FadeSlideEntrance.staggered(
                    index: 2,
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: context.kColors.card,
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(color: context.kColors.cardBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'You would need about',
                            style: GoogleFonts.dmSans(
                              color: context.kColors.textSecondary,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _previewPaceLabel,
                            style: GoogleFonts.bricolageGrotesque(
                              color: context.kColors.success,
                              fontSize: _previewShortHorizon ? 22 : 26,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'This comes out of your safe-to-spend each day,\nso you will see it in your daily number.',
                            style: GoogleFonts.dmSans(
                              color: context.kColors.textSecondary,
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  if (_errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _errorMessage!,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.dmSans(
                        color: context.kColors.danger,
                        fontSize: 13,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),

                  if (!isOnline) ...[
                    NeedsInternetNotice(
                      message: isEditing
                          ? 'Editing a goal needs an internet connection.'
                          : 'Creating a goal needs an internet connection.',
                    ),
                    const SizedBox(height: 12),
                  ],

                  // ── CTA Button (Node 11:1860) ───────────────────────────
                  FadeSlideEntrance.staggered(
                    index: 3,
                    child: PillButton(
                      label: isEditing ? 'Save changes' : 'Create Goal',
                      onPressed: _isSubmitting || !isOnline
                          ? null
                          : _handleSubmit,
                      isLoading: _isSubmitting,
                    ),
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
