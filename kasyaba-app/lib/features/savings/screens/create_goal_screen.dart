import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/goal_fit.dart' show goalMoneyHeld;
import '../widgets/goal_fit_note.dart';
import '../widgets/goal_reserve_controls.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/formula_examples.dart';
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

  /// "Others" is chosen: the goal's name is typed instead of tapped.
  bool _others = false;

  static const List<String> _commonGoals = [
    'Emergency fund',
    'New phone',
    'Laptop',
    'Travel',
    'Tuition',
  ];
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final g = widget.existingGoal;
    final draft = widget.draft;
    final initialName = (g?.name ?? draft?.name ?? '').trim();
    _nameController = TextEditingController(text: initialName);
    _others = initialName.isNotEmpty && !_commonGoals.contains(initialName);
    final target = g?.targetAmount ?? draft?.amount;
    _amountController = TextEditingController(
      text: target != null ? plainAmount(target) : '',
    );
    _alreadySavedController = TextEditingController(
      text: g != null ? plainAmount(g.currentAmount) : '',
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

  /// What is still needed for the goal, in words.
  String get _previewNeed {
    if (_targetAmount <= 0) return 'Enter a target amount';
    final remaining = _targetAmount - _alreadySaved;
    if (remaining <= 0) return 'Goal already funded';
    return CurrencyFormatter.format(remaining);
  }

  /// Savings, when money typed in for a new goal would come out of it.
  SplitPart? get _fromSavings => widget.existingGoal != null
      ? null
      : ref.read(allocationProvider).valueOrNull?.savings;

  /// How the amount each pay compares with what goes to Savings each month.
  String? get _savingsShare {
    final savings = ref.watch(allocationProvider).valueOrNull?.savings;
    if (savings == null || savings.amount <= 0) return null;
    final remaining = _targetAmount - _alreadySaved;
    if (_targetDate == null || remaining <= 0) return null;
    final goal = SavingsGoal(
      id: 'preview',
      name: '',
      targetAmount: _targetAmount,
      currentAmount: _alreadySaved,
      targetDate: _targetDate!.toIso8601String(),
    );
    final perPay = goalPerPayday(
      goal,
      ref.watch(userProfileProvider).valueOrNull,
    );
    final percent = (perPay / savings.amount * 100).ceil();
    return 'Your ${savings.name} gets '
        '${CurrencyFormatter.format(savings.amount)} a month. This goal would '
        'use $percent% of it.';
  }

  String get _previewDetail {
    final date = _targetDate;
    if (date == null) return 'Pick the date you want to buy it.';
    return 'You want it by ${DateFormat('MMM d, yyyy').format(date)}. Deposits '
        'move from Personal spending into your Savings; nothing is taken on '
        'its own.';
  }

  /// The goal as typed, to see whether it and the others can all be paid for.
  SavingsGoal get _preview {
    final existing = widget.existingGoal;
    final name = _nameController.text.trim();
    return SavingsGoal(
      id: existing?.id ?? 'preview',
      name: name.isEmpty ? 'this goal' : name,
      targetAmount: _targetAmount,
      currentAmount: existing?.currentAmount ?? _alreadySaved,
      targetDate: _hasDeadline ? _targetDate?.toIso8601String() : null,
      status: existing == null || existing.isFlexible
          ? GoalStatus.active
          : existing.status,
    );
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

  void _pickName(String name) {
    AppHaptics.selectionClick();
    setState(() {
      _others = false;
      _nameController.text = name;
    });
  }

  void _chooseOthers() {
    AppHaptics.selectionClick();
    setState(() {
      _others = true;
      if (_commonGoals.contains(_nameController.text.trim())) {
        _nameController.clear();
      }
    });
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
    final savings = _fromSavings;
    // Savings that no other goal has already claimed.
    final free = savings == null
        ? 0.0
        : savings.left -
              goalMoneyHeld(ref.read(goalsProvider).valueOrNull ?? const []);
    if (savings != null &&
        CurrencyFormatter.toCentavos(initialSaved) >
            CurrencyFormatter.toCentavos(free)) {
      setState(
        () => _errorMessage =
            '${savings.name} only has '
            '${CurrencyFormatter.format(free > 0 ? free : 0)} free.',
      );
      return;
    }
    if (_hasDeadline && _targetDate == null) {
      setState(
        () =>
            _errorMessage = 'Pick a target date, or choose "Save when I can".',
      );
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
    // Keeps what Savings holds ready for the check when saving.
    ref.watch(allocationProvider);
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
        PopupAmountCard(
          fieldKey: const ValueKey('goal-amount'),
          controller: _amountController,
          inputFormatters: [currencyAmountInputFormatter],
          onChanged: (_) => setState(() {}),
          below: Text(
            'Target amount',
            style: GoogleFonts.dmSans(
              color: colors.textSecondary,
              fontSize: 13,
            ),
          ),
        ),
        const SizedBox(height: 14),

        PopupQuickPicks(
          label: 'GOAL',
          options: _commonGoals,
          controller: _nameController,
          othersOpen: _others,
          onPick: _pickName,
          onOthers: _chooseOthers,
          onTyped: (_) => setState(() {}),
          nameFieldKey: const ValueKey('goal-name'),
          nameLabel: 'Name',
          nameHint: 'e.g. Wedding gift',
          maxLength: kMaxNameLength,
        ),
        const SizedBox(height: 14),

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
          label: _fromSavings == null ? 'Already saved' : 'Already in Savings',
          child: Row(
            children: [
              Text('₱', style: valueStyle),
              const SizedBox(width: 4),
              Expanded(
                child: TextField(
                  key: const ValueKey('goal-saved'),
                  controller: _alreadySavedController,
                  inputFormatters: [currencyAmountInputFormatter],
                  keyboardType: kAmountKeyboard,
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
        if (_fromSavings case final savings?) ...[
          const SizedBox(height: 6),
          Text(
            'This money is already in your ${savings.name}. It stays there and '
            'counts toward this goal.',
            style: GoogleFonts.dmSans(
              fontSize: 12.5,
              color: colors.textSecondary,
            ),
          ),
        ],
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
                  'You still need',
                  style: GoogleFonts.dmSans(
                    color: colors.textSecondary,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        _previewNeed,
                        key: const ValueKey('goal-need'),
                        style: GoogleFonts.bricolageGrotesque(
                          color: colors.success,
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (_targetAmount > 0)
                      FormulaExamples.goalRemaining(
                        _targetAmount,
                        _alreadySaved,
                      ),
                  ],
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
                if (_savingsShare case final share?) ...[
                  const SizedBox(height: 6),
                  Text(
                    share,
                    key: const ValueKey('goal-savings-share'),
                    style: GoogleFonts.dmSans(
                      color: colors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                    ),
                  ),
                ],
              ] else
                Text(
                  'No deadline. Add money from your Savings whenever you can.',
                  style: GoogleFonts.dmSans(
                    color: colors.textSecondary,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
            ],
          ),
        ),

        GoalFitNote(
          goal: _preview,
          takenNow: _fromSavings == null ? 0 : _alreadySaved,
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
