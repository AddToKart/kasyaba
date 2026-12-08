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
import '../widgets/goal_reserve_controls.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../../shared/widgets/popup_form.dart';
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

  /// "Has a deadline" (date required) or "Save when I can" (no deadline and
  /// no amount per payday).
  bool _hasDeadline = true;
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
    if (g != null) _hasDeadline = !g.isFlexible;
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

  /// What the goal would ask for on each payday.
  String get _previewPaceLabel {
    if (_targetAmount <= 0) return 'Enter a target amount';
    final remaining = (_targetAmount - _alreadySaved).clamp(0.0, double.infinity);
    if (remaining <= 0) return 'Goal already funded';
    if (_targetDate == null) return 'Pick a target date';
    final goal = SavingsGoal(
      id: widget.existingGoal?.id ?? 'preview',
      name: _nameController.text.trim(),
      targetAmount: _targetAmount,
      currentAmount: _alreadySaved,
      targetDate: _targetDate!.toIso8601String(),
    );
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final left = goalPaydaysLeft(goal, profile);
    final perPayday = CurrencyFormatter.format(goalPerPayday(goal, profile));
    return left == 0
        ? '$perPayday now'
        : '$perPayday each pay';
  }

  String get _previewDetail {
    if (_targetDate == null || _targetAmount <= _alreadySaved) {
      return 'Save each pay = what is left ÷ the pays until the goal date.';
    }
    final goal = SavingsGoal(
      id: 'preview',
      name: '',
      targetAmount: _targetAmount,
      currentAmount: _alreadySaved,
      targetDate: _targetDate!.toIso8601String(),
    );
    final left = goalPaydaysLeft(goal, ref.watch(userProfileProvider).valueOrNull);
    final remaining = CurrencyFormatter.format(_targetAmount - _alreadySaved);
    return '$remaining ÷ $left ${left == 1 ? 'pay' : 'pays'}. It is set aside from your safe to spend each pay. You can pause it any time.';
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
      for (final category
          in categories.where((c) => c.name != 'Amortization').take(8))
        category.name,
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
    if (_hasDeadline && _targetDate == null) {
      setState(() => _errorMessage = 'Pick a target date, or choose "Save when I can".');
      return;
    }
    final targetDate = _hasDeadline ? _targetDate : null;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      AppHaptics.mediumImpact();
      final repo = ref.read(budgetRepositoryProvider);
      if (widget.existingGoal != null) {
        final wasFlexible = widget.existingGoal!.isFlexible;
        await repo.updateGoal(
          goalId: widget.existingGoal!.id,
          name: name,
          targetAmount: target,
          targetDate: targetDate,
          category: _category,
          changeCategory: _category != widget.existingGoal!.category,
          // Switching between a deadline and "Save when I can".
          status: _hasDeadline == wasFlexible
              ? (_hasDeadline ? GoalStatus.active : GoalStatus.flexible)
              : null,
        );
      } else {
        final created = await repo.addGoal(
          name: name,
          targetAmount: target,
          targetDate: targetDate,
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

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/goals');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final isEditing = widget.existingGoal != null;
    final isOnline = ref.watch(isOnlineProvider);

    final dateText = _targetDate != null
        ? DateFormat('MMM d, yyyy').format(_targetDate!)
        : 'Pick date';
    final valueStyle = GoogleFonts.dmSans(
      color: colors.textPrimary,
      fontSize: 16,
      fontWeight: FontWeight.bold,
    );

    return KasyabaPopupForm(
      title: isEditing ? 'Edit goal' : 'New goal',
      onClose: _close,
      children: [
        // The target amount, with the goal's name beneath it.
        PopupAmountCard(
          fieldKey: const ValueKey('goal-amount'),
          controller: _amountController,
          inputFormatters: [currencyAmountInputFormatter],
          onChanged: (_) => setState(() {}),
          below: Column(
            children: [
              Text(
                'Target amount',
                style: GoogleFonts.dmSans(
                  color: colors.textSecondary,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 8),
              PopupNameField(
                fieldKey: const ValueKey('goal-name'),
                controller: _nameController,
                hint: 'Goal name, e.g. New phone',
                maxLength: kMaxNameLength,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        _buildCategoryPicker(),

        Wrap(
          spacing: 8,
          children: [
            CategoryChoicePill(
              key: const ValueKey('goal-has-deadline'),
              label: 'Has a deadline',
              isSelected: _hasDeadline,
              onTap: () => setState(() => _hasDeadline = true),
            ),
            CategoryChoicePill(
              key: const ValueKey('goal-save-when-i-can'),
              label: 'Save when I can',
              isSelected: !_hasDeadline,
              onTap: () => setState(() => _hasDeadline = false),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_hasDeadline) ...[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _pickDate,
            child: PopupRowCard(
              label: 'Target date',
              child: Row(
                children: [
                  Expanded(child: Text(dateText, style: valueStyle)),
                  Icon(
                    Icons.calendar_today_rounded,
                    size: 18,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],

        PopupRowCard(
          label: 'Already saved',
          child: Row(
            children: [
              Text('₱', style: valueStyle),
              const SizedBox(width: 4),
              Expanded(
                child: TextField(
                  key: const ValueKey('goal-saved'),
                  controller: _alreadySavedController,
                  inputFormatters: [currencyAmountInputFormatter],
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  style: valueStyle,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '0',
                    hintStyle: valueStyle.copyWith(color: colors.textSecondary),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // What reaching this goal would take.
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: colors.inputFill,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: colors.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_hasDeadline) ...[
                Text(
                  'You would need to save',
                  style: GoogleFonts.dmSans(
                    color: colors.textSecondary,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _previewPaceLabel,
                  key: const ValueKey('goal-per-payday'),
                  style: GoogleFonts.bricolageGrotesque(
                    color: colors.success,
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _previewDetail,
                  style: GoogleFonts.dmSans(
                    color: colors.textSecondary,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ] else
                Text(
                  'No deadline and no amount each pay. Add money whenever you can; it is not set aside from your safe-to-spend.',
                  style: GoogleFonts.dmSans(
                    color: colors.textSecondary,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
            ],
          ),
        ),

        if (_errorMessage != null) ...[
          const SizedBox(height: 12),
          Text(
            _errorMessage!,
            textAlign: TextAlign.center,
            style: GoogleFonts.dmSans(color: colors.danger, fontSize: 13),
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

        PillButton(
          label: isEditing ? 'Save changes' : 'Create Goal',
          onPressed: _isSubmitting || !isOnline ? null : _handleSubmit,
          isLoading: _isSubmitting,
        ),
      ],
    );
  }
}
