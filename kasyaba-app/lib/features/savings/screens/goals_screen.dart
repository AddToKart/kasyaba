import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/database/cache_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../../shared/widgets/kasyaba_card.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../../shared/widgets/part_note.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../dashboard/widgets/dashboard_tokens.dart';
import '../providers/started_goals.dart';
import '../widgets/goal_bought.dart';
import '../widgets/goal_deposit_sheet.dart';
import '../widgets/goal_reserve_controls.dart';

/// ─────────────────────────────────────────────────────────────
///  Goals Screen (Figma Node 42:6585)
/// ─────────────────────────────────────────────────────────────
class GoalsScreen extends ConsumerWidget {
  /// True inside the Plan tab, which supplies the header and background.
  final bool embedded;

  const GoalsScreen({super.key, this.embedded = false});

  Widget _buildGoalIcon(BuildContext context, String name) {
    final lower = name.toLowerCase();
    String? assetPath;
    if (lower.contains('gadget') ||
        lower.contains('phone') ||
        lower.contains('laptop') ||
        lower.contains('tech') ||
        lower.contains('device')) {
      assetPath = 'assets/images/goal_gadget.svg';
    } else if (lower.contains('vacation') ||
        lower.contains('trip') ||
        lower.contains('travel') ||
        lower.contains('holiday') ||
        lower.contains('flight')) {
      assetPath = 'assets/images/goal_vacation.svg';
    } else if (lower.contains('shield') || lower.contains('medical')) {
      assetPath = 'assets/images/goal_emergency.svg';
    }

    if (assetPath != null) {
      return SvgPicture.asset(
        assetPath,
        width: 22,
        height: 22,
        colorFilter: ColorFilter.mode(
          context.kColors.textPrimary,
          BlendMode.srcIn,
        ),
      );
    }

    return Icon(
      Icons.savings_outlined,
      size: 22,
      color: context.kColors.textPrimary,
    );
  }

  String _formatTargetDate(String? raw) {
    if (raw == null) return 'Flexible timeline';
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    return DateFormat('MMM d, yyyy').format(parsed);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goalsAsync = ref.watch(goalsProvider);
    final isOnline = ref.watch(isOnlineProvider);
    final startedGoals = ref.watch(startedGoalsProvider);
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final splitConfigured =
        ref.watch(allocationProvider).valueOrNull?.isConfigured ?? false;

    return Scaffold(
      backgroundColor: embedded ? Colors.transparent : context.kColors.canvas,
      body: KasyabaBackground(
        gradient: embedded
            ? const LinearGradient(
                colors: [Colors.transparent, Colors.transparent],
              )
            : null,
        child: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            color: context.kColors.success,
            backgroundColor: context.kColors.card,
            onRefresh: () async {
              ref.invalidate(goalsProvider);
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: EdgeInsets.fromLTRB(
                20,
                embedded ? 8 : 24,
                20,
                DashboardTokens.dockClearance,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ─── Header: Goals & Add Button (Figma Node 11:1981) ───
                  if (!embedded) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Goals',
                          style: GoogleFonts.bricolageGrotesque(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            color: context.kColors.textPrimary,
                          ),
                        ),
                        SpringTouch(
                          scaleDown: 0.88,
                          onTap: isOnline
                              ? () {
                                  AppHaptics.lightImpact();
                                  context.push('/goals/new');
                                }
                              : null,
                          child: Opacity(
                            opacity: isOnline ? 1 : 0.5,
                            child: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: context.kColors.primaryButton,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: SvgPicture.asset(
                                'assets/images/goal_plus.svg',
                                width: 22,
                                height: 22,
                                colorFilter: ColorFilter.mode(
                                  context.kColors.onPrimaryButton,
                                  BlendMode.srcIn,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (!isOnline) ...[
                    const OfflineStatusBadge(
                      snapshotKey: CacheService.snapshotKeyGoals,
                    ),
                    const SizedBox(height: 10),
                    const NeedsInternetNotice(
                      message:
                          'Creating, editing, or deleting goals needs an internet connection. Deposits still save on this device.',
                    ),
                    const SizedBox(height: 4),
                  ],
                  // Inside Plan there is no + above, so adding lives here.
                  if (embedded) ...[
                    PillButton(
                      key: const ValueKey('add-goal'),
                      label: 'Add a goal',
                      icon: Icons.add_rounded,
                      variant: PillButtonVariant.secondary,
                      onPressed: isOnline
                          ? () {
                              AppHaptics.lightImpact();
                              context.push('/goals/new');
                            }
                          : null,
                    ),
                    const SizedBox(height: 4),
                  ],
                  const SizedBox(height: 14),
                  const PartNote.goals(),

                  goalsAsync.when(
                    loading: () => const Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        KasyabaLoadingSkeleton(lines: 3),
                        SizedBox(height: 14),
                        KasyabaLoadingSkeleton(lines: 2),
                        SizedBox(height: 14),
                        KasyabaLoadingSkeleton(lines: 2),
                      ],
                    ),
                    error: (err, _) => KasyabaErrorCard(
                      message: friendlyErrorMessage(
                        err,
                        fallback: 'Could not load your goals.',
                      ),
                      onRetry: () => ref.invalidate(goalsProvider),
                    ),
                    data: (goals) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // ─── Empty state if no goals ───
                          if (goals.isEmpty)
                            const KasyabaEmptyState(
                              icon: Icons.savings_outlined,
                              title: 'No savings goals yet',
                              message:
                                  'Set a savings goal and track your progress as you save.',
                            ),

                          // ─── Goals Cards (Figma Nodes 11:1995, 11:2017, 11:2040) ───
                          ...goals.asMap().entries.map((entry) {
                            final i = entry.key;
                            final goal = entry.value;
                            final isBought =
                                goal.status == GoalStatus.completed;
                            // A new goal shows only "Start saving".
                            final started = goalHasStarted(goal, startedGoals);
                            final fullySaved =
                                !isBought && goal.remainingAmount <= 0;
                            final progress = isBought ? 1.0 : goal.progress;
                            final dateText = goal.isFlexible
                                ? 'No deadline'
                                : _formatTargetDate(goal.targetDate);
                            final reached = isBought
                                ? 'Goal achieved'
                                : goal.remainingAmount <= 0
                                ? 'Goal reached'
                                : null;
                            final isLeftOut =
                                goal.isPausedOrSkipped || goal.isFlexible;

                            return FadeSlideEntrance.staggered(
                              index: 1 + i,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 14),
                                child: KasyabaCard(
                                  padding: const EdgeInsets.all(19),
                                  onTap: () {
                                    AppHaptics.lightImpact();
                                    context.push(
                                      '/goals/${goal.id}',
                                      extra: goal,
                                    );
                                  },
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      // Row 1: Squircle Icon + Title + Percent
                                      Row(
                                        children: [
                                          Container(
                                            width: 48,
                                            height: 48,
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(23),
                                              border: Border.all(
                                                color: context
                                                    .kColors
                                                    .cardBorderStrong,
                                                width: 1,
                                              ),
                                            ),
                                            alignment: Alignment.center,
                                            child: _buildGoalIcon(
                                              context,
                                              goal.category ?? goal.name,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Flexible(
                                                      child: Text(
                                                        goal.name,
                                                        style:
                                                            GoogleFonts.dmSans(
                                                              fontSize: 18,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              color: context
                                                                  .kColors
                                                                  .textPrimary,
                                                            ),
                                                      ),
                                                    ),
                                                    if (!started &&
                                                        !isBought) ...[
                                                      const SizedBox(width: 8),
                                                      _NewGoalTag(
                                                        key: ValueKey(
                                                          'new-goal-tag-${goal.id}',
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  started
                                                      ? '${CurrencyFormatter.format(goal.currentAmount)} saved of ${CurrencyFormatter.format(goal.targetAmount)}'
                                                      : 'Goal ${CurrencyFormatter.format(goal.targetAmount)}'
                                                            '${goal.isFlexible ? '' : ' by ${_formatTargetDate(goal.targetDate)}'}',
                                                  style: GoogleFonts.dmSans(
                                                    fontSize: 14,
                                                    color: context
                                                        .kColors
                                                        .textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),

                                      if (started) ...[
                                        // 8px progress bar
                                        Container(
                                          height: 8,
                                          decoration: BoxDecoration(
                                            color: context.kColors.icon
                                                .withValues(alpha: 0.2),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                          child: LayoutBuilder(
                                            builder: (context, constraints) {
                                              final fillWidth =
                                                  constraints.maxWidth *
                                                  progress;
                                              return Align(
                                                alignment: Alignment.centerLeft,
                                                child: AnimatedContainer(
                                                  duration: AppMotion.bouncy,
                                                  curve: Curves.easeOutCubic,
                                                  width: fillWidth,
                                                  decoration: BoxDecoration(
                                                    color:
                                                        context.kColors.success,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          4,
                                                        ),
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                      ],
                                      // A new goal: what to save, then one button.
                                      if (!started && !isBought) ...[
                                        _NewGoalFooter(
                                          goal: goal,
                                          profile: profile,
                                          onStart: () {
                                            AppHaptics.lightImpact();
                                            ref
                                                .read(
                                                  startedGoalsProvider.notifier,
                                                )
                                                .start(goal.id);
                                          },
                                        ),
                                      ] else
                                        // Row 2: Status & Need / Deposit button
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.center,
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Flexible(
                                                        child: Text(
                                                          dateText,
                                                          style: GoogleFonts.dmSans(
                                                            fontSize: 14,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: context
                                                                .kColors
                                                                .textSecondary,
                                                          ),
                                                        ),
                                                      ),
                                                      if (isLeftOut) ...[
                                                        const SizedBox(
                                                          width: 8,
                                                        ),
                                                        GoalStatusTag(
                                                          goal: goal,
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                  if (reached != null)
                                                    Text(
                                                      reached,
                                                      style: GoogleFonts.dmSans(
                                                        fontSize: 13,
                                                        color: context
                                                            .kColors
                                                            .textSecondary,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            // Deposit button (Figma Node 11:2015)
                                            if (!isBought)
                                              PillButton(
                                                key: ValueKey(
                                                  !started
                                                      ? 'start-saving-${goal.id}'
                                                      : fullySaved &&
                                                            splitConfigured
                                                      ? 'goal-achieved-${goal.id}'
                                                      : 'deposit-${goal.id}',
                                                ),
                                                label: !started
                                                    ? 'Start saving'
                                                    : fullySaved &&
                                                          splitConfigured
                                                    ? 'Goal achieved'
                                                    : 'Deposit',
                                                variant: !started
                                                    ? PillButtonVariant.primary
                                                    : PillButtonVariant
                                                          .secondary,
                                                height: 46,
                                                expand: false,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 19,
                                                    ),
                                                borderRadius: 22,
                                                fontSize: 14,
                                                onPressed: () {
                                                  AppHaptics.lightImpact();
                                                  if (!started) {
                                                    ref
                                                        .read(
                                                          startedGoalsProvider
                                                              .notifier,
                                                        )
                                                        .start(goal.id);
                                                  } else if (fullySaved &&
                                                      splitConfigured) {
                                                    if (isOnline) {
                                                      markGoalAchieved(
                                                        context,
                                                        ref,
                                                        goal,
                                                      );
                                                    }
                                                  } else {
                                                    GoalDepositSheet.show(
                                                      context,
                                                      goal,
                                                    );
                                                  }
                                                },
                                              ),
                                          ],
                                        ),
                                      if (started &&
                                          !isBought &&
                                          !goal.isFlexible &&
                                          goal.remainingAmount > 0) ...[
                                        const SizedBox(height: 6),
                                        GoalCountSwitch(goal: goal),
                                      ],
                                      if (started &&
                                          fullySaved &&
                                          splitConfigured) ...[
                                        const SizedBox(height: 8),
                                        Text(
                                          'You have saved enough. Got it? Tap '
                                          'Goal achieved to mark it done. '
                                          'Nothing is recorded in Activity and '
                                          'your Savings do not change.',
                                          key: ValueKey(
                                            'goal-reached-note-${goal.id}',
                                          ),
                                          style: GoogleFonts.dmSans(
                                            fontSize: 13,
                                            height: 1.4,
                                            color:
                                                context.kColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                      );
                    },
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

/// The small "New" tag on a goal that has not been started.
class _NewGoalTag extends StatelessWidget {
  const _NewGoalTag({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: colors.success.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        'New',
        style: GoogleFonts.dmSans(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: colors.success,
        ),
      ),
    );
  }
}

/// Under a new goal: how much to save, and the Start saving button.
class _NewGoalFooter extends StatelessWidget {
  final SavingsGoal goal;
  final UserProfile? profile;
  final VoidCallback onStart;

  const _NewGoalFooter({
    required this.goal,
    required this.profile,
    required this.onStart,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final base = GoogleFonts.dmSans(
      fontSize: 14,
      height: 1.4,
      color: colors.textSecondary,
    );
    final pays = goalPaydaysLeft(goal, profile);
    final perPay = goalPerPayday(goal, profile);
    final monthly =
        profile?.paydayFrequency == null ||
        profile?.paydayFrequency == 'monthly';

    final Widget message;
    if (goal.isFlexible) {
      message = Text('Save when you can.', style: base);
    } else if (pays == 0) {
      message = Text(
        'No pay is left before your date. '
        '${CurrencyFormatter.format(goal.remainingAmount)} is still needed.',
        style: base,
      );
    } else {
      message = Text.rich(
        TextSpan(
          style: base,
          children: [
            const TextSpan(text: 'Save about '),
            TextSpan(
              text:
                  '${CurrencyFormatter.format(perPay)} '
                  '${monthly ? 'a month' : 'each pay'}',
              style: base.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            const TextSpan(text: ' to reach it on time.'),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        message,
        const SizedBox(height: 12),
        PillButton(
          key: ValueKey('start-saving-${goal.id}'),
          label: 'Start saving',
          height: 46,
          borderRadius: 22,
          fontSize: 14,
          onPressed: onStart,
        ),
      ],
    );
  }
}
