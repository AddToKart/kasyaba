import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../app/theme/kasyaba_tokens.dart';
import '../../../core/notifications/notification_preferences.dart';
import '../../../core/providers/api_providers.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/figma_toggle_switch.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/motion_components.dart';

class NotificationSettingsScreen extends ConsumerWidget {
  const NotificationSettingsScreen({super.key});

  String _formatTimeOfDay(TimeOfDay time) {
    final hour = time.hourOfPeriod == 0 ? 12 : time.hourOfPeriod;
    final minute = time.minute.toString().padLeft(2, '0');
    final period = time.period == DayPeriod.am ? 'AM' : 'PM';
    return '$hour:$minute $period';
  }

  /// "the 30th", "the 15th and 30th".
  static String daysOfMonthLabel(List<int> days) {
    String ordinal(int d) {
      final suffix = (d % 100 >= 11 && d % 100 <= 13)
          ? 'th'
          : switch (d % 10) {
              1 => 'st',
              2 => 'nd',
              3 => 'rd',
              _ => 'th',
            };
      return '$d$suffix';
    }

    final parts = days.map(ordinal).toList();
    if (parts.length == 1) return 'the ${parts.first}';
    return 'the ${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
  }

  String _daysOfMonthLabel(List<int> days) => daysOfMonthLabel(days);

  String _daysLabel(int days) {
    return days == 1 ? '1 day before' : '$days days before';
  }

  Future<void> _pickReminderTime(
    BuildContext context,
    WidgetRef ref,
    NotificationPreferences preferences,
  ) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: preferences.reminderTime,
      builder: (ctx, child) => Theme(
        data: kasyabaDatePickerTheme(ctx),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked != null) {
      ref
          .read(notificationPreferencesProvider.notifier)
          .setReminderTime(picked);
    }
  }

  Future<void> _pickPaydayDays(
    BuildContext context,
    WidgetRef ref,
    NotificationPreferences preferences,
  ) async {
    final picked = await showKasyabaSheet<List<int>>(
      context: context,
      builder: (_) => _PaydayDaysSheet(initial: preferences.paydayReminderDays),
    );
    if (picked == null) return;
    ref
        .read(notificationPreferencesProvider.notifier)
        .setPaydayReminderDays(picked);
  }

  void _cycleDaysBefore(WidgetRef ref, int currentDays) {
    const options = [1, 2, 3, 5, 7];
    final currentIndex = options.indexOf(currentDays);
    final nextIndex = (currentIndex + 1) % options.length;
    ref
        .read(notificationPreferencesProvider.notifier)
        .setRemindDaysBefore(options[nextIndex]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = ref.watch(notificationPreferencesProvider);
    final profileAsync = ref.watch(userProfileProvider);
    final paydaySchedule = profileAsync.valueOrNull?.paydaySchedule;
    final notifier = ref.read(notificationPreferencesProvider.notifier);

    return Scaffold(
      backgroundColor: context.kColors.canvas,
      body: Container(
        decoration: BoxDecoration(gradient: context.kColors.backgroundGradient),
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              20,
              16,
              20,
              KasyabaTokens.dockClearance,
            ),
            children: [
              FadeSlideEntrance.staggered(
                index: 0,
                child: Row(
                  children: [
                    SpringTouch(
                      onTap: () => context.pop(),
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
                    Text(
                      'Notifications',
                      style: GoogleFonts.bricolageGrotesque(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: context.kColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              FadeSlideEntrance.staggered(
                index: 1,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 19,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: context.kColors.card,
                    borderRadius: BorderRadius.circular(
                      KasyabaTokens.radiusCard,
                    ),
                    border: Border.all(
                      color: context.kColors.cardBorder,
                      width: 1,
                    ),
                  ),
                  child: Column(
                    children: [
                      _ToggleRow(
                        title: 'Bill reminders',
                        subtitle: 'Before each bill is due',
                        value: preferences.billReminders,
                        onChanged: notifier.setBillReminders,
                      ),
                      if (preferences.billReminders)
                        SpringTouch(
                          onTap: () => _cycleDaysBefore(
                            ref,
                            preferences.remindDaysBefore,
                          ),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Row(
                              children: [
                                Text(
                                  'Remind me ',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w400,
                                    color: context.kColors.textSecondary,
                                  ),
                                ),
                                Text(
                                  _daysLabel(preferences.remindDaysBefore),
                                  style: GoogleFonts.dmSans(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: context.kColors.textPrimary,
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Container(height: 1, color: context.kColors.divider),
                      _ToggleRow(
                        title: 'Pay reminder',
                        subtitle: paydaySchedule == null
                            ? 'On the days you get paid'
                            : 'On the $paydaySchedule',
                        value: preferences.paydayReminder,
                        onChanged: notifier.setPaydayReminder,
                      ),
                      if (preferences.paydayReminder)
                        SpringTouch(
                          key: const ValueKey('payday-days-row'),
                          onTap: () =>
                              _pickPaydayDays(context, ref, preferences),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Row(
                              children: [
                                Text(
                                  'Ask me on ',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 14,
                                    color: context.kColors.textSecondary,
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    preferences.paydayReminderDays.isEmpty
                                        ? 'my pay schedule'
                                        : _daysOfMonthLabel(
                                            preferences.paydayReminderDays,
                                          ),
                                    style: GoogleFonts.dmSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: context.kColors.textPrimary,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FadeSlideEntrance.staggered(
                index: 2,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 19,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: context.kColors.card,
                    borderRadius: BorderRadius.circular(
                      KasyabaTokens.radiusCard,
                    ),
                    border: Border.all(
                      color: context.kColors.cardBorder,
                      width: 1,
                    ),
                  ),
                  child: Column(
                    children: [
                      _ToggleRow(
                        title: 'Goal milestones',
                        subtitle: 'Progress at 25%, 50%, 75% and delays',
                        value: preferences.goalMilestones,
                        onChanged: notifier.setGoalMilestones,
                      ),
                      Container(height: 1, color: context.kColors.divider),
                      _ToggleRow(
                        title: 'Weekly summary',
                        subtitle: 'Every Sunday evening',
                        value: preferences.weeklySummary,
                        onChanged: notifier.setWeeklySummary,
                      ),
                      Container(height: 1, color: context.kColors.divider),
                      _ToggleRow(
                        title: 'Daily spending check',
                        subtitle: '"Ano ang ginastos mo today?" at 8:00 PM',
                        value: preferences.dailySpendingReminder,
                        onChanged: notifier.setDailySpendingReminder,
                      ),
                      Container(height: 1, color: context.kColors.divider),
                      _ToggleRow(
                        title: 'Savings prompt',
                        subtitle: '"Do you want to save money?" on Wednesdays',
                        value: preferences.savingsPrompt,
                        onChanged: notifier.setSavingsPrompt,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FadeSlideEntrance.staggered(
                index: 3,
                child: SpringTouch(
                  onTap: () => _pickReminderTime(context, ref, preferences),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 21,
                      vertical: 18.5,
                    ),
                    decoration: BoxDecoration(
                      color: context.kColors.card,
                      borderRadius: BorderRadius.circular(
                        KasyabaTokens.radiusCard,
                      ),
                      border: Border.all(
                        color: context.kColors.cardBorder,
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 96,
                          child: Text(
                            'Time',
                            style: GoogleFonts.dmSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w400,
                              color: context.kColors.textSecondary,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            _formatTimeOfDay(preferences.reminderTime),
                            style: GoogleFonts.dmSans(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: context.kColors.textPrimary,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.access_time_rounded,
                          color: context.kColors.textSecondary,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FadeSlideEntrance.staggered(
                index: 4,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    'Reminders are scheduled on your device, so they work offline.',
                    style: GoogleFonts.dmSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                      color: context.kColors.textSecondary,
                      height: 1.45,
                    ),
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

class _ToggleRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _ToggleRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.dmSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: context.kColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: GoogleFonts.dmSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                    color: context.kColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          FigmaToggleSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// Pick the days of the month the pay reminder asks "Did you get paid?".
class _PaydayDaysSheet extends StatefulWidget {
  final List<int> initial;

  const _PaydayDaysSheet({required this.initial});

  @override
  State<_PaydayDaysSheet> createState() => _PaydayDaysSheetState();
}

class _PaydayDaysSheetState extends State<_PaydayDaysSheet> {
  late final Set<int> _days = widget.initial.toSet();

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return AppSheet(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Ask me "Did you get paid?" on',
            style: GoogleFonts.dmSans(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Pick every day of the month you want to be asked, like the 15th and 30th. A short month uses its last day.',
            style: GoogleFonts.dmSans(
              fontSize: 14,
              height: 1.4,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var day = 1; day <= 31; day++)
                _DayButton(
                  key: ValueKey('payday-day-$day'),
                  day: day,
                  selected: _days.contains(day),
                  onTap: () => setState(() {
                    if (!_days.remove(day)) _days.add(day);
                  }),
                ),
            ],
          ),
          const SizedBox(height: 16),
          PillButton(
            key: const ValueKey('payday-days-save'),
            label: 'Save',
            onPressed: _days.isEmpty
                ? null
                : () => Navigator.of(context).pop((_days.toList()..sort())),
          ),
          TextButton(
            key: const ValueKey('payday-days-reset'),
            onPressed: () => Navigator.of(context).pop(<int>[]),
            child: const Text('Use my pay schedule'),
          ),
        ],
      ),
    );
  }
}

/// One day of the month: a round button wide enough for two digits.
class _DayButton extends StatelessWidget {
  final int day;
  final bool selected;
  final VoidCallback onTap;

  const _DayButton({
    super.key,
    required this.day,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Day $day',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 46,
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? colors.primaryButton : Colors.transparent,
            border: Border.all(
              color: selected ? colors.primaryButton : colors.cardBorderStrong,
            ),
          ),
          child: Text(
            '$day',
            style: GoogleFonts.dmSans(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: selected ? colors.onPrimaryButton : colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
