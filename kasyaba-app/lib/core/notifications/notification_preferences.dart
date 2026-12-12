import 'dart:async';

import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/secure_storage_service.dart';

/// Persisted, user-facing notification preferences.
///
/// The notifier starts with sane defaults so the UI can render immediately and
/// then hydrates from secure storage asynchronously.
class NotificationPreferences {
  NotificationPreferences({
    this.billReminders = true,
    int remindDaysBefore = 1,
    this.budgetAlerts = true,
    this.paydayReminder = true,
    this.paydayReminderDays = const <int>[],
    this.goalMilestones = true,
    this.balanceAlerts = true,
    this.weeklySummary = false,
    this.dailySpendingReminder = true,
    this.savingsPrompt = true,
    this.reminderTime = const TimeOfDay(hour: 9, minute: 0),
  }) : remindDaysBefore = remindDaysBefore.clamp(0, 30).toInt();

  final bool billReminders;
  final int remindDaysBefore;
  final bool budgetAlerts;
  final bool paydayReminder;

  /// The days of the month the person wants to be asked "Did you get paid?",
  /// such as 15 and 30. Empty follows their pay schedule.
  final List<int> paydayReminderDays;
  final bool goalMilestones;

  /// Warnings about a low balance, unusual spending and the month's outlook.
  final bool balanceAlerts;
  final bool weeklySummary;

  /// "Ano ang ginastos mo today?", every evening.
  final bool dailySpendingReminder;

  /// "Do you want to save money?", once a week.
  final bool savingsPrompt;
  final TimeOfDay reminderTime;

  NotificationPreferences copyWith({
    bool? billReminders,
    int? remindDaysBefore,
    bool? budgetAlerts,
    bool? paydayReminder,
    List<int>? paydayReminderDays,
    bool? goalMilestones,
    bool? balanceAlerts,
    bool? weeklySummary,
    bool? dailySpendingReminder,
    bool? savingsPrompt,
    TimeOfDay? reminderTime,
  }) {
    return NotificationPreferences(
      billReminders: billReminders ?? this.billReminders,
      remindDaysBefore: remindDaysBefore ?? this.remindDaysBefore,
      budgetAlerts: budgetAlerts ?? this.budgetAlerts,
      paydayReminder: paydayReminder ?? this.paydayReminder,
      paydayReminderDays: paydayReminderDays ?? this.paydayReminderDays,
      goalMilestones: goalMilestones ?? this.goalMilestones,
      balanceAlerts: balanceAlerts ?? this.balanceAlerts,
      weeklySummary: weeklySummary ?? this.weeklySummary,
      dailySpendingReminder:
          dailySpendingReminder ?? this.dailySpendingReminder,
      savingsPrompt: savingsPrompt ?? this.savingsPrompt,
      reminderTime: reminderTime ?? this.reminderTime,
    );
  }

  /// Whether a server alert of [type] may show as a phone notification. Each
  /// type follows its own switch.
  bool allowsAlert(String type) => switch (type) {
    'budget_overrun' => budgetAlerts,
    'bill_due' => billReminders,
    'savings_goal' => goalMilestones,
    _ => balanceAlerts,
  };
}

final notificationPreferencesProvider =
    StateNotifierProvider<
      NotificationPreferencesNotifier,
      NotificationPreferences
    >((ref) {
      return NotificationPreferencesNotifier(ref.watch(secureStorageProvider));
    });

class NotificationPreferencesNotifier
    extends StateNotifier<NotificationPreferences> {
  NotificationPreferencesNotifier(this._storage)
    : super(NotificationPreferences()) {
    unawaited(_load());
  }

  static const billRemindersKey = 'notif_bill_reminders';
  static const remindDaysBeforeKey = 'notif_remind_days_before';
  static const budgetAlertsKey = 'notif_budget_alerts';
  static const paydayReminderKey = 'notif_payday_reminder';
  static const paydayReminderDaysKey = 'notif_payday_reminder_days';
  static const goalMilestonesKey = 'notif_goal_milestones';
  static const weeklySummaryKey = 'notif_weekly_summary';
  static const reminderTimeKey = 'notif_reminder_time';
  static const dailySpendingKey = 'notif_daily_spending';
  static const savingsPromptKey = 'notif_savings_prompt';
  static const balanceAlertsKey = 'notif_balance_alerts';

  final SecureStorageService _storage;
  final Set<String> _locallyModified = <String>{};

  Future<void> _load() async {
    try {
      final values = await Future.wait<String?>([
        _storage.readRaw(billRemindersKey),
        _storage.readRaw(remindDaysBeforeKey),
        _storage.readRaw(budgetAlertsKey),
        _storage.readRaw(paydayReminderKey),
        _storage.readRaw(goalMilestonesKey),
        _storage.readRaw(weeklySummaryKey),
        _storage.readRaw(reminderTimeKey),
        _storage.readRaw(dailySpendingKey),
        _storage.readRaw(savingsPromptKey),
        _storage.readRaw(balanceAlertsKey),
        _storage.readRaw(paydayReminderDaysKey),
      ]);

      final current = state;
      state = current.copyWith(
        balanceAlerts: _locallyModified.contains(balanceAlertsKey)
            ? current.balanceAlerts
            : _parseBool(values[9], current.balanceAlerts),
        dailySpendingReminder: _locallyModified.contains(dailySpendingKey)
            ? current.dailySpendingReminder
            : _parseBool(values[7], current.dailySpendingReminder),
        savingsPrompt: _locallyModified.contains(savingsPromptKey)
            ? current.savingsPrompt
            : _parseBool(values[8], current.savingsPrompt),
        billReminders: _locallyModified.contains(billRemindersKey)
            ? current.billReminders
            : _parseBool(values[0], current.billReminders),
        remindDaysBefore: _locallyModified.contains(remindDaysBeforeKey)
            ? current.remindDaysBefore
            : _parseDaysBefore(values[1], current.remindDaysBefore),
        budgetAlerts: _locallyModified.contains(budgetAlertsKey)
            ? current.budgetAlerts
            : _parseBool(values[2], current.budgetAlerts),
        paydayReminder: _locallyModified.contains(paydayReminderKey)
            ? current.paydayReminder
            : _parseBool(values[3], current.paydayReminder),
        paydayReminderDays: _locallyModified.contains(paydayReminderDaysKey)
            ? current.paydayReminderDays
            : _parseDays(values[10], current.paydayReminderDays),
        goalMilestones: _locallyModified.contains(goalMilestonesKey)
            ? current.goalMilestones
            : _parseBool(values[4], current.goalMilestones),
        weeklySummary: _locallyModified.contains(weeklySummaryKey)
            ? current.weeklySummary
            : _parseBool(values[5], current.weeklySummary),
        reminderTime: _locallyModified.contains(reminderTimeKey)
            ? current.reminderTime
            : _parseTime(values[6], current.reminderTime),
      );
    } catch (_) {
      return;
    }
  }

  void setBillReminders(bool value) {
    _locallyModified.add(billRemindersKey);
    state = state.copyWith(billReminders: value);
    _persist(billRemindersKey, value ? 'true' : 'false');
  }

  void setRemindDaysBefore(int value) {
    final clamped = value.clamp(0, 30).toInt();
    _locallyModified.add(remindDaysBeforeKey);
    state = state.copyWith(remindDaysBefore: clamped);
    _persist(remindDaysBeforeKey, '$clamped');
  }

  void setBudgetAlerts(bool value) {
    _locallyModified.add(budgetAlertsKey);
    state = state.copyWith(budgetAlerts: value);
    _persist(budgetAlertsKey, value ? 'true' : 'false');
  }

  void setPaydayReminder(bool value) {
    _locallyModified.add(paydayReminderKey);
    state = state.copyWith(paydayReminder: value);
    _persist(paydayReminderKey, value ? 'true' : 'false');
  }

  /// Days of the month for the pay reminder; empty goes back to the pay
  /// schedule.
  void setPaydayReminderDays(Iterable<int> days) {
    final clean = (days.where((d) => d >= 1 && d <= 31).toSet().toList()
      ..sort());
    _locallyModified.add(paydayReminderDaysKey);
    state = state.copyWith(paydayReminderDays: clean);
    _persist(paydayReminderDaysKey, clean.join(','));
  }

  void setGoalMilestones(bool value) {
    _locallyModified.add(goalMilestonesKey);
    state = state.copyWith(goalMilestones: value);
    _persist(goalMilestonesKey, value ? 'true' : 'false');
  }

  void setBalanceAlerts(bool value) {
    _locallyModified.add(balanceAlertsKey);
    state = state.copyWith(balanceAlerts: value);
    _persist(balanceAlertsKey, value ? 'true' : 'false');
  }

  void setWeeklySummary(bool value) {
    _locallyModified.add(weeklySummaryKey);
    state = state.copyWith(weeklySummary: value);
    _persist(weeklySummaryKey, value ? 'true' : 'false');
  }

  void setDailySpendingReminder(bool value) {
    _locallyModified.add(dailySpendingKey);
    state = state.copyWith(dailySpendingReminder: value);
    _persist(dailySpendingKey, value ? 'true' : 'false');
  }

  void setSavingsPrompt(bool value) {
    _locallyModified.add(savingsPromptKey);
    state = state.copyWith(savingsPrompt: value);
    _persist(savingsPromptKey, value ? 'true' : 'false');
  }

  void setReminderTime(TimeOfDay value) {
    _locallyModified.add(reminderTimeKey);
    state = state.copyWith(reminderTime: value);
    _persist(reminderTimeKey, _formatTime(value));
  }

  void _persist(String key, String value) {
    unawaited(_write(key, value));
  }

  Future<void> _write(String key, String value) async {
    try {
      await _storage.writeRaw(key, value);
    } catch (_) {
      return;
    }
  }

  static bool _parseBool(String? raw, bool fallback) {
    if (raw == null) return fallback;
    switch (raw.trim().toLowerCase()) {
      case 'true':
        return true;
      case 'false':
        return false;
      default:
        return fallback;
    }
  }

  static List<int> _parseDays(String? raw, List<int> fallback) {
    if (raw == null) return fallback;
    return (raw
        .split(',')
        .map((part) => int.tryParse(part.trim()))
        .whereType<int>()
        .where((day) => day >= 1 && day <= 31)
        .toSet()
        .toList()
      ..sort());
  }

  static int _parseDaysBefore(String? raw, int fallback) {
    final parsed = int.tryParse(raw?.trim() ?? '');
    if (parsed == null) return fallback;
    return parsed.clamp(0, 30).toInt();
  }

  static TimeOfDay _parseTime(String? raw, TimeOfDay fallback) {
    if (raw == null) return fallback;
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(raw.trim());
    if (match == null) return fallback;
    final hour = int.tryParse(match.group(1) ?? '');
    final minute = int.tryParse(match.group(2) ?? '');
    if (hour == null ||
        minute == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      return fallback;
    }
    return TimeOfDay(hour: hour, minute: minute);
  }

  static String _formatTime(TimeOfDay time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}
