import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../shared/widgets/formula_help.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/kasyaba_toast.dart';

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

/// Save per payday for [goal] on [profile]'s pay schedule.
double goalPerPayday(SavingsGoal goal, UserProfile? profile, {DateTime? on}) =>
    savePerPayday(
      goal,
      today: on ?? _today(),
      frequency: profile?.paydayFrequency,
      schedule: profile?.paydaySchedule,
    );

int goalPaydaysLeft(SavingsGoal goal, UserProfile? profile, {DateTime? on}) =>
    paydaysLeftForGoal(
      goal,
      today: on ?? _today(),
      frequency: profile?.paydayFrequency,
      schedule: profile?.paydaySchedule,
    );

/// One line about how the goal is saved for.
String goalPaceText(SavingsGoal goal, UserProfile? profile) {
  if (goal.remainingAmount <= 0) return 'Goal reached';
  if (goal.isFlexible) return 'Save when you can · no amount each pay';
  if (goal.status == GoalStatus.paused) {
    return 'Nothing is set aside for it from your safe-to-spend.';
  }
  if (goal.status == GoalStatus.skipThisPayday && goal.skipUntilDay != null) {
    return 'Skipped this pay · counted again on '
        '${DateFormat('MMM d').format(goal.skipUntilDay!)}';
  }
  final perPayday = CurrencyFormatter.format(goalPerPayday(goal, profile));
  final left = goalPaydaysLeft(goal, profile);
  return left == 0
      ? '$perPayday due now · the goal date has passed'
      : '$perPayday each pay · $left ${left == 1 ? 'pay' : 'pays'} left';
}

/// A grey "Paused" or "Skipped" tag for goals left out of safe-to-spend.
class GoalStatusTag extends StatelessWidget {
  final SavingsGoal goal;

  const GoalStatusTag({super.key, required this.goal});

  @override
  Widget build(BuildContext context) {
    final label = switch (goal.status) {
      GoalStatus.paused => 'Paused',
      GoalStatus.skipThisPayday => 'Skipped',
      GoalStatus.flexible => 'Save when I can',
      _ => null,
    };
    if (label == null && !goal.isFlexible) return const SizedBox.shrink();
    final colors = context.kColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: colors.textSecondary.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label ?? 'Save when I can',
        style: GoogleFonts.dmSans(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: colors.textSecondary,
        ),
      ),
    );
  }
}

/// "Keep saving for this goal" (on = Active). Turning it off asks whether to
/// skip this payday only or pause the goal; turning it on shows the new amount
/// per payday and offers to move the goal date.
class GoalCountSwitch extends ConsumerStatefulWidget {
  final SavingsGoal goal;

  const GoalCountSwitch({super.key, required this.goal});

  @override
  ConsumerState<GoalCountSwitch> createState() => _GoalCountSwitchState();
}

class _GoalCountSwitchState extends ConsumerState<GoalCountSwitch> {
  bool _isSaving = false;

  SavingsGoal get goal => widget.goal;

  bool get _isCounted =>
      goal.status == GoalStatus.active ||
      (goal.status == GoalStatus.skipThisPayday &&
          goal.skipUntilDay != null &&
          !_today().isBefore(goal.skipUntilDay!));

  Future<void> _save(GoalStatus status, {DateTime? targetDate}) async {
    setState(() => _isSaving = true);
    try {
      await ref
          .read(transactionMutatorProvider)
          .setGoalStatus(goal.id, status, targetDate: targetDate);
    } catch (e) {
      if (mounted) {
        KasyabaToast.showError(
          context,
          friendlyErrorMessage(e, fallback: 'Could not update the goal.'),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _turnOff() async {
    final choice = await showModalBottomSheet<GoalStatus>(
      context: context,
      backgroundColor: context.kColors.card,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Stop saving for ${goal.name}?',
                style: GoogleFonts.bricolageGrotesque(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: sheetContext.kColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Money you already saved stays saved.',
                style: GoogleFonts.dmSans(
                  fontSize: 14,
                  color: sheetContext.kColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                key: const ValueKey('goal-skip-payday'),
                title: const Text('Skip this time only'),
                subtitle: const Text('Saving starts again with your next pay.'),
                onTap: () =>
                    Navigator.of(sheetContext).pop(GoalStatus.skipThisPayday),
              ),
              ListTile(
                key: const ValueKey('goal-pause'),
                title: const Text('Pause until I turn it back on'),
                subtitle: const Text('Nothing is set aside for it from your safe-to-spend.'),
                onTap: () => Navigator.of(sheetContext).pop(GoalStatus.paused),
              ),
              TextButton(
                onPressed: () => Navigator.of(sheetContext).pop(),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice != null && mounted) await _save(choice);
  }

  Future<void> _turnOn() async {
    final profile = ref.read(userProfileProvider).valueOrNull;
    final target = goal.targetDay;
    final perPayday = CurrencyFormatter.format(goalPerPayday(goal, profile));
    final when = target == null
        ? ''
        : ' by ${DateFormat('MMM d').format(target)}';
    final move = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: dialogContext.kColors.card,
        title: const Text('Start saving again'),
        content: Text(
          'To reach ${CurrencyFormatter.format(goal.targetAmount)}$when you now need $perPayday each pay.',
          key: const ValueKey('goal-resume-amount'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Move date'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep date'),
          ),
        ],
      ),
    );
    if (move == null || !mounted) return;
    DateTime? newDate;
    if (move) {
      final today = _today();
      newDate = await showDatePicker(
        context: context,
        helpText: 'New goal date',
        initialDate: target != null && target.isAfter(today)
            ? target
            : DateTime(today.year, today.month + 1, today.day),
        firstDate: today.add(const Duration(days: 1)),
        lastDate: DateTime(today.year + 10),
        builder: (ctx, child) => Theme(
          data: kasyabaDatePickerTheme(ctx),
          child: child ?? const SizedBox.shrink(),
        ),
      );
      if (newDate == null || !mounted) return;
    }
    await _save(GoalStatus.active, targetDate: newDate);
  }

  @override
  Widget build(BuildContext context) {
    if (goal.isFlexible || goal.remainingAmount <= 0) {
      return const SizedBox.shrink();
    }
    final colors = context.kColors;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Keep saving for this goal',
                style: GoogleFonts.dmSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
              Text(
                _isCounted
                    ? 'On: set aside every pay'
                    : 'Off: not set aside right now',
                style: GoogleFonts.dmSans(
                  fontSize: 12.5,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        Formulas.goalPerPayday,
        Switch(
          key: ValueKey('goal-count-${goal.id}'),
          value: _isCounted,
          onChanged: _isSaving
              ? null
              : (on) {
                  AppHaptics.selectionClick();
                  on ? _turnOn() : _turnOff();
                },
        ),
      ],
    );
  }
}
