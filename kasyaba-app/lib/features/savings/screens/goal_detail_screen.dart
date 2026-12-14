import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../../core/utils/calendar_day.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/database/cache_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/percent.dart';
import '../../../shared/widgets/app_dialog.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/formula_examples.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../../shared/widgets/kasyaba_card.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../dashboard/widgets/dashboard_tokens.dart';
import '../providers/started_goals.dart';
import '../widgets/goal_bought.dart';
import '../widgets/goal_deposit_sheet.dart';
import '../widgets/goal_fit_note.dart';
import '../widgets/goal_reserve_controls.dart';

/// ─────────────────────────────────────────────────────────────
///  Goal Detail Screen (Figma Node 42:6692 — "tap a goal")
/// ─────────────────────────────────────────────────────────────
class GoalDetailScreen extends ConsumerStatefulWidget {
  final String goalId;
  final SavingsGoal? initialGoal;

  const GoalDetailScreen({super.key, required this.goalId, this.initialGoal});

  @override
  ConsumerState<GoalDetailScreen> createState() => _GoalDetailScreenState();
}

class _GoalDetailScreenState extends ConsumerState<GoalDetailScreen> {
  bool _isDeleting = false;

  SavingsGoal? _findGoal(List<SavingsGoal> goals) {
    for (final goal in goals) {
      if (goal.id == widget.goalId) return goal;
    }
    return null;
  }

  Future<void> _handleDelete(SavingsGoal goal) async {
    if (!ref.read(isOnlineProvider)) {
      KasyabaToast.showInfo(
        context,
        'Deleting a goal needs an internet connection.',
      );
      return;
    }
    final confirmed = await showKasyabaConfirmDialog(
      context,
      title: 'Delete ${goal.name}?',
      message: goal.status == GoalStatus.completed
          ? 'This will delete the goal and its deposit history. Your Savings stays as it is.'
          : 'This will delete the goal and its deposit history. The money stays in your Savings. It does not go back to Personal spending.',
      confirmLabel: 'Delete',
      destructive: true,
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isDeleting = true);
    try {
      AppHaptics.mediumImpact();
      await ref.read(budgetRepositoryProvider).deleteGoal(widget.goalId);
      if (mounted) {
        KasyabaToast.showSuccess(
          context,
          'Goal deleted',
          subtitle: '${goal.name} was removed.',
        );
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/goals');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isDeleting = false);
        KasyabaToast.showError(
          context,
          friendlyErrorMessage(
            e,
            fallback: 'Could not delete goal. Please try again.',
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.paddingOf(context).top;
    final goalsAsync = ref.watch(goalsProvider);
    final detailAsync = ref.watch(goalDetailProvider(widget.goalId));
    final isOnline = ref.watch(isOnlineProvider);

    final goalsValue = goalsAsync.valueOrNull;
    final SavingsGoal? goal = goalsValue != null
        ? _findGoal(goalsValue)
        : widget.initialGoal;

    final Widget content;
    if (goal == null) {
      if (goalsAsync.hasError) {
        content = KasyabaErrorCard(
          message: friendlyErrorMessage(
            goalsAsync.error,
            fallback: 'Could not load this goal.',
          ),
          onRetry: () => ref.invalidate(goalsProvider),
        );
      } else if (goalsValue != null) {
        content = const KasyabaErrorCard(message: 'Goal not found');
      } else {
        content = const KasyabaLoadingSkeleton(lines: 4);
      }
    } else {
      content = _buildGoalContent(goal, detailAsync, isOnline);
    }

    return Scaffold(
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
                _buildHeader(goal?.name ?? 'Goal'),
                const SizedBox(height: 10),
                if (!isOnline) ...[
                  const OfflineStatusBadge(
                    snapshotKey: CacheService.snapshotKeyGoals,
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 10),
                content,
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(String title) {
    return Row(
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
              border: Border.all(color: context.kColors.cardBorder),
            ),
            child: Icon(
              Icons.arrow_back_rounded,
              color: context.kColors.textPrimary,
              size: 22,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            title,
            style: GoogleFonts.bricolageGrotesque(
              color: context.kColors.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGoalContent(
    SavingsGoal goal,
    AsyncValue<Map<String, dynamic>> detailAsync,
    bool isOnline,
  ) {
    final remaining = (goal.targetAmount - goal.currentAmount).clamp(
      0.0,
      double.infinity,
    );
    final percent = goal.targetAmount > 0
        ? percentDone(goal.currentAmount, goal.targetAmount)
        : 0;
    // A new goal shows only "Start saving" until that is tapped.
    final started = goalHasStarted(goal, ref.watch(startedGoalsProvider));
    final splitConfigured =
        ref.watch(allocationProvider).valueOrNull?.isConfigured ?? false;

    DateTime? targetDateTime;
    if (goal.targetDate != null) {
      targetDateTime = DateTime.tryParse(goal.targetDate!);
    }
    final targetDateStr = targetDateTime != null
        ? DateFormat('MMM d, yyyy').format(targetDateTime)
        : 'No target date';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Goal Progress Hero Card (Node 11:1902) ──────────────
        KasyabaCard(
          variant: KasyabaCardVariant.hero,
          padding: const EdgeInsets.all(21),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!started) ...[
                Text(
                  CurrencyFormatter.format(goal.targetAmount),
                  style: GoogleFonts.bricolageGrotesque(
                    color: context.kColors.textPrimary,
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'goal. Tap Start saving when you are ready.',
                  key: const ValueKey('goal-not-started'),
                  style: GoogleFonts.dmSans(
                    color: context.kColors.textSecondary,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (started) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      CurrencyFormatter.format(goal.currentAmount),
                      style: GoogleFonts.bricolageGrotesque(
                        color: context.kColors.textPrimary,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$percent%',
                          style: GoogleFonts.bricolageGrotesque(
                            color: context.kColors.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        FormulaExamples.goalProgress(
                          goal.currentAmount,
                          goal.targetAmount,
                          percent,
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'of ${CurrencyFormatter.format(goal.targetAmount)} target',
                  style: GoogleFonts.dmSans(
                    color: context.kColors.textSecondary,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 14),

                // Progress bar
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    height: 8,
                    width: double.infinity,
                    color: context.kColors.icon.withValues(alpha: 0.2),
                    alignment: Alignment.centerLeft,
                    // Fills up to the percentage, and moves when it changes.
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(
                        begin: 0,
                        end: goal.progress.clamp(0.0, 1.0),
                      ),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 700),
                      curve: Curves.easeOutCubic,
                      builder: (context, filled, _) => FractionallySizedBox(
                        widthFactor: filled,
                        // Without this the fill is drawn with no height.
                        heightFactor: 1,
                        child: ColoredBox(
                          key: const ValueKey('goal-progress-fill'),
                          color: context.kColors.success,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              Row(
                children: [
                  Flexible(
                    child: Text(
                      goal.isFlexible ? 'No deadline' : targetDateStr,
                      style: GoogleFonts.dmSans(
                        color: context.kColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (goal.isPausedOrSkipped || goal.isFlexible) ...[
                    const SizedBox(width: 8),
                    GoalStatusTag(goal: goal),
                  ],
                ],
              ),
              if (goal.status == GoalStatus.completed || remaining <= 0) ...[
                const SizedBox(height: 4),
                Text(
                  goal.status == GoalStatus.completed
                      ? 'Goal achieved'
                      : 'Goal reached',
                  style: GoogleFonts.dmSans(
                    color: context.kColors.textSecondary,
                    fontSize: 14,
                  ),
                ),
              ],
              if (goal.status != GoalStatus.completed &&
                  !goal.isFlexible &&
                  remaining > 0) ...[
                const SizedBox(height: 8),
                GoalCountSwitch(goal: goal),
              ],
            ],
          ),
        ),
        const SizedBox(height: 22),
        if (goal.status != GoalStatus.completed) ...[
          // ── Details Section Header (Node 11:1915) ────────────────
          Text(
            'Details',
            style: GoogleFonts.bricolageGrotesque(
              color: context.kColors.textPrimary,
              fontSize: 19,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),

          // ── Details Card (Node 11:1917) ──────────────────────────
          KasyabaCard(
            padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 13),
            child: Column(
              children: [
                _DetailRow(
                  label: 'Goal price',
                  value: CurrencyFormatter.format(goal.targetAmount),
                ),
                Divider(color: context.kColors.divider, height: 16),
                _DetailRow(
                  label: 'Saved so far',
                  value: CurrencyFormatter.format(goal.currentAmount),
                ),
                Divider(color: context.kColors.divider, height: 16),
                _DetailRow(
                  label: 'Still needed',
                  help: FormulaExamples.goalRemaining(
                    goal.targetAmount,
                    goal.currentAmount,
                  ),
                  value: CurrencyFormatter.format(remaining),
                ),
                Divider(color: context.kColors.divider, height: 16),
                _DetailRow(
                  label: 'Buy it by',
                  value: goal.isFlexible ? 'No deadline' : targetDateStr,
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          if (remaining > 0) ...[
            Text(
              'Tips',
              style: GoogleFonts.bricolageGrotesque(
                color: context.kColors.textPrimary,
                fontSize: 19,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            _TipsCard(goal: goal),
            GoalFitNote(goal: goal),
            const SizedBox(height: 22),
          ],
        ],

        // ── Deposits Section Header (Node 11:1939) ───────────────
        if (started) ...[
          Text(
            'Deposits',
            style: GoogleFonts.bricolageGrotesque(
              color: context.kColors.textPrimary,
              fontSize: 19,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),

          // ── Deposits Card (Node 11:1941) ─────────────────────────
          _buildDeposits(detailAsync),
          const SizedBox(height: 24),
        ],

        if (goal.status == GoalStatus.completed) ...[
          Text(
            'Goal achieved. Your Savings were not changed.',
            key: const ValueKey('goal-bought-note'),
            textAlign: TextAlign.center,
            style: GoogleFonts.dmSans(
              fontSize: 14,
              color: context.kColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
        ] else if (!started) ...[
          PillButton(
            key: const ValueKey('goal-start-saving'),
            label: 'Start saving',
            onPressed: () {
              AppHaptics.selectionClick();
              ref.read(startedGoalsProvider.notifier).start(goal.id);
            },
          ),
          const SizedBox(height: 12),
        ] else ...[
          // ── Action Button 1: Deposit (Node 11:1947) ──────────────
          // A goal that is fully saved has nothing left to deposit, only to
          // mark as achieved.
          if (remaining > 0 || !splitConfigured) ...[
            PillButton(
              label: 'Deposit',
              onPressed: () {
                AppHaptics.selectionClick();
                showGoalDepositSheet(context, goal);
              },
            ),
            const SizedBox(height: 12),
          ],
          if (splitConfigured && remaining <= 0) ...[
            Text(
              'You have saved enough. Got it? Tap Goal Achieved to mark it '
              'done. Nothing is recorded in Activity and your Savings do not '
              'change.',
              key: const ValueKey('goal-reached-note'),
              textAlign: TextAlign.center,
              style: GoogleFonts.dmSans(
                fontSize: 14,
                height: 1.4,
                color: context.kColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (splitConfigured) ...[
            PillButton(
              key: const ValueKey('goal-bought'),
              label: 'Goal Achieved',
              variant: remaining > 0
                  ? PillButtonVariant.secondary
                  : PillButtonVariant.primary,
              onPressed: isOnline
                  ? () => markGoalAchieved(context, ref, goal)
                  : null,
            ),
            const SizedBox(height: 12),
          ],
        ],

        if (!isOnline) ...[
          const NeedsInternetNotice(
            message:
                'Editing or deleting a goal needs an internet connection. Deposits still save on this device.',
          ),
          const SizedBox(height: 12),
        ],

        // ── Action Button 2: Edit goal (Node 11:1949) ────────────
        if (goal.status != GoalStatus.completed)
          PillButton(
            label: 'Edit goal',
            variant: PillButtonVariant.secondary,
            onPressed: isOnline
                ? () {
                    AppHaptics.selectionClick();
                    context.push('/goals/new', extra: goal);
                  }
                : null,
          ),
        const SizedBox(height: 8),

        // ── Action Button 3: Delete goal (Node 11:1951) ──────────
        Center(
          child: TextButton(
            onPressed: (!isOnline || _isDeleting)
                ? null
                : () => _handleDelete(goal),
            child: _isDeleting
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: context.kColors.danger,
                    ),
                  )
                : Text(
                    'Delete goal',
                    style: GoogleFonts.dmSans(
                      color: context.kColors.danger,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildDeposits(AsyncValue<Map<String, dynamic>> detailAsync) {
    if (detailAsync.isLoading) {
      return const KasyabaLoadingSkeleton(lines: 2);
    }

    if (detailAsync.hasError) {
      return KasyabaErrorCard(
        message: friendlyErrorMessage(
          detailAsync.error,
          fallback: 'Could not load deposits.',
        ),
        onRetry: () => ref.invalidate(goalDetailProvider(widget.goalId)),
      );
    }

    final detailData = detailAsync.valueOrNull;
    final contributionsList =
        detailData != null && detailData['contributions'] is List
        ? detailData['contributions'] as List<dynamic>
        : const <dynamic>[];

    if (contributionsList.isEmpty) {
      return KasyabaCard(
        padding: EdgeInsets.zero,
        child: KasyabaEmptyState(
          icon: Icons.savings_outlined,
          title: 'No deposits yet',
          message: 'Deposits toward this goal will appear here.',
        ),
      );
    }

    return KasyabaCard(
      padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 12),
      child: Column(
        children: contributionsList.asMap().entries.map((entry) {
          final idx = entry.key;
          final item = entry.value as Map<String, dynamic>;
          final amount =
              double.tryParse(item['amount']?.toString() ?? '0') ?? 0.0;
          final dateRaw = item['contributedAt']?.toString();
          final dt = calendarDay(dateRaw);
          final account = item['account'];
          final fromName = account is Map ? account['name']?.toString() : null;
          final dateFmt = dt != null
              ? DateFormat('MMM d, yyyy').format(dt)
              : 'Unknown date';

          return Column(
            children: [
              if (idx > 0) Divider(color: context.kColors.divider, height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dateFmt,
                          style: GoogleFonts.dmSans(
                            color: context.kColors.textSecondary,
                            fontSize: 15,
                          ),
                        ),
                        if (fromName != null)
                          Text(
                            'From $fromName',
                            key: const ValueKey('deposit-from'),
                            style: GoogleFonts.dmSans(
                              color: context.kColors.textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    CurrencyFormatter.withSign('+', amount),
                    style: GoogleFonts.dmSans(
                      color: context.kColors.success,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ],
          );
        }).toList(),
      ),
    );
  }
}

/// What to save each pay and how many pays are left, apart from the details.
class _TipsCard extends ConsumerWidget {
  final SavingsGoal goal;

  const _TipsCard({required this.goal});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final perPay = goalPerPayday(goal, profile);
    final pays = goalPaydaysLeft(goal, profile);
    final until = goal.skipUntilDay;
    final remaining = goal.remainingAmount;

    Widget tip(IconData icon, String text, {Widget? help}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 20, color: context.kColors.textSecondary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: GoogleFonts.dmSans(
                color: context.kColors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
          ),
          ?help,
        ],
      ),
    );

    final List<Widget> tips;
    if (goal.isFlexible) {
      tips = [
        tip(
          Icons.lightbulb_outline_rounded,
          'Save when you can. This goal has no set amount each pay.',
        ),
      ];
    } else if (goal.status == GoalStatus.paused) {
      tips = [
        tip(
          Icons.lightbulb_outline_rounded,
          'Saving is paused. Turn it on to see what to save each pay.',
        ),
      ];
    } else if (goal.status == GoalStatus.skipThisPayday &&
        until != null &&
        DateTime.now().isBefore(until)) {
      tips = [
        tip(
          Icons.lightbulb_outline_rounded,
          'This pay is skipped. Saving counts again on '
          '${DateFormat('MMM d').format(until)}.',
        ),
      ];
    } else if (pays == 0) {
      tips = [
        tip(
          Icons.lightbulb_outline_rounded,
          'No pay is left before your date. '
          '${CurrencyFormatter.format(remaining)} is still needed.',
        ),
      ];
    } else {
      tips = [
        tip(
          Icons.lightbulb_outline_rounded,
          'Save ${CurrencyFormatter.format(perPay)} each pay.',
          help: FormulaExamples.goalPerPayday(
            remaining: remaining,
            paysLeft: pays,
            perPayday: perPay,
          ),
        ),
        tip(
          Icons.event_available_outlined,
          '$pays more ${pays == 1 ? 'pay' : 'pays'} and your goal is complete.',
          help: FormulaExamples.paysLeft(pays, goal.targetDay),
        ),
      ];
    }

    return KasyabaCard(
      key: const ValueKey('goal-tips'),
      padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 11),
      child: Column(children: tips),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  final Widget? help;

  const _DetailRow({required this.label, required this.value, this.help});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: GoogleFonts.dmSans(
                  color: context.kColors.textSecondary,
                  fontSize: 15,
                ),
              ),
              ?help,
            ],
          ),
          Text(
            value,
            style: GoogleFonts.dmSans(
              color: context.kColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
